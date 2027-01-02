#!/usr/bin/env Rscript
# Coordinating center: combine the shared folders of the sites.
#
#   Rscript code/coordinating/combine_sites.R <folder with one sub-folder per site> <output folder>
#
# Each sub-folder is the output/final_no_phi/ of one site. The script reads aggregate files only. It refuses a
# file that looks like patient data, and it does not check a site's small counts. It writes the tables and
# figures of the pooled results into the output folder, which must be new or empty and outside the input.
# It runs to the end when a product cannot be made: methods_as_run.txt lists what was skipped and why.
# It ends with status 2 when a product stopped for an error, so that a calling script can see it.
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

# Draft default: a prediction interval is given from 10 sites on. With fewer it is unreliable (README).
# Other CLIF projects give one from 3 sites on.
MIN_SITES_FOR_PREDICTION <- 10

# Draft default: 95% confidence and prediction intervals. The labels of the figures follow this value.
CONFIDENCE_LEVEL <- 0.95

# Draft default: the Bayesian sensitivity gives the standard deviation between the sites (log scale) a half-normal
# prior with this scale, and the mean a flat prior (package bayesmeta). With fewer than 5 sites in a pooled
# estimate the Hartung-Knapp interval is very wide, and the Bayesian columns are then the ones to read.
# NA leaves the Bayesian columns empty.
BAYES_TAU_PRIOR_SCALE <- 0.5

# How many cores the Bayesian sensitivity may use: all but one, and at most 8. It takes about 3 seconds for each
# pooled estimate of 12 sites, and a run has about 200 of them. The results do not depend on this number.
CORES <- max(1, min(8, parallel::detectCores() - 1, na.rm = TRUE))

# Draft default: a site's model is pooled only when it has the covariates and reference levels that more than
# half of the sites have (docs/outcomes.md). FALSE pools it anyway and names it in the column `note`.
# A site whose model is of another family (an odds ratio beside a rate ratio) or has another outcome
# definition is never pooled. The columns all_sites_ give, as a sensitivity, the estimate over all sites of
# the same family and outcome, whatever their covariates.
REQUIRE_SAME_COVARIATES <- TRUE

# Draft default: a site with another definitions version, or with none, is set aside. The sites must have run
# the version of this checkout (config/abtrise_params.yaml), so check out the version of the study before you
# run this script. A version in quotes, such as "2027-01-01-rules-8", expects that one. NULL expects the
# version that more than half of the sites have, and stops when there is none.
POOL_OTHER_VERSIONS <- FALSE
EXPECTED_DEFINITIONS_VERSION <- "this checkout"

# Draft default: none. A file is used only when its checksum is the one in the site's manifest. A file that
# was changed after the site's run, or that the manifest does not list, is set aside. After a review of such a
# file, put its md5 here: disposition.csv gives it. Only a file with exactly that content is then used.
ACCEPTED_CHECKSUMS <- character(0)

# The sites of the study, by the name each gives itself. A site in this list without a folder gets a row in
# disposition.csv. NULL: only the folders that are there are listed.
EXPECTED_SITES <- NULL

# Draft default: which models are primary and which secondary (docs/outcomes.md: extubation and
# ventilator-free days are the main known effects; mortality is secondary, D-89). The statistician decides
# whether the landmark models take the place of the episode models (D-88). Each exposure of a primary model gets a forest plot.
PRIMARY_MODELS <- c("A3_primary_discrete_time", "A3_secondary_finegray", "A4_part2_VFD_survivors", "A5_ICU_LOS_ZTNB")
SECONDARY_MODELS <- c("A3_secondary_cox", "A4_part1_alive28d", "A5_mortality_logistic")

# --- shares of the hospitals: delivery and agreement ---

# Draft default: the mixed model of the hospitals is fitted from 5 hospitals on. With fewer, the variance
# between hospitals cannot be estimated with any precision, and the row gives the summed counts.
MIN_HOSPITALS_FOR_MODEL <- 5

# Draft default: positive and negative percent agreement are also modelled together, as a sensitivity, when at
# least 10 hospitals have flowsheet-positive and flowsheet-negative days.
MIN_HOSPITALS_FOR_BIVARIATE <- 10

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

# --- figures ---

# Draft default: every figure is 7 inches wide, two columns of JAMA. 3.5 and 5 are the other widths.
FIGURE_WIDTH <- 7

# Draft default: the forest plot of the sites prints the weight of each site.
SHOW_WEIGHTS <- TRUE

# Every setting above, by name. methods_as_run.txt writes each with its value. A test checks that none is missing.
SETTINGS <- c("POOLING_METHOD", "INTERVAL_METHOD", "PREDICTION_INTERVAL", "MIN_SITES_FOR_PREDICTION", "CONFIDENCE_LEVEL",
              "BAYES_TAU_PRIOR_SCALE", "CORES", "REQUIRE_SAME_COVARIATES", "POOL_OTHER_VERSIONS", "EXPECTED_DEFINITIONS_VERSION", "ACCEPTED_CHECKSUMS",
              "EXPECTED_SITES", "PRIMARY_MODELS", "SECONDARY_MODELS", "MIN_HOSPITALS_FOR_MODEL", "MIN_HOSPITALS_FOR_BIVARIATE", "COUNT_INTERVAL",
              "MIN_DAYS_FOR_RANGE",
              "DELIVERY_FIGURE_DEFINITION", "TABLE1_PERCENT_OF", "TABLE1_DIGITS", "FIGURE_WIDTH",
              "SHOW_WEIGHTS")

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
  covariate_checks = "diagnostics/{site}_covariate_checks_a345.csv",
  vcov_a345      = "diagnostics/{site}_model_vcov_a345.csv",
  definitions    = "diagnostics/{site}_sensitivity_definitions_all.csv",
  known_effect   = "A3_tte_outcomes/models/{site}_A3_known_effect_tests.csv",
  discordant     = "A3_tte_outcomes/models/{site}_A3_discordant_validity_coefs.csv",
  landmark       = "A5_mort_outcomes/models/{site}_A345_landmark_coefs.csv",
  table1         = "diagnostics/{site}_table1_pooling.csv",
  table1_ranges  = "diagnostics/{site}_table1_ranges.csv",
  agreement      = "A2_criterion/models/{site}_A2_confusion_by_hospital.csv",
  agreement_main = "A2_criterion/models/{site}_A2_confusion_matrix.csv",
  agreement_more = "A2_criterion/models/{site}_A2_sensitivity_confusion_matrix.csv",
  charted_years  = "diagnostics/{site}_flowsheet_documented_years.csv",
  delivery       = "diagnostics/{site}_delivery_counts_by_hospital.csv",
  factors_sat    = "A6_benchmark_outcomes/models/{site}_A6_SAT_glmm_coefs.csv",
  factors_sbt    = "A6_benchmark_outcomes/models/{site}_A6_SBT_glmm_coefs.csv",
  vfd_counts     = "A4_VFD_outcomes/models/{site}_A4_vfd_counts.csv",
  los_counts     = "A5_mort_outcomes/models/{site}_A5_los_counts.csv")

# The flow diagrams: hospitalizations, ventilator days, and the days eligible for each trial.
FLOW_FILES <- c(
  cohort    = "flow_diagrams/consort_cohort_{site}.json",
  vent_days = "flow_diagrams/consort_vent_days_{site}.json",
  sat_days  = "flow_diagrams/consort_sat_days_{site}.json",
  sbt_days  = "flow_diagrams/consort_sbt_days_{site}.json")

EXPECTED_FILES <- unique(c(unlist(MODEL_FILES, use.names = FALSE), unname(FILES), unname(FLOW_FILES)))

# The columns that each kind of file must have. A file without one of them cannot be used, and disposition.csv names the column.
COEFFICIENT_COLUMNS <- c("model", "term", "estimate", "std.error", "conf.low", "conf.high", "log_estimate")
REQUIRED_COLUMNS <- list(
  specifications   = c("model", "family", "covariates_used", "reference_levels", "status"),
  covariate_checks = c("model", "covariate", "action", "reason"),
  vcov_a345        = c("model", "term_1", "term_2", "covariance"),
  definitions      = c("analysis", "outcome", "definition", "trial", COEFFICIENT_COLUMNS),
  known_effect     = c("trial", "view", "question", COEFFICIENT_COLUMNS),
  discordant       = c("trial", "gate", "model_role", COEFFICIENT_COLUMNS),
  landmark         = COEFFICIENT_COLUMNS,
  table1           = c("variable", "kind", "level", "group", "n_group", "n_missing", "n", "mean", "sd"),
  table1_ranges    = c("variable", "group", "scale", "from", "to", "n"),
  agreement        = c("trial", "sensitivity_label", "idx_var", "hospital_id", "n_hospitalizations", "TP", "TN", "FP", "FN", "n_pairs"),
  agreement_main   = c("trial", "sensitivity_label", "TP", "TN", "FP", "FN"),
  agreement_more   = c("trial", "sensitivity_label", "TP", "TN", "FP", "FN"),
  charted_years    = c("trial", "hospital_id", "n_hospitals", "n_hospitals_used", "n_years", "n_years_used", "n_years_screen_only", "n_hospitalizations",
                       "n_hospitalizations_used", "n_eligible_days", "n_eligible_days_used", "n_delivered", "n_delivered_used"),
  delivery         = c("hospital_id", "trial", "definition", "n_vent_days", "n_eligible_days", "n_delivered"),
  factors_sat      = c("trial", setdiff(COEFFICIENT_COLUMNS, "model")),
  factors_sbt      = c("trial", setdiff(COEFFICIENT_COLUMNS, "model")),
  vfd_counts       = c("group", "from", "to", "n"),
  los_counts       = c("group", "from", "to", "n"))

# The columns that a file must have, from its name among the files of a site. A coefficient file of the outcome models has those of every coefficient file.
required_columns <- function(pattern) {
  kind <- names(FILES)[match(pattern, FILES)]
  if (is.na(kind)) COEFFICIENT_COLUMNS else REQUIRED_COLUMNS[[kind]]
}

# =============================================================================================
# THE RUN
# =============================================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(ggplot2)
  library(patchwork)
})

# The folder of a script from the arguments of Rscript, or NULL. Rscript writes a space in the path as "~+~".
folder_of_script <- function(arguments) {
  file <- sub("^--file=", "", grep("^--file=", arguments, value = TRUE))
  if (!length(file)) return(NULL)
  dirname(gsub("~+~", " ", file[1], fixed = TRUE))
}

# The folder of this script, also when another script sources it.
script_folder <- function() {
  for (frame in rev(sys.frames())) if (!is.null(frame$ofile)) return(dirname(frame$ofile))
  from_arguments <- folder_of_script(commandArgs(FALSE))
  if (is.null(from_arguments)) file.path("code", "coordinating") else from_arguments
}
COORDINATING <- script_folder()
source(file.path(COORDINATING, "pooling.R"))
source(file.path(COORDINATING, "figures.R"))

# The definitions version of this checkout: the one line of config/abtrise_params.yaml that names it.
checkout_version <- function(settings_file = file.path(COORDINATING, "..", "..", "config", "abtrise_params.yaml")) {
  if (!file.exists(settings_file)) stop("No ", settings_file, ": give EXPECTED_DEFINITIONS_VERSION the version of the study")
  lines <- grep('^ *definitions_version: *"', readLines(settings_file, warn = FALSE), value = TRUE)
  if (length(lines) != 1) stop("No single definitions_version in ", settings_file)
  sub('^ *definitions_version: *"([^"]+)".*$', "\\1", lines)
}

# The version that the sites must have, from the setting EXPECTED_DEFINITIONS_VERSION.
expected_version <- function(setting = EXPECTED_DEFINITIONS_VERSION) {
  if (identical(setting, "this checkout")) checkout_version() else setting
}

# The same in words, for methods_as_run.txt.
expected_version_in_words <- function(setting = EXPECTED_DEFINITIONS_VERSION) {
  if (is.null(setting)) return("the version that more than half of the sites have")
  paste0(expected_version(setting), if (identical(setting, "this checkout")) " (the version of this checkout)" else " (set by hand)")
}

# The commit of the checkout that holds this script, or "not known" without git.
checkout_commit <- function(folder = COORDINATING) {
  commit <- tryCatch(suppressWarnings(system2("git", c("-C", shQuote(folder), "rev-parse", "HEAD"), stdout = TRUE, stderr = FALSE)),
                     error = function(e) character(0))
  if (length(commit) == 1 && grepl("^[0-9a-f]{40}$", commit)) commit else "not known"
}

# What one run knows: its input, its sites, the checks, the settings, and what it made and skipped.
new_run <- function(input, sites, output) {
  run <- new.env()
  run$input <- input
  run$sites <- sites
  run$output <- output
  run$settings <- pooling_settings(POOLING_METHOD, INTERVAL_METHOD, PREDICTION_INTERVAL, MIN_SITES_FOR_PREDICTION, CONFIDENCE_LEVEL,
                                   BAYES_TAU_PRIOR_SCALE, CORES)
  run$made <- character(0)
  run$skipped <- character(0)          # every product that was not made, with the reason
  run$errors <- character(0)           # those among them that stopped for an error
  run$model_rows <- list()
  run$counts <- list()
  run
}

# A path in full, also when it does not exist yet: the part that exists is resolved, the rest is added.
full_path <- function(path) {
  if (file.exists(path)) return(normalizePath(path, winslash = "/"))
  file.path(full_path(dirname(path)), basename(path))
}

# Is a path the folder, or inside it?
is_inside <- function(path, folder) startsWith(paste0(full_path(path), "/"), paste0(full_path(folder), "/"))

# The output folder must be new or empty, so that no file of an earlier run stays beside the new ones, and it
# must lie outside the input, so that nothing is written into the folder of a site. This is checked before
# anything else. The folder is made later, when the folders of the sites were read and checked.
# Adapted from CLIF-culture-practices/code/11_pool_site_trends.R of the CLIF consortium.
check_output <- function(input, output) {
  if (!dir.exists(input)) stop("No input folder: ", input)
  if (dir.exists(output) && length(list.files(output, all.files = TRUE, no.. = TRUE))) stop("The output folder must be new or empty: ", output)
  if (is_inside(output, input)) stop("The output folder must lie outside the input folder: ", output)
}

create_output <- function(output) dir.create(file.path(output, "figures"), recursive = TRUE, showWarnings = FALSE)

# The checksum of every file of every site. It is taken before and after the run: the inputs must not change meanwhile.
# Adapted from CLIF-culture-practices/code/11_pool_site_trends.R of the CLIF consortium.
input_checksums <- function(sites) {
  files <- unlist(lapply(sites$folder, list.files, recursive = TRUE, full.names = TRUE))
  tools::md5sum(files)
}

# Leaves the product that is being made, with the reason: nothing is wrong, there is only nothing to make it from.
skip <- function(...) stop(structure(class = c("skip", "error", "condition"), list(message = paste0(...), call = NULL)))

# Keeps why a product was not made. An error is kept apart: it ends the script with status 2.
not_made <- function(run, name, condition, is_error) {
  line <- paste0(name, ": ", conditionMessage(condition))
  run$skipped <- c(run$skipped, line)
  if (is_error) run$errors <- c(run$errors, line)
  cat(if (is_error) "   ERROR:" else "   skipped:", conditionMessage(condition), "\n")
}

# Makes one product. When it cannot be made, the reason is kept and the run goes on.
product <- function(run, name, make) {
  cat("--", name, "\n")
  tryCatch(make(), skip = function(s) not_made(run, name, s, is_error = FALSE), error = function(e) not_made(run, name, e, is_error = TRUE))
  invisible(NULL)
}

# 2 when a product stopped for an error, 0 otherwise. A product that no site sent is not an error.
exit_status <- function(run) if (length(run$errors)) 2 else 0

# Writes one table of results. A table with a column that identifies a patient is never written.
write_output <- function(run, table, file) {
  private <- private_columns(names(table))
  if (length(private)) stop(file, " would hold the column ", paste(private, collapse = ", "))
  write.csv(table, file.path(run$output, file), row.names = FALSE, na = "")
  run$made <- c(run$made, file)
}

# Writes one figure as PDF and PNG.
write_figure <- function(run, plot, name, height) {
  save_figure(plot, file.path(run$output, "figures", name), width = FIGURE_WIDTH, height = height)
  run$made <- c(run$made, file.path("figures", paste0(name, c(".pdf", ".png"))))
}

# The title of the axis of a ratio, with the level of its interval.
ratio_title <- function(measure) paste0(measure, " (", interval_name(CONFIDENCE_LEVEL), ")")

# A name that can be part of a file name.
slug <- function(text) gsub("^_|_$", "", gsub("[^A-Za-z0-9]+", "_", text))

# ---- reading the files of the sites ---------------------------------------------------------

# Why the rows of one kind of file are set aside at each site, or NA, named by site.
aside <- function(run, pattern) {
  setNames(set_aside(run$sites$site, pattern, run$checked, POOL_OTHER_VERSIONS), run$sites$site)
}

# One kind of file from the sites given, each read and checked on its own. A site whose file cannot be used
# gets the status "not usable" in the disposition table, with the column and the reason, and the other sites go on.
read_kind <- function(run, pattern, sites = run$sites) {
  read <- read_sites(sites, pattern, required_columns(pattern))
  run$checked <- mark_file(run$checked, pattern, read$problems$site, "not usable", read$problems$reason)
  read$table
}

# Did any site send this kind of file?
any_site_sent <- function(run, pattern) {
  any(vapply(seq_len(nrow(run$sites)), function(i) file.exists(site_file(run$sites$folder[i], run$sites$site[i], pattern)), logical(1)))
}

# The rows of one kind of file that can be used. The sites that are set aside are dropped before anything is read.
# The product is skipped when no site is left.
usable <- function(run, pattern) {
  table <- read_kind(run, pattern, run$sites[is.na(aside(run, pattern)), ])
  if (!is.null(table)) return(table)
  if (!any_site_sent(run, pattern)) skip("no site sent ", pattern)
  skip("no site's ", pattern, " can be used: see disposition.csv")
}

# The rows of a coefficient file of every site, with the column `aside`: why a site's rows are set aside, or NA.
# The rows of a site that is set aside are read too, each site on its own, so that the disposition table can
# name its models. They are never pooled.
with_aside <- function(run, pattern) {
  table <- read_kind(run, pattern)
  if (is.null(table)) return(NULL)
  table$aside <- unname(aside(run, pattern)[table$site])
  table
}

# The sites that name one hospital twice in one group are left out of the product, and named.
without_repeated_hospitals <- function(run, pattern, table, keys) {
  repeating <- unique(table$site[duplicated(table[c("site", "hospital_id", keys)])])
  run$checked <- mark_file(run$checked, pattern, repeating, "not usable", rep("one hospital stands twice in one group", length(repeating)))
  table <- table[!table$site %in% repeating, ]
  if (!nrow(table)) skip("no site's ", pattern, " can be used: see disposition.csv")
  table
}

# ---- the checks -----------------------------------------------------------------------------

# The site rows of Analysis 2, from the files that can be used. Without any, an empty table with the columns that are compared.
agreement_site_rows <- function(run, by_hospital) {
  rows_of <- function(pattern) read_kind(run, pattern, run$sites[is.na(aside(run, pattern)), ])
  site_rows <- bind_rows(rows_of(FILES[["agreement_main"]]), rows_of(FILES[["agreement_more"]]))
  if (nrow(site_rows)) site_rows else by_hospital[0, c("site", AGREEMENT_KEYS, CELLS)]
}

# The hospital rows of Analysis 2 must add up to the site rows of the same site. The check fails closed: what
# cannot be compared is set aside like what does not add up, and so is every site when the check itself fails.
check_agreement_sums <- function(run) {
  pattern <- FILES[["agreement"]]
  problems <- fail_closed(run$sites$site, function() {
    by_hospital <- read_kind(run, pattern)
    if (is.null(by_hospital)) return(data.frame(site = character(0), status = character(0), reason = character(0)))
    hospital_sum_problems(by_hospital, agreement_site_rows(run, by_hospital), AGREEMENT_KEYS, CELLS)
  })
  run$checked <- mark_file(run$checked, pattern, problems$site, problems$status, problems$reason)
}

# What each model was at each site, compared between the sites that are not set aside. NULL when none sent it.
read_specifications <- function(run) {
  pattern <- FILES[["specifications"]]
  specs <- read_kind(run, pattern, run$sites[is.na(aside(run, pattern)), ])
  if (is.null(specs)) return(NULL)
  run$model_numbers <- specs
  checks <- FILES[["covariate_checks"]]
  compare_specifications(specs, REQUIRE_SAME_COVARIATES, read_kind(run, checks, run$sites[is.na(aside(run, checks)), ]))
}

# ---- the model estimates --------------------------------------------------------------------

# The exposure rows of some coefficient files, each with its status.
model_rows <- function(run, patterns, source = NA_character_) {
  tables <- lapply(patterns, function(pattern) with_aside(run, pattern))
  tables <- tables[!vapply(tables, is.null, logical(1))]
  if (!length(tables)) return(NULL)
  rows <- exposure_rows(bind_rows(tables))
  rows <- row_status(rows, rows$aside, run$specifications)
  rows$source <- rep(source, nrow(rows))
  rows
}

# Pools the rows, keeps the status of each for the disposition table, and puts the patients or days and the
# events of the sites in each estimate beside it.
pool_and_record <- function(run, rows, keys) {
  result <- pool_ratios(rows, keys, run$settings)
  run$model_rows[[length(run$model_rows) + 1]] <- result$by_site[c("site", "model", "term", "status", "reason")]
  if (!is.null(run$model_numbers)) result$pooled <- with_model_counts(result$pooled, run$model_numbers)
  result
}

# The ratio that a model estimates, from the model family that its sites report.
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
  result <- pool_and_record(run, rows, c("model", "term"))
  pooled <- result$pooled
  pooled$role <- role_of(pooled$model, rows$source[match(pooled$model, rows$model)])
  pooled$measure <- measure_of_models(run, pooled$model)
  pooled <- pooled[order(match(pooled$role, c("primary", "secondary")), pooled$model, pooled$term), ]
  write_output(run, relocate(pooled, role, measure, .after = term), "outcome_models_pooled.csv")
  write_output(run, by_site_columns(result$by_site), "outcome_models_by_site.csv")
  run$outcome_models <- list(pooled = pooled, by_site = result$by_site)
}

# Sensitivity: each primary model again without each of its sites in turn, from three sites on.
# With fewer sites the file has no rows.
leave_sites_out <- function(run) {
  if (is.null(run$outcome_models)) skip("the outcome models were not pooled")
  by_site <- run$outcome_models$by_site
  write_output(run, leave_one_out_ratios(by_site[by_site$model %in% PRIMARY_MODELS, ], c("model", "term"), run$settings),
               "outcome_models_leave_one_out.csv")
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
    plot <- site_forest(by_site, pooled[i, ], ratio_title(pooled$measure[i]), SHOW_WEIGHTS, FIGURE_WIDTH, CONFIDENCE_LEVEL)
    write_figure(run, plot, slug(paste("forest", pooled$model[i], pooled$term[i])), forest_height(nrow(site_forest_rows(by_site, pooled[i, ]))))
  }
}

# One table of pooled ratios from one kind of coefficient file.
pool_one_file <- function(run, pattern, keys, file) {
  rows <- model_rows(run, pattern)
  if (is.null(rows) || !nrow(rows)) skip("no site sent ", pattern)
  result <- pool_and_record(run, rows, keys)
  result$pooled$measure <- measure_of_models(run, result$pooled$model)
  write_output(run, relocate(result$pooled, measure, .after = term), file)
  result
}

pool_definitions <- function(run) {
  keys <- c("analysis", "outcome", "definition", "trial", "model", "term")
  run$definitions <- pool_one_file(run, FILES[["definitions"]], keys, "definitions_pooled.csv")$pooled
}

# Discordant construct validity (4-group neither/sig_only/fs_only/both, paired single-source models,
# and within-site sig_only - fs_only contrasts computed from each site's model_vcov_a345.csv).
pool_discordant_validity <- function(run) {
  coefs <- with_aside(run, FILES[["discordant"]])
  if (is.null(coefs) || !nrow(coefs)) skip("no site sent ", FILES[["discordant"]])
  vcov <- with_aside(run, FILES[["vcov_a345"]])
  vcov_aside <- setNames(aside(run, FILES[["vcov_a345"]]), run$sites$site)
  contrasts <- discordant_contrasts(coefs, vcov, vcov_aside)
  combined <- exposure_rows(bind_rows(coefs, contrasts))
  rows <- row_status(combined, combined$aside, run$specifications)
  result <- pool_and_record(run, rows, c("trial", "gate", "model_role", "model", "term"))
  result$pooled$measure <- ifelse(result$pooled$model_role == "contrast_sig_vs_fs",
                                  "Ratio of odds ratios",
                                  measure_of_models(run, result$pooled$model))
  write_output(run, relocate(result$pooled, measure, .after = term), "discordant_validity_pooled.csv")
  result
}

# One forest plot of all definitions of the trials for each outcome.
draw_definition_forests <- function(run) {
  if (is.null(run$definitions)) skip("the definitions were not pooled")
  outcomes <- unique(run$definitions[c("analysis", "outcome")])
  for (i in seq_len(nrow(outcomes))) {
    part <- run$definitions[run$definitions$analysis == outcomes$analysis[i] & run$definitions$outcome == outcomes$outcome[i], ]
    plot <- definition_forest(part, ratio_title(most_common(part$measure)), FIGURE_WIDTH, CONFIDENCE_LEVEL)
    write_figure(run, plot, slug(paste("forest_definitions", outcomes$analysis[i], outcomes$outcome[i])),
                 forest_height(nrow(definition_forest_rows(part))))
  }
}

# The covariates of Analysis 6: how the patient and the day before go with delivery of a trial on an eligible day. Each
# site adjusts every covariate for the others and for the hospital. A site without an estimate for one is not in its row.
# The Bayesian sensitivity is left out: it is for the outcome models.
pool_delivery_factors <- function(run) {
  rows <- bind_rows(lapply(unname(FILES[c("factors_sat", "factors_sbt")]), function(pattern) with_aside(run, pattern)))
  rows <- rows[!rows$term %in% "(Intercept)", ]
  if (!nrow(rows)) skip("no site sent a coefficient file of Analysis 6")
  rows$model <- paste0("A6_", rows$trial)
  same_model <- data.frame(unique(rows[c("site", "model")]), problem = NA_character_, note = "")      # one model in one version of the code
  rows <- row_status(rows, rows$aside, same_model)
  settings <- run$settings
  settings$bayes_tau_scale <- NA
  result <- pool_ratios(rows, c("trial", "model", "term"), settings)
  run$model_rows[[length(run$model_rows) + 1]] <- result$by_site[c("site", "model", "term", "status", "reason")]
  write_output(run, mutate(result$pooled, measure = "Odds ratio", .after = term), "delivery_factors_pooled.csv")
}

# ---- the tables of counts -------------------------------------------------------------------

# The ranges of values of Table 1 from the sites that can be used, for the medians. NULL when there are none.
table1_ranges <- function(run) {
  pattern <- FILES[["table1_ranges"]]
  read_kind(run, pattern, run$sites[is.na(aside(run, pattern)), ])
}

pool_the_table1 <- function(run) {
  table1 <- usable(run, FILES[["table1"]])
  write_output(run, pool_table1(table1, TABLE1_PERCENT_OF, TABLE1_DIGITS, table1_ranges(run)), "table1_pooled.csv")
}

pool_the_agreement <- function(run) {
  pattern <- FILES[["agreement"]]
  cells <- without_repeated_hospitals(run, pattern, usable(run, pattern), AGREEMENT_KEYS)
  cells <- hidden_hospitals_together(cells, agreement_site_rows(run, cells))
  if (!any(complete.cases(cells[CELLS]))) skip("every site hid a cell of 1 to 10 days in each definition")
  result <- pool_agreement(cells, CONFIDENCE_LEVEL, COUNT_INTERVAL, MIN_DAYS_FOR_RANGE, MIN_HOSPITALS_FOR_MODEL, MIN_HOSPITALS_FOR_BIVARIATE)
  write_output(run, result$pooled, "agreement_pooled.csv")
  write_output(run, pool_agreement_measures(cells, CONFIDENCE_LEVEL, MIN_HOSPITALS_FOR_MODEL), "agreement_measures.csv")
  columns <- c("site", "hospital_id", "n_hospitals_in_row", AGREEMENT_KEYS, "metric", "events", "total", "share", "conf.low", "conf.high", "in_range")
  write_output(run, result$hospitals[columns], "agreement_by_hospital.csv")
}

# Which hospital-years chart the trial, and so are in the agreement.
pool_the_charted_years <- function(run) {
  write_output(run, pool_documented_years(usable(run, FILES[["charted_years"]])), "flowsheet_years_pooled.csv")
}

pool_the_delivery <- function(run) {
  pattern <- FILES[["delivery"]]
  counts <- without_repeated_hospitals(run, pattern, usable(run, pattern), c("trial", "definition"))
  result <- pool_delivery(counts, CONFIDENCE_LEVEL, COUNT_INTERVAL, MIN_DAYS_FOR_RANGE, MIN_HOSPITALS_FOR_MODEL)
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

# The ranges of days of one outcome, added up. Ventilator-free days and ICU stay share one output file.
pool_the_counts <- function(run, pattern, outcome) {
  run$counts[[outcome]] <- pool_counts(usable(run, pattern), outcome)
}

# The flow diagrams of the sites, added up.
pool_the_flow <- function(run) {
  rows <- bind_rows(lapply(names(FLOW_FILES), function(diagram) {
    used <- run$sites[is.na(aside(run, FLOW_FILES[[diagram]])), ]
    bind_rows(lapply(seq_len(nrow(used)), function(i) flow_rows(used$folder[i], used$site[i], diagram)))
  }))
  if (!nrow(rows)) skip("no site sent a flow diagram that can be read")
  write_output(run, pool_flow(rows), "flow_pooled.csv")
}

# The patients of Table 1 of each site: the group Overall.
table1_patients <- function(run) {
  table1 <- read_kind(run, FILES[["table1"]])
  if (is.null(table1)) return(rep(NA_real_, nrow(run$sites)))
  overall <- table1[table1$group %in% "Overall", ]
  overall$n_group[match(run$sites$site, overall$site)]
}

# The largest number of hospitalizations in a primary or secondary model of each site.
largest_model <- function(run) {
  numbers <- run$model_numbers[run$model_numbers$model %in% c(PRIMARY_MODELS, SECONDARY_MODELS), ]
  if (is.null(numbers) || !"n_hospitalizations" %in% names(numbers)) return(rep(NA_real_, nrow(run$sites)))
  largest <- tapply(numbers$n_hospitalizations, numbers$site, function(n) if (all(is.na(n))) NA_real_ else max(n, na.rm = TRUE))
  as.numeric(largest[run$sites$site])
}

# Do the patient numbers of each site agree where they should? A report: nothing is set aside.
check_patient_numbers <- function(run) {
  flow <- vapply(seq_len(nrow(run$sites)), function(i) flow_diagram_count(run$sites$folder[i], run$sites$site[i]), numeric(1))
  numbers <- data.frame(site = run$sites$site, flow_diagram = flow, table1 = as.numeric(table1_patients(run)),
                        largest_model = largest_model(run), stringsAsFactors = FALSE)
  write_output(run, site_checks(numbers), "site_checks.csv")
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
  packages <- c("metafor", "bayesmeta", "lme4", "dplyr", "ggplot2", "patchwork")
  version <- function(package) if (requireNamespace(package, quietly = TRUE)) as.character(packageVersion(package)) else "not installed"
  paste0("  ", packages, " ", vapply(packages, version, ""))
}

# What the Bayesian sensitivity was in this run.
bayes_lines <- function(percent) {
  if (is.na(BAYES_TAU_PRIOR_SCALE)) return("  Sensitivity B, columns bayes_: not computed (BAYES_TAU_PRIOR_SCALE is NA).")
  if (!requireNamespace("bayesmeta", quietly = TRUE))
    return("  Sensitivity B, columns bayes_: EMPTY, because the package bayesmeta is not installed. No other method takes its place.")
  c(paste0("  Sensitivity B, columns bayes_: a Bayesian random-effects model (bayesmeta) with a half-normal prior with scale ", BAYES_TAU_PRIOR_SCALE),
    paste0("    on the standard deviation between the sites (log scale) and a flat prior on the mean: posterior median and central ", percent),
    "    credible interval, and the posterior median of that standard deviation (bayes_tau). It is computed, not simulated.",
    "    With fewer than 5 sites in a pooled estimate the Hartung-Knapp interval is very wide: the Bayesian columns are then the ones to read.")
}

# One line per setting, as it stands in this script.
settings_lines <- function() {
  vapply(SETTINGS, function(name) paste0("  ", name, " <- ", paste(deparse(get(name)), collapse = " ")), character(1), USE.NAMES = FALSE)
}

# One line per site: what ties its folder to its run.
site_lines <- function(run) {
  records <- bind_rows(lapply(seq_len(nrow(run$sites)), function(i) site_record(run$sites$folder[i], run$sites$site[i])))
  paste0("  ", records$site, ": code commit ", records$code_commit, "; manifest written ", records$manifest_written,
         "; md5 of the manifest ", records$manifest_md5)
}

# What the sites' runs were: sites whose code had uncommitted changes, and whether all sites ran the same commit.
# Neither sets a site aside.
run_lines <- function(disposition) {
  of <- function(item) disposition[disposition$kind == "site" & disposition$item == item, ]
  changed <- of("uncommitted_changes")
  commits <- of("code_commit")
  known <- unique(commits$reason[commits$status == "received"])
  c(paste0("Sites whose code had uncommitted changes: ", if (any(changed$reason == "true")) paste(changed$site[changed$reason == "true"], collapse = ", ") else "none",
           if (any(changed$reason == "not recorded")) paste0(" (not recorded at: ", paste(changed$site[changed$reason == "not recorded"], collapse = ", "), ")")),
    if (length(known) > 1) paste0("The sites ran ", length(known), " different commits of the code: ", paste0(commits$site, " ", commits$reason, collapse = "; "))
    else "The sites with a recorded commit ran the same commit of the code.")
}

# Per model, how many of its fitted sites were left out because their specification is not that of most sites.
specification_lines <- function(run) {
  specs <- run$specifications
  if (is.null(specs)) return("  no site sent the specifications of its models, so no model is pooled")
  fitted <- specs[specs$status %in% "fitted", ]
  left_out <- tapply(!is.na(fitted$problem), fitted$model, sum)
  of <- tapply(fitted$site, fitted$model, length)
  some <- names(left_out)[left_out > 0]
  if (!length(some)) return("  no fitted site was left out for its specification")
  paste0("  ", some, ": ", left_out[some], " of ", of[some], " fitted sites left out for the specification")
}

# The rows of the disposition table that say what was not used, as lines.
problem_lines <- function(rows) {
  if (!nrow(rows)) return("  none")
  paste0("  ", rows$site, " ", rows$item, ": ", rows$status, ". ", rows$reason)
}

# A plain statement of what this run did, with the settings it used.
write_methods <- function(run, disposition, inputs_unchanged) {
  versions <- disposition[disposition$kind == "site" & disposition$item == "definitions_version", ]
  of_sites <- disposition[disposition$kind == "site" & !disposition$item %in% "code_commit" & !disposition$status %in% "received", ]
  of_files <- disposition[disposition$kind == "file" & !disposition$status %in% c("received", "missing"), ]
  percent <- paste0(100 * CONFIDENCE_LEVEL, "%")
  lines <- c(
    "ABT-RISE coordinating center: the methods as run",
    paste("Run:", format(Sys.time(), "%Y-%m-%d %H:%M")),
    paste("Input folder:", normalizePath(run$input)),
    paste("Commit of this checkout:", checkout_commit()),
    paste("Sites with a folder:", nrow(run$sites), "-", paste(run$sites$site, collapse = ", ")),
    site_lines(run),
    paste0("Definitions version of each site: ", paste0(versions$site, " ", versions$reason, " (", versions$status, ")", collapse = "; ")),
    run_lines(disposition),
    paste("The input files", if (inputs_unchanged) "did not change" else "CHANGED", "during the run."),
    "",
    "WHAT THE SCRIPT READS",
    "Aggregate files of each site only: counts, means and model estimates. It needs no patient data.",
    "A file with a column that identifies a patient or holds a date and time, and a file of raw data, is refused and not read.",
    "A file is used only when its checksum is the one in the site's manifest, or when its md5 is in ACCEPTED_CHECKSUMS.",
    "Each site's file is read and checked on its own: a file that cannot be used is named below, and the other sites are pooled.",
    "The script does not check a site's small counts. That review is the site's, before it shares its folder.",
    "It takes the sites to hold different hospitals and patients. It can only see when two sites sent the same files.",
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
    "  Sensitivity A, columns common_: the common-effect (inverse-variance) estimate.",
    bayes_lines(percent),
    "  Sensitivity C, outcome_models_leave_one_out.csv: each primary model without each of its sites in turn, from three sites on.",
    "  Sensitivity D, columns all_sites_: the same pooled estimate over all sites with the model family and the outcome definition of",
    "    most sites, whatever their covariates. The main estimate leaves out a site with other covariates.",
    paste0("  One site with an estimate: that site's estimate, marked as not pooled, with ",
           if (isTRUE(all.equal(CONFIDENCE_LEVEL, 0.95))) "its own 95% limits." else paste0("normal ", percent, " limits from its standard error.")),
    "  A model that a site could not fit is left out and listed in disposition.csv. It is never counted as zero.",
    "  Beside each estimate: the patients or days, the hospitalizations and the events of its sites, added up (empty when a site hid one).",
    "  A site is pooled only when its model family and outcome definition are those of more than half of the fitted sites.",
    paste0("  The covariates that the site asked for, and its reference levels, must be those of most sites as well: ", REQUIRE_SAME_COVARIATES, "."),
    "  A covariate that a site dropped because fewer than 10 of its patients have it, or because it has one value only, makes no",
    "  difference: the column `reason` of disposition.csv names it. A covariate dropped for another reason is another specification.",
    "  Without a majority nothing is the reference, and no site of that model is pooled.",
    specification_lines(run),
    paste0("  Expected definitions version: ", expected_version_in_words(), "."),
    paste0("  Sites with another definitions version, or with none, pooled: ", POOL_OTHER_VERSIONS, "."),
    "",
    "TABLE 1",
    "Counts are added up. The pooled mean is the mean of the site means, weighted by the number of patients with a value.",
    "The pooled SD combines the spread within the sites and the spread of the site means:",
    "  SD^2 = [ sum (n_i - 1) * SD_i^2 + sum n_i * (mean_i - mean)^2 ] / (N - 1)",
    paste0("Percent of a category: of ", if (TABLE1_PERCENT_OF == "known values") "the patients with a known value" else "all patients of the group",
           ", over every site that reports the variable."),
    "A level that a site hid has a range: at least 1, and at most what is left of the group when the shown levels, the patients",
    "without a value and the other hidden levels are taken off. The pooled count and percent are then ranges (n_low, n_high).",
    "Medians and quartiles of the sites are not pooled. They come from the ranges of values that the sites send: for a measured",
    "value the count of each range is spread evenly over its width and the quartile is read off the added-up distribution; for a",
    "whole number it is as for the days below. _low and _high give the lowest and highest possible value of each quartile.",
    "",
    "AGREEMENT OF THE SIGNATURE WITH THE FLOWSHEET, AND DELIVERY OF THE TRIALS",
    "The flowsheet is an imperfect reference standard: positive, negative and overall percent agreement are reported.",
    "The cells of the 2x2 tables of the hospitals are added up, and each metric and kappa is computed from the sums.",
    "  The hospitals of a site with a hidden cell are one row together: the row of the site less the hospitals that are shown. They",
    "  count as one hospital in the models and in the spread of the hospitals. The column n_hospitals_together says how many there are.",
    paste0("  agreement_measures.csv: every measure from the sums, with a ", percent, " jackknife interval from ", MIN_HOSPITALS_FOR_MODEL, " hospitals on:"),
    "  estimate +/- t(hospitals - 1) * standard error, each hospital left out in turn. In made-up studies of 5 to 30 very unequal",
    "  hospitals it covered the true value 91% to 94% of the time.",
    "Delivery is the share of eligible days with a trial; the overall share is all days with a trial over all eligible days.",
    "Otherwise a hospital with a hidden count is in no sum and in no model: the column n_hospitals_left_out says how many.",
    "The hospital rows of Analysis 2 are compared with the site row for the definitions without a hidden cell.",
    paste0("Between hospitals: a binomial mixed model on the counts, with a random intercept for each hospital (lme4::glmer), from ",
           MIN_HOSPITALS_FOR_MODEL, " hospitals on."),
    "  It gives the share at a hospital with an average effect, the variance between the hospitals on the logit scale, the median",
    "  odds ratio and the intraclass correlation on the latent scale.",
    paste0("  Main ", percent, " interval of the share (conf.low, conf.high): logit +/- t(hospitals - 1) * Wald standard error * sqrt(hospitals / (hospitals - 1))."),
    "  Sensitivity (profile.low, profile.high): the profile likelihood interval. It does not allow for estimating the variance between",
    "  hospitals, so it is too narrow with few hospitals: in made-up studies of 5 to 20 hospitals it covered the true share 89% to 95%",
    "  of the time, and the main interval 93% to 97%.",
    "  The limits of the variance between hospitals, the median odds ratio and the intraclass correlation come from the profile",
    "  likelihood interval of the standard deviation between hospitals. With fewer than 10 hospitals they are somewhat too narrow.",
    "  The model takes the days of one patient as independent, which raises these three slightly.",
    paste0("  When the model is not fitted (fewer than ", MIN_HOSPITALS_FOR_MODEL, " hospitals, no variation, no convergence): the summed counts with a ",
           COUNT_INTERVAL, " interval."),
    "  That interval takes the days as independent and is too narrow. The row then describes all days, not a hospital with an average effect.",
    "  The column `method` of agreement_pooled.csv and delivery_pooled.csv says which was used in each row.",
    paste0("Agreement, sensitivity: positive and negative percent agreement in one model with two hospital effects and their correlation (columns"),
    paste0("  bivariate_), with Wald limits on the logit scale, when at least ", MIN_HOSPITALS_FOR_BIVARIATE, " hospitals have days of both kinds."),
    paste0("Interval of each hospital in the figure: ", COUNT_INTERVAL, ". It takes the days as independent."),
    paste0("Range, quartiles and median of the hospitals: hospitals with at least ", MIN_DAYS_FOR_RANGE, " days in the denominator."),
    "",
    "FACTORS OF DELIVERY",
    "The covariates of each site's model of Analysis 6 (eligible days, a random intercept for the hospital), pooled like the model",
    "estimates above, without the Bayesian sensitivity. Each odds ratio is for one unit of the covariate, adjusted for the others.",
    "The site models take the days of one patient as independent, so the intervals are somewhat too narrow.",
    "",
    "VENTILATOR-FREE DAYS AND ICU STAY",
    "Each site sends how many patients have a number of days in each range, and merges neighbouring days until a range holds at",
    "least 11 patients. The ranges of the sites are added up. Each quartile is computed twice, with every patient at the start of",
    "his range and at its end (R quantile type 7): the true quartile lies between the two (_low, _high), and is given when they agree.",
    "A quartile in an open last range is given as \">\" and the day before the range starts.",
    "A group of a site with fewer than 11 patients has no count: it is left out, and the column `note` names the site.",
    "",
    "FIGURES",
    paste0("Width ", FIGURE_WIDTH, " inches; font ", figure_font(), "; vector PDF and a PNG copy at 600 dpi."),
    paste0("PDF device: ", figure_devices()$pdf, ". PNG device: ", figure_devices()$png, ". Each was chosen by trying it on this computer."),
    "",
    "SETTINGS",
    settings_lines(),
    "",
    "SOFTWARE",
    paste0("  ", R.version.string),
    package_versions(),
    "",
    paste0("MADE (", length(run$made), " files)"),
    paste0("  ", run$made),
    "",
    paste0("SKIPPED (", length(run$skipped), "), of which ", length(run$errors), " for an error"),
    if (length(run$skipped)) paste0("  ", run$skipped) else "  nothing",
    "",
    paste0("SITES AND FOLDERS NOT USED, OR USED IN PART (", nrow(of_sites), ")"),
    problem_lines(of_sites),
    "",
    paste0("FILES REFUSED, SET ASIDE, NOT VERIFIED OR ACCEPTED BY CHECKSUM (", nrow(of_files), ")"),
    problem_lines(of_files))
  writeLines(lines, file.path(run$output, "methods_as_run.txt"))
}

# ---- everything, in order -------------------------------------------------------------------

main <- function(input, output) {
  check_output(input, output)
  sites <- site_folders(input, EXPECTED_FILES)
  run <- new_run(input, sites, output)
  run$checked <- bind_rows(check_sites(sites, EXPECTED_FILES, expected_version(), EXPECTED_SITES, ACCEPTED_CHECKSUMS),
                           folder_rows(other_folders(input, EXPECTED_FILES)))
  before <- input_checksums(sites)
  create_output(output)
  cat("Sites:", paste(sites$site, collapse = ", "), "\n")

  product(run, "hospital rows add up to the site rows", function() check_agreement_sums(run))
  product(run, "specifications of the models", function() run$specifications <- read_specifications(run))

  product(run, "outcome models", function() pool_outcome_models(run))
  product(run, "primary models without each site in turn", function() leave_sites_out(run))
  product(run, "forest plots of the primary models", function() draw_site_forests(run))
  product(run, "definitions of the trials", function() pool_definitions(run))
  product(run, "forest plots of the definitions", function() draw_definition_forests(run))
  product(run, "known-effect test", function() pool_one_file(run, FILES[["known_effect"]], c("trial", "view", "question", "model", "term"), "known_effect_pooled.csv"))
  product(run, "discordant construct validity", function() pool_discordant_validity(run))
  product(run, "landmark models", function() pool_one_file(run, FILES[["landmark"]], c("model", "term"), "landmark_pooled.csv"))

  product(run, "factors of delivery", function() pool_delivery_factors(run))

  product(run, "flow diagrams", function() pool_the_flow(run))
  product(run, "Table 1", function() pool_the_table1(run))
  product(run, "agreement", function() pool_the_agreement(run))
  product(run, "hospital-years that chart the trial", function() pool_the_charted_years(run))
  product(run, "delivery", function() pool_the_delivery(run))
  product(run, "figure of delivery by hospital", function() draw_delivery(run))
  product(run, "ventilator-free days", function() pool_the_counts(run, FILES[["vfd_counts"]], "VFD_28"))
  product(run, "ICU stay", function() pool_the_counts(run, FILES[["los_counts"]], "ICU_LOS"))
  product(run, "checks of the patient numbers of each site", function() check_patient_numbers(run))
  if (length(run$counts)) write_output(run, bind_rows(run$counts), "vfd_los_pooled.csv")

  disposition <- write_disposition(run)
  inputs_unchanged <- identical(before, input_checksums(sites))
  write_methods(run, disposition, inputs_unchanged)

  cat("\nMade", length(run$made), "files in", output, "\n")
  if (length(run$skipped)) cat("Skipped:\n", paste0("  ", run$skipped, "\n"), sep = "")
  refused <- disposition[disposition$status %in% "refused", ]
  if (nrow(refused)) cat("REFUSED, not read (a column identifies a patient or holds a date and time, or the file is raw data):\n",
                         paste0("  ", refused$site, " ", refused$item, "\n"), sep = "")
  if (!inputs_unchanged) stop("The input files changed during the run. Run it again.")
  invisible(run)
}

# Run only when this file is the script itself, not when a test sources it.
if (sys.nframe() == 0) {
  arguments <- commandArgs(trailingOnly = TRUE)
  if (length(arguments) != 2) stop("Usage: Rscript code/coordinating/combine_sites.R <folder with one sub-folder per site> <output folder>")
  run <- main(arguments[1], arguments[2])
  quit(save = "no", status = exit_status(run))
}
