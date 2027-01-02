# =============================================================================
# ABT-RISE: the second round of the comparison of hospitals (D-97)
#
# WHEN: after the first run (run_all.sh), when the coordinating center has sent the file global_coefficients.csv.
#       It uses File 1 and File 2 of the first run, which stay in output/intermediate_phi/. Do not run the first run again in between.
# RUN:  Rscript --vanilla code/ABTRISE_second_round.R <path of global_coefficients.csv>
#       uv run python code/08_share_second_round.py
# GIVES output/final_no_phi_second_round/, with one small table: for each hospital and trial the eligible days, the trials, and
#       the rate expected with the coefficients of all sites. Small counts are hidden as in the first run (D-93).
# WHY:  code/helper/second_round.R. It follows the proning study of the CLIF consortium.
# =============================================================================
arguments <- commandArgs(trailingOnly = TRUE)
if (length(arguments) != 1 || !file.exists(arguments[1])) stop("Usage: Rscript --vanilla code/ABTRISE_second_round.R <path of global_coefficients.csv>")

suppressPackageStartupMessages(library(here))
source(here::here("code", "ABTRISE_config.R"))
results_dir <- here::here("output", "intermediate_phi", "second_round")
unlink(results_dir, recursive = TRUE)                        # nothing of an earlier second round stays
metadata_file <- file.path(out_dir, paste0("export_metadata_", site_id, ".json"))
if (!file.exists(metadata_file)) stop("The results of the first run are not in ", out_dir)
out_dir <- tempfile("abtrise_setup_")                        # the setup script writes its tables here, not over the first run
source(here::here("code", "ABTRISE_01_setup_c.R"))

coefficients <- read.csv(arguments[1], stringsAsFactors = FALSE)
absent <- setdiff(c("trial", "term", "log_estimate", "definitions_version"), names(coefficients))
if (length(absent)) stop("The coefficient file has no column: ", paste(absent, collapse = ", "))
if (!all(coefficients$definitions_version == SPEC_VERSION))
  stop("The coefficient file is for definitions version ", paste(unique(coefficients$definitions_version), collapse = ", "), ", and this code has ", SPEC_VERSION)

# The same eligible days and the same imputed copies as Analysis 6 of the first run: the seeds are fixed.
copies <- impute_covariates(df_hosp, filter(df_pp, SAT_eligible == 1 | SBT_eligible == 1))$days
expected <- bind_rows(lapply(unique(coefficients$trial), function(trial) expected_by_hospital(copies, df_pp, coefficients, trial, covariates_a6)))
expected$coefficients_md5 <- if (nrow(expected)) rep(unname(tools::md5sum(arguments[1])), nrow(expected)) else character(0)

dir.create(results_dir, recursive = TRUE, showWarnings = FALSE)
write_csv(expected, file.path(results_dir, prefix_file("A6_expected_by_hospital.csv")))
invisible(file.copy(metadata_file, results_dir))
jsonlite::write_json(list(ABTRISE_second_round.R = "success"), file.path(results_dir, "run_status.json"), auto_unbox = TRUE)
unlink(out_dir, recursive = TRUE)
cat("\nSecond round done:", nrow(expected), "rows, one per hospital and trial. Now run: uv run python code/08_share_second_round.py\n")
