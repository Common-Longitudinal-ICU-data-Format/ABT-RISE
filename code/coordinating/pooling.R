# Coordinating center: read, check and pool what the sites share.
#
# Each site runs the pipeline on its own data and shares one folder of aggregate files, output_to_share/.
# The functions here read those folders, compare the sites with each other, and pool. Each function does one
# thing and gives a table back. None needs patient data, and a file that looks like patient data is refused.
# None checks a site's small counts: that is the review a site makes before it shares its folder.
#
# The script that calls them is code/coordinating/combine_sites.R. It holds every statistical setting.
# tests/test_coordinating.R checks this file on made-up tables. code/coordinating/README.md has the references.
#
# Several functions follow the pooling code of other projects of the CLIF consortium
# (github.com/Common-Longitudinal-ICU-data-Format). Each of them names the file it follows.
#
# The caller attaches dplyr. Pooling model estimates needs the package metafor, which is not in renv.lock
# because the sites do not need it. Without metafor no estimate is pooled: no other method takes its place.
# The model of the hospitals needs lme4, which the sites have.

# ---- 1. reading -----------------------------------------------------------------------------

# Columns that stay text. A hospital "007" is not the number 7, and a commit "1234e56" is not a number.
TEXT_COLUMNS <- c("site", "hospital_id", "level", "group", "variable", "definition", "sensitivity_label", "idx_var",
                  "check", "view", "code_commit", "md5", "definitions_version", "spec_version", "file", "written")

# Columns that no shared file may have: they identify a patient or a stay. A column that ends in _dttm is a
# clinical date and time, and is refused as well. hospital_id names a hospital and is allowed.
FORBIDDEN_COLUMNS <- c("patient_id", "hospitalization_id", "encounter_id", "encounter_block", "person_id", "mrn")

# The columns of a table that look like an identifier of a patient or like a date and time.
# Adapted from CLIF-culture-practices/utils/pooling.R of the CLIF consortium (pooling_forbidden).
private_columns <- function(columns) {
  columns[tolower(columns) %in% FORBIDDEN_COLUMNS | grepl("_dttm$", columns, ignore.case = TRUE)]
}

# The column names of a CSV file, without reading its rows. A file that cannot be read has none.
csv_columns <- function(path) {
  tryCatch(names(read.csv(path, nrows = 0, check.names = FALSE)), error = function(e) character(0))
}

# A site's folder holds the shared files itself, or one folder output_to_share with them.
shared_folder <- function(folder) {
  inner <- file.path(folder, "output_to_share")
  if (dir.exists(inner)) inner else folder
}

# The name a site gave itself. R files start with it and Python files end with it.
site_name <- function(folder, folder_name) {
  manifest <- list.files(folder, pattern = "_shared_files_manifest[.]csv$")
  if (length(manifest) == 1) return(sub("_shared_files_manifest[.]csv$", "", manifest))
  metadata <- list.files(folder, pattern = "^export_metadata_.*[.]json$")
  if (length(metadata) == 1) return(sub("^export_metadata_(.*)[.]json$", "\\1", metadata))
  folder_name
}

# One row per site: its name and the folder with its shared files.
site_folders <- function(input) {
  subfolders <- list.dirs(input, recursive = FALSE)
  if (!length(subfolders)) stop("No site folder in ", input)
  folders <- vapply(subfolders, shared_folder, character(1), USE.NAMES = FALSE)
  names <- vapply(seq_along(folders), function(i) site_name(folders[i], basename(subfolders[i])), character(1))
  repeated <- unique(names[duplicated(names)])
  if (length(repeated)) stop("Site given twice: ", paste(repeated, collapse = ", "))
  sites <- data.frame(site = names, folder = folders, stringsAsFactors = FALSE)
  sites[order(sites$site), ]
}

# Where one kind of file is at one site. "{site}" in the pattern stands for the site's name.
# The name must match exactly: a file with a similar name is another file.
site_file <- function(folder, site, pattern) file.path(folder, gsub("{site}", site, pattern, fixed = TRUE))

# Every column that holds numbers or TRUE and FALSE becomes one. The text columns stay as they are.
as_numbers <- function(table) {
  for (column in setdiff(names(table), TEXT_COLUMNS)) table[[column]] <- type.convert(table[[column]], as.is = TRUE)
  table
}

# One kind of file from every site, in one table with a `site` column. A site without the file adds no rows,
# and neither does a file with a forbidden column. NULL when no site has rows.
# The files are read as text first, so that the tables of the sites always fit together.
read_all_sites <- function(sites, pattern) {
  tables <- list()
  for (i in seq_len(nrow(sites))) {
    path <- site_file(sites$folder[i], sites$site[i], pattern)
    if (!file.exists(path) || length(private_columns(csv_columns(path)))) next
    table <- read.csv(path, colClasses = "character", na.strings = c("NA", ""), check.names = FALSE, encoding = "UTF-8")
    if (!nrow(table)) next
    table$site <- sites$site[i]
    tables[[length(tables) + 1]] <- table
  }
  if (!length(tables)) return(NULL)
  as_numbers(relocate(bind_rows(tables), site))
}

# ---- 2. checking the sites against each other -----------------------------------------------

# The value most sites have. With a tie it is the first in alphabetical order, whatever the order of the folders.
most_common <- function(values) {
  counts <- table(values)
  if (!length(counts)) return(NA_character_)
  names(counts)[which.max(counts)]
}

# One text field of export_metadata_<site>.json, read without a JSON package.
metadata_field <- function(folder, site, field) {
  path <- file.path(folder, paste0("export_metadata_", site, ".json"))
  if (!file.exists(path)) return(NA_character_)
  text <- paste(readLines(path, warn = FALSE), collapse = " ")
  found <- regmatches(text, regexec(sprintf('"%s": *"([^"]*)"', field), text))[[1]]
  if (length(found) == 2) found[2] else NA_character_
}

# The manifest of one site: the list of the files its run wrote. NULL when the site sent none.
read_manifest <- function(folder, site) {
  read_all_sites(data.frame(site = site, folder = folder), "{site}_shared_files_manifest.csv")
}

# The definitions version of one site: from its manifest, or else from its metadata file.
site_version <- function(folder, site) {
  manifest <- read_manifest(folder, site)
  listed <- unique(na.omit(manifest$definitions_version))
  if (length(listed)) return(listed[1])
  metadata_field(folder, site, "definitions_version")
}

# Why a file has its status, in words.
file_reason <- function(status, has_manifest, listed, private) {
  reason <- rep("", length(status))
  reason[status == "missing" & listed] <- "listed in the manifest, not in the folder"
  reason[status == "missing" & !listed] <- "not in the folder"
  reason[status == "checksum differs"] <- "not the file that the site's run wrote: its checksum is not the one in the manifest"
  reason[status == "received" & !listed] <- "not listed in the manifest: checksum not checked"
  if (!has_manifest) reason[status == "received"] <- "no manifest: checksum not checked"
  refused <- status == "refused"
  reason[refused] <- paste("not read. It has a column that identifies a patient or holds a date and time:", private[refused])
  reason
}

# The files of one site: each expected file, and any other file that is missing, changed or refused.
#   received          in the folder, with the checksum of the manifest
#   missing           not in the folder
#   checksum differs  in the folder, and not the file that the site's run wrote
#   refused           a CSV file with a forbidden column (private_columns()). It is never read
# The checksums follow the manifest checks of CLIF-culture-practices/utils/pooling.R of the CLIF consortium.
check_files <- function(folder, site, expected_files) {
  manifest <- read_manifest(folder, site)
  in_manifest <- if (is.null(manifest)) character(0) else manifest$file
  in_folder <- list.files(folder, recursive = TRUE)
  expected <- gsub("{site}", site, expected_files, fixed = TRUE)
  files <- union(expected, union(in_manifest, in_folder))
  here <- files %in% in_folder
  md5_now <- rep(NA_character_, length(files))
  md5_now[here] <- unname(tools::md5sum(file.path(folder, files[here])))
  md5_listed <- if (is.null(manifest)) md5_now else manifest$md5[match(files, in_manifest)]
  changed <- here & !is.na(md5_listed) & tolower(md5_listed) != tolower(md5_now)
  is_csv <- here & grepl("[.]csv$", files, ignore.case = TRUE)
  private <- rep("", length(files))
  private[is_csv] <- vapply(file.path(folder, files[is_csv]), function(path) paste(private_columns(csv_columns(path)), collapse = ", "), "")

  status <- ifelse(!here, "missing", ifelse(private != "", "refused", ifelse(changed, "checksum differs", "received")))
  item <- files
  item[match(expected, files)] <- expected_files         # the same name at every site
  rows <- data.frame(site = site, kind = "file", item = item, status = status,
                     reason = file_reason(status, !is.null(manifest), files %in% in_manifest, private), stringsAsFactors = FALSE)
  rows[files %in% expected | status != "received", ]
}

# The site itself: does it have a manifest, and is its definitions version the expected one?
# A site with another version applies other rules, so its results answer another question.
# CLIF-HROHCA/code/post_processing/pool_aim2.R of the CLIF consortium stops when the versions of the sites
# differ. Here the site with the other version is set aside and named, and the other sites are pooled.
check_site <- function(folder, site, version, expected_version) {
  has_manifest <- !is.null(read_manifest(folder, site))
  commit <- metadata_field(folder, site, "git_commit")
  same <- !is.na(version) & version == expected_version
  data.frame(site = site, kind = "site", item = c("manifest", "definitions_version", "code_commit"),
             status = c(if (has_manifest) "received" else "missing",
                        if (is.na(version)) "missing" else if (same) "received" else "version differs",
                        if (is.na(commit)) "missing" else "received"),
             reason = c(if (has_manifest) "" else "no <site>_shared_files_manifest.csv in the folder",
                        if (is.na(version)) "no definitions version in the manifest or the metadata"
                        else if (same) version else paste0(version, "; expected ", expected_version),
                        if (is.na(commit)) "no commit in export_metadata: the site ran without git" else commit),
             stringsAsFactors = FALSE)
}

# Every site by every expected file, with its status and the reason: the first part of the disposition table.
#   expected_version  NULL takes the version that most sites have
#   expected_sites    the sites of the study. One without a folder gets a row: a missing folder is not a site without results
check_sites <- function(sites, expected_files, expected_version = NULL, expected_sites = NULL) {
  versions <- vapply(seq_len(nrow(sites)), function(i) site_version(sites$folder[i], sites$site[i]), character(1))
  if (is.null(expected_version)) expected_version <- most_common(versions)
  rows <- list()
  for (i in seq_len(nrow(sites))) {
    rows[[length(rows) + 1]] <- check_site(sites$folder[i], sites$site[i], versions[i], expected_version)
    rows[[length(rows) + 1]] <- check_files(sites$folder[i], sites$site[i], expected_files)
  }
  absent <- setdiff(expected_sites, sites$site)
  if (length(absent)) rows[[length(rows) + 1]] <- data.frame(site = absent, kind = "site", item = "folder", status = "missing",
                                                            reason = "no folder received from this site", stringsAsFactors = FALSE)
  bind_rows(rows)
}

# The sites whose hospital rows do not add up to their site row, with what differs. No row when all add up.
#   by_hospital  one row per site, hospital and key, with the columns to add up
#   by_site      one row per site and key, with the same columns
# A site with only one of the two files is not compared.
# Adapted from 021_vasoactive-epi/code_for_pooled_data/00_pool_load.R of the CLIF consortium (hospital rows sum to the site total).
hospital_sum_problems <- function(by_hospital, by_site, keys, columns) {
  added <- by_hospital %>%
    group_by(across(all_of(c("site", keys)))) %>%
    summarise(across(all_of(columns), sum), .groups = "drop")
  both <- merge(as.data.frame(added), by_site[c("site", keys, columns)], by = c("site", keys), suffixes = c("_hospitals", "_site"))
  differs <- rowSums(both[paste0(columns, "_hospitals")] != both[paste0(columns, "_site")], na.rm = TRUE) > 0
  problems <- both[differs, ]
  if (!nrow(problems)) return(data.frame(site = character(0), reason = character(0)))
  problems$where <- do.call(paste, problems[keys])
  problems %>%
    group_by(site) %>%
    summarise(reason = paste0("the hospital rows do not add up to the site row for: ", paste(where, collapse = "; ")), .groups = "drop") %>%
    as.data.frame()
}

# Gives one file a new status at the sites named, in the table of check_sites(). A file that was already
# missing or refused keeps that status.
mark_file <- function(checked, item, sites, status, reason) {
  rows <- which(checked$kind == "file" & checked$item == item & checked$site %in% sites & checked$status == "received")
  checked$status[rows] <- status
  checked$reason[rows] <- reason[match(checked$site[rows], sites)]
  checked
}

# Why the rows of one kind of file are set aside at each site: the site has another definitions version, or the
# file was refused, was changed, or does not add up. NA for a site whose rows can be used.
set_aside <- function(sites, pattern, checked, use_other_versions = FALSE, use_changed_files = FALSE) {
  status_of <- function(kind, item) {
    rows <- checked[checked$kind == kind & checked$item == item, ]
    rows$status[match(sites, rows$site)]
  }
  blocking <- c("refused", "does not add up", if (!use_changed_files) "checksum differs")
  file_status <- status_of("file", pattern)
  why <- ifelse(file_status %in% blocking, file_status, NA_character_)
  if (!use_other_versions) why[status_of("site", "definitions_version") %in% "version differs"] <- "version differs"
  why
}

# ---- 3. the models of the sites: which rows can be pooled -----------------------------------

# For each model, the model family and the covariates that most sites have, and the sites that differ.
# `problem` says why a site's model is left out. `note` says what differs when it is pooled anyway.
# Estimates of different families (an odds ratio and a hazard ratio) never share one pool.
compare_specifications <- function(specs, require_same_covariates = TRUE) {
  specs$covariate_set <- paste(specs$covariates_used, specs$reference_levels, sep = " | ")
  specs$problem <- NA_character_
  specs$note <- ""
  for (model in unique(specs$model)) {
    rows <- which(specs$model == model & specs$status %in% "fitted")
    if (!length(rows)) next
    family <- most_common(specs$family[rows])
    same_family <- rows[specs$family[rows] %in% family]
    covariates <- most_common(specs$covariate_set[same_family])
    other_family <- setdiff(rows, same_family)
    other_covariates <- same_family[specs$covariate_set[same_family] != covariates]
    specs$problem[other_family] <- paste0("model family is ", specs$family[other_family], "; most sites have ", family)
    differs <- "covariates or reference levels are not those of most sites"
    if (require_same_covariates) specs$problem[other_covariates] <- differs else specs$note[other_covariates] <- differs
  }
  specs[c("site", "model", "family", "problem", "note")]
}

# The name of the ratio that a model family estimates.
measure_of <- function(family) {
  measure <- rep("Ratio", length(family))
  measure[grepl("binomial \\(logit\\)", family)] <- "Odds ratio"
  measure[grepl("Cox", family)] <- "Hazard ratio"
  measure[grepl("Fine-Gray", family)] <- "Subdistribution hazard ratio"
  measure[grepl("negative binomial|Poisson", family)] <- "Rate ratio"
  measure
}

# The SAT and SBT rows of a coefficient table: the exposures. The other rows are covariates.
exposure_rows <- function(coefficients) coefficients[grepl("^S[AB]T_", coefficients$term), ]

# Gives each coefficient row a status and a reason. Only rows with the status "received" are pooled.
#   aside           why the whole row is set aside (set_aside()), or NA
#   specifications  compare_specifications(). A model without a row there cannot be compared, so it is left out
# A row without an estimate is "not fitted": it is never pooled and never counted as zero.
row_status <- function(rows, aside = rep(NA_character_, nrow(rows)), specifications = NULL) {
  spec <- match(paste(rows$site, rows$model), paste(specifications$site, specifications$model))
  problem <- if (is.null(specifications)) rep("no model_specs file: the specification cannot be compared", nrow(rows))
             else ifelse(is.na(spec), "no row in model_specs: the specification cannot be compared", specifications$problem[spec])
  empty <- is.na(rows$estimate) | is.na(rows$log_estimate) | is.na(rows$std.error)
  not_positive <- !empty & !(is.finite(rows$std.error) & rows$std.error > 0 & is.finite(rows$log_estimate))
  other_scale <- !empty & !not_positive & abs(log(rows$estimate) - rows$log_estimate) > 1e-4
  said <- if ("warnings" %in% names(rows)) rows$warnings else rep(NA_character_, nrow(rows))

  rows$status <- "received"
  rows$reason <- ""
  mark <- function(which, status, reason) {
    which <- which & rows$status == "received"
    rows$status[which] <<- status[which]
    rows$reason[which] <<- reason[which]
  }
  n <- nrow(rows)
  mark(!is.na(aside), aside, ifelse(aside %in% "version differs", "the site has another definitions version",
                                    "the file of this model is set aside: see its row in this table"))
  mark(empty, rep("not fitted", n), ifelse(is.na(said), "no estimate", said))
  mark(not_positive, rep("not usable", n), rep("the standard error is not a positive number", n))
  mark(other_scale, rep("not usable", n), rep("log_estimate is not the log of estimate", n))
  mark(!is.na(problem), rep("specification differs", n), problem)
  rows
}

# The status of one model at one site, from its rows.
model_status <- function(rows) {
  if (!nrow(rows)) return(c("missing", "no row for this model in the files received"))
  statuses <- unique(rows$status)
  if (length(statuses) == 1) return(c(statuses, rows$reason[1]))
  unused <- rows[rows$status != "received", ]
  detail <- paste0(unused$term, " ", unused$status, ": ", unused$reason, collapse = "; ")
  if ("received" %in% statuses) c("received", paste("in part.", detail)) else c(statuses[1], detail)
}

# Every site by every model, with its status and the reason: the second part of the disposition table.
# `rows` come from row_status(). `models` adds models that no site sent.
model_dispositions <- function(rows, sites, models = character(0)) {
  grid <- expand.grid(site = sites, item = union(models, unique(rows$model)), stringsAsFactors = FALSE)
  found <- lapply(seq_len(nrow(grid)), function(i) model_status(rows[rows$site == grid$site[i] & rows$model == grid$item[i], ]))
  data.frame(site = grid$site, kind = "model", item = grid$item, status = vapply(found, `[`, "", 1),
             reason = vapply(found, `[`, "", 2), stringsAsFactors = FALSE)
}

# ---- 4. the random-effects model of the site estimates --------------------------------------

# What the pooling needs to know. The values come from the settings of combine_sites.R.
#   method      how the variance between the sites is estimated: an estimator of metafor::rma.uni, "REML"
#   interval    the test of metafor::rma.uni: "adhoc", "knha" or "z"
#   prediction  "metafor" or "Riley": the degrees of freedom of the prediction interval
pooling_settings <- function(method = "REML", interval = "adhoc", prediction = "metafor", min_sites_for_prediction = 3,
                             level = 0.95) {
  list(method = method, interval = interval, prediction = prediction,
       min_sites_for_prediction = min_sites_for_prediction, level = level)
}

# An empty answer: nothing pooled.
no_pool <- function(n_units, note) {
  data.frame(n_units = n_units, pooled = FALSE, estimate = NA_real_, std.error = NA_real_, conf.low = NA_real_,
             conf.high = NA_real_, p.value = NA_real_, tau2 = NA_real_, i2 = NA_real_, i2.low = NA_real_, i2.high = NA_real_,
             q = NA_real_, q_df = NA_real_, q_p = NA_real_, pi.low = NA_real_, pi.high = NA_real_,
             common_estimate = NA_real_, common_conf.low = NA_real_, common_conf.high = NA_real_,
             note = note, stringsAsFactors = FALSE)
}

# The random-effects model of metafor, with the warnings it gave. REML can fail to converge with its first
# step size: the same model is then fitted once more with smaller steps, as the help page of rma.uni advises.
# Adapted from CLIF-culture-practices/utils/pooling.R (meta_pool) and CLIF-HROHCA/code/post_processing/pool_aim2.R
# (pool_effect) of the CLIF consortium: rma.uni with REML and the test "adhoc".
fit_random_effects <- function(estimate, std_error, settings) {
  if (!requireNamespace("metafor", quietly = TRUE))
    stop("The R package metafor is not installed. The coordinating center needs it to pool. No other method is used in its place.")
  said <- character(0)
  fit_with <- function(control) withCallingHandlers(
    metafor::rma.uni(yi = estimate, sei = std_error, method = settings$method, test = settings$interval,
                     level = 100 * settings$level, control = control),
    warning = function(w) { said <<- c(said, conditionMessage(w)); invokeRestart("muffleWarning") })
  fit <- tryCatch(fit_with(list()), error = function(e) {
    said <<- c(said, "fitted again with smaller steps")
    fit_with(list(stepadj = 0.5, maxiter = 1000))
  })
  list(fit = fit, said = unique(said))
}

# The interval of I-squared that metafor gives (Q-profile method). NA when it cannot be computed.
i2_interval <- function(fit, level) {
  limits <- tryCatch(suppressWarnings(confint(fit, level = 100 * level))$random["I^2(%)", c("ci.lb", "ci.ub")],
                     error = function(e) c(NA_real_, NA_real_))
  as.numeric(limits)
}

# The prediction interval of metafor: where the true value of a new, comparable site is expected.
# "metafor" uses a t distribution with (sites - 1) degrees of freedom; "Riley" uses (sites - 2).
prediction_interval <- function(fit, settings) {
  predicted <- if (settings$prediction == "Riley") predict(fit, level = 100 * settings$level, predtype = "Riley")
               else predict(fit, level = 100 * settings$level)
  c(predicted$pi.lb, predicted$pi.ub)
}

# Pools one estimate across the sites. The estimates and their standard errors are on the log scale.
#
#   Random effects: the true value may differ between the sites, and the pooled value is their mean.
#   The variance between the sites (tau-squared) is estimated by REML.
#   The interval is that of Hartung and Knapp: a t distribution with (sites - 1) degrees of freedom, and a
#   standard error taken from the spread of the estimates. With the test "adhoc" that standard error is never
#   smaller than the usual one, so the interval is not too narrow when the estimates happen to lie close together.
#   The prediction interval is given from `min_sites_for_prediction` sites on.
#   The common-effect estimate stands beside it as a sensitivity: it assumes one true value for all sites.
#
# A site without an estimate, or with `usable` FALSE, is left out and named in `units` with the reason. It is
# never counted as zero. With one site left, the answer is that site's estimate, marked as not pooled, with the
# site's own limits when `low` and `high` give them.
# Returns `summary` (one row) and `units` (one row per site, with its weight in percent).
pool_estimates <- function(estimate, std_error, unit, usable = rep(TRUE, length(estimate)), reason = rep("", length(estimate)),
                           low = NULL, high = NULL, settings = pooling_settings()) {
  has_numbers <- is.finite(estimate) & is.finite(std_error) & std_error > 0
  use <- usable & has_numbers
  reason <- ifelse(use, "", ifelse(reason != "", reason, ifelse(has_numbers, "left out", "no estimate")))
  units <- data.frame(unit = unit, used = use, weight = NA_real_, left_out_because = reason, stringsAsFactors = FALSE)
  k <- sum(use)
  if (k == 0) return(list(summary = no_pool(0, "no site has an estimate that can be used"), units = units))

  if (k == 1) {
    z <- qnorm(1 - (1 - settings$level) / 2)
    summary <- no_pool(1, "one site: its own estimate, not pooled")
    summary$estimate <- estimate[use]
    summary$std.error <- std_error[use]
    summary$conf.low <- if (is.null(low)) estimate[use] - z * std_error[use] else low[use]
    summary$conf.high <- if (is.null(high)) estimate[use] + z * std_error[use] else high[use]
    units$weight[use] <- 100
    return(list(summary = summary, units = units))
  }

  fitted <- fit_random_effects(estimate[use], std_error[use], settings)
  fit <- fitted$fit
  summary <- no_pool(k, paste(fitted$said, collapse = "; "))
  summary$pooled <- TRUE
  summary$estimate <- as.numeric(fit$beta)
  summary$std.error <- fit$se
  summary$conf.low <- fit$ci.lb
  summary$conf.high <- fit$ci.ub
  summary$p.value <- fit$pval
  summary$tau2 <- fit$tau2
  summary$i2 <- fit$I2
  limits <- i2_interval(fit, settings$level)
  summary$i2.low <- limits[1]
  summary$i2.high <- limits[2]
  summary$q <- fit$QE
  summary$q_df <- k - 1
  summary$q_p <- fit$QEp
  units$weight[use] <- as.numeric(weights(fit))

  if (k >= settings$min_sites_for_prediction) {
    limits <- prediction_interval(fit, settings)
    summary$pi.low <- limits[1]
    summary$pi.high <- limits[2]
  }

  common <- metafor::rma.uni(yi = estimate[use], sei = std_error[use], method = "EE", level = 100 * settings$level)
  summary$common_estimate <- as.numeric(common$beta)
  summary$common_conf.low <- common$ci.lb
  summary$common_conf.high <- common$ci.ub
  list(summary = summary, units = units)
}

# Pools the ratios of every group of rows of a coefficient table. `keys` name a group, for example model and term.
#   rows  one row per site and group, with log_estimate, std.error, conf.low, conf.high, and the `status` and
#         `reason` of row_status(): only "received" rows are pooled
# Returns `pooled`, one row per group with the ratio and its limits, and `by_site`, the rows with `used`,
# `weight` (percent) and `left_out_because`.
pool_ratios <- function(rows, keys, settings) {
  group <- do.call(paste, c(rows[keys], sep = "\r"))
  pooled <- list()
  by_site <- list()
  for (id in unique(group)) {
    part <- rows[group == id, ]
    result <- pool_estimates(part$log_estimate, part$std.error, part$site, usable = part$status == "received",
                             reason = part$reason, low = log(part$conf.low), high = log(part$conf.high), settings = settings)
    summary <- result$summary
    used <- result$units$used
    answer <- data.frame(part[1, keys, drop = FALSE], n_sites_with_rows = nrow(part), n_sites = summary$n_units,
                         sites = paste(part$site[used], collapse = "; "), pooled = summary$pooled,
                         estimate = exp(summary$estimate), conf.low = exp(summary$conf.low), conf.high = exp(summary$conf.high),
                         p.value = summary$p.value, log_estimate = summary$estimate, std.error = summary$std.error,
                         summary[c("tau2", "i2", "i2.low", "i2.high", "q", "q_df", "q_p")],
                         pi.low = exp(summary$pi.low), pi.high = exp(summary$pi.high),
                         common_estimate = exp(summary$common_estimate), common_conf.low = exp(summary$common_conf.low),
                         common_conf.high = exp(summary$common_conf.high), note = summary$note,
                         row.names = NULL, stringsAsFactors = FALSE)
    pooled[[length(pooled) + 1]] <- answer
    by_site[[length(by_site) + 1]] <- cbind(part, result$units[c("used", "weight", "left_out_because")])
  }
  list(pooled = bind_rows(pooled), by_site = bind_rows(by_site))
}

# ---- 5. Table 1 -----------------------------------------------------------------------------

# The mean of all patients, from the mean and the number of patients of each site.
pooled_mean <- function(n, mean) {
  has <- !is.na(mean) & !is.na(n) & n > 0
  if (!any(has)) return(NA_real_)
  sum(n[has] * mean[has]) / sum(n[has])
}

# The SD of all patients, from the mean, the SD and the number of patients of each site. It has two parts:
# the spread within the sites, and the spread of the site means around the pooled mean.
#
#   SD^2 = [ sum (n_i - 1) * SD_i^2  +  sum n_i * (mean_i - mean)^2 ] / (N - 1)
#
# This is the SD that all patients in one table would give. A site with one patient has no SD and adds only
# to the second part. When a larger site gives no SD, the pooled SD is not known: NA.
pooled_sd <- function(n, mean, sd) {
  has <- !is.na(mean) & !is.na(n) & n > 0
  n <- n[has]
  mean <- mean[has]
  sd <- sd[has]
  total <- sum(n)
  if (total < 2 || any(is.na(sd) & n > 1)) return(NA_real_)
  within <- sum((n - 1) * ifelse(n > 1, sd, 0)^2)
  between <- sum(n * (mean - sum(n * mean) / total)^2)
  sqrt((within + between) / (total - 1))
}

# A number with a fixed number of decimals, for a table cell.
fixed <- function(x, digits) formatC(x, format = "f", digits = digits)

# The text cell of one Table 1 row, in the style of JAMA: "No. (%)" or "Mean (SD)".
table1_cell <- function(kind, n, percent, mean, sd, digits) {
  count <- paste0(n, " (", fixed(percent, digits), ")")
  average <- paste0(fixed(mean, digits), " (", fixed(sd, digits), ")")
  known <- ifelse(kind == "categorical", !is.na(n) & !is.na(percent), !is.na(mean) & !is.na(sd))
  ifelse(known, ifelse(kind == "categorical", count, average), "not available")
}

# Pooled Table 1, one row per variable, level and group.
#   Counts add up. A count that one site does not give stays unknown: it is not taken as zero.
#   The percent of a level is of the patients with a known value ("known values") or of all in the group ("all").
#   Means and SDs: pooled_mean() and pooled_sd(). Medians and quartiles cannot be pooled and are left out.
# The sums follow CLIF-HROHCA/code/post_processing/pool_aim2.R and 021_vasoactive-epi/code_for_pooled_data/01_pool_table1.R
# of the CLIF consortium.
pool_table1 <- function(table1, percent_of = "known values", digits = 1) {
  pooled <- table1 %>%
    group_by(variable, kind, level, group) %>%
    summarise(n_sites = n_distinct(site), sites = paste(sort(unique(site)), collapse = "; "),
              mean_of_all = pooled_mean(n, mean), sd_of_all = pooled_sd(n, mean, sd),
              n_group = sum(n_group), n_missing = sum(n_missing), n_of_all = sum(n), .groups = "drop") %>%
    rename(mean = mean_of_all, sd = sd_of_all, n = n_of_all)
  known <- if (percent_of == "known values") pooled$n_group - pooled$n_missing else pooled$n_group
  pooled$percent <- ifelse(pooled$kind == "categorical" & known > 0, 100 * pooled$n / known, NA_real_)
  pooled$cell_kind <- ifelse(pooled$kind == "categorical", "No. (%)", "Mean (SD)")
  pooled$cell <- table1_cell(pooled$kind, pooled$n, pooled$percent, pooled$mean, pooled$sd, digits)
  # The rows keep the order of the sites' tables: variables, then levels, then groups.
  pooled <- pooled[order(match(pooled$variable, table1$variable), match(pooled$level, table1$level),
                         match(pooled$group, table1$group)), ]
  as.data.frame(pooled[c("variable", "kind", "level", "group", "n_sites", "sites", "n_group", "n_missing", "n", "percent",
                         "mean", "sd", "cell_kind", "cell")])
}

# ---- 6. shares: delivery and agreement ------------------------------------------------------

# The interval of a share from a count of events among a total.
#   "Wilson"  the score interval
#   "exact"   the interval of Clopper and Pearson, from the beta distribution
# Both treat the days as independent. The days of one patient are not, so the true interval is wider.
count_interval <- function(events, total, level = 0.95, method = "Wilson") {
  alpha <- 1 - level
  if (method == "exact") {
    low <- ifelse(events == 0, 0, qbeta(alpha / 2, events, total - events + 1))
    high <- ifelse(events == total, 1, qbeta(1 - alpha / 2, events + 1, total - events))
    return(data.frame(conf.low = low, conf.high = high))
  }
  z <- qnorm(1 - alpha / 2)
  share <- events / total
  centre <- (share + z^2 / (2 * total)) / (1 + z^2 / total)
  half <- z * sqrt(share * (1 - share) / total + z^2 / (4 * total^2)) / (1 + z^2 / total)
  data.frame(conf.low = centre - half, conf.high = centre + half)
}

# One label for each hospital of each site. A site that names no hospital is one hospital.
hospital_label <- function(site, hospital_id) paste0(site, ": ", ifelse(is.na(hospital_id), "no hospital named", hospital_id))

# The median odds ratio: the odds ratio between two hospitals drawn at random, the higher over the lower, in the median.
median_odds_ratio <- function(tau2) exp(sqrt(2 * tau2) * qnorm(0.75))

# The intraclass correlation on the latent scale: the share of the variance that lies between the hospitals.
latent_icc <- function(tau2) tau2 / (tau2 + pi^2 / 3)

# A binomial mixed model on the counts of the hospitals: logit(share of a hospital) = mean + hospital effect,
# with hospital effects from a normal distribution with variance tau-squared. It works on the counts, so a
# hospital with a share of 0% or 100% needs no correction, and a small hospital counts for little.
#   share     the share at a hospital with an average effect (the middle hospital), not the share of all days
#   interval  profile likelihood, which suits few hospitals; the Wald interval when the profile fails
# `fitted` is FALSE, with the reason in `why`, when there are fewer than two hospitals, when all have the same
# share, when the model fails or does not converge, or when it finds no variation between the hospitals.
# Adapted from 021_vasoactive-epi/code_for_pooled_data/03_pool_hospital_variation.R (the model, the median odds
# ratio and the intraclass correlation) and from
# CLIF_Proning_ICD10_Validation/code/result_aggregation/federated_sensitivity_metric_analysis.Rmd (the model on
# the cells of a 2x2 table and the profile likelihood interval) of the CLIF consortium.
hospital_model <- function(events, total, hospital, level = 0.95) {
  not_fitted <- function(why) list(fitted = FALSE, why = why)
  if (length(unique(hospital)) < 2) return(not_fitted("fewer than two hospitals"))
  if (length(unique(events / total)) < 2) return(not_fitted("every hospital has the same share"))
  counts <- data.frame(hospital = factor(hospital), events = events, others = total - events)
  said <- character(0)
  keep <- function(condition) said <<- c(said, conditionMessage(condition))
  fit <- tryCatch(withCallingHandlers(
    lme4::glmer(cbind(events, others) ~ 1 + (1 | hospital), data = counts, family = binomial,
                control = lme4::glmerControl(optimizer = "bobyqa")),
    warning = function(w) { keep(w); invokeRestart("muffleWarning") },
    message = function(m) { keep(m); invokeRestart("muffleMessage") }), error = function(e) e)
  if (inherits(fit, "error")) return(not_fitted(paste("the model failed:", conditionMessage(fit))))
  if (any(grepl("failed to converge", said))) return(not_fitted("the model did not converge"))
  if (lme4::isSingular(fit)) return(not_fitted("the model finds no variation between the hospitals"))

  logit <- unname(lme4::fixef(fit)[1])
  profile <- tryCatch(suppressMessages(suppressWarnings(confint(fit, parm = "beta_", method = "profile", level = level, quiet = TRUE))),
                      error = function(e) NULL)
  has_profile <- !is.null(profile) && all(is.finite(profile))
  wald <- logit + c(-1, 1) * qnorm(1 - (1 - level) / 2) * sqrt(as.numeric(vcov(fit)[1, 1]))
  limits <- if (has_profile) as.numeric(profile) else wald
  tau2 <- as.data.frame(lme4::VarCorr(fit))$vcov[1]
  list(fitted = TRUE, share = plogis(logit), conf.low = plogis(limits[1]), conf.high = plogis(limits[2]), tau2 = tau2,
       interval = if (has_profile) "profile likelihood interval" else "Wald interval, the profile failed")
}

# One row of pooled shares: the mixed model of the hospitals, or the summed counts when it cannot be fitted.
# `method` records which was used, and why.
pooled_share <- function(rows, level, interval_method) {
  events <- sum(rows$events)
  total <- sum(rows$total)
  model <- hospital_model(rows$events, rows$total, rows$hospital, level)
  if (model$fitted) {
    return(data.frame(share_pooled = 100 * model$share, conf.low = 100 * model$conf.low, conf.high = 100 * model$conf.high,
                      tau2 = model$tau2, median_odds_ratio = median_odds_ratio(model$tau2), icc = latent_icc(model$tau2),
                      method = paste("binomial mixed model of the hospitals,", model$interval), stringsAsFactors = FALSE))
  }
  limits <- count_interval(events, total, level, interval_method)
  data.frame(share_pooled = 100 * events / total, conf.low = 100 * limits$conf.low, conf.high = 100 * limits$conf.high,
             tau2 = NA_real_, median_odds_ratio = NA_real_, icc = NA_real_,
             method = paste0("summed counts, ", interval_method, " interval: ", model$why), stringsAsFactors = FALSE)
}

# Pools a share (events among a total) over the hospitals of all sites, for every group named by `keys`.
#   share_overall   all events over the whole total: large hospitals count more
#   share_pooled    the binomial mixed model of the hospitals (hospital_model()), with the variance between
#                   the hospitals, the median odds ratio and the intraclass correlation
#   hospital_min, hospital_max   the range of the hospitals with at least `min_total_for_range` in the denominator
# A hospital without anything in the denominator has no share and is left out.
# Returns `pooled` (one row per group, shares in percent) and `hospitals` (one row per hospital and group).
pool_shares <- function(rows, keys, level = 0.95, interval_method = "Wilson", min_total_for_range = 1) {
  rows <- rows[!is.na(rows$total) & rows$total > 0 & !is.na(rows$events), ]
  rows$hospital <- hospital_label(rows$site, rows$hospital_id)
  rows$share <- 100 * rows$events / rows$total
  limits <- count_interval(rows$events, rows$total, level, interval_method)
  rows$conf.low <- 100 * limits$conf.low
  rows$conf.high <- 100 * limits$conf.high
  rows$in_range <- rows$total >= min_total_for_range

  group <- do.call(paste, c(rows[keys], sep = "\r"))
  one_group <- function(id) {
    part <- rows[group == id, ]
    in_range <- part$share[part$in_range]
    data.frame(part[1, keys, drop = FALSE], n_sites = length(unique(part$site)), n_hospitals = nrow(part),
               events = sum(part$events), total = sum(part$total), share_overall = 100 * sum(part$events) / sum(part$total),
               pooled_share(part, level, interval_method), n_hospitals_in_range = length(in_range),
               hospital_min = if (length(in_range)) min(in_range) else NA_real_,
               hospital_max = if (length(in_range)) max(in_range) else NA_real_, row.names = NULL, stringsAsFactors = FALSE)
  }
  list(pooled = bind_rows(lapply(unique(group), one_group)), hospitals = rows)
}

# The shares of a 2x2 table of signature and flowsheet: what is counted, and among what.
# The flowsheet is an imperfect reference standard, so the first two are percent agreement, not sensitivity and specificity.
AGREEMENT_SHARES <- list(
  "Positive percent agreement" = list(events = "TP", total = c("TP", "FN")),
  "Negative percent agreement" = list(events = "TN", total = c("TN", "FP")),
  "Overall percent agreement"  = list(events = c("TP", "TN"), total = c("TP", "TN", "FP", "FN")),
  "Positive predictive value"  = list(events = "TP", total = c("TP", "FP")),
  "Negative predictive value"  = list(events = "TN", total = c("TN", "FN")))

# Kappa from the four cells: agreement beyond what chance gives. NA when it divides by 0.
kappa_of_cells <- function(TP, TN, FP, FN) {
  n <- TP + TN + FP + FN
  observed <- (TP + TN) / n
  chance <- (TP + FN) / n * (TP + FP) / n + (TN + FP) / n * (TN + FN) / n
  ifelse(n > 0 & chance < 1, (observed - chance) / (1 - chance), NA_real_)
}

# The cells of every hospital, once for each share: its events and its total.
agreement_shares <- function(cells) {
  one <- function(metric) {
    parts <- AGREEMENT_SHARES[[metric]]
    data.frame(cells, metric = metric, events = rowSums(cells[parts$events]), total = rowSums(cells[parts$total]),
               stringsAsFactors = FALSE)
  }
  bind_rows(lapply(names(AGREEMENT_SHARES), one))
}

# Pooled agreement of the signature with the flowsheet, one row per definition and metric.
#   The cells of all hospitals are added up, and every metric is computed from the sums (`from_summed_cells`).
#   Each share is also pooled over the hospitals (pool_shares()), which shows how much the hospitals differ.
#   Kappa comes from the summed cells only.
# A definition is named by trial and sensitivity_label. idx_var alone does not name one.
pool_agreement <- function(cells, level = 0.95, interval_method = "Wilson", min_total_for_range = 1) {
  definition <- c("trial", "sensitivity_label", "idx_var")
  shares <- pool_shares(agreement_shares(cells), c(definition, "metric"), level, interval_method, min_total_for_range)
  sums <- cells %>%
    group_by(across(all_of(definition))) %>%
    summarise(n_hospitalizations = sum(n_hospitalizations), TP = sum(TP), TN = sum(TN), FP = sum(FP), FN = sum(FN),
              n_pairs = sum(n_pairs), .groups = "drop") %>%
    as.data.frame()
  kappa <- data.frame(sums[definition], metric = "Kappa", from_summed_cells = kappa_of_cells(sums$TP, sums$TN, sums$FP, sums$FN),
                      method = "summed cells", stringsAsFactors = FALSE)
  pooled <- shares$pooled
  names(pooled)[names(pooled) == "share_overall"] <- "from_summed_cells"
  pooled <- merge(sums, bind_rows(pooled, kappa), by = definition, sort = FALSE)
  first <- c(definition, "metric", "from_summed_cells", "events", "total")
  pooled <- pooled[order(match(paste(pooled$trial, pooled$sensitivity_label), paste(cells$trial, cells$sensitivity_label))), ]
  list(pooled = pooled[c(first, setdiff(names(pooled), first))], hospitals = shares$hospitals)
}

# Pooled delivery, one row per trial and definition: the share of eligible days with a trial.
# `hospitals` holds the share of every hospital with its interval, for the figure.
pool_delivery <- function(counts, level = 0.95, interval_method = "Wilson", min_total_for_range = 1) {
  counts$events <- counts$n_delivered
  counts$total <- counts$n_eligible_days
  pool_shares(counts, c("trial", "definition"), level, interval_method, min_total_for_range)
}

# ---- 7. counts of days: ventilator-free days and ICU stay ------------------------------------

# A number of days for a table cell. Above the cap the files hold one value for "more than the cap".
days_text <- function(days, cap) {
  if (is.na(days)) return("not available")
  if (!is.na(cap) && days > cap) return(paste0(">", cap))
  format(round(days, 1), drop0trailing = TRUE, trim = TRUE)
}

# The median and the quartiles of one group, from its values and how many patients have each.
# One row per patient is built again from the counts, so the quartiles are exactly those of all patients.
# Adapted from CLIF-HROHCA/code/post_processing/pool_aim2.R of the CLIF consortium (quartiles from count tables).
quartiles_from_counts <- function(value, n, cap = NA) {
  present <- !is.na(value) & !is.na(n)
  days <- rep(value[present], n[present])
  quartiles <- if (length(days)) quantile(days, c(0.25, 0.5, 0.75), names = FALSE) else rep(NA_real_, 3)
  text <- vapply(quartiles, days_text, "", cap = cap)
  data.frame(n = length(days), median = quartiles[2], q25 = quartiles[1], q75 = quartiles[3],
             above_cap = !is.na(cap) && any(quartiles > cap, na.rm = TRUE),
             cell_kind = "Median (IQR)", cell = paste0(text[2], " (", text[1], if (any(grepl(">", text))) " to " else "-", text[3], ")"),
             stringsAsFactors = FALSE)
}

# Adds up the count tables of the sites and gives the median and the quartiles of each group and of all groups.
#   counts  columns site, group, <value>, n: how many patients of the group have each number of days.
#           The groups do not overlap, so their sum is every patient
#   cap     the largest true value. A value above it stands for "more than the cap" (ICU stay: 61 for more than 60 days)
pool_counts <- function(counts, value, cap = NA) {
  one_group <- function(rows, name) {
    data.frame(outcome = value, group = name, n_sites = length(unique(rows$site)),
               quartiles_from_counts(rows[[value]], rows$n, cap), stringsAsFactors = FALSE)
  }
  groups <- unique(counts$group)
  by_group <- lapply(groups, function(name) one_group(counts[counts$group == name, ], name))
  bind_rows(c(by_group, list(one_group(counts, "All groups"))))
}
