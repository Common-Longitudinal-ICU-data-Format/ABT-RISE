# Coordinating center: the pooled results as the tables of the paper, in the style of JAMA.
#
# Each function takes a table of combine_sites.R and gives one table of the paper: text only, ready to print.
# Nothing is estimated here. manuscript.R reads the files, calls these functions, and writes Word and CSV.
#
# The style (JAMA, Instructions for Authors, and the AMA Manual of Style, 11th edition):
#   - a count with its percent in one cell, "362 (46.2)"; no decimals when the group has fewer than 100
#   - a median with its interquartile range, a mean with its SD, and every estimate with its 95% CI
#   - P values without a zero before the point: 2 decimals, 3 below .01, and never below "<.001"
#   - 5 digits or more with a space, 15 938; 4 digits without one
#   - no empty cell, 2 spaces for an indent, footnotes with letters in the order of the table
#
# Small counts (D-98): a count of 1 to 10 is printed as "<11", and a number that would give it back as "NR".

# ---- 1. numbers as text ---------------------------------------------------------------------

SPACE <- " "          # a space at which no line breaks
NOT_REPORTED <- "NR"       # known here, and not printed
NOT_ESTIMATED <- "NE"      # no site could estimate it
NOT_APPLICABLE <- "NA"

count_text <- function(n) {
  text <- formatC(n, format = "d", big.mark = "")
  long <- !is.na(n) & n >= 10000
  text[long] <- gsub(",", SPACE, formatC(n[long], format = "d", big.mark = ","))
  ifelse(is.na(n), NOT_REPORTED, text)
}

# A number with a fixed number of decimals, which can differ from number to number.
decimals <- function(x, digits) ifelse(is.na(x), NOT_ESTIMATED, sprintf("%.*f", as.integer(ifelse(is.na(x), 0, digits)), as.numeric(x)))

# A percent: one decimal, and none in a group of fewer than 100.
percent_text <- function(percent, of) decimals(percent, ifelse(of < 100, 0, 1))

# "low-high". With a minus sign in it, "low to high".
span_text <- function(low, high) paste0(low, ifelse(startsWith(low, "-") | startsWith(high, "-"), " to ", "-"), high)

# An estimate with its interval: "0.56 (0.42-0.75)".
with_interval <- function(estimate, low, high, as_text) {
  ifelse(is.na(estimate), NOT_ESTIMATED,
         ifelse(is.na(low) | is.na(high), as_text(estimate), paste0(as_text(estimate), " (", span_text(as_text(low), as_text(high)), ")")))
}
ratio_cell <- function(estimate, low, high) with_interval(estimate, low, high, ratio_text)                       # ratio_text(): figures.R
share_cell <- function(estimate, low, high) with_interval(estimate, low, high, function(x) decimals(x, 1))

# A P value. One just below .05 keeps its third decimal, so that it is not printed as .05.
p_text <- function(p) {
  digits <- ifelse(p < 0.01 | (p < 0.05 & round(p, 2) == 0.05), 3, 2)
  text <- sub("^\\.010$", ".01", sub("^0", "", decimals(p, digits)))
  ifelse(is.na(p), NOT_ESTIMATED, ifelse(p < 0.001, "<.001", ifelse(p > 0.99, ">.99", text)))
}

# ---- 2. small counts ------------------------------------------------------------------------

LARGEST_CENSORED <- 10
SMALL <- paste0("<", LARGEST_CENSORED + 1)
is_small <- function(n) !is.na(n) & n >= 1 & n <= LARGEST_CENSORED

# What to print in place of each of the counts that add up to one total: "<11" for a small one, and "" for a count
# that can be printed. When exactly one count is not known to the reader, because it is small or because a site hid
# it (NA), the total gives it back: the next smallest is then "NR".
censor_parts <- function(n) {
  instead <- ifelse(is_small(n), SMALL, "")
  printed <- which(!is.na(n) & n > 0 & instead == "")
  if (sum(instead == SMALL | is.na(n)) == 1 && length(printed)) instead[printed[which.min(n[printed])]] <- NOT_REPORTED
  instead
}

# The same for a group that is split into two parts, when the whole group is printed beside them. `n` has a row for each
# level and a column for each part. The whole gives a count back that is hidden in one part only, so a level is hidden in
# both parts or in none. One hidden level alone is given back by the total of its part, so the next smallest goes with it.
censor_split <- function(n) {
  hidden <- rowSums(is_small(n) | is.na(n)) > 0
  if (sum(hidden) == 1) {
    others <- which(!hidden & rowSums(n == 0) == 0)
    if (length(others)) hidden[others[which.min(rowSums(n)[others])]] <- TRUE else hidden[] <- TRUE
  }
  instead <- matrix(ifelse(hidden, NOT_REPORTED, ""), nrow(n), 2)
  instead[is_small(n)] <- SMALL
  instead
}

# One count out of a total: both it and the rest must be 0 or above 10.
censor_of <- function(n, total) ifelse(is_small(n), SMALL, ifelse(is_small(total - n), NOT_REPORTED, ""))

# "362 (46.2)", or the text that stands in its place.
count_percent <- function(n, total, instead = censor_of(n, total)) {
  ifelse(instead != "", instead, ifelse(is.na(n) | is.na(total), NOT_REPORTED,
         ifelse(n == 0, "0", paste0(count_text(n), " (", percent_text(100 * n / total, total), ")"))))
}

# ---- 3. a table of the paper ----------------------------------------------------------------

# The abbreviations that a table holds: "NE, not estimated; NR, not reported." without "NE" in the table is "NR, not reported."
used_abbreviations <- function(abbreviations, texts) {
  each <- strsplit(sub("[.]$", "", abbreviations), "; ", fixed = TRUE)[[1]]
  short <- sub(",.*$", "", each)
  found <- vapply(short, function(one) any(grepl(paste0("(^|[^A-Za-z])", one, "([^A-Za-z]|$)"), texts)), TRUE)
  if (any(found)) paste0(paste(each[found], collapse = "; "), ".")
}

# A table of the paper.
#   rows           one row per line, all text. The first column holds the labels, and the names are the headings
#   title          at most 15 words (JAMA)
#   abbreviations  the abbreviations that the table can hold, in the order of the alphabet. Only those in it are kept
#   notes          the footnotes by name. A cell or a heading that ends in "[^name]" gets the letter of that note
# A row whose other cells are all empty is a section heading.
paper_table <- function(rows, title, abbreviations, notes = character(0)) {
  if (!nrow(rows)) stop("There are no rows for it")
  rows[] <- lapply(rows, as.character)
  texts <- c(names(rows), as.vector(t(rows)))
  used <- unique(unlist(regmatches(texts, gregexpr("(?<=\\[\\^)[a-z_]+(?=\\])", texts, perl = TRUE))))
  unknown <- setdiff(used, names(notes))
  if (length(unknown)) stop("No footnote for: ", paste(unknown, collapse = ", "))
  if (length(strsplit(title, " ")[[1]]) > 15) stop("A title has at most 15 words: ", title)
  list(rows = rows, title = title, abbreviations = used_abbreviations(abbreviations, texts), notes = notes[used])      # in the order of the table
}

mark <- function(text, note, where = TRUE) ifelse(rep_len(where, length(text)), paste0(text, "[^", note, "]"), text)
without_marks <- function(text) gsub("\\[\\^[a-z_]+\\]", "", text)
indent <- function(text) paste0("  ", text)
is_section <- function(rows) rowSums(rows[-1] != "") == 0

# Puts a heading above rows and indents them. Without rows there is no heading.
section <- function(heading, rows) {
  if (!nrow(rows)) return(rows)
  first <- rows[1, ]
  first[] <- as.list(c(heading, rep("", ncol(rows) - 1)))
  rows[[1]] <- indent(rows[[1]])
  rbind(first, rows)
}

CI_NOTE <- c(ci = "The sites were combined with a random-effects model (restricted maximum likelihood); the 95% CI is that of Hartung and Knapp.")

# ---- 4. characteristics ---------------------------------------------------------------------

# The lines of Table 1: the heading, the variable of table1_pooled.csv, and its label.
#   show  "median" or "mean" for a number, "levels" for every level, "yes" for the level Yes alone
characteristic <- function(heading, variable, label, show) data.frame(heading, variable, label, show, stringsAsFactors = FALSE)
TABLE1_LINES <- rbind(
  characteristic("Demographic", "Age", "Age, median (IQR), y", "median"),
  characteristic("Demographic", "Sex", "Sex, No. (%)", "levels"),
  characteristic("Demographic", "Race", "Race, No. (%)[^race]", "levels"),
  characteristic("Demographic", "Ethnicity", "Ethnicity, No. (%)[^race]", "levels"),
  characteristic("Setting", "Hospital type", "Hospital type, No. (%)", "levels"),
  characteristic("Setting", "ICU type", "ICU type, No. (%)", "levels"),
  characteristic("Severity of illness", "Charlson Comorbidity Index", "Charlson Comorbidity Index, median (IQR)[^cci]", "median"),
  characteristic("Severity of illness", "Mean SOFA score", "Mean SOFA score, median (IQR)[^sofa]", "median"),
  characteristic("Severity of illness", "Vasopressor use (any day)", "Vasopressor on any ventilator day, No. (%)", "yes"),
  characteristic("Ventilation and trials", "Vent days (index episode)", "Ventilator days, median (IQR)", "median"),
  characteristic("Ventilation and trials", "SAT-eligible days", "SAT-eligible days, median (IQR)", "median"),
  characteristic("Ventilation and trials", "SBT-eligible days", "SBT-eligible days, median (IQR)", "median"),
  characteristic("Outcome", "Extubated within 28d", "Extubated within 28 d, No. (%)", "yes"),
  characteristic("Outcome", "Ventilator-free days at 28d", "Ventilator-free days at 28 d, median (IQR)", "median"),
  characteristic("Outcome", "Index ICU admission LOS (days)", "ICU length of stay, median (IQR), d", "median"),
  characteristic("Outcome", "In-hospital death or hospice discharge", "In-hospital death or discharge to hospice, No. (%)", "yes"),
  characteristic("Outcome", "In-hospital death", "In-hospital death, No. (%)", "yes"))

# The flow diagrams count every ventilator day. All analyses of the sites use days 1 to 28 (section 2.4 of ABTRISE_01_setup_c.R).
DAYS_NOTE <- c(window = "Ventilator days 1 to 28, which all analyses use. Figure 1 counts every ventilator day.")

TABLE1_NOTES <- c(
  race = "From the electronic health record of each site, in the categories of the CLIF data model.",
  cci = "From 0; a higher score means more comorbidity.",
  sofa = "Mean of the daily scores on ventilator days. Each score ranges from 0 to 24; a higher score means more organ dysfunction.",
  overlap = "The groups overlap: one hospitalization can be eligible for both trials. Each has at least 1 eligible day on ventilator days 1 to 28.")

LEVEL_LABELS <- c("american indian or alaska native" = "American Indian or Alaska Native", "black or african american" = "Black or African American",
                  "native hawaiian or other pacific islander" = "Native Hawaiian or Other Pacific Islander", "LTACH" = "Long-term acute care",
                  "non-hispanic" = "Not Hispanic")
capitalized <- function(text) paste0(toupper(substring(text, 1, 1)), substring(text, 2))
level_label <- function(level) ifelse(level %in% names(LEVEL_LABELS), unname(LEVEL_LABELS[level]), capitalized(level))

# Race and ethnicity in the order of the alphabet, with "other" and "unknown" last. The rest as the sites give them.
in_order <- function(rows) {
  if (!rows$variable[1] %in% c("Race", "Ethnicity")) return(rows)
  rows[order(rows$level == "unknown", rows$level == "other", level_label(rows$level)), ]
}

# The counts of one variable in one group. Where a site hid its count, the count is a range: "212-318 (27.0-40.6)", or
# an upper limit when the lower end is small. `overall` are the same lines for all patients: a group in which 1 to 10
# fewer have the level than overall would give that number back.
level_cells <- function(rows, overall) {
  not_small <- is.na(rows$n) & rows$n_low > LARGEST_CENSORED             # a site hid its count, and the sum is large all the same
  instead <- censor_parts(ifelse(not_small, rows$n_low, rows$n))
  instead[instead == "" & is_small(overall$n - rows$n)] <- NOT_REPORTED
  percent <- function(x) percent_text(x, rows$n_group)
  share <- ifelse(percent(rows$percent_low) == percent(rows$percent_high), percent(rows$percent_low), span_text(percent(rows$percent_low), percent(rows$percent_high)))
  known <- ifelse(rows$n %in% 0, "0", paste0(count_text(rows$n), " (", share, ")"))
  unknown <- ifelse(rows$n_high <= LARGEST_CENSORED, SMALL,
                    ifelse(rows$n_low <= LARGEST_CENSORED, paste0("≤", count_text(rows$n_high), " (≤", percent(rows$percent_high), ")"),
                           paste0(span_text(count_text(rows$n_low), count_text(rows$n_high)), " (", share, ")")))
  ifelse(instead != "", instead, ifelse(is.na(rows$n), unknown, known))
}

# The cells of the whole group and of its two parts.
split_cells <- function(in_group) {
  instead <- censor_split(cbind(in_group[[2]]$n, in_group[[3]]$n))
  part <- function(i) {
    rows <- in_group[[i + 1]]
    ifelse(instead[, i] != "", instead[, i], ifelse(rows$n == 0, "0", paste0(count_text(rows$n), " (", percent_text(rows$percent_low, rows$n_group), ")")))
  }
  list(level_cells(in_group[[1]], in_group[[1]]), part(1), part(2))
}

number_cell <- function(rows, show) {
  if (is.na(rows$n) || rows$n <= LARGEST_CENSORED) return(NOT_REPORTED)
  cell <- if (show == "median") rows$median_cell else if (is.na(rows$mean)) NA else {
    digits <- if (rows$mean < 1) 2 else 1
    paste0(decimals(rows$mean, digits), " (", decimals(rows$sd, digits), ")")
  }
  if (is.na(cell) || cell == "not available") NOT_REPORTED else cell          # a site hid its mean or its ranges
}

# One line of Table 1 in every group: a row for a number, a heading and a row per level for a category.
characteristic_rows <- function(pooled, line, groups, split) {
  in_group <- lapply(groups, function(group) in_order(pooled[pooled$variable == line$variable & pooled$group == group, ]))
  first <- in_group[[1]]
  if (line$show %in% c("median", "mean")) {
    cells <- lapply(in_group, number_cell, show = line$show)
    return(data.frame(line$label, cells, check.names = FALSE, stringsAsFactors = FALSE))
  }
  cells <- if (split) split_cells(in_group) else lapply(in_group, level_cells, overall = first)
  rows <- data.frame(level_label(first$level), cells, check.names = FALSE, stringsAsFactors = FALSE)
  if (line$show == "yes") {
    rows <- rows[first$level == "Yes", ]
    rows[[1]] <- line$label
    return(rows)
  }
  section(line$label, rows)
}

# Table 1, and the longer table of the supplement with other lines.
#   groups  the groups of table1_pooled.csv, named with the headings of the columns
#   split   TRUE when the second and the third group add up to the first
characteristics_table <- function(pooled, title, lines = TABLE1_LINES, notes = TABLE1_NOTES,
                                  groups = c("All" = "Overall", "SAT eligible[^overlap]" = "SAT-Eligible", "SBT eligible[^overlap]" = "SBT-Eligible"), split = FALSE) {
  absent <- setdiff(groups, pooled$group)
  if (length(absent)) stop("No site sent the group ", paste(absent, collapse = ", "), " of Table 1")
  lines <- lines[lines$variable %in% pooled$variable, ]
  sizes <- pooled$n_group[match(groups, pooled$group)]
  if (split && any(is_small(sizes))) stop("A group has 1 to ", LARGEST_CENSORED, " hospitalizations, and the other two give that number back")
  headings <- c("Characteristic", paste0(names(groups), "\n(n = ", ifelse(is_small(sizes), SMALL, count_text(sizes)), ")"))
  by_heading <- lapply(unique(lines$heading), function(heading) {
    of_heading <- which(lines$heading == heading)
    rows <- do.call(rbind, lapply(of_heading, function(i) setNames(characteristic_rows(pooled, lines[i, ], groups, split), headings)))
    section(heading, rows)
  })
  paper_table(do.call(rbind, by_heading), title, "FiO2, fraction of inspired oxygen; ICU, intensive care unit; IQR, interquartile range; NR, not reported; PEEP, positive end-expiratory pressure; SAT, spontaneous awakening trial; SBT, spontaneous breathing trial; SOFA, Sequential Organ Failure Assessment.", notes)
}

# The eligible patients of one trial by whether the signature found it on any of their eligible days. Without adjustment.
trial_found_table <- function(pooled, trial) {
  groups <- setNames(paste0(trial, c("-Eligible", "-Found", "-Not found")), paste(trial, c("eligible", "found[^found]", "not found[^found]")))
  characteristics_table(pooled, paste0("Characteristics of ", trial, "-Eligible Patients by Whether the Signature Found an ", trial),
                        notes = c(TABLE1_NOTES, found = "Found on at least 1 eligible day, or on none, on ventilator days 1 to 28."), groups = groups, split = TRUE)
}

# Every line of table1_pooled.csv, for the supplement: numbers as means, which Table 1 does not have.
every_line <- function(pooled) {
  first <- pooled[!duplicated(pooled$variable) & pooled$variable != "Age < 65 years", ]
  is_number <- first$kind == "continuous"
  label <- sub("^Age$", "Age, y", first$variable)
  label <- sub("([Vv])ent days", "\\1entilator days", label)
  label <- sub("LOS (days)", "length of stay, d", label, fixed = TRUE)
  label <- sub("\\b([0-9]+)d\\b", "\\1 d", label)
  characteristic(ifelse(is_number, "Numbers, mean (SD)", "Categories, No. (%)"), first$variable, label,
                 ifelse(is_number, "mean", "levels"))
}

# ---- 5. agreement with the flowsheet --------------------------------------------------------

SUMMED_NOTE <- c(
  summed = "Summed over all days, because the hospitals were too few or did not differ. The 95% CI takes the days as independent and is too narrow.",
  summed_no_ci = "Summed over all days, because the hospitals were too few or did not differ. The binomial 95% CI and linked summed-day measures are omitted while counts of 1 to 10 days are hidden so counts cannot be reconstructed.")
is_summed <- function(method) grepl("^summed counts", method)

# The row of agreement_pooled.csv for a trial, a metric and a definition.
agreement_row <- function(pooled, trial, metric, definition = "primary") {
  pooled[pooled$trial == trial & pooled$sensitivity_label == definition & pooled$metric == metric, ]
}

# Only PPA (from TP and FN) and NPA (from TN and FP) leave the relative column totals unconstrained when counts are
# hidden; publishing a third summed ratio (OPA, PPV, NPV, prevalence, F1, or kappa) links the columns and can solve
# the 2x2 table against eTable 8 (S3). Neither cell entering the ratio may be 1 to 10.
SUMMED_SAFE_CELLS <- list(
  "Positive percent agreement" = c("TP", "FN"),
  "Negative percent agreement" = c("TN", "FP"))

# One percent agreement with its interval, marked when it comes from summed counts.
# When counts are hidden (hidden = TRUE), mixed-model rows keep their CI, while summed-counts rows drop Wilson CIs
# and suppress linked ratios (OPA, PPV, NPV) or any ratio whose own cells hold 1 to 10 days.
agreement_cell <- function(row, hidden = FALSE, days = NULL) {
  summed <- is_summed(row$method)
  if (hidden && summed) {
    parts <- SUMMED_SAFE_CELLS[[row$metric]]
    if (is.null(parts)) return(NOT_REPORTED)
    if (is.null(days)) days <- unlist(row[c("TP", "FP", "FN", "TN")])
    if (any(is_small(days[parts]))) return(NOT_REPORTED)
    return(mark(share_cell(row$share_pooled, NA_real_, NA_real_), "summed_no_ci", TRUE))
  }
  mark(share_cell(row$share_pooled, row$conf.low, row$conf.high), "summed", summed)
}
kappa_cell <- function(row) decimals(row$from_summed_cells, 2)

# One measure of agreement_measures.csv with its interval: a percent with 1 decimal, the others with 2.
measure_cell <- function(measures, trial, measure, definition = "primary") {
  row <- measures[measures$trial == trial & measures$sensitivity_label == definition & measures$measure == measure, ]
  if (!nrow(row)) return(NOT_ESTIMATED)
  if (grepl("^Days|^Difference|percent|^Mean|predictive", measure)) return(share_cell(row$estimate, row$conf.low, row$conf.high))
  if (grepl("likelihood", measure)) return(ratio_cell(row$estimate, row$conf.low, row$conf.high))
  with_interval(row$estimate, row$conf.low, row$conf.high, function(x) decimals(x, 2))
}

# The days of the 2x2 table: found by both, by the signature only, by the flowsheet only, and by neither.
# NULL when no hospital has any.
days_of <- function(pooled, trial, definition = "primary") {
  days <- unlist(agreement_row(pooled, trial, "Kappa", definition)[c("TP", "FP", "FN", "TN")])
  if (length(days) && sum(days) > 0) days
}
# When days_of() is NULL: no hospital charts the trial, or every hospital that does has a hidden cell.
without_days <- function(pooled, trial) if (any(agreement_row(pooled, trial, "Kappa")$n_hospitals_left_out > 0)) NOT_ESTIMATED else NOT_APPLICABLE

# Definitions that share the main eligible-day denominator in the primary hospital-years.
MAIN_DENOMINATOR_DEFS <- c("S1_modified_SAT", "S2_5min_SBT", "S4_30min_SBT", "S10_trial_peep5_SBT")

# The percents and any one of the counts give the others back, so the counts of the 2x2 table are printed together or not at
# all. They are not with a small cell, and not when 1 to 10 eligible days, with or without a trial found, are outside the
# table: eTable 8 has all eligible days and all trials found, eTable 5 those of the years used, and would give that number back.
# Shared across Table 2, eTable 5, eTable 6, eTable 7, eFigure 1 and Results text (S2/S3).
definition_counts_hidden <- function(pooled, years, trial, definition = "primary") {
  days <- days_of(pooled, trial, definition)
  if (is.null(days)) return(FALSE)
  if (any(is_small(days))) return(TRUE)
  if (is.null(years)) return(FALSE)
  of_trial <- years[years$trial == trial, ]
  if (!nrow(of_trial)) return(FALSE)
  outside <- function(eligible, found) {
    with_trial <- found - sum(days[c("TP", "FP")])
    without_trial <- eligible - found - sum(days[c("FN", "TN")])
    c(with_trial, without_trial, with_trial + without_trial)
  }
  def <- definition_of(definition)
  if (def == "Main") {
    return(any(is_small(c(outside(of_trial$n_eligible_days, of_trial$n_delivered),
                          outside(of_trial$n_eligible_days_used, of_trial$n_delivered_used)))))
  }
  if (def == "charted_days") {
    return(definition_counts_hidden(pooled, years, trial, "primary") ||
           any(is_small(c(outside(of_trial$n_eligible_days, of_trial$n_delivered),
                          outside(of_trial$n_eligible_days_used, of_trial$n_delivered_used)))))
  }
  if (def %in% MAIN_DENOMINATOR_DEFS) return(definition_counts_hidden(pooled, years, trial, "primary"))
  if (def %in% c("10pct_charted", "half_charted")) return(any(is_small(outside(of_trial$n_eligible_days, of_trial$n_delivered))))
  FALSE
}
counts_hidden <- function(pooled, years, trial) definition_counts_hidden(pooled, years, trial, "primary")

# The days on which a delivery field was charted, with any answer.
CHARTED_DAYS <- c(SAT = "2S5_charted_days_SAT", SBT = "2S6_charted_days_SBT")
# A definition that changes which days are compared relative to the main analysis (either a subset such as charted_days
# or a superset such as 10pct_charted): with 1 to 10 days added or removed in any cell, or when cells move in opposite
# directions because different hospitals were hidden, nothing of that definition is printed.
fewer_days_hidden <- function(pooled, trial, definition) {
  main <- days_of(pooled, trial)
  other <- days_of(pooled, trial, definition)
  if (is.null(main) || is.null(other)) return(FALSE)
  diff <- if (definition_of(definition) == "10pct_charted") other - main else main - other
  any(diff < 0 | is_small(diff))
}

# The median of the hospitals with the quartiles, from 5 hospitals on.
hospitals_cell <- function(row) {
  if (is.na(row$hospital_median) || row$n_hospitals_in_range < 5) return(NOT_ESTIMATED)
  share_cell(row$hospital_median, row$hospital_q1, row$hospital_q3)
}

# Table 2 for one trial, as columns of text by part of the table.
agreement_of_trial <- function(pooled, measures, years, trial) {
  days <- days_of(pooled, trial)
  if (is.null(days)) return(lapply(c(data = 4, cells = 4, found = 3, agreement = 5, hospitals = 5, overall = 2, charted = 4), rep, x = without_days(pooled, trial)))
  get <- function(metric, definition = "primary") agreement_row(pooled, trial, metric, definition)
  measure <- function(name, definition = "primary") measure_cell(measures, trial, name, definition)
  shares <- c("Positive percent agreement", "Negative percent agreement", "Overall percent agreement", "Positive predictive value", "Negative predictive value")
  used <- years[years$trial == trial, ]
  hide <- counts_hidden(pooled, years, trial)

  compared <- if (hide) NOT_REPORTED else count_percent(sum(days), used$n_eligible_days)
  charted <- days_of(pooled, trial, CHARTED_DAYS[[trial]])
  charted_hide <- definition_counts_hidden(pooled, years, trial, CHARTED_DAYS[[trial]])
  on_charted_days <- if (is.null(charted)) rep(NOT_ESTIMATED, 4) else if (fewer_days_hidden(pooled, trial, CHARTED_DAYS[[trial]])) rep(NOT_REPORTED, 4) else
    c(if (charted_hide) NOT_REPORTED else count_percent(sum(charted), sum(days)),
      agreement_cell(get(shares[2], CHARTED_DAYS[[trial]]), hidden = charted_hide, days = charted),
      agreement_cell(get(shares[4], CHARTED_DAYS[[trial]]), hidden = charted_hide, days = charted),
      if (charted_hide) NOT_REPORTED else measure("Kappa", CHARTED_DAYS[[trial]]))

  list(data = c(mark(paste0(used$n_hospitals_used, "/", used$n_hospitals), "together", get("Kappa")$n_hospitals_together > 0), paste0(used$n_years_used, "/", used$n_years),
                count_percent(used$n_hospitalizations_used, used$n_hospitalizations),
                mark(compared, "left_out", get("Kappa")$n_hospitals_left_out > 0)),
       cells = ifelse(is_small(days), SMALL, if (hide) NOT_REPORTED else count_percent(days, sum(days), rep("", 4))),
       found = if (hide) rep(NOT_REPORTED, 3) else vapply(c("Days with a trial, signature", "Days with a trial, flowsheet", "Difference, signature minus flowsheet"), measure, ""),
       agreement = vapply(shares, function(metric) agreement_cell(get(metric), hidden = hide, days = days), ""),
       hospitals = vapply(shares, function(metric) hospitals_cell(get(metric)), ""),
       overall = if (hide) rep(NOT_REPORTED, 2) else c(measure("F1 score"), measure("Kappa")),
       charted = on_charted_days)
}

JACKKNIFE_NOTE <- c(jackknife = "From the days of all hospitals added up. The 95% CI leaves out each hospital in turn (jackknife), and is given from 5 hospitals on.")
LEFT_OUT_NOTE <- c(left_out = "Without the hospitals with a cell of 1 to 10 days that their site did not show.")
TOGETHER_NOTE <- c(together = "The hospitals of a site with a cell of 1 to 10 days are added up, and count as 1 hospital in the rows below.")

# Table 2: which hospitals chart the trial, the days found by the signature and by the flowsheet, and how far they agree.
#   pooled    agreement_pooled.csv     measures  agreement_measures.csv     years  flowsheet_years_pooled.csv
agreement_table <- function(pooled, measures, years) {
  sat <- agreement_of_trial(pooled, measures, years, "SAT")
  sbt <- agreement_of_trial(pooled, measures, years, "SBT")
  part <- function(heading, labels, name) {
    section(heading, data.frame(Measure = labels, SAT = sat[[name]], SBT = sbt[[name]], row.names = NULL, stringsAsFactors = FALSE))
  }
  rows <- rbind(
    part("Hospitals that chart the trial[^charts]", c("Hospitals, No./total No.", "Hospital-years, No./total No.", "Hospitalizations, No. (% of all)", "Eligible days compared, No. (% of all)[^window]"), "data"),
    part("Trial found by, No. (%) of days", c("Signature and flowsheet", "Signature only", "Flowsheet only", "Neither"), "cells"),
    part("Days with a trial, % (95% CI)[^jackknife]", c("By the signature", "By the flowsheet", "Difference, percentage points"), "found"),
    part("Agreement, % (95% CI)[^model]", c("Positive percent agreement (sensitivity)", "Negative percent agreement (specificity)", "Overall percent agreement (accuracy)",
                                             "Positive predictive value (precision)", "Negative predictive value"), "agreement"),
    part("Hospitals, median (IQR), %[^spread]", c("Positive percent agreement", "Negative percent agreement", "Overall percent agreement",
                                                  "Positive predictive value", "Negative predictive value"), "hospitals"),
    part("Summary of agreement (95% CI)[^jackknife]", c("F1 score", "Cohen \u03ba[^kappa]"), "overall"),
    part("Only days with a delivery entry in the flowsheet[^charted]", c("Eligible days, No. (% of those compared)", "Negative percent agreement, % (95% CI)",
                                                                          "Positive predictive value, % (95% CI)", "Cohen \u03ba (95% CI)"), "charted"))
  paper_table(rows, "Agreement Between the Electronic Signature and the Flowsheet on Eligible Ventilator Days",
              "IQR, interquartile range; NA, not applicable (no flowsheet entries); NE, not estimated; NR, not reported; SAT, spontaneous awakening trial; SBT, spontaneous breathing trial.",
              c(DAYS_NOTE, SUMMED_NOTE, JACKKNIFE_NOTE, LEFT_OUT_NOTE, TOGETHER_NOTE,
                charts = "A hospital-year is used when at least 50% of its hospitalizations have an entry for the trial in the flowsheet and at least 10% of its eligible hospitalizations have a delivery entry on an eligible day. eTable 5 compares these years with the others.",
                model = "Against the flowsheet, which is an imperfect reference. For a hospital with an average effect, from a mixed logistic model with a random intercept for each hospital; it can differ from the share of the days above.",
                spread = "Hospitals with at least 30 days in the denominator, each with the same weight. Not estimated with fewer than 5.",
                kappa = "Agreement beyond chance. It is lower when a trial is rare or very common, and is read with the other rows.",
                charted = "A day without an entry counts as a day without a trial in the rows above. The positive percent agreement is the same here, because a day with a charted trial always has an entry."))
}

# The hospital-years that chart the trial beside those that do not: whether the days compared are like the others.
# `pooled` tells which days Table 2 does not print.
charted_years_table <- function(years, pooled) {
  labels <- c("Hospitals, No.[^any_year]", "Hospital-years, No.", "Hospital-years with >=50% entries but <10% eligible hospitalizations with a delivery entry, No.", "Hospitalizations, No.", "Eligible days, No.[^window]",
              "Eligible days with a trial found by the signature, No. (%)")
  one_trial <- function(trial) {
    row <- years[years$trial == trial, ]
    if (!nrow(row)) return(as.data.frame(matrix(NOT_APPLICABLE, 2, length(labels))))
    both <- function(name) { used <- row[[paste0(name, "_used")]]; c(used, row[[name]] - used) }
    hospitals <- both("n_hospitals")
    eligible <- both("n_eligible_days")
    found <- both("n_delivered")
    hide <- counts_hidden(pooled, years, trial)
    days <- if (hide) rep(NOT_REPORTED, 2) else ifelse(censor_of(eligible, sum(eligible)) != "", censor_of(eligible, sum(eligible)), count_text(eligible))
    not_shown <- censor_of(found, eligible)
    instead <- ifelse(not_shown == "" & rev(not_shown) != "", NOT_REPORTED, not_shown)                     # the total of both is in eTable 8
    delivery <- if (hide) rep(NOT_REPORTED, 2) else ifelse(eligible %in% 0, NOT_APPLICABLE, count_percent(found, eligible, instead))
    stays <- both("n_hospitalizations")
    data.frame(c(count_text(hospitals[1]), count_text(hospitals[2])), count_text(both("n_years")), c(NOT_APPLICABLE, count_text(row$n_years_screen_only)),
               ifelse(censor_of(stays, sum(stays)) != "", censor_of(stays, sum(stays)), count_text(stays)), days, delivery, stringsAsFactors = FALSE)
  }
  columns <- do.call(cbind, lapply(c("SAT", "SBT"), function(trial) as.data.frame(t(one_trial(trial)), stringsAsFactors = FALSE)))
  names(columns) <- paste0(rep(c("SAT", "SBT"), each = 2), c(", used", ", not used"))
  paper_table(data.frame(Characteristic = labels, columns, row.names = NULL, check.names = FALSE, stringsAsFactors = FALSE),
              "Hospital-Years Used for the Agreement With the Flowsheet and the Other Hospital-Years",
              "NA, not applicable; NR, not reported; SAT, spontaneous awakening trial; SBT, spontaneous breathing trial.",
              c(DAYS_NOTE, any_year = "A hospital with at least 1 year used is counted under used."))
}

# Every measure of agreement, on all days compared and on the days with a delivery entry.
all_measures_table <- function(measures, pooled, years = NULL) {
  column <- function(trial, definition) {
    if (is.null(days_of(pooled, trial))) return(rep(without_days(pooled, trial), nrow(AGREEMENT_LABELS)))
    if (is.null(days_of(pooled, trial, definition))) return(rep(NOT_ESTIMATED, nrow(AGREEMENT_LABELS)))             # every site has a hidden cell here
    if (fewer_days_hidden(pooled, trial, definition) || definition_counts_hidden(pooled, years, trial, definition)) return(rep(NOT_REPORTED, nrow(AGREEMENT_LABELS)))
    vapply(AGREEMENT_LABELS$measure, function(measure) measure_cell(measures, trial, measure, definition), "")
  }
  rows <- data.frame(AGREEMENT_LABELS$label, column("SAT", "primary"), column("SAT", CHARTED_DAYS[["SAT"]]), column("SBT", "primary"), column("SBT", CHARTED_DAYS[["SBT"]]),
                     row.names = NULL, stringsAsFactors = FALSE)
  names(rows) <- c("Measure (95% CI)[^jackknife]", "SAT, all days compared", "SAT, days with a delivery entry", "SBT, all days compared", "SBT, days with a delivery entry")
  by_part <- lapply(unique(AGREEMENT_LABELS$part), function(part) section(part, rows[AGREEMENT_LABELS$part == part, ]))
  paper_table(do.call(rbind, by_part), "All Measures of Agreement Between the Electronic Signature and the Flowsheet",
              "NA, not applicable (no flowsheet entries); NE, not estimated; NR, not reported; PABAK, prevalence-adjusted and bias-adjusted \u03ba; SAT, spontaneous awakening trial; SBT, spontaneous breathing trial.",
              c(JACKKNIFE_NOTE, pabak = "The \u03ba that the same overall agreement would give if both sources found a trial on half of the days. It is read beside Cohen \u03ba and does not replace it."))
}
agreement_label <- function(part, measure, label = measure) data.frame(part, measure, label, stringsAsFactors = FALSE)
AGREEMENT_LABELS <- rbind(
  agreement_label("Days with a trial, %", "Days with a trial, signature", "By the signature"),
  agreement_label("Days with a trial, %", "Days with a trial, flowsheet", "By the flowsheet"),
  agreement_label("Days with a trial, %", "Difference, signature minus flowsheet", "Difference, percentage points"),
  agreement_label("Against the flowsheet, %", "Positive percent agreement", "Positive percent agreement (sensitivity, recall)"),
  agreement_label("Against the flowsheet, %", "Negative percent agreement", "Negative percent agreement (specificity)"),
  agreement_label("Against the flowsheet, %", "Overall percent agreement", "Overall percent agreement (accuracy)"),
  agreement_label("Against the flowsheet, %", "Mean of positive and negative agreement", "Mean of positive and negative agreement (balanced accuracy)"),
  agreement_label("Against the flowsheet, %", "Positive predictive value", "Positive predictive value (precision)"),
  agreement_label("Against the flowsheet, %", "Negative predictive value"),
  agreement_label("Likelihood ratio", "Positive likelihood ratio", "Positive"),
  agreement_label("Likelihood ratio", "Negative likelihood ratio", "Negative"),
  agreement_label("Agreement of two sources", "F1 score", "F1 score, days with a trial"),
  agreement_label("Agreement of two sources", "F1 score of the days without a trial", "F1 score, days without a trial"),
  agreement_label("Agreement of two sources", "Kappa", "Cohen \u03ba"),
  agreement_label("Agreement of two sources", "PABAK", "PABAK[^pabak]"),
  agreement_label("Agreement of two sources", "Matthews correlation coefficient"))

# The definition of a line of Analysis 2 by its name in DEFINITION_LABELS (figures.R): "2S17_hours_added_up_SAT" is
# "S12_hours_added_up". The lines "charted_days" keep that name.
definition_of <- function(label) {
  without_number <- function(name) sub("_(SAT|SBT)$", "", sub("^[0-9]?S[0-9]+_", "", name))
  known <- names(DEFINITION_LABELS)[match(without_number(label), without_number(names(DEFINITION_LABELS)))]
  ifelse(label == "primary", "Main", ifelse(is.na(known), without_number(label), known))
}

# The lines of Analysis 2 that change which days are compared, and not the definition of the trial.
DAYS_COMPARED_LABELS <- c(charted_days = "Only days with a delivery entry in the flowsheet",
                          `10pct_charted` = "Hospital-years in which at least 10% of hospitalizations have an entry",
                          half_charted = "Only hospital-years in which 50% of the hospitalizations have an entry")

# Agreement under every definition. The lines "screen_union", with another reference, check the data and are no result.
agreement_definitions_table <- function(pooled, years = NULL) {
  one_trial <- function(trial) {
    labels <- unique(pooled$sensitivity_label[pooled$trial == trial & !grepl("screen_union", pooled$sensitivity_label)])
    labels <- labels[definition_order(definition_of(labels))]                                                   # definition_order(): figures.R
    name <- ifelse(definition_of(labels) %in% names(DAYS_COMPARED_LABELS), DAYS_COMPARED_LABELS[definition_of(labels)], definition_label(definition_of(labels)))
    hidden <- vapply(labels, function(label) definition_of(label) %in% names(DAYS_COMPARED_LABELS) && fewer_days_hidden(pooled, trial, label), TRUE)
    hide_def <- vapply(labels, function(label) definition_counts_hidden(pooled, years, trial, label), TRUE)
    cells <- function(metric, as_cell) ifelse(hidden, NOT_REPORTED, mapply(function(label, hide) {
      row <- agreement_row(pooled, trial, metric, label)
      if (identical(as_cell, agreement_cell)) agreement_cell(row, hidden = hide, days = days_of(pooled, trial, label))
      else if (hide) NOT_REPORTED else as_cell(row)
    }, labels, hide_def, USE.NAMES = FALSE))
    section(trial, data.frame(Definition = name,
                              "Positive percent agreement (95% CI)" = cells("Positive percent agreement", agreement_cell),
                              "Negative percent agreement (95% CI)" = cells("Negative percent agreement", agreement_cell),
                              "Overall percent agreement (95% CI)" = cells("Overall percent agreement", agreement_cell),
                              "Cohen \u03ba" = cells("Kappa", kappa_cell), row.names = NULL, check.names = FALSE, stringsAsFactors = FALSE))
  }
  paper_table(rbind(one_trial("SAT"), one_trial("SBT")), "Agreement Between the Electronic Signature and the Flowsheet by Definition of the Trial",
              "NE, not estimated; NR, not reported; PEEP, positive end-expiratory pressure; SAT, spontaneous awakening trial; SBT, spontaneous breathing trial.", SUMMED_NOTE)
}

# ---- 6. delivery ----------------------------------------------------------------------------

# Delivery under every definition. `adjusted` is hospital_variation_adjusted.csv of the second round, or NULL.
delivery_table <- function(pooled, adjusted = NULL) {
  one_row <- function(rows, label, events, total, low_high) {
    instead <- censor_of(events, total)
    hidden <- instead != ""
    data.frame(Definition = label, "Hospitals, No." = count_text(rows$n_hospitals),
               "Eligible days, No.[^window]" = count_text(total),
               "Days with a trial, No. (%)" = count_percent(events, total),
               "Delivery, % (95% CI)[^average]" = ifelse(hidden, NOT_REPORTED, mark(share_cell(rows$share_pooled, rows$conf.low, rows$conf.high), "summed", is_summed(rows$method))),
               "Range between hospitals, %" = ifelse(hidden, NOT_REPORTED, low_high),
               "Median odds ratio (95% CI)[^mor]" = ratio_cell(rows$median_odds_ratio, rows$median_odds_ratio.low, rows$median_odds_ratio.high),
               check.names = FALSE, stringsAsFactors = FALSE)
  }
  one_trial <- function(trial) {
    rows <- pooled[pooled$trial == trial, ]
    rows <- rows[definition_order(rows$definition), ]
    low_high <- ifelse(is.na(rows$hospital_min), NOT_ESTIMATED, span_text(decimals(rows$hospital_min, 1), decimals(rows$hospital_max, 1)))
    lines <- one_row(rows, definition_label(rows$definition), rows$events, rows$total, low_high)
    after <- adjusted[adjusted$trial == trial, ]
    if (!is.null(adjusted) && nrow(after))
      lines <- rbind(lines, one_row(after, "Main definition, adjusted for case mix[^adjusted]", after$n_delivered, after$n_eligible_days, NOT_APPLICABLE))
    section(trial, lines)
  }
  paper_table(do.call(rbind, lapply(intersect(c("SAT", "SBT"), pooled$trial), one_trial)), "Delivery of the Trials on Eligible Days, and Variation Between Hospitals",
              "NA, not applicable; NE, not estimated (fewer than 5 hospitals, or no variation); NR, not reported; PEEP, positive end-expiratory pressure; SAT, spontaneous awakening trial; SBT, spontaneous breathing trial.",
              c(average = "Share of eligible days with a trial at a hospital with an average effect, from a mixed logistic model with a random intercept for each hospital.",
                mor = "The median, over pairs of hospitals, of the ratio of the odds of a trial at the hospital with more trials to those at the other. A value of 1 means no variation.",
                DAYS_NOTE, SUMMED_NOTE, adjusted = "Each hospital is compared with the trials expected for its own patients. The expected rates come from one model for all sites."))
}

# ---- 7. outcomes ----------------------------------------------------------------------------

# The outcome of a model, by how its name starts. The first that fits is used.
OUTCOME_LABELS <- c(
  "^A3_(primary_)?discrete_time" = "Extubation, per ventilator day",
  "^A3_(secondary_)?cox" = "Extubation, cause-specific",
  "^A3_(secondary_)?finegray" = "Extubation within 28 d, with competing events",
  "^A4_part1" = "Alive at 28 d",
  "^A4_part2" = "Ventilator-free days at 28 d, in survivors",
  "^A5_(ICU_)?LOS" = "ICU length of stay",
  "^A5_mortality" = "In-hospital death or discharge to hospice")
outcome_label <- function(model) vapply(model, function(name) {
  fits <- vapply(names(OUTCOME_LABELS), grepl, TRUE, x = name)
  if (any(fits)) unname(OUTCOME_LABELS[fits][1]) else name
}, "", USE.NAMES = FALSE)

# What a check changes, by how the name of its model ends. Without a label the name is an error, not a guess.
CHECK_LABELS <- c(
  every_extubation = "every first extubation counts", "7d" = "no death or hospice within 7 d in place of 48 h", hospice_never = "a discharge to hospice is not a death",
  transfers_censored = "a transfer on the ventilator ends the follow-up", deaths_only = "deaths only, without hospice", anydeath = "any recorded death",
  complete_case = "complete rows, no imputation", episode_means = "covariates as means of the ventilation")
check_label <- function(model) vapply(model, function(name) {
  fits <- vapply(names(CHECK_LABELS), function(end) endsWith(name, paste0("_", end)), TRUE)
  if (!any(fits)) stop("No label for the model ", name, ": add one to CHECK_LABELS")
  unname(CHECK_LABELS[fits][1])
}, "", USE.NAMES = FALSE)

MEASURE_NOTES <- c(
  daily = "A day with a trial compared with every other ventilator day.",
  episode = "Trials on all eligible days compared with trials on none.",
  single = "From 1 site only, not pooled.")
ratio_abbreviations <- "HR, hazard ratio; ICU, intensive care unit; NA, not applicable; NE, not estimated; NR, not reported; OR, odds ratio; RR, rate ratio; SAT, spontaneous awakening trial; SBT, spontaneous breathing trial; sHR, subdistribution hazard ratio."
short_measure <- function(measure) {
  short <- c("Odds ratio" = "OR", "Hazard ratio" = "HR", "Subdistribution hazard ratio" = "sHR", "Rate ratio" = "RR")
  ifelse(is.na(short[measure]), measure, unname(short[measure]))
}

# The estimate of each row with its interval. The estimate of one site alone is marked.
estimate_cell <- function(rows) mark(ratio_cell(rows$estimate, rows$conf.low, rows$conf.high), "single", !is.na(rows$estimate) & !rows$pooled)

# The hospitalizations of each row, and its events. A model that no site could fit has neither, and a ratio of days
# has no events. A number that a site hid is not known.
hospitalizations_cell <- function(rows) ifelse(rows$n_sites == 0, NOT_ESTIMATED, count_text(rows$n_hospitalizations))
events_cell <- function(rows) {
  instead <- censor_of(rows$n_events, rows$n_patients_or_days)
  known <- ifelse(is.na(rows$n_events), NOT_REPORTED, ifelse(instead != "", instead, count_text(rows$n_events)))
  ifelse(rows$measure == "Rate ratio", NOT_APPLICABLE, ifelse(rows$n_sites == 0, NOT_ESTIMATED, known))
}

# The pooled ratios of a table, one row for each model, with the SAT and the SBT side by side.
#   rows    rows of a pooled table, in order. When SAT and SBT pooled different site sets or counts, both counts are shown as "SAT / SBT"
#   label   the text of each row of `rows`, the same for the SAT and the SBT
# A space at the end keeps the names of the two columns of P values apart. It is not printed.
side_by_side <- function(rows, label) {
  first <- !duplicated(rows$model)
  trial <- substr(rows$term, 1, 3)
  of_trial <- function(name, text) text[trial == name][match(rows$model[first], rows$model[trial == name])]
  count_pair <- function(text) {
    sat <- of_trial("SAT", text)
    sbt <- of_trial("SBT", text)
    same <- !is.na(sat) & !is.na(sbt) & sat == sbt
    ifelse(same, sat, ifelse(is.na(sbt), sat, ifelse(is.na(sat), sbt, mark(paste0(sat, " / ", sbt), "split_n", TRUE))))
  }
  data.frame(Outcome = label[first], "Hospitalizations, No." = count_pair(hospitalizations_cell(rows)),
             "Events, No." = count_pair(events_cell(rows)),
             "Measure" = short_measure(rows$measure[first]),
             "SAT, estimate (95% CI)[^ci]" = of_trial("SAT", estimate_cell(rows)), "P value" = of_trial("SAT", p_text(rows$p.value)),
             "SBT, estimate (95% CI)[^ci]" = of_trial("SBT", estimate_cell(rows)), "P value " = of_trial("SBT", p_text(rows$p.value)),
             check.names = FALSE, stringsAsFactors = FALSE)
}

in_daily_model <- function(model) grepl("discrete_time|cox|known_effect", model)

SPLIT_N_NOTE <- c(split_n = "Shown as SAT / SBT when the two trials pooled different sets of sites or models.")

# Table 3: the primary and the secondary outcomes, in the order of the settings of combine_sites.R.
outcomes_table <- function(pooled) {
  block <- function(heading, role) {
    rows <- pooled[pooled$role == role, ]
    section(heading, side_by_side(rows, mark(outcome_label(rows$model), ifelse(in_daily_model(rows$model), "daily", "episode"))))
  }
  paper_table(rbind(block("Primary outcomes", "primary"), block("Secondary outcomes", "secondary")),
              "Outcomes of Patients With a Trial Found by the Electronic Signature", ratio_abbreviations, c(CI_NOTE, MEASURE_NOTES, SPLIT_N_NOTE))
}

# The known-effect test and the models from the landmark: one row for each estimate, because the SAT and the SBT
# of a daily test have other days and so other numbers.
TEST_LABELS <- c(eligible_days = "Eligible days only", held_30min = "Eligible days, SBT held 30 min", not_cut_short = "Eligible days, SBT not cut short by the end of ventilation",
                 day_before = "Trial of the day before")
known_effect_table <- function(known_effect, landmark) {
  lines <- function(heading, rows, label) {
    section(heading, data.frame(Test = label, "Hospitalizations, No." = hospitalizations_cell(rows), "Events, No." = events_cell(rows),
                                Measure = short_measure(rows$measure), "Estimate (95% CI)[^ci]" = estimate_cell(rows), "P value" = p_text(rows$p.value),
                                check.names = FALSE, stringsAsFactors = FALSE))
  }
  daily <- function(trial) {
    rows <- known_effect[known_effect$trial == trial, ]
    rows <- rows[order(match(rows$view, names(TEST_LABELS))), ]
    lines(paste0(trial, ", extubation per ventilator day"), rows, unname(TEST_LABELS[rows$view]))
  }
  later <- function(trial) {
    rows <- landmark[substr(landmark$term, 1, 3) == trial, ]
    lines(paste0(trial, ", from 48 h after intubation[^landmark]"), rows, outcome_label(rows$model))
  }
  paper_table(rbind(daily("SAT"), later("SAT"), daily("SBT"), later("SBT")), "Tests of the Known Effects of the Trials", ratio_abbreviations,
              c(CI_NOTE, landmark = "Patients still ventilated 48 h after intubation. Only trials before that time count, so that the exposure does not depend on how long the patient was followed.",
                single = MEASURE_NOTES[["single"]]))
}

# Every check of the outcome models: another rule, another definition of death, complete rows, other covariates.
checks_table <- function(pooled) {
  rows <- pooled[!pooled$role %in% c("primary", "secondary"), ]
  if (!nrow(rows)) stop("No site sent a check of the outcome models")
  rows <- rows[order(match(rows$role, unique(rows$role))), ]
  outcome <- outcome_label(rows$model)
  blocks <- lapply(intersect(OUTCOME_LABELS, outcome), function(one) {
    section(one, side_by_side(rows[outcome == one, ], capitalized(check_label(rows$model[outcome == one]))))
  })
  paper_table(do.call(rbind, blocks), "Checks of the Outcome Models", ratio_abbreviations, c(CI_NOTE, single = MEASURE_NOTES[["single"]], SPLIT_N_NOTE))
}

# How much the sites differ, and the other ways to combine them, for the primary and the secondary outcomes.
heterogeneity_table <- function(pooled) {
  pooled <- pooled[pooled$role %in% c("primary", "secondary"), ]
  interval <- function(low, high) ifelse(is.na(low), NOT_ESTIMATED, span_text(ratio_text(low), ratio_text(high)))
  one_trial <- function(trial) {
    rows <- pooled[substr(pooled$term, 1, 3) == trial, ]
    section(trial, data.frame(Outcome = outcome_label(rows$model), "Sites, No." = count_text(rows$n_sites), "Main estimate (95% CI)[^ci]" = estimate_cell(rows),
                              "\u03c4\u00b2" = decimals(rows$tau2, 3), "I\u00b2, %" = decimals(rows$i2, 0), "95% Prediction interval[^pi]" = interval(rows$pi.low, rows$pi.high),
                              "Common effect (95% CI)" = ratio_cell(rows$common_estimate, rows$common_conf.low, rows$common_conf.high),
                              "Bayesian estimate (95% CrI)[^bayes]" = ratio_cell(rows$bayes_estimate, rows$bayes_conf.low, rows$bayes_conf.high),
                              check.names = FALSE, stringsAsFactors = FALSE))
  }
  paper_table(rbind(one_trial("SAT"), one_trial("SBT")), "Differences Between Sites, and Other Ways to Combine Them",
              "CrI, credible interval; ICU, intensive care unit; NE, not estimated; SAT, spontaneous awakening trial; SBT, spontaneous breathing trial.",
              c(CI_NOTE, single = MEASURE_NOTES[["single"]], pi = "The range in which the estimate of a new site is expected. It is given from 10 sites on.",
                bayes = "Random-effects model with a half-normal prior (scale 0.5) for the SD between sites on the log scale."))
}

# Each primary estimate without each site in turn: the lowest and the highest.
leave_one_out_table <- function(left_out, pooled) {
  left_out <- left_out[!is.na(left_out$estimate), ]
  one_trial <- function(trial) {
    rows <- pooled[pooled$role == "primary" & substr(pooled$term, 1, 3) == trial & pooled$model %in% left_out$model, ]
    extreme <- function(which_one) vapply(rows$model, function(model) {
      without <- left_out[left_out$model == model & substr(left_out$term, 1, 3) == trial, ]
      if (!nrow(without)) return(NOT_ESTIMATED)
      with(without[which_one(without$estimate), ], ratio_cell(estimate, conf.low, conf.high))
    }, "")
    section(trial, data.frame(Outcome = outcome_label(rows$model), "All sites, estimate (95% CI)[^ci]" = estimate_cell(rows), "Lowest without 1 site" = extreme(which.min),
                              "Highest without 1 site" = extreme(which.max), row.names = NULL, check.names = FALSE, stringsAsFactors = FALSE))
  }
  paper_table(rbind(one_trial("SAT"), one_trial("SBT")), "Primary Estimates Without Each Site in Turn",
              "ICU, intensive care unit; NE, not estimated; SAT, spontaneous awakening trial; SBT, spontaneous breathing trial.", c(CI_NOTE, single = MEASURE_NOTES[["single"]]))
}

# Ventilator-free days and ICU stay by which trials a patient had.
days_table <- function(pooled) {
  groups <- c("Neither", "SAT only", "SBT only", "Both", "All groups")
  column <- function(outcome) {
    rows <- pooled[pooled$outcome == outcome, ]
    rows <- rows[match(groups, rows$group), ]
    instead <- c(censor_parts(rows$n[1:4]), "")
    data.frame(n = ifelse(instead != "", instead, count_text(rows$n)), days = ifelse(instead != "" | is.na(rows$cell), NOT_REPORTED, rows$cell), stringsAsFactors = FALSE)
  }
  vfd <- column("VFD_28")
  stay <- column("ICU_LOS")
  table <- data.frame("Trials found by the signature" = c("None", "SAT only", "SBT only", "SAT and SBT", "All"),
                      "Hospitalizations, No." = vfd$n, "Ventilator-free days at 28 d, median (IQR)[^death]" = vfd$days,
                      "Hospitalizations, No. " = stay$n, "ICU length of stay, median (IQR), d[^ranges]" = stay$days, check.names = FALSE, stringsAsFactors = FALSE)
  paper_table(table, "Ventilator-Free Days and ICU Length of Stay by Trials Found, Without Adjustment",
              "ICU, intensive care unit; IQR, interquartile range; NR, not reported; SAT, spontaneous awakening trial; SBT, spontaneous breathing trial.",
              c(death = "A patient who died or went to hospice within 28 d has 0 days.", ranges = "The sites send ranges of days. A quartile that lies in a range is given as that range."))
}

# ---- 8. eligibility and the flow diagram ----------------------------------------------------

# The steps of flow_pooled.csv that say how the trials of the main definition ended, and the diagram of each.
DELIVERY_STEPS <- c(sat_days = "primary_delivery", sbt_days = "SBT_delivery_2min_primary")

# One number of a flow diagram.
flow_number <- function(flow, diagram, step, line) {
  n <- flow$n[flow$diagram == diagram & flow$step == step & flow$line == line]
  if (length(n) != 1) stop("flow_pooled.csv has no single number for ", paste(diagram, step, line))
  n
}

# Why ventilator days were not eligible, and what the signature found on eligible days.
eligibility_table <- function(flow) {
  one_trial <- function(diagram, trial) {
    days <- flow_number(flow, diagram, "vent_days", "days")
    eligible <- flow_number(flow, diagram, "eligible", "days")
    lines <- function(step, total, heading) {
      part <- flow[flow$diagram == diagram & flow$step == step & flow$line != "total", ]
      section(heading, data.frame(Days = part$label, "No. (%)" = count_percent(part$n, total, censor_parts(part$n)), check.names = FALSE, stringsAsFactors = FALSE))
    }
    totals <- data.frame(Days = paste0(trial, c(", ventilator days", ", eligible days[^days]")), "No. (%)" = c(count_text(days), count_percent(eligible, days)),
                         check.names = FALSE, stringsAsFactors = FALSE)
    rbind(totals, lines("not_eligible", days, paste0(trial, ", days not eligible, by first rule failed[^days]")),
          lines(DELIVERY_STEPS[[diagram]], eligible, paste0(trial, ", eligible days by result[^eligible]")))
  }
  paper_table(rbind(one_trial("sat_days", "SAT"), one_trial("sbt_days", "SBT")), "Ventilator Days by Eligibility and by What the Signature Found",
              "FiO2, fraction of inspired oxygen; NEE, norepinephrine equivalents; NR, not reported; PEEP, positive end-expiratory pressure; SAT, spontaneous awakening trial; SBT, spontaneous breathing trial; SpO2, oxygen saturation.",
              c(days = "Percent of ventilator days. Every ventilator day is counted here; the analyses use days 1 to 28.", eligible = "Percent of eligible days."))
}

# Stops when a step of the flow diagram took out 1 to 10: the boxes above and below would give that number back.
stop_when_small <- function(n, step) {
  if (is.na(n)) stop("A site hid the number of the step ", step, " of the flow diagram")
  if (is_small(n)) stop("The step ", step, " of the flow diagram took out 1 to ", LARGEST_CENSORED, ", and the boxes around it give that number back: draw this figure by hand")
}

# Figure 1 counts every ventilator day and eTable 8 days 1 to 28. A difference of 1 to 10 eligible days would show a small
# count, and then this names the trial. A hospital with a hidden count is not in eTable 8, so nothing can be worked out.
small_differences <- function(flow, delivery) {
  one <- function(trial) {
    row <- delivery[delivery$trial == trial & delivery$definition == "Main", ]
    later <- flow_number(flow, paste0(tolower(trial), "_days"), "eligible", "days") - row$total
    if (row$n_hospitals_left_out == 0 && is_small(later)) trial
  }
  unlist(lapply(intersect(c("SAT", "SBT"), delivery$trial), one))
}

# The text of each box of the flow diagram, from top to bottom.
#   place  "main" (who stays), "side" (who left, and why), or "left" and "right" (the two trials)
flow_boxes <- function(flow) {
  cohort <- flow[flow$diagram == "cohort" & flow$kind %in% c("box", "exclusion"), ]
  n <- function(diagram, step, line = "hospitalizations") flow_number(flow, diagram, step, line)
  one_step <- function(step) {
    rows <- cohort[cohort$step == step, ]
    if (rows$kind[1] == "box") {
      people <- rows[rows$line == "hospitalizations", ]
      return(data.frame(place = "main", text = paste(count_text(people$n), people$label)))
    }
    stop_when_small(rows$n[rows$line == "total"], step)
    reasons <- rows[rows$line != "total" & !rows$n %in% 0, ]
    instead <- censor_parts(reasons$n)
    reasons <- paste0("  ", ifelse(instead != "", instead, count_text(reasons$n)), " ", reasons$label)
    data.frame(place = "side", text = paste(c(paste(count_text(rows$n[rows$line == "total"]), "Excluded"), reasons), collapse = "\n"))
  }
  trial <- function(diagram, name) {
    days <- n(diagram, "eligible", "days")
    found <- n(diagram, DELIVERY_STEPS[[diagram]], "delivered")
    instead <- censor_of(found, days)
    paste0(count_text(days), " ", name, "-eligible days\n  ",
           if (instead != "") instead else count_text(found), " With an ", name, " found", if (instead == "") paste0(" (", percent_text(100 * found / days, days), "%)"))
  }
  no_day <- n("cohort", "cohort") - n("vent_days", "vent_days")
  stop_when_small(no_day, "ventilator days")
  rbind(do.call(rbind, lapply(unique(cohort$step), one_step)),
        data.frame(place = c("side", "main", "left", "right"),
                   text = c(paste(count_text(no_day), "Excluded\n ", count_text(no_day), "No ventilator day"),
                            paste0(count_text(n("vent_days", "vent_days")), " Hospitalizations with a ventilator day\n  ", count_text(n("vent_days", "vent_days", "patients")), " Patients\n  ",
                                   count_text(n("vent_days", "vent_days", "days")), " Ventilator days"),
                            trial("sat_days", "SAT"), trial("sbt_days", "SBT"))))
}
