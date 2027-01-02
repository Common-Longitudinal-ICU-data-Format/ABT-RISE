# The comparison of the hospitals of all sites in two rounds (D-97). A draft for the statistician's review.
# The coordinating center runs it. The method and its source: second_round_model.R.
#
# 1. After the first run of all sites: one set of coefficients from those of the sites. Send the file to every site.
#    Rscript code/coordinating/second_round.R coefficients <folder with one sub-folder per site> <new folder>
# 2. After the second round of all sites: the comparison of the hospitals.
#    Rscript code/coordinating/second_round.R hospitals <folder with one sub-folder per site> <new folder>
#
# The folders of the sites are checked as in combine_sites.R: version, checksums, complete run, no identifier.

# The folder of this script, before combine_sites.R is read.
here <- function() {
  for (frame in rev(sys.frames())) if (!is.null(frame$ofile)) return(dirname(frame$ofile))
  file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
  if (length(file)) dirname(gsub("~+~", " ", file[1], fixed = TRUE)) else file.path("code", "coordinating")
}
source(file.path(here(), "combine_sites.R"))
source(file.path(COORDINATING, "second_round_model.R"))

COEFFICIENT_FILES <- c(SAT = "A6_benchmark_outcomes/models/{site}_A6_SAT_glmm_coefs.csv", SBT = "A6_benchmark_outcomes/models/{site}_A6_SBT_glmm_coefs.csv")
COVARIANCE_FILE <- "diagnostics/{site}_model_vcov_a6.csv"
EXPECTED_FILE <- "{site}_A6_expected_by_hospital.csv"

# The rows of one kind of file from the sites that can be used. The others are named.
usable_rows <- function(sites, pattern, checked) {
  why <- set_aside(sites$site, pattern, checked, POOL_OTHER_VERSIONS)
  for (i in which(!is.na(why))) cat("  Not used:", sites$site[i], pattern, "-", why[i], "\n")
  read <- read_sites(sites[is.na(why), ], pattern)
  for (i in seq_len(nrow(read$problems))) cat("  Not used:", read$problems$site[i], pattern, "-", read$problems$reason[i], "\n")
  read$table
}

# The coefficients of one trial at one site with their covariance matrix. NULL when the site has no complete model: a
# coefficient without a finite estimate cannot be weighted.
model_of_site <- function(coefficients, covariances, trial) {
  rows <- covariances[covariances$model == paste0("A6_", trial), ]
  known <- coefficients[!is.na(coefficients$log_estimate) & !is.na(coefficients$std.error), ]
  if (!nrow(known) || nrow(known) < nrow(coefficients)) return(NULL)
  matrix <- matrix(NA_real_, nrow(known), nrow(known), dimnames = list(known$term, known$term))
  rows <- rows[rows$term_1 %in% known$term & rows$term_2 %in% known$term, ]
  matrix[cbind(rows$term_1, rows$term_2)] <- rows$covariance
  matrix[cbind(rows$term_2, rows$term_1)] <- rows$covariance
  if (anyNA(matrix)) return(NULL)
  list(estimate = setNames(known$log_estimate, known$term), covariance = matrix)
}

make_coefficients <- function(input, output) {
  check_output(input, output)
  files <- c(unname(COEFFICIENT_FILES), COVARIANCE_FILE)
  sites <- site_folders(input, files)
  checked <- check_sites(sites, files, expected_version(), EXPECTED_SITES, ACCEPTED_CHECKSUMS)
  covariances <- usable_rows(sites, COVARIANCE_FILE, checked)
  pooled <- lapply(names(COEFFICIENT_FILES), function(trial) {
    coefficients <- usable_rows(sites, COEFFICIENT_FILES[[trial]], checked)
    models <- lapply(setNames(nm = intersect(coefficients$site, covariances$site)), function(site)
      model_of_site(coefficients[coefficients$site == site, ], covariances[covariances$site == site, ], trial))
    without <- names(models)[vapply(models, is.null, TRUE)]
    if (length(without)) cat("  No complete", trial, "model, not pooled:", paste(without, collapse = ", "), "\n")
    models <- models[!vapply(models, is.null, TRUE)]
    if (!length(models)) { cat("  No site has a complete", trial, "model\n"); return(NULL) }
    estimated <- pool_coefficients(models)
    estimate <- every_term(estimated)
    nobody <- setdiff(A6_TERMS, names(estimated))
    if (length(nobody)) cat("  No site could estimate, so 0 for the", trial, ":", paste(nobody, collapse = ", "), "\n")
    data.frame(trial = trial, term = names(estimate), log_estimate = unname(estimate), estimated = names(estimate) %in% names(estimated), n_sites = length(models), sites = paste(names(models), collapse = "; "),
               definitions_version = expected_version())
  })
  pooled <- bind_rows(pooled)
  if (!nrow(pooled)) stop("No coefficients could be pooled")
  dir.create(output, recursive = TRUE, showWarnings = FALSE)
  write.csv(pooled, file.path(output, "global_coefficients.csv"), row.names = FALSE)
  write.csv(checked, file.path(output, "disposition.csv"), row.names = FALSE, na = "")
  cat("Send this file to every site:", file.path(output, "global_coefficients.csv"), "\n")
  invisible(pooled)
}

compare_all_hospitals <- function(input, output) {
  check_output(input, output)
  sites <- site_folders(input, EXPECTED_FILE)
  checked <- check_sites(sites, EXPECTED_FILE, expected_version(), EXPECTED_SITES, ACCEPTED_CHECKSUMS)
  rows <- usable_rows(sites, EXPECTED_FILE, checked)
  if (is.null(rows)) stop("No site sent ", EXPECTED_FILE)
  if (length(unique(rows$coefficients_md5)) != 1)
    stop("The sites used different coefficient files: ", paste(unique(paste(rows$site, rows$coefficients_md5)), collapse = "; "))
  results <- lapply(setNames(nm = unique(rows$trial)), function(trial) compare_hospitals(rows[rows$trial == trial, ], CONFIDENCE_LEVEL, MIN_HOSPITALS_FOR_MODEL))
  summary <- bind_rows(lapply(results, `[[`, "summary"), .id = "trial")
  hospitals <- bind_rows(lapply(results, `[[`, "hospitals"), .id = "trial")
  create_output(output)
  write.csv(summary, file.path(output, "hospital_variation_adjusted.csv"), row.names = FALSE, na = "")
  write.csv(hospitals, file.path(output, "hospitals_adjusted.csv"), row.names = FALSE, na = "")
  write.csv(checked, file.path(output, "disposition.csv"), row.names = FALSE, na = "")
  if (nrow(hospitals)) save_figure(delivery_plot(hospitals, summary[!is.na(summary$share_pooled), ]), file.path(output, "figures", "hospitals_adjusted"), width = FIGURE_WIDTH, height = 3.2)
  cat("Hospitals compared:", paste(summary$trial, summary$n_hospitals, collapse = ", "), "\n")
  invisible(results)
}

if (sys.nframe() == 0) {
  arguments <- commandArgs(trailingOnly = TRUE)
  step <- list(coefficients = make_coefficients, hospitals = compare_all_hospitals)[[if (length(arguments)) arguments[1] else ""]]
  if (length(arguments) != 3 || is.null(step)) stop("Usage: Rscript code/coordinating/second_round.R coefficients|hospitals <folder with one sub-folder per site> <new folder>")
  step(arguments[2], arguments[3])
}
