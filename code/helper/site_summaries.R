# Numbers that a site shares so that the coordinating center can add the sites up (D-91).
# ABTRISE_01_setup_c.R loads this file. tests/test_site_summaries.R checks it.
#
# Three things could not be combined from what a site shared before:
#   - Table 1. It is text: "median (IQR)" and "n (%)". Medians and quartiles of several sites cannot be pooled.
#     Counts, means and standard deviations can. table1_pooling() gives them, and table1_ranges() the number of patients
#     in each range, from which the median and the quartiles of all patients follow.
#   - Delivery by hospital. The counts were there for some definitions of the trials only.
#     delivery_counts_by_hospital() gives them for every definition, each on its own eligible days.
#
# The tables hold counts and summaries. No row describes one patient. Step 07 hides small counts before they leave the site.

# ---- Table 1 in numbers ----------------------------------------------------------------
# A 0/1 flag as No and Yes. Both levels then have a row at every site, also where nobody has one of them.
yes_no <- function(flag) factor(as.integer(flag), levels = c(0, 1), labels = c("No", "Yes"))

# The mean and the standard deviation pool across sites. The median and the quartiles are for the site itself.
# Without a value there is no number.
describe_number <- function(values) {
  known <- as.numeric(values[!is.na(values)])
  quartiles <- quantile(known, c(0.25, 0.75), names = FALSE)
  tibble::tibble(level = NA_character_, n = length(known),
                 mean = if (length(known) > 0) mean(known) else NA_real_, sd = sd(known),
                 median = median(known), q25 = quartiles[1], q75 = quartiles[2])
}

# The levels of a category: those of a factor, else every value that a group has.
# Every group gets the same levels, so a level that a group does not have is a row with the count 0.
category_levels <- function(groups, column) {
  first <- groups[[1]][[column]]
  if (is.factor(first)) return(levels(first))
  sort(unique(unlist(lapply(groups, function(group) as.character(group[[column]])))))
}

# A category without any value at the site keeps one row, with no level and the count 0.
count_levels <- function(values, levels) {
  if (length(levels) == 0) levels <- NA_character_
  in_level <- function(level) sum(values == level, na.rm = TRUE)
  tibble::tibble(level = levels, n = vapply(levels, in_level, 0L, USE.NAMES = FALSE),
                 mean = NA_real_, sd = NA_real_, median = NA_real_, q25 = NA_real_, q75 = NA_real_)
}

# One row per variable, level and group.
#   groups     a named list of data frames, one row per hospitalization
#   variables  one row per variable: its name in the table (variable), "continuous" or "categorical" (kind),
#              and its column in the data (column)
# n_group counts the hospitalizations of the group and n_missing those without a value. n counts the values of a
# number, or the hospitalizations in the level of a category.
table1_pooling <- function(groups, variables) {
  stopifnot(variables$kind %in% c("continuous", "categorical"))
  absent <- setdiff(variables$column, names(groups[[1]]))
  if (length(absent) > 0) stop("Table 1 has no column: ", paste(absent, collapse = ", "))

  one_group <- function(i, group) {
    values <- groups[[group]][[variables$column[i]]]
    described <- if (variables$kind[i] == "continuous") describe_number(values)
                 else count_levels(values, category_levels(groups, variables$column[i]))
    tibble::tibble(variable = variables$variable[i], kind = variables$kind[i], level = described$level, group = group,
                   n_group = length(values), n_missing = sum(is.na(values)), described[-1])
  }
  # The groups of one level stand next to each other, as in the text table.
  one_variable <- function(i) {
    rows <- bind_rows(lapply(names(groups), function(group) one_group(i, group)))
    arrange(rows, match(level, unique(level)))
  }
  bind_rows(lapply(seq_len(nrow(variables)), one_variable))
}

# The eligible patients of one trial in two groups, which add up to all of them: the signature found the trial on at least
# one eligible day, or on none. `found` names the column that is TRUE for the patients whose trial was found.
split_by_trial <- function(eligible, found, trial) {
  setNames(split(eligible, factor(eligible[[found]], levels = c(TRUE, FALSE))), paste0(trial, c("-Found", "-Not found")))
}

# ---- Table 1 in ranges -----------------------------------------------------------------
# The ranges of every number of Table 1, by its name in the table (TABLE1_ROWS in ABTRISE_01_setup_c.R). A share has a range
# of its own for 0 and for 1, which many patients have, and so do no ventilator-free days.
SHARE_OF_DAYS <- range_grid("continuous", c(0, 0.001, seq(0.05, 0.95, 0.05), 0.999), end = 1)
COUNT_OF_DAYS <- range_grid("whole", 0:31)
TABLE1_GRIDS <- list(
  "Age" = range_grid("whole", 18:90), "Charlson Comorbidity Index" = range_grid("whole", 0:20), "Mean SOFA score" = range_grid("continuous", seq(0, 24, 0.5), end = 24),
  "Mean FiO2" = range_grid("continuous", seq(0.2, 0.98, 0.02), end = 1), "Mean PEEP (cmH2O)" = range_grid("continuous", seq(0, 25, 0.5)),
  "Vent days (index episode)" = COUNT_OF_DAYS, "Ventilation episodes (index ICU stay)" = range_grid("whole", 0:6), "Ventilation episodes (whole hospitalization)" = range_grid("whole", 0:6),
  "SAT-eligible days" = COUNT_OF_DAYS, "SBT-eligible days" = COUNT_OF_DAYS,
  "Any sedation (proportion of vent days)" = SHARE_OF_DAYS, "Propofol (proportion of vent days)" = SHARE_OF_DAYS, "Midazolam (proportion of vent days)" = SHARE_OF_DAYS,
  "Lorazepam (proportion of vent days)" = SHARE_OF_DAYS, "Fentanyl (proportion of vent days)" = SHARE_OF_DAYS, "Hydromorphone (proportion of vent days)" = SHARE_OF_DAYS,
  "Morphine (proportion of vent days)" = SHARE_OF_DAYS, "Neuromuscular blockade (proportion of vent days)" = SHARE_OF_DAYS,
  "SAT delivery (primary, proportion of eligible days)" = SHARE_OF_DAYS, "SBT initiation (2 min, primary, proportion of eligible days)" = SHARE_OF_DAYS,
  "SBT of at least 30 min (proportion of eligible days)" = SHARE_OF_DAYS,
  "Body mass index" = range_grid("continuous", c(0, 12:70)), "Mean RASS" = range_grid("continuous", seq(-5, 3.75, 0.25), end = 4),
  "Index ICU admission LOS (days)" = range_grid("continuous", seq(0, 30, 0.5)), "Ventilator-free days at 28d" = range_grid("continuous", c(0, 0.001, 1:27), end = 28))

# One row per number of Table 1, group and range (D-95). groups and variables are those of table1_pooling().
table1_ranges <- function(groups, variables, grids = TABLE1_GRIDS) {
  numbers <- variables[variables$kind == "continuous", ]
  absent <- setdiff(numbers$variable, names(grids))
  if (length(absent) > 0) stop("TABLE1_GRIDS has no ranges for: ", paste(absent, collapse = ", "))
  one <- function(i, group) {
    grid <- grids[[numbers$variable[i]]]
    data.frame(variable = numbers$variable[i], group = group, scale = grid$scale[1], count_in_ranges(groups[[group]][[numbers$column[i]]], grid))
  }
  bind_rows(lapply(seq_len(nrow(numbers)), function(i) bind_rows(lapply(names(groups), function(group) one(i, group)))))
}

# ---- delivery by hospital, for every definition of the trials ---------------------------------
# The eligible days of each definition: the File 1 column of the trial and the File 1 column of its eligible days.
# Step 05 writes the pairs (PLAN and SENSITIVITY in code/helper/analysis_files.py). The test compares the two lists.
ELIGIBLE_DAYS <- c(
  SAT_delivered_primary               = "SAT_eligible",
  SAT_delivered_modified              = "SAT_eligible",
  SAT_delivered_dex_off               = "SAT_eligible_dex_off",
  SAT_delivered_primary_5h            = "SAT_eligible_5h",
  SAT_delivered_modified_sedative     = "SAT_eligible_sedative",
  SAT_delivered_or_extubated          = "SAT_eligible",
  SAT_delivered_primary_paralytic_24h = "SAT_eligible_paralytic_24h",
  SAT_delivered_primary_added_up      = "SAT_eligible_added_up",
  SAT_delivered_primary_carry_6h      = "SAT_eligible_carry_6h",
  SBT_delivered_2min                  = "SBT_eligible",
  SBT_delivered_5min                  = "SBT_eligible",
  SBT_delivered_30min                 = "SBT_eligible",
  SBT_delivered_2min_5h               = "SBT_eligible_5h",
  SBT_delivered_2min_missing_ok       = "SBT_eligible_missing_ok",
  SBT_delivered_2min_paralytic_24h    = "SBT_eligible_paralytic_24h",
  SBT_delivered_2min_trial_peep5      = "SBT_eligible",               # the trial alone changes (D-72)
  SBT_delivered_2min_night_peep5      = "SBT_eligible_night_peep5",
  SBT_delivered_2min_added_up         = "SBT_eligible_added_up",
  SBT_delivered_2min_carry_6h         = "SBT_eligible_carry_6h",
  SBT_delivered_2min_nee_01           = "SBT_eligible_nee_01")

# S8: an extubation within 30 minutes after the stop counts as an SAT. It has a rate and no model (D-76),
# so DAY_ALTERNATIVES in plan.R leaves it out. It is written in the same way: the SAT column, then the SBT column.
RATE_ONLY_ALTERNATIVES <- list(S8_or_extubated_SAT = c("SAT_delivered_or_extubated", "SBT_delivered_2min"))

# One row per definition and trial: the File 1 column of the trial and of its eligible days.
#   main          the column of each trial in the main definition, named SAT and SBT (DAILY_TRIAL in plan.R)
#   alternatives  the other definitions, each with its two columns in the same order (DAY_ALTERNATIVES in plan.R)
# The main definition has a row for each trial. Another definition has a row for a trial only where it changes that trial.
delivery_definitions <- function(main, alternatives) {
  main_rows <- tibble::tibble(definition = "Main", trial = names(main), delivered_column = unname(main))
  other_rows <- lapply(names(alternatives), function(label) {
    changed <- alternatives[[label]] != main
    tibble::tibble(definition = label, trial = names(main)[changed], delivered_column = alternatives[[label]][changed])
  })
  definitions <- bind_rows(main_rows, other_rows)
  unknown <- setdiff(definitions$delivered_column, names(ELIGIBLE_DAYS))
  if (length(unknown) > 0) stop("ELIGIBLE_DAYS has no eligible days for: ", paste(unknown, collapse = ", "))
  mutate(definitions, eligible_column = unname(ELIGIBLE_DAYS[delivered_column]))
}

# One row per hospital, trial and definition: the ventilator days of the hospital, the eligible days of the definition,
# and the eligible days with a trial. A day without a value is not eligible and has no trial.
#   days         File 1, one row per ventilator day
#   definitions  the rows of delivery_definitions()
delivery_counts_by_hospital <- function(days, definitions) {
  absent <- setdiff(c("hospital_id", definitions$delivered_column, definitions$eligible_column), names(days))
  if (length(absent) > 0) stop("File 1 has no column: ", paste(absent, collapse = ", "))

  is_one <- function(column) coalesce(days[[column]] == 1, FALSE)
  one_definition <- function(i) {
    eligible <- is_one(definitions$eligible_column[i])
    delivered <- eligible & is_one(definitions$delivered_column[i])
    tibble::tibble(hospital_id = days$hospital_id, eligible, delivered) %>%
      group_by(hospital_id) %>%
      summarise(n_vent_days = n(), n_eligible_days = sum(eligible), n_delivered = sum(delivered), .groups = "drop") %>%
      mutate(trial = definitions$trial[i], definition = definitions$definition[i],
             delivered_column = definitions$delivered_column[i], eligible_column = definitions$eligible_column[i],
             .after = hospital_id)
  }
  counts <- bind_rows(lapply(seq_len(nrow(definitions)), one_definition))
  arrange(counts, hospital_id)   # the definitions of one hospital stay in their order
}
