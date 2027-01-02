#!/usr/bin/env Rscript
# Coordinating center: combine the shared folders of the sites.
#
#   Rscript code/coordinating/combine_sites.R <folder with one sub-folder per site> <output folder>
#
# Each sub-folder is the output_to_share/ of one site. The script reads aggregate files only. It refuses a
# file that looks like patient data, and it does not check a site's small counts. It writes the tables and
# figures of the pooled results into the output folder, which must be new or empty, and it runs to the end
# when a product cannot be made: methods_as_run.txt lists what was skipped and why.
#
# The functions are in pooling.R and figures.R of this folder. README.md says what each output is.

# =============================================================================================
# SETTINGS
# Every value below is a DRAFT DEFAULT. The statistician owns these choices and reviews them.
# methods_as_run.txt records the values that a run used.
# =============================================================================================

# --- pooling the model estimates of the sites ---

# Draft default: the variance between the sites is estimated by restricted maximum likelihood.
# Any estimator of metafor::rma.uni can stand here, for example "PM" (Paule-Mandel) or "DL" (DerSimonian-Laird).
POOLING_METHOD <- "REML"

# Draft default: the Hartung-Knapp interval, with a standard error that is never smaller than the usual one
# (metafor test = "adhoc"). "knha" is Hartung-Knapp without that limit. "z" is the Wald interval.
INTERVAL_METHOD <- "adhoc"

# Draft default: the prediction interval as metafor computes it, with (sites - 1) degrees of freedom.
# "Riley" uses (sites - 2).
PREDICTION_INTERVAL <- "metafor"

# Draft default: a prediction interval is given from 3 sites on. Methods papers advise against one with
# fewer than 10 (README): the statistician decides whether to report it.
MIN_SITES_FOR_PREDICTION <- 3

# Draft default: 95% confidence and prediction intervals.
CONFIDENCE_LEVEL <- 0.95

# Draft default: a site's model is pooled only when it has the covariates and reference levels that most
# sites have (docs/outcomes.md). FALSE pools it anyway and names it in the column `note`.
# A site whose model is of another family (an odds ratio beside a rate ratio) is never pooled.
REQUIRE_SAME_COVARIATES <- TRUE

# Draft default: a site with another definitions version is set aside. NULL expects the version most sites have.
POOL_OTHER_VERSIONS <- FALSE
EXPECTED_DEFINITIONS_VERSION <- NULL

# Draft default: a file whose checksum is not the one in the site's manifest is set aside.
USE_CHANGED_FILES <- FALSE

# The sites of the study, by the name each gives itself. A site in this list without a folder gets a row in
# disposition.csv. NULL: only the folders that are there are listed.
EXPECTED_SITES <- NULL

# Draft default: which models are primary and which secondary (docs/outcomes.md: extubation and
# ventilator-free days are the main known effects; mortality is secondary, D-89). The statistician decides
# whether the landmark models take the place of the episode models (D-88). Each exposure of a primary model gets a forest plot.
PRIMARY_MODELS <- c("A3_primary_discrete_time", "A3_secondary_finegray", "A4_part2_VFD_survivors", "A5_ICU_LOS_ZTNB")
SECONDARY_MODELS <- c("A3_secondary_cox", "A4_part1_alive28d", "A5_mortality_logistic")

# --- shares of the hospitals: delivery and agreement ---

# Draft default: the interval of a share from counts is the Wilson score interval. "exact" is Clopper-Pearson.
# It is used for each hospital, and for the summed counts when the mixed model of the hospitals cannot be fitted.
COUNT_INTERVAL <- "Wilson"

# Draft default: the range between hospitals (lowest and highest share) counts hospitals with at least this
# many days in the denominator. The mixed model uses every hospital.
MIN_DAYS_FOR_RANGE <- 30

# Draft default: the delivery figure shows this definition of the trials.
DELIVERY_FIGURE_DEFINITION <- "Main"

# --- tables ---

# Draft default: the percent of a category is of the patients with a known value. "all" is of all in the group.
TABLE1_PERCENT_OF <- "known values"
TABLE1_DIGITS <- 1

# The count table of the ICU stay holds one value above this for "more than this many days" (the sites write 61).
ICU_STAY_CAP <- 60

# --- figures ---

# Draft default: every figure is 7 inches wide, two columns of JAMA. 3.5 and 5 are the other widths.
FIGURE_WIDTH <- 7

# Draft default: the forest plot of the sites prints the weight of each site.
SHOW_WEIGHTS <- TRUE

# =============================================================================================
# THE FILES OF A SITE. "{site}" stands for the name of the site. A name must match exactly.
# =============================================================================================

# Coefficient files whose models go into outcome_models_pooled.csv, by what they are.
MODEL_FILES <- list(
  "main" = c("A3_tte_outcomes/models/{site}_A3_dt_primary_coefs.csv",
             "A3_tte_outcomes/models/{site}_A3_cox_secondary_coefs.csv",
             "A3_tte_outcomes/models/{site}_A3_fg_secondary_coefs.csv",
             "A4_VFD_outcomes/models/{site}_A4_part1_alive28d_coefs.csv",
             "A4_VFD_outcomes/models/{site}_A4_part2_vfd_survivors_coefs.csv",
             "A5_mort_outcomes/models/{site}_A5_icu_los_coefs.csv",
             "A5_mort_outcomes/models/{site}_A5_mortality_coefs.csv"),
  "other rule for the end of ventilation" = "A3_tte_outcomes/models/{site}_A3_outcome_checks_coefs.csv",
  "other definition of death" = c("A4_VFD_outcomes/models/{site}_A4_deaths_only_coefs.csv",
                                  "A5_mort_outcomes/models/{site}_A5_mortality_deaths_only_coefs.csv",
                                  "A5_mort_outcomes/models/{site}_A5_mortality_anydeath_coefs.csv"),
  "complete rows" = "A5_mort_outcomes/models/{site}_A345_complete_case_coefs.csv",
  "episode means" = "A5_mort_outcomes/models/{site}_A345_episode_means_sensitivity_coefs.csv")

FILES <- c(
  specifications = "diagnostics/{site}_model_specs_a345.csv",
  definitions    = "diagnostics/{site}_sensitivity_definitions_all.csv",
  known_effect   = "A3_tte_outcomes/models/{site}_A3_known_effect_tests.csv",
  landmark       = "A5_mort_outcomes/models/{site}_A345_landmark_coefs.csv",
  table1         = "diagnostics/{site}_table1_pooling.csv",
  agreement      = "A2_criterion/models/{site}_A2_confusion_by_hospital.csv",
  agreement_main = "A2_criterion/models/{site}_A2_confusion_matrix.csv",
  agreement_more = "A2_criterion/models/{site}_A2_sensitivity_confusion_matrix.csv",
  delivery       = "diagnostics/{site}_delivery_counts_by_hospital.csv",
  vfd_counts     = "A4_VFD_outcomes/models/{site}_A4_vfd_counts.csv",
  los_counts     = "A5_mort_outcomes/models/{site}_A5_los_counts.csv")

EXPECTED_FILES <- unique(c(unlist(MODEL_FILES, use.names = FALSE), unname(FILES)))

# =============================================================================================
# THE RUN
# =============================================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(ggplot2)
  library(patchwork)
})

# The folder of this script, also when another script sources it.
script_folder <- function() {
  for (frame in rev(sys.frames())) if (!is.null(frame$ofile)) return(dirname(frame$ofile))
  file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
  if (length(file)) dirname(file[1]) else file.path("code", "coordinating")
}
COORDINATING <- script_folder()
source(file.path(COORDINATING, "pooling.R"))
source(file.path(COORDINATING, "figures.R"))

# What one run knows: its sites, the checks, the settings, and what it made and skipped.
new_run <- function(sites, output) {
  run <- new.env()
  run$sites <- sites
  run$output <- output
  run$settings <- pooling_settings(POOLING_METHOD, INTERVAL_METHOD, PREDICTION_INTERVAL, MIN_SITES_FOR_PREDICTION, CONFIDENCE_LEVEL)
  run$made <- character(0)
  run$skipped <- character(0)
  run$model_rows <- list()
  run$counts <- list()
  run
}

# The output folder must be new or empty, so that no file of an earlier run stays beside the new ones.
# Adapted from CLIF-culture-practices/code/11_pool_site_trends.R of the CLIF consortium.
start_output <- function(output) {
  if (dir.exists(output) && length(list.files(output, all.files = TRUE, no.. = TRUE)))
    stop("The output folder must be new or empty: ", output)
  dir.create(file.path(output, "figures"), recursive = TRUE, showWarnings = FALSE)
}

# The checksum of every file of every site. It is taken before and after the run: the inputs must not change meanwhile.
# Adapted from CLIF-culture-practices/code/11_pool_site_trends.R of the CLIF consortium.
input_checksums <- function(sites) {
  files <- unlist(lapply(sites$folder, list.files, recursive = TRUE, full.names = TRUE))
  tools::md5sum(files)
}

# Stops the product that is being made, with the reason. The run goes on with the next product.
skip <- function(...) stop(..., call. = FALSE)

# Makes one product. When it cannot be made, the reason is kept and the run goes on.
product <- function(run, name, make) {
  cat("--", name, "\n")
  tryCatch(make(), error = function(e) {
    run$skipped <- c(run$skipped, paste0(name, ": ", conditionMessage(e)))
    cat("   skipped:", conditionMessage(e), "\n")
  })
  invisible(NULL)
}

# Writes one table of results. A table with a column that identifies a patient is never written.
write_output <- function(run, table, file) {
  private <- private_columns(names(table))
  if (length(private)) skip(file, " would hold the column ", paste(private, collapse = ", "))
  write.csv(table, file.path(run$output, file), row.names = FALSE, na = "")
  run$made <- c(run$made, file)
}

# Writes one figure as PDF and PNG.
write_figure <- function(run, plot, name, height) {
  save_figure(plot, file.path(run$output, "figures", name), width = FIGURE_WIDTH, height = height)
  run$made <- c(run$made, file.path("figures", paste0(name, c(".pdf", ".png"))))
}

# One kind of file from every site, with the column `aside`: why the rows of a site are set aside, or NA.
read_kind <- function(run, pattern) {
  table <- read_all_sites(run$sites, pattern)
  if (is.null(table)) return(NULL)
  why <- set_aside(run$sites$site, pattern, run$checked, POOL_OTHER_VERSIONS, USE_CHANGED_FILES)
  table$aside <- why[match(table$site, run$sites$site)]
  table
}

# The rows of one kind of file that can be used. The product is skipped when there are none.
usable <- function(run, pattern) {
  table <- read_kind(run, pattern)
  if (is.null(table)) skip("no site sent ", pattern)
  table <- table[is.na(table$aside), setdiff(names(table), "aside")]
  if (!nrow(table)) skip("every site's ", pattern, " is set aside: see disposition.csv")
  table
}

# A name that can be part of a file name.
slug <- function(text) gsub("^_|_$", "", gsub("[^A-Za-z0-9]+", "_", text))

# ---- the checks -----------------------------------------------------------------------------

# The hospital rows of Analysis 2 must add up to the site rows of the same site.
check_agreement_sums <- function(run) {
  by_hospital <- read_all_sites(run$sites, FILES[["agreement"]])
  by_site <- bind_rows(read_all_sites(run$sites, FILES[["agreement_main"]]), read_all_sites(run$sites, FILES[["agreement_more"]]))
  if (is.null(by_hospital) || !nrow(by_site)) return(invisible(NULL))
  problems <- hospital_sum_problems(by_hospital, by_site, c("trial", "sensitivity_label"), c("TP", "TN", "FP", "FN"))
  run$checked <- mark_file(run$checked, FILES[["agreement"]], problems$site, "does not add up", problems$reason)
}

# What each model was at each site, compared between the sites. NULL when no site sent it.
read_specifications <- function(run) {
  specs <- read_kind(run, FILES[["specifications"]])
  if (is.null(specs)) return(NULL)
  compare_specifications(specs[is.na(specs$aside), ], REQUIRE_SAME_COVARIATES)
}

# ---- the model estimates --------------------------------------------------------------------

# The exposure rows of some coefficient files, each with its status. They are kept for the disposition table.
model_rows <- function(run, patterns, source = NA_character_) {
  tables <- lapply(patterns, function(pattern) read_kind(run, pattern))
  tables <- tables[!vapply(tables, is.null, logical(1))]
  if (!length(tables)) return(NULL)
  rows <- exposure_rows(bind_rows(tables))
  rows <- row_status(rows, rows$aside, run$specifications)
  rows$source <- source
  run$model_rows[[length(run$model_rows) + 1]] <- rows[c("site", "model", "term", "status", "reason")]
  rows
}

# The ratio that a model estimates, from the model family that most sites report.
measure_of_models <- function(run, models) {
  specs <- run$specifications
  if (is.null(specs)) return(rep("Ratio", length(models)))
  vapply(models, function(model) measure_of(most_common(specs$family[specs$model == model])), character(1), USE.NAMES = FALSE)
}

# "primary", "secondary", or what the file of the model is.
role_of <- function(model, source) ifelse(model %in% PRIMARY_MODELS, "primary", ifelse(model %in% SECONDARY_MODELS, "secondary", source))

# The columns of a by-site table, in a fixed order.
by_site_columns <- function(by_site) {
  first <- c("site", "source", "analysis", "outcome", "definition", "trial", "view", "check", "model", "term", "estimate", "conf.low",
             "conf.high", "log_estimate", "std.error", "p.value", "n", "n_hospitals", "single_hosp", "status", "reason", "used", "weight")
  by_site[intersect(first, names(by_site))]
}

pool_outcome_models <- function(run) {
  rows <- bind_rows(lapply(names(MODEL_FILES), function(source) model_rows(run, MODEL_FILES[[source]], source)))
  if (!nrow(rows)) skip("no site sent a coefficient file of the outcome models")
  result <- pool_ratios(rows, c("model", "term"), run$settings)
  pooled <- result$pooled
  pooled$role <- role_of(pooled$model, rows$source[match(pooled$model, rows$model)])
  pooled$measure <- measure_of_models(run, pooled$model)
  pooled <- pooled[order(match(pooled$role, c("primary", "secondary")), pooled$model, pooled$term), ]
  write_output(run, relocate(pooled, role, measure, .after = term), "outcome_models_pooled.csv")
  write_output(run, by_site_columns(result$by_site), "outcome_models_by_site.csv")
  run$outcome_models <- list(pooled = pooled, by_site = result$by_site)
}

# One forest plot for each exposure of each primary model: the sites and the pooled estimate.
draw_site_forests <- function(run) {
  if (is.null(run$outcome_models)) skip("the outcome models were not pooled")
  pooled <- run$outcome_models$pooled
  pooled <- pooled[pooled$role == "primary" & pooled$n_sites > 0, ]
  if (!nrow(pooled)) skip("no primary model has an estimate")
  for (i in seq_len(nrow(pooled))) {
    by_site <- run$outcome_models$by_site
    by_site <- by_site[by_site$model == pooled$model[i] & by_site$term == pooled$term[i], ]
    plot <- site_forest(by_site, pooled[i, ], paste(pooled$measure[i], "(95% CI)"), SHOW_WEIGHTS, FIGURE_WIDTH)
    write_figure(run, plot, slug(paste("forest", pooled$model[i], pooled$term[i])), forest_height(nrow(site_forest_rows(by_site, pooled[i, ]))))
  }
}

# One table of pooled ratios from one kind of coefficient file.
pool_one_file <- function(run, pattern, keys, file) {
  rows <- model_rows(run, pattern)
  if (is.null(rows) || !nrow(rows)) skip("no site sent ", pattern)
  result <- pool_ratios(rows, keys, run$settings)
  result$pooled$measure <- measure_of_models(run, result$pooled$model)
  write_output(run, relocate(result$pooled, measure, .after = term), file)
  result
}

pool_definitions <- function(run) {
  keys <- c("analysis", "outcome", "definition", "trial", "model", "term")
  run$definitions <- pool_one_file(run, FILES[["definitions"]], keys, "definitions_pooled.csv")$pooled
}

# One forest plot of all definitions of the trials for each outcome.
draw_definition_forests <- function(run) {
  if (is.null(run$definitions)) skip("the definitions were not pooled")
  outcomes <- unique(run$definitions[c("analysis", "outcome")])
  for (i in seq_len(nrow(outcomes))) {
    part <- run$definitions[run$definitions$analysis == outcomes$analysis[i] & run$definitions$outcome == outcomes$outcome[i], ]
    plot <- definition_forest(part, paste(most_common(part$measure), "(95% CI)"), FIGURE_WIDTH)
    write_figure(run, plot, slug(paste("forest_definitions", outcomes$analysis[i], outcomes$outcome[i])),
                 forest_height(nrow(definition_forest_rows(part))))
  }
}

# ---- the tables of counts -------------------------------------------------------------------

pool_the_table1 <- function(run) {
  write_output(run, pool_table1(usable(run, FILES[["table1"]]), TABLE1_PERCENT_OF, TABLE1_DIGITS), "table1_pooled.csv")
}

pool_the_agreement <- function(run) {
  result <- pool_agreement(usable(run, FILES[["agreement"]]), CONFIDENCE_LEVEL, COUNT_INTERVAL, MIN_DAYS_FOR_RANGE)
  write_output(run, result$pooled, "agreement_pooled.csv")
}

pool_the_delivery <- function(run) {
  result <- pool_delivery(usable(run, FILES[["delivery"]]), CONFIDENCE_LEVEL, COUNT_INTERVAL, MIN_DAYS_FOR_RANGE)
  columns <- c("site", "hospital_id", "trial", "definition", "delivered_column", "eligible_column", "n_vent_days", "n_eligible_days",
               "n_delivered", "share", "conf.low", "conf.high", "in_range")
  write_output(run, result$pooled, "delivery_pooled.csv")
  write_output(run, result$hospitals[intersect(columns, names(result$hospitals))], "delivery_by_hospital.csv")
  run$delivery <- result
}

draw_delivery <- function(run) {
  if (is.null(run$delivery)) skip("delivery was not pooled")
  hospitals <- run$delivery$hospitals[run$delivery$hospitals$definition == DELIVERY_FIGURE_DEFINITION, ]
  pooled <- run$delivery$pooled[run$delivery$pooled$definition == DELIVERY_FIGURE_DEFINITION, ]
  if (!nrow(hospitals)) skip("no hospital has the definition ", DELIVERY_FIGURE_DEFINITION)
  write_figure(run, delivery_plot(hospitals, pooled), "delivery_by_hospital", height = 3.2)
}

# The count table of one outcome, added up. Ventilator-free days and ICU stay share one output file.
pool_the_counts <- function(run, pattern, value, cap = NA) {
  run$counts[[value]] <- pool_counts(usable(run, pattern), value, cap)
}

# ---- the record of the run ------------------------------------------------------------------

# Every site by every expected file and every model.
write_disposition <- function(run) {
  rows <- bind_rows(run$model_rows)
  if (!nrow(rows)) rows <- data.frame(site = character(0), model = character(0), term = character(0), status = character(0),
                                      reason = character(0), stringsAsFactors = FALSE)
  models <- model_dispositions(rows, run$sites$site, c(PRIMARY_MODELS, SECONDARY_MODELS))
  disposition <- bind_rows(run$checked, models)
  write_output(run, disposition, "disposition.csv")
  disposition
}

# The settings in words.
interval_in_words <- function() {
  switch(INTERVAL_METHOD,
         adhoc = "Hartung-Knapp: a t distribution with (sites - 1) degrees of freedom, and a standard error that is never smaller than the usual one (metafor test = \"adhoc\")",
         knha = "Hartung-Knapp: a t distribution with (sites - 1) degrees of freedom (metafor test = \"knha\")",
         z = "Wald: a normal distribution (metafor test = \"z\")",
         paste0("metafor test = \"", INTERVAL_METHOD, "\""))
}

package_versions <- function() {
  packages <- c("metafor", "lme4", "dplyr", "ggplot2", "patchwork")
  version <- function(package) if (requireNamespace(package, quietly = TRUE)) as.character(packageVersion(package)) else "not installed"
  paste0("  ", packages, " ", vapply(packages, version, ""))
}

# A plain statement of what this run did, with the settings it used.
write_methods <- function(run, disposition, inputs_unchanged) {
  versions <- disposition[disposition$kind == "site" & disposition$item == "definitions_version", ]
  problems <- disposition[disposition$kind == "file" & disposition$status %in% c("refused", "checksum differs", "does not add up"), ]
  percent <- paste0(100 * CONFIDENCE_LEVEL, "%")
  lines <- c(
    "ABT-RISE coordinating center: the methods as run",
    paste("Run:", format(Sys.time(), "%Y-%m-%d %H:%M")),
    paste("Sites with a folder:", nrow(run$sites), "-", paste(run$sites$site, collapse = ", ")),
    paste0("Definitions version of each site: ", paste0(versions$site, " ", versions$reason, " (", versions$status, ")", collapse = "; ")),
    paste("The input files", if (inputs_unchanged) "did not change" else "CHANGED", "during the run."),
    "",
    "WHAT THE SCRIPT READS",
    "Aggregate files of each site only: counts, means and model estimates. It needs no patient data.",
    "A file with a column that identifies a patient or holds a date and time is refused and not read.",
    "The script does not check a site's small counts. That review is the site's, before it shares its folder.",
    "It takes the sites to hold different hospitals and patients. It cannot check that.",
    "",
    "MODEL ESTIMATES OF THE SITES (outcome models, definitions of the trials, known-effect test, landmark models)",
    "Each site fits the same model, with multiple imputation pooled by Rubin's rules within the site.",
    "The coordinating center pools the log of each SAT and SBT ratio across the sites:",
    paste0("  Model: random effects. Variance between the sites: ", POOLING_METHOD, " (metafor::rma.uni)."),
    paste0("  ", percent, " confidence interval: ", interval_in_words(), "."),
    paste0("  ", percent, " prediction interval: from ", MIN_SITES_FOR_PREDICTION, " sites on; ",
           if (PREDICTION_INTERVAL == "Riley") "t distribution with (sites - 2) degrees of freedom (Riley)"
           else "t distribution with (sites - 1) degrees of freedom (the metafor default)", "."),
    "  Heterogeneity: tau-squared, I-squared with its Q-profile interval, and Q with its degrees of freedom and P value.",
    "  Sensitivity: the common-effect (inverse-variance) estimate stands beside each pooled estimate.",
    "  One site with an estimate: that site's estimate and limits, marked as not pooled.",
    "  A model that a site could not fit is left out and listed in disposition.csv. It is never counted as zero.",
    paste0("  Same covariates and reference levels required: ", REQUIRE_SAME_COVARIATES, ". The model family must always be the same."),
    paste0("  Sites with another definitions version pooled: ", POOL_OTHER_VERSIONS, ". Files with another checksum used: ", USE_CHANGED_FILES, "."),
    paste0("  Primary models: ", paste(PRIMARY_MODELS, collapse = ", "), "."),
    paste0("  Secondary models: ", paste(SECONDARY_MODELS, collapse = ", "), "."),
    "",
    "TABLE 1",
    "Counts are added up. The pooled mean is the mean of the site means, weighted by the number of patients with a value.",
    "The pooled SD combines the spread within the sites and the spread of the site means:",
    "  SD^2 = [ sum (n_i - 1) * SD_i^2 + sum n_i * (mean_i - mean)^2 ] / (N - 1)",
    "Medians and quartiles of the sites are not pooled.",
    paste0("Percent of a category: of ", if (TABLE1_PERCENT_OF == "known values") "the patients with a known value" else "all patients of the group", "."),
    "",
    "AGREEMENT OF THE SIGNATURE WITH THE FLOWSHEET, AND DELIVERY OF THE TRIALS",
    "The flowsheet is an imperfect reference standard: positive, negative and overall percent agreement are reported.",
    "The cells of the 2x2 tables of all hospitals are added up, and each metric and kappa is computed from the sums.",
    "Delivery is the share of eligible days with a trial; the overall share is all days with a trial over all eligible days.",
    "Between hospitals: a binomial mixed model on the counts, with a random intercept for each hospital (lme4::glmer).",
    paste0("  It gives the share at a hospital with an average effect, its ", percent, " profile likelihood interval, the variance between"),
    "  the hospitals on the logit scale, the median odds ratio and the intraclass correlation on the latent scale.",
    paste0("  When the model cannot be fitted (one hospital, no variation, no convergence): the summed counts with a ", COUNT_INTERVAL, " interval."),
    "  The column `method` of agreement_pooled.csv and delivery_pooled.csv says which was used in each row.",
    paste0("Interval of each hospital in the figure: ", COUNT_INTERVAL, ". It treats the days as independent."),
    paste0("Range between hospitals: hospitals with at least ", MIN_DAYS_FOR_RANGE, " days in the denominator."),
    "",
    "VENTILATOR-FREE DAYS AND ICU STAY",
    "The count tables of the sites are added up. The median and the quartiles are those of all patients (R quantile type 7).",
    paste0("An ICU stay of more than ", ICU_STAY_CAP, " days is one value in the count tables, so a quartile above it is given as >", ICU_STAY_CAP, "."),
    "",
    "FIGURES",
    paste0("Width ", FIGURE_WIDTH, " inches; font ", figure_font(), "; vector PDF and a PNG copy at 600 dpi."),
    "",
    "SOFTWARE",
    paste0("  ", R.version.string),
    package_versions(),
    "",
    paste0("MADE (", length(run$made), " files)"),
    paste0("  ", run$made),
    "",
    paste0("SKIPPED (", length(run$skipped), ")"),
    if (length(run$skipped)) paste0("  ", run$skipped) else "  nothing",
    "",
    paste0("FILES REFUSED OR SET ASIDE (", nrow(problems), ")"),
    if (nrow(problems)) paste0("  ", problems$site, " ", problems$item, ": ", problems$status, ". ", problems$reason) else "  none")
  writeLines(lines, file.path(run$output, "methods_as_run.txt"))
}

# ---- everything, in order -------------------------------------------------------------------

main <- function(input, output) {
  start_output(output)
  sites <- site_folders(input)
  before <- input_checksums(sites)
  run <- new_run(sites, output)
  cat("Sites:", paste(sites$site, collapse = ", "), "\n")

  run$checked <- check_sites(sites, EXPECTED_FILES, EXPECTED_DEFINITIONS_VERSION, EXPECTED_SITES)
  product(run, "hospital rows add up to the site rows", function() check_agreement_sums(run))
  product(run, "specifications of the models", function() run$specifications <- read_specifications(run))

  product(run, "outcome models", function() pool_outcome_models(run))
  product(run, "forest plots of the primary models", function() draw_site_forests(run))
  product(run, "definitions of the trials", function() pool_definitions(run))
  product(run, "forest plots of the definitions", function() draw_definition_forests(run))
  product(run, "known-effect test", function() pool_one_file(run, FILES[["known_effect"]], c("trial", "view", "question", "model", "term"), "known_effect_pooled.csv"))
  product(run, "landmark models", function() pool_one_file(run, FILES[["landmark"]], c("model", "term"), "landmark_pooled.csv"))

  product(run, "Table 1", function() pool_the_table1(run))
  product(run, "agreement", function() pool_the_agreement(run))
  product(run, "delivery", function() pool_the_delivery(run))
  product(run, "figure of delivery by hospital", function() draw_delivery(run))
  product(run, "ventilator-free days", function() pool_the_counts(run, FILES[["vfd_counts"]], "VFD_28"))
  product(run, "ICU stay", function() pool_the_counts(run, FILES[["los_counts"]], "ICU_LOS", ICU_STAY_CAP))
  if (length(run$counts)) write_output(run, bind_rows(run$counts), "vfd_los_pooled.csv")

  disposition <- write_disposition(run)
  inputs_unchanged <- identical(before, input_checksums(sites))
  write_methods(run, disposition, inputs_unchanged)

  cat("\nMade", length(run$made), "files in", output, "\n")
  if (length(run$skipped)) cat("Skipped:\n", paste0("  ", run$skipped, "\n"), sep = "")
  refused <- disposition[disposition$status %in% "refused", ]
  if (nrow(refused)) cat("REFUSED, not read (a column identifies a patient or holds a date and time):\n", paste0("  ", refused$site, " ", refused$item, "\n"), sep = "")
  if (!inputs_unchanged) stop("The input files changed during the run. Run it again.")
  invisible(run)
}

# Run only when this file is the script itself, not when a test sources it.
if (sys.nframe() == 0) {
  arguments <- commandArgs(trailingOnly = TRUE)
  if (length(arguments) != 2) stop("Usage: Rscript code/coordinating/combine_sites.R <folder with one sub-folder per site> <output folder>")
  main(arguments[1], arguments[2])
}
