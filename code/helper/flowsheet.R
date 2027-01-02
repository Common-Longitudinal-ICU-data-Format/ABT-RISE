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
# A hospital-year is used when both are true (D-100, settled PI grill 2027-01-01):
#   - at least 50% of its hospitalizations have any field of the trial charted on a ventilator day (10% is the broader
#     sensitivity 2S22/2S23);
#   - at least 10% of its hospitalizations with an eligible day have a delivery field charted on an eligible day, with
#     any answer. A hospital that charts only screens, or only stray delivery rows, says nothing about delivery and would
#     enter as a hospital in which trials were almost never done.
# The year is that of the intubation. SAT and SBT are judged apart.
MIN_PCT_DOCUMENTED <- 50
MIN_PCT_DELIVERY   <- 10

# Days without a hospital cannot be placed in a hospital-year, and are left out. At a site that names no hospital at all,
# the site is the hospital.
with_hospital <- function(days) if (all(is.na(days$hospital_id))) days else filter(days, !is.na(hospital_id))
with_year <- function(days) mutate(days, year = format(as.Date(vent_start_date), "%Y"))

hospital_years <- function(days, trial, min_pct = MIN_PCT_DOCUMENTED, min_delivery_pct = MIN_PCT_DELIVERY) {
  days <- with_year(with_hospital(days))
  days$any_field <- days[[paste0("flowsheet_", trial, "_documented")]] == "yes"
  days$eligible_day <- days[[paste0(trial, "_eligible")]] %in% 1
  days$delivery_field <- is_charted(days, trial, DELIVERY_FIELDS) & days$eligible_day
  days %>%
    group_by(hospital_id, year, hospitalization_id) %>%
    summarise(any_field = any(any_field), eligible_stay = any(eligible_day), delivery_field = any(delivery_field), .groups = "drop") %>%
    group_by(hospital_id, year) %>%
    summarise(n_hospitalizations = n(),
              n_eligible_hospitalizations = sum(eligible_stay),
              documented = 100 * mean(any_field) >= min_pct,
              delivery_charted = n_eligible_hospitalizations > 0 & (100 * sum(delivery_field) / n_eligible_hospitalizations >= min_delivery_pct),
              .groups = "drop") %>%
    mutate(used = documented & delivery_charted)
}

in_documented_years <- function(days, trial, min_pct = MIN_PCT_DOCUMENTED, min_delivery_pct = MIN_PCT_DELIVERY) {
  with_year(days) %>%
    semi_join(filter(hospital_years(days, trial, min_pct, min_delivery_pct), used), by = c("hospital_id", "year")) %>%
    select(-year)
}

# How much of the site is used: one row for the whole site ("all"), then one for each hospital. The eligible days and
# those with a trial found by the signature (the column `delivered`) show whether the years used are like all years.
documented_years_summary <- function(days, trial, delivered) {
  found <- with_year(with_hospital(days)) %>%
    filter(.data[[paste0(trial, "_eligible")]] == 1) %>%
    group_by(hospital_id, year) %>%
    summarise(n_eligible_days = n(), n_delivered = sum(.data[[delivered]] == 1), .groups = "drop")
  years <- hospital_years(days, trial) %>%
    left_join(found, by = c("hospital_id", "year")) %>%
    mutate(across(c(n_eligible_days, n_delivered), ~ coalesce(.x, 0L)))
  count <- function(years, hospital) {
    used <- years[years$used, ]
    tibble::tibble(trial = trial, min_pct_documented = MIN_PCT_DOCUMENTED, min_pct_delivery = MIN_PCT_DELIVERY, hospital_id = hospital,
                   n_hospitals = n_distinct(years$hospital_id), n_hospitals_used = n_distinct(used$hospital_id),
                   n_years = nrow(years), n_years_used = nrow(used), n_years_screen_only = sum(years$documented & !years$delivery_charted),
                   n_hospitalizations = sum(years$n_hospitalizations), n_hospitalizations_used = sum(used$n_hospitalizations),
                   n_eligible_days = sum(years$n_eligible_days), n_eligible_days_used = sum(used$n_eligible_days),
                   n_delivered = sum(years$n_delivered), n_delivered_used = sum(used$n_delivered))
  }
  by_hospital <- split(years, as.character(years$hospital_id))
  bind_rows(c(list(count(years, "all")), Map(count, by_hospital, names(by_hospital)))) %>%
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
