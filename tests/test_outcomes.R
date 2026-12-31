# Rscript tests/test_outcomes.R from the study root. Synthetic patients only.
# Checks the sensitivity analyses of code/helper/outcomes.R, and that the analysis
# scripts still parse and still fit the analysis plan's two-part model for A4.
library(dplyr)
library(survival)
source("code/helper/outcomes.R")
source("code/helper/plan.R")
set.seed(20261230)

# ---- 600 patients in 20 hospitals ----------------------------------------------
n <- 600
landmark <- 24
x <- data.frame(hospitalization_id = seq_len(n), hospital_id = rep(1:20, each = 30),
                age = sample(20:80, n, TRUE), sex = sample(c("Female", "Male"), n, TRUE),
                CCI = sample(0:8, n, TRUE), landmark_hours = landmark,
                SAT_eligible_28d = 1, SBT_eligible_28d = 1,
                SAT_prop_final_primary_28d = runif(n), SBT_prop_final_2min_28d = runif(n),
                SAT_eligible_landmark = 1, SBT_eligible_landmark = 1,
                SAT_prop_final_primary_landmark = runif(n), SBT_prop_final_2min_landmark = runif(n))
died <- rbinom(n, 1, plogis(-1 + rep(rnorm(20), each = 30)))
vfd <- (1 - died) * (6 + 8 * x$SAT_prop_final_primary_28d + runif(n))   # 8 more days per 0 to 100% SAT
vfd[1:4] <- 0                                                            # survivors without a free day
x$death_28d_linked <- x$death_28d_disposition <- died
x$VFD_28_linked <- x$VFD_28_disposition <- vfd
x$SAT_eligible_28d[1:10] <- 0                                            # ten patients never SAT-eligible
x$SAT_prop_final_primary_28d[1:10] <- 0
x$liberation_event <- ifelse(died == 1, "died", ifelse(vfd == 0, "censored", "extubated"))
x$liberation_time <- ifelse(died == 1, runif(n, 3, 25), 28 - vfd)
x$index_imv_hours <- c(landmark, rep(96, n - 1))                         # the first leaves IMV at the landmark

# ---- mean difference, mortality and survivors -----------------------------------
# The one row of a model term. A term that is missing stops the test instead of passing unseen.
term_row <- function(fit, term) {
  row <- fit[which(fit$term == term), ]
  stopifnot(nrow(row) == 1, is.finite(row$estimate))
  row
}
SAT <- "SAT_prop_final_primary"
SBT <- "SBT_prop_final_2min"

d <- exposure_data(x)
r <- analyse_vfd(d)
for (fit in r) for (term in c(SAT, SBT)) term_row(fit, term)
stopifnot(nrow(d) == n, sum(d$no_sat) == 10, all(r$overall$n == n),
          all(r$survivors$n == sum(died == 0)),
          all(r$overall$scale == "days"), all(r$mortality$scale == "odds ratio"),
          abs(term_row(r$survivors, SAT)$estimate - 8) < 1)

stopifnot(term_row(r$overall, SAT)$variance == "hospital HC1")
one_hospital <- analyse_vfd(transform(d, hospital_id = 1))
stopifnot(term_row(one_hospital$overall, SAT)$n_hospitals == 1, term_row(one_hospital$overall, SAT)$variance == "HC3",
          all(is.finite(one_hospital$overall$std.error)))

nobody_died <- analyse_vfd(transform(d, death_28d = 0))
stopifnot(nrow(nobody_died$mortality) == 1, is.na(nobody_died$mortality$estimate),
          is.finite(term_row(nobody_died$overall, SAT)$estimate))

# The two endpoints are read from their own columns.
later_death <- transform(x, death_28d_disposition = 0, VFD_28_disposition = VFD_28_linked + 1)
stopifnot(sum(exposure_data(later_death, endpoint = "disposition")$death_28d) == 0,
          sum(exposure_data(later_death)$death_28d) == sum(died),
          all.equal(exposure_data(later_death, endpoint = "disposition")$VFD_28, vfd + 1),
          all.equal(exposure_data(later_death)$VFD_28, vfd))

# ---- landmark -------------------------------------------------------------------
stopifnot(nrow(landmark_cohort(x)) == n - 1)                             # all but the first patient
stopifnot(all.equal(landmark_cohort(x)[[SAT]], x$SAT_prop_final_primary_landmark[-1]))   # exposure up to the landmark
off_follow_up <- transform(x, liberation_time = replace(liberation_time, 2, landmark / 24),
                           index_imv_hours = replace(index_imv_hours, 3, NA))
stopifnot(nrow(landmark_cohort(off_follow_up)) == n - 3, !anyNA(landmark_cohort(off_follow_up)$hospitalization_id))
fg <- liberation_model(x)
for (term in c(SAT, SBT)) term_row(fg$tidy, term)
stopifnot(fg$n == n - 1, min(fg$curve$day) == 2, max(fg$curve$day) <= 28,   # days from intubation
          all(diff(fg$curve$extubated) >= -1e-9))
stopifnot(liberation_model(transform(x, index_imv_hours = landmark))$n == 0)

# ---- recurrent ventilation --------------------------------------------------------
states <- data.frame(hospitalization_id = c(1, 1, 1, 2, 2, 3), start = c(0, 2, 4, 0, 1, 0),
                     stop = c(2, 4, 28, 1, 3, 28), state = c("imv", "off", "imv", "imv", "off", "imv"),
                     event = c("off", "imv", "censored", "off", "dead", "censored"))
p <- state_probabilities(states)
stopifnot(abs(p$dead[3] - 1/3) < 1e-8, abs(p$imv[4] - 2/3) < 1e-8,
          all(abs(p$imv + p$off + p$dead - 1) < 1e-8))

# A site with few or no transitions must not stop the script.
only_censored <- data.frame(hospitalization_id = 1:2, start = 0, stop = c(3, 7), state = "imv", event = "censored")
stopifnot(nrow(state_probabilities(only_censored)) == 28, all(is.na(state_probabilities(only_censored)$imv)))
stopifnot(all(is.na(state_probabilities(states[0, ])$imv)))
one_extubation <- state_probabilities(transform(only_censored, event = c("off", "censored")))
stopifnot(abs(one_extubation$off[one_extubation$day == 3] - 1/2) < 1e-8)
nobody_dies <- liberation_model(transform(x, liberation_event = ifelse(liberation_event == "died", "censored", liberation_event)))
stopifnot(nrow(nobody_dies$curve) > 0, all(nobody_dies$curve$died %in% c(0, NA)))

# ---- delivery by day --------------------------------------------------------------
daily <- summarise_delivery_by_day(data.frame(vent_day = 1, SAT_eligible = c(0, 1), SBT_eligible = 0,
                  SAT_delivered_primary = c(0, 1), SAT_delivered_modified = c(0, 1),
                  SBT_delivered_2min = 0, SBT_delivered_5min = 0))
stopifnot(daily$rate_SAT_primary == 100, is.na(daily$rate_SBT_2min))

# ---- extubation and death in Analysis 3 -------------------------------------------
patients <- tibble::tribble(
  ~who,                              ~time_to_extubation, ~days_to_death_linked, ~event,      ~time,
  "extubated alive",                 5,                   NA,                    "extubated", 5,
  "extubated, died a week later",    5,                   12,                    "extubated", 5,
  "extubated, died 12 h later",      5,                   5.5,                   "died",      5.5,
  "extubated, died 13 h later",      5,                   5.55,                  "extubated", 5,
  "died on the ventilator",          NA,                  9.2,                   "died",      9.2,
  "died after day 28",               NA,                  40,                    "censored",  28,
  "extubated after day 28",          30,                  NA,                    "censored",  28,
  "extubated on day 27.8, died 28.1", 27.8,               28.1,                  "censored",  28,
  "still ventilated at discharge",   NA,                  NA,                    "censored",  7,
  "outcome not known",               NA,                  NA,                    NA,          NA)
patients$hospitalization_id <- seq_len(nrow(patients))
patients$extubation_flag <- as.integer(!is.na(patients$time_to_extubation))
patients$n_vent_days <- 7
patients$death_28d <- as.integer(coalesce(patients$days_to_death_linked <= 28, FALSE))
patients$death_28d[patients$who == "outcome not known"] <- NA
coded <- episode_events(patients)
stopifnot(identical(as.character(coded$event_fg), patients$event), isTRUE(all.equal(coded$time_fg, patients$time)))

curve <- daily_incidence(coded[!is.na(coded$event_fg), ])                  # 9 patients: 3 live extubations, 2 deaths
at_28 <- setNames(curve$estimate[curve$time == 28], curve$outcome[curve$time == 28])
stopifnot(all(curve$time %in% 0:28), at_28[["extubated"]] > 3/9 - 1e-8, at_28[["died"]] >= 2/9 - 1e-8, sum(at_28) < 1)
nobody_died <- daily_incidence(filter(coded, event_fg != "died"))
stopifnot(nrow(nobody_died) == 58, all(nobody_died$estimate[nobody_died$outcome == "died"] == 0))

typical <- reference_patient(data.frame(age = c(40, 60, 90), sex = c("Male", "Female", "Male"), CCI = 9), c("age", "sex"))
stopifnot(identical(typical$age, 60), identical(typical$sex, "Male"), ncol(typical) == 2)

days <- data.frame(hospitalization_id = c(1, 1, 3, 3, 5, 5), vent_day = c(4, 5, 5, 6, 9, 10), extubated = c(0, 1, 1, 0, 0, 0))
days <- day_events(days, coded)
stopifnot(identical(days$extub_live, c(0L, 1L, 0L, 0L, 0L, 0L)),            # the third patient died 12 h after it
          identical(days$died_today, c(0L, 0L, 0L, 1L, 0L, 1L)))            # days 5.5 and 9.2 are in the 6th and 10th day

# ---- the analysis scripts ---------------------------------------------------------
scripts <- file.path("code", c("ABTRISE_01_setup_c.R", "ABTRISE_02_criterion_c.R", "ABTRISE_345_outcomes_c.R",
                               "ABTRISE_06_benchmarking_c.R"))
for (script in scripts) invisible(parse(script))
stopifnot(!any(grepl('"cluster(hospital_id)"', readLines(scripts[3], warn = FALSE), fixed = TRUE)))  # crr() reads it as a covariate
a4 <- paste(readLines(scripts[3], warn = FALSE), collapse = "\n")
stopifnot(grepl("TWO-PART MODEL", a4, fixed = TRUE),                     # the plan's A4 primary
          grepl("nbinom2", a4, fixed = TRUE),
          grepl("tidycmprsk::crr", a4, fixed = TRUE) || grepl("crr(", a4, fixed = TRUE))
cat("Synthetic outcome models passed\n")
