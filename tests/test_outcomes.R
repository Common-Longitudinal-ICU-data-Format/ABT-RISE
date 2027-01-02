# Rscript tests/test_outcomes.R from the study root. Synthetic patients only.
# Checks the sensitivity analyses of code/helper/outcomes.R, and that the analysis
# scripts still parse and still fit the analysis plan's two-part model for A4.
suppressPackageStartupMessages({
  library(dplyr); library(tidyr); library(stringr); library(survival); library(lme4); library(glmmTMB); library(splines)
})
source("code/helper/plan.R")
source("code/helper/models.R")
source("code/helper/outcomes.R")
SPEC_VERSION <- "test"
source("code/helper/flowsheet.R")
source("code/helper/agreement.R")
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
r <- analyse_vfd(d, "test")
for (fit in r) for (term in c(SAT, SBT)) term_row(fit, term)
stopifnot(nrow(d) == n, sum(d$no_sat) == 10, all(r$overall$n == n),
          all(r$survivors$n == sum(died == 0)),
          all(r$overall$scale == "days"), all(r$mortality$scale == "odds ratio"),
          abs(term_row(r$survivors, SAT)$estimate - 8) < 1)

stopifnot(term_row(r$overall, SAT)$variance == "hospital HC1")
one_hospital <- analyse_vfd(transform(d, hospital_id = 1), "one_hospital")
stopifnot(term_row(one_hospital$overall, SAT)$n_hospitals == 1, term_row(one_hospital$overall, SAT)$variance == "HC3",
          all(is.finite(one_hospital$overall$std.error)))

nobody_died <- analyse_vfd(transform(d, death_28d = 0), "nobody_died")
stopifnot(all(is.na(nobody_died$mortality$estimate)),
          is.finite(term_row(nobody_died$overall, SAT)$estimate))

# Everybody with an SAT share above one half died: the odds ratio of the SAT is infinite, and is not reported as a number.
separated <- analyse_vfd(transform(d, death_28d = as.numeric(SAT_prop_final_primary > .5)), "separated", clustered = FALSE)$mortality
stopifnot(sum(separated$term == SAT) == 1, is.na(separated$estimate[separated$term == SAT]))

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
# No woman was extubated: her hazard ratio is zero, and the model has no estimate to report.
no_woman <- transform(x, liberation_event = ifelse(sex == "Female" & liberation_event == "extubated", "censored", liberation_event))
stopifnot(all(is.na(liberation_model(no_woman)$tidy$estimate)), nrow(liberation_model(no_woman)$curve) > 0)
# Identical no_sat and no_sbt make coxph warn about a singular X matrix, not failed convergence: SAT and SBT keep their estimates.
same_inelig <- transform(x, SAT_eligible_landmark = replace(SAT_eligible_landmark, 1:25, 0),
                         SBT_eligible_landmark = replace(SBT_eligible_landmark, 1:25, 0))
same_fg <- liberation_model(same_inelig)
for (term in c(SAT, SBT)) term_row(same_fg$tidy, term)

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

# ---- the events of Analysis 3 (D-73, D-74) -------------------------------------------
# Step 05 decides how the first ventilation ended (tests/test_first_extubation.py). Here its columns get their names.
patients <- tibble::tribble(
  ~who,                            ~A3_event,   ~A3_time, ~A3_extubation_cancelled, ~A3_event_7d, ~A3_time_7d, ~A3_extubation_cancelled_7d,
  "extubated alive",               "extubated", 5,        FALSE,                    "extubated",  5,           FALSE,
  "extubated, died 20 h later",    "competing", 5,        TRUE,                     "competing",  5,           TRUE,
  "extubated, died 4 days later",  "extubated", 5,        FALSE,                    "competing",  5,           TRUE,
  "died on the ventilator",        "competing", 9.2,      FALSE,                    "competing",  9.2,         FALSE,
  "tracheostomy",                  "competing", 12,       FALSE,                    "competing",  12,          FALSE,
  "end not charted",               "censored",  7,        FALSE,                    "censored",   7,           FALSE,
  "on the ventilator at day 28",   "censored",  28,       FALSE,                    "censored",   28,          FALSE,
  "extubated alive, later",        "extubated", 11,       FALSE,                    "extubated",  11,          FALSE,
  "extubated alive, on day 2",     "extubated", 2,        FALSE,                    "extubated",  2,           FALSE,
  "end not known",                 NA,          NA,       NA,                       NA,           NA,          NA)
patients$hospitalization_id <- seq_len(nrow(patients))
coded <- episode_events(patients)
stopifnot(identical(as.character(coded$event_fg), patients$A3_event), identical(levels(coded$event_fg), A3_EVENTS),
          isTRUE(all.equal(coded$time_fg, patients$A3_time)), identical(which(coded$extubation_cancelled), 2L))
week <- episode_events(patients, "7d")
stopifnot(identical(which(week$extubation_cancelled), 2:3), as.character(week$event_fg[3]) == "competing",
          all(names(A3_CHECKS) %in% c("every_extubation", "7d", "hospice_never", "transfers_censored")))

curve <- daily_incidence(coded[!is.na(coded$event_fg), ])                  # 9 patients: 4 extubations, 3 competing events
at_28 <- setNames(curve$estimate[curve$time == 28], curve$outcome[curve$time == 28])
stopifnot(all(curve$time %in% 0:28), setequal(curve$outcome, c("extubated", "competing")),
          at_28[["extubated"]] > 4/9 - 1e-8, at_28[["competing"]] >= 3/9 - 1e-8, sum(at_28) < 1)
nothing_competes <- daily_incidence(filter(coded, event_fg != "competing"))
stopifnot(nrow(nothing_competes) == 58, all(nothing_competes$estimate[nothing_competes$outcome == "competing"] == 0))

# ---- awakening after an SAT ----------------------------------------------------------
# Four interruptions: awake after 2 h and 6 h, died after 3 h, extubated first after 3.5 h.
sat_days <- data.frame(hospital_id = c("A", "A", "B", "B", "B"), RASS_charted = 1, awakening_4h = c(1, 0, 0, 0, NA),
                       awakening_group = c("awake", "not awake", "not awake", "extubated first", NA),
                       time_to_RASS0_h = c(2, 6, 3, 3.5, NA), RASS0_event = c(1, 1, 2, 0, NA),
                       time_to_reinit_h = c(1, 1, 3, 5, NA), reinit_event = c(1, 1, 2, 0, NA))
awake <- awakening_summary(sat_days)
stopifnot(awake$n_interruptions == c(4, 2, 2), awake$pct_awake_4h == c(25, 50, 0), awake$n_extubated_first == c(1, 0, 1),
          awake$pct_extubated_first == c(25, 0, 50), awake$n_not_awake == c(2, 1, 1), awake$pct_not_awake == c(50, 50, 50))
times <- interruption_times(sat_days)
rass <- times[times$measure == "RASS >= 0", ]
stopifnot(rass$n_interruptions[1] == 4, rass$n_reached[1] == 2, rass$median_hours[1] == 4,
          abs(rass$cumulative_incidence[rass$hours == 4] - .25) < 1e-3,
          abs(rass$cumulative_incidence[rass$hours == 24] - .75) < 1e-3)     # the one censored at 3.5 h may still wake up

# Without a charted RASS the patient cannot be seen to wake up. A restart of the drug is still seen.
no_rass <- mutate(sat_days, RASS_charted = c(1, 0, 1, 1, 1))
stopifnot(awakening_summary(no_rass)$n_interruptions == c(3, 1, 2),
          tapply(interruption_times(no_rass)$n_interruptions, interruption_times(no_rass)$measure, max)[c("RASS >= 0", "sedative or opioid restarted")] == c(3, 4))

# The second patient died 20 h after the extubation: it is no event, and it ends the rows like a death. The fourth
# died on the ventilator. The third died 4 days after the extubation, which counts unless the window is 7 days.
days <- data.frame(hospitalization_id = c(1, 1, 2, 2, 3, 4, 4), vent_day = c(4, 5, 5, 6, 5, 9, 10), extubation_day = c(0, 1, 1, 0, 1, 0, 0),
                   died_today = c(0, 0, 0, 0, 0, 0, 1), SAT_elig_unknown = c(0, 0, 0, 1, 0, 0, 0), SBT_elig_unknown = c(0, 0, 1, 0, 0, 0, 0))
days <- day_events(days, coded)
stopifnot(identical(days$extub_live, c(0L, 1L, 0L, 0L, 1L, 0L, 0L)), identical(days$ended_today, c(0L, 0L, 1L, 0L, 0L, 0L, 1L)),
          identical(days$died_today, c(0, 0, 0, 0, 0, 0, 1)), nrow(known_days(days)) == 5)
# Events beyond the exact 28-day elapsed cutoff are censored independently of discharge closure (including unclosed stays with NA A3_ending).
# Death cutoffs use the same linked death timestamp as died_today, never a discordant raw death timestamp.
after_28_hosp <- tibble::tibble(
  hospitalization_id = c(1L, 2L, 3L, 4L, 5L),
  extubation_cancelled = c(FALSE, FALSE, FALSE, TRUE, FALSE),
  A3_ending = c("on ventilator at day 28", "extubated", NA_character_, "extubation, then death", "died on ventilator"),
  discharge_category = c("Home", "Home", "Still Admitted", "Expired", "Expired"),
  index_imv_hours = c(700, 120, 28 * 24 + 8, 27.5 * 24, 27.9 * 24),
  time_to_extubation = c(29.17, 5.0, 28.33, 27.5, NA_real_),
  days_to_death_linked = c(NA_real_, NA_real_, NA_real_, 28.5, 27.9),
  days_to_death = c(NA_real_, NA_real_, NA_real_, 28.5, 28.1))
after_28_days <- data.frame(hospitalization_id = c(1L, 1L, 2L, 3L, 4L, 5L), vent_day = c(28L, 28L, 5L, 28L, 27L, 28L),
                            extubation_day = c(1L, 0L, 1L, 1L, 1L, 0L), died_today = c(0L, 1L, 0L, 0L, 0L, 1L))
after_28_coded <- day_events(after_28_days, after_28_hosp)
# Hosp 1 (closed >28d): no events. Hosp 2 (closed day 5): extub_live=1. Hosp 3 (unclosed, extubated 28d 8h, A3_ending=NA): extub_live=0.
# Hosp 4 (extubated 27.5d, died 28.5d within 48h): cancelled extubation <=28d -> extub_live=0, ended_today=1.
# Hosp 5 (died on ventilator at linked day 27.9 with raw death_dttm at 28.1): linked death <=28d -> ended_today=1.
stopifnot(identical(after_28_coded$extub_live, c(0L, 0L, 1L, 0L, 0L, 0L)),
          identical(after_28_coded$ended_today, c(0L, 0L, 0L, 0L, 1L, 1L)),
          !"A3_ending" %in% names(after_28_coded))
# Sensitivity checks (episode_events + day_events) also enforce the exact elapsed 28-day cutoff on unclosed stays.
unclosed_check_hosp <- tibble::tibble(
  hospitalization_id = 3L, A3_ending = NA_character_, index_imv_hours = 28 * 24 + 8,
  time_to_extubation = 28.33, days_to_death = NA_real_,
  A3_event_every_extubation = NA_character_, A3_time_every_extubation = NA_real_, A3_extubation_cancelled_every_extubation = FALSE)
unclosed_check_day <- day_events(data.frame(hospitalization_id = 3L, vent_day = 28L, extubation_day = 1L, died_today = 0L),
                                 episode_events(unclosed_check_hosp, "every_extubation"))
stopifnot(unclosed_check_day$extub_live == 0L, unclosed_check_day$ended_today == 0L)
# ---- the known-effect test of the daily model (D-87) ------------------------------------------
# One patient, five ventilator days. SBT-eligible on days 1, 2, 4 and 5; no SBT on day 1; >=30 min on day 2;
# <30 min not cut short on day 4; cut short by extubation on day 5. SAT-eligible on days 1 and 2, with a trial on day 1.
ke <- data.frame(hospitalization_id = 1, vent_day = 1:5, extub_live = c(0, 0, 0, 0, 1), SOFA_prior = c(9, 8, 7, 6, 5),
                 SBT_eligible = c(1, 1, 0, 1, 1), SBT_delivered_2min = c(0, 1, 0, 1, 1), SBT_delivered_30min = c(0, 1, 0, 0, 0),
                 SBT_ended_with_ventilation = c(0, 0, 0, 0, 1), SAT_eligible = c(1, 1, 0, 0, 0), SAT_delivered_primary = c(1, 0, 0, 0, 0))
eligible <- known_effect_days(ke, "SBT", "eligible_days")
stopifnot(identical(eligible$vent_day, c(1L, 2L, 4L, 5L)), identical(eligible$SBT_trial, c(0, 1, 1, 1)),   # day 3 is not eligible: left out
          identical(eligible$other_trial, c(1, 0, 0, 0)), identical(eligible$other_eligible, c(1, 1, 0, 0)))
held <- known_effect_days(ke, "SBT", "held_30min")
not_cut <- known_effect_days(ke, "SBT", "not_cut_short")
breakdown <- known_effect_days(ke, "SBT", "sbt_breakdown")
stopifnot(identical(held$SBT_trial, c(0L, 1L, 0L, 0L)), identical(held$excluded_sbt, c(0L, 0L, 1L, 1L)),
          identical(not_cut$SBT_trial, c(0L, 1L, 1L, 0L)), identical(not_cut$excluded_sbt, c(0L, 0L, 0L, 1L)),
          identical(breakdown$SBT_held_30min, c(0L, 1L, 0L, 0L)),
          identical(breakdown$SBT_short_not_cut_short, c(0L, 0L, 1L, 0L)),
          identical(breakdown$SBT_cut_short, c(0L, 0L, 0L, 1L)),
          all(breakdown$SBT_held_30min + breakdown$SBT_short_not_cut_short + breakdown$SBT_cut_short <= 1L))
# The day before: day 2 looks at day 1, day 3 at day 2, day 4 at day 3 (not eligible), day 5 at day 4 (eligible). Day 1 has no day before.
before <- known_effect_days(ke, "SBT", "day_before", prior = "SOFA_prior")
stopifnot(identical(before$vent_day, c(2L, 3L, 5L)), identical(before$SBT_trial, c(0, 1, 1)), identical(before$extub_live, c(0, 0, 1)),
          identical(before$SOFA_prior, c(9, 8, 6)), identical(before$other_trial, c(1, 0, 0)))
# A gap in vent_day (day 2 missing): day 3 is dropped instead of lagging across the gap from day 1.
gapped <- ke[ke$vent_day != 2L, ]
before_gap <- known_effect_days(gapped, "SBT", "day_before", prior = "SOFA_prior")
stopifnot(identical(before_gap$vent_day, 5L), identical(before_gap$SOFA_prior, 6))
stopifnot(identical(known_effect_days(ke, "SAT", "eligible_days")$SAT_trial, c(1, 0)),
          identical(known_effect_days(ke, "SAT", "day_before")$vent_day, 2:3))

# ---- discordant construct-validity rows (four mutually exclusive groups on eligible days) ----
disc_in <- data.frame(
  hospitalization_id = 1:6, vent_day = 1L,
  SAT_eligible = c(1, 1, 1, 1, 0, 1), SAT_delivered_primary = c(0, 1, 0, 1, 1, 1), flowsheet_SAT = c(0, 0, 1, 1, 1, NA),
  SBT_eligible = c(1, 0, 1, 1, 1, 1), SBT_delivered_2min = c(1, 0, 0, 1, 1, 0), flowsheet_SBT = c(0, 0, 1, 1, 0, 1))
disc_sat <- discordant_days(disc_in, "SAT")
stopifnot(identical(disc_sat$hospitalization_id, 1:4),
          identical(disc_sat$SAT_sig_only, c(0L, 1L, 0L, 0L)),
          identical(disc_sat$SAT_fs_only, c(0L, 0L, 1L, 0L)),
          identical(disc_sat$SAT_both, c(0L, 0L, 0L, 1L)),
          identical(disc_sat$SAT_sig_any, c(0L, 1L, 0L, 1L)),
          identical(disc_sat$SAT_fs_any, c(0L, 0L, 1L, 1L)),
          identical(as.character(disc_sat$discordant_group), c("neither", "sig_only", "fs_only", "both")),
          identical(disc_sat$other_trial, c(1, 0, 0, 1)), identical(disc_sat$other_eligible, c(1, 0, 1, 1)),
          all(disc_sat$SAT_sig_only + disc_sat$SAT_fs_only + disc_sat$SAT_both <= 1L))

# ---- the episode models from the landmark (D-88) ----------------------------------------------
# Landmark of 24 hours = day 1. The first patient left the ventilator at the landmark, and the second had the event by then.
lm_patients <- transform(x[1:6, ], time_fg = c(5, 1, 3, 4, 5, 6), ICU_LOS = 9, ICU_LOS_after_landmark = c(9, 9, 0.04, 2.5, 7, -0.3))
from_lm <- at_landmark(lm_patients)
# The ICU stay is counted from the landmark too, in whole days: every started day is one. Nobody left in the first ICU has none.
stopifnot(identical(from_lm$ICU_LOS, c(1L, 3L, 7L, NA)))
stopifnot(identical(from_lm$hospitalization_id, 3:6), all.equal(from_lm$time_fg, c(2, 3, 4, 5)),   # the clock starts at the landmark
          all.equal(from_lm$SAT_prop_final_primary, x$SAT_prop_final_primary_landmark[3:6]),
          identical(from_lm$no_sat, rep(0L, 4)), identical(at_landmark(transform(lm_patients, SBT_eligible_landmark = 0))$no_sbt, rep(1L, 4)))

# A check decides again on the same rows.
in_a_week <- day_events(days, week)
stopifnot(identical(in_a_week$extub_live, c(0L, 1L, 0L, 0L, 0L, 0L, 0L)), identical(in_a_week$ended_today, c(0L, 0L, 1L, 0L, 1L, 0L, 1L)))

# A definition with other eligible days leaves out its own unknown days. The other trial keeps those of its primary definition.
only_day <- function(day) as.integer(1:15 == day)
marks <- data.frame(day = 1:15, SAT_elig_unknown = only_day(1), SBT_elig_unknown = only_day(2), SAT_elig_unknown_dex_off = only_day(3),
                    SAT_elig_unknown_5h = only_day(4), SBT_elig_unknown_5h = only_day(5), SBT_elig_unknown_missing_ok = only_day(6),
                    SAT_elig_unknown_sedative = only_day(7), SAT_elig_unknown_paralytic_24h = only_day(8),
                    SBT_elig_unknown_paralytic_24h = only_day(9), SBT_elig_unknown_night_peep5 = only_day(10),
                    SAT_elig_unknown_added_up = only_day(11), SBT_elig_unknown_added_up = only_day(12),
                    SAT_elig_unknown_carry_6h = only_day(13), SBT_elig_unknown_carry_6h = only_day(14), SBT_elig_unknown_nee_01 = only_day(15))
left_out <- lapply(setNames(nm = names(DAY_ALTERNATIVES)), function(label) setdiff(1:15, known_days(marks, unknown_marks(label))$day))
stopifnot(identical(left_out[names(UNKNOWN_DAYS)], list(S3_dex_off_SAT = 2:3, S5_5h_eligible = 4:5, S6_sedative_only_SAT = c(2L, 7L), S7_missing_ok_SBT = c(1L, 6L),
                                                               S9_paralytic_24h = 8:9, S11_night_peep5_SBT = c(1L, 10L), S12_hours_added_up = 11:12,
                                                               S13_carry_6h = 13:14, S14_nee_01_SBT = c(1L, 15L))),
          all(vapply(left_out[!names(left_out) %in% names(UNKNOWN_DAYS)], identical, TRUE, 1:2)))
# Section 4.7 takes only the definitions that are counted over 28 days.
with_28d <- c("SAT_prop_final_primary_28d", "SAT_prop_final_modified_28d", "SBT_prop_final_2min_28d", "SBT_prop_final_5min_28d", "SBT_prop_final_30min")
stopifnot(identical(names(counted_over_28d(EPISODE_ALTERNATIVES, as.data.frame(as.list(setNames(1:5, with_28d))))), c("S1_modified_SAT", "S2_5min_SBT")))

# S8 has a rate and no model (D-76). S10 keeps the eligible days of the main rule, so it has no unknown days of its own (D-72).
stopifnot(!any(grepl("S8", names(EPISODE_ALTERNATIVES))), identical(names(DAY_ALTERNATIVES), names(EPISODE_ALTERNATIVES)),
          identical(unknown_marks("S10_trial_peep5_SBT"), PRIMARY_UNKNOWN))

# Nobody has an event: the incidence is 0. Nobody at all: it is not known.
no_event <- interruption_times(data.frame(RASS_charted = 1, time_to_RASS0_h = c(3, 9), RASS0_event = 0, time_to_reinit_h = NA_real_, reinit_event = NA))
stopifnot(nrow(no_event) == 2 * length(HOURS_AFTER_SAT), no_event$n_interruptions == rep(c(2, 0), each = length(HOURS_AFTER_SAT)), all(no_event$cumulative_incidence[no_event$measure == "RASS >= 0"] == 0),
          all(is.na(no_event$cumulative_incidence[no_event$measure != "RASS >= 0"])))
empty <- daily_incidence(data.frame(time_fg = numeric(0), event_fg = factor(character(0), A3_EVENTS)))
stopifnot(all(is.na(empty$estimate)), all(empty$n.risk == 0), setequal(names(empty), names(daily_incidence(coded[!is.na(coded$event_fg), ]))))

# ---- the analysis scripts ---------------------------------------------------------
scripts <- file.path("code", c("ABTRISE_01_setup_c.R", "ABTRISE_02_criterion_c.R", "ABTRISE_345_outcomes_c.R",
                               "ABTRISE_06_benchmarking_c.R"))
for (script in scripts) invisible(parse(script))
stopifnot(!any(grepl('"cluster(hospital_id)"', readLines(scripts[3], warn = FALSE), fixed = TRUE)))  # crr() reads it as a covariate
a2_code <- paste(readLines(scripts[2], warn = FALSE), collapse = "\n")
stopifnot(grepl("any_a2_flowsheet <- site_has_flowsheet_sat || site_has_flowsheet_sbt || site_has_broader_sat || site_has_broader_sbt", a2_code, fixed = TRUE),
          grepl("BROADER_TRIALS <- list(", a2_code, fixed = TRUE))
# Setup script: single_hospital uses < 2, impossible covariates blank to NA, and cohort errors sync File 1 & File 2.
setup_code <- paste(readLines(scripts[1], warn = FALSE), collapse = "\n")
stopifnot(grepl("single_hospital <- (n_hospitals < 2)", setup_code, fixed = TRUE))
setup_exprs <- parse(scripts[1])
setup_env <- new.env(parent = globalenv())
for (e in setup_exprs) if (is.call(e) && identical(e[[1]], quote(`<-`)) &&
                           deparse1(e[[2]]) %in% c("covariate_impossible_ranges", "cohort_impossible_ranges", "clean_impossible_values")) eval(e, setup_env)
stopifnot(exists("clean_impossible_values", envir = setup_env, inherits = FALSE))
pp_bad <- data.frame(hospitalization_id = c(1L, 1L, 2L, 3L), vent_day = c(1L, 2L, 1L, 1L),
                     SOFA_prior = c(6, 8, 5, 7), FiO2_prior = c(0.4, 0.5, 0.4, 0.4),
                     PEEP_prior = c(5, 35, 8, 8), sedation_prior = c(1, 0, 1, 1), extubation_day = c(0L, 1L, 0L, 0L))
hosp_bad <- data.frame(hospitalization_id = 1:3, age = c(60, 15, 70), CCI = c(99, 2, 3),
                       SOFA_mean = c(7, 5, 6), FiO2_mean = c(0.4, 0.4, 0.5), PEEP_mean = c(8, 8, 8), VFD_28 = c(10, 12, 30))
cleaned <- setup_env$clean_impossible_values(pp_bad, hosp_bad)
stopifnot(identical(cleaned$hosp$hospitalization_id, 1L),
          identical(cleaned$pp$hospitalization_id, c(1L, 1L)),
          identical(cleaned$pp$extubation_day, c(0L, 1L)),
          is.na(cleaned$pp$PEEP_prior[2]), cleaned$pp$PEEP_prior[1] == 5,
          is.na(cleaned$hosp$CCI[1]),
          cleaned$summary$action[cleaned$summary$variable == "PEEP_prior"] == "blanked_to_NA",
          cleaned$summary$action[cleaned$summary$variable == "age"] == "excluded_row",
          cleaned$summary$action[cleaned$summary$variable == "VFD_28"] == "excluded_row")
a4 <- paste(readLines(scripts[3], warn = FALSE), collapse = "\n")
stopifnot(grepl('"nb", "VFD_28", exposures, covariates, survivors(patients)', a4, fixed = TRUE),      # the plan's A4 primary
          grepl('covariates_episode, outcome = "alive_28d"', a4, fixed = TRUE), grepl('"finegray", "event_fg"', a4, fixed = TRUE),
          grepl("episode_events(df_hosp, name)", a4, fixed = TRUE), grepl("A3_outcome_checks_coefs.csv", a4, fixed = TRUE),   # D-74
          grepl("eligibility = ELIGIBLE_DAYS[exposures]", a4, fixed = TRUE),
          grepl("SBT_BREAKDOWN_EXPOSURES", a4, fixed = TRUE),
          grepl('"excluded_sbt"', a4, fixed = TRUE),
          grepl("ICU_LOS > 0", a4, fixed = TRUE),
          !grepl("ICU_LOS >= 1", a4, fixed = TRUE),
          !grepl("with_a5_outcomes", a4, fixed = TRUE),
          grepl("with_los", a4, fixed = TRUE), grepl("with_mortality", a4, fixed = TRUE),
          grepl('fit_los("A5_ICU_LOS_patient_only_glm", a5_los_patients, hospital = FALSE)', a4, fixed = TRUE),
          grepl("A3_discordant_validity_coefs.csv", a4, fixed = TRUE),
          grepl("A3_discordant_cell_counts.csv", a4, fixed = TRUE))

# Execute Section 3.M discordant validity helper end-to-end on synthetic flowsheet days (two gates, covariance recorded).
a345_exprs <- parse(scripts[3])
a345_env <- new.env(parent = globalenv())
for (e in a345_exprs) if (is.call(e) && identical(e[[1]], quote(`<-`)) &&
                          deparse1(e[[2]]) %in% c("each_copy", "coefficients_of", "exposure_rows", "in_qualifying_years", "run_discordant_validity")) eval(e, a345_env)
stopifnot(exists("run_discordant_validity", envir = a345_env, inherits = FALSE),
          exists("exposure_rows", envir = a345_env, inherits = FALSE))
# exposure_rows() must return only the model's declared exposures, never SAT_eligible/SBT_eligible covariates.
fake_fit <- list(
  name = "A3_primary_discrete_time", kind = "logistic", exposures = c("SAT_delivered_primary", "SBT_delivered_2min"),
  tidy = tibble::tibble(term = c("SAT_delivered_primary", "SBT_delivered_2min", "SAT_eligible", "SBT_eligible", "age"),
                        estimate = c(1.5, 2.0, 3.0, 4.0, 1.0), conf.low = rep(0.9, 5), conf.high = rep(5.0, 5)),
  n = 100L, n_hospitals = 2L, hospital_variance = 0.1
)
stopifnot(identical(a345_env$exposure_rows(fake_fit)$term, c("SAT_delivered_primary", "SBT_delivered_2min")))
set.seed(20270102)
n_disc <- 400
disc_pp <- data.frame(
  hospitalization_id = seq_len(n_disc),
  hospital_id = rep(c("H1", "H2"), each = n_disc / 2),
  vent_start_date = as.Date("2024-03-01"),
  vent_day = sample(1:6, n_disc, TRUE),
  SAT_eligible = 1L, SBT_eligible = 1L,
  SAT_delivered_primary = rbinom(n_disc, 1, 0.45),
  SBT_delivered_2min = rbinom(n_disc, 1, 0.45),
  flowsheet_SAT = rbinom(n_disc, 1, 0.45),
  flowsheet_SBT = rbinom(n_disc, 1, 0.45),
  flowsheet_SAT_documented = c(rep("yes", 160), rep("missing", 40), rep("yes", 40), rep("missing", 160)),
  flowsheet_SBT_documented = c(rep("yes", 160), rep("missing", 40), rep("yes", 40), rep("missing", 160)),
  sat_delivery_performed_raw = c(rep("Yes", 100), rep(NA, 100), rep("Yes", 40), rep(NA, 160)),
  sbt_delivery_performed_raw = c(rep("Yes", 100), rep(NA, 100), rep("Yes", 40), rep(NA, 160)),
  age = rnorm(n_disc, 60, 10)
)
disc_pp$extub_live <- rbinom(n_disc, 1, plogis(-1.2 + 0.9 * disc_pp$SAT_delivered_primary + 0.4 * disc_pp$flowsheet_SAT))
clear_records()
invisible(capture.output(disc_out <- a345_env$run_discordant_validity(list(disc_pp), disc_pp, "age")))
stopifnot(setequal(unique(disc_out$coefs$gate), c("primary", "10pct")),
          setequal(unique(disc_out$coefs$model_role), c("four_group", "signature_alone", "flowsheet_alone")),
          all(c("SAT_sig_only", "SAT_fs_only", "SAT_both", "SAT_sig_any", "SAT_fs_any") %in% disc_out$coefs$term),
          nrow(disc_out$counts) == 16L,
          sum(disc_out$counts$n_days[disc_out$counts$trial == "SAT" & disc_out$counts$gate == "primary"]) == 200L,
          sum(disc_out$counts$n_days[disc_out$counts$trial == "SAT" & disc_out$counts$gate == "10pct"]) == 400L)
cov_sat <- records$covariances[records$covariances$model == "A3_discordant_SAT_primary_4grp" &
                               records$covariances$term_1 == "SAT_sig_only" &
                               records$covariances$term_2 == "SAT_fs_only", ]
stopifnot(nrow(cov_sat) == 1L, is.finite(cov_sat$covariance))

# ---- flowsheets of Analysis 2 ------------------------------------------------------------
# Five eligible days: delivered twice; delivery refused; only a failed screen; only "screen not performed"; empty.
charted <- data.frame(hospital_id = c("A", "A", "A", "B", "B"), SAT_eligible = 1, flowsheet_SAT = c(1, 0, 0, 0, 0),
                      SAT_delivered_primary = c(1, 0, 0, 1, 0),
                      sat_delivery_pass_fail_raw = c("Pass", NA, NA, NA, NA), sat_delivery_performed_raw = c(NA, "No - refused", NA, NA, NA),
                      sat_screen_pass_fail_raw = c(NA, NA, "Fail", NA, NA), sat_screen_performed_raw = c(NA, NA, NA, "No", NA),
                      sat_screen_done = c(0, 0, 1, 0, 0), sat_delivery_count = c(2, 0, 0, 0, 0))
charted <- add_flowsheet_columns(charted, "SAT")
stopifnot(charted$SAT_screen_union == c(1, 0, 1, 0, 0), charted$SAT_delivery_charted == c(TRUE, TRUE, FALSE, FALSE, FALSE),
          charted$SAT_any_charted == c(TRUE, TRUE, TRUE, TRUE, FALSE))
coverage <- flowsheet_coverage(charted, "SAT")
stopifnot(identical(coverage$hospital_id, c("all", "A", "B")), coverage$pct_any_field == c(80, 100, 50), coverage$n_delivery_charted == c(2, 2, 0))
several <- multiplicity(charted, "SAT", "SAT_delivered_primary")
stopifnot(several$n_days_several_deliveries == 1, several$day_level_recall == 1, several$event_level_recall == .5)
# A site whose File 1 has no raw fields charts nothing, and the reference is the flowsheet label.
bare <- add_flowsheet_columns(charted[c("hospital_id", "SAT_eligible", "flowsheet_SAT")], "SAT")
stopifnot(!bare$SAT_any_charted, bare$SAT_screen_union == bare$flowsheet_SAT)

# Hospital A charts >=50% overall and >=10% of eligible hospitalizations' delivery in 2023 (used);
# in 2024 it charts only 1 of 11 overall (9.1%: not used even at the 10% sensitivity).
# Hospital B charts a screen for 100% of patients and a delivery on only 1 of 11 eligible hospitalizations (9.1% < 10%: not used).
# Hospital C charts 20% overall and 50% of eligible hospitalizations' delivery (used in the 10% sensitivity, not the 50% primary).
years <- data.frame(
  hospital_id = rep(c("A", "A", "B", "C"), c(10, 11, 11, 10)),
  hospitalization_id = 1:42,
  vent_start_date = as.Date(rep(c("2023-12-31", "2024-01-01", "2023-05-05", "2023-06-06"), c(10, 11, 11, 10))),
  SAT_eligible = c(rep(c(1, 0), 5), rep(c(1, 0), 5), 1, rep(1, 11), rep(c(1, 0), 5)),
  SAT_delivered_primary = rep(c(1, 0, 0, 0), length.out = 42),
  flowsheet_SAT_documented = c(rep("yes", 5), rep("missing", 5), "yes", rep("missing", 10), rep("yes", 11), rep("yes", 2), rep("missing", 8)),
  sat_delivery_performed_raw = NA_character_)
years$sat_delivery_performed_raw[c(1, 11, 22, 33, 35)] <- "No"   # A 2023: 1/5 elig (20%); A 2024: 1/6 (16.7%); B 2023: 1/11 (9.1% < 10%); C 2023: 2/5 (40%)
stopifnot(identical(in_documented_years(years, "SAT")$hospitalization_id, 1:10),
          identical(hospital_years(years, "SAT")$used, c(TRUE, FALSE, FALSE, FALSE)),
          identical(in_documented_years(years, "SAT", min_pct = 10)$hospitalization_id, c(1:10, 33:42)),
          identical(hospital_years(years, "SAT", min_pct = 10)$used, c(TRUE, FALSE, FALSE, TRUE)))
# A delivery charted only on a day that is not eligible: no day of that year could be compared for its delivery.
not_eligible <- mutate(years, sat_delivery_performed_raw = if_else(hospitalization_id == 2, "No", NA_character_))
stopifnot(!any(hospital_years(not_eligible, "SAT")$used), !any(hospital_years(mutate(not_eligible, SAT_eligible = NA), "SAT")$used))
# The summary: the whole site first, then each hospital (primary 50% + 10% eligible delivery gate).
kept <- documented_years_summary(years, "SAT", "SAT_delivered_primary")
stopifnot(identical(kept$hospital_id, c("all", "A", "B", "C")), kept$min_pct_documented[1] == 50, kept$min_pct_delivery[1] == 10,
          kept$n_hospitals == c(3, 1, 1, 1), kept$n_hospitals_used == c(1, 1, 0, 0),
          kept$n_years == c(4, 2, 1, 1), kept$n_years_used == c(1, 1, 0, 0), kept$n_years_screen_only == c(1, 0, 1, 0),
          kept$n_hospitalizations == c(42, 21, 11, 10), kept$n_hospitalizations_used == c(10, 10, 0, 0),
          kept$n_eligible_days == c(27, 11, 11, 5), kept$n_eligible_days_used == c(5, 5, 0, 0),
          kept$n_delivered == c(11, 6, 2, 3), kept$n_delivered_used == c(3, 3, 0, 0))
# Patients without a hospital are not a hospital of their own, unless the site names no hospital at all.
unnamed <- mutate(years, hospital_id = na_if(hospital_id, "B"), flowsheet_SAT_documented = "yes", sat_delivery_performed_raw = "No")
no_hospital <- mutate(unnamed, hospital_id = NA_character_)
stopifnot(identical(in_documented_years(unnamed, "SAT")$hospitalization_id, c(1:21, 33:42)),
          documented_years_summary(unnamed, "SAT", "SAT_delivered_primary")$n_hospitalizations_no_hospital == 11,
          nrow(in_documented_years(no_hospital, "SAT")) == 42, documented_years_summary(no_hospital, "SAT", "SAT_delivered_primary")$n_hospitals[1] == 1)

# Four eligible days: delivered, charted as not delivered, and two without any entry, whose label is 0. The fifth is not eligible.
five_days <- data.frame(hospitalization_id = 1:5, hospital_id = c("A", "A", "B", "B", "B"), SBT_eligible = c(1, 1, 1, 1, 0),
                        flowsheet_SBT = c(1, 0, 0, 0, 1), flowsheet_SBT_documented = c("yes", "yes", "missing", "missing", "yes"))
completion <- flowsheet_completion(five_days, "SBT")
stopifnot(completion$n_eligible_days == 4, completion$pct_completed == 50, completion$n_flowsheet_missing == 2,
          completion$n_flowsheet_neg == 1, completion$pct_pos_among_entered == 50,
          flowsheet_completion(five_days, "SBT", "hospital_id")$pct_completed == c(100, 0))

# ---- bootstrap and jackknife of Analysis 2 ----------------------------------------------
# Counting the days of each hospitalization once gives the same as reading the days of every replicate again.
table_of <- function(rows) agreement_metrics(rbind(colSums(day_cells(days$ref[rows], days$idx[rows]))))
days <- data.frame(hospitalization = sample(c("b", "a", "d", "c", "f", "e"), 60, TRUE), ref = rbinom(60, 1, .5))
days$idx <- ifelse(runif(60) < .8, days$ref, 1 - days$ref)
ids <- unique(days$hospitalization)
rows_of <- split(seq_len(60), days$hospitalization)
cells <- hospitalization_cells(days$ref, days$idx, days$hospitalization)
set.seed(1); by_counts <- agreement_metrics(bootstrap_cells(cells, 50))
set.seed(1); by_rows <- do.call(rbind, lapply(1:50, function(i) table_of(unlist(rows_of[sample(ids, 6, replace = TRUE)]))))
stopifnot(identical(by_counts, by_rows),
          identical(agreement_metrics(jackknife_cells(cells)), do.call(rbind, lapply(ids, function(id) table_of(which(days$hospitalization != id))))))
# A table by hand: TP 20, TN 15, FP 5, FN 10. Agreement 0.70, by chance 0.50, so kappa 0.40.
# Against the flowsheet, which is not a gold standard, three metrics carry the name of an agreement (D-90).
stopifnot(identical(reported_as(c("sensitivity", "specificity", "accuracy", "kappa", "PPV")),
                    c("Positive percent agreement", "Negative percent agreement", "Overall percent agreement", "kappa", "PPV")))
by_hand <- agreement_metrics(cbind(TP = 20, TN = 15, FP = 5, FN = 10))[1, ]
stopifnot(all.equal(by_hand[c("sensitivity", "specificity", "PPV", "NPV", "accuracy", "F1", "MCC", "kappa")],
                    c(sensitivity = 2 / 3, specificity = .75, PPV = .8, NPV = .6, accuracy = .7, F1 = 40 / 55, MCC = 250 / sqrt(25 * 30 * 20 * 25), kappa = .4)))
# Without a charted trial, sensitivity is not defined. Without any day, nothing is.
stopifnot(is.na(agreement_metrics(cbind(TP = 0, TN = 5, FP = 1, FN = 0))[1, "sensitivity"]),
          all(is.na(agreement_metrics(bootstrap_cells(hospitalization_cells(numeric(0), numeric(0), character(0)), 3)))))

# ---- agreement of the hospital rates in Analysis 6 -----------------------------------------
# The function is in the script, so only its definition is read. epiR gives no Pearson correlation.
a6_exprs <- parse(scripts[4])
a6_env <- new.env(parent = globalenv())
for (e in a6_exprs) if (is.call(e) && identical(e[[1]], quote(`<-`)) && is.call(e[[3]]) &&
                        identical(e[[3]][[1]], quote(`function`))) eval(e, a6_env)
# One-way random-effects ANOVA ICC: independent daily residuals give ICC near 0 (not ~0.33); clustered residuals give ICC ~0.5.
stopifnot(exists("anova_icc", envir = a6_env, inherits = FALSE))
set.seed(20270102)
ids_icc <- rep(seq_len(1000), each = 3)
indep_icc <- a6_env$anova_icc(rnorm(3000), ids_icc)
clust_icc <- a6_env$anova_icc(rep(rnorm(1000), each = 3) + rnorm(3000), ids_icc)
# Unbalanced clusters match exact one-way ANOVA MSB, MSW, and effective cluster size n0.
unbal_g <- rep(c("p1", "p2", "p3", "p4"), c(2, 5, 1, 4))
unbal_y <- c(1.0, 2.0, 4.0, 5.0, 6.0, 5.0, 4.0, 3.0, 0.5, 1.5, 1.0, 2.0)
aov_tab <- summary(aov(unbal_y ~ factor(unbal_g)))[[1]]
msb <- aov_tab["factor(unbal_g)", "Mean Sq"]; msw <- aov_tab["Residuals", "Mean Sq"]
n0 <- (length(unbal_y) - sum(c(2, 5, 1, 4)^2) / length(unbal_y)) / (4 - 1)
vp_exact <- max(0, (msb - msw) / n0)
unbal_icc <- a6_env$anova_icc(unbal_y, unbal_g)
one_day_icc <- a6_env$anova_icc(rnorm(50), seq_len(50))
stopifnot(is.finite(indep_icc$icc), indep_icc$icc < 0.05,
          is.finite(clust_icc$icc), clust_icc$icc > 0.40, clust_icc$icc < 0.60,
          abs(unbal_icc$icc - vp_exact / (vp_exact + msw)) < 1e-10,
          is.na(one_day_icc$icc))
# hospital_rates() preserves hospitals with observed eligible days even when they have no fitted BLUP, leaving adjusted values NA.
obs_3h <- data.frame(hospital_id = rep(c("H1", "H2", "H3"), each = 10), delivered = c(rep(1L, 6), rep(0L, 4), rep(1L, 4), rep(0L, 6), rep(1L, 8), rep(0L, 2)))
mock_model <- list(per_fit = list(list(reference = 0, hospitals = tibble::tibble(hospital_id = c("H1", "H2"), blup = c(0.3, -0.3), variance = c(0.04, 0.04)))))
rates_3h <- a6_env$hospital_rates("SAT", mock_model, obs_3h)
stopifnot(nrow(rates_3h) == 3L, setequal(rates_3h$hospital_id, c("H1", "H2", "H3")),
          rates_3h$n_eligible[rates_3h$hospital_id == "H3"] == 10L,
          rates_3h$n_delivered[rates_3h$hospital_id == "H3"] == 8L,
          is.na(rates_3h$blup[rates_3h$hospital_id == "H3"]),
          is.na(rates_3h$risk_adj_rate[rates_3h$hospital_id == "H3"]),
          all(is.finite(rates_3h$risk_adj_rate[rates_3h$hospital_id %in% c("H1", "H2")])))
# hospital_estimates() clusters residuals by patient_id when present (combining repeat admissions of the same patient).
set.seed(20270102)
rep_pat_df <- data.frame(
  patient_id = rep(paste0("P", 1:50), each = 2),
  hospitalization_id = seq_len(100),
  age = rnorm(100, 60, 10))
rep_pat_df$delivered <- rep(rbinom(50, 1, 0.5), each = 2)
rep_fit <- glm(delivered ~ age, binomial(), rep_pat_df)
est_pat <- a6_env$hospital_estimates(data.frame(age = 60))(rep_fit, rep_pat_df, function(r) 0)
est_hosp <- a6_env$hospital_estimates(data.frame(age = 60))(rep_fit, select(rep_pat_df, -patient_id), function(r) 0)
stopifnot(is.finite(est_pat$var_patient), est_pat$var_patient / est_pat$var_total > 0.8, is.na(est_hosp$var_patient))
# Missing patient_id falling back to hospitalization_id uses a separate namespace so matching raw strings never collide.
collide_df <- data.frame(patient_id = c("1001", NA_character_), hospitalization_id = c("2002", "1001"), stringsAsFactors = FALSE)
stopifnot(identical(patient_cluster_id(collide_df), c("p:1001", "h:1001")))
# Script 06 passes observed_days to hospital_rates(), and ABTRISE_second_round.R guards empty expected frames.
a6_code <- paste(readLines(scripts[4], warn = FALSE), collapse = "\n")
r2_code <- paste(readLines("code/ABTRISE_second_round.R", warn = FALSE), collapse = "\n")
invisible(parse("code/ABTRISE_second_round.R"))
stopifnot(grepl("hospital_rates(label, model, observed_days)", a6_code, fixed = TRUE),
          grepl("if (nrow(expected))", r2_code, fixed = TRUE))
if (requireNamespace("epiR", quietly = TRUE)) {
  rates <- data.frame(algorithm = c(2, 5, 9), flowsheet = c(4, 5, 6))                       # trials on 10 days, 3 hospitals
  days <- data.frame(hospital_id = rep(c("A", "B", "C"), each = 10), SAT_eligible = 1L,
                     algorithm = unlist(lapply(rates$algorithm, function(k) rep(1:0, c(k, 10 - k)))),
                     flowsheet = unlist(lapply(rates$flowsheet, function(k) rep(1:0, c(k, 10 - k)))))
  invisible(capture.output(agreement <- a6_env$run_a6_ccc("SAT", "algorithm", "flowsheet", "SAT_eligible", data = days)$ccc))
  stopifnot(all.equal(agreement$pearson_r, cor(rates$algorithm, rates$flowsheet)),
            all.equal(agreement$CCC, agreement$pearson_r * agreement$cb_coef))               # Lin: CCC = r * Cb
}

# ---- the 2x2 table of each hospital in Analysis 2 (D-91) -----------------------------------
# Eight days in three hospitals. Hospital B charts no trial: it keeps its row, with TP and FN of 0.
site_days <- data.frame(hospital_id = c("C", "C", "A", "A", "A", "B", "B", "C"), hospitalization_id = c(1, 1, 2, 2, 3, 4, 5, 1),
                        ref = c(1, 0, 1, 1, 0, 0, 0, 1), idx = c(1, 1, 0, 1, 0, 1, 0, 1))
CELLS <- c("TP", "TN", "FP", "FN")
by_hospital <- hospital_cells(site_days$ref, site_days$idx, site_days$hospital_id, site_days$hospitalization_id)
stopifnot(identical(names(by_hospital), c("hospital_id", "n_hospitalizations", CELLS, "n_pairs")),
          identical(by_hospital$hospital_id, c("A", "B", "C")), by_hospital$n_hospitalizations == c(2, 2, 1),
          unlist(by_hospital[1, CELLS]) == c(1, 1, 0, 1), unlist(by_hospital[2, CELLS]) == c(0, 1, 1, 0),
          unlist(by_hospital[3, CELLS]) == c(2, 0, 1, 0), by_hospital$n_pairs == c(3, 2, 3),
          colSums(by_hospital[CELLS]) == colSums(day_cells(site_days$ref, site_days$idx)))       # the hospitals add up to the site
# A site that names no hospital is one row. Without a day there is no row.
no_name <- hospital_cells(site_days$ref, site_days$idx, rep(NA_character_, 8), site_days$hospitalization_id)
stopifnot(nrow(no_name) == 1, is.na(no_name$hospital_id), no_name$n_hospitalizations == 5, no_name$n_pairs == 8,
          nrow(hospital_cells(numeric(0), numeric(0), character(0), character(0))) == 0)

# ---- counts by whole day, for the coordinating center ------------------------------------------
# The full grid: a day that nobody has is a row with the count 0. Step 07 merges small neighbours (code/helper/disclosure.py).
stays <- data.frame(arm = rep(c("Both", "Neither"), c(3, 4)), ICU_LOS = c(1, 1, 3, 2, 4, 5, 90))
counted <- counts_by_group(stays, "ICU_LOS", "arm", range_grid("whole", 1:5))
stopifnot(identical(names(counted), c("group", "from", "to", "n")), identical(as.character(counted$group), rep(c("Both", "Neither"), each = 5)),
          counted$from == c(1:5, 1:5), identical(counted$to, rep(c(1, 2, 3, 4, NA), 2)),          # the last range is open: 5 days or more
          counted$n == c(2, 0, 1, 0, 0, 0, 1, 0, 1, 2), sum(counted$n) == nrow(stays))
# A value outside the grid, or one that is not a whole number, stops the count.
stopifnot(inherits(try(counts_by_group(transform(stays, ICU_LOS = ICU_LOS + .5), "ICU_LOS", "arm", range_grid("whole", 1:5)), silent = TRUE), "try-error"),
          inherits(try(counts_by_group(stays, "ICU_LOS", "arm", range_grid("whole", 2:5)), silent = TRUE), "try-error"),
          inherits(try(counts_by_group(stays, "ICU_LOS", "arm", range_grid("whole", 1:5, end = 5)), silent = TRUE), "try-error"))

cat("Synthetic outcome models passed\n")
