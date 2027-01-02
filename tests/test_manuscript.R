# Tests of the tables and figures of the paper. Made-up numbers only. Run from the root of the repository:
#   Rscript --vanilla tests/test_manuscript.R
suppressPackageStartupMessages({ library(dplyr); library(ggplot2); library(patchwork) })
source("code/coordinating/manuscript.R")
stops <- function(expression) inherits(try(expression, silent = TRUE), "try-error")
made_up <- function(...) data.frame(..., check.names = FALSE, stringsAsFactors = FALSE)
cell <- function(table, label, column) table$rows[trimws(without_marks(table$rows[[1]])) == label, column]

# ---- numbers in the style of JAMA ----
stopifnot(identical(count_text(c(0, 9999, 15938, NA)), c("0", "9999", "15 938", "NR")),
          identical(percent_text(c(46.25, 33.33), c(783, 99)), c("46.2", "33")),                       # no decimals below 100 patients
          identical(p_text(c(0.0004, 0.0042, 0.01, 0.046, 0.0496, 0.2, 0.995, NA)), c("<.001", ".004", ".01", ".046", ".050", ".20", ">.99", "NE")),
          identical(ratio_cell(c(0.561, NA, 2), c(0.42, NA, NA), c(0.749, NA, NA)), c("0.56 (0.42-0.75)", "NE", "2.00")),
          identical(span_text("-1.2", "0.4"), "-1.2 to 0.4"))

# ---- counts of 1 to 10 ----
stopifnot(identical(is_small(c(0, 1, 10, 11, NA)), c(FALSE, TRUE, TRUE, FALSE, FALSE)),
          identical(censor_parts(c(200, 50, 4)), c("", "NR", "<11")),           # 50 and the total would give the 4 back
          identical(censor_parts(c(200, 3, 4)), c("", "<11", "<11")),           # two unknown counts hide each other
          identical(censor_parts(c(200, 50, 0)), c("", "", "")),
          identical(censor_parts(c(200, 50, NA)), c("", "NR", "")),             # a site hid its count
          identical(censor_split(cbind(c(200, 50, 4), c(300, 70, 60))), cbind(c("", "NR", "<11"), c("", "NR", "NR"))),     # the whole group is printed too
          identical(censor_split(cbind(c(200, 4), c(300, 60))), cbind(c("NR", "<11"), c("NR", "NR"))),
          identical(censor_split(cbind(c(200, 40), c(300, 0))), matrix("", 2, 2)),
          identical(censor_of(c(5, 95, 50), 100), c("<11", "NR", "")),
          identical(count_percent(c(0, 7, 362, 995), c(50, 783, 783, 1000)), c("0", "<11", "362 (46.2)", "NR")))

# ---- a table: footnotes get their letter by place, headings left to right and then the rows ----
rows <- made_up("Outcome" = c("Main", "  Death[^second]"), "No.[^first]" = c("", "12[^second]"))
table <- paper_table(rows, "A Title", "NE, not estimated; No, number.", c(second = "B.", first = "A.", unused = "C."))
stopifnot(identical(names(table$notes), c("first", "second")), identical(is_section(table$rows), c(TRUE, FALSE)),
          identical(table$abbreviations, "No, number."),                        # NE is not in the table
          stops(paper_table(rows, "A Title", "", c(second = "B."))),            # a mark without its footnote
          stops(paper_table(rows, paste(rep("word", 16), collapse = " "), "", c(second = "B.", first = "A."))),
          stops(paper_table(rows[0, ], "A Title", "", c(second = "B.", first = "A."))))

# ---- Table 1 ----
category <- function(variable, level, group, n_group, n, n_low = n, n_high = n) {
  made_up(variable, kind = "categorical", level, group, n_group, n, n_low, n_high, percent_low = 100 * n_low / n_group, percent_high = 100 * n_high / n_group,
          mean = NA, sd = NA, median_cell = NA)
}
number <- function(variable, group, n, median_cell) {
  made_up(variable, kind = "continuous", level = NA, group, n_group = n, n, n_low = n, n_high = n, percent_low = NA, percent_high = NA, mean = 0.5, sd = 0.25, median_cell)
}
pooled <- rbind(
  number("Age", "Overall", 1000, "63 (49-73)"), number("Age", "SAT-Eligible", 800, "62 (49-73)"), number("Age", "SBT-Eligible", 400, "not available"),
  category("Sex", c("Female", "Male"), "Overall", 1000, c(450, 550)), category("Sex", c("Female", "Male"), "SAT-Eligible", 800, c(445, 355)),
  category("Sex", c("Female", "Male"), "SBT-Eligible", 400, c(150, 250)),
  category("Race", c("unknown", "white", "other", "asian"), "Overall", 1000, c(100, 795, 100, 5)),
  category("Race", c("unknown", "white", "other", "asian"), "SAT-Eligible", 800, c(80, NA, 70, NA), c(80, 640, 70, 2), c(80, 648, 70, 10)),
  category("Race", c("unknown", "white", "other", "asian"), "SBT-Eligible", 400, c(0, 400, 0, 0)),
  category("In-hospital death", c("No", "Yes"), "Overall", 1000, c(800, 200)), category("In-hospital death", c("No", "Yes"), "SAT-Eligible", 800, c(650, 150)),
  category("In-hospital death", c("No", "Yes"), "SBT-Eligible", 400, c(396, 4)))
table1 <- characteristics_table(pooled, "Characteristics")
stopifnot(identical(names(table1$rows)[2:3], c("All\n(n = 1000)", "SAT eligible[^overlap]\n(n = 800)")),
          identical(trimws(table1$rows[[1]])[c(1, 2, 3)], c("Demographic", "Age, median (IQR), y", "Sex, No. (%)")),
          identical(cell(table1, "Age, median (IQR), y", 4), "NR"),
          identical(cell(table1, "Female", 2), "450 (45.0)"),
          identical(cell(table1, "Female", 3), "NR"),                           # 450 - 445 = 5 women were not eligible
          identical(trimws(table1$rows[[1]])[7:10], c("Asian", "White", "Other", "Unknown")),
          identical(cell(table1, "Asian", 2), "<11"), identical(cell(table1, "Other", 2), "NR"), identical(cell(table1, "Unknown", 2), "100 (10.0)"),
          identical(cell(table1, "Asian", 3), "<11"), identical(cell(table1, "White", 3), "640-648 (80.0-81.0)"),
          identical(cell(table1, "Unknown", 4), "0"),
          identical(cell(table1, "In-hospital death, No. (%)", 4), "<11"),
          identical(names(table1$notes), c("overlap", "race")))

# The eligible patients by whether a trial was found: the three columns do not give a small count back.
in_parts <- rbind(
  number("Age", "SAT-Eligible", 800, "62 (49-73)"), number("Age", "SAT-Found", 500, "60 (48-71)"), number("Age", "SAT-Not found", 300, "66 (51-77)"),
  category("Sex", c("Female", "Male"), "SAT-Eligible", 800, c(400, 400)), category("Sex", c("Female", "Male"), "SAT-Found", 500, c(260, 240)), category("Sex", c("Female", "Male"), "SAT-Not found", 300, c(140, 160)),
  category("Race", c("asian", "other", "white"), "SAT-Eligible", 800, c(54, 46, 700)), category("Race", c("asian", "other", "white"), "SAT-Found", 500, c(4, 26, 470)),
  category("Race", c("asian", "other", "white"), "SAT-Not found", 300, c(50, 20, 230)))
found <- trial_found_table(in_parts, "SAT")
stopifnot(identical(names(found$rows)[2:4], c("SAT eligible\n(n = 800)", "SAT found[^found]\n(n = 500)", "SAT not found[^found]\n(n = 300)")),
          identical(unname(unlist(found$rows[trimws(found$rows[[1]]) == "Female", -1])), c("400 (50.0)", "260 (52.0)", "140 (46.7)")),
          identical(unname(unlist(found$rows[trimws(found$rows[[1]]) == "Asian", -1])), c("54 (6.8)", "<11", "NR")),
          identical(unname(unlist(found$rows[trimws(found$rows[[1]]) == "Other", -1])), c("46 (5.8)", "NR", "NR")),
          identical(names(found$notes), c("found", "race")), stops(trial_found_table(in_parts, "SBT")))

# ---- agreement: percents with a small cell, without the counts that give it back ----
agreement <- function(trial, TP, FP, FN, TN) {
  metrics <- c("Positive percent agreement", "Negative percent agreement", "Overall percent agreement", "Positive predictive value", "Negative predictive value", "Kappa")
  made_up(trial, sensitivity_label = "primary", metric = metrics, from_summed_cells = 0.765, TP, TN, FP, FN, n_hospitals = 12, share_pooled = 87.39, conf.low = 82.5, conf.high = 91.03,
          method = c("summed counts, Wilson interval", rep("mixed model", 5)), n_hospitals_left_out = 0, n_hospitals_in_range = c(12, 4, 12, 12, 12, 0),
          hospital_q1 = 80, hospital_median = 85.25, hospital_q3 = 90, n_hospitals_together = 0)
}
measures <- function(trial, definition = "primary") {
  made_up(trial, sensitivity_label = definition, measure = AGREEMENT_LABELS$measure, estimate = 0.765, conf.low = -0.1, conf.high = 0.804)
}
charted_days <- function(...) transform(agreement(...), sensitivity_label = CHARTED_DAYS[[trial[1]]])
years <- made_up(trial = c("SAT", "SBT"), n_sites = 8, n_sites_used = 6, n_hospitals = 20, n_hospitals_used = c(12, 0), n_years = 60, n_years_used = c(30, 0), n_years_screen_only = c(5, 0),
                 n_hospitalizations = 9000, n_hospitalizations_used = c(4500, 0), n_eligible_days = 1000, n_eligible_days_used = c(680, 0), n_delivered = c(300, 200), n_delivered_used = c(250, 0))
both <- rbind(agreement("SAT", 200, 50, 30, 400), charted_days("SAT", 200, 30, 30, 100), agreement("SBT", 200, 50, 4, 400), charted_days("SBT", 200, 45, 4, 400))
all_measures <- rbind(measures("SAT"), measures("SAT", CHARTED_DAYS[["SAT"]]), measures("SBT"), measures("SBT", CHARTED_DAYS[["SBT"]]))
table2 <- agreement_table(both, all_measures, years)
stopifnot(cell(table2, "Hospitals, No./total No.", "SAT") == "12/20", cell(table2, "Hospital-years, No./total No.", "SAT") == "30/60",
          cell(table2, "Hospitalizations, No. (% of all)", "SAT") == "4500 (50.0)",
          all(cell(table2, "Eligible days compared, No. (% of all)", 2:3) == c("680 (68.0)", "NR")),
          cell(table2, "Flowsheet only", "SBT") == "<11", cell(table2, "Neither", "SBT") == "NR", cell(table2, "Neither", "SAT") == "400 (58.8)",
          cell(table2, "Positive percent agreement (sensitivity)", "SAT") == "87.4 (82.5-91.0)[^summed]", cell(table2, "Positive percent agreement", "SAT") == "85.2 (80.0-90.0)",
          cell(table2, "Overall percent agreement (accuracy)", "SAT") == "87.4 (82.5-91.0)", cell(table2, "Overall percent agreement", "SAT") == "85.2 (80.0-90.0)",
          cell(table2, "Negative percent agreement (specificity)", "SAT") == "87.4 (82.5-91.0)", cell(table2, "Negative percent agreement", "SAT") == "NE",   # fewer than 5 hospitals
          cell(table2, "Positive predictive value (precision)", "SAT") == "87.4 (82.5-91.0)", cell(table2, "Positive predictive value", "SAT") == "85.2 (80.0-90.0)",
          all(cell(table2, "Negative predictive value", "SAT") == c("87.4 (82.5-91.0)", "85.2 (80.0-90.0)")),
          cell(table2, "Difference, percentage points", "SAT") == "0.8 (-0.1 to 0.8)",
          cell(table2, "Cohen κ", "SAT") == "0.77 (-0.10 to 0.80)", cell(table2, "Cohen κ (95% CI)", "SAT") == "0.77 (-0.10 to 0.80)",
          cell(table2, "Eligible days, No. (% of those compared)", "SAT") == "360 (52.9)",
          cell(table2, "Negative percent agreement, % (95% CI)", "SBT") == "NR",                                  # 5 days fewer than in the main analysis
          !any(c("left_out", "together") %in% names(table2$notes)),
          "left_out" %in% names(agreement_table(transform(both, n_hospitals_left_out = 1), all_measures, years)$notes),
          "together" %in% names(agreement_table(transform(both, n_hospitals_together = 2), all_measures, years)$notes))
no_flowsheet <- agreement_table(bind_rows(agreement("SAT", 0, 0, 0, 0), agreement("SBT", 200, 50, 30, 400)), all_measures, years)
stopifnot(all(no_flowsheet$rows$SAT %in% c("NA", "")), cell(no_flowsheet, "Cohen κ (95% CI)", "SBT") == "NE",
          all(agreement_table(both[both$trial == "SAT", ], all_measures, years)$rows$SBT %in% c("NA", "")))

# The hospital-years used and the others: a small count is not given back by the other column.
used_years <- charted_years_table(years, both)$rows
stopifnot(identical(unname(unlist(used_years[1, -1])), c("12", "8", "0", "20")), identical(unname(unlist(used_years[3, 2:3])), c("NA", "5")),
          identical(unname(unlist(used_years[5, 2:3])), c("680", "320")), identical(unname(unlist(used_years[6, 2:3])), c("250 (36.8)", "50 (15.6)")),
          all(used_years[5:6, 4:5] == "NR"))                                                                      # Table 2 has a small cell for the SBT
stopifnot(all(charted_years_table(years[1, ], both)$rows[4:5] == "NA"))

# eTable 8 has all eligible days and all trials found. With 1 to 10 of them outside Table 2, no count of Table 2 is printed,
# and all summed-day ratios (including summed PPA/NPA, OPA, PPV, NPV, prevalence, F1, kappa, eTable 6) are suppressed as NR
# while mixed-model estimates keep their CIs so integer counts cannot be reconstructed (S2/S3).
only_sat <- both[both$trial == "SAT", ]
for (outside in list(transform(years, n_eligible_days = 685, n_delivered = 250), transform(years, n_delivered = 255), transform(years, n_eligible_days_used = c(685, 0)))) {
  few <- agreement_table(both, all_measures, outside)
  stopifnot(cell(few, "Signature and flowsheet", "SAT") == "NR", cell(few, "Eligible days compared, No. (% of all)", "SAT") == "NR",
            cell(few, "By the signature", "SAT") == "NR", cell(few, "By the flowsheet", "SAT") == "NR",
            cell(few, "F1 score", "SAT") == "NR", cell(few, "Cohen κ", "SAT") == "NR",
            cell(few, "Positive percent agreement (sensitivity)", "SAT") == "NR",                                 # summed counts suppressed when counts hidden (S3)
            cell(few, "Negative percent agreement (specificity)", "SAT") == "87.4 (82.5-91.0)",                  # mixed model keeps its CI
            !"summed" %in% names(few$notes),
            all(charted_years_table(outside, both)$rows[5:6, 2:3] == "NR"),
            all(cell(all_measures_table(all_measures, both, outside), "PABAK", 2:3) == "NR"),
            grepl("(30 of 60 hospital-years). The", agreement_text(both, all_measures, outside), fixed = TRUE),
            grepl("negative percent agreement was 87.4% (95% CI, 82.5-91.0)", agreement_text(both, all_measures, outside), fixed = TRUE),
            !grepl("positive percent agreement", agreement_text(both, all_measures, outside), fixed = TRUE),
            !grepl("0.8%", agreement_text(both, all_measures, outside), fixed = TRUE),
            !grepl("0.77", agreement_text(both, all_measures, outside), fixed = TRUE))
}

# S2 + S3: all-summed metrics when 5 eligible days fall outside Table 2 AND every compared day was charted (primary == charted_days),
# AND when the 10% sensitivity selects the exact same cohort as primary while 5 days are missing from primary hospital-years (eTable 5).
# Table 2, eTable 7, eTable 6, and Results must suppress ALL summed ratios (including PPA and NPA) and kappa as NR.
all_summed <- rbind(
  transform(agreement("SAT", 200, 50, 30, 400), method = "summed counts, Wilson interval"),
  transform(charted_days("SAT", 200, 50, 30, 400), method = "summed counts, Wilson interval"),
  transform(agreement("SAT", 200, 50, 30, 400), sensitivity_label = "2S22_10pct_charted_SAT", method = "summed counts, Wilson interval"),
  transform(agreement("SBT", 200, 50, 4, 400), method = "summed counts, Wilson interval"))
outside_5 <- transform(years, n_eligible_days = 685, n_delivered = 250)
outside_used_5 <- transform(years, n_eligible_days = 1000, n_delivered = 300, n_eligible_days_used = c(685, 0), n_delivered_used = c(250, 0))
t2_sum <- agreement_table(all_summed, all_measures, outside_5)
et7_sum <- agreement_definitions_table(all_summed, outside_5)$rows
et7_used5 <- agreement_definitions_table(all_summed, outside_used_5)$rows
sat_primary_et7 <- et7_sum[2, ]
sat_charted_et7 <- et7_sum[grepl("delivery entry", et7_sum$Definition), ]
sat_10pct_used5 <- et7_used5[grepl("10%", et7_used5$Definition), ]
sbt_primary_et7 <- et7_sum[trimws(et7_sum$Definition) == "Main definition", ][2, ]
stopifnot(cell(t2_sum, "Positive percent agreement (sensitivity)", "SAT") == "NR",
          cell(t2_sum, "Negative percent agreement (specificity)", "SAT") == "NR",
          cell(t2_sum, "Overall percent agreement (accuracy)", "SAT") == "NR",
          cell(t2_sum, "Positive predictive value (precision)", "SAT") == "NR",
          cell(t2_sum, "Negative predictive value", "SAT")[1] == "NR",
          cell(t2_sum, "Negative percent agreement, % (95% CI)", "SAT") == "NR",
          cell(t2_sum, "Positive predictive value, % (95% CI)", "SAT") == "NR",
          cell(t2_sum, "Cohen κ (95% CI)", "SAT") == "NR",
          # eTable 7 matches Table 2 on primary, charted_days, identical 10% cohort (S2), and small-cell SBT (S3)
          all(unlist(sat_primary_et7[-1]) == "NR"),
          all(unlist(sat_charted_et7[-1]) == "NR"),
          all(unlist(sat_10pct_used5[-1]) == "NR"),
          all(unlist(sbt_primary_et7[-1]) == "NR"),
          grepl("Summed-day agreement measures were not reported to protect counts of 1 to 10 days.",
                agreement_text(all_summed, all_measures, outside_5), fixed = TRUE))

# A line on a different day subset/superset than the main analysis is not printed when 1 to 10 days differ in any cell.
broader <- function(TN) transform(agreement("SAT", 200, 50, 30, TN), sensitivity_label = "2S22_10pct_charted_SAT")
broader_row <- function(TN) {
  rows <- agreement_definitions_table(rbind(only_sat, broader(TN), agreement("SBT", 200, 50, 30, 400)), years)$rows
  unname(unlist(rows[grepl("10%", rows$Definition), ]))
}
charted_sbt <- agreement_definitions_table(both, years)$rows
more_charted <- agreement_table(rbind(only_sat, charted_days("SAT", 200, 55, 30, 100)), all_measures, years)      # other hospitals than in the main analysis
stopifnot(cell(more_charted, "Negative percent agreement, % (95% CI)", "SAT") == "NR")
stopifnot(grepl("10%", broader_row(500)[1]), startsWith(broader_row(500)[2], "87.4"), all(broader_row(405)[-1] == "NR"),
          all(broader_row(350)[-1] == "NR"),                                                                     # fewer days in 10pct superset than 50pct primary: non-nested
          all(charted_sbt[nrow(charted_sbt), -1] == "NR"),
          charted_sbt[trimws(charted_sbt$Definition) == "Main definition", 2][2] == "NR",                        # SBT has FN = 4: summed PPA touches small cell
          charted_sbt[trimws(charted_sbt$Definition) == "Main definition", 5][2] == "NR")                        # SBT kappa suppressed while counts are hidden

# Every hospital hid a cell: the trial was charted, and its agreement is not estimated.
all_hidden <- rbind(only_sat, transform(agreement("SBT", 0, 0, 0, 0), n_hospitals_left_out = 3))
stopifnot(all(agreement_table(all_hidden, all_measures, years)$rows$SBT %in% c("NE", "")), cell(all_measures_table(all_measures, all_hidden, years), "PABAK", 4) == "NE",
          grepl("agreement for the SBT could not be estimated", agreement_text(all_hidden, all_measures, years), fixed = TRUE))
stopifnot(identical(in_sentence(c("41.2", "41.2 (40.0-43.0)", "NE", "NR"), "%"), c("41.2%", "41.2% (95% CI, 40.0-43.0)", "not estimated", "not reported")))

# Every measure, on all days and on the charted days.
pooling <- new.env()
sys.source("code/coordinating/pooling.R", pooling)
every_measure <- all_measures_table(all_measures, both, years)
stopifnot(sum(!is_section(every_measure$rows)) == 16, setequal(AGREEMENT_LABELS$measure, pooling$AGREEMENT_MEASURES$measure),
          cell(every_measure, "PABAK", 2) == "0.77 (-0.10 to 0.80)", cell(every_measure, "PABAK", 4) == "NR", cell(every_measure, "PABAK", 5) == "NR",
          all(cell(all_measures_table(all_measures, both[both$sensitivity_label == "primary", ], years), "PABAK", c(3, 5)) == "NE"),     # every site hid a cell of these days
          cell(all_measures_table(all_measures, both[both$trial == "SAT", ], years), "PABAK", 5) == "NA")
stopifnot(any(grepl("^MIN_DAYS_FOR_RANGE <- 30$", readLines("code/coordinating/combine_sites.R", warn = FALSE))))       # the footnote of Table 2 says 30
# The lines of Analysis 2 have other numbers than the definitions.
stopifnot(identical(definition_of(c("primary", "2S17_hours_added_up_SAT", "2S8_30min_SBT", "2S21_nee_01_SBT", "2S5_charted_days_SAT", "2S23_10pct_charted_SBT")),
                    c("Main", "S12_hours_added_up", "S4_30min_SBT", "S14_nee_01_SBT", "charted_days", "10pct_charted")))

# S1: agreement_figure() detects hospitals omitted before agreement_by_hospital.csv is written (n_hospitals_left_out > 0)
# and Table 2 counts_hidden() panels, suppressing hospital Wilson CIs and summed-day pooled lines in affected panels.
fig_by_hosp <- made_up(
  trial = rep(c("SAT", "SBT"), each = 4), sensitivity_label = "primary",
  metric = rep(rep(c("Positive percent agreement", "Negative percent agreement"), each = 2), 2),
  events = rep(c(70, 80), 4), total = rep(100, 8), share = rep(c(70, 80), 4),
  conf.low = rep(c(60, 71), 4), conf.high = rep(c(78, 87), 4), in_range = TRUE)
fig_pooled_omit <- rbind(
  transform(agreement("SAT", 200, 50, 30, 400), method = "mixed model", n_hospitals_left_out = 0),
  transform(agreement("SBT", 200, 50, 30, 400), method = "summed counts, Wilson interval", n_hospitals_left_out = 1))
fig_years_clean <- transform(years, n_eligible_days = 1000, n_eligible_days_used = 680, n_delivered = 300, n_delivered_used = 250)
read_fig <- function(pooled_df, years_df) function(name) switch(name,
  "agreement_by_hospital.csv" = fig_by_hosp, "agreement_pooled.csv" = pooled_df, "flowsheet_years_pooled.csv" = years_df)
fig_omit <- agreement_figure(read_fig(fig_pooled_omit, fig_years_clean))
stopifnot(inherits(fig_omit$plot, "ggplot"),
          all(grepl("^SAT", as.character(fig_omit$plot$layers[[4]]$data$trial))),                                # SBT hospital CIs omitted due to n_hospitals_left_out = 1
          nrow(fig_omit$plot$layers[[4]]$data) == 4L,
          all(grepl("^SAT", as.character(fig_omit$plot$layers[[1]]$data$trial))),                                # SBT summed-day pooled line omitted
          grepl("hospital 95% CIs and summed-day lines are omitted", fig_omit$legend, fixed = TRUE))
outside_sat_only <- transform(fig_years_clean, n_eligible_days = c(685, 1000), n_delivered = c(250, 300))
fig_hidden_t2 <- agreement_figure(read_fig(
  rbind(transform(agreement("SAT", 200, 50, 30, 400), method = "summed counts, Wilson interval", n_hospitals_left_out = 0),
        transform(agreement("SBT", 200, 50, 30, 400), method = "mixed model", n_hospitals_left_out = 0)),
  outside_sat_only))
stopifnot(nrow(fig_hidden_t2$plot$layers[[4]]$data) == 4L,
          all(grepl("^SBT", as.character(fig_hidden_t2$plot$layers[[4]]$data$trial))),                           # SAT hidden via Table 2 counts_hidden (5 outside days)
          all(grepl("^SBT", as.character(fig_hidden_t2$plot$layers[[1]]$data$trial))))

# ---- outcomes ----
estimates <- function(model, role, measure, n_events = NA, pooled = TRUE, n_sites = 12) {
  made_up(model, term = c("SAT_delivered_primary", "SBT_delivered_2min"), role, measure, n_sites, pooled, estimate = c(1.25, 1.5), conf.low = c(1.1, 0.9), conf.high = c(1.4, 2.5),
          p.value = c(0.0004, 0.12), n_hospitalizations = 2000, n_patients_or_days = 9000, n_events)
}
models <- rbind(estimates("A3_primary_discrete_time", "primary", "Odds ratio", 1400), estimates("A5_ICU_LOS_ZTNB", "primary", "Rate ratio"),
                estimates("A5_mortality_logistic", "secondary", "Odds ratio", 8, pooled = FALSE, n_sites = 1),
                estimates("A5_mortality_anydeath", "other definition of death", "Odds ratio"))
table3 <- outcomes_table(models)
stopifnot(identical(trimws(table3$rows[[1]]), c("Primary outcomes", "Extubation, per ventilator day[^daily]", "ICU length of stay[^episode]",
                                                "Secondary outcomes", "In-hospital death or discharge to hospice[^episode]")),
          identical(unname(unlist(table3$rows[2, -1])), c("2000", "1400", "OR", "1.25 (1.10-1.40)", "<.001", "1.50 (0.90-2.50)", ".12")),
          table3$rows[3, 3] == "NA", table3$rows[5, 3] == "<11", table3$rows[5, 5] == "1.25 (1.10-1.40)[^single]",
          identical(names(table3$notes), c("ci", "daily", "episode", "single")),
          identical(trimws(checks_table(models)$rows[[1]]), c("In-hospital death or discharge to hospice", "Any recorded death")),
          stops(check_label("A5_mortality_a_new_check")))

# When SAT and SBT pooled different site counts for one model, Table 3 prints "SAT / SBT" rather than attaching SAT's denominator to SBT.
split_models <- models
split_models$n_hospitalizations[split_models$model == "A3_primary_discrete_time" & split_models$term == "SBT_delivered_2min"] <- 1800
split_models$n_events[split_models$model == "A3_primary_discrete_time" & split_models$term == "SBT_delivered_2min"] <- 1250
split_table3 <- outcomes_table(split_models)
stopifnot(identical(unname(unlist(split_table3$rows[2, 2:3])), c("2000 / 1800[^split_n]", "1400 / 1250[^split_n]")),
          "split_n" %in% names(split_table3$notes))

# eTable 9 known_effect_table prints distinct non-NA labels for the 4-level sbt_breakdown view alongside existing views.
ke_rows <- made_up(
  trial = c("SAT", "SBT", "SBT", "SBT", "SBT"),
  view = c("eligible_days", "eligible_days", "sbt_breakdown", "sbt_breakdown", "sbt_breakdown"),
  model = c("A3_known_effect_SAT_eligible_days", "A3_known_effect_SBT_eligible_days",
            rep("A3_known_effect_SBT_sbt_breakdown", 3)),
  term = c("SAT_trial", "SBT_trial", "SBT_held_30min", "SBT_short_not_cut_short", "SBT_cut_short"),
  measure = "Odds ratio", n_hospitalizations = 1000, n_events = 600,
  n_sites = 3, pooled = TRUE, estimate = 1.4, conf.low = 1.1, conf.high = 1.8, p.value = 0.004)
lm_rows <- made_up(
  model = c("A3_finegray_landmark", "A3_finegray_landmark"),
  term = c("SAT_prop_final_primary", "SBT_prop_final_2min"),
  measure = "Subdistribution hazard ratio", n_hospitalizations = 700, n_events = 400,
  n_sites = 3, pooled = TRUE, estimate = 1.2, conf.low = 1.0, conf.high = 1.4, p.value = 0.04)
ke_tab <- known_effect_table(ke_rows, lm_rows)
stopifnot(!anyNA(ke_tab$rows$Test),
          any(grepl("held >=30 min vs no SBT", ke_tab$rows$Test, fixed = TRUE)),
          any(grepl("<30 min not cut short vs no SBT", ke_tab$rows$Test, fixed = TRUE)),
          any(grepl("cut short by ventilation end vs no SBT", ke_tab$rows$Test, fixed = TRUE)))

# ---- the factors of delivery: an odds ratio per unit becomes that for the step of its label ----
factors <- made_up(trial = rep(c("SAT", "SBT"), each = 2), term = c("age", "sexMale"), pooled = c(TRUE, FALSE, TRUE, TRUE), estimate = c(0.99, 1.2, 1.01, 1), conf.low = 0.98, conf.high = 1.3)
factor_rows <- factor_forest_rows(factors)
stopifnot(identical(factor_rows$label[1:3], c("SAT", "Age, per 10 y", "Male sex")), nrow(factor_rows) == 18,
          isTRUE(all.equal(factor_rows$estimate[2:3], c(0.99^10, 1.2))), isTRUE(all.equal(factor_rows$conf.low[2], 0.98^10)),
          identical(factor_rows$kind[1:3], c("heading", "estimate", "single")), identical(forest_text(factor_rows)[5], "Not estimated"),
          inherits(factor_forest(factors, "Odds ratio (95% CI)"), "ggplot"))

# ---- the flow diagram ----
flow_part <- function(diagram, kind, step, line, label, n) made_up(diagram, kind, step, line, label, n)
flow <- rbind(
  flow_part("cohort", "box", "all", c("hospitalizations", "patients"), c("Hospitalizations", "Patients"), c(12000, 9000)),
  flow_part("cohort", "exclusion", "age", c("total", "young", "period", "other"), c("Excluded", "Younger than 18 y", "Outside the study period", "Other"), c(2000, 1995, 5, 0)),
  flow_part("cohort", "box", "cohort", c("hospitalizations", "patients"), c("Hospitalizations in the cohort", "Patients"), c(10000, 8000)),
  flow_part("vent_days", "box", "vent_days", c("days", "hospitalizations", "patients"), c("Days", "Hospitalizations", "Patients"), c(50000, 9000, 7500)),
  flow_part("sat_days", "box", "eligible", c("days", "hospitalizations"), c("Days", "Hospitalizations"), c(20000, 6000)),
  flow_part("sat_days", "panel", "primary_delivery", "delivered", "Delivered", 5000),
  flow_part("sbt_days", "box", "eligible", c("days", "hospitalizations"), c("Days", "Hospitalizations"), c(15000, 5000)),
  flow_part("sbt_days", "panel", "SBT_delivery_2min_primary", "delivered", "Delivered", 7))
boxes <- flow_boxes(flow)
small_step <- flow
small_step$n[small_step$step == "cohort" & small_step$line == "hospitalizations"] <- 9004                 # 4 without a ventilator day
stopifnot(identical(boxes$place, c("main", "side", "main", "side", "main", "left", "right")),
          identical(boxes$text[2], "2000 Excluded\n  NR Younger than 18 y\n  <11 Outside the study period"),       # a reason with 0 is left out
          identical(boxes$text[4], "1000 Excluded\n  1000 No ventilator day"),
          identical(boxes$text[6], "20 000 SAT-eligible days\n  5000 With an SAT found (25.0%)"),
          grepl("<11 With an SBT found$", boxes$text[7]), stops(flow_boxes(small_step)))

# ---- the sentences of the Results: the numbers of the tables, and no small count ----
shares <- made_up(trial = c("SAT", "SBT"), definition = "Main", events = c(5000, 7), total = c(20000, 15000), n_hospitals = 23, share_pooled = c(24.04, 0.1), conf.low = c(20, 0), conf.high = c(28.5, 1),
                  method = "mixed model", hospital_min = c(10, NA), hospital_max = c(40.25, NA))
text <- results_text(flow, transform(pooled, n_sites = 12), shares, rbind(agreement("SAT", 200, 50, 30, 400), agreement("SBT", 0, 0, 0, 0)), all_measures, years, models)
text[] <- gsub(SPACE, " ", text)
stopifnot(identical(text[["Study Population"]], paste("The study included 9000 hospitalizations of 7500 patients with 50 000 ventilator days at 23 hospitals of 12 sites. Of these days,",
                                                      "20 000 were SAT eligible and 15 000 were SBT eligible (Figure 1). On ventilator days 1 to 28, 800 hospitalizations had an SAT-eligible day and 400 an SBT-eligible day. The median age was 63 (IQR, 49-73) years, and the patient was female in",
                                                      "450 (45.0%) hospitalizations (Table 1).")),
          identical(text[["Delivery of the Trials"]], paste("On ventilator days 1 to 28, the signature found an SAT on 5000 of 20 000 eligible days (25.0%). At a hospital with an average effect, delivery was 24.0% (95% CI, 20.0-28.5);",
                                                            "it was 10.0% at the lowest and 40.2% at the highest hospital. The signature found an SBT on <11 of 15 000 eligible days (Figure 2 and eTable 8).")),
          identical(text[["Agreement With the Flowsheet"]], paste("The SAT was charted in the flowsheet at 12 of 20 hospitals (30 of 60 hospital-years and 680 eligible days). The signature found an SAT on 0.8% (95% CI, -0.1 to 0.8) of these days, and the flowsheet on 0.8% (95% CI, -0.1 to 0.8). The positive percent agreement of the signature was 87.4% (95% CI, 82.5-91.0),",
                                                                  "the negative percent agreement 87.4% (95% CI, 82.5-91.0), the positive predictive value 87.4% (95% CI, 82.5-91.0), the F1 score 0.77 (95% CI, -0.10 to 0.80), and Cohen κ 0.77 (95% CI, -0.10 to 0.80).",
                                                                  "No hospital charted the SBT in the flowsheet (Table 2).")),
          startsWith(text[["Primary Outcomes"]], "For extubation, per ventilator day, the odds ratio was 1.25 (95% CI, 1.10-1.40; P < .001) for the SAT and 1.50 (95% CI, 0.90-2.50; P = .12) for the SBT. For ICU length of stay, the rate ratio was"),
          grepl("P < .001; 1 site) for the SAT", text[["Secondary Outcomes"]], fixed = TRUE))

# Figure 1 and eTable 8 together must not show a small number of eligible days after day 28.
after_day_28 <- transform(shares, n_hospitals_left_out = 0)
stopifnot(is.null(small_differences(flow, after_day_28)), identical(small_differences(flow, transform(after_day_28, total = c(19996, 14000))), "SAT"),
          is.null(small_differences(flow, transform(after_day_28, total = c(19996, 14000), n_hospitals_left_out = 1))))

layout <- flow_layout(boxes)
stopifnot(all(head(layout$bottom, -2) < layout$top[2:6]), layout$top[6] == layout$top[7], layout$bottom[6] == layout$bottom[7])     # no box lies on another
figure <- flow_figure(boxes)
drawn <- tempfile("flow_")
stopifnot(figure$height <= FIGURE_MAX_HEIGHT, all(file.exists(save_figure(figure$plot, drawn, width = 7, height = figure$height))))
unlink(paste0(drawn, c(".pdf", ".png")))

cat("Tables and figures of the paper passed\n")
