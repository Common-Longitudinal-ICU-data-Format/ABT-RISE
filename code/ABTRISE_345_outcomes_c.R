# =============================================================================
# ABT-RISE: Site-Level Analysis Script 3 of 4
# ANALYSES 3, 4, 5 -- Construct Validity Outcomes
#
# SCRIPTS IN THIS SERIES:
#   ABTRISE_01_setup_c.R          -- run directly to review data quality
#   ABTRISE_02_criterion_c.R
#   ABTRISE_345_outcomes_c.R      <- YOU ARE HERE
#   ABTRISE_06_benchmarking_c.R
#
# HOW TO RUN:
#   Open this file and click Source. Setup runs automatically.
#
# HOW THE MODELS ARE FITTED:
#   Every model goes through fit_model() in code/helper/models.R. It chooses the covariates
#   this site can estimate, fits each imputed copy, pools with Rubin's rules and keeps a record.
#   A model that cannot be fitted leaves empty estimates and its reason; the script goes on.
#   In every coefficient file: estimate and its limits are ratios (OR, HR, sHR, IRR),
#   std.error and log_estimate are on the log scale.
#
# ANALYSIS 3: Time to extubation (primary construct validity)
#   3.2  Discrete-time logistic regression (PRIMARY)
#   3.3  Cause-specific Cox -- secondary
#   3.4  Fine-Gray subdistribution hazard -- co-primary (the file names still say secondary)
# ANALYSIS 4: VFD-28 two-part model (the plan replaces ZINB by it)
#   4.1  Part 1: mixed-effects logistic (alive at 28 days: no death and no discharge to hospice)
#   4.2  Part 2: mixed-effects negative binomial (VFDs among survivors)
# ANALYSIS 5: index ICU admission LOS, and in-hospital death or hospice discharge
#   5.1  ICU LOS: zero-truncated negative binomial
#   5.2  Mortality: mixed-effects logistic
#
# ADJUSTMENT:
#   Daily models (3.2, 3.3): prior-day SOFA, FiO2, PEEP, sedation, vasopressor + age, sex, CCI + ICU type
#   Episode models (3.4, 4, 5): the same measures at time zero + age, sex, CCI + ICU type
#
# SENSITIVITIES:
#   .S       other definitions of the trials: S1 and S2 of the plan, S3 to S7 of the rules document, S9 of the PI,
#            S10 and S11 of the team and the PI, S12 to S14 of the PI (docs/outcomes.md). S8 has a rate and no model (D-76)
#   3.C      other rules for the end of the first ventilation, each with one change (D-74)
#   .D       deaths only: a discharge to hospice is not a death (Analyses 4 and 5)
#   5.C      complete rows instead of imputed covariates
#   5.M      episode means instead of time-zero values
#   3.K      the known-effect test of the daily model: four narrower comparisons (D-87). Proposed, for review
#   5.L      the episode models from the landmark (D-88). Proposed as the main episode analysis, for review
#   5.F      every definition of the trials side by side: one table and one figure (D-90)
#   6        age under 65
#   3.7, 4.6, 5.5  no hospital term, for the adjustment figure of Section 7
#   4.7      beyond the plan: code/helper/outcomes.R
#
# WHAT THIS SCRIPT PRODUCES:
#   A3_tte_outcomes/, A4_VFD_outcomes/, A5_mort_outcomes/  models/, tables/, figures/
#   diagnostics/  model_specs_a345.csv, covariate_checks_a345.csv, model_vcov_a345.csv,
#                 exclusion_waterfall_a345.csv, fig_adj_comparison.png (+ data), session_info_a345.txt
#
# WHY, WITH SOURCES (PMID): code/helper/models.R (the models), code/helper/imputation.R (missing covariates),
#   code/helper/plan.R (the events) and code/helper/first_extubation.py (the clinical rules of Analysis 3).
#   The day-level models adjust for the values of the day before. An earlier trial can change those values,
#   so the estimate is the association of one day's trial, not the effect of a sequence of trials
#   (Robins 2000, PMID 10955408).
#
# COORDINATING CENTER: Rush
# =============================================================================

# --- Load setup (runs Sections 0-2 automatically) ----------------------------
source(here::here("code", "ABTRISE_01_setup_c.R"))
clear_records()

# =============================================================================
# SHARED BY ANALYSES 3 TO 5
# =============================================================================

DAY_EXPOSURES     <- c("SAT_delivered_primary", "SBT_delivered_2min")
EPISODE_EXPOSURES <- c("SAT_prop_final_primary", "SBT_prop_final_2min")

# DAY_ALTERNATIVES, EPISODE_ALTERNATIVES and UNKNOWN_DAYS, the other definitions, are in code/helper/plan.R.

# --- The models of the plan ---------------------------------------------------
# `days` and `patients` are one data set or the list of imputed copies.
# Daily A3 models adjust for each exposure's eligibility column (ELIGIBLE_DAYS) so delivery estimates
# contrast delivered vs eligible-not-delivered days rather than pooling ineligible days into the reference.

fit_discrete_time <- function(name, days, exposures = DAY_EXPOSURES, ...)
  fit_model(name, "logistic", "extub_live", exposures,
            c(unname(ELIGIBLE_DAYS[exposures]), covariates_day), days, also = "ns(vent_day, df = 3)", ...)

fit_cox <- function(name, days, exposures = DAY_EXPOSURES)
  fit_model(name, "cox", "extub_live", exposures,
            c(unname(ELIGIBLE_DAYS[exposures]), covariates_day), days, response = "Surv(tstart, tstop, extub_live)")

# No hospital term at any site (plan): crr() cannot fit one.
fit_fine_gray <- function(name, patients, covariates = covariates_episode)
  fit_model(name, "finegray", "event_fg", EPISODE_EXPOSURES, covariates, patients, response = "Surv(time_fg, event_fg)")

fit_alive <- function(name, patients, exposures = EPISODE_EXPOSURES, covariates = covariates_episode, outcome = "alive_28d", ...)
  fit_model(name, "logistic", outcome, exposures, covariates, patients, ...)

# Not zero-truncated: a survivor can have no ventilator-free day.
fit_vfd <- function(name, patients, exposures = EPISODE_EXPOSURES, covariates = covariates_episode, ...)
  fit_model(name, "nb", "VFD_28", exposures, covariates, survivors(patients), ...)

# Zero-truncated: with_los() keeps patients with positive index ICU LOS (rounded up to whole days, starting at 1).
fit_los <- function(name, patients, exposures = EPISODE_EXPOSURES, covariates = covariates_episode, ...)
  fit_model(name, "ztnb", "ICU_LOS", exposures, covariates, patients, per_fit = dispersion, ...)

fit_mortality <- function(name, patients, exposures = EPISODE_EXPOSURES, covariates = covariates_episode,
                          outcome = "died_or_hospice", ...)
  fit_model(name, "logistic", outcome, exposures, covariates, patients, ...)

# --- Small tools --------------------------------------------------------------

each_copy <- function(data, change) if (is.data.frame(data)) change(data) else lapply(data, change)
survivors <- function(patients) each_copy(patients, function(d) filter(d, alive_28d == 1))
under_65  <- function(data) each_copy(data, function(d) filter(d, age_u65 == 1))

# Pearson chi-square per degree of freedom; the mean over the imputed copies.
dispersion <- function(fit, ...) sum(residuals(fit, type = "pearson")^2) / df.residual(fit)
mean_dispersion <- function(model) if (length(model$per_fit)) mean(unlist(model$per_fit)) else NA_real_
dispersion_flag <- function(value) case_when(
  is.na(value) ~ "not available", value > 2 ~ "HIGH -- investigate",
  value > 1.5 ~ "MODERATE -- structurally expected in ICU LOS", TRUE ~ "ok")

# The coefficients of one model with the columns every coefficient file has. n_hospitals counts the rows of the model.
# hospital_variance is the variance of the random intercept, or theta of the gamma frailty in the Cox model.
coefficients_of <- function(fitted, ...) {
  mutate(fitted$tidy, model = fitted$name, n = fitted$n, single_hosp = fitted$n_hospitals < 2, n_hospitals = fitted$n_hospitals,
         hospital_variance = fitted$hospital_variance, hospital_icc = hospital_icc(fitted), ...)
}

# The SAT and SBT rows of a model, labelled for a figure. They carry the name of the model, its rows and its
# hospitals, so that the coordinating center can combine the files of the sites without another file.
exposure_rows <- function(model, ...) {
  coefficients_of(model) %>%
    filter(str_detect(term, "^S[AB]T_")) %>%
    mutate(trial = str_sub(term, 1, 3),
           est_label = if_else(is.na(estimate), "not fitted",
                               sprintf("%.2f (%.2f–%.2f)", estimate, conf.low, conf.high)), ...)
}

delivery_group <- function(sat, sbt) {
  factor(case_when(sat > 0 & sbt > 0 ~ "Both", sat > 0 ~ "SAT only", sbt > 0 ~ "SBT only", TRUE ~ "Neither"),
         levels = c("Neither", "SAT only", "SBT only", "Both"))
}

# Patients of the main model, and how many of them have every covariate charted.
log_analysis <- function(waterfall, analysis, file, model, complete, n_before, extra = "") {
  patients <- function(m) n_distinct(m$data$hospitalization_id)
  waterfall %>%
    log_step(paste0("5_main_model_", analysis), file, patients(model), n_before - patients(model),
             paste0(analysis, ": exposure or outcome not known", extra, "; missing covariates are imputed")) %>%
    log_step(paste0("5_complete_case_", analysis), file, patients(complete), n_before - patients(complete),
             paste0(analysis, ": complete rows, the sensitivity of Section 5.C"))
}

# Three models side by side for SAT and SBT.
forest_A3 <- function(discrete, cox, fine_gray, title, caption, main_label) {
  models <- c(main_label, "Cause-Specific\nCox", "Fine-Gray\nSubdist.")
  rows <- bind_rows(exposure_rows(discrete, label = models[1]), exposure_rows(cox, label = models[2]),
                    exposure_rows(fine_gray, label = models[3])) %>%
    mutate(label = factor(label, levels = models))
  ggplot(rows, aes(x = estimate, xmin = conf.low, xmax = conf.high, y = label, color = trial)) +
    geom_vline(xintercept = 1, linetype = "dashed", color = "gray50", linewidth = 0.6) +
    geom_errorbarh(height = 0.2, linewidth = 0.8) +
    geom_point(size = 3) +
    geom_text(aes(label = est_label), vjust = -1, size = 3) +
    facet_wrap(~ trial, ncol = 1) +
    scale_color_manual(values = clr_trial) +
    scale_x_log10() +
    labs(title = title, subtitle = "OR (discrete-time) | HR (Cox) | sHR (Fine-Gray) with 95% CI",
         x = "Effect Estimate (OR or HR; log scale; reference = 1)", y = NULL, caption = caption) +
    theme_abtrise() +
    theme(legend.position = "none")
}

# Two outcomes side by side for SAT and SBT (Analyses 4 and 5).
two_panels <- function(first, second, panels, title, subtitle, caption) {
  rows <- bind_rows(exposure_rows(first, panel = panels[1]), exposure_rows(second, panel = panels[2]))
  ggplot(rows, aes(x = estimate, xmin = conf.low, xmax = conf.high, y = trial, color = trial)) +
    geom_vline(xintercept = 1, linetype = "dashed", color = "gray50", linewidth = 0.6) +
    geom_errorbarh(height = 0.25, linewidth = 0.9) +
    geom_point(size = 4) +
    geom_text(aes(label = est_label), vjust = -1.2, size = 3.2) +
    facet_wrap(~ panel, ncol = 2, scales = "free_x") +
    scale_color_manual(values = clr_trial) +
    scale_x_log10() +
    labs(title = title, subtitle = subtitle, x = "Effect Estimate (log scale; reference = 1)", y = NULL, caption = caption) +
    theme_abtrise() +
    theme(legend.position = "none")
}

# --- Data ---------------------------------------------------------------------

# ICU LOS as a whole number of days: any positive time in the ICU is at least 1 bed day (matches at_landmark()).
n_los_noninteger <- sum(df_hosp$ICU_LOS != floor(df_hosp$ICU_LOS), na.rm = TRUE)
df_patients <- df_hosp %>%
  mutate(ICU_LOS = if_else(ICU_LOS > 0, as.integer(ceiling(ICU_LOS)), NA_integer_))

# One row per patient and ventilator day, up to the first extubation, death or day 28 (both vent_day and elapsed days <= 28).
# Extubation is allowed on the day of the SAT or SBT, so that day is the last row.
# Event: extub_live. An extubation followed by death or a discharge to hospice within 48 hours ends the
# rows but is no event, and every other end of the ventilation is censoring here (code/helper/plan.R).
# Fine-Gray handles the competing events.
df_dt <- df_pp %>%
  filter(as.numeric(as.Date(icu_day_date) - as.Date(vent_start_date)) <= 28) %>%
  group_by(hospitalization_id) %>%
  filter(vent_day <= min(vent_day[extubation_day == 1 | died_today == 1], 28, na.rm = TRUE)) %>%
  ungroup() %>%
  mutate(tstart = vent_day - 1, tstop = vent_day)

imputed <- impute_covariates(df_patients, df_dt)

# The daily models use the days on which the eligibility for both trials is known (code/helper/plan.R). Their number is reported.
model_days <- each_copy(imputed$days, known_days)
unknown_days <- df_dt %>%
  group_by(hospital_id = as.character(hospital_id)) %>%
  summarise(n_days = n(), n_SAT_unknown = sum(SAT_elig_unknown == 1), n_SBT_unknown = sum(SBT_elig_unknown == 1),
            n_days_left_out = sum(SAT_elig_unknown == 1 | SBT_elig_unknown == 1), .groups = "drop") %>%
  mutate(pct_left_out = round(100 * n_days_left_out / n_days, 1))

# Analysis 5: separate LOS and mortality populations so missing LOS never excludes a patient from mortality (or vice versa).
with_los       <- function(patients) each_copy(patients, function(d) filter(d, !is.na(ICU_LOS)))
with_mortality <- function(patients, outcome = "died_or_hospice")
  each_copy(patients, function(d) filter(d, !is.na(.data[[outcome]])))
a5_los_patients  <- with_los(imputed$patients)
a5_mort_patients <- with_mortality(imputed$patients)

cat("============================================================\n")
cat("ANALYSIS 3: Time to Extubation\n")
cat("============================================================\n\n")

cat("Discrete-time dataset:", nrow(df_dt), "person-day rows,", n_distinct(df_dt$hospitalization_id), "hospitalizations,",
    sum(df_dt$extub_live, na.rm = TRUE), "extubation events\n")
cat("Days left out of the daily models, SAT or SBT eligibility not known:", sum(unknown_days$n_days_left_out), "\n")
cat("Fine-Gray events:\n")
print(table(df_patients$event_fg, useNA = "always"))

# --- 3.2 to 3.4 The three models ----------------------------------------------

a3_dt  <- fit_discrete_time("A3_primary_discrete_time", model_days)
a3_cox <- fit_cox("A3_secondary_cox", model_days)
a3_fg  <- fit_fine_gray("A3_secondary_finegray", imputed$patients)

a3_variance <- tibble(
  model = a3_dt$name, re_term = "hospital_id", variance = a3_dt$hospital_variance, sd = sqrt(variance),
  icc = hospital_icc(a3_dt), n_hospitals = a3_dt$n_hospitals, single_hosp = n_hospitals < 2,
  model_type = if_else(a3_dt$estimator == "binomial_glm", "glm_fallback", a3_dt$estimator), warnings = paste(a3_dt$warnings, collapse = "; ")
)

# Cumulative incidence of the extubation and of its competing events: whole days only, no individual times.
cif_data <- daily_incidence(a3_fg$data)

# --- 3.5 Figure ---------------------------------------------------------------

export_png(
  forest_A3(a3_dt, a3_cox, a3_fg, "Analysis 3: Time to Extubation -- Three-Model Comparison",
            paste0("Primary model: discrete-time logistic regression (ns(vent_day, df = 3)).\n",
                   "Fine-Gray uses the episode-level SAT/SBT proportion; Cox and discrete-time use the daily exposure."),
            "Discrete-Time\n(Primary)"),
  "A3_tte_outcomes/figures", "fig_A3_dt_forest.png", width = 9, height = 6)

# --- 3.S Sensitivity: alternative exposure definitions --------------------------

a3_alternatives <- bind_rows(lapply(names(DAY_ALTERNATIVES), function(label) {
  exposures <- DAY_ALTERNATIVES[[label]]
  days <- each_copy(imputed$days, function(d) known_days(d, unknown_marks(label)))
  fit_discrete_time(paste0("A3_", label), days, exposures) %>%
    exposure_rows(sensitivity = paste0("3", label), sat_exposure = exposures[1], sbt_exposure = exposures[2], analysis = "A3") %>%
    select(-est_label)
}))

# --- 3.C Checks of the outcome: other rules for the end of the first ventilation (D-74) ---
# Each changes one thing of the main rule (A3_CHECKS in code/helper/plan.R). The events of the same day rows and of
# the same patients are decided again, and the three models are fitted on them.

a3_outcome_checks <- bind_rows(lapply(names(A3_CHECKS), function(name) {
  events   <- episode_events(df_hosp, name)
  days     <- each_copy(model_days, function(d) day_events(d, events))
  patients <- each_copy(imputed$patients, function(d) episode_events(d, name))
  bind_rows(coefficients_of(fit_discrete_time(paste0("A3_discrete_time_", name), days)),
            coefficients_of(fit_cox(paste0("A3_cox_", name), days)),
            coefficients_of(fit_fine_gray(paste0("A3_finegray_", name), patients))) %>%
    mutate(check = name, what_changes = A3_CHECKS[[name]], .before = 1)   # not `check`: inside mutate that is the new column
}))

# How the first ventilation ended, by the main rule: counts only.
a3_endings <- count(df_hosp, A3_ending, A3_event, name = "n_hospitalizations")

# --- 3.K The known-effect test of the daily model (D-87) --------------------------
# Proposed addition, for the statistician's review. It replaces no model of the plan. Each view asks whether a
# detected trial is followed by the extubation when the comparison is narrower (KNOWN_EFFECT_VIEWS in
# code/helper/plan.R): eligible days only, held >=30 min (adjusting out shorter SBTs), not cut short (adjusting
# out cut-short SBTs), the 4-level non-overlapping SBT breakdown, and the exploratory consecutive day_before view.

cat("\n-- 3.K Known-effect test\n")

known_effect <- bind_rows(lapply(list(c("SBT", "eligible_days"), c("SBT", "held_30min"), c("SBT", "not_cut_short"),
                                      c("SBT", "sbt_breakdown"), c("SBT", "day_before"),
                                      c("SAT", "eligible_days"), c("SAT", "day_before")), function(test) {
  trial <- test[1]; view <- test[2]
  from <- if (view == "day_before") imputed$days else model_days
  days <- each_copy(from, function(d) known_effect_days(d, trial, view, covariates_tv))
  exposures  <- if (view == "sbt_breakdown") SBT_BREAKDOWN_EXPOSURES else paste0(trial, "_trial")
  extra_covs <- if (view %in% c("held_30min", "not_cut_short")) "excluded_sbt" else character(0)
  fit_model(paste("A3_known_effect", trial, view, sep = "_"), "logistic", "extub_live", exposures,
            c(covariates_day, "other_trial", "other_eligible", extra_covs), days, also = "ns(vent_day, df = 3)") %>%
    coefficients_of() %>%
    filter(term %in% exposures) %>%
    mutate(trial = trial, view = view, question = KNOWN_EFFECT_VIEWS[[view]], .before = 1)
}))

# --- 3.M Discordant construct validity: signature vs flowsheet on qualifying hospital-years ---
# Fits one 4-group daily logistic model (neither reference vs sig_only, fs_only, both) plus paired
# single-source signature-alone and flowsheet-alone models on identical eligible days for each trial
# and flowsheet charting gate (primary 50%+10% and sensitivity 10%+10%). Full covariance matrices
# flow into model_vcov_a345.csv so the coordinating center pools within-site sig_only - fs_only contrasts.

cat("\n-- 3.M Discordant construct validity (signature vs flowsheet)\n")

in_qualifying_years <- function(days, years_used) {
  if (!nrow(years_used)) return(days[0, , drop = FALSE])
  with_year(days) %>%
    semi_join(years_used, by = c("hospital_id", "year")) %>%
    select(-year)
}

run_discordant_validity <- function(model_days, all_days, covariates_day) {
  gates <- c(primary = MIN_PCT_DOCUMENTED, `10pct` = 10)
  all_coefs <- list()
  all_counts <- list()
  for (trial in c("SAT", "SBT")) {
    elig_col <- paste0(trial, "_eligible")
    for (gate in names(gates)) {
      years_used <- filter(hospital_years(all_days, trial, min_pct = gates[[gate]]), used)
      if (!nrow(years_used)) next
      gate_pp <- in_qualifying_years(all_days, years_used)
      if (!any(is_charted(filter(gate_pp, .data[[elig_col]] == 1), trial, DELIVERY_FIELDS))) next
      disc_copies <- each_copy(model_days, function(d) discordant_days(in_qualifying_years(d, years_used), trial))
      if (!nrow(disc_copies[[1]])) next
      covs     <- c(covariates_day, "other_trial", "other_eligible")
      exp_4grp <- discordant_exposures(trial)
      exp_sig  <- paste0(trial, "_sig_any")
      exp_fs   <- paste0(trial, "_fs_any")
      fit_4grp <- fit_model(paste("A3_discordant", trial, gate, "4grp", sep = "_"), "logistic", "extub_live",
                            exp_4grp, covs, disc_copies, also = "ns(vent_day, df = 3)")
      fit_sig  <- fit_model(paste("A3_discordant", trial, gate, "sig_alone", sep = "_"), "logistic", "extub_live",
                            exp_sig, covs, disc_copies, also = "ns(vent_day, df = 3)")
      fit_fs   <- fit_model(paste("A3_discordant", trial, gate, "fs_alone", sep = "_"), "logistic", "extub_live",
                            exp_fs, covs, disc_copies, also = "ns(vent_day, df = 3)")
      all_coefs[[length(all_coefs) + 1]] <- bind_rows(
        coefficients_of(fit_4grp) %>% filter(term %in% exp_4grp) %>% mutate(model_role = "four_group"),
        coefficients_of(fit_sig)  %>% filter(term == exp_sig)    %>% mutate(model_role = "signature_alone"),
        coefficients_of(fit_fs)   %>% filter(term == exp_fs)     %>% mutate(model_role = "flowsheet_alone")
      ) %>% mutate(trial = trial, gate = gate, .before = 1)
      count_src <- if (fit_4grp$n > 0) fit_4grp$data else disc_copies[[1]]
      all_counts[[length(all_counts) + 1]] <- count_src %>%
        group_by(discordant_group, .drop = FALSE) %>%
        summarise(n_days = n(), n_events = sum(extub_live == 1, na.rm = TRUE),
                  n_hospitalizations = n_distinct(hospitalization_id), .groups = "drop") %>%
        mutate(trial = trial, gate = gate, discordant_group = as.character(discordant_group), .before = 1)
    }
  }
  list(coefs = bind_rows(all_coefs), counts = bind_rows(all_counts))
}

discordant <- run_discordant_validity(model_days, df_pp, covariates_day)

# --- 3.7 Without the hospital term (Section 7) -----------------------------------

a3_dt_patient_only <- fit_discrete_time("A3_dt_patient_only_glm", model_days, hospital = FALSE)

# --- 3.6 Exports --------------------------------------------------------------

export_csv(coefficients_of(a3_dt),  "A3_tte_outcomes/models", "A3_dt_primary_coefs.csv")
export_csv(a3_variance,             "A3_tte_outcomes/models", "A3_dt_primary_re_variance.csv")
export_csv(coefficients_of(a3_cox), "A3_tte_outcomes/models", "A3_cox_secondary_coefs.csv")
export_csv(coefficients_of(a3_fg),  "A3_tte_outcomes/models", "A3_fg_secondary_coefs.csv")
export_csv(cif_data,                "A3_tte_outcomes/models", "A3_fg_cumulative_incidence.csv")
export_csv(cif_data,                "A3_tte_outcomes/figures", "A3_fig_cif_curves.csv")
export_csv(a3_alternatives,         "A3_tte_outcomes/models", "A3_sensitivity_coefs.csv")
export_csv(a3_outcome_checks,       "A3_tte_outcomes/models", "A3_outcome_checks_coefs.csv")
export_csv(a3_endings,              "A3_tte_outcomes/models", "A3_endings.csv")
export_csv(known_effect,            "A3_tte_outcomes/models", "A3_known_effect_tests.csv")
if (nrow(discordant$coefs)) {
  export_csv(discordant$coefs,      "A3_tte_outcomes/models", "A3_discordant_validity_coefs.csv")
  export_csv(discordant$counts,     "A3_tte_outcomes/models", "A3_discordant_cell_counts.csv")
}
export_csv(unknown_days,            "A3_tte_outcomes/models", "A3_days_left_out.csv")
export_csv(coefficients_of(a3_dt_patient_only, adjustment = "patient_only_no_hospital_RE"),
           "A3_tte_outcomes/models", "A3_dt_patient_only_coefs.csv")

cat("\nAnalysis 3 complete.\n\n")

cat("============================================================\n")
cat("ANALYSIS 4: Ventilator-Free Days at 28 Days (VFD-28)\n")
cat("============================================================\n\n")

# A single zero-inflated model mixes death and liberation in one coefficient.
# Part 1 asks who is alive at 28 days. Part 2 asks how many VFDs the survivors have.
# A discharge to hospice within 28 days counts as a death (rule 10). Section 4.D counts deaths only.

a4_alive <- fit_alive("A4_part1_alive28d", imputed$patients)
a4_vfd   <- fit_vfd("A4_part2_VFD_survivors", imputed$patients)

# --- 4.3 Descriptive VFD-28 by delivery group -----------------------------------

df_a4 <- df_patients %>%
  filter(!is.na(SAT_prop_final_primary), !is.na(SBT_prop_final_2min), !is.na(alive_28d), !is.na(VFD_28)) %>%
  mutate(delivery_group = delivery_group(SAT_prop_final_primary, SBT_prop_final_2min))

vfd_desc <- df_a4 %>%
  group_by(delivery_group) %>%
  summarise(
    n          = n(),
    median_vfd = median(VFD_28),
    q1_vfd     = quantile(VFD_28, 0.25),
    q3_vfd     = quantile(VFD_28, 0.75),
    pct_vfd0   = round(mean(VFD_28 == 0) * 100, 1),
    pct_vfd28  = round(mean(VFD_28 == 28) * 100, 1),
    pct_died_or_hospice = round(mean(alive_28d == 0) * 100, 1),       # within 28 days, as in the models
    .groups    = "drop"
  ) %>%
  mutate(model = "A4_descriptive_VFD28")
print(vfd_desc)

vfd_percentiles <- df_a4 %>%
  group_by(delivery_group) %>%
  reframe(percentile = 1:99, vfd_value = quantile(VFD_28, probs = (1:99) / 100))

# The same patients and groups, counted by whole day. Counts of all sites can be added up, and percentiles cannot.
vfd_counts <- counts_by_group(df_a4, "VFD_28", "delivery_group", VFD_DAYS)

# --- 4.4 Figure ---------------------------------------------------------------

A4_PANELS <- c("Part 1: Alive at 28 Days\n(Mixed-Effects Logistic)", "Part 2: VFD-28 Among Survivors\n(Mixed-Effects NB)")
A4_SUBTITLE <- "Part 1: OR for survival to 28d  |  Part 2: IRR for VFDs among survivors"

export_png(
  two_panels(a4_alive, a4_vfd, A4_PANELS, "Analysis 4: VFD-28 Two-Part Model Results", A4_SUBTITLE,
             paste0("Two-part model instead of ZINB. A discharge to hospice within 28 days counts as a death.\n",
                    "Part 2 compares survivors only, so it cannot be read without Part 1.")),
  "A4_VFD_outcomes/figures", "fig_A4_twopart.png", width = 10, height = 5)

# --- 4.S Sensitivity: alternative exposure definitions ----------------------------

a4_alternatives <- bind_rows(lapply(names(EPISODE_ALTERNATIVES), function(label) {
  exposures <- EPISODE_ALTERNATIVES[[label]]
  bind_rows(exposure_rows(fit_alive(paste0("A4_part1_", label), imputed$patients, exposures), part = "Part1_alive28d"),
            exposure_rows(fit_vfd(paste0("A4_part2_", label), imputed$patients, exposures), part = "Part2_VFD_survivors")) %>%
    mutate(sensitivity = paste0("4", label), analysis = "A4") %>%
    select(-est_label)
}))

# --- 4.D Sensitivity: deaths only -------------------------------------------------

a4_deaths_only <- list(
  Part1_alive28d      = fit_alive("A4_part1_deaths_only", imputed$patients, outcome = "alive_28d_deaths_only"),
  Part2_VFD_survivors = fit_model("A4_part2_deaths_only", "nb", "VFD_28_deaths_only", EPISODE_EXPOSURES, covariates_episode,
                                  each_copy(imputed$patients, function(d) filter(d, alive_28d_deaths_only == 1)))
)

# --- 4.6 Without the hospital term (Section 7) ------------------------------------

a4_alive_patient_only <- fit_alive("A4_part1_alive28d_patient_only_glm", imputed$patients, hospital = FALSE)
a4_vfd_patient_only   <- fit_model("A4_part2_VFD_patient_only_glm", "nb_glm", "VFD_28", EPISODE_EXPOSURES, covariates_episode,
                                   survivors(imputed$patients), hospital = FALSE)

# --- 4.5 Exports --------------------------------------------------------------

export_csv(coefficients_of(a4_alive), "A4_VFD_outcomes/models", "A4_part1_alive28d_coefs.csv")
export_csv(coefficients_of(a4_vfd),   "A4_VFD_outcomes/models", "A4_part2_vfd_survivors_coefs.csv")
export_csv(vfd_desc,                  "A4_VFD_outcomes/models", "A4_vfd28_descriptive.csv")
export_csv(vfd_desc,                  "A4_VFD_outcomes/tables", "vfd28_descriptive.csv")
export_csv(vfd_percentiles,           "A4_VFD_outcomes/figures", "A4_fig_vfd_distribution.csv")
export_csv(vfd_counts,                "A4_VFD_outcomes/models", "A4_vfd_counts.csv")
export_csv(a4_alternatives,           "A4_VFD_outcomes/models", "A4_sensitivity_coefs.csv")
export_csv(bind_rows(lapply(a4_deaths_only, coefficients_of), .id = "part"), "A4_VFD_outcomes/models", "A4_deaths_only_coefs.csv")
export_csv(
  bind_rows(coefficients_of(a4_alive_patient_only, part = "Part1_alive28d", model_type = a4_alive_patient_only$estimator),
            coefficients_of(a4_vfd_patient_only, part = "Part2_VFD_survivors", model_type = a4_vfd_patient_only$estimator)) %>%
    mutate(adjustment = "patient_only_no_hospital_RE"),
  "A4_VFD_outcomes/models", "A4_patient_only_coefs.csv")

# --- 4.7 Sensitivities beyond the analysis plan --------------------------------
# Proposed additions. None replaces a model of the plan. See code/helper/outcomes.R.
#   - Adjusted mean difference in VFD-28 in days, mortality odds, and the same
#     difference among survivors, on the plan's endpoint
#   - The same on the endpoint shared with CLIF Compass (expired discharge or hospice)
#   - The same on both endpoints with deaths only, and with the other definitions of the trials that step 05
#     counts over the same 28 days (S1 and S2 of the plan). The rest are in section 4.S
#   - The same in patients still on the index ventilation at the landmark, with
#     exposure counted up to the landmark only (the plan proposes 24 h; open)
#   - Fine-Gray model of final sustained liberation after the landmark
#   - Daily probabilities of being on IMV, off IMV or dead (recurrent IMV)

cat("-- 4.7 Sensitivities beyond the analysis plan\n")

alternatives_28d <- counted_over_28d(EPISODE_ALTERNATIVES, df_hosp)
a4_sensitivities <- c(
  list(plan_endpoint       = analyse_vfd(exposure_data(df_hosp), "plan_endpoint"),
       plan_deaths_only    = analyse_vfd(exposure_data(df_hosp, endpoint = "linked_deaths_only"), "plan_deaths_only"),
       compass_endpoint    = analyse_vfd(exposure_data(df_hosp, endpoint = "disposition"), "compass_endpoint"),
       compass_deaths_only = analyse_vfd(exposure_data(df_hosp, endpoint = "disposition_deaths_only"), "compass_deaths_only"),
       landmark            = analyse_vfd(landmark_cohort(df_hosp), "landmark")),
  Map(function(exposures, name) analyse_vfd(exposure_data(df_hosp), name, sat = exposures[1], sbt = exposures[2]),
      alternatives_28d, names(alternatives_28d))
)
export_csv(bind_rows(lapply(a4_sensitivities, bind_rows, .id = "population"), .id = "sensitivity"),
           "A4_VFD_outcomes/models", "A4_sensitivity_mean_difference.csv")
export_csv(count(df_hosp, vfd_incomplete, death_time_conflict, death_28d_disposition, death_28d_linked, death_28d_linked_deaths_only),
           "A4_VFD_outcomes/models", "A4_mortality_ascertainment.csv")

liberation <- liberation_model(df_hosp)
export_csv(liberation$tidy, "A3_tte_outcomes/models", "A3_sensitivity_liberation_landmark.csv")
export_csv(liberation$curve, "A3_tte_outcomes/models", "A3_sensitivity_liberation_landmark_cif.csv")

states_file <- file.path(data_dir, "imv_states.parquet")
if (file.exists(states_file)) {
  states <- read_parquet(states_file) %>% semi_join(df_a4, by = "hospitalization_id")
  export_csv(state_probabilities(states), "A4_VFD_outcomes/models", "A4_multistate_probabilities.csv")
}

cat("\nAnalysis 4 complete.\n\n")

cat("============================================================\n")
cat("ANALYSIS 5: Index ICU Admission LOS, and In-Hospital Death or Hospice Discharge\n")
cat("============================================================\n\n")

# Reading the LOS model: patients who live longer can stay longer, so an effect on survival
# also moves LOS. Read it together with the mortality model.
# Standard errors are model-based. Sandwich errors on top of a random intercept would count
# the clustering twice (Cameron & Miller 2015).

a5_los       <- fit_los("A5_ICU_LOS_ZTNB", a5_los_patients)
a5_mortality <- fit_mortality("A5_mortality_logistic", a5_mort_patients)

# Two sensitivities: deaths in hospital only, and any recorded death, which includes deaths long after discharge.
a5_deaths_only <- fit_mortality("A5_mortality_deaths_only", with_mortality(imputed$patients, "death_in_hosp"), outcome = "death_in_hosp")
a5_any_death   <- fit_mortality("A5_mortality_anydeath", with_mortality(imputed$patients, "death_flag"), outcome = "death_flag")

overdispersion <- tibble(
  model            = a5_los$name,
  dispersion_stat  = round(mean_dispersion(a5_los), 4),
  n_obs            = a5_los$n,
  flag             = dispersion_flag(dispersion_stat),
  icu_los_coercion = "ceiling",
  n_los_ceiled     = n_los_noninteger,
  pct_los_ceiled   = round(n_los_noninteger / nrow(df_patients) * 100, 2),
  note             = "Pearson chi2/df. Above 1.5: expected when short and prolonged stays mix. Above 2: investigate."
)

# --- 5.3 Figure ---------------------------------------------------------------

A5_PANELS <- c("Panel A: Index ICU Admission LOS\n(ZTNB -- IRR)", "Panel B: In-Hospital Death or Hospice Discharge\n(Mixed Logistic -- OR)")
A5_SUBTITLE <- "IRR for ICU LOS (ZTNB)  |  OR for death or hospice discharge (mixed logistic)"
dispersion_note <- function(model) {
  value <- mean_dispersion(model)
  paste0("Overdispersion of the LOS model: ", round(value, 2), " (", dispersion_flag(value), "). Model-based SEs.")
}

export_png(
  two_panels(a5_los, a5_mortality, A5_PANELS, "Analysis 5: ICU LOS, and In-Hospital Death or Hospice Discharge", A5_SUBTITLE,
             paste0("Patients who survive longer can stay longer: read Panel A together with Panel B.\n",
                    dispersion_note(a5_los))),
  "A5_mort_outcomes/figures", "fig_A5_los_mortality.png", width = 10, height = 5)

los_percentiles <- a5_los$data %>%
  group_by(delivery_group = delivery_group(SAT_prop_final_primary, SBT_prop_final_2min)) %>%
  reframe(percentile = 1:99, los_value = quantile(ICU_LOS, probs = (1:99) / 100))

# The same patients and groups, counted by whole day. Every stay above 30 days is in the last row (D-95).
los_counts <- a5_los$data %>%
  mutate(delivery_group = delivery_group(SAT_prop_final_primary, SBT_prop_final_2min)) %>%
  counts_by_group("ICU_LOS", "delivery_group", ICU_STAY_DAYS)

# --- 5.S Sensitivity: alternative exposure definitions ----------------------------

a5_alternatives <- bind_rows(lapply(names(EPISODE_ALTERNATIVES), function(label) {
  exposures <- EPISODE_ALTERNATIVES[[label]]
  bind_rows(exposure_rows(fit_los(paste0("A5_LOS_", label), a5_los_patients, exposures), outcome = "ICU_LOS"),
            exposure_rows(fit_mortality(paste0("A5_mortality_", label), a5_mort_patients, exposures), outcome = "mortality")) %>%
    mutate(sensitivity = paste0("5", label), analysis = "A5") %>%
    select(-est_label)
}))

# --- 5.F Every definition of the trials side by side (D-90) -------------------------
# One table and one figure: the main definition and each other definition, for every outcome model that runs them.
# The coordinating center draws the pooled figure from the table. S8 has a rate and no model.

main_definition <- bind_rows(
  exposure_rows(a3_dt, analysis = "A3", outcome = "Extubation, per day (OR)"),
  exposure_rows(a4_alive, analysis = "A4", outcome = "Alive at 28 days (OR)"),
  exposure_rows(a4_vfd, analysis = "A4", outcome = "Ventilator-free days (ratio)"),
  exposure_rows(a5_los, analysis = "A5", outcome = "ICU stay (ratio)"),
  exposure_rows(a5_mortality, analysis = "A5", outcome = "Death or hospice (OR)")) %>%
  mutate(sensitivity = "Main") %>%
  select(-est_label)
all_definitions <- bind_rows(
  main_definition,
  mutate(a3_alternatives, outcome = "Extubation, per day (OR)"),
  mutate(a4_alternatives, outcome = if_else(part == "Part1_alive28d", "Alive at 28 days (OR)", "Ventilator-free days (ratio)")),
  mutate(a5_alternatives, outcome = if_else(outcome == "ICU_LOS", "ICU stay (ratio)", "Death or hospice (OR)"))) %>%
  mutate(definition = factor(str_remove(sensitivity, "^[345](?=S)"), levels = rev(c("Main", names(DAY_ALTERNATIVES))))) %>%
  select(analysis, outcome, definition, trial, model, term, estimate, conf.low, conf.high, log_estimate, std.error, p.value,
         n, n_hospitals, single_hosp)
export_csv(all_definitions, "diagnostics", "sensitivity_definitions_all.csv")

fig_definitions <- ggplot(filter(all_definitions, !is.na(estimate)),
                          aes(x = estimate, xmin = conf.low, xmax = conf.high, y = definition, color = trial)) +
  geom_vline(xintercept = 1, linetype = "dashed", color = "gray50", linewidth = 0.5) +
  geom_errorbarh(height = 0, linewidth = 0.6, position = position_dodge(width = 0.6)) +
  geom_point(size = 1.8, position = position_dodge(width = 0.6)) +
  facet_wrap(~ outcome, nrow = 1, scales = "free_x") +
  scale_color_manual(values = clr_trial) +
  scale_x_log10() +
  labs(title = "Every Definition of the Trials, Side by Side",
       subtitle = "Main definition and the other definitions; estimate with 95% CI, log scale, reference = 1",
       x = "Estimate", y = NULL, color = NULL,
       caption = "Each definition changes one thing (docs/outcomes.md). A definition without a point was not fitted at this site.") +
  theme_abtrise() +
  theme(legend.position = "bottom")
export_png(fig_definitions, "diagnostics", "fig_sensitivity_definitions.png", width = 14, height = 6)

# --- 5.5 Without the hospital term (Section 7) ------------------------------------

# Zero-truncated negative binomial without random intercept so Section 7 compares identical likelihoods.
a5_los_patient_only       <- fit_los("A5_ICU_LOS_patient_only_glm", a5_los_patients, hospital = FALSE)
a5_mortality_patient_only <- fit_mortality("A5_mortality_patient_only_glm", a5_mort_patients, hospital = FALSE)

# --- 5.4 Exports --------------------------------------------------------------

export_csv(coefficients_of(a5_los),       "A5_mort_outcomes/models", "A5_icu_los_coefs.csv")
export_csv(overdispersion,                "A5_mort_outcomes/models", "A5_icu_los_overdispersion.csv")
export_csv(coefficients_of(a5_mortality), "A5_mort_outcomes/models", "A5_mortality_coefs.csv")
export_csv(coefficients_of(a5_deaths_only), "A5_mort_outcomes/models", "A5_mortality_deaths_only_coefs.csv")
export_csv(coefficients_of(a5_any_death), "A5_mort_outcomes/models", "A5_mortality_anydeath_coefs.csv")
export_csv(a5_alternatives,               "A5_mort_outcomes/models", "A5_sensitivity_coefs.csv")
export_csv(los_percentiles,               "A5_mort_outcomes/figures", "A5_fig_los_distribution.csv")
export_csv(los_counts,                    "A5_mort_outcomes/models", "A5_los_counts.csv")
export_csv(
  bind_rows(coefficients_of(a5_los_patient_only, outcome = "ICU_LOS", model_type = a5_los_patient_only$estimator),
            coefficients_of(a5_mortality_patient_only, outcome = "mortality", model_type = a5_mortality_patient_only$estimator)) %>%
    mutate(adjustment = "patient_only_no_hospital_RE"),
  "A5_mort_outcomes/models", "A5_patient_only_coefs.csv")

# --- 5.C Sensitivity: complete rows ----------------------------------------------
# The main models on the patients and days with every covariate charted, without imputation.

cat("\n-- 5.C Complete rows\n")

complete <- list(
  A3_dt        = fit_discrete_time("A3_discrete_time_complete_case", known_days(df_dt)),
  A3_cox       = fit_cox("A3_cox_complete_case", known_days(df_dt)),
  A3_fg        = fit_fine_gray("A3_finegray_complete_case", df_patients),
  A4_alive     = fit_alive("A4_part1_complete_case", df_patients),
  A4_vfd       = fit_vfd("A4_part2_complete_case", df_patients),
  A5_los       = fit_los("A5_LOS_complete_case", with_los(df_patients)),
  A5_mortality = fit_mortality("A5_mortality_complete_case", with_mortality(df_patients))
)
export_csv(bind_rows(lapply(complete, coefficients_of)) %>% mutate(sensitivity = "complete_case"),
           "A5_mort_outcomes/models", "A345_complete_case_coefs.csv")

# --- 5.L The episode models from the landmark (D-88) -------------------------------
# Proposed as the main episode analysis, for the statistician's review. It replaces no model of the plan.
# The share of eligible days with a trial over the whole ventilation is known only when the ventilation is over,
# and it is lower the longer the ventilation lasts. Here the trials are counted up to the landmark, in the
# patients still on the first ventilation then (at_landmark in code/helper/outcomes.R).

cat("\n-- 5.L From the landmark\n")

landmark_patients   <- each_copy(imputed$patients, at_landmark)
landmark_covariates <- c(covariates_episode, LANDMARK_OPPORTUNITY)
landmark_los        <- with_los(landmark_patients)                                                  # still in the first ICU
landmark_mort       <- with_mortality(landmark_patients)                                            # known vital status at discharge
from_landmark <- list(
  A3_fg        = fit_fine_gray("A3_finegray_landmark", landmark_patients, landmark_covariates),
  A4_alive     = fit_alive("A4_part1_landmark", landmark_patients, covariates = landmark_covariates),
  A4_vfd       = fit_vfd("A4_part2_landmark", landmark_patients, covariates = landmark_covariates),
  A5_los       = fit_los("A5_LOS_landmark", landmark_los, covariates = landmark_covariates),
  A5_mortality = fit_mortality("A5_mortality_landmark", landmark_mort, covariates = landmark_covariates)
)
export_csv(bind_rows(lapply(from_landmark, coefficients_of)) %>% mutate(sensitivity = "landmark"),
           "A5_mort_outcomes/models", "A345_landmark_coefs.csv")

# --- 5.M Sensitivity: episode means ----------------------------------------------
# Episode means also average the days after an SAT or SBT, so they can carry part of its effect.
# The two adjustments are shown side by side. Patients without an episode mean are left out.

cat("\n-- 5.M Episode means\n")

episode_means <- list(
  A3_fg        = fit_fine_gray("A3_finegray_episode_means", imputed$patients, covariates_episode_means),
  A4_alive     = fit_alive("A4_part1_episode_means", imputed$patients, covariates = covariates_episode_means),
  A4_vfd       = fit_vfd("A4_part2_episode_means", imputed$patients, covariates = covariates_episode_means),
  A5_los       = fit_los("A5_LOS_episode_means", a5_los_patients, covariates = covariates_episode_means),
  A5_mortality = fit_mortality("A5_mortality_episode_means", a5_mort_patients, covariates = covariates_episode_means)
)
export_csv(bind_rows(lapply(episode_means, coefficients_of)) %>% mutate(sensitivity = "episode_means"),
           "A5_mort_outcomes/models", "A345_episode_means_sensitivity_coefs.csv")

# =============================================================================
# SECTION 6: SENSITIVITY ANALYSIS -- AGE < 65 SUBGROUP
# =============================================================================
# The main models in patients under 65. Age stays a covariate: it still varies here.
# A restricted cohort, not a stratified analysis.

cat("============================================================\n")
cat("SENSITIVITY ANALYSIS: Age < 65 Subgroup\n")
cat("============================================================\n\n")

days_u65     <- under_65(model_days)
patients_u65 <- under_65(imputed$patients)
if (nrow(patients_u65[[1]]) < 50) cat("WARNING: fewer than 50 patients under 65. Results may be unstable.\n")

u65_dt        <- fit_discrete_time("SA_age65_A3_discrete_time", days_u65)
u65_cox       <- fit_cox("SA_age65_A3_cox", days_u65)
u65_fg        <- fit_fine_gray("SA_age65_A3_finegray", patients_u65)
u65_alive     <- fit_alive("SA_age65_A4_part1_alive28d", patients_u65)
u65_vfd       <- fit_vfd("SA_age65_A4_part2_VFD_survivors", patients_u65)
u65_los       <- fit_los("SA_age65_A5_ICU_LOS_ZTNB", under_65(a5_los_patients))
u65_mortality <- fit_mortality("SA_age65_A5_mortality_logistic", under_65(a5_mort_patients))

u65_cif  <- daily_incidence(u65_fg$data) %>% mutate(subgroup = "age_lt65")
u65_size <- function(model) n_distinct(model$data$hospitalization_id)
u65_rows <- function(fitted, ...) coefficients_of(fitted, subgroup = "age_lt65", n_subgroup = u65_size(fitted), ...)
u65_note <- "Restricted cohort, not a stratified analysis. Age stays a covariate."

export_png(
  forest_A3(u65_dt, u65_cox, u65_fg, "Sensitivity Analysis (Age < 65): Time to Extubation -- Three-Model Comparison",
            paste0("Age < 65: ", u65_size(u65_dt), " hospitalizations, ", u65_dt$n, " person-days.\n", u65_note),
            "Discrete-Time\n(Age <65)"),
  "A3_tte_outcomes/figures", "SA_age65_A3_forest.png", width = 9, height = 6)
export_png(
  two_panels(u65_alive, u65_vfd, A4_PANELS, "Sensitivity Analysis (Age < 65): VFD-28 Two-Part Model", A4_SUBTITLE,
             paste0("Age < 65: ", u65_alive$n, " hospitalizations, ", u65_vfd$n, " survivors for Part 2.\n", u65_note)),
  "A4_VFD_outcomes/figures", "SA_age65_A4_twopart.png", width = 10, height = 5)
export_png(
  two_panels(u65_los, u65_mortality, A5_PANELS, "Sensitivity Analysis (Age < 65): ICU LOS, and In-Hospital Death or Hospice Discharge", A5_SUBTITLE,
             paste0("Age < 65: ", u65_los$n, " LOS, ", u65_mortality$n, " mortality hospitalizations. ", dispersion_note(u65_los), "\n", u65_note)),
  "A5_mort_outcomes/figures", "SA_age65_A5_los_mortality.png", width = 10, height = 5)

export_csv(u65_rows(u65_dt),  "A3_tte_outcomes/models", "SA_age65_A3_dt_coefs.csv")
export_csv(u65_rows(u65_cox), "A3_tte_outcomes/models", "SA_age65_A3_cox_coefs.csv")
export_csv(u65_rows(u65_fg),  "A3_tte_outcomes/models", "SA_age65_A3_fg_coefs.csv")
export_csv(u65_cif,           "A3_tte_outcomes/models", "SA_age65_A3_fg_cumulative_incidence.csv")
export_csv(u65_cif,           "A3_tte_outcomes/figures", "SA_age65_A3_fig_cif_curves.csv")
export_csv(bind_rows(u65_rows(u65_alive, part = "Part1_alive28d"), u65_rows(u65_vfd, part = "Part2_VFD_survivors")),
           "A4_VFD_outcomes/models", "SA_age65_A4_coefs.csv")
export_csv(bind_rows(u65_rows(u65_los, outcome = "ICU_LOS"), u65_rows(u65_mortality, outcome = "mortality")),
           "A5_mort_outcomes/models", "SA_age65_A5_coefs.csv")

# =============================================================================
# SECTION 7: ADJUSTMENT COMPARISON FIGURE
# Mirrors: Figure 2, Plotkin et al., JAMA Health Forum 2024
#   (DOI:10.1001/jamahealthforum.2024.0636)
# The main models with and without the hospital term. No model is fitted here.
# At a single-hospital site both series are the same model across all outcomes.
# =============================================================================

cat("============================================================\n")
cat("SECTION 7: Adjustment Comparison Figure (assembly only)\n")
cat("============================================================\n\n")

ADJUSTMENTS <- c("Patient-adjusted", "Patient- and hospital-adjusted")
with_and_without <- list(
  "A3: Extubation\n(Disc-Time OR)" = list(a3_dt_patient_only, a3_dt),
  "A4: Alive 28d\n(OR)"            = list(a4_alive_patient_only, a4_alive),
  "A4: VFDs\n(IRR)"                = list(a4_vfd_patient_only, a4_vfd),
  "A5: ICU LOS\n(IRR)"             = list(a5_los_patient_only, a5_los),
  "A5: Mortality\n(OR)"            = list(a5_mortality_patient_only, a5_mortality)
)
adj_comp_data <- bind_rows(lapply(names(with_and_without), function(outcome) {
  bind_rows(exposure_rows(with_and_without[[outcome]][[1]], adjust = ADJUSTMENTS[1]),
            exposure_rows(with_and_without[[outcome]][[2]], adjust = ADJUSTMENTS[2])) %>%
    mutate(outcome = outcome)
})) %>%
  mutate(outcome_f = factor(outcome, levels = names(with_and_without)), adjust_f = factor(adjust, levels = ADJUSTMENTS)) %>%
  select(trial, outcome, outcome_f, adjust, estimate, conf.low, conf.high, adjust_f)

export_csv(adj_comp_data, "diagnostics", "fig_adj_comparison_data.csv")

adj_shapes <- setNames(c(16L, 15L), ADJUSTMENTS)
adj_colors <- setNames(JAMA_COLORS[1:2], ADJUSTMENTS)
dodge_w <- 0.35

fig_adj_comparison <- ggplot(
    adj_comp_data,
    aes(x = outcome_f, y = estimate, ymin = conf.low, ymax = conf.high,
        color = adjust_f, shape = adjust_f, group = adjust_f)
  ) +
  geom_hline(yintercept = 1, linetype = "dashed", color = "gray55", linewidth = 0.6) +
  geom_line(position = position_dodge(width = dodge_w), linewidth = 0.55, alpha = 0.7) +
  geom_errorbar(width = 0.18, linewidth = 0.7, position = position_dodge(width = dodge_w)) +
  geom_point(size = 3.5, position = position_dodge(width = dodge_w)) +
  scale_color_manual(values = adj_colors, name = NULL) +
  scale_shape_manual(values = adj_shapes, name = NULL) +
  scale_y_log10() +
  facet_wrap(~ trial, ncol = 2, labeller = labeller(
    trial = c(SAT = "SAT (Spontaneous Awakening Trial)", SBT = "SBT (Spontaneous Breathing Trial)")
  )) +
  labs(
    title    = "Effect Estimates by Adjustment Level Across All Primary Outcomes",
    subtitle = "Patient-adjusted vs. patient- and hospital-adjusted (hospital random intercept)",
    x        = NULL,
    y        = "Effect Estimate (OR or IRR; log scale)",
    caption  = paste0(
      "Dashed line = null (reference = 1). Error bars = 95% CI (Wald). Both ICU LOS series use zero-truncated NB.\n",
      if (single_hospital)
        "NOTE: Single-hospital site -- no hospital term can be estimated in either series.\n"
      else
        paste0("Hospital random intercept in the second series | n_hospitals = ", n_hospitals, ".\n"),
      "Reference: Plotkin et al., JAMA Health Forum 2024 (DOI:10.1001/jamahealthforum.2024.0636)."
    )
  ) +
  theme_abtrise() +
  theme(
    legend.position  = "bottom",
    legend.key.size  = unit(0.9, "lines"),
    axis.text.x      = element_text(size = 8, lineheight = 0.9),
    panel.grid.minor = element_blank(),
    strip.text       = element_text(face = "bold", size = 10)
  )

export_png(fig_adj_comparison, "diagnostics", "fig_adj_comparison.png", width = 13, height = 6)

# =============================================================================
# RECORDS FOR THE COORDINATING CENTER
# =============================================================================

export_records("a345")

# Script 06 reads these steps for the CONSORT diagrams.
waterfall_a345 <- waterfall[0, ] %>%
  log_analysis("A3", "File1", a3_dt, complete$A3_dt, n_distinct(df_pp$hospitalization_id)) %>%
  log_analysis("A4", "File2", a4_alive, complete$A4_alive, nrow(df_hosp)) %>%
  log_analysis("A5", "File2", a5_mortality, complete$A5_mortality, nrow(df_hosp)) %>%
  log_analysis("A5_LOS", "File2", a5_los, complete$A5_los, nrow(df_hosp))
export_csv(waterfall_a345, "diagnostics", "exclusion_waterfall_a345.csv")

writeLines(capture.output(sessionInfo()),
           file.path(out_dir, "diagnostics", prefix_file("session_info_a345.txt")))
cat("\n=== Analyses 3-4-5 script complete ===\n")
cat("Run finished:", format(Sys.time(), "%Y-%m-%d %H:%M:%S"), "\n")
