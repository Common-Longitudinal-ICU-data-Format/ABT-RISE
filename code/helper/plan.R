# Pieces of the analysis plan v8 that more than one script needs.
# ABTRISE_01_setup_c.R loads them. tests/test_outcomes.R checks them.

# ---- extubation and death, the events of Analysis 3 ------------------------------
# Plan: "Outcomes built in R". An extubation is a live extubation unless the patient died before it or within
# 12 hours after it. Such a terminal extubation counts as a death.
#
# The death is the linked one (D-49): days_to_death_linked, in days from intubation.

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
      is.na(death_28d) ~ NA_character_,          # the outcome is not known
      death_28d == 1   ~ "died",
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

# One row per ventilator day. A death on ventilator day d lies between d - 1 and d
# days after intubation. The death time is a fraction, so it never equals a whole day.
day_events <- function(days, hosp) {
  days %>%
    left_join(select(hosp, hospitalization_id, terminal_extub, days_to_death_linked), by = "hospitalization_id") %>%
    mutate(
      extub_live = as.integer(extubated == 1 & !terminal_extub),
      died_today = as.integer(coalesce(vent_day - 1 < days_to_death_linked & days_to_death_linked <= vent_day, FALSE))
    )
}

# Cumulative incidence of live extubation and of death on each day (Aalen-Johansen, not adjusted).
# Whole days only: an individual event time never leaves the site.
# The plan names tidycmprsk::cuminc. survfit gives the same estimate, and also works without a death.
daily_incidence <- function(d) {
  fit <- survfit(Surv(time_fg, event_fg) ~ 1, data = d)
  day <- summary(fit, times = 0:FOLLOW_UP_DAYS, extend = TRUE)
  bind_rows(lapply(c("extubated", "died"), function(outcome) {
    state <- match(outcome, fit$states)
    tibble::tibble(outcome = outcome, time = day$time, estimate = day$pstate[, state],
                   std.error = day$std.err[, state], conf.low = day$lower[, state], conf.high = day$upper[, state],
                   n.risk = day$n.risk[, 1], n.event = day$n.event[, state])
  }))
}

# ---- the reference patient of Analysis 6 ------------------------------------------
# Site median of each number, most frequent value of each category (interim rule of the plan).
reference_patient <- function(data, covariates) {
  typical <- function(v) if (is.numeric(v)) median(v, na.rm = TRUE) else names(which.max(table(v)))
  as.data.frame(lapply(data[covariates], typical))
}
