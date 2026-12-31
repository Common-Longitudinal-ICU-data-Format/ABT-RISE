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
