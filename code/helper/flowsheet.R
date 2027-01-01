# The nurses' flowsheets behind Analysis 2: how much is charted, and the references of its sensitivities.
#
# File 1 keeps, for each day and trial, the last charted text of each field (<trial>_<screen|delivery>_<pass_fail|performed>_raw),
# whether a screen was charted at any time (<trial>_screen_done) and at how many different times a delivery was
# charted (<trial>_delivery_count). tests/test_outcomes.R checks this file.

field <- function(days, trial, name) {
  column <- paste0(tolower(trial), "_", name)
  if (column %in% names(days)) days[[column]] else rep(NA, nrow(days))
}

is_charted <- function(days, trial, fields) {
  Reduce(`|`, lapply(fields, function(name) !is.na(field(days, trial, paste0(name, "_raw")))))
}
DELIVERY_FIELDS <- c("delivery_pass_fail", "delivery_performed")
SCREEN_FIELDS   <- c("screen_pass_fail", "screen_performed")

# Columns for the sensitivities, for example SAT_delivery_charted and SAT_screen_union.
# Screen union: the trial was delivered, or its screen was done (a charted result counts, pass or fail).
add_flowsheet_columns <- function(days, trial) {
  screened <- coalesce(field(days, trial, "screen_done") == 1, FALSE)
  days[[paste0(trial, "_screen_union")]] <- as.integer(coalesce(days[[paste0("flowsheet_", trial)]] == 1, FALSE) | screened)
  days[[paste0(trial, "_delivery_charted")]] <- is_charted(days, trial, DELIVERY_FIELDS)
  days[[paste0(trial, "_any_charted")]] <- is_charted(days, trial, c(DELIVERY_FIELDS, SCREEN_FIELDS))
  days
}

# ---- the hospital-years that chart the trial ----------------------------------------
# Decision of the team, 2026-11-11 and 2026-12-02 (D-61): a hospital-year counts when at least 10% of its hospitalizations
# have any field of the trial charted on a ventilator day. In the other years an empty chart says nothing about the care.
# The year is that of the intubation. SAT and SBT are judged apart.
MIN_PCT_DOCUMENTED <- 10

# Days without a hospital cannot be placed in a hospital-year, and are left out. At a site that names no hospital at all,
# the site is the hospital.
with_hospital <- function(days) if (all(is.na(days$hospital_id))) days else filter(days, !is.na(hospital_id))

hospital_years <- function(days, trial) {
  with_hospital(days) %>%
    group_by(hospital_id, year = format(as.Date(vent_start_date), "%Y"), hospitalization_id) %>%
    summarise(documented = any(.data[[paste0("flowsheet_", trial, "_documented")]] == "yes"), .groups = "drop") %>%
    group_by(hospital_id, year) %>%
    summarise(n_hospitalizations = n(), pct_documented = 100 * mean(documented), .groups = "drop") %>%
    mutate(used = pct_documented >= MIN_PCT_DOCUMENTED)
}

in_documented_years <- function(days, trial) {
  days %>%
    mutate(year = format(as.Date(vent_start_date), "%Y")) %>%
    semi_join(filter(hospital_years(days, trial), used), by = c("hospital_id", "year")) %>%
    select(-year)
}

# For the shared folder: per hospital, how many years and hospitalizations stay.
documented_years_summary <- function(days, trial) {
  hospital_years(days, trial) %>%
    group_by(hospital_id = as.character(hospital_id)) %>%
    summarise(n_years = n(), n_years_used = sum(used), n_hospitalizations_used = sum(n_hospitalizations[used]),
              n_hospitalizations = sum(n_hospitalizations), .groups = "drop") %>%
    mutate(trial = trial, min_pct_documented = MIN_PCT_DOCUMENTED, .before = 1) %>%
    mutate(n_hospitalizations_no_hospital = n_distinct(days$hospitalization_id) - n_distinct(with_hospital(days)$hospitalization_id))
}

# ---- completion: eligible days on which any field of the trial was charted ------------
# The label flowsheet_<trial> is 0 on a day without any entry, so it cannot show whether the day was charted.
flowsheet_completion <- function(days, trial, by = character(0)) {
  days %>%
    filter(.data[[paste0(trial, "_eligible")]] == 1) %>%
    mutate(entered = .data[[paste0("flowsheet_", trial, "_documented")]] == "yes",
           positive = .data[[paste0("flowsheet_", trial)]] == 1) %>%
    group_by(across(all_of(by))) %>%
    summarise(trial = trial, n_eligible_days = n(), n_hospitalizations = n_distinct(hospitalization_id),
              n_flowsheet_entered = sum(entered), n_flowsheet_missing = sum(!entered),
              pct_completed = round(100 * mean(entered), 1),
              n_flowsheet_pos = sum(positive), n_flowsheet_neg = sum(entered & !positive),
              pct_pos_among_entered = round(100 * mean(positive[entered]), 1), .groups = "drop")
}

# ---- coverage: share of eligible days with something charted -----------------------
flowsheet_coverage <- function(days, trial) {
  count <- function(d, hospital) {
    tibble::tibble(trial = trial, hospital_id = hospital, n_eligible_days = nrow(d),
                   n_any_field = sum(d[[paste0(trial, "_any_charted")]]),
                   n_delivery_charted = sum(d[[paste0(trial, "_delivery_charted")]])) %>%
      mutate(pct_any_field = round(100 * n_any_field / n_eligible_days, 1),
             pct_delivery_charted = round(100 * n_delivery_charted / n_eligible_days, 1))
  }
  eligible <- days[which(days[[paste0(trial, "_eligible")]] == 1), ]
  by_hospital <- split(eligible, as.character(eligible$hospital_id))
  bind_rows(c(list(count(eligible, "all")), Map(count, by_hospital, names(by_hospital))))
}

# ---- several deliveries on one day ---------------------------------------------------
# The algorithm finds at most one trial a day. Event-level recall counts every charted delivery of a
# flowsheet-positive day, so it shows what the daily comparison hides. A delivery is a charting time: one trial
# charted at two times counts twice, so the event-level recall is a lower limit.
multiplicity <- function(days, trial, delivered) {
  positive <- days[which(days[[paste0(trial, "_eligible")]] == 1 & days[[paste0("flowsheet_", trial)]] == 1), ]
  events <- as.numeric(field(positive, trial, "delivery_count"))
  found <- positive[[delivered]] == 1
  tibble::tibble(trial = trial, n_flowsheet_positive_days = nrow(positive), n_days_several_deliveries = sum(events > 1),
                 pct_days_several_deliveries = round(100 * mean(events > 1), 1), n_charted_deliveries = sum(events),
                 day_level_recall = round(sum(found) / nrow(positive), 4), event_level_recall = round(sum(found) / sum(events), 4))
}
