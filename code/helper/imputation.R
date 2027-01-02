# Multiple imputation of missing covariates: the main analysis of the plan. Complete rows are the sensitivity.
#
# Only covariates are filled. Exposures and outcomes help to predict them, as they must (White, Royston
# and Wood 2011, PMID 21225900), but a missing exposure or outcome stays missing and its row leaves the model.
# Without any gap there is one copy, and the result is the complete-row model.
#
# Why, with sources (PMID):
#   - Leaving the outcome out of the imputation pulls the estimates toward no effect (White 2011, PMID 21225900).
#   - A survival time enters as the event and the cumulative hazard at that time, one for each kind of event
#     (White 2009, PMID 19452569; Bonneville 2022, PMID 35658734).
#   - The days of one patient belong together. The mean of the patient's other days stands for that, and the
#     day's own value stays out (Grund 2026, PMID 41772292; Huque 2018, PMID 30541455).

N_IMPUTATIONS <- 20      # White 2011 (PMID 21225900): at least as many as the percentage of incomplete rows
IMPUTATION_SEED <- 20261231

# The targets with gaps that can be filled. A column with one value or none gives nothing to impute from. It keeps
# its gaps, and check_covariates() leaves it out of the models.
to_fill <- function(data, targets) {
  targets[vapply(data[targets], function(v) anyNA(v) && n_distinct(v, na.rm = TRUE) > 1, logical(1))]
}

# Copies of `data` in which the gaps of `targets` are filled.
fill_gaps <- function(data, targets, predictors, copies, seed) {
  gaps <- to_fill(data, targets)
  if (!length(gaps)) return(rep(list(data), copies))
  model_data <- data[union(targets, intersect(predictors, names(data)))] %>%
    mutate(across(where(is.character), factor)) %>%
    select(where(~ n_distinct(.x, na.rm = TRUE) > 1))
  # Nothing else varies, so nothing predicts the gap: a random draw from the observed values.
  if (ncol(model_data) < 2) {
    set.seed(seed)
    return(lapply(seq_len(copies), function(i) {
      v <- data[[gaps]]
      data[[gaps]][is.na(v)] <- sample(v[!is.na(v)], sum(is.na(v)), replace = TRUE)
      data
    }))
  }
  # mice would leave a covariate unfilled when it nearly determines another one. Its ridge penalty handles that.
  # nnet.MaxNWts = 5000 raises mice.impute.polyreg's 1500-weight cap when imputing icu_type across large hospital systems.
  filled <- suppressWarnings(mice::mice(model_data, m = copies, maxit = 5, seed = seed, printFlag = FALSE,
                                        remove.collinear = FALSE, nnet.MaxNWts = 5000))
  if (anyNA(mice::complete(filled, 1)[gaps])) stop("Imputation left gaps in: ", paste(gaps, collapse = ", "))
  lapply(seq_len(copies), function(i) {
    data[gaps] <- mice::complete(filled, i)[gaps]
    data
  })
}

PATIENT_TARGETS <- c("age", "sex", "CCI", "SOFA_bl", "FiO2_bl", "PEEP_bl", "vaso_bl", "sedation_bl", "icu_type")
PATIENT_PREDICTORS <- c("SAT_prop_final_primary", "SBT_prop_final_2min",
                        "SAT_prop_final_primary_landmark", "SBT_prop_final_2min_landmark",
                        "SAT_eligible_landmark", "SBT_eligible_landmark",
                        "alive_28d", "VFD_28", "event_fg",
                        "hazard_extubated", "hazard_competing", "ICU_LOS", "died_or_hospice", "SOFA_mean", "FiO2_mean", "PEEP_mean", "hospital_id")

# A survival time predicts through the event and the cumulative hazard at that time (Nelson-Aalen), one for each kind
# of event, as White and Royston (2009) and Bonneville (2022) recommend over the time itself.
add_hazards <- function(hosp) {
  hazard <- function(event) {
    curve <- survfit(Surv(hosp$time_fg, hosp$event_fg == event) ~ 1, timefix = FALSE)
    curve$cumhaz[match(hosp$time_fg, curve$time)]
  }
  if (all(is.na(hosp$event_fg))) return(hosp)
  mutate(hosp, hazard_extubated = hazard("extubated"), hazard_competing = hazard("competing"))
}

DAY_TARGETS <- c("SOFA_prior", "FiO2_prior", "PEEP_prior", "sedation_prior")
DAY_PREDICTORS <- c("vent_day", "NEE_prior", "SAT_eligible", "SBT_eligible", "SAT_delivered_primary",
                    "SBT_delivered_2min", "extub_live", "ended_today", "age", "SOFA_bl", "FiO2_bl", "PEEP_bl",
                    "other_days_SOFA", "other_days_FiO2", "other_days_PEEP", "hospital_id")

# The day after the intubation: its prior-day values are the values at time zero.
MEASURED_TWICE <- c(SOFA_prior = "SOFA_bl", FiO2_prior = "FiO2_bl", PEEP_prior = "PEEP_bl", sedation_prior = "sedation_bl")
copy_time_zero <- function(days) {
  first <- as.Date(days$icu_day_date) - 1 == as.Date(days$vent_start_date)
  for (name in names(MEASURED_TWICE)) {
    gap <- first & is.na(days[[name]])
    days[[name]][gap] <- days[[MEASURED_TWICE[name]]][gap]
  }
  days
}

# The mean of a patient's other days. It stands for what the days of one patient have in common, because mice itself
# treats the days as independent. The day's own value stays out: a mean that includes it gives biased imputations
# (Grund, Ludtke and Robitzsch 2026).
mean_of_others <- function(v) {
  charted <- !is.na(v)
  others <- (sum(v[charted]) - if_else(charted, v, 0)) / (sum(charted) - charted)
  if_else(is.finite(others), others, NA_real_)
}

# The imputed copies both levels share: list(patients = , days = ), one element per copy.
impute_covariates <- function(hosp, days) {
  copies <- if (length(to_fill(hosp, PATIENT_TARGETS)) || length(to_fill(days, DAY_TARGETS))) N_IMPUTATIONS else 1
  patients <- lapply(fill_gaps(add_hazards(hosp), PATIENT_TARGETS, PATIENT_PREDICTORS, copies, IMPUTATION_SEED), add_icu_indicators)

  # A day takes the patient's values of the same copy.
  days <- days %>% group_by(hospitalization_id) %>%
    mutate(other_days_SOFA = mean_of_others(SOFA_prior), other_days_FiO2 = mean_of_others(FiO2_prior),
           other_days_PEEP = mean_of_others(PEEP_prior)) %>%
    ungroup()
  from_patient <- c(PATIENT_TARGETS, ICU_INDICATORS)
  filled_days <- lapply(seq_len(copies), function(i) {
    d <- days %>% select(-any_of(from_patient)) %>%
      left_join(select(patients[[i]], hospitalization_id, all_of(from_patient)), by = "hospitalization_id")
    fill_gaps(copy_time_zero(d), DAY_TARGETS, DAY_PREDICTORS, 1, IMPUTATION_SEED + i)[[1]]
  })
  cat("Imputed copies of the covariates:", copies, if (copies == 1) "(nothing is missing)", "\n")
  cat("Copies fitted at the same time:", min(N_CORES, copies), "(code/helper/models.R; ABTRISE_CORES sets it)\n\n")
  list(patients = patients, days = filled_days)
}
