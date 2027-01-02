# Pieces of the analysis plan v8 that more than one script needs: events, covariates, reference patient.
# ABTRISE_01_setup_c.R loads them. tests/test_outcomes.R and tests/test_models.R check them.
#
# Why, with sources (PMID):
#   - Events of Analysis 3. An ending that makes the extubation impossible is a competing event, not censoring:
#     censoring says the event could still come (Andersen 2012, PMID 22253319; Austin 2016, PMID 26858290).
#     The clinical reasons for each ending are in code/helper/first_extubation.py.
#   - Cumulative incidence with competing events is the Aalen-Johansen estimate. One minus Kaplan-Meier
#     overstates it (Putter 2007, PMID 17031868).
#   - Covariates at time zero. A value measured after the exposure can lie on its path to the outcome, and
#     adjusting for it is overadjustment (Schisterman 2009, PMID 19525685).
#   - Standardized mean difference: it compares two groups without depending on their size (Austin 2009, PMID 19757444).
#   - Reference patient of Analysis 6: hospitals compare fairly only for the same patient (Shahian 2008, PMID 18391106).

# ---- numbers and flags -------------------------------------------------------------
# These are numbers, also at a small site where only the values 0 and 1 occur. Every other number is a 0/1 flag.
is_quantity <- function(names) grepl("^(age$|CCI$|SOFA_|FiO2_|PEEP_)", names)

# ---- extubation and its competing events, the events of Analysis 3 -----------------
# PI, 2027-01-01 (D-73, D-74). Step 05 decides how the first ventilation ended (code/helper/first_extubation.py)
# and writes it to File 2. Here its columns get the names that the models use.
#
# The outcome is the first extubation in the study hospital within 28 days that is not followed by death or by a
# discharge to hospice within 48 hours. A competing event makes it impossible: death, a discharge to hospice on the
# ventilator, an extubation that does not count, a tracheostomy, and leaving the hospital on the ventilator.
# A patient who leaves the hospital alive and has no recorded death is alive.
#
# Each check changes one thing. Its name ends the File 2 columns: A3_event_7d, A3_time_7d.
A3_CHECKS <- c(every_extubation   = "Every extubation counts, whatever follows it (rules document of 2026-12-23)",
               `7d`               = "Death or discharge to hospice within 7 days of the extubation",
               hospice_never      = "A discharge to hospice never counts: censored on the ventilator, ignored after the extubation",
               transfers_censored = "Leaving for another acute hospital on the ventilator ends the follow-up")
A3_EVENTS <- c("censored", "extubated", "competing")

# One row per hospitalization: the first event within 28 days and its time, in days from the intubation.
# `check` names one of A3_CHECKS; "" is the main rule.
episode_events <- function(hosp, check = "") {
  column <- function(stem) hosp[[paste0("A3_", stem, if (nzchar(check)) paste0("_", check))]]
  mutate(hosp,
         extubation_cancelled = coalesce(as.logical(column("extubation_cancelled")), FALSE),
         event_fg = factor(column("event"), levels = A3_EVENTS),
         time_fg = as.numeric(column("time")))
}

# One row per ventilator day. File 1 marks the ventilator day (05:00 to 05:00) of the extubation and of the death:
# extubation_day and died_today. File 1 also has `extubated`, which is 0 when the patient died later that day.
# The rule of episode_events() decides here too, so A3 has one event definition: an extubation that does not count
# is no event, and it ends the rows like a death (ended_today). Events beyond the exact 28-day elapsed cutoff
# (index_imv_hours > 672, time_to_extubation > 28, linked death > 28, or A3_ending == "on ventilator at day 28")
# are censored independently of discharge closure, using the same linked death timestamp as died_today.
day_events <- function(days, hosp) {
  idx <- match(days$hospitalization_id, hosp$hospitalization_id)
  col_at <- function(name) if (name %in% names(hosp)) hosp[[name]][idx] else rep(NA, nrow(days))
  cancelled  <- coalesce(as.logical(col_at("extubation_cancelled")), FALSE)
  ending_28  <- coalesce(col_at("A3_ending") == "on ventilator at day 28", FALSE)
  imv_28     <- coalesce(col_at("index_imv_hours") > 28 * 24, FALSE)
  extub_28   <- ending_28 | imv_28 | coalesce(col_at("time_to_extubation") > 28, FALSE)
  is_expired <- tolower(coalesce(as.character(col_at("discharge_category")), "")) == "expired"
  linked_day <- coalesce(as.numeric(col_at("days_to_death_linked")),
                         if_else(is_expired, NA_real_, as.numeric(col_at("days_to_death"))))
  death_28   <- ending_28 | imv_28 | coalesce(linked_day > 28, FALSE)
  mutate(days,
         extubation_cancelled = cancelled,
         extub_live  = as.integer(!extub_28 & extubation_day == 1 & !cancelled),
         ended_today = as.integer((!death_28 & died_today == 1) | (!extub_28 & extubation_day == 1 & cancelled)))
}

# Patient-level cluster identifier with distinct namespaces so a missing patient_id falling back to
# hospitalization_id can never collide with another row's patient_id.
patient_cluster_id <- function(df) {
  if (!nrow(df)) return(character(0))
  hosp <- paste0("h:", as.character(df$hospitalization_id))
  if ("patient_id" %in% names(df)) ifelse(!is.na(df$patient_id), paste0("p:", as.character(df$patient_id)), hosp) else hosp
}

# Days on which the eligibility for both trials is known (rule 11, DEV-25, DEV-27). On the others a setting was never charted,
# or the entries of a paralytic ended without a charted stop, so "not delivered" would be a guess. The daily models of
# Analysis 3 leave them out. A sensitivity with other eligible days has its own marks (UNKNOWN_DAYS).
PRIMARY_UNKNOWN <- c("SAT_elig_unknown", "SBT_elig_unknown")
known_days <- function(days, marks = PRIMARY_UNKNOWN) filter(days, if_all(all_of(marks), function(unknown) unknown == 0))

# ---- the known-effect test of the daily model (D-87) ------------------------------------------
# The daily models of the plan compare a day with a trial with every other day, eligible or not, and the trial and
# the extubation can fall on the same day. A step-down made because the extubation was already planned then looks
# like a trial that works. Each view asks a narrower question, for one trial at a time. Excluded short or cut-short
# SBTs stay out of the "no SBT" reference through either an explicit excluded_sbt indicator or the 4-level sbt_breakdown.
# The lagged day_before view is exploratory only: successful same-day trials leave the risk set, so depletion of
# susceptibles can attenuate or invert a genuinely helpful trial's lagged OR.
KNOWN_EFFECT_VIEWS <- c(
  eligible_days = "Days eligible for the trial: a day with a trial against an eligible day without one",
  held_30min    = "The same, and the SBT must hold 30 minutes (shorter SBTs adjusted separately, not in the reference)",
  not_cut_short = "The same, and an SBT cut short by the end of ventilation is adjusted separately, not in the reference",
  sbt_breakdown = "Four-level SBT breakdown: held >=30 min, <30 min not cut short, and cut short by ventilation end vs no SBT",
  day_before    = "The trial of the consecutive day before, where that day was eligible (exploratory: depletion of susceptibles can attenuate or invert ORs)")
DAILY_TRIAL <- c(SAT = "SAT_delivered_primary", SBT = "SBT_delivered_2min")
SBT_BREAKDOWN_EXPOSURES <- c("SBT_held_30min", "SBT_short_not_cut_short", "SBT_cut_short")

# The daily rows of one view. The column <trial>_trial is the trial under test (or the three SBT_BREAKDOWN_EXPOSURES
# for sbt_breakdown); other_trial and other_eligible describe the other trial, to adjust for it. prior names the
# covariates of the day before, which move back with the trial in day_before so they are still measured before it.
known_effect_days <- function(days, trial, view, prior = character(0)) {
  other <- setdiff(names(DAILY_TRIAL), trial)
  days$trial_eligible <- days[[paste0(trial, "_eligible")]]
  days$other_trial    <- days[[DAILY_TRIAL[[other]]]]
  days$other_eligible <- days[[paste0(other, "_eligible")]]
  if (view == "sbt_breakdown") {
    stopifnot(trial == "SBT")
    days <- filter(days, trial_eligible == 1)
    started <- days$SBT_delivered_2min == 1
    held    <- days$SBT_delivered_30min == 1
    cut     <- days$SBT_ended_with_ventilation == 1
    days$SBT_held_30min          <- as.integer(held)
    days$SBT_short_not_cut_short <- as.integer(started & !held & !cut)
    days$SBT_cut_short           <- as.integer(started & !held & cut)
    return(select(days, -trial_eligible))
  }
  days$trial_done <- switch(view,
    held_30min    = as.integer(days$SBT_delivered_30min == 1),
    not_cut_short = as.integer(days$SBT_delivered_2min == 1 & days$SBT_ended_with_ventilation == 0),
    days[[DAILY_TRIAL[[trial]]]])
  if (view == "held_30min")
    days$excluded_sbt <- as.integer(days$SBT_delivered_2min == 1 & days$SBT_delivered_30min == 0)
  if (view == "not_cut_short")
    days$excluded_sbt <- as.integer(days$SBT_delivered_2min == 1 & days$SBT_ended_with_ventilation == 1)
  if (view == "day_before") {
    days <- days %>% group_by(hospitalization_id) %>% arrange(vent_day, .by_group = TRUE) %>%
      mutate(.consecutive = (vent_day - lag(vent_day)) == 1,
             across(all_of(c("trial_done", "trial_eligible", "other_trial", "other_eligible", prior)), lag)) %>%
      ungroup() %>%
      filter(.consecutive %in% TRUE) %>%
      select(-.consecutive)
  }
  days <- filter(days, trial_eligible == 1)
  days[[paste0(trial, "_trial")]] <- days$trial_done
  select(days, -trial_done, -trial_eligible)
}

# ---- discordant construct validity (four-group daily comparison of signature vs flowsheet) ----
# Eligible days in qualifying flowsheet-charting hospital-years, split into four mutually exclusive groups
# (reference = neither): signature only, flowsheet only, and both, plus paired single-source indicators on identical rows.
discordant_exposures <- function(trial) paste0(trial, c("_sig_only", "_fs_only", "_both"))

discordant_days <- function(days, trial) {
  stopifnot(trial %in% names(DAILY_TRIAL))
  other    <- setdiff(names(DAILY_TRIAL), trial)
  sig_col  <- DAILY_TRIAL[[trial]]
  fs_col   <- paste0("flowsheet_", trial)
  elig_col <- paste0(trial, "_eligible")
  days <- filter(days, .data[[elig_col]] == 1, !is.na(.data[[sig_col]]), !is.na(.data[[fs_col]]))
  sig <- as.integer(days[[sig_col]] == 1)
  fs  <- as.integer(days[[fs_col]] == 1)
  days[[paste0(trial, "_sig_only")]] <- as.integer(sig == 1L & fs == 0L)
  days[[paste0(trial, "_fs_only")]]  <- as.integer(sig == 0L & fs == 1L)
  days[[paste0(trial, "_both")]]     <- as.integer(sig == 1L & fs == 1L)
  days[[paste0(trial, "_sig_any")]]  <- sig
  days[[paste0(trial, "_fs_any")]]   <- fs
  days$other_trial      <- days[[DAILY_TRIAL[[other]]]]
  days$other_eligible   <- days[[paste0(other, "_eligible")]]
  days$discordant_group <- factor(
    case_when(sig == 1L & fs == 1L ~ "both", sig == 1L ~ "sig_only", fs == 1L ~ "fs_only", .default = "neither"),
    levels = c("neither", "sig_only", "fs_only", "both"))
  days
}

# Cumulative incidence of the extubation and of its competing events on each day (Aalen-Johansen, not adjusted).
# Whole days only: an individual event time never leaves the site.
# The plan names tidycmprsk::cuminc. survfit gives the same estimate, and also works without a death.
# Without any event the incidence is 0, and without any patient it is not known.
cumulative_incidence <- function(time, event, at) {
  if (all(event == levels(event)[1])) {
    incidence <- if (length(time)) 0 else NA_real_
    at_risk <- vapply(at, function(t) sum(time >= t), 0)
    return(bind_rows(lapply(levels(event)[-1], function(outcome) {
      tibble::tibble(outcome = outcome, time = at, estimate = incidence, std.error = NA_real_,
                     conf.low = NA_real_, conf.high = NA_real_, n.risk = at_risk, n.event = 0)
    })))
  }
  fit <- survfit(Surv(time, event) ~ 1)
  points <- summary(fit, times = at, extend = TRUE)
  bind_rows(lapply(levels(event)[-1], function(outcome) {
    state <- match(outcome, fit$states)
    tibble::tibble(outcome = outcome, time = points$time, estimate = points$pstate[, state],
                   std.error = points$std.err[, state], conf.low = points$lower[, state], conf.high = points$upper[, state],
                   n.risk = points$n.risk[, 1], n.event = points$n.event[, state])
  }))
}

daily_incidence <- function(d) cumulative_incidence(d$time_fg, d$event_fg, 0:28)

# ---- awakening after an SAT (descriptive) -------------------------------------------
# File 1 has one interruption per primary SAT day: the first. Events: 1 = reached, 2 = died first,
# 0 = follow-up ended. An interruption is the unit, so the standard errors are not reported.
# Within 4 hours each patient is in one of three groups: awake on the ventilator, extubated before waking up was charted,
# or not awake (DEV-28).
# Without a charted RASS nobody can be seen to wake up, so RASS needs RASS_charted = 1 (D-61).

awakening_summary <- function(days) {
  days <- filter(days, !is.na(awakening_group), RASS_charted == 1)
  percent <- function(group) round(100 * mean(group), 1)
  count_awake <- function(d) summarise(d, n_interruptions = n(),
    n_awake_4h        = sum(awakening_group == "awake"),           pct_awake_4h        = percent(awakening_group == "awake"),
    n_extubated_first = sum(awakening_group == "extubated first"), pct_extubated_first = percent(awakening_group == "extubated first"),
    n_not_awake       = sum(awakening_group == "not awake"),       pct_not_awake       = percent(awakening_group == "not awake"),
    .groups = "drop")
  bind_rows(mutate(count_awake(days), hospital_id = "all"),
            mutate(count_awake(group_by(days, hospital_id)), hospital_id = as.character(hospital_id))) %>%
    mutate(sat_definition = "primary", .before = 1) %>% relocate(hospital_id, .after = sat_definition)
}

HOURS_AFTER_SAT <- c(1, 2, 4, 8, 12, 24)

interruption_times <- function(days) {
  one <- function(name, time, event) {
    known <- !is.na(time) & !is.na(event)
    time <- time[known]
    event <- factor(event[known], levels = 0:2, labels = c("ended", "reached", "died"))
    reached <- time[event == "reached"]
    cumulative_incidence(time, event, HOURS_AFTER_SAT) %>%
      filter(outcome == "reached") %>%
      transmute(measure = name, hours = time, cumulative_incidence = round(estimate, 4)) %>%
      mutate(n_interruptions = length(time), n_reached = length(reached), median_hours = median(reached),
             q1_hours = quantile(reached, .25, names = FALSE), q3_hours = quantile(reached, .75, names = FALSE))
  }
  charted <- filter(days, RASS_charted == 1)
  bind_rows(one("RASS >= 0", charted$time_to_RASS0_h, charted$RASS0_event),
            one("sedative or opioid restarted", days$time_to_reinit_h, days$reinit_event))
}

# ---- covariates at time zero --------------------------------------------------------
# Plan: the value on the calendar day of the intubation. File 1 holds it on the row whose prior day
# is that date. SOFA, FiO2 and PEEP as numbers, any vasopressor and any sedation as 0 or 1.
TIME_ZERO <- c("SOFA_bl", "FiO2_bl", "PEEP_bl", "vaso_bl", "sedation_bl")

time_zero <- function(days) {
  days %>%
    filter(as.Date(icu_day_date) - 1 == as.Date(vent_start_date)) %>%
    distinct(hospitalization_id, .keep_all = TRUE) %>%
    transmute(hospitalization_id, SOFA_bl = SOFA_prior, FiO2_bl = FiO2_prior, PEEP_bl = PEEP_prior,
              vaso_bl = as.integer(NEE_prior), sedation_bl = as.integer(sedation_prior))
}

# ---- sex --------------------------------------------------------------------------------
# Plan: M/F or 0/1. Step 05 writes the CLIF words Female and Male. "Unknown" and other words are missing values, which
# are imputed. 0/1 stops the script, because nothing says which of the two is male.
known_sex <- function(sex) {
  sex <- str_to_lower(trimws(as.character(sex)))
  if (any(sex %in% c("0", "1"))) stop("sex is coded 0/1. Write Female and Male in File 2.")
  case_when(sex %in% c("female", "f") ~ "Female", sex %in% c("male", "m") ~ "Male")
}

# ---- type of the index ICU ------------------------------------------------------------
# Plan: 0/1 indicators with the medical ICU as reference. Anything outside the five types is "other".
# CLIF 2.1 has finer types. Mixed neurological and neurosurgical units count as neuro, cardiothoracic
# units as cardiac (D-54, for the statistician to confirm). icu_type_coding.csv shows the coding of each site.
ICU_TYPE <- c(medical_icu = "medical", surgical_icu = "surgical", general_icu = "general",
              neuro_icu = "neuro", mixed_neuro_icu = "neuro", neurosurgical_icu = "neuro",
              cardiac_icu = "cardiac", mixed_cardiothoracic_icu = "cardiac", cardiothoracic_surgical_icu = "cardiac")
ICU_TYPES <- c("medical", "surgical", "general", "neuro", "cardiac", "other")
ICU_INDICATORS <- paste0("icu_", ICU_TYPES[-1])

icu_type <- function(location_type) {
  known <- tolower(trimws(as.character(location_type)))
  factor(if_else(is.na(known) | known == "", NA_character_, coalesce(unname(ICU_TYPE[known]), "other")), levels = ICU_TYPES)
}

add_icu_indicators <- function(data) {
  for (type in ICU_TYPES[-1]) data[[paste0("icu_", type)]] <- as.integer(data$icu_type == type)
  data
}

# ---- the trials of Analysis 6 -----------------------------------------------------
# The File 1 columns of the eligible days and of the trial: the main definitions.
A6_TRIALS <- list(SAT = list(eligible = "SAT_eligible", delivered = "SAT_delivered_primary"),
                  SBT = list(eligible = "SBT_eligible", delivered = "SBT_delivered_2min"))

# ---- the reference patient of Analysis 6 ------------------------------------------
# The same at every site (D-96). A hospital's risk-adjusted rate is the rate of this
# patient at that hospital. With the medians of each site, as before, the rates of two sites were for two different
# patients and could not be compared. CLIF-epi-of-vaso fixes one patient too (code/05_site_variation_analysis.py).
# The values are round numbers for a typical ventilated adult, chosen without looking at the data of any site:
# Agreed by the PI on 2027-01-01; the statistician reviews them. The order of the hospitals does not depend on them; the level of the rates does.
REFERENCE_PATIENT <- list(age = 65, sex = "Male", CCI = 3, SOFA_prior = 7, FiO2_prior = 0.4, PEEP_prior = 5, sedation_prior = 1, NEE_prior = 0)

# One row. An ICU type is 0: the reference is the medical ICU.
reference_patient <- function(covariates) {
  value <- function(name) {
    if (startsWith(name, "icu_")) return(0)
    if (!name %in% names(REFERENCE_PATIENT)) stop("REFERENCE_PATIENT has no value for ", name)
    REFERENCE_PATIENT[[name]]
  }
  as.data.frame(lapply(setNames(covariates, covariates), value))
}

# ---- delivered or never delivered (Table 1b) ----------------------------------------
# Standardized mean difference, delivered minus never delivered: the difference divided by the
# square root of the mean of the two variances.
smd <- function(delivered, never) {
  spread <- sqrt((var(delivered, na.rm = TRUE) + var(never, na.rm = TRUE)) / 2)
  if (is.na(spread) || spread == 0) return(NA_real_)
  (mean(delivered, na.rm = TRUE) - mean(never, na.rm = TRUE)) / spread
}

compare_groups <- function(data, received, variables) {
  received <- as.logical(received)
  describe <- function(v, name) {
    v <- v[!is.na(v)]
    if (!length(v)) return("")
    if (!is_quantity(name)) return(sprintf("%d (%.1f%%)", as.integer(sum(v)), 100 * mean(v)))
    paste0(signif(median(v), 3), " (", signif(quantile(v, .25), 3), "-", signif(quantile(v, .75), 3), ")")
  }
  bind_rows(lapply(variables, function(name) {
    v <- as.numeric(data[[name]])
    tibble::tibble(variable = name, n_delivered = sum(received), n_never = sum(!received),
                   delivered = describe(v[received], name), never_delivered = describe(v[!received], name),
                   n_missing = sum(is.na(v)), smd = round(smd(v[received], v[!received]), 3))
  }))
}

# ---- the other definitions of the trials (docs/outcomes.md) -------------------------
# S5, S9, S12 and S13 change both trials; in the rest the other trial keeps its primary definition.
# S13 carries a running dose for 6 hours, not 12 (D-83). S14 has a vasopressor limit of 0.1, not 0.2 (D-84).
# S12 adds up the eligible hours of the night; the main rule needs them in a row (D-81, D-82).
# S10 changes the trial alone and keeps the eligible days of the main rule; S11 changes the night (D-72).
DAY_ALTERNATIVES <- list(S1_modified_SAT      = c("SAT_delivered_modified", "SBT_delivered_2min"),
                         S2_5min_SBT          = c("SAT_delivered_primary", "SBT_delivered_5min"),
                         S3_dex_off_SAT        = c("SAT_delivered_dex_off", "SBT_delivered_2min"),
                         S4_30min_SBT         = c("SAT_delivered_primary", "SBT_delivered_30min"),
                         S5_5h_eligible       = c("SAT_delivered_primary_5h", "SBT_delivered_2min_5h"),
                         S6_sedative_only_SAT = c("SAT_delivered_modified_sedative", "SBT_delivered_2min"),
                         S7_missing_ok_SBT    = c("SAT_delivered_primary", "SBT_delivered_2min_missing_ok"),
                         S9_paralytic_24h     = c("SAT_delivered_primary_paralytic_24h", "SBT_delivered_2min_paralytic_24h"),
                         S10_trial_peep5_SBT  = c("SAT_delivered_primary", "SBT_delivered_2min_trial_peep5"),
                         S11_night_peep5_SBT  = c("SAT_delivered_primary", "SBT_delivered_2min_night_peep5"),
                         S12_hours_added_up   = c("SAT_delivered_primary_added_up", "SBT_delivered_2min_added_up"),
                         S13_carry_6h         = c("SAT_delivered_primary_carry_6h", "SBT_delivered_2min_carry_6h"),
                         S14_nee_01_SBT       = c("SAT_delivered_primary", "SBT_delivered_2min_nee_01"))
# The same per hospitalization. S8 (an extubation within 30 minutes after the stop counts as an SAT) has no model:
# there the extubation would be both exposure and outcome. Its rate is in delivery_rates_by_hospital.csv (D-57, D-76).
EPISODE_ALTERNATIVES <- lapply(DAY_ALTERNATIVES, function(exposures) sub("_delivered_", "_prop_final_", exposures))

# S3, S5, S6, S7, S9 and S11 to S14 have other eligible days, and so other days on which eligibility is not known.
UNKNOWN_DAYS <- list(S3_dex_off_SAT        = c("SAT_elig_unknown_dex_off", "SBT_elig_unknown"),
                     S5_5h_eligible       = c("SAT_elig_unknown_5h", "SBT_elig_unknown_5h"),
                     S6_sedative_only_SAT = c("SAT_elig_unknown_sedative", "SBT_elig_unknown"),
                     S7_missing_ok_SBT    = c("SAT_elig_unknown", "SBT_elig_unknown_missing_ok"),
                     S9_paralytic_24h     = c("SAT_elig_unknown_paralytic_24h", "SBT_elig_unknown_paralytic_24h"),
                     S11_night_peep5_SBT  = c("SAT_elig_unknown", "SBT_elig_unknown_night_peep5"),
                     S12_hours_added_up   = c("SAT_elig_unknown_added_up", "SBT_elig_unknown_added_up"),
                     S13_carry_6h         = c("SAT_elig_unknown_carry_6h", "SBT_elig_unknown_carry_6h"),
                     S14_nee_01_SBT       = c("SAT_elig_unknown", "SBT_elig_unknown_nee_01"))
unknown_marks <- function(label) if (label %in% names(UNKNOWN_DAYS)) UNKNOWN_DAYS[[label]] else PRIMARY_UNKNOWN

# The definitions of which step 05 also counts the trials over the first 28 days.
counted_over_28d <- function(alternatives, hosp)
  Filter(function(exposures) all(paste0(exposures, "_28d") %in% names(hosp)), alternatives)
