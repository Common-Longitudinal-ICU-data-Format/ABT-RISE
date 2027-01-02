# Sensitivity analyses beyond the analysis plan v8, and one shared summary.
#
# None of these replaces a model of the plan. ABTRISE_345_outcomes_c.R calls them in
# section 4.7. tests/test_outcomes.R checks them on synthetic data.
#
# Why, with sources (PMID):
#   - Landmark. A proportion of days with a trial is known only after the follow-up has begun, so patients who
#     are ventilated longer look more treated: immortal time (Hernan 2016, PMID 27237061; Jones 2016, PMID 27546771).
#     Counting the exposure up to a landmark and starting the follow-up there removes it, at a cost in power
#     (Dafni 2011, PMID 21586725; Mi 2016, PMID 27350312).
#   - Ventilator-free days are counted from the last liberation, need 48 hours off the ventilator and are 0 after
#     a death by day 28 (Yehya 2019, PMID 31034248; Schoenfeld 2002, PMID 12163791).
#   - A discharge to hospice counts with the deaths: it tracks 30-day mortality better than in-hospital death
#     alone (Prescott 2025, PMID 40202753; Law 2024, PMID 38819826; Kozar 2014, PMID 24553529).
#   - The daily states on and off the ventilator follow the Aalen-Johansen estimate (Hajage 2025, PMID 40315144).
#
# File 2 columns used here (step 05):
#   <exposure>_28d, <exposure>_landmark   delivery counted over the whole VFD period,
#                                         or up to landmark_hours after intubation
#   death_28d_linked, VFD_28_linked       death by the recorded death time (the plan)
#   death_28d_disposition, VFD_28_disposition   expired discharge (shared with CLIF Compass)
#                                         In both, a discharge to hospice counts as a death.
#   <endpoint>_deaths_only                the same without the discharges to hospice
#   liberation_event, liberation_time     final sustained liberation, death or censoring
#   index_imv_hours, landmark_hours

ADJUSTMENT <- c("no_sat", "no_sbt", "age", "sex", "CCI")

# ---- data ---------------------------------------------------------------------

# One row per hospitalization, with the exposure of one window and the outcome of
# one endpoint under the plain names the models use. Incomplete rows are dropped.
exposure_data <- function(x, window = "28d", endpoint = "linked") {
  suffix <- paste0("_", window)
  exposures <- grep(paste0("^(SAT|SBT)_(prop_final_|eligible).*", suffix, "$"), names(x), value = TRUE)
  if (!length(exposures)) stop("File 2 has no exposure columns for the window '", window, "': run step 05 again")
  for (name in exposures) x[[sub(paste0(suffix, "$"), "", name)]] <- x[[name]]

  x$death_28d <- x[[paste0("death_28d_", endpoint)]]
  x$VFD_28    <- x[[paste0("VFD_28_", endpoint)]]
  # No eligible day is not the same as no delivery on eligible days.
  x$no_sat <- as.integer(x$SAT_eligible == 0)
  x$no_sbt <- as.integer(x$SBT_eligible == 0)

  needed <- c("SAT_prop_final_primary", "SBT_prop_final_2min", ADJUSTMENT, "hospital_id", "death_28d", "VFD_28")
  x[complete.cases(x[needed]), , drop = FALSE]
}

landmark_days <- function(x) {
  hours <- unique(x$landmark_hours)
  if (length(hours) != 1) stop("File 2 needs one landmark_hours value: run step 05 again")
  hours / 24
}

# Patients still on the index ventilation and under follow-up at the landmark.
# Their exposure is counted up to the landmark only, so it cannot follow the outcome.
landmark_cohort <- function(x, endpoint = "linked") {
  days <- landmark_days(x)
  d <- exposure_data(x, "landmark", endpoint)
  d[which(d$index_imv_hours > 24 * days & d$liberation_time > days), , drop = FALSE]
}

# The episode models of the plan, asked again from the landmark (D-88). Only patients still on the first ventilation
# at the landmark are followed, their trials are counted up to it, and the clock of Analysis 3 starts there, so the
# exposure cannot follow the outcome. The rows keep the names of the plan's models. no_sat and no_sbt mark the
# patients without an eligible day before the landmark: that is not the same as no trial on eligible days.
LANDMARK_OPPORTUNITY <- c("no_sat", "no_sbt")
at_landmark <- function(patients) {
  days <- landmark_days(patients)
  patients %>%
    filter(index_imv_hours > 24 * days, time_fg > days) %>%
    mutate(SAT_prop_final_primary = SAT_prop_final_primary_landmark, SBT_prop_final_2min = SBT_prop_final_2min_landmark,
           no_sat = as.integer(SAT_eligible_landmark == 0), no_sbt = as.integer(SBT_eligible_landmark == 0),
           time_fg = time_fg - days,
           # The ICU stay from the landmark, in whole days: any time in the ICU on a day is one (D-94). The days before the
           # landmark are the same for everyone here, and would pull the ratio toward 1.
           ICU_LOS = if_else(ICU_LOS_after_landmark > 0, as.integer(ceiling(ICU_LOS_after_landmark)), NA_integer_))
}

# ---- models -------------------------------------------------------------------

# The model terms that vary in these data. A constant term cannot be estimated.
varying_terms <- function(d, terms) {
  terms[vapply(d[terms], function(v) length(unique(v)) > 1L, logical(1))]
}

# One row saying why a model was not fitted, in the columns of a fitted model.
unavailable <- function(d, scale, reason) {
  tibble::tibble(term = NA_character_, estimate = NA_real_, conf.low = NA_real_, conf.high = NA_real_,
                 p.value = NA_real_, n = nrow(d), n_hospitals = n_distinct(d$hospital_id),
                 scale = scale, reason = reason)
}

# Adjusted mean difference in VFD-28, in days. Survivors with zero days stay in.
# Standard errors: clustered by hospital (HC1, t with hospitals - 1 degrees of
# freedom), or HC3 when there is one hospital or clustering is switched off.
days_model <- function(d, terms, clustered) {
  rhs <- varying_terms(d, terms)
  if (!length(rhs) || n_distinct(d$VFD_28) < 2)
    return(unavailable(d, "days", "No variation in outcomes or predictors"))
  fit <- lm(reformulate(rhs, "VFD_28"), data = d)
  if (df.residual(fit) <= 0) return(unavailable(d, "days", "No residual degrees of freedom"))

  hospitals <- length(unique(d$hospital_id))
  by_hospital <- clustered && hospitals > 1
  variance <- if (by_hospital) sandwich::vcovCL(fit, cluster = d$hospital_id, type = "HC1") else
    sandwich::vcovHC(fit, type = "HC3")
  df <- if (by_hospital) hospitals - 1 else df.residual(fit)

  se <- sqrt(diag(variance))
  estimate <- coef(fit)[names(se)]
  margin <- qt(.975, df) * se
  tibble::tibble(term = names(se), estimate = unname(estimate), std.error = unname(se),
                 statistic = estimate / se, p.value = 2 * pt(-abs(estimate / se), df),
                 conf.low = estimate - margin, conf.high = estimate + margin,
                 n = nrow(d), n_hospitals = hospitals, scale = "days",
                 variance = if (by_hospital) "hospital HC1" else "HC3")
}

# Odds of death within 28 days, with a hospital random intercept when there are several hospitals. fit_model()
# (models.R) checks for separation, as in the models of the plan: an infinite odds ratio is reported as not estimable.
mortality_model <- function(d, name, exposures, clustered) {
  fitted <- fit_model(paste0("A4_mortality_28d_", name), "logistic", "death_28d", exposures, ADJUSTMENT, d, hospital = clustered)
  mutate(fitted$tidy, scale = "odds ratio", n = fitted$n, n_hospitals = fitted$n_hospitals)
}

# The three views of one data set: days in everyone, odds of death, days in survivors.
analyse_vfd <- function(d, name, sat = "SAT_prop_final_primary", sbt = "SBT_prop_final_2min", clustered = TRUE) {
  d <- d[complete.cases(d[c(sat, sbt)]), , drop = FALSE]
  terms <- c(sat, sbt, ADJUSTMENT)
  list(overall   = days_model(d, terms, clustered),
       mortality = mortality_model(d, name, c(sat, sbt), clustered),
       survivors = days_model(d[d$death_28d == 0, , drop = FALSE], terms, clustered))
}

# Fine-Gray model of final sustained liberation after the landmark, death competing.
# The clock starts at the landmark. The curve is in days from intubation.
liberation_model <- function(x) {
  start <- landmark_days(x)
  d <- landmark_cohort(x, endpoint = "disposition")
  d <- d[!is.na(d$liberation_event), , drop = FALSE]
  d$liberation_event <- factor(d$liberation_event, levels = c("censored", "extubated", "died"))
  d$followup <- d$liberation_time - start
  d$cluster_id <- if (n_distinct(d$hospital_id) > 1) d$hospital_id else d$hospitalization_id

  terms <- varying_terms(d, c("SAT_prop_final_primary", "SBT_prop_final_2min", ADJUSTMENT))
  if (!length(terms) || !any(d$liberation_event == "extubated")) {
    return(list(tidy = unavailable(d, "subdistribution hazard ratio", "No liberation events or predictors"),
                curve = data.frame(day = NA_real_, extubated = NA_real_, died = NA_real_), n = nrow(d)))
  }
  weighted <- finegray(reformulate(c(terms, "cluster_id"), "Surv(followup, liberation_event)"),
                       data = d, etype = "extubated")
  # coxph() warns when a hazard ratio is infinite or iterations fail to converge. Benign warnings do not discard the fit.
  tidy <- tryCatch(
    withCallingHandlers(
      broom::tidy(coxph(reformulate(terms, "Surv(fgstart, fgstop, fgstatus)"),
                        data = weighted, weights = fgwt, cluster = cluster_id, ties = "breslow"),
                  conf.int = TRUE, exponentiate = TRUE),
      warning = function(w) {
        if (grepl("Ran out of iterations|may be infinite|converge", conditionMessage(w), ignore.case = TRUE))
          stop(conditionMessage(w))
        invokeRestart("muffleWarning")
      }),
    error = function(e) unavailable(d, "subdistribution hazard ratio", conditionMessage(e)))

  incidence <- survfit(Surv(followup, liberation_event) ~ 1, data = d, se.fit = FALSE)
  curve <- daily_probabilities(incidence, seq_len(floor(28 - start)), c("extubated", "died"))
  curve$day <- curve$day + start
  list(tidy = tidy, curve = curve, n = nrow(d))
}

# Probability of each state on each whole day. Never exports an individual transition time.
daily_probabilities <- function(fit, days, states) {
  at <- summary(fit, times = days)
  out <- data.frame(day = at$time)
  for (state in states) out[[state]] <- at$pstate[, match(state, fit$states)]
  out
}

# Aalen-Johansen probabilities of being on IMV, off IMV or dead, with returns to IMV.
# NA at a site where no transition was observed: there is nothing to estimate.
state_probabilities <- function(states) {
  if (!any(states$event != "censored"))
    return(data.frame(day = 1:28, imv = NA_real_, off = NA_real_, dead = NA_real_))
  states$state <- factor(states$state, levels = c("imv", "off", "dead"))
  states$event <- factor(states$event, levels = c("censored", "imv", "off", "dead"))
  fit <- survfit(Surv(start, stop, event) ~ 1, data = states, id = hospitalization_id, istate = state,
                 se.fit = FALSE)
  daily_probabilities(fit, 1:28, c("imv", "off", "dead"))
}

# ---- descriptive --------------------------------------------------------------

# Ranges for counting patients, the same at every site: the coordinating center adds their counts up and gets the median
# and the quartiles of all patients, which it cannot get from those of the sites (as CLIF-epi-of-sedation does,
# code/_table1_schema.py, Apache 2.0).
#   scale   "whole" for whole numbers, both ends included; "continuous" for from <= value < to
#   starts  the first value of each range
#   end     the last possible value, which the last range holds. NA: the last range is open
range_grid <- function(scale, starts, end = NA_real_) {
  ends <- if (scale == "whole") c(starts[-1] - 1, end) else c(starts[-1], end)
  data.frame(scale = scale, from = as.numeric(starts), to = as.numeric(ends))
}

# The number of values in each range. Every range has a row, also with the count 0. Step 07 merges neighbours with few
# patients before the table leaves the site (code/helper/disclosure.py).
count_in_ranges <- function(values, grid) {
  values <- values[!is.na(values)]
  last <- grid$to[nrow(grid)]
  stopifnot("A value is not a whole number" = grid$scale[1] != "whole" || all(values == floor(values)),
            "A value lies outside the ranges" = all(values >= grid$from[1]) && (is.na(last) || all(values <= last)))
  data.frame(from = grid$from, to = grid$to, n = tabulate(findInterval(values, grid$from), nrow(grid)))
}

counts_by_group <- function(data, value, group, grid)
  bind_rows(lapply(split(data[[value]], data[[group]], drop = TRUE), count_in_ranges, grid), .id = "group")

VFD_DAYS <- range_grid("whole", 0:28, end = 28)
ICU_STAY_DAYS <- range_grid("whole", 1:31)          # the last range is every stay above 30 days (D-95)

# Delivery among eligible days, by ventilator day. NA when no day was eligible.
summarise_delivery_by_day <- function(df) {
  rate <- function(delivered, eligible) {
    days <- which(eligible == 1)
    if (!length(days)) return(NA_real_)
    round(100 * mean(delivered[days]), 1)
  }
  df %>% group_by(vent_day) %>%
    summarise(n_days = n(), n_SAT_eligible = sum(SAT_eligible), n_SBT_eligible = sum(SBT_eligible),
              rate_SAT_primary  = rate(SAT_delivered_primary, SAT_eligible),
              rate_SAT_modified = rate(SAT_delivered_modified, SAT_eligible),
              rate_SBT_2min     = rate(SBT_delivered_2min, SBT_eligible),
              rate_SBT_5min     = rate(SBT_delivered_5min, SBT_eligible), .groups = "drop")
}
