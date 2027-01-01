# Pieces of the analysis plan v8 that more than one script needs: events, covariates, reference patient.
# ABTRISE_01_setup_c.R loads them. tests/test_outcomes.R and tests/test_models.R check them.

# ---- numbers and flags -------------------------------------------------------------
# These are numbers, also at a small site where only the values 0 and 1 occur. Every other number is a 0/1 flag.
is_quantity <- function(names) grepl("^(age$|CCI$|SOFA_|FiO2_|PEEP_)", names)

# ---- extubation and death, the events of Analysis 3 ------------------------------
# Plan: "Outcomes built in R". An extubation is a live extubation unless the patient died before it or within
# 12 hours after it. Such a terminal extubation counts as a death.
#
# The death is the linked one (D-49): days_to_death_linked, in days from intubation. A discharge to hospice is not a death
# here: the patient left the ICU alive, and the date of the death is not known (DEV-23).

TERMINAL_EXTUBATION_DAYS <- 0.5   # interim window of the plan, open for the PI
FOLLOW_UP_DAYS <- 28

# One row per hospitalization: the first event within 28 days and its time.
episode_events <- function(hosp) {
  hosp %>% mutate(
    terminal_extub = coalesce(days_to_death_linked <= time_to_extubation + TERMINAL_EXTUBATION_DAYS, FALSE),
    live_extub_28d = extubation_flag == 1 & !terminal_extub &
      coalesce(time_to_extubation <= FOLLOW_UP_DAYS, FALSE),
    event_fg = factor(case_when(
      live_extub_28d   ~ "extubated",
      is.na(death_28d_linked_deaths_only) ~ NA_character_,          # the outcome is not known
      death_28d_linked_deaths_only == 1   ~ "died",
      TRUE             ~ "censored"
    ), levels = c("censored", "extubated", "died")),
    time_fg = case_when(
      is.na(event_fg)         ~ NA_real_,
      event_fg == "extubated" ~ time_to_extubation,
      event_fg == "died"      ~ days_to_death_linked,
      # Followed to day 28: a later extubation or a later death shows it.
      extubation_flag == 1 | !is.na(days_to_death_linked) ~ FOLLOW_UP_DAYS,
      TRUE ~ pmin(as.numeric(n_vent_days), FOLLOW_UP_DAYS)
    )
  )
}

# One row per ventilator day. File 1 marks the ventilator day (05:00 to 05:00) of the extubation and of the death.
# File 1 also has `extubated`, which is 0 when the patient died later that day. The 12-hour rule decides here, as in
# episode_events(), so A3 has one event definition. A terminal extubation is a death, on the day of the extubation.
day_events <- function(days, hosp) {
  days %>%
    left_join(select(hosp, hospitalization_id, terminal_extub), by = "hospitalization_id") %>%
    mutate(
      extub_live = as.integer(extubation_day == 1 & !terminal_extub),
      died_today = as.integer(died_today == 1 | (extubation_day == 1 & terminal_extub))
    )
}

# Days on which the eligibility for both trials is known (rule 11, DEV-25, DEV-27). On the others a setting was never charted,
# or the entries of a paralytic ended without a charted stop, so "not delivered" would be a guess. The daily models of
# Analysis 3 leave them out. A sensitivity with other eligible days has its own marks (UNKNOWN_DAYS).
PRIMARY_UNKNOWN <- c("SAT_elig_unknown", "SBT_elig_unknown")
known_days <- function(days, marks = PRIMARY_UNKNOWN) filter(days, if_all(all_of(marks), function(unknown) unknown == 0))

# Cumulative incidence of live extubation and of death on each day (Aalen-Johansen, not adjusted).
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

daily_incidence <- function(d) cumulative_incidence(d$time_fg, d$event_fg, 0:FOLLOW_UP_DAYS)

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

# ---- the reference patient of Analysis 6 ------------------------------------------
# Site median of each number, more common value of each 0/1 and category (interim rule of the plan).
reference_patient <- function(data, covariates) {
  typical <- function(name) {
    v <- data[[name]]
    if (all(is.na(v))) return(if (is.numeric(v)) NA_real_ else NA_character_)
    if (is_quantity(name)) return(median(v, na.rm = TRUE))
    common <- names(which.max(table(v)))
    if (is.numeric(v)) as.numeric(common) else common
  }
  as.data.frame(lapply(setNames(covariates, covariates), typical))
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
# S5 and S9 change both trials; in the rest the other trial keeps its primary definition.
DAY_ALTERNATIVES <- list(S1_modified_SAT      = c("SAT_delivered_modified", "SBT_delivered_2min"),
                         S2_5min_SBT          = c("SAT_delivered_primary", "SBT_delivered_5min"),
                         S3_dex_ok_SAT        = c("SAT_delivered_dex_ok", "SBT_delivered_2min"),
                         S4_30min_SBT         = c("SAT_delivered_primary", "SBT_delivered_30min"),
                         S5_5h_eligible       = c("SAT_delivered_primary_5h", "SBT_delivered_2min_5h"),
                         S6_sedative_only_SAT = c("SAT_delivered_modified_sedative", "SBT_delivered_2min"),
                         S7_missing_ok_SBT    = c("SAT_delivered_primary", "SBT_delivered_2min_missing_ok"),
                         S9_paralytic_24h     = c("SAT_delivered_primary_paralytic_24h", "SBT_delivered_2min_paralytic_24h"),
                         S10_peep5_SBT        = c("SAT_delivered_primary", "SBT_delivered_2min_peep5"))
# The same per hospitalization. S8 has no daily model: there the extubation would be both exposure and outcome (D-57).
EPISODE_ALTERNATIVES <- c(lapply(DAY_ALTERNATIVES, function(exposures) sub("_delivered_", "_prop_final_", exposures)),
                          list(S8_SAT_or_extubated = c("SAT_prop_final_or_extubated", "SBT_prop_final_2min")))

# S3, S5, S6, S7, S9 and S10 have other eligible days, and so other days on which eligibility is not known.
UNKNOWN_DAYS <- list(S3_dex_ok_SAT        = c("SAT_elig_unknown_dex_ok", "SBT_elig_unknown"),
                     S5_5h_eligible       = c("SAT_elig_unknown_5h", "SBT_elig_unknown_5h"),
                     S6_sedative_only_SAT = c("SAT_elig_unknown_sedative", "SBT_elig_unknown"),
                     S7_missing_ok_SBT    = c("SAT_elig_unknown", "SBT_elig_unknown_missing_ok"),
                     S9_paralytic_24h     = c("SAT_elig_unknown_paralytic_24h", "SBT_elig_unknown_paralytic_24h"),
                     S10_peep5_SBT        = c("SAT_elig_unknown", "SBT_elig_unknown_peep5"))
unknown_marks <- function(label) if (label %in% names(UNKNOWN_DAYS)) UNKNOWN_DAYS[[label]] else PRIMARY_UNKNOWN

# The definitions of which step 05 also counts the trials over the first 28 days.
counted_over_28d <- function(alternatives, hosp)
  Filter(function(exposures) all(paste0(exposures, "_28d") %in% names(hosp)), alternatives)
