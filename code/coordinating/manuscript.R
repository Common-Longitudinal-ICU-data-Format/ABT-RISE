#!/usr/bin/env Rscript
# Coordinating center: the tables and figures of the paper, from the pooled results.
#
#   Rscript code/coordinating/manuscript.R <output folder of combine_sites.R> [<output folder of second_round.R hospitals>]
#
# It makes two folders inside the first one, and makes them again at each run:
#   manuscript_tables/    main_tables.docx, supplement_tables.docx, and each table as CSV;
#                         results_text.docx, the sentences of the Results section with their numbers
#   manuscript_figures/   each figure as PDF (for the journal) and PNG (to look at)
# These two are the only folders that may leave the coordinating center. Counts of 1 to 10, and numbers that would
# give one back, are not in them (D-98). The other files of the pooled results hold them and stay.
#
# Nothing is estimated here: each number comes from a file of combine_sites.R or second_round.R.
# Without the second round, the figure of the hospitals shows delivery without adjustment.
# The script goes on when one item cannot be made, says why, and then ends with status 2.
#
# paper_tables.R makes the text of the tables, results_text.R the sentences, figures.R draws the figures. README.md lists every item.

suppressPackageStartupMessages({
  library(dplyr)
  library(ggplot2)
  library(patchwork)
  library(flextable)
  library(officer)
})

# The folder of this script. Rscript writes a space in the path as "~+~".
script_path <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
COORDINATING <- if (length(script_path) && basename(script_path[1]) == "manuscript.R") dirname(gsub("~+~", " ", script_path[1], fixed = TRUE)) else file.path("code", "coordinating")
source(file.path(COORDINATING, "figures.R"))
source(file.path(COORDINATING, "paper_tables.R"))
source(file.path(COORDINATING, "results_text.R"))

# ---- Word and CSV ---------------------------------------------------------------------------

# Where the footnotes of a text are: "Race[^race]" has the text "Race" and the letter of the note "race".
letters_of <- function(text, notes) {
  names_in_text <- regmatches(text, gregexpr("(?<=\\[\\^)[a-z_]+(?=\\])", text, perl = TRUE))[[1]]
  paste(letters[match(names_in_text, names(notes))], collapse = ",")
}

# A page is upright for a table with few columns, and on its side for a wide one.
WIDE_FROM <- 5                 # columns
is_wide <- function(table) ncol(table$rows) >= WIDE_FROM
page_of <- function(table) {
  size <- if (is_wide(table)) page_size(width = 11, height = 8.5, orient = "landscape") else page_size(width = 8.5, height = 11, orient = "portrait")
  prop_section(page_size = size, page_margins = page_mar(0.75, 0.75, 1, 1, 0.5, 0.5, 0), type = "nextPage")
}

# The width of each column, in inches: a number with its interval stays on one line, and the labels get the rest.
column_widths <- function(table) {
  across <- if (is_wide(table)) 9 else 6.5
  longest <- function(text) max(nchar(text), 0)
  needed <- vapply(seq_along(table$rows)[-1], function(column) {
    words <- unlist(strsplit(without_marks(names(table$rows)[column]), "[ \n]"))
    max(0.15 + 0.068 * longest(without_marks(table$rows[[column]])), 0.25 + 0.072 * longest(words))      # the heading is bold
  }, numeric(1))
  labels <- max(across - sum(needed), 0.27 * across)
  c(labels, needed * (across - labels) / sum(needed))
}

# A table of the paper as a table of Word: a bold heading, section headings in bold, the letters raised, and the
# abbreviations and footnotes below.
word_table <- function(table) {
  rows <- table$rows
  headings <- names(rows)
  names(rows) <- paste0("column", seq_along(rows))
  with_letters <- function(text) as_paragraph(trimws(without_marks(text)), as_sup(letters_of(text, table$notes)))

  word <- flextable(rows)
  for (column in seq_along(rows)) {
    word <- compose(word, j = column, value = with_letters(headings[column]), part = "header")
    for (row in grep("[^", rows[[column]], fixed = TRUE)) word <- compose(word, i = row, j = column, value = with_letters(rows[[column]][row]))
  }
  if (!is.null(table$abbreviations)) word <- add_footer_lines(word, values = paste("Abbreviations:", table$abbreviations))
  for (note in names(table$notes)) word <- add_footer_lines(word, values = as_paragraph(as_sup(letters_of(mark("", note), table$notes)), " ", table$notes[[note]]))

  levels <- (nchar(rows[[1]]) - nchar(trimws(rows[[1]], "left"))) / 2                        # 2 spaces for each level
  word <- border_remove(word) |>
    hline_top(part = "header", border = fp_border(width = 1)) |> hline_bottom(part = "header", border = fp_border(width = 1)) |>
    hline_bottom(part = "body", border = fp_border(width = 1)) |>
    font(fontname = "Arial", part = "all") |> fontsize(size = 10, part = "all") |> fontsize(size = 9, part = "footer") |>
    bold(part = "header") |> bold(i = which(is_section(rows))) |> valign(valign = "top", part = "body") |>
    padding(padding.top = 1, padding.bottom = 1, part = "all") |> width(width = column_widths(table)) |>
    height_all(height = 0.17) |> set_table_properties(layout = "fixed", opts_word = list(split = FALSE, repeat_headers = TRUE))
  for (level in setdiff(levels, 0)) word <- padding(word, i = which(levels == level), j = 1, padding.left = 5 + 12 * level)
  compose(word, j = 1, i = which(!grepl("[^", rows[[1]], fixed = TRUE)), value = as_paragraph(trimws(column1)))
}

# One Word document with the tables, each on pages of its own under its number and title.
write_word <- function(tables, path) {
  document <- read_docx()
  title_style <- fp_text(font.family = "Arial", font.size = 11, bold = TRUE)
  for (i in seq_along(tables)) {
    if (i > 1) document <- body_end_block_section(document, block_section(page_of(tables[[i - 1]])))
    document <- document |>
      body_add_fpar(fpar(ftext(paste0(names(tables)[i], ". ", tables[[i]]$title), title_style))) |>
      body_add_flextable(word_table(tables[[i]]), align = "left")
  }
  print(body_set_default_section(document, page_of(tables[[length(tables)]])), target = path)
}

# A table as CSV, with the letter of a footnote as "[a]" and the footnotes below the rows.
write_table_csv <- function(name, table, path) {
  lettered <- function(text) vapply(text, function(one) {
    found <- letters_of(one, table$notes)
    paste0(trimws(without_marks(one), "right"), if (found != "") paste0("[", found, "]"))
  }, "", USE.NAMES = FALSE)
  notes <- if (length(table$notes)) paste0("[", letters[seq_along(table$notes)], "] ", table$notes)
  first_column_only <- function(text) cbind(text, matrix("", length(text), ncol(table$rows) - 1))
  lines <- rbind(first_column_only(paste0(name, ". ", table$title)), lettered(names(table$rows)), apply(as.matrix(table$rows), 2, lettered),
                 first_column_only(c(if (!is.null(table$abbreviations)) paste("Abbreviations:", table$abbreviations), notes)))
  write.table(lines, path, sep = ",", qmethod = "double", row.names = FALSE, col.names = FALSE, fileEncoding = "UTF-8")
}

# ---- the items of the paper -----------------------------------------------------------------

# Reads one file of the pooled results.
pooled_file <- function(folder, name) {
  path <- file.path(folder, name)
  if (!file.exists(path)) stop("There is no ", name, " in ", folder)
  read.csv(path, check.names = FALSE, stringsAsFactors = FALSE, na.strings = c("", "NA"), encoding = "UTF-8")
}

# The tables, by number. Each is a function without arguments, so that one that fails does not stop the others.
main_tables <- function(read) list(
  "Table 1" = function() characteristics_table(read("table1_pooled.csv"), "Characteristics of Mechanically Ventilated Patients by Eligibility for the Trials"),
  "Table 2" = function() agreement_table(read("agreement_pooled.csv"), read("agreement_measures.csv"), read("flowsheet_years_pooled.csv")),
  "Table 3" = function() outcomes_table(read("outcome_models_pooled.csv")))

supplement_tables <- function(read, adjusted) list(
  "eTable 1" = function() eligibility_table(read("flow_pooled.csv")),
  "eTable 2" = function() {
    table1 <- read("table1_pooled.csv")
    characteristics_table(table1, "All Characteristics of the Patients", every_line(table1), c(TABLE1_NOTES["overlap"]))
  },
  "eTable 3" = function() trial_found_table(read("table1_pooled.csv"), "SAT"),
  "eTable 4" = function() trial_found_table(read("table1_pooled.csv"), "SBT"),
  "eTable 5" = function() charted_years_table(read("flowsheet_years_pooled.csv"), read("agreement_pooled.csv")),
  "eTable 6" = function() all_measures_table(read("agreement_measures.csv"), read("agreement_pooled.csv"), read("flowsheet_years_pooled.csv")),
  "eTable 7" = function() agreement_definitions_table(read("agreement_pooled.csv"), read("flowsheet_years_pooled.csv")),
  "eTable 8" = function() delivery_table(read("delivery_pooled.csv"), adjusted("hospital_variation_adjusted.csv")),
  "eTable 9" = function() known_effect_table(read("known_effect_pooled.csv"), read("landmark_pooled.csv")),
  "eTable 10" = function() checks_table(read("outcome_models_pooled.csv")),
  "eTable 11" = function() heterogeneity_table(read("outcome_models_pooled.csv")),
  "eTable 12" = function() leave_one_out_table(read("outcome_models_leave_one_out.csv"), read("outcome_models_pooled.csv")),
  "eTable 13" = function() days_table(read("vfd_los_pooled.csv")))

# ---- the figures ----------------------------------------------------------------------------

# A figure of the paper: its plot, its height in inches, and the title and legend that go below it.
paper_figure <- function(plot, height, title, legend) list(plot = plot, height = height, title = title, legend = legend)

TRIAL_NAMES <- "SAT indicates spontaneous awakening trial; SBT, spontaneous breathing trial."
RATIO_LEGEND <- "Squares are estimates and lines are 95% CIs, on a log scale. An arrow means that the interval goes beyond the axis."

ratio_axis_title <- function(rows) paste0(rows$measure[1], " (", interval_name(), ")")

cohort_figure <- function(read) {
  flow <- flow_figure(flow_boxes(read("flow_pooled.csv")))
  paper_figure(flow$plot, flow$height, "Flow of Hospitalizations and Ventilator Days Through the Study",
               paste("A hospitalization is counted at the first rule it failed. One patient can have several hospitalizations, and one day can be eligible for both trials. Every ventilator day is counted here; the analyses use days 1 to 28. ICU indicates intensive care unit;",
                     sub(" indicates", ",", TRIAL_NAMES)))
}

# Delivery in each hospital, adjusted for case mix when the second round is there.
delivery_figure <- function(read, adjusted) {
  hospitals <- adjusted("hospitals_adjusted.csv")
  pooled <- adjusted("hospital_variation_adjusted.csv")
  is_adjusted <- !is.null(hospitals)
  if (!is_adjusted) {
    hospitals <- read("delivery_by_hospital.csv") |> filter(definition == "Main", !is.na(share))
    pooled <- read("delivery_pooled.csv") |> filter(definition == "Main")
  }
  paper_figure(delivery_plot(hospitals, pooled), 3.2, paste0("Delivery of the Trials on Eligible Days by Hospital", if (is_adjusted) ", Adjusted for Case Mix"),
               paste("Ventilator days 1 to 28. Each dot is a hospital, in the order of its share; the vertical lines are 95% CIs. The solid line is the average hospital and the dashed lines are its 95% CI.",
                     if (is_adjusted) "Each hospital is compared with the trials expected for its own patients." else "The shares are not adjusted.", TRIAL_NAMES))
}

# Positive and negative percent agreement in each hospital that charts the trial. A dot and its binomial interval give its
# integer counts back, so a hospital with a small count has no dot, and panels with any hidden hospital or hidden Table 2
# counts omit hospital 95% CIs and summed-day lines so counts of 1 to 10 days cannot be reconstructed (S1/S3, 2027-01-02).
agreement_figure <- function(read) {
  metrics <- c("Positive percent agreement", "Negative percent agreement")
  panel_levels <- paste0(rep(c("SAT", "SBT"), each = 2), ", ", tolower(metrics))
  panel_of <- function(trial, metric) factor(paste0(trial, ", ", tolower(metric)), panel_levels)
  pooled_all <- read("agreement_pooled.csv")
  years <- read("flowsheet_years_pooled.csv")
  pooled_main <- pooled_all |> filter(sensitivity_label == "primary", metric %in% metrics)
  pooled_main$panel <- panel_of(pooled_main$trial, pooled_main$metric)
  everyone <- read("agreement_by_hospital.csv") |> filter(sensitivity_label == "primary", metric %in% metrics)
  everyone$trial <- panel_of(everyone$trial, everyone$metric)
  drawn <- everyone$in_range & censor_of(everyone$events, everyone$total) == ""
  hospitals <- everyone[drawn, ]
  if (!nrow(hospitals)) stop("No hospital can be drawn: none charts a trial, or each has a small count")
  hidden_trials <- unique(pooled_main$trial[vapply(pooled_main$trial, function(t) !is.null(days_of(pooled_all, t)) && counts_hidden(pooled_all, years, t), logical(1))])
  affected <- unique(c(as.character(everyone$trial[!drawn]),
                       as.character(pooled_main$panel[pooled_main$n_hospitals_left_out > 0 | pooled_main$trial %in% hidden_trials])))
  if (length(affected)) {
    hide_ci <- as.character(hospitals$trial) %in% affected
    hospitals$conf.low[hide_ci] <- NA_real_
    hospitals$conf.high[hide_ci] <- NA_real_
  }
  pooled <- pooled_main |>
    mutate(trial = panel) |>
    filter(trial %in% hospitals$trial, !(is_summed(method) & as.character(trial) %in% affected))
  n_rows <- length(unique(sub(",.*$", "", hospitals$trial)))
  ci_note <- if (length(affected)) " In panels with a hidden hospital or hidden counts, hospital 95% CIs and summed-day lines are omitted so counts of 1 to 10 days cannot be reconstructed." else ""
  paper_figure(delivery_plot(hospitals, pooled, y_title = "Agreement, %", n_rows = n_rows), 0.4 + 2.8 * n_rows, "Agreement Between the Electronic Signature and the Flowsheet by Hospital",
               paste0("Ventilator days 1 to 28. Each dot is a hospital that charts the trial, in the order of its share; the vertical lines are 95% CIs. The hospitals of a site with a cell of 1 to 10 days are 1 dot together, which is not drawn when it still has such a cell. The solid line is the average hospital and the dashed lines are its 95% CI.",
                      ci_note, " ", TRIAL_NAMES))
}

# The patient, and the day before, by how they go with delivery of a trial.
factors_figure <- function(read) {
  rows <- read("delivery_factors_pooled.csv")
  paper_figure(factor_forest(rows, ratio_axis_title(rows)), forest_height(nrow(factor_forest_rows(rows))), "Factors Associated With Delivery of the Trials on Eligible Days",
               paste(RATIO_LEGEND, "An open square is the estimate of 1 site. Each factor is adjusted for the others and for the hospital; all from the SOFA score on are those of the day before.",
                     "FiO2 indicates fraction of inspired oxygen; PEEP, positive end-expiratory pressure;", sub(" indicates", ",", sub("[.]$", "; SOFA, Sequential Organ Failure Assessment.", TRIAL_NAMES))))
}

# One outcome under each definition of the trials.
definitions_figure <- function(read, outcome_name) {
  rows <- read("definitions_pooled.csv") |> filter(outcome == outcome_name)
  paper_figure(definition_forest(rows, ratio_axis_title(rows)), forest_height(nrow(definition_forest_rows(rows))),
               paste0(sub(" \\(.*$", "", outcome_name), " by Definition of the Trial"),
               paste(RATIO_LEGEND, "An open square is the estimate of 1 site. PEEP indicates positive end-expiratory pressure;", sub(" indicates", ",", TRIAL_NAMES)))
}

# The sites by number, in the order of their names. The key stays with the pooled results.
site_numbers <- function(sites) data.frame(site = sort(unique(sites)), number = sprintf("Site %02d", seq_along(unique(sites))), stringsAsFactors = FALSE)

# One primary outcome and trial in each site.
sites_figure <- function(read, model_name, trial) {
  by_site <- read("outcome_models_by_site.csv")
  key <- site_numbers(by_site$site)
  by_site$site <- key$number[match(by_site$site, key$site)]
  by_site <- by_site[by_site$model == model_name & substr(by_site$term, 1, 3) == trial, ]
  pooled <- read("outcome_models_pooled.csv") |> filter(model == model_name, substr(term, 1, 3) == trial)
  paper_figure(site_forest(by_site, pooled, ratio_axis_title(pooled), show_weights = TRUE), forest_height(nrow(site_forest_rows(by_site, pooled))),
               paste0(outcome_label(model_name), " by Site, ", trial),
               paste(RATIO_LEGEND, "The size of a square follows the weight of the site. The diamond is the pooled estimate with its 95% CI.",
                     "An open square is a site that is not in the pooled estimate.", TRIAL_NAMES))
}

main_figures <- function(read, adjusted) list(
  "Figure 1" = function() cohort_figure(read),
  "Figure 2" = function() delivery_figure(read, adjusted))

# The agreement by hospital, the factors of delivery, one figure for each outcome of the definitions, then one for each primary outcome and trial.
supplement_figures <- function(read) {
  outcomes <- unique(read("definitions_pooled.csv")$outcome)
  by_definition <- lapply(outcomes, function(outcome) function() definitions_figure(read, outcome))
  pooled <- read("outcome_models_pooled.csv") |> filter(role == "primary", n_sites > 0)
  by_site <- lapply(seq_len(nrow(pooled)), function(i) function() sites_figure(read, pooled$model[i], substr(pooled$term[i], 1, 3)))
  made <- c(function() agreement_figure(read), function() factors_figure(read), by_definition, by_site)
  setNames(made, paste("eFigure", seq_along(made)))
}

# A Word document of paragraphs, each under its name in bold.
write_paragraphs <- function(paragraphs, path) {
  text <- function(bold) fp_text(font.family = "Arial", font.size = 11, bold = bold)
  document <- read_docx()
  for (name in names(paragraphs)) {
    document <- body_add_fpar(document, fpar(ftext(name, text(TRUE)))) |> body_add_fpar(fpar(ftext(paragraphs[[name]], text(FALSE)))) |> body_add_par("")
  }
  print(document, target = path)
}

# The titles and legends of the figures, which JAMA wants in the manuscript and not in the figure.
legends <- function(figures) setNames(lapply(figures, `[[`, "legend"), paste0(names(figures), ". ", vapply(figures, `[[`, "", "title")))

# ---- the run --------------------------------------------------------------------------------

# Makes each item and keeps those that could be made. Says why one could not.
make_items <- function(items) {
  made <- lapply(names(items), function(name) tryCatch({
    item <- items[[name]]()
    cat("made    ", name, ". ", item$title, "\n", sep = "")
    item
  }, error = function(e) cat("NOT MADE ", name, ": ", conditionMessage(e), "\n", sep = "")))
  names(made) <- names(items)
  made[lengths(made) > 0]
}

file_name <- function(name) gsub(" ", "_", tolower(name))      # "eTable 1" is etable_1

# Makes every table and figure. `second_round` may be NULL. Gives TRUE back when nothing is missing.
make_manuscript <- function(pooled, second_round = NULL) {
  read <- function(name) pooled_file(pooled, name)
  adjusted <- function(name) if (!is.null(second_round)) pooled_file(second_round, name)
  read("outcome_models_pooled.csv")                            # stops here when this is not a folder of combine_sites.R
  folders <- file.path(pooled, c("manuscript_tables", "manuscript_figures"))
  unlink(folders, recursive = TRUE)
  for (folder in folders) dir.create(folder)

  wanted <- list(main_tables = main_tables(read), supplement_tables = supplement_tables(read, adjusted))
  tables <- lapply(wanted, make_items)
  for (document in names(tables)) {
    if (length(tables[[document]])) write_word(tables[[document]], file.path(folders[1], paste0(document, ".docx")))
    for (name in names(tables[[document]])) write_table_csv(name, tables[[document]][[name]], file.path(folders[1], paste0(file_name(name), ".csv")))
  }

  wanted_figures <- c(main_figures(read, adjusted), supplement_figures(read))
  figures <- make_items(wanted_figures)
  for (name in names(figures)) save_figure(figures[[name]]$plot, file.path(folders[2], file_name(name)), width = 7, height = figures[[name]]$height)
  write_paragraphs(legends(figures), file.path(folders[2], "figure_legends.docx"))

  sentences <- make_items(list("Results text" = function() list(title = "the sentences of the Results section", paragraphs = results_text(
    read("flow_pooled.csv"), read("table1_pooled.csv"), read("delivery_pooled.csv"), read("agreement_pooled.csv"), read("agreement_measures.csv"),
    read("flowsheet_years_pooled.csv"), read("outcome_models_pooled.csv")))))
  if (length(sentences)) write_paragraphs(sentences[[1]]$paragraphs, file.path(folders[1], "results_text.docx"))
  small <- small_differences(read("flow_pooled.csv"), read("delivery_pooled.csv"))
  if (length(small)) cat("LOOK: Figure 1 and eTable 8 differ by 1 to 10 eligible days for the ", paste(small, collapse = " and the "), ". Leave one of the two numbers out before you publish\n", sep = "")
  write.csv(site_numbers(read("outcome_models_by_site.csv")$site), file.path(pooled, "site_numbers.csv"), row.names = FALSE)
  sum(lengths(tables)) + length(figures) + length(sentences) == sum(lengths(wanted)) + length(wanted_figures) + 1
}

if (sys.nframe() == 0) {
  arguments <- commandArgs(trailingOnly = TRUE)
  if (!length(arguments) %in% 1:2) stop("Usage: Rscript code/coordinating/manuscript.R <pooled folder> [<second-round folder>]")
  complete <- make_manuscript(arguments[1], if (length(arguments) == 2) arguments[2])
  cat(if (complete) "Every table and figure was made.\n" else "Some items are missing: see NOT MADE above.\n")
  quit(status = if (complete) 0 else 2)
}
