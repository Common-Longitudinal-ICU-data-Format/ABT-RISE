# Rscript tests/test_site_summaries.R from the study root. Made-up rows only.
# Checks code/helper/site_summaries.R: the numbers of Table 1 and the delivery counts by hospital that the
# coordinating center adds up over the sites (D-91), and that ABTRISE_01_setup_c.R gives both the same variables
# as its text Table 1.
suppressPackageStartupMessages({
  library(dplyr); library(tibble); library(stringr)
})
source("code/helper/plan.R")
source("code/helper/outcomes.R")
source("code/helper/site_summaries.R")
set.seed(20270101)

stops <- function(call) inherits(try(call, silent = TRUE), "try-error")
# The one row of a variable, level and group. A row that is missing stops the test instead of passing unseen.
pooled_row <- function(pooled, name, in_group, at_level = NA) {
  row <- filter(pooled, variable == name, group == in_group, is.na(at_level) | level == at_level)
  stopifnot(nrow(row) == 1)
  row
}

# ---- Table 1: six made-up hospitalizations -------------------------------------------
patients <- data.frame(age = c(40, 50, 60, 70, NA, 80),
                       unit = c("medical", "medical", "surgical", NA, "medical", "surgical"),
                       died = yes_no(c(0, 1, 0, 0, 1, NA)), ward = NA_character_,
                       eligible = c(TRUE, TRUE, FALSE, FALSE, TRUE, FALSE))
groups <- list(Overall = patients, Eligible = filter(patients, eligible),
               `Age not known` = patients[5, ], `One patient` = patients[1, ], Nobody = patients[0, ])
variables <- data.frame(variable = c("Age", "Unit", "Died", "Ward"), kind = c("continuous", rep("categorical", 3)),
                        column = c("age", "unit", "died", "ward"))
pooled <- table1_pooling(groups, variables)

stopifnot(identical(names(pooled), c("variable", "kind", "level", "group", "n_group", "n_missing", "n",
                                     "mean", "sd", "median", "q25", "q75")),
          identical(unique(pooled$variable), variables$variable),                 # the order of the variables is kept
          identical(unique(pooled$group), names(groups)),
          nrow(pooled) == 5 * (1 + 2 + 2 + 1))                                    # a number, two units, No and Yes, no ward

# A number: the missing value is counted, and is not in the mean or the standard deviation.
age <- pooled_row(pooled, "Age", "Overall")
stopifnot(age$kind == "continuous", is.na(age$level), age$n_group == 6, age$n_missing == 1, age$n == 5,
          age$mean == 60, all.equal(age$sd, sd(c(40, 50, 60, 70, 80))), age$median == 60, age$q25 == 50, age$q75 == 70)
age <- pooled_row(pooled, "Age", "Eligible")
stopifnot(age$n_group == 3, age$n_missing == 1, age$n == 2, age$mean == 45, all.equal(age$sd, sd(c(40, 50))))
# Nothing to describe gives no number, not an error: no value, one value, no patient.
unknown <- pooled_row(pooled, "Age", "Age not known")
stopifnot(unknown$n_group == 1, unknown$n_missing == 1, unknown$n == 0,
          is.na(unknown$mean), !is.nan(unknown$mean), is.na(unknown$sd), is.na(unknown$median), is.na(unknown$q25))
one <- pooled_row(pooled, "Age", "One patient")
stopifnot(one$n == 1, one$mean == 40, is.na(one$sd), one$median == 40)
stopifnot(pooled_row(pooled, "Age", "Nobody")$n_group == 0, is.na(pooled_row(pooled, "Age", "Nobody")$mean))

# A category: every level has a row in every group. No eligible patient is in a surgical unit.
stopifnot(pooled_row(pooled, "Unit", "Overall", "medical")$n == 3, pooled_row(pooled, "Unit", "Overall", "surgical")$n == 2,
          pooled_row(pooled, "Unit", "Overall", "medical")$n_missing == 1,
          pooled_row(pooled, "Unit", "Eligible", "medical")$n == 3, pooled_row(pooled, "Unit", "Eligible", "surgical")$n == 0,
          pooled_row(pooled, "Unit", "Nobody", "surgical")$n == 0)
# A flag has No and Yes, also where nobody has one of them.
stopifnot(pooled_row(pooled, "Died", "Overall", "Yes")$n == 2, pooled_row(pooled, "Died", "Overall", "No")$n == 3,
          pooled_row(pooled, "Died", "Overall", "Yes")$n_missing == 1,
          pooled_row(pooled, "Died", "One patient", "Yes")$n == 0, pooled_row(pooled, "Died", "One patient", "No")$n == 1)
# A category that the site never recorded keeps its row, so every variable is in the file.
ward <- pooled_row(pooled, "Ward", "Overall")
stopifnot(is.na(ward$level), ward$n == 0, ward$n_missing == 6, ward$n_group == 6)
categories <- filter(pooled, kind == "categorical")
stopifnot(all(is.na(categories$mean), is.na(categories$sd), is.na(categories$median), is.na(categories$q25), is.na(categories$q75)))
# The levels and the missing values add up to the group.
added_up <- categories %>% group_by(variable, group) %>% summarise(total = sum(n) + first(n_missing), n_group = first(n_group), .groups = "drop")
stopifnot(added_up$total == added_up$n_group)
# A column that the data does not have stops. So does a kind that is neither of the two.
stopifnot(stops(table1_pooling(groups, data.frame(variable = "Weight", kind = "continuous", column = "weight"))),
          stops(table1_pooling(groups, data.frame(variable = "Age", kind = "number", column = "age"))))

# ---- the definitions of the trials and their eligible days -----------------------------
definitions <- delivery_definitions(DAILY_TRIAL, c(DAY_ALTERNATIVES, RATE_ONLY_ALTERNATIVES))
definition_rows <- function(label) filter(definitions, definition == label)
both_trials <- c("S5_5h_eligible", "S9_paralytic_24h", "S12_hours_added_up", "S13_carry_6h")

stopifnot(identical(names(definitions), c("definition", "trial", "delivered_column", "eligible_column")),
          identical(unique(definitions$definition), c("Main", names(DAY_ALTERNATIVES), "S8_or_extubated_SAT")),
          nrow(definitions) == 2 + length(DAY_ALTERNATIVES) + length(both_trials) + 1)
stopifnot(identical(definition_rows("Main")$trial, c("SAT", "SBT")),
          identical(definition_rows("Main")$delivered_column, c("SAT_delivered_primary", "SBT_delivered_2min")),
          identical(definition_rows("Main")$eligible_column, c("SAT_eligible", "SBT_eligible")))
# A definition has a row for a trial only where it changes that trial.
for (label in setdiff(unique(definitions$definition), "Main")) {
  rows <- definition_rows(label)
  stopifnot(identical(rows$trial, if (label %in% both_trials) c("SAT", "SBT") else str_sub(label, -3)),
            !rows$delivered_column %in% DAILY_TRIAL, str_sub(rows$delivered_column, 1, 3) == rows$trial,
            str_sub(rows$eligible_column, 1, 3) == rows$trial)
}
stopifnot(identical(unlist(definition_rows("S2_5min_SBT"), use.names = FALSE), c("S2_5min_SBT", "SBT", "SBT_delivered_5min", "SBT_eligible")),
          identical(definition_rows("S13_carry_6h")$eligible_column, c("SAT_eligible_carry_6h", "SBT_eligible_carry_6h")),
          # S10 changes the trial alone, S11 the night (D-72). S8 keeps the eligible days of the main rule (D-76).
          definition_rows("S10_trial_peep5_SBT")$eligible_column == "SBT_eligible",
          definition_rows("S11_night_peep5_SBT")$eligible_column == "SBT_eligible_night_peep5",
          identical(unlist(definition_rows("S8_or_extubated_SAT"), use.names = FALSE),
                    c("S8_or_extubated_SAT", "SAT", "SAT_delivered_or_extubated", "SAT_eligible")))
# A definition without known eligible days stops.
stopifnot(stops(delivery_definitions(DAILY_TRIAL, list(S99_new_SAT = c("SAT_delivered_new", "SBT_delivered_2min")))))

# The eligible days are those of step 05, which writes the columns, and of Analysis 2, which uses them.
quoted <- '"(\\w+)"'
step_05 <- str_match(readLines("code/helper/analysis_files.py"), paste0("^ +Definition\\(", quoted, ", ", quoted, ", ", quoted, ", ", quoted, "\\)"))
step_05 <- step_05[!is.na(step_05[, 1]), ]
step_05 <- setNames(step_05[, 5], paste0(step_05[, 2], "_delivered_", step_05[, 3]))
analysis_2 <- str_match(readLines("code/ABTRISE_02_criterion_c.R"), paste0("= c\\(\"S[AB]T\", ", quoted, ", ", quoted, "\\)"))
analysis_2 <- analysis_2[!is.na(analysis_2[, 1]), ]
analysis_2 <- setNames(analysis_2[, 3], analysis_2[, 2])
stopifnot(length(step_05) >= 20, length(analysis_2) >= 15,
          identical(unname(step_05[names(ELIGIBLE_DAYS)]), unname(ELIGIBLE_DAYS)),
          identical(unname(ELIGIBLE_DAYS[names(analysis_2)]), unname(analysis_2)))

# ---- delivery by hospital: eight made-up ventilator days --------------------------------
# Hospital B has no eligible day. S3 has its own eligible days. S8 counts on the eligible days of the main rule.
days <- tribble(
  ~hospital_id, ~SAT_eligible, ~SAT_delivered_primary, ~SAT_eligible_dex_off, ~SAT_delivered_dex_off, ~SAT_delivered_or_extubated, ~SBT_eligible, ~SBT_delivered_2min,
  "A",          1,             1,                      1,                     1,                      1,                           1,             0,
  "A",          1,             0,                      0,                     0,                      1,                           1,             1,
  "A",          0,             0,                      1,                     1,                      0,                           NA,            NA,   # eligible for S3 only
  "A",          1,             0,                      1,                     0,                      0,                           0,             0,
  "B",          0,             0,                      0,                     0,                      0,                           0,             0,
  "B",          0,             0,                      0,                     0,                      0,                           0,             0,
  "C",          1,             1,                      1,                     1,                      1,                           1,             1,
  "C",          0,             1,                      0,                     0,                      1,                           1,             0)    # a trial on a day that is not eligible
few <- delivery_definitions(DAILY_TRIAL, c(DAY_ALTERNATIVES["S3_dex_off_SAT"], RATE_ONLY_ALTERNATIVES))
counts <- delivery_counts_by_hospital(days, few)
counted <- function(hospital, label, of_trial) {
  row <- filter(counts, hospital_id == hospital, definition == label, trial == of_trial)
  stopifnot(nrow(row) == 1)
  c(row$n_vent_days, row$n_eligible_days, row$n_delivered)
}

stopifnot(identical(names(counts), c("hospital_id", "trial", "definition", "delivered_column", "eligible_column",
                                     "n_vent_days", "n_eligible_days", "n_delivered")),
          nrow(counts) == 3 * 4, identical(unique(counts$hospital_id), c("A", "B", "C")),
          identical(unique(counts$definition), c("Main", "S3_dex_off_SAT", "S8_or_extubated_SAT")))
stopifnot(counted("A", "Main", "SAT") == c(4, 3, 1), counted("A", "Main", "SBT") == c(4, 2, 1),   # a day without a value is not eligible
          counted("A", "S3_dex_off_SAT", "SAT") == c(4, 3, 2),                                     # its own eligible days
          counted("A", "S8_or_extubated_SAT", "SAT") == c(4, 3, 2),
          counted("B", "Main", "SAT") == c(2, 0, 0), counted("B", "Main", "SBT") == c(2, 0, 0),
          counted("B", "S3_dex_off_SAT", "SAT") == c(2, 0, 0), counted("B", "S8_or_extubated_SAT", "SAT") == c(2, 0, 0),
          counted("C", "Main", "SAT") == c(2, 1, 1), counted("C", "Main", "SBT") == c(2, 2, 1),   # only on an eligible day
          counted("C", "S3_dex_off_SAT", "SAT") == c(2, 1, 1), counted("C", "S8_or_extubated_SAT", "SAT") == c(2, 1, 1))
s3 <- filter(counts, definition == "S3_dex_off_SAT")
stopifnot(s3$delivered_column == "SAT_delivered_dex_off", s3$eligible_column == "SAT_eligible_dex_off", s3$trial == "SAT")
# The counts of the main definition are those of delivery_rates in ABTRISE_01_setup_c.R.
stopifnot(sum(filter(counts, definition == "Main", trial == "SAT")$n_eligible_days) == sum(days$SAT_eligible),
          sum(filter(counts, definition == "Main", trial == "SBT")$n_delivered) == sum(days$SBT_delivered_2min, na.rm = TRUE))
# A column that File 1 does not have stops.
stopifnot(stops(delivery_counts_by_hospital(select(days, -SAT_eligible_dex_off), few)))

# ---- Table 1 in ranges: medians of all sites ---------------------------------------------
grids <- list(Age = range_grid("whole", c(18, 50, 70)), `Mean PEEP (cmH2O)` = range_grid("continuous", c(0, 5, 10)),
              Share = range_grid("continuous", c(0, 0.001, 0.5), end = 1))
people <- list(Overall = data.frame(age = c(18, 49, 50, 69, 70, 95, NA), peep = c(0, 4.99, 5, 9.9, 10, 30, 7), share = c(0, 0, 0.0005, 0.3, 0.5, 1, 1)))
ranges <- table1_ranges(people, data.frame(variable = names(grids), kind = "continuous", column = c("age", "peep", "share")), grids)
stopifnot(identical(names(ranges), c("variable", "group", "scale", "from", "to", "n")),
          ranges$n[ranges$variable == "Age"] == c(2, 2, 2), identical(ranges$to[ranges$variable == "Age"], c(49, 69, NA)),      # whole: both ends included
          ranges$n[ranges$variable == "Mean PEEP (cmH2O)"] == c(2, 3, 2), identical(ranges$to[ranges$variable == "Mean PEEP (cmH2O)"], c(5, 10, NA)),
          ranges$n[ranges$variable == "Share"] == c(3, 1, 3), identical(ranges$to[ranges$variable == "Share"], c(0.001, 0.5, 1)))  # the last range holds its end
# A number without a grid stops: its median could not be pooled.
stopifnot(stops(table1_ranges(people, data.frame(variable = "Weight", kind = "continuous", column = "age"), grids)))

# ---- the two tables of ABTRISE_01_setup_c.R agree ---------------------------------------
# The script builds its text Table 1 from one set of calls and the table for pooling from the list TABLE1_ROWS.
# Here both run on 200 made-up hospitalizations: the same variables in the same order, and the same numbers.
script <- parse("code/ABTRISE_01_setup_c.R")
assigned <- vapply(script, function(line) if (is.call(line) && identical(line[[1]], as.name("<-"))) deparse(line[[2]])[1] else "", "")
from_script <- function(name) {
  stopifnot(sum(assigned == name) == 1)
  eval(script[[which(assigned == name)]], globalenv())
}
for (name in c("med_iqr", "n_pct", "n_pct_cat", "build_row", "build_t1_rows", "TABLE1_ROWS", "TABLE1_PEOPLE", "GIVEN_ANY_DAY", "t1_for_pooling")) from_script(name)

# Who was eligible, and for whom the signature found the trial: both on the same ventilator days, 1 to 28 (D-101). Patient B had a
# trial on a day that was not eligible, and patient C has no value for it.
df_pp <- data.frame(hospitalization_id = c("A", "A", "B", "B", "C"), SAT_eligible = c(1, 1, 1, 0, 1), SBT_eligible = c(0, 1, 0, 0, 1),
                    SAT_delivered_primary = c(0, 1, 0, 1, NA), SBT_delivered_2min = c(0, 0, 0, 0, 1))
from_script("hosp_elig")
stopifnot(hosp_elig$any_SAT_eligible, identical(hosp_elig$any_SAT_found, c(TRUE, FALSE, FALSE)),
          identical(hosp_elig$any_SBT_eligible, c(TRUE, FALSE, TRUE)), identical(hosp_elig$any_SBT_found, c(FALSE, FALSE, TRUE)))

n <- 200
sometimes_missing <- function(values) replace(values, sample(n, 15), NA)
df_t1 <- data.frame(hospitalization_id = seq_len(n),
                    sex = sometimes_missing(sample(c("Female", "Male"), n, TRUE)),
                    hospital_type = factor(sample(c("academic", "community"), n, TRUE)),
                    icu_type = icu_type(sometimes_missing(sample(c(names(ICU_TYPE), "burn_icu"), n, TRUE))),
                    any_SAT_eligible = runif(n) < 0.7, any_SBT_eligible = runif(n) < 0.6)
df_t1$any_either_eligible <- df_t1$any_SAT_eligible | df_t1$any_SBT_eligible
df_t1$any_SAT_found <- df_t1$any_SAT_eligible & runif(n) < 0.5
df_t1$any_SBT_found <- df_t1$any_SBT_eligible & runif(n) < 0.3
numbers <- setdiff(c(TABLE1_ROWS$column[is.na(TABLE1_ROWS$level)], TABLE1_PEOPLE$column[TABLE1_PEOPLE$kind == "continuous"], unlist(GIVEN_ANY_DAY)), names(df_t1))
flags <- setdiff(TABLE1_ROWS$column[which(TABLE1_ROWS$level == "Yes")], names(df_t1))
for (column in numbers) df_t1[[column]] <- sometimes_missing(round(runif(n, 0, 40), 2))
for (column in flags) df_t1[[column]] <- sometimes_missing(rbinom(n, 1, 0.4))
stopifnot(length(setdiff(TABLE1_ROWS$column, names(df_t1))) == 0)
for (column in c("race", "ethnicity", "language")) df_t1[[column]] <- sometimes_missing(sample(c("a", "b"), n, TRUE))

for (name in c("d_all", "d_sat", "d_sbt", "d_either", "t1_groups")) from_script(name)
sizes <- vapply(t1_groups, nrow, 0L)
text <- build_t1_rows(d_all, d_sat, d_sbt, d_either, sizes[[1]], sizes[[2]], sizes[[3]], sizes[[4]])
text <- text[startsWith(text$variable, "  "), ]                                   # the rows with numbers
variables <- from_script("t1_variables")
pooled <- table1_pooling(t1_groups, variables)

stopifnot(identical(names(t1_groups), c("Overall", "SAT-Eligible", "SBT-Eligible", "Either-Eligible")),
          identical(trimws(text$variable), TABLE1_ROWS$text_row),
          identical(unique(pooled$variable), c(unique(TABLE1_ROWS$variable), TABLE1_PEOPLE$variable)),
          setequal(names(TABLE1_GRIDS), variables$variable[variables$kind == "continuous"]), sizes > 20, sizes[-1] < n)
one_decimal <- function(x) round(x, 1)
for (i in seq_len(nrow(TABLE1_ROWS))) for (g in seq_along(t1_groups)) {
  row <- pooled_row(pooled, TABLE1_ROWS$variable[i], names(t1_groups)[g], TABLE1_ROWS$level[i])
  as_text <- if (row$kind == "continuous") paste0(one_decimal(row$median), " (", one_decimal(row$q25), "-", one_decimal(row$q75), ")")
             else paste0(row$n, " (", one_decimal(100 * row$n / row$n_group), "%)")
  stopifnot(row$n_group == sizes[[g]], identical(as_text, text[[g + 1]][i]))
}
# The eligible patients by whether the signature found the trial: two groups that add up to the eligible patients, level by level.
parts <- from_script("t1_by_trial")
split <- table1_pooling(c(t1_groups, parts), variables)
in_group <- function(group) split[split$group == group & split$kind == "categorical", ]$n
stopifnot(identical(names(parts), c("SAT-Found", "SAT-Not found", "SBT-Found", "SBT-Not found")),
          nrow(parts[["SAT-Found"]]) == sum(df_t1$any_SAT_found), nrow(parts[["SBT-Found"]]) == sum(df_t1$any_SBT_found),
          all(in_group("SAT-Found") + in_group("SAT-Not found") == in_group("SAT-Eligible")),
          all(in_group("SBT-Found") + in_group("SBT-Not found") == in_group("SBT-Eligible")))
# The levels that the text table does not show are there too: the other sex, the other hospital type, No.
stopifnot(pooled_row(pooled, "Sex", "Overall", "Female")$n == sum(df_t1$sex == "Female", na.rm = TRUE),
          pooled_row(pooled, "Sex", "Overall", "Female")$n_missing == 15,
          pooled_row(pooled, "Hospital type", "Overall", "community")$n == sum(df_t1$hospital_type == "community"))

# A sedative or an opioid on any day: a class counts when one of its drugs was given.
any_day <- function(...) sum(rowSums(df_t1[c(...)] > 0, na.rm = TRUE) > 0)
stopifnot(pooled_row(pooled, "Propofol (any day)", "Overall", "Yes")$n == any_day("propofol_mean"),
          pooled_row(pooled, "Benzodiazepine (any day)", "Overall", "Yes")$n == any_day("midazolam_mean", "lorazepam_mean"),
          pooled_row(pooled, "Ketamine (any day)", "Overall", "No")$n == n - any_day("ketamine_mean"),
          pooled_row(pooled, "Body mass index", "Overall")$n == sum(!is.na(df_t1$bmi)))

cat("Site summaries passed\n")
