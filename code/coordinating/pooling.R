# Coordinating center: read, check and pool what the sites share.
#
# Each site runs the pipeline on its own data and shares one folder of aggregate files, output/final_no_phi/.
# The functions here read those folders, compare the sites with each other, and pool. Each function does one
# thing and gives a table back. None needs patient data, and a file that looks like patient data is refused.
# None checks a site's small counts: that is the review a site makes before it shares its folder.
#
# Two rules hold everywhere:
#   - What cannot be verified is not used. A file without a checksum in the site's manifest, a site without a
#     definitions version, sums that cannot be checked: each is set aside and named, not let through.
#   - One site never decides for the others. Each site's file is read and checked on its own. A file that
#     cannot be used is named with the reason, and the other sites are pooled.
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

# ---- 1. what a shared file may hold ---------------------------------------------------------

# Columns that stay text. A hospital "007" is not the number 7, and a commit "1234e56" is not a number.
TEXT_COLUMNS <- c("site", "hospital_id", "level", "group", "variable", "definition", "sensitivity_label", "idx_var",
                  "check", "view", "code_commit", "md5", "definitions_version", "spec_version", "file", "written",
                  "hidden_counts", "run_status", "uncommitted_changes", "scale")

# Columns that hold numbers wherever they appear. A cell such as "<11" in one of them makes the file unusable.
NUMBER_COLUMNS <- c("estimate", "std.error", "conf.low", "conf.high", "log_estimate", "p.value", "mean", "sd", "from", "to")

# Columns that hold counts: whole numbers of zero or more. A site hides a count of 1 to 10, and a second count
# where the first could be worked out from a total. A hidden count is an empty cell. "NA" is a count that was
# never known. The two are kept apart: the column hidden_counts of a table names the hidden counts of each row.
COUNT_COLUMNS <- c("n", "n_group", "n_missing", "n_hospitals", "n_hospitalizations", "TP", "TN", "FP", "FN", "n_pairs",
                   "n_vent_days", "n_eligible_days", "n_delivered", "n_rows", "n_events")

# Pairs of counts of one row in which the first is never above the second.
NEVER_ABOVE <- list(c("n_delivered", "n_eligible_days"), c("n_eligible_days", "n_vent_days"), c("n", "n_group"),
                    c("n_missing", "n_group"))

# A column is refused when its name looks like an identifier of a patient or a stay, a date or a time:
# a name that ends in _id, that holds dttm, mrn, csn, zip or birth, or that ends in _date or _time.
# hospital_id names a hospital and site_id names the site: both are allowed.
PRIVATE_PATTERNS <- c("_id$", "dttm", "_date$", "_time$", "mrn", "csn", "zip", "birth")
PRIVATE_NAMES <- c("encounter_block", "patientid")
ALLOWED_ID_COLUMNS <- c("hospital_id", "site_id")

# Files of raw data by their extension. A shared folder has none, so each one found is listed as refused.
RAW_DATA_EXTENSIONS <- c("parquet", "feather", "arrow", "rds", "rda", "rdata", "dta", "sav", "sas7bdat", "xpt", "pkl", "pickle",
                         "npy", "npz", "h5", "hdf5", "sqlite", "sqlite3", "db", "dbf", "tsv", "psv")

# The columns of a table that look like an identifier of a patient or like a date and time.
# Adapted from CLIF-culture-practices/utils/pooling.R of the CLIF consortium (pooling_forbidden).
private_columns <- function(columns) {
  name <- tolower(trimws(columns))
  private <- name %in% PRIVATE_NAMES | grepl(paste(PRIVATE_PATTERNS, collapse = "|"), name)
  columns[private & !name %in% ALLOWED_ID_COLUMNS]
}

# Which files have the extension of raw data.
is_raw_data <- function(files) tolower(sub("^.*[.]", "", files)) %in% RAW_DATA_EXTENSIONS

# A file written by some programs starts with a byte order mark, which would become part of the first column
# name. It is taken off as bytes, so that this works in every locale.
without_mark <- function(columns) {
  if (length(columns)) columns[1] <- sub("^\xef\xbb\xbf", "", columns[1], useBytes = TRUE)
  columns
}

# The column names of a CSV file, without reading its rows. A file that cannot be read has none.
csv_columns <- function(path) {
  tryCatch(without_mark(names(read.csv(path, nrows = 0, check.names = FALSE, encoding = "UTF-8"))), error = function(e) character(0))
}

# ---- 2. reading one file of one site --------------------------------------------------------

# Reads a CSV file as text. Returns `table` and `problem`: the table is NULL when the file cannot be read, and
# `problem` then says why. A warning that the last line has no line end is not a problem.
# An empty cell is a cell that the site hid; "NA" is a value that was never known (with_hidden_counts()).
read_text_table <- function(path) {
  warned <- character(0)
  table <- tryCatch(withCallingHandlers(
    read.csv(path, colClasses = "character", na.strings = "NA", check.names = FALSE, encoding = "UTF-8"),
    warning = function(w) { warned <<- c(warned, conditionMessage(w)); invokeRestart("muffleWarning") }), error = function(e) e)
  warned <- warned[!grepl("incomplete final line", warned)]
  if (inherits(table, "error")) return(list(table = NULL, problem = paste("the file cannot be read:", conditionMessage(table))))
  if (length(warned)) return(list(table = NULL, problem = paste("the file cannot be read in full:", warned[1])))
  names(table) <- without_mark(names(table))
  list(table = with_hidden_counts(table), problem = NA_character_)
}

# Notes which counts of each row are hidden (an empty cell), in the column hidden_counts, for example "TP,FN".
# Every empty cell then becomes NA, like a cell that was never known. A table without a count column is only emptied.
with_hidden_counts <- function(table) {
  counts <- intersect(COUNT_COLUMNS, names(table))
  if (length(counts) && nrow(table)) {
    empty <- vapply(counts, function(column) table[[column]] %in% "", logical(nrow(table)))
    table$hidden_counts <- apply(matrix(empty, ncol = length(counts)), 1, function(row) paste(counts[row], collapse = ","))
  }
  for (column in setdiff(names(table), "hidden_counts")) table[[column]][table[[column]] %in% ""] <- NA
  table
}

# Which rows have this count hidden. In a table that was read from a file, the column hidden_counts says so.
# In a table made by hand, an empty count is a hidden one.
is_hidden <- function(table, column) {
  if (!"hidden_counts" %in% names(table)) return(is.na(table[[column]]))
  grepl(paste0("(^|,)", column, "(,|$)"), table$hidden_counts) %in% TRUE
}

# Which rows have any of these counts hidden.
any_hidden <- function(table, columns) Reduce(`|`, lapply(columns, function(column) is_hidden(table, column)))

# The first cell of a column that is not a number, or NA when all are.
not_a_number <- function(cells) {
  bad <- cells[!is.na(cells) & is.na(suppressWarnings(as.numeric(cells)))]
  if (length(bad)) substr(bad[1], 1, 20) else NA_character_
}

# Are these all whole numbers of zero or more? An empty cell passes: it is a count that is not known.
whole_counts <- function(x) all(is.na(x) | (is.finite(x) & x >= 0 & x == round(x)))

# Stops when a column of counts holds something that is not a count. The last guard of the pooling functions.
stop_unless_counts <- function(table, columns) {
  for (column in intersect(columns, names(table))) {
    if (!whole_counts(table[[column]])) stop("The column ", column, " must hold whole numbers of zero or more")
  }
}

# What is wrong with the numbers of a table read as text, or NA. It names the column and says why:
#   a cell of a number column that is not a number; a count that is not a whole number of zero or more;
#   a count above the count it is part of, such as more trials than eligible days.
table_problem <- function(table) {
  for (column in intersect(c(NUMBER_COLUMNS, COUNT_COLUMNS), names(table))) {
    bad <- not_a_number(table[[column]])
    if (!is.na(bad)) return(paste0("column ", column, " holds a cell that is not a number: ", bad))
  }
  for (column in intersect(COUNT_COLUMNS, names(table))) {
    if (!whole_counts(as.numeric(table[[column]]))) return(paste0("column ", column, " holds a count that is not a whole number of zero or more"))
  }
  for (pair in NEVER_ABOVE) {
    if (!all(pair %in% names(table))) next
    above <- as.numeric(table[[pair[1]]]) > as.numeric(table[[pair[2]]])
    if (any(above, na.rm = TRUE)) return(paste0("column ", pair[1], " is above ", pair[2], " in ", sum(above, na.rm = TRUE), " row(s)"))
  }
  NA_character_
}

# Where one kind of file is at one site. "{site}" in the pattern stands for the site's name.
# The name must match exactly: a file with a similar name is another file.
site_file <- function(folder, site, pattern) file.path(folder, gsub("{site}", site, pattern, fixed = TRUE))

# One kind of file of one site, as text, with `problem` when it cannot be used. A site without the file, and a
# file with a forbidden column, give no table and no problem: the first is missing, the second is refused.
# `required` names the columns that this kind of file must have.
read_site_file <- function(folder, site, pattern, required = character(0)) {
  path <- site_file(folder, site, pattern)
  nothing <- list(table = NULL, problem = NA_character_)
  if (!file.exists(path) || length(private_columns(csv_columns(path)))) return(nothing)
  read <- read_text_table(path)
  if (is.null(read$table)) return(read)
  absent <- setdiff(required, names(read$table))
  if (length(absent)) return(list(table = NULL, problem = paste("the file has no column:", paste(absent, collapse = ", "))))
  if (!nrow(read$table)) return(read)
  problem <- table_problem(read$table)
  if (!is.na(problem)) return(list(table = NULL, problem = problem))
  read$table$site <- site
  read
}

# Every column that holds numbers or TRUE and FALSE becomes one. The text columns stay as they are.
as_numbers <- function(table) {
  for (column in setdiff(names(table), TEXT_COLUMNS)) table[[column]] <- type.convert(table[[column]], as.is = TRUE)
  table
}

# One kind of file from every site. Each site is read and checked on its own, so that one bad file cannot
# change what is read from the others.
#   required  the columns that this kind of file must have
#   table     the rows of the sites whose file can be used, with a `site` column; NULL when there are none
#   problems  one row per site whose file cannot be used: site and reason
read_sites <- function(sites, pattern, required = character(0)) {
  tables <- list()
  problems <- data.frame(site = character(0), reason = character(0), stringsAsFactors = FALSE)
  for (i in seq_len(nrow(sites))) {
    read <- read_site_file(sites$folder[i], sites$site[i], pattern, required)
    if (!is.na(read$problem)) problems[nrow(problems) + 1, ] <- c(sites$site[i], read$problem)
    if (!is.null(read$table) && nrow(read$table)) tables[[length(tables) + 1]] <- read$table
  }
  table <- if (length(tables)) as_numbers(relocate(bind_rows(tables), site)) else NULL
  list(table = table, problems = problems)
}

# The same, as one table only.
read_all_sites <- function(sites, pattern) read_sites(sites, pattern)$table

# ---- 3. the folders of the sites ------------------------------------------------------------

# A folder that a program left behind, such as .DS_Store or __MACOSX, is not a site.
hidden_folder <- function(name) grepl("^([.]|__)", name)

# The manifests that lie directly in a folder.
manifests_in <- function(folder) list.files(folder, pattern = "_shared_files_manifest[.]csv$")

# A site's folder holds the shared files itself, or one folder final_no_phi with them.
shared_folder <- function(folder) {
  inner <- file.path(folder, "final_no_phi")
  if (dir.exists(inner)) inner else folder
}

# Where the shared files may be: the folder, final_no_phi in it, and the same one level deeper.
# A site that sends "upload/<site>/final_no_phi" is then still found.
candidate_folders <- function(folder) {
  deeper <- list.dirs(folder, recursive = FALSE)
  here <- c(folder, deeper[!hidden_folder(basename(deeper))])
  all <- unique(c(here, file.path(here, "final_no_phi")))
  all[dir.exists(all)]
}

# Where the shared files of one sub-folder of the input are, and the name the site gave itself. R files start
# with that name and Python files end with it. `reason` says why a sub-folder is not the folder of a site.
locate_site <- function(subfolder, expected_files) {
  not_shared <- function(reason) list(folder = NA_character_, site = NA_character_, reason = reason)
  candidates <- candidate_folders(subfolder)
  n_manifests <- vapply(candidates, function(folder) length(manifests_in(folder)), integer(1))
  if (any(n_manifests > 1)) return(not_shared("several manifests in one folder"))
  with_manifest <- candidates[n_manifests == 1]
  if (length(with_manifest) > 1) return(not_shared("the folders of several sites: give each site its own sub-folder"))
  if (length(with_manifest) == 1) {
    return(list(folder = with_manifest, site = sub("_shared_files_manifest[.]csv$", "", manifests_in(with_manifest)), reason = NA_character_))
  }
  folder <- shared_folder(subfolder)
  metadata <- list.files(folder, pattern = "^export_metadata_.*[.]json$")
  site <- if (length(metadata) == 1) sub("^export_metadata_(.*)[.]json$", "\\1", metadata) else basename(subfolder)
  has_expected_file <- any(file.exists(site_file(folder, site, expected_files)))
  if (length(metadata) != 1 && !has_expected_file) return(not_shared("no manifest, no export_metadata file and none of the expected files"))
  list(folder = folder, site = site, reason = NA_character_)
}

# Every sub-folder of the input: its name, the folder with the shared files, the site, and the reason when it is not a site.
input_folders <- function(input, expected_files = character(0)) {
  subfolders <- list.dirs(input, recursive = FALSE)
  subfolders <- subfolders[!hidden_folder(basename(subfolders))]
  found <- lapply(subfolders, locate_site, expected_files = expected_files)
  field <- function(name) vapply(found, function(one) one[[name]], character(1))
  data.frame(name = basename(subfolders), folder = field("folder"), site = field("site"), reason = field("reason"), stringsAsFactors = FALSE)
}

# One row per site: its name and the folder with its shared files.
site_folders <- function(input, expected_files = character(0)) {
  folders <- input_folders(input, expected_files)
  sites <- folders[is.na(folders$reason), c("site", "folder")]
  if (!nrow(sites)) stop("No site folder in ", input)
  repeated <- unique(sites$site[duplicated(sites$site)])
  if (length(repeated)) stop("Site given twice: ", paste(repeated, collapse = ", "))
  sites <- sites[order(sites$site), ]
  rownames(sites) <- NULL
  sites
}

# The sub-folders of the input that are not the folder of a site, with the reason.
other_folders <- function(input, expected_files = character(0)) {
  folders <- input_folders(input, expected_files)
  others <- folders[!is.na(folders$reason), ]
  data.frame(folder = others$name, reason = others$reason, stringsAsFactors = FALSE)
}

# ---- 4. checking the sites against each other -----------------------------------------------

# The value that more than half of the sites have. NA when no value has a majority: then nothing is the reference.
majority <- function(values) {
  counts <- table(values)
  if (!length(counts) || max(counts) <= length(values) / 2) return(NA_character_)
  names(counts)[which.max(counts)]
}

# The value most sites have, to pick a label. With a tie it is the first in alphabetical order.
# It never decides which sites are used: majority() does.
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

# The manifest of one site: the list of the files its run wrote, with their checksums. `table` is NULL when the
# site sent none or when it cannot be read; `problem` then says why it cannot be read.
# A manifest written on Windows by another tool may name its files with backslashes.
read_manifest <- function(folder, site) {
  path <- file.path(folder, paste0(site, "_shared_files_manifest.csv"))
  if (!file.exists(path)) return(list(table = NULL, problem = NA_character_))
  read <- read_text_table(path)
  if (is.null(read$table)) return(read)
  if (!all(c("file", "md5") %in% names(read$table))) return(list(table = NULL, problem = "the manifest has no column file or no column md5"))
  read$table$file <- gsub("\\", "/", read$table$file, fixed = TRUE)
  read
}

# The definitions version of one site: from its manifest, or else from its metadata file.
site_version <- function(folder, site, manifest) {
  listed <- unique(na.omit(manifest$definitions_version))
  if (length(listed)) return(listed[1])
  metadata_field(folder, site, "definitions_version")
}

# What ties a site's folder to its run: the commit of the code, when the manifest was written, and its checksum.
site_record <- function(folder, site) {
  path <- file.path(folder, paste0(site, "_shared_files_manifest.csv"))
  manifest <- read_manifest(folder, site)$table
  first <- function(values) if (length(na.omit(values))) as.character(na.omit(values)[1]) else "not known"
  data.frame(site = site, code_commit = first(c(metadata_field(folder, site, "git_commit"), manifest$code_commit)),
             manifest_written = first(manifest$written),
             manifest_md5 = if (file.exists(path)) unname(tools::md5sum(path)) else "no manifest", stringsAsFactors = FALSE)
}

# Why a file has its status, in words. A file that is not verified names its md5: after a review of the file,
# that md5 can be put into ACCEPTED_CHECKSUMS.
file_reason <- function(status, has_manifest, listed, private, md5) {
  review <- paste0(". After a review of the file, add its md5 to ACCEPTED_CHECKSUMS: ", md5)
  from_manifest <- ifelse(listed, "its checksum is not the one in the manifest",
                          if (has_manifest) "the manifest does not list it" else "the site sent no manifest that can be read")
  reason <- rep("", length(status))
  reason[status == "missing"] <- ifelse(listed, "listed in the manifest, not in the folder", "not in the folder")[status == "missing"]
  changed <- status == "checksum differs"
  reason[changed] <- paste0("not the file that the site's run wrote: ", from_manifest[changed], review[changed])
  unverified <- status == "not verified"
  reason[unverified] <- paste0("nothing shows that this is the file of the site's run: ", from_manifest[unverified], review[unverified])
  accepted <- status == "accepted by checksum"
  reason[accepted] <- paste0("its md5 is in ACCEPTED_CHECKSUMS, although ", from_manifest[accepted])
  refused <- status == "refused"
  reason[refused] <- ifelse(private != "", paste("not read. It has a column that identifies a patient or holds a date and time:", private),
                            "not read. Its extension is that of a file of raw data")[refused]
  reason
}

# The files of one site: each expected file, and any other file that is missing, changed, not verified or refused.
#   received              in the folder, with the checksum of the manifest
#   missing               not in the folder
#   checksum differs      in the folder, and not the file that the site's run wrote
#   not verified          in the folder, and the manifest does not list it, or there is no manifest that can be read
#   accepted by checksum  changed or not verified, with an md5 that is in `accepted_checksums`
#   refused               a CSV file with a forbidden column, or a file of raw data. It is never read
# The guard fails closed: only "received" and "accepted by checksum" files are used.
# The checksums follow the manifest checks of CLIF-culture-practices/utils/pooling.R of the CLIF consortium.
check_files <- function(folder, site, expected_files, manifest, accepted_checksums = character(0)) {
  in_manifest <- if (is.null(manifest)) character(0) else manifest$file
  in_folder <- setdiff(list.files(folder, recursive = TRUE), paste0(site, "_shared_files_manifest.csv"))
  expected <- gsub("{site}", site, expected_files, fixed = TRUE)
  files <- union(expected, union(in_manifest, in_folder))
  here <- files %in% in_folder
  listed <- files %in% in_manifest
  md5_now <- rep(NA_character_, length(files))
  md5_now[here] <- unname(tools::md5sum(file.path(folder, files[here])))
  md5_listed <- if (is.null(manifest)) rep(NA_character_, length(files)) else manifest$md5[match(files, in_manifest)]
  same <- here & !is.na(md5_listed) & tolower(md5_listed) == tolower(md5_now)
  is_csv <- here & grepl("[.]csv$", files, ignore.case = TRUE)
  private <- rep("", length(files))
  private[is_csv] <- vapply(file.path(folder, files[is_csv]), function(path) paste(private_columns(csv_columns(path)), collapse = ", "), "")
  refused <- here & (private != "" | is_raw_data(files))
  accepted <- here & !same & md5_now %in% accepted_checksums

  status <- ifelse(!here, "missing", ifelse(refused, "refused", ifelse(same, "received", ifelse(accepted, "accepted by checksum",
                   ifelse(listed, "checksum differs", "not verified")))))
  item <- files
  item[match(expected, files)] <- expected_files         # the same name at every site
  rows <- data.frame(site = site, kind = "file", item = item, status = status,
                     reason = file_reason(status, !is.null(manifest), listed, private, md5_now), stringsAsFactors = FALSE)
  rows[files %in% expected | status != "received", ]
}

# The site itself: does it have a manifest that can be read, and is its definitions version the expected one?
# A site with another version applies other rules, so its results answer another question. A site without
# any version cannot be compared, and is set aside as well.
# CLIF-HROHCA/code/post_processing/pool_aim2.R of the CLIF consortium stops when the versions of the sites
# differ. Here the site with the other version is set aside and named, and the other sites are pooled.
check_site <- function(folder, site, manifest, version, expected_version) {
  commit <- metadata_field(folder, site, "git_commit")
  same <- !is.na(version) & version == expected_version
  no_manifest <- if (is.na(manifest$problem)) "no <site>_shared_files_manifest.csv in the folder" else manifest$problem
  run <- run_of_site(manifest$table)
  data.frame(site = site, kind = "site", item = c("manifest", "definitions_version", "code_commit", "run_status", "uncommitted_changes"),
             status = c(if (!is.null(manifest$table)) "received" else if (is.na(manifest$problem)) "missing" else "not usable",
                        if (is.na(version)) "missing" else if (same) "received" else "version differs",
                        if (is.na(commit)) "missing" else "received", run$status, "received"),
             reason = c(if (!is.null(manifest$table)) "" else no_manifest,
                        if (is.na(version)) "no definitions version in the manifest or the metadata"
                        else if (same) version else paste0(version, "; expected ", expected_version),
                        if (is.na(commit)) "no commit in export_metadata: the site ran without git" else commit, run$reason, run$uncommitted),
             stringsAsFactors = FALSE)
}

# What the manifest says about the site's run: whether every step ended, and whether the code had changes that
# were not committed. A run that was not complete is set aside. A manifest of an earlier version says neither.
run_of_site <- function(manifest) {
  said <- unique(na.omit(manifest$run_status))
  changes <- unique(na.omit(manifest$uncommitted_changes))
  uncommitted <- if (length(changes)) tolower(changes[1]) else "not recorded"
  if (!length(said)) return(list(status = "missing", reason = "the manifest does not say whether the run was complete", uncommitted = uncommitted))
  if (all(said == "complete")) return(list(status = "received", reason = "complete", uncommitted = uncommitted))
  list(status = "run not complete", reason = paste(said, collapse = "; "), uncommitted = uncommitted)
}

# The checksums of the expected files that a site has, in one text. "" for a site without any of them.
expected_content <- function(folder, site, expected_files) {
  paths <- site_file(folder, site, expected_files)
  here <- file.exists(paths)
  paste(expected_files[here], unname(tools::md5sum(paths[here])), collapse = "|")
}

# For each site, the other sites whose expected files are the same, byte for byte: one site sent under two names.
# "" for a site that shares its content with nobody.
same_content <- function(sites, expected_files) {
  content <- vapply(seq_len(nrow(sites)), function(i) expected_content(sites$folder[i], sites$site[i], expected_files), "")
  vapply(seq_len(nrow(sites)), function(i) {
    paste(sites$site[content == content[i] & content != "" & sites$site != sites$site[i]], collapse = ", ")
  }, "")
}

# One row per site that says whether its content is its own.
content_rows <- function(sites, expected_files) {
  twins <- same_content(sites, expected_files)
  data.frame(site = sites$site, kind = "site", item = "content", status = ifelse(twins == "", "received", "same content"),
             reason = ifelse(twins == "", "", paste("the expected files are the same, byte for byte, as those of:", twins)),
             stringsAsFactors = FALSE)
}

# Every site by every expected file, with its status and the reason: the first part of the disposition table.
#   expected_version    NULL takes the version that more than half of the sites have, and stops when there is none
#   expected_sites      the sites of the study. One without a folder gets a row: a missing folder is not a site without results
#   accepted_checksums  the md5 of each changed or unlisted file that was reviewed and may be used
check_sites <- function(sites, expected_files, expected_version = NULL, expected_sites = NULL, accepted_checksums = character(0)) {
  manifests <- lapply(seq_len(nrow(sites)), function(i) read_manifest(sites$folder[i], sites$site[i]))
  versions <- vapply(seq_len(nrow(sites)), function(i) site_version(sites$folder[i], sites$site[i], manifests[[i]]$table), character(1))
  if (is.null(expected_version)) expected_version <- majority(versions)
  if (is.na(expected_version)) stop("No definitions version is that of more than half of the sites: set EXPECTED_DEFINITIONS_VERSION")
  content <- content_rows(sites, expected_files)
  rows <- list()
  for (i in seq_len(nrow(sites))) {
    rows[[length(rows) + 1]] <- check_site(sites$folder[i], sites$site[i], manifests[[i]], versions[i], expected_version)
    rows[[length(rows) + 1]] <- content[i, ]
    rows[[length(rows) + 1]] <- check_files(sites$folder[i], sites$site[i], expected_files, manifests[[i]]$table, accepted_checksums)
  }
  absent <- setdiff(expected_sites, sites$site)
  if (length(absent)) rows[[length(rows) + 1]] <- data.frame(site = absent, kind = "site", item = "folder", status = "missing",
                                                            reason = "no folder received from this site", stringsAsFactors = FALSE)
  bind_rows(rows)
}

# The rows of the disposition table for the sub-folders that are not the folder of a site.
folder_rows <- function(others) {
  n <- nrow(others)
  data.frame(site = others$folder, kind = rep("site", n), item = rep("folder", n), status = rep("not a shared folder", n),
             reason = others$reason, stringsAsFactors = FALSE)
}

# What the comparison of the hospital rows with the site row makes of one definition.
sum_problem <- function(has_site_row, has_hospital_rows, unknown, hidden, different) {
  ifelse(!has_site_row, "no site row", ifelse(!has_hospital_rows, "no hospital row", ifelse(unknown, "a cell that is not known",
         ifelse(hidden, "not compared", ifelse(different, "the hospital rows do not add up to the site row", "")))))
}

# The status of one site from the problems of its definitions, and the reason in words.
sum_status <- function(problem, where) {
  not_compared <- problem == "not compared"
  wrong <- problem != "" & !not_compared
  status <- if (any(problem %in% c("no site row", "a cell that is not known"))) "cannot be checked" else if (any(wrong)) "does not add up" else "received"
  hidden <- if (any(not_compared)) paste(sum(not_compared), "of", length(problem), "definitions not compared with the site row: a cell is hidden")
  found <- if (any(wrong)) paste0(problem[wrong], " for: ", where[wrong])
  data.frame(status = status, reason = paste(c(found, hidden), collapse = "; "), stringsAsFactors = FALSE)
}

# The sites whose hospital rows do not add up to their site row, cannot be compared with it, or were compared in part.
# No row for a site whose definitions were all compared and add up.
#   by_hospital  one row per site, hospital and key, with the columns to add up
#   by_site      one row per site and key, with the same columns
#   "does not add up"    a difference. The file is set aside
#   "cannot be checked"  hospital rows without a row of their site, or a cell that was never known. The check fails
#                        closed: nothing shows that these add up, so the file is set aside
#   "received"           a site hides its small counts, so a hidden cell is normal. That definition is not compared,
#                        the reason says how many were not, and the file is used
# Adapted from 021_vasoactive-epi/code_for_pooled_data/00_pool_load.R of the CLIF consortium (hospital rows sum to the site total).
hospital_sum_problems <- function(by_hospital, by_site, keys, columns) {
  by_hospital$hidden_here <- any_hidden(by_hospital, columns)
  by_hospital$unknown_here <- rowSums(is.na(by_hospital[columns])) > 0 & !by_hospital$hidden_here
  added <- by_hospital %>%
    group_by(across(all_of(c("site", keys)))) %>%
    summarise(across(all_of(columns), sum), hidden_hospital = any(hidden_here), unknown_hospital = any(unknown_here), hospital_rows = TRUE, .groups = "drop")
  hidden_site <- any_hidden(by_site, columns)
  site_rows <- cbind(by_site[c("site", keys, columns)], hidden_site = hidden_site,
                     unknown_site = rowSums(is.na(by_site[columns])) > 0 & !hidden_site, site_row = rep(TRUE, nrow(by_site)))
  both <- merge(as.data.frame(added), site_rows, by = c("site", keys), all = TRUE, suffixes = c("_hospitals", "_site"))
  both <- both[both$site %in% by_hospital$site, ]
  from_hospitals <- both[paste0(columns, "_hospitals")]
  from_site <- both[paste0(columns, "_site")]
  both$problem <- sum_problem(both$site_row %in% TRUE, both$hospital_rows %in% TRUE, both$unknown_hospital %in% TRUE | both$unknown_site %in% TRUE,
                              both$hidden_hospital %in% TRUE | both$hidden_site %in% TRUE, rowSums(from_hospitals != from_site, na.rm = TRUE) > 0)
  both$where <- do.call(paste, both[keys])
  problems <- both %>%
    group_by(site) %>%
    summarise(sum_status(problem, where), .groups = "drop") %>%
    as.data.frame()
  problems[problems$reason != "", ]
}

# Runs a check that gives the sites with a problem. When the check itself fails, every site has the problem:
# a check that could not run has not shown that anything adds up.
fail_closed <- function(sites, check) {
  tryCatch(check(), error = function(e) {
    data.frame(site = sites, status = rep("cannot be checked", length(sites)),
               reason = rep(paste("the check itself failed:", conditionMessage(e)), length(sites)), stringsAsFactors = FALSE)
  })
}

# Gives one file a new status, or a reason beside its status, at the sites named, in the table of check_sites().
# A file that was already missing, refused or not verified keeps that status.
mark_file <- function(checked, item, sites, status, reason) {
  status <- rep_len(status, length(sites))
  rows <- which(checked$kind == "file" & checked$item == item & checked$site %in% sites & checked$status %in% c("received", "accepted by checksum"))
  checked$reason[rows] <- reason[match(checked$site[rows], sites)]
  checked$status[rows] <- status[match(checked$site[rows], sites)]
  checked
}

# Why the rows of one kind of file are set aside at each site, or NA for a site whose rows can be used.
#   the file      any status but "received" and "accepted by checksum" (a missing file has no rows to set aside)
#   the site      it sent the content of another site, its run was not complete, it has another definitions
#                 version, or it has none
set_aside <- function(sites, pattern, checked, use_other_versions = FALSE) {
  status_of <- function(kind, item) {
    rows <- checked[checked$kind == kind & checked$item == item, ]
    rows$status[match(sites, rows$site)]
  }
  file_status <- status_of("file", pattern)
  why <- ifelse(file_status %in% c("received", "accepted by checksum", "missing"), NA_character_, file_status)
  open <- is.na(why)
  why[open & status_of("site", "content") %in% "same content"] <- "same content"
  why[is.na(why) & status_of("site", "run_status") %in% "run not complete"] <- "run not complete"
  if (use_other_versions) return(why)
  version <- status_of("site", "definitions_version")
  why[is.na(why) & version %in% "version differs"] <- "version differs"
  why[is.na(why) & version %in% "missing"] <- "version not known"
  why
}

# ---- 5. the models of the sites: which rows can be pooled -----------------------------------

# The sites of one model that do not have what more than half of its sites have, with the reason.
# `rows` are the row numbers still in question, `values` the value of each row of the table, `what` its name in words.
# Returns the rows that share the majority value in `keep`, and the reason of each other row in `problem`.
against_majority <- function(rows, values, what) {
  common <- majority(values[rows])
  if (is.na(common)) return(list(keep = integer(0), left = rows, problem = paste0("the sites have no ", what, " that most sites have")))
  others <- rows[!values[rows] %in% common]
  list(keep = setdiff(rows, others), left = others, problem = paste0(what, " is not that of most sites"))
}

# The covariates in a text such as "age; sex; icu_other".
covariates_in <- function(text) if (is.na(text) || text == "") character(0) else strsplit(text, "; ", fixed = TRUE)[[1]]

# Why a site may drop a covariate and still estimate the same quantity: fewer than 10 of its patients are in the
# smaller group of a 0/1 covariate, or it has one value only. Adjusting for a covariate that (almost) nobody
# has changes nothing. These are the reasons that the sites write into covariate_checks.
HARMLESS_DROPS <- c("fewer than 10 patients" = "fewer than 10 patients", "one value only" = "one value only")

# What became of the covariates that one site asked for and did not use, in one model.
#   note     the covariates dropped for a harmless reason, in words
#   problem  the covariates dropped for another reason, or that no row of the site's checks explains; NA when there are none
dropped_covariates <- function(site, model, requested, used, checks) {
  dropped <- setdiff(covariates_in(requested), covariates_in(used))
  of_model <- if (is.null(checks)) NULL else checks[checks$site %in% site & checks$model %in% model & checks$action %in% "dropped", ]
  why <- if (is.null(of_model)) rep(NA_character_, length(dropped)) else of_model$reason[match(dropped, of_model$covariate)]
  harmless <- vapply(names(HARMLESS_DROPS), function(reason) grepl(reason, why, fixed = TRUE), logical(length(dropped)))
  harmless <- matrix(harmless, nrow = length(dropped), ncol = length(HARMLESS_DROPS))
  notes <- vapply(seq_along(HARMLESS_DROPS), function(i) {
    if (any(harmless[, i])) paste0("dropped at the site, ", HARMLESS_DROPS[[i]], ": ", paste(dropped[harmless[, i]], collapse = ", ")) else ""
  }, "")
  harmless_names <- dropped[rowSums(harmless) > 0]
  unexplained <- dropped[rowSums(harmless) == 0]
  list(note = paste(notes[notes != ""], collapse = "; "),
       harmless = harmless_names,
       problem = if (length(unexplained)) paste("a covariate was dropped for another reason than too few patients:", paste(unexplained, collapse = ", ")) else NA_character_)
}

# Dropping a sparse ICU indicator merges that type into the site's recorded icu_type reference ("medical+neuro").
# Strip only ICU types explained by HARMLESS_DROPS so sites with medical ICU still match the majority while sites
# lacking medical ICU (e.g., "surgical") or with unexplained drops remain distinct.
comparable_reference_levels <- function(reference, harmless_dropped) {
  if (is.na(reference) || reference == "") return(reference)
  dropped_icu <- sub("^icu_", "", harmless_dropped[startsWith(harmless_dropped, "icu_")])
  if (!length(dropped_icu)) return(reference)
  parts <- strsplit(reference, "; ", fixed = TRUE)[[1]]
  normalized <- vapply(parts, function(part) {
    if (!startsWith(part, "icu_type=")) return(part)
    types <- strsplit(substring(part, nchar("icu_type=") + 1), "+", fixed = TRUE)[[1]]
    kept <- setdiff(types, dropped_icu)
    if (!length(kept)) part else paste0("icu_type=", paste(kept, collapse = "+"))
  }, character(1), USE.NAMES = FALSE)
  paste(normalized, collapse = "; ")
}

# For each model, what more than half of its fitted sites have, and the sites that differ: the model family,
# the definition of the outcome, and the covariates that the site asked for, with their reference levels.
#   `problem` says why a site's model is left out. `note` says what differs when it is pooled anyway.
#   `covariates_differ` marks a site that has the family and the outcome of most sites and other covariates:
#   the sensitivity estimate over all such sites takes it in (the columns all_sites_ of pool_ratios()).
# A site that dropped a covariate which (almost) none of its patients have is not another specification
# (dropped_covariates()): `checks` holds the sites' covariate_checks, which say why each covariate was dropped.
# Without the column covariates_requested, the covariates that a site used are taken as what it asked for.
# Estimates of different families (an odds ratio and a rate ratio) or of different outcomes never share one pool.
# Without a majority nothing is the reference, and no site of that model is pooled.
compare_specifications <- function(specs, require_same_covariates = TRUE, checks = NULL) {
  if (!"covariates_requested" %in% names(specs)) specs$covariates_requested <- specs$covariates_used
  dropped_all <- lapply(seq_len(nrow(specs)), function(i)
    dropped_covariates(specs$site[i], specs$model[i], specs$covariates_requested[i], specs$covariates_used[i], checks))
  comparable_refs <- mapply(comparable_reference_levels, specs$reference_levels, lapply(dropped_all, `[[`, "harmless"), USE.NAMES = FALSE)
  specs$covariate_set <- paste(specs$covariates_requested, comparable_refs, sep = " | ")
  specs$problem <- NA_character_
  specs$note <- ""
  specs$covariates_differ <- FALSE
  differs <- function(rows, text) {
    specs$covariates_differ[rows] <<- TRUE
    if (require_same_covariates) specs$problem[rows] <<- text else specs$note[rows] <<- text
  }
  for (model in unique(specs$model)) {
    rows <- which(specs$model == model & specs$status %in% "fitted")
    if (!length(rows)) next
    family <- against_majority(rows, specs$family, "model family")
    specs$problem[family$left] <- paste0(family$problem, ": ", specs$family[family$left])
    rows <- family$keep
    if ("outcome_definition" %in% names(specs) && length(rows)) {
      outcome <- against_majority(rows, specs$outcome_definition, "outcome definition")
      specs$problem[outcome$left] <- paste0(outcome$problem, ": ", specs$outcome_definition[outcome$left])
      rows <- outcome$keep
    }
    if (!length(rows)) next
    covariates <- against_majority(rows, specs$covariate_set, "covariates and reference levels")
    differs(covariates$left, covariates$problem)
    for (row in covariates$keep) {
      dropped <- dropped_all[[row]]
      specs$note[row] <- dropped$note
      if (!is.na(dropped$problem)) differs(row, dropped$problem)
    }
  }
  specs[intersect(c("site", "model", "family", "status", "problem", "note", "covariates_differ"), names(specs))]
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

# The SAT and SBT rows of a coefficient table: the exposures, excluding eligibility adjustment covariates.
exposure_rows <- function(coefficients)
  coefficients[grepl("^S[AB]T_", coefficients$term) & !grepl("^S[AB]T_elig", coefficients$term), , drop = FALSE]

# A site's limits span at least this many standard errors on each side when the standard error is on the log
# scale: 1.96, or more after Rubin's rules with few copies. A clearly smaller factor means that the standard
# error is on another scale. There is no upper limit, because that factor can be large.
MIN_LIMIT_FACTOR <- 1.9

# How many standard errors the limits of each row span on each side, on the log scale. NA when it cannot be computed.
limit_factor <- function(rows) {
  if (!all(c("conf.low", "conf.high") %in% names(rows))) return(rep(NA_real_, nrow(rows)))
  suppressWarnings((log(rows$conf.high) - log(rows$conf.low)) / (2 * rows$std.error))
}

# Gives each coefficient row a status and a reason. Only rows with the status "received" are pooled.
#   aside           why the whole row is set aside (set_aside()), or NA
#   specifications  compare_specifications(). A model without a row there cannot be compared, so it is left out
# A row without an estimate is "not fitted": it is never pooled and never counted as zero.
# A row that is pooled carries the note of its specification as its reason, for example a dropped covariate.
# A row is "not usable" when its numbers are not on the scale they should be: `estimate` is a ratio,
# `log_estimate` its log, and `std.error` the standard error of that log.
row_status <- function(rows, aside = rep(NA_character_, nrow(rows)), specifications = NULL) {
  spec <- match(paste(rows$site, rows$model), paste(specifications$site, specifications$model))
  problem <- if (is.null(specifications)) rep("no model_specs file: the specification cannot be compared", nrow(rows))
             else ifelse(is.na(spec), "no row in model_specs: the specification cannot be compared", specifications$problem[spec])
  empty <- is.na(rows$estimate) | is.na(rows$log_estimate) | is.na(rows$std.error)
  not_positive <- !empty & !(is.finite(rows$std.error) & rows$std.error > 0 & is.finite(rows$log_estimate))
  is_the_log <- rows$estimate > 0 & abs(suppressWarnings(log(rows$estimate)) - rows$log_estimate) <= 1e-4
  other_scale <- !empty & !not_positive & !(is_the_log %in% TRUE)
  factor <- limit_factor(rows)
  wide_error <- !empty & !not_positive & !other_scale & is.finite(factor) & factor < MIN_LIMIT_FACTOR
  said <- if ("warnings" %in% names(rows)) rows$warnings else rep(NA_character_, nrow(rows))

  rows$status <- "received"
  rows$reason <- if ("note" %in% names(specifications)) ifelse(is.na(spec), "", specifications$note[spec]) else ""
  mark <- function(which, status, reason) {
    which <- which & rows$status == "received"
    rows$status[which] <<- status[which]
    rows$reason[which] <<- reason[which]
  }
  n <- nrow(rows)
  of_site <- c("version differs" = "the site has another definitions version", "version not known" = "the site has no definitions version",
               "same content" = "another site sent the same content", "run not complete" = "the site's run was not complete")
  mark(!is.na(aside), aside, ifelse(aside %in% names(of_site), of_site[aside], "the file of this model is set aside: see its row in this table"))
  mark(empty, rep("not fitted", n), ifelse(is.na(said), "no estimate", said))
  mark(not_positive, rep("not usable", n), rep("the standard error is not a positive number", n))
  mark(other_scale, rep("not usable", n), rep("log_estimate is not the log of estimate", n))
  mark(wide_error, rep("not usable", n), rep("the standard error is too large for the limits, so it is not the standard error of the log", n))
  mark(!is.na(problem), rep("specification differs", n), problem)
  differ <- if ("covariates_differ" %in% names(specifications)) specifications$covariates_differ[spec] %in% TRUE else rep(FALSE, n)
  rows$other_covariates <- rows$status == "specification differs" & differ       # left out for its covariates only
  rows
}

# The status of one model at one site, from its rows.
model_status <- function(rows) {
  if (!nrow(rows)) return(c("missing", "no row for this model in the files that can be read"))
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

# ---- 6. the random-effects model of the site estimates --------------------------------------

# What the pooling needs to know. The values come from the settings of combine_sites.R.
#   method      how the variance between the sites is estimated: an estimator of metafor::rma.uni, "REML"
#   interval    the test of metafor::rma.uni: "adhoc", "knha" or "z"
#   prediction  "metafor" or "Riley": the degrees of freedom of the prediction interval
#   bayes_tau_scale  the scale of the half-normal prior of the Bayesian sensitivity (bayes_pool()); NA leaves it out
#   cores       how many cores the Bayesian sensitivity may use
pooling_settings <- function(method = "REML", interval = "adhoc", prediction = "metafor", min_sites_for_prediction = 3,
                             level = 0.95, bayes_tau_scale = NA, cores = 1) {
  list(method = method, interval = interval, prediction = prediction,
       min_sites_for_prediction = min_sites_for_prediction, level = level, bayes_tau_scale = bayes_tau_scale, cores = cores)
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

# One site with an estimate: its own estimate, not pooled. At the 95% level it keeps the limits that the site
# computed, which allow for its multiple imputation. At another level the site's limits do not apply, so the
# limits are normal ones from its standard error. The note says which.
single_site <- function(estimate, std_error, low, high, level) {
  percent <- paste0(100 * level, "%")
  own_limits <- !is.null(low) && !is.null(high) && isTRUE(all.equal(level, 0.95))
  z <- qnorm(1 - (1 - level) / 2)
  summary <- no_pool(1, if (own_limits) "one site: its own estimate and its own 95% limits, not pooled"
                        else paste0("one site: its own estimate, not pooled, with normal ", percent, " limits from its standard error"))
  summary$estimate <- estimate
  summary$std.error <- std_error
  summary$conf.low <- if (own_limits) low else estimate - z * std_error
  summary$conf.high <- if (own_limits) high else estimate + z * std_error
  summary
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
# never counted as zero. With one site left, the answer is that site's estimate, marked as not pooled (single_site()).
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
    units$weight[use] <- 100
    return(list(summary = single_site(estimate[use], std_error[use], low[use], high[use], settings$level), units = units))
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

# Sensitivity: a Bayesian random-effects model of the same estimates, with the package bayesmeta.
#   The standard deviation between the sites (tau, on the log scale) has a half-normal prior with the scale given:
#   with 0.5, a tau above 1 is held to be unlikely. The mean has a flat prior.
#   `estimate` is the posterior median, `conf.low` and `conf.high` the central credible interval (equal tails),
#   which stays the same interval when it is turned into a ratio. `tau` is the posterior median of tau.
# The posterior is computed by numerical integration, not simulated, so every run gives the same numbers.
# With few sites the Hartung-Knapp interval is very wide, and this is then the row to read.
# `scale` NA leaves it out. Without the package the numbers are empty and `note` says so: no other method takes its place.
bayes_pool <- function(estimate, std_error, scale, level, installed = requireNamespace("bayesmeta", quietly = TRUE)) {
  empty <- function(note) list(estimate = NA_real_, conf.low = NA_real_, conf.high = NA_real_, tau = NA_real_, note = note)
  if (is.na(scale) || length(estimate) < 2) return(empty(""))
  if (!installed) return(empty("bayesmeta is not installed: the Bayesian columns are empty"))
  fit <- tryCatch(bayesmeta::bayesmeta(y = estimate, sigma = std_error, tau.prior = function(tau) bayesmeta::dhalfnormal(tau, scale = scale),
                                       interval.type = "central"), error = function(e) e)
  if (inherits(fit, "error")) return(empty(paste("the Bayesian model failed:", conditionMessage(fit))))
  limits <- as.numeric(fit$post.interval(mu.level = level, method = "central"))
  list(estimate = fit$qposterior(mu.p = 0.5), conf.low = limits[1], conf.high = limits[2], tau = fit$qposterior(tau.p = 0.5), note = "")
}

# Sensitivity: leaving one site out in turn. One row per site: the pooled estimate of the other sites, with the
# same model. It shows whether one site carries the result. From three sites on; with fewer there is no row.
# metafor::leave1out() fits the model again without each site: a test compares it with a fit of the other sites.
leave_one_out <- function(estimate, std_error, unit, settings) {
  use <- is.finite(estimate) & is.finite(std_error) & std_error > 0
  if (sum(use) < 3) return(data.frame(site_left_out = character(0), n_sites = numeric(0), estimate = numeric(0), conf.low = numeric(0),
                                      conf.high = numeric(0), tau2 = numeric(0), stringsAsFactors = FALSE))
  left <- as.data.frame(metafor::leave1out(fit_random_effects(estimate[use], std_error[use], settings)$fit))
  data.frame(site_left_out = unit[use], n_sites = sum(use) - 1, estimate = left$estimate, conf.low = left$ci.lb, conf.high = left$ci.ub,
             tau2 = left$tau2, stringsAsFactors = FALSE)
}

# The same for every group of a coefficient table, as ratios. `by_site` is that of pool_ratios(): the sites
# that were used in a pooled estimate are the ones left out in turn.
leave_one_out_ratios <- function(by_site, keys, settings) {
  used <- by_site[by_site$used, ]
  group <- do.call(paste, c(used[keys], sep = "\r"))
  one_group <- function(id) {
    part <- used[group == id, ]
    left <- leave_one_out(part$log_estimate, part$std.error, part$site, settings)
    if (!nrow(left)) return(NULL)
    data.frame(part[rep(1, nrow(left)), keys, drop = FALSE], site_left_out = left$site_left_out, n_sites = left$n_sites,
               estimate = exp(left$estimate), conf.low = exp(left$conf.low), conf.high = exp(left$conf.high), tau2 = left$tau2,
               row.names = NULL, stringsAsFactors = FALSE)
  }
  left <- bind_rows(lapply(unique(group), one_group))
  if (nrow(left)) return(left)
  data.frame(used[0, keys, drop = FALSE], site_left_out = character(0), n_sites = numeric(0), estimate = numeric(0), conf.low = numeric(0),
             conf.high = numeric(0), tau2 = numeric(0), stringsAsFactors = FALSE)
}

# Sensitivity: the pooled estimate over all sites with the model family and the outcome of most sites, whatever
# their covariates. The main estimate leaves out a site with other covariates, because a ratio adjusted for
# other covariates does not estimate the same quantity. This one shows what those sites would change.
# When no site was left out for its covariates it is the main estimate.
all_sites_pool <- function(part, main, settings, pool_one) {
  if (!any(part$other_covariates %in% TRUE)) return(main)
  wider <- part$status == "received" | part$other_covariates %in% TRUE
  tryCatch(pool_one(part$log_estimate, part$std.error, part$site, usable = wider, reason = part$reason,
                    low = log(part$conf.low), high = log(part$conf.high), settings = settings)$summary,
           error = function(e) no_pool(0, conditionMessage(e)))
}

# The rows of a site that has several rows in one group are not used: two rows of one site are not two sites.
without_repeated_sites <- function(part) {
  repeated <- part$site %in% part$site[duplicated(part$site)] & part$status == "received"
  part$status[repeated] <- "not usable"
  part$reason[repeated] <- "several rows of this site for one model and term"
  part
}

# The answer for a group whose pooling failed: an empty row with the message, and no site used.
failed_pool <- function(part, message) {
  units <- data.frame(unit = part$site, used = FALSE, weight = NA_real_,
                      left_out_because = ifelse(part$status == "received", "the pooling of this group failed", part$reason), stringsAsFactors = FALSE)
  list(summary = no_pool(0, paste("the pooling of this group failed:", message)), units = units)
}

# Runs a function for each item, on several cores where the system can start copies of itself (not on Windows).
# The answers are those of one core: nothing that is run this way draws random numbers.
on_cores <- function(items, run_one, cores = 1) {
  if (cores > 1 && .Platform$OS.type != "windows") parallel::mclapply(items, run_one, mc.cores = cores) else lapply(items, run_one)
}

# The main pooled estimate of one group, and the one over all sites whatever their covariates.
# A group that cannot be pooled gives an empty answer with the message.
pool_group <- function(part, settings, pool_one) {
  main <- tryCatch(pool_one(part$log_estimate, part$std.error, part$site, usable = part$status == "received",
                            reason = part$reason, low = log(part$conf.low), high = log(part$conf.high), settings = settings),
                   error = function(e) failed_pool(part, conditionMessage(e)))
  list(summary = main$summary, units = main$units, everyone = all_sites_pool(part, main$summary, settings, pool_one))
}

# The Bayesian sensitivity of one group, over the sites that its main estimate used.
bayes_of_group <- function(part, result, settings) {
  used <- result$units$used
  bayes_pool(part$log_estimate[used], part$std.error[used], settings$bayes_tau_scale, settings$level)
}

# The row of one group in the pooled table: the ratio with its limits, and the sensitivities beside it.
# The variance between the sites and the standard errors stay on the log scale.
pooled_row <- function(part, keys, result, bayes) {
  summary <- result$summary
  everyone <- result$everyone
  notes <- c(summary$note, bayes$note)
  data.frame(part[1, keys, drop = FALSE], n_sites_with_rows = length(unique(part$site)), n_sites = summary$n_units,
             sites = paste(part$site[result$units$used], collapse = "; "), pooled = summary$pooled,
             estimate = exp(summary$estimate), conf.low = exp(summary$conf.low), conf.high = exp(summary$conf.high),
             p.value = summary$p.value, log_estimate = summary$estimate, std.error = summary$std.error,
             summary[c("tau2", "i2", "i2.low", "i2.high", "q", "q_df", "q_p")],
             pi.low = exp(summary$pi.low), pi.high = exp(summary$pi.high),
             common_estimate = exp(summary$common_estimate), common_conf.low = exp(summary$common_conf.low),
             common_conf.high = exp(summary$common_conf.high),
             bayes_estimate = exp(bayes$estimate), bayes_conf.low = exp(bayes$conf.low), bayes_conf.high = exp(bayes$conf.high),
             bayes_tau = bayes$tau, all_sites_n = everyone$n_units, all_sites_estimate = exp(everyone$estimate),
             all_sites_conf.low = exp(everyone$conf.low), all_sites_conf.high = exp(everyone$conf.high),
             note = paste(notes[notes != ""], collapse = "; "), row.names = NULL, stringsAsFactors = FALSE)
}

# Pools the ratios of every group of rows of a coefficient table. `keys` name a group, for example model and term.
#   rows      one row per site and group, with log_estimate, std.error, conf.low, conf.high, and the `status` and
#             `reason` of row_status(): only "received" rows are pooled
#   pool_one  the function that pools one group. A test can give one that fails
# A group that cannot be pooled gives an empty row with the message, and the other groups are still pooled.
# Beside the main estimate stand three sensitivities: the common-effect estimate (common_), the Bayesian model
# (bayes_, bayes_pool()) and the estimate over all sites whatever their covariates (all_sites_, all_sites_pool()).
# The Bayesian model takes seconds for each group, so the groups are spread over `settings$cores` cores.
# Returns `pooled`, one row per group with the ratio and its limits, and `by_site`, the rows with `used`,
# `weight` (percent) and `left_out_because`.
pool_ratios <- function(rows, keys, settings, pool_one = pool_estimates) {
  group <- do.call(paste, c(rows[keys], sep = "\r"))
  parts <- lapply(unique(group), function(id) without_repeated_sites(rows[group == id, ]))
  results <- lapply(parts, pool_group, settings = settings, pool_one = pool_one)
  each <- seq_along(parts)
  bayes <- on_cores(each, function(i) bayes_of_group(parts[[i]], results[[i]], settings), settings$cores)
  pooled <- lapply(each, function(i) pooled_row(parts[[i]], keys, results[[i]], bayes[[i]]))
  by_site <- lapply(each, function(i) cbind(parts[[i]], results[[i]]$units[c("used", "weight", "left_out_because")]))
  list(pooled = bind_rows(pooled), by_site = bind_rows(by_site))
}

# Within-site contrast of signature-only vs flowsheet-only from each site's 4-group discordant model and exported
# covariance matrix (model_vcov_a345.csv): diff = b_sig_only - b_fs_only, var = V_ss + V_ff - 2 * V_sf.
# Returns rows in the same schema as `coefs` (model_role = "contrast_sig_vs_fs", term = "<TRIAL>_sig_only_vs_fs_only")
# so row_status() and pool_ratios() handle specification matching, aside propagation, and pooling uniformly.
discordant_contrasts <- function(coefs, vcov, vcov_aside = NULL) {
  four_grp <- coefs[coefs$model_role %in% "four_group", , drop = FALSE]
  if (!nrow(four_grp)) return(coefs[0, , drop = FALSE])
  groups <- unique(four_grp[c("site", "trial", "gate", "model")])
  vcov_sub <- if (!is.null(vcov) && nrow(vcov)) vcov[vcov$model %in% unique(groups$model), , drop = FALSE] else NULL
  v_entry <- function(sub_v, t1, t2) {
    if (is.null(sub_v) || !nrow(sub_v)) return(NA_real_)
    hit <- sub_v$covariance[(sub_v$term_1 == t1 & sub_v$term_2 == t2) | (sub_v$term_1 == t2 & sub_v$term_2 == t1)]
    if (length(hit) >= 1 && is.finite(hit[1])) as.numeric(hit[1]) else NA_real_
  }
  out <- lapply(seq_len(nrow(groups)), function(i) {
    g <- groups[i, ]
    rows <- four_grp[four_grp$site == g$site & four_grp$trial == g$trial &
                     four_grp$gate == g$gate & four_grp$model == g$model, , drop = FALSE]
    sig_term <- paste0(g$trial, "_sig_only")
    fs_term  <- paste0(g$trial, "_fs_only")
    r_sig <- rows[rows$term == sig_term, , drop = FALSE]
    r_fs  <- rows[rows$term == fs_term, , drop = FALSE]
    coef_aside <- if ("aside" %in% names(rows)) rows$aside[1] else NA_character_
    v_aside <- if (!is.null(vcov_aside) && g$site %in% names(vcov_aside)) unname(vcov_aside[[g$site]]) else NA_character_
    row_aside <- if (!is.na(coef_aside)) coef_aside else v_aside

    template <- rows[1, , drop = FALSE]
    template$model_role <- "contrast_sig_vs_fs"
    template$term <- paste0(g$trial, "_sig_only_vs_fs_only")
    template$aside <- row_aside
    template$estimate <- template$log_estimate <- template$std.error <- template$conf.low <- template$conf.high <- template$p.value <- NA_real_
    if ("statistic" %in% names(template)) template$statistic <- NA_real_
    template$warnings <- NA_character_

    if (nrow(r_sig) != 1L || nrow(r_fs) != 1L ||
        !is.finite(r_sig$log_estimate) || !is.finite(r_fs$log_estimate) ||
        !is.finite(r_sig$std.error) || !is.finite(r_fs$std.error)) {
      template$warnings <- "not estimable: sig_only or fs_only estimate missing"
      return(template)
    }
    sub_v <- if (!is.null(vcov_sub) && nrow(vcov_sub)) vcov_sub[vcov_sub$site == g$site & vcov_sub$model == g$model, , drop = FALSE] else NULL
    v_ss <- v_entry(sub_v, sig_term, sig_term)
    v_ff <- v_entry(sub_v, fs_term, fs_term)
    v_sf <- v_entry(sub_v, sig_term, fs_term)
    var_diff <- v_ss + v_ff - 2 * v_sf
    if (!is.finite(var_diff) || var_diff <= 0) {
      template$warnings <- "not estimable: covariance matrix missing or invalid"
      return(template)
    }
    diff <- r_sig$log_estimate - r_fs$log_estimate
    se <- sqrt(var_diff)
    z <- qnorm(0.975)
    template$log_estimate <- diff
    template$std.error <- se
    template$estimate <- exp(diff)
    template$conf.low <- exp(diff - z * se)
    template$conf.high <- exp(diff + z * se)
    template$p.value <- 2 * pnorm(-abs(diff / se))
    if ("statistic" %in% names(template)) template$statistic <- diff / se
    template
  })
  bind_rows(out)
}

# ---- 7. Table 1 -----------------------------------------------------------------------------

# The mean of all patients, from the mean and the number of patients of each site. A site with patients and
# no mean makes it unknown: the mean of the other sites is not the mean of all.
pooled_mean <- function(n, mean) {
  if (anyNA(n) || any(n > 0 & is.na(mean))) return(NA_real_)
  has <- n > 0
  if (!any(has)) return(NA_real_)
  sum(n[has] * mean[has]) / sum(n[has])
}

# The SD of all patients, from the mean, the SD and the number of patients of each site. It has two parts:
# the spread within the sites, and the spread of the site means around the pooled mean.
#
#   SD^2 = [ sum (n_i - 1) * SD_i^2  +  sum n_i * (mean_i - mean)^2 ] / (N - 1)
#
# This is the SD that all patients in one table would give. A site with one patient has no SD and adds only
# to the second part. When a site with patients gives no mean, or a larger site no SD, the pooled SD is not known: NA.
pooled_sd <- function(n, mean, sd) {
  if (anyNA(n) || any(n > 0 & is.na(mean))) return(NA_real_)
  has <- n > 0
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

# A number or its range as text: "412" when the two ends are the same, "412 to 428" otherwise.
range_text <- function(low, high, digits = 0) ifelse(abs(low - high) < 1e-9, fixed(low, digits), paste(fixed(low, digits), "to", fixed(high, digits)))

# The text cell of one Table 1 row, in the style of JAMA: "No. (%)" or "Mean (SD)". With a hidden count at a
# site the count and the percent are ranges: "412 to 428 (3.1 to 3.2)".
table1_cell <- function(kind, n_low, n_high, percent_low, percent_high, mean, sd, digits) {
  count <- paste0(range_text(n_low, n_high), " (", range_text(percent_low, percent_high, digits), ")")
  average <- paste0(fixed(mean, digits), " (", fixed(sd, digits), ")")
  known <- ifelse(kind == "categorical", !is.na(n_low) & !is.na(n_high) & !is.na(percent_low) & !is.na(percent_high), !is.na(mean) & !is.na(sd))
  ifelse(known, ifelse(kind == "categorical", count, average), "not available")
}

# The range of every hidden count of Table 1, site by site.
# A site hides a level of 1 to 10 patients, and a second level so that the first cannot be worked out. What the
# hidden levels of one site, variable and group hold together is known: the group, less the patients without a
# value, less the levels that are shown. With k hidden levels, each holds at least 1 and at most that remainder
# less the (k - 1) others. When the number without a value is hidden as well, it lies between 1 and 10, which
# widens the range. A count that was never known has no range: it stays unknown.
level_bounds <- function(table1) {
  is_level <- table1$kind == "categorical" & !is.na(table1$level)
  table1$n_is_hidden <- is_level & is_hidden(table1, "n")
  table1$missing_is_hidden <- is_hidden(table1, "n_missing")
  table1$is_level <- is_level
  table1 %>%
    group_by(site, variable, group) %>%
    mutate(shown = sum(n[is_level & !n_is_hidden]), hidden_levels = sum(n_is_hidden),
           missing_low = ifelse(missing_is_hidden, 1, n_missing),
           missing_high = ifelse(missing_is_hidden, pmin(10, n_group - shown - hidden_levels), n_missing),
           n_low = ifelse(n_is_hidden, 1, n),
           n_high = ifelse(n_is_hidden, n_group - missing_low - shown - (hidden_levels - 1), n)) %>%
    ungroup()
}

# The patients of each variable and group over all sites that report the variable: one n_group and one number
# without a value per site. A site reports a variable once for each of its levels, with the same two numbers.
# known_low and known_high are the patients with a value: a range when a site hid how many have none.
table1_denominators <- function(bounded) {
  bounded %>%
    distinct(site, variable, group, .keep_all = TRUE) %>%
    group_by(variable, group) %>%
    summarise(n_sites = n_distinct(site), sites = paste(sort(unique(site)), collapse = "; "),
              known_low = sum(n_group - missing_high), known_high = sum(n_group - missing_low),
              all_in_group = sum(n_group), without_value = sum(ifelse(missing_is_hidden, NA, n_missing)), .groups = "drop") %>%
    rename(n_group = all_in_group, n_missing = without_value)
}

# The columns of the medians when no site sent ranges: all empty.
no_medians <- function(pooled) {
  for (column in c("median", "median_low", "median_high", "q25", "q25_low", "q25_high", "q75", "q75_low", "q75_high")) pooled[[column]] <- NA_real_
  pooled$median_cell_kind <- NA_character_
  pooled$median_cell <- NA_character_
  pooled$median_n <- pooled$median_n_sites <- NA_real_
  pooled$median_note <- NA_character_
  pooled
}

# Puts the medians and quartiles from the ranges beside the rows of their variable and group. median_n, median_n_sites
# and median_note say whom they describe: a site with fewer than 11 patients in a group sends no count for it.
with_medians <- function(pooled, ranges, digits) {
  if (is.null(ranges)) return(no_medians(pooled))
  medians <- pool_ranges(ranges, digits)
  medians$scale <- NULL
  names(medians) <- sub("^(n|n_sites|note)$", "median_\\1", names(medians))
  as.data.frame(left_join(pooled, medians, by = c("variable", "group")))
}

# Pooled Table 1, one row per variable, level and group.
#   Counts add up. The denominator of a level holds every site that reports the variable, also a site without
#   that level: nobody there has it. A site without any value of a category adds to the denominators and has no row.
#   A hidden count has a range (level_bounds()), so one hidden level does not make the row of the whole study
#   unknown: n_low and n_high, percent_low and percent_high give the range, n and percent are filled when the
#   range is one point, and n_sites_hidden says how many sites hid the level.
#   The percent of a level is of the patients with a known value ("known values") or of all in the group ("all").
#   Means and SDs: pooled_mean() and pooled_sd().
#   Medians and quartiles come from `ranges`, the ranges of values that the sites send (pool_ranges()). The
#   medians of the sites themselves cannot be pooled.
# The sums follow CLIF-HROHCA/code/post_processing/pool_aim2.R and 021_vasoactive-epi/code_for_pooled_data/01_pool_table1.R
# of the CLIF consortium.
pool_table1 <- function(table1, percent_of = "known values", digits = 1, ranges = NULL) {
  stop_unless_counts(table1, c("n", "n_group", "n_missing"))
  bounded <- level_bounds(table1)
  has_row <- bounded$kind == "continuous" | !is.na(bounded$level)
  pooled <- bounded[has_row, ] %>%
    group_by(variable, kind, level, group) %>%
    summarise(mean_of_all = pooled_mean(n, mean), sd_of_all = pooled_sd(n, mean, sd), n_low = sum(n_low), n_high = sum(n_high),
              n_sites_hidden = sum(n_is_hidden), .groups = "drop") %>%
    rename(mean = mean_of_all, sd = sd_of_all) %>%
    left_join(table1_denominators(bounded), by = c("variable", "group"))
  pooled$n <- ifelse(pooled$n_low == pooled$n_high, pooled$n_low, NA_real_)
  all_patients <- percent_of != "known values"
  is_category <- pooled$kind == "categorical"
  pooled$percent_low <- ifelse(is_category, 100 * pooled$n_low / (if (all_patients) pooled$n_group else pooled$known_high), NA_real_)
  pooled$percent_high <- ifelse(is_category, 100 * pooled$n_high / (if (all_patients) pooled$n_group else pooled$known_low), NA_real_)
  pooled$percent <- ifelse(abs(pooled$percent_low - pooled$percent_high) < 1e-9, pooled$percent_low, NA_real_)
  pooled$cell_kind <- ifelse(is_category, "No. (%)", "Mean (SD)")
  pooled$cell <- table1_cell(pooled$kind, pooled$n_low, pooled$n_high, pooled$percent_low, pooled$percent_high, pooled$mean, pooled$sd, digits)
  # The rows keep the order of the sites' tables: variables, then levels, then groups.
  pooled <- pooled[order(match(pooled$variable, table1$variable), match(pooled$level, table1$level),
                         match(pooled$group, table1$group)), ]
  columns <- c("variable", "kind", "level", "group", "n_sites", "sites", "n_group", "n_missing", "n", "n_low", "n_high", "n_sites_hidden",
               "percent", "percent_low", "percent_high", "mean", "sd", "cell_kind", "cell")
  with_medians(as.data.frame(pooled[columns]), ranges, digits)
}

# ---- 8. shares: delivery and agreement ------------------------------------------------------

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

# Did glmer say, in any wording, that the fit did not converge?
did_not_converge <- function(said) any(grepl("converg", said, ignore.case = TRUE))

# How a row of the mixed model was made, in words: which interval is the main one, and whatever glmer said
# about a fit that is kept.
mixed_model_method <- function(said, has_profile = TRUE) {
  method <- paste0("binomial mixed model of the hospitals; main interval: t interval with (hospitals - 1) degrees of freedom; sensitivity: ",
                   if (has_profile) "profile likelihood interval" else "none, the profile likelihood failed")
  if (!length(said)) return(method)
  paste0(method, "; glmer said: ", paste(unique(said), collapse = " | "))
}

# The main interval of the share of the mixed model, on the logit scale:
#
#   logit +/- t(hospitals - 1) * standard error * sqrt(hospitals / (hospitals - 1))
#
# The Wald standard error of glmer takes the variance between hospitals as known, and its maximum-likelihood
# estimate is too low by about (hospitals - 1) / hospitals. The t distribution and the square root make up for
# both. In made-up studies with 5, 10 and 20 hospitals this interval covered the true share 93% to 97% of the
# time, where 95% is claimed; the profile likelihood interval 89% to 95% (README).
t_interval <- function(logit, std_error, hospitals, level = 0.95) {
  logit + c(-1, 1) * qt(1 - (1 - level) / 2, hospitals - 1) * std_error * sqrt(hospitals / (hospitals - 1))
}

# The limits of the variance between hospitals, the median odds ratio and the intraclass correlation, from the
# limits of the standard deviation between hospitals. A lower limit that the profile cannot find is the
# smallest value there can be: no variance, a median odds ratio of 1. Without an upper limit nothing is known.
variation_limits <- function(sd_limits) {
  if (is.na(sd_limits[2])) sd_limits <- c(NA_real_, NA_real_) else if (is.na(sd_limits[1])) sd_limits[1] <- 0
  tau2 <- sd_limits^2
  data.frame(tau2.low = tau2[1], tau2.high = tau2[2], median_odds_ratio.low = median_odds_ratio(tau2[1]),
             median_odds_ratio.high = median_odds_ratio(tau2[2]), icc.low = latent_icc(tau2[1]), icc.high = latent_icc(tau2[2]))
}

# The profile likelihood intervals of the mixed model: of the logit of the share, and of the standard deviation
# between hospitals. NA where the profile fails.
profile_limits <- function(fit, level) {
  profile <- tryCatch(suppressMessages(suppressWarnings(confint(fit, method = "profile", level = level, quiet = TRUE))), error = function(e) NULL)
  if (is.null(profile)) return(list(logit = c(NA_real_, NA_real_), sd = c(NA_real_, NA_real_)))
  list(logit = as.numeric(profile["(Intercept)", ]), sd = as.numeric(profile[".sig01", ]))
}

# A binomial mixed model on the counts of the hospitals: logit(share of a hospital) = mean + hospital effect,
# with hospital effects from a normal distribution with variance tau-squared. It works on the counts, so a
# hospital with a share of 0% or 100% needs no correction, and a small hospital counts for little.
#   share                  the share at a hospital with an average effect (the middle hospital), not the share of all days
#   conf.low, conf.high    the main interval: t_interval()
#   profile.low, .high     sensitivity: the profile likelihood interval. It does not allow for estimating the
#                          variance between hospitals, so it is too narrow with few hospitals
#   tau2, with its limits  the variance between hospitals on the logit scale. Its limits, and those of the median
#                          odds ratio and the intraclass correlation, come from the profile likelihood interval of
#                          the standard deviation between hospitals (variation_limits()). With fewer than 10
#                          hospitals they are somewhat too narrow
# The model takes the days of one patient as independent, which raises tau-squared, the median odds ratio and
# the intraclass correlation slightly. It is fitted from `min_hospitals` hospitals on.
# `fitted` is FALSE, with the reason in `why`, with fewer hospitals than that, when all have the same share,
# when the model fails or does not converge, or when it finds no variation between the hospitals.
# Adapted from 021_vasoactive-epi/code_for_pooled_data/03_pool_hospital_variation.R (the model, the median odds
# ratio and the intraclass correlation) and from
# CLIF_Proning_ICD10_Validation/code/result_aggregation/federated_sensitivity_metric_analysis.Rmd (the model on
# the cells of a 2x2 table and the profile likelihood interval) of the CLIF consortium.
hospital_model <- function(events, total, hospital, level = 0.95, min_hospitals = 5) {
  not_fitted <- function(why) list(fitted = FALSE, why = why)
  hospitals <- length(unique(hospital))
  if (hospitals < 2) return(not_fitted("fewer than two hospitals"))
  if (hospitals < min_hospitals) return(not_fitted(paste("fewer than", min_hospitals, "hospitals")))
  if (length(unique(events / total)) < 2) return(not_fitted("every hospital has the same share"))
  counts <- data.frame(hospital = factor(hospital), events = events, others = total - events)
  said <- character(0)
  keep <- function(condition) said <<- c(said, trimws(conditionMessage(condition)))
  fit <- tryCatch(withCallingHandlers(
    lme4::glmer(cbind(events, others) ~ 1 + (1 | hospital), data = counts, family = binomial,
                control = lme4::glmerControl(optimizer = "bobyqa")),
    warning = function(w) { keep(w); invokeRestart("muffleWarning") },
    message = function(m) { keep(m); invokeRestart("muffleMessage") }), error = function(e) e)
  if (inherits(fit, "error")) return(not_fitted(paste("the model failed:", conditionMessage(fit))))
  if (did_not_converge(said)) return(not_fitted(paste("the model did not converge:", paste(unique(said), collapse = " | "))))
  if (lme4::isSingular(fit)) return(not_fitted("the model finds no variation between the hospitals"))

  logit <- unname(lme4::fixef(fit)[1])
  main <- t_interval(logit, sqrt(as.numeric(vcov(fit)[1, 1])), hospitals, level)
  profile <- profile_limits(fit, level)
  tau2 <- as.data.frame(lme4::VarCorr(fit))$vcov[1]
  list(fitted = TRUE, share = plogis(logit), conf.low = plogis(main[1]), conf.high = plogis(main[2]),
       profile.low = plogis(profile$logit[1]), profile.high = plogis(profile$logit[2]), tau2 = tau2,
       variation = variation_limits(profile$sd), method = mixed_model_method(said, has_profile = !anyNA(profile$logit)))
}

# The columns of the variation between hospitals, in their order: each value with its limits.
variation_columns <- function(tau2, limits) {
  data.frame(tau2 = tau2, limits[c("tau2.low", "tau2.high")], median_odds_ratio = median_odds_ratio(tau2),
             limits[c("median_odds_ratio.low", "median_odds_ratio.high")], icc = latent_icc(tau2), limits[c("icc.low", "icc.high")])
}

# One row of pooled shares: the mixed model of the hospitals, or the summed counts when it cannot be fitted.
# `method` records which was used, and why. The interval of the summed counts takes the days as independent.
pooled_share <- function(rows, level, interval_method, min_hospitals) {
  events <- sum(rows$events)
  total <- sum(rows$total)
  model <- hospital_model(rows$events, rows$total, rows$hospital, level, min_hospitals)
  if (model$fitted) {
    return(data.frame(share_pooled = 100 * model$share, conf.low = 100 * model$conf.low, conf.high = 100 * model$conf.high,
                      profile.low = 100 * model$profile.low, profile.high = 100 * model$profile.high,
                      variation_columns(model$tau2, model$variation), method = model$method, stringsAsFactors = FALSE))
  }
  limits <- count_interval(events, total, level, interval_method)
  data.frame(share_pooled = 100 * events / total, conf.low = 100 * limits$conf.low, conf.high = 100 * limits$conf.high,
             profile.low = NA_real_, profile.high = NA_real_, variation_columns(NA_real_, variation_limits(c(NA_real_, NA_real_))),
             method = paste0("summed counts, ", interval_method, " interval: ", model$why,
                             ". The interval takes the days as independent and is too narrow"), stringsAsFactors = FALSE)
}

# The row of a group in which no hospital has a count that can be used.
no_share <- function() {
  data.frame(share_pooled = NA_real_, conf.low = NA_real_, conf.high = NA_real_, profile.low = NA_real_, profile.high = NA_real_,
             variation_columns(NA_real_, variation_limits(c(NA_real_, NA_real_))), method = "no hospital with counts that can be used",
             stringsAsFactors = FALSE)
}

# Stops when the counts of the shares cannot be right, or when one hospital stands twice in one group.
stop_unless_shares <- function(rows, group) {
  stop_unless_counts(rows, c("events", "total"))
  if (any(rows$events > rows$total, na.rm = TRUE)) stop("More events than the total in ", sum(rows$events > rows$total, na.rm = TRUE), " row(s)")
  twice <- duplicated(data.frame(group, rows$site, rows$hospital_id))
  if (any(twice)) stop("The same hospital twice in one group: ", paste(unique(hospital_label(rows$site, rows$hospital_id)[twice]), collapse = ", "))
}

# Pools a share (events among a total) over the hospitals of all sites, for every group named by `keys`.
#   share_overall   all events over the whole total: large hospitals count more
#   share_pooled    the binomial mixed model of the hospitals (hospital_model()), with its main interval (conf.),
#                   the profile likelihood interval as a sensitivity (profile.), and the variance between the
#                   hospitals, the median odds ratio and the intraclass correlation, each with its limits
#   hospital_min, _q1, _median, _q3, _max   how the hospitals with at least `min_total_for_range` in the denominator
#                                are spread. They are not weighted
#   n_hospitals_left_out         hospitals with an empty count. An empty count is not zero, so such a hospital is
#                                in no sum and in no model, and the row says how many there are
# A hospital without anything in the denominator has no share. It is not counted as left out.
# Returns `pooled` (one row per group, shares in percent) and `hospitals` (one row per hospital and group).
pool_shares <- function(rows, keys, level = 0.95, interval_method = "Wilson", min_total_for_range = 1, min_hospitals = 5) {
  group <- do.call(paste, c(rows[keys], sep = "\r"))
  stop_unless_shares(rows, group)
  rows$left_out <- is.na(rows$events) | is.na(rows$total)
  rows$has_share <- !rows$left_out & rows$total > 0
  rows$hospital <- hospital_label(rows$site, rows$hospital_id)
  rows$share <- ifelse(rows$has_share, 100 * rows$events / rows$total, NA_real_)
  limits <- count_interval(rows$events, rows$total, level, interval_method)
  rows$conf.low <- ifelse(rows$has_share, 100 * limits$conf.low, NA_real_)
  rows$conf.high <- ifelse(rows$has_share, 100 * limits$conf.high, NA_real_)
  rows$in_range <- rows$has_share & rows$total >= min_total_for_range

  one_group <- function(id) {
    everyone <- rows[group == id, ]
    part <- everyone[everyone$has_share, ]
    in_range <- part$share[part$in_range]
    data.frame(everyone[1, keys, drop = FALSE], n_sites = length(unique(part$site)), n_hospitals = nrow(part),
               n_hospitals_left_out = sum(everyone$left_out), events = sum(part$events), total = sum(part$total),
               share_overall = if (nrow(part)) 100 * sum(part$events) / sum(part$total) else NA_real_,
               if (nrow(part)) pooled_share(part, level, interval_method, min_hospitals) else no_share(),
               n_hospitals_in_range = length(in_range),
               setNames(as.list(quantile(if (length(in_range)) in_range else NA_real_, na.rm = TRUE, names = FALSE)),
                        paste0("hospital_", c("min", "q1", "median", "q3", "max"))), row.names = NULL, stringsAsFactors = FALSE)
  }
  hospitals <- rows[rows$has_share, setdiff(names(rows), c("left_out", "has_share"))]
  list(pooled = bind_rows(lapply(unique(group), one_group)), hospitals = hospitals)
}

# The shares of a 2x2 table of signature and flowsheet: what is counted, and among what.
# The flowsheet is an imperfect reference standard, so the first two are percent agreement, not sensitivity and specificity.
AGREEMENT_SHARES <- list(
  "Positive percent agreement" = list(events = "TP", total = c("TP", "FN")),
  "Negative percent agreement" = list(events = "TN", total = c("TN", "FP")),
  "Overall percent agreement"  = list(events = c("TP", "TN"), total = c("TP", "TN", "FP", "FN")),
  "Positive predictive value"  = list(events = "TP", total = c("TP", "FP")),
  "Negative predictive value"  = list(events = "TN", total = c("TN", "FN")))
CELLS <- c("TP", "TN", "FP", "FN")

# A definition of Analysis 2 is named by these two columns, in the hospital rows and in the site rows.
AGREEMENT_KEYS <- c("trial", "sensitivity_label")

# Kappa from the four cells: agreement beyond what chance gives. NA when it divides by 0.
kappa_of_cells <- function(TP, TN, FP, FN) {
  n <- TP + TN + FP + FN
  observed <- (TP + TN) / n
  chance <- (TP + FN) / n * (TP + FP) / n + (TN + FP) / n * (TN + FN) / n
  ifelse(n > 0 & chance < 1, (observed - chance) / (1 - chance), NA_real_)
}

# The cells of every hospital, once for each share: its events and its total. A hospital with an empty cell
# has no events and no total in any share: it is then left out of every metric, not of some.
agreement_shares <- function(cells) {
  one <- function(metric) {
    parts <- AGREEMENT_SHARES[[metric]]
    data.frame(cells, metric = metric, events = rowSums(cells[parts$events]) + 0 * rowSums(cells[CELLS]),
               total = rowSums(cells[parts$total]) + 0 * rowSums(cells[CELLS]), stringsAsFactors = FALSE)
  }
  bind_rows(lapply(names(AGREEMENT_SHARES), one))
}

# The hospitals of a site with a hidden cell, put together in one row. A site hides the cells of 1 to 10 of a hospital.
# Without those hospitals the results would miss small hospitals and hospitals with few trials, which is not by chance.
# The row of the site (`site_rows`) still counts their days: it less the hospitals that are shown gives one row for the
# others, with `n_hospitals_in_row` hospitals in it. A site whose own row has a hidden cell stays as it is, and is then left out.
hidden_hospitals_together <- function(cells, site_rows) {
  id_of <- function(rows) do.call(paste, c(rows[c("site", AGREEMENT_KEYS)], sep = "\r"))
  cells$n_hospitals_in_row <- rep(1, nrow(cells))
  ids <- id_of(cells)
  site_ids <- id_of(site_rows)
  one_group <- function(id) {
    rows <- cells[ids == id, ]
    site <- site_rows[site_ids == id, ]
    shown <- complete.cases(rows[CELLS])
    if (all(shown) || nrow(site) != 1) return(rows)
    rest <- unlist(site[CELLS]) - colSums(rows[shown, CELLS])
    if (anyNA(rest) || any(rest < 0)) return(rows)
    together <- rows[!shown, ][1, ]
    together[CELLS] <- as.list(rest)
    together$hospital_id <- "hospitals with a hidden count"
    together$n_pairs <- sum(rest)
    together$n_hospitalizations <- if (is.null(site$n_hospitalizations)) NA else site$n_hospitalizations - sum(rows$n_hospitalizations[shown])
    together$n_hospitals_in_row <- sum(!shown)
    rbind(rows[shown, ], together)
  }
  bind_rows(lapply(unique(ids), one_group))
}

# ---- every measure of agreement --------------------------------------------------------------
# One number does not describe the agreement of two sources. Of data from an electronic record against a chart, report
# kappa, how often each source is positive, positive and negative agreement, and the four cells (Chen 2009, PMID 19159474),
# and the difference between the two sources (Byrt 1993, PMID 8501467).
#   PABAK               2 * overall agreement - 1: kappa if both sources found a trial on half of the days
#   agreement on no trial, as an F1 score   2 TN / (2 TN + FP + FN). With the F1 score it is the pair of Cicchetti and
#                       Feinstein (1990, PMID 2189948)
# `low` and `high` are the limits of what a measure can be.
AGREEMENT_MEASURES <- data.frame(
  measure = c("Days with a trial, signature", "Days with a trial, flowsheet", "Difference, signature minus flowsheet",
              "Positive percent agreement", "Negative percent agreement", "Overall percent agreement", "Mean of positive and negative agreement",
              "Positive predictive value", "Negative predictive value", "F1 score", "F1 score of the days without a trial",
              "Kappa", "PABAK", "Matthews correlation coefficient", "Positive likelihood ratio", "Negative likelihood ratio"),
  low = c(0, 0, -100, rep(0, 8), rep(-1, 3), 0, 0), high = c(rep(100, 9), 1, 1, rep(1, 3), Inf, Inf),
  stringsAsFactors = FALSE)

# The measures of each row of `cells`, a matrix with the columns TP, TN, FP and FN: one column for each measure, in the
# order above. A measure that divides by 0 is NA.
measures_of_cells <- function(cells) {
  TP <- cells[, "TP"]; TN <- cells[, "TN"]; FP <- cells[, "FP"]; FN <- cells[, "FN"]
  n <- TP + TN + FP + FN
  ratio <- function(top, bottom) ifelse(bottom > 0, top / bottom, NA_real_)
  positive <- ratio(TP, TP + FN)
  negative <- ratio(TN, TN + FP)
  overall <- ratio(TP + TN, n)
  measures <- cbind(100 * ratio(TP + FP, n), 100 * ratio(TP + FN, n), 100 * ratio(FP - FN, n),
                    100 * positive, 100 * negative, 100 * overall, 100 * (positive + negative) / 2,
                    100 * ratio(TP, TP + FP), 100 * ratio(TN, TN + FN), ratio(2 * TP, 2 * TP + FP + FN), ratio(2 * TN, 2 * TN + FP + FN),
                    kappa_of_cells(TP, TN, FP, FN), 2 * overall - 1,
                    ratio(TP * TN - FP * FN, sqrt(TP + FP) * sqrt(TP + FN) * sqrt(TN + FP) * sqrt(TN + FN)),
                    ratio(positive, 1 - negative), ratio(1 - positive, negative))
  dimnames(measures) <- list(NULL, AGREEMENT_MEASURES$measure)
  measures
}

# Every measure of every definition, from the cells of all hospitals added up, with a jackknife interval: each hospital is
# left out in turn, and the interval is the estimate +/- t(hospitals - 1) * standard error, cut at the limits of the measure.
# The whole hospital is left out, so days of one patient and of one hospital need not be independent. With few hospitals of
# unequal size this holds up better than a bootstrap or a normal interval (MacKinnon 2023, doi 10.1002/jae.2969). In made-up
# studies of 5 to 30 very unequal hospitals it covered the true value 91% to 94% of the time, and a normal interval 81% to 92%.
# There is no interval below `min_hospitals` hospitals.
pool_agreement_measures <- function(cells, level = 0.95, min_hospitals = 5) {
  cells <- cells[complete.cases(cells[CELLS]), ]
  one_definition <- function(rows) {
    hospitals <- as.matrix(rows[CELLS])
    k <- nrow(hospitals)
    total <- colSums(hospitals)
    estimate <- measures_of_cells(rbind(total))[1, ]
    half <- rep(NA_real_, length(estimate))
    if (k >= min_hospitals) {
      without_one <- measures_of_cells(rep(total, each = k) - hospitals)
      half <- qt(1 - (1 - level) / 2, k - 1) * sqrt((k - 1) / k * rowSums((t(without_one) - estimate)^2))
    }
    data.frame(rows[1, AGREEMENT_KEYS], n_rows = k, t(total), measure = AGREEMENT_MEASURES$measure, estimate = estimate,
               conf.low = pmax(estimate - half, AGREEMENT_MEASURES$low), conf.high = pmin(estimate + half, AGREEMENT_MEASURES$high),
               row.names = NULL, stringsAsFactors = FALSE)
  }
  definition <- do.call(paste, c(cells[AGREEMENT_KEYS], sep = "\r"))
  bind_rows(lapply(unique(definition), function(one) one_definition(cells[definition == one, ])))
}

# The hospital-years that chart the trial, over all sites: the row "all" of every site, added up. A count that a site hid is
# not known, and neither is its sum. `n_sites_used` counts the sites with at least one such year.
pool_documented_years <- function(years) {
  years <- years[years$hospital_id %in% "all", ]
  counts <- setdiff(grep("^n_", names(years), value = TRUE), "n_hospitalizations_no_hospital")
  years %>%
    group_by(trial) %>%
    summarise(n_sites = n(), n_sites_used = sum(n_hospitals_used > 0), across(all_of(counts), sum), .groups = "drop") %>%
    as.data.frame()
}

# The two rows of the bivariate model when it is not fitted, with the reason.
no_bivariate <- function(note) {
  data.frame(metric = names(AGREEMENT_SHARES)[1:2], bivariate_share = NA_real_, bivariate.low = NA_real_, bivariate.high = NA_real_,
             bivariate_correlation = NA_real_, bivariate_note = note, stringsAsFactors = FALSE)
}

# Sensitivity: positive and negative percent agreement of one definition in one model. Each hospital has two
# rows, its flowsheet-positive days (TP among TP + FN) and its flowsheet-negative days (TN among TN + FP), and
# two hospital effects that may go together: a hospital that charts little may be high in one and low in the other.
#   bivariate_share        the two shares at a hospital with average effects, in percent
#   bivariate.low, .high   Wald limits on the logit scale, which is enough for a sensitivity analysis
#   bivariate_correlation  the correlation of the two hospital effects
# It is fitted when at least `min_hospitals` hospitals have days of both kinds. `bivariate_note` says why it
# was not fitted, that it did not converge, or that the fit lies at the limit of what the data can tell.
bivariate_model <- function(cells, level = 0.95, min_hospitals = 10) {
  both <- cells[cells$TP + cells$FN > 0 & cells$TN + cells$FP > 0, ]
  if (nrow(both) < min_hospitals) return(no_bivariate(paste("fewer than", min_hospitals, "hospitals with flowsheet-positive and flowsheet-negative days")))
  long <- data.frame(hospital = factor(rep(hospital_label(both$site, both$hospital_id), 2)),
                     metric = factor(rep(c("positive", "negative"), each = nrow(both)), levels = c("positive", "negative")),
                     events = c(both$TP, both$TN), others = c(both$FN, both$FP))
  said <- character(0)
  keep <- function(condition) said <<- c(said, trimws(conditionMessage(condition)))
  fit <- tryCatch(withCallingHandlers(
    lme4::glmer(cbind(events, others) ~ 0 + metric + (0 + metric | hospital), data = long, family = binomial,
                control = lme4::glmerControl(optimizer = "bobyqa")),
    warning = function(w) { keep(w); invokeRestart("muffleWarning") },
    message = function(m) { keep(m); invokeRestart("muffleMessage") }), error = function(e) e)
  if (inherits(fit, "error")) return(no_bivariate(paste("the model failed:", conditionMessage(fit))))
  if (did_not_converge(said)) return(no_bivariate(paste("the model did not converge:", paste(unique(said), collapse = " | "))))
  logit <- unname(lme4::fixef(fit))
  half <- qnorm(1 - (1 - level) / 2) * sqrt(diag(as.matrix(vcov(fit))))
  data.frame(metric = names(AGREEMENT_SHARES)[1:2], bivariate_share = 100 * plogis(logit), bivariate.low = 100 * plogis(logit - half),
             bivariate.high = 100 * plogis(logit + half), bivariate_correlation = attr(lme4::VarCorr(fit)$hospital, "correlation")[1, 2],
             bivariate_note = if (lme4::isSingular(fit)) "the fit is at its limit (singular): read the correlation with care" else "",
             stringsAsFactors = FALSE)
}

# The bivariate model of every definition: two rows each, named by the definition and the metric.
bivariate_rows <- function(cells, definition, level, min_hospitals) {
  group <- do.call(paste, c(cells[definition], sep = "\r"))
  one <- function(id) data.frame(cells[group == id, definition, drop = FALSE][rep(1, 2), ], bivariate_model(cells[group == id, ], level, min_hospitals),
                                 row.names = NULL, stringsAsFactors = FALSE)
  bind_rows(lapply(unique(group), one))
}

# Pooled agreement of the signature with the flowsheet, one row per definition and metric.
#   The cells of the hospitals are added up, and every metric is computed from the sums (`from_summed_cells`).
#   Each share is also pooled over the hospitals (pool_shares()), which shows how much the hospitals differ.
#   Kappa comes from the summed cells only.
#   A hospital with an empty cell is in none of this. The sums shown are those of the hospitals used, and
#   n_hospitals_left_out says how many are not among them. n_hospitals_compared counts the hospitals used, and
#   n_hospitals_together those among them that share one row of their site (hidden_hospitals_together()).
#   Sensitivity: the columns bivariate_ hold positive and negative percent agreement from one model (bivariate_model()).
# A definition is named by trial and sensitivity_label. idx_var alone does not name one.
pool_agreement <- function(cells, level = 0.95, interval_method = "Wilson", min_total_for_range = 1, min_hospitals = 5,
                           min_hospitals_for_bivariate = 10) {
  stop_unless_counts(cells, c(CELLS, "n_pairs", "n_hospitalizations"))
  definition <- c("trial", "sensitivity_label", "idx_var")
  shares <- pool_shares(agreement_shares(cells), c(definition, "metric"), level, interval_method, min_total_for_range, min_hospitals)
  cells$complete <- complete.cases(cells[CELLS])
  if (is.null(cells$n_hospitals_in_row)) cells$n_hospitals_in_row <- 1
  sums <- cells %>%
    group_by(across(all_of(definition))) %>%
    summarise(n_hospitals_left_out = sum(!complete), n_hospitals_compared = sum(n_hospitals_in_row[complete]),
              n_hospitals_together = sum(n_hospitals_in_row[complete & n_hospitals_in_row > 1]), n_hospitalizations = sum(n_hospitalizations[complete]),
              TP = sum(TP[complete]), TN = sum(TN[complete]), FP = sum(FP[complete]), FN = sum(FN[complete]),
              n_pairs = sum(n_pairs[complete]), .groups = "drop") %>%
    as.data.frame()
  kappa <- data.frame(sums[definition], metric = "Kappa", from_summed_cells = kappa_of_cells(sums$TP, sums$TN, sums$FP, sums$FN),
                      method = "summed cells", stringsAsFactors = FALSE)
  pooled <- shares$pooled[setdiff(names(shares$pooled), "n_hospitals_left_out")]
  names(pooled)[names(pooled) == "share_overall"] <- "from_summed_cells"
  pooled <- merge(sums, bind_rows(pooled, kappa), by = definition, sort = FALSE)
  together <- bivariate_rows(cells[cells$complete, ], definition, level, min_hospitals_for_bivariate)
  pooled <- merge(pooled, together, by = c(definition, "metric"), all.x = TRUE, sort = FALSE)
  pooled$bivariate_note[is.na(pooled$bivariate_note)] <- ""
  first <- c(definition, "metric", "from_summed_cells", "events", "total")
  pooled <- pooled[order(match(paste(pooled$trial, pooled$sensitivity_label), paste(cells$trial, cells$sensitivity_label))), ]
  list(pooled = pooled[c(first, setdiff(names(pooled), first))], hospitals = shares$hospitals)
}

# Pooled delivery, one row per trial and definition: the share of eligible days with a trial.
# `hospitals` holds the share of every hospital with its interval, for the figure.
pool_delivery <- function(counts, level = 0.95, interval_method = "Wilson", min_total_for_range = 1, min_hospitals = 5) {
  stop_unless_counts(counts, c("n_vent_days", "n_eligible_days", "n_delivered"))
  counts$events <- counts$n_delivered
  counts$total <- counts$n_eligible_days
  pool_shares(counts, c("trial", "definition"), level, interval_method, min_total_for_range, min_hospitals)
}

# ---- 9. medians and quartiles from ranges of values -------------------------------------------

# A site does not send how many patients have each value: it sends ranges. It merges neighbouring values until
# a range holds at least 11 patients, so that no count must be hidden. The sites therefore have different
# ranges. `from` and `to` are the ends of a range; an empty end is an open range, such as an ICU stay above 30 days.
#   scale "whole"       whole numbers, such as days: both ends belong to the range
#   scale "continuous"  measured values, such as age: from the start up to, not including, the end

# One quartile of point values and how many patients have each: R's default rule (type 7), so it is the quartile
# of one row per patient. It is infinite when it rests on a patient of an open range.
quartile_from_counts <- function(values, n, prob) {
  has <- n > 0
  in_order <- order(values[has])
  values <- values[has][in_order]
  n <- n[has][in_order]
  if (!length(values)) return(NA_real_)
  last_rank <- cumsum(n)                                 # the rank of the last patient with each value
  position <- 1 + (sum(n) - 1) * prob
  value_at <- function(rank) values[which(last_rank >= rank)[1]]
  lower <- value_at(floor(position))
  upper <- value_at(ceiling(position))
  share <- position - floor(position)
  if (share == 0 || lower == upper) return(lower)
  (1 - share) * lower + share * upper
}

# The lowest and the highest value that a quartile can have: computed with every patient at the start of his
# range, and with every patient at its end. The true quartile lies between the two.
quartile_bounds <- function(from, to, n, prob) {
  c(low = quartile_from_counts(ifelse(is.na(from), -Inf, from), n, prob), high = quartile_from_counts(ifelse(is.na(to), Inf, to), n, prob))
}

# How many patients lie below a value, when the count of each range is spread evenly over its width. The
# patients of an open first range count as below, which holds from the end of that range on.
spread_below <- function(x, from, to, n) {
  closed <- !is.na(from) & !is.na(to)
  width <- to[closed] - from[closed]
  share <- ifelse(width > 0, pmin(pmax((x - from[closed]) / width, 0), 1), as.numeric(x >= from[closed]))
  sum(n[closed] * share) + sum(n[is.na(from)])
}

# One quartile of a measured value, read off the added-up distribution of the sites: the count of each range is
# spread evenly over its width, which adds up sites with different ranges, and the quartile is the value below
# which that share of the patients lies, by a straight line between the ends of the ranges.
# NA when the quartile falls where an open range lies, because nothing says where its patients are.
# Adapted from CLIF-epi-of-sedation/code/agg/_table1_helpers.py of the CLIF consortium
# (pooled_quantile_from_histograms: the inverse of the cumulative counts, with a straight line within a range).
spread_quantile <- function(from, to, n, prob) {
  edges <- sort(unique(c(from, to)))
  if (length(edges) < 2) return(NA_real_)
  below <- vapply(edges, spread_below, numeric(1), from = from, to = to, n = n)
  target <- prob * sum(n)
  first <- which(below >= target)[1]
  if (is.na(first) || first == 1) return(NA_real_)
  value <- edges[first - 1] + (target - below[first - 1]) / (below[first] - below[first - 1]) * (edges[first] - edges[first - 1])
  open_first_ends <- to[is.na(from)]
  open_last_starts <- from[is.na(to)]
  if (any(value < open_first_ends) || any(value > open_last_starts)) return(NA_real_)
  value
}

# A number of a quartile for a table cell: days as they are, measured values with a fixed number of decimals.
quartile_number <- function(x, scale, digits) {
  if (scale == "continuous") fixed(x, digits) else format(round(x, 1), drop0trailing = TRUE, trim = TRUE)
}

# One quartile as text.
#   "5"       the quartile is known
#   "4 to 5"  it lies in this range
#   ">30"     it lies in an open last range of whole numbers: above the day before the range starts
#   "<18"     it lies in an open first range
quartile_text <- function(value, bounds, scale, digits) {
  if (!is.na(value)) return(quartile_number(value, scale, digits))
  if (anyNA(bounds) || (bounds[1] == -Inf && bounds[2] == Inf)) return("not available")
  whole <- scale != "continuous"
  if (bounds[2] == Inf) return(paste0(if (whole) ">" else ">=", quartile_number(bounds[1] - whole, scale, digits)))
  if (bounds[1] == -Inf) return(paste0("<", quartile_number(bounds[2] + whole, scale, digits)))
  paste(quartile_number(bounds[1], scale, digits), "to", quartile_number(bounds[2], scale, digits))
}

# A site that merged ranges says where its patients are: all but at most `outside` lie from most_from to most_to.
can_narrow <- function(rows) all(c("most_from", "most_to", "outside") %in% names(rows))

# The ranges for the value of a quartile: every patient where nearly all of them are.
at_the_narrow_range <- function(rows) {
  if (can_narrow(rows)) rows[c("from", "to")] <- rows[c("most_from", "most_to")]
  rows
}

# The ranges for the lowest and highest possible value: the few who can lie outside have a row of their own, which
# covers the whole range.
with_narrow_ranges <- function(rows) {
  if (!can_narrow(rows)) return(rows)
  few <- rows[rows$outside > 0, ]
  few$n <- pmin(few$outside, few$n)
  narrow <- at_the_narrow_range(rows)
  narrow$n <- pmax(rows$n - rows$outside, 0)
  rbind(narrow, few)
}

# One quartile from ranges: its value when it is known, its lowest and highest possible value, and its text.
# A whole number is known when the two ends agree. A measured value is read off the spread distribution.
quartile_of_ranges <- function(rows, prob, scale, digits) {
  limits <- with_narrow_ranges(rows)
  narrow <- at_the_narrow_range(rows)
  bounds <- quartile_bounds(limits$from, limits$to, limits$n, prob)
  same <- !anyNA(bounds) && is.finite(bounds[1]) && bounds[1] == bounds[2]
  value <- if (scale == "continuous") spread_quantile(narrow$from, narrow$to, narrow$n, prob) else if (same) unname(bounds[1]) else NA_real_
  finite <- function(x) if (is.finite(x)) unname(x) else NA_real_
  list(value = value, low = finite(bounds[1]), high = finite(bounds[2]), text = quartile_text(value, bounds, scale, digits))
}

# The text cell "median (lower quartile-upper quartile)".
#   "2 (1-3)"           every quartile is known
#   "3 to 4 (2; >4)"    a quartile is a range or lies in an open range: a semicolon then stands between the two quartiles
quartile_cell <- function(q25, median, q75) {
  plain <- !any(grepl(" to |[<>]|not available", c(q25, median, q75)))
  paste0(median, " (", q25, if (plain) "-" else "; ", q75, ")")
}

# The median and the quartiles of one group of patients from its ranges, in one row.
#   rows  columns from, to, n, and most_from, most_to and outside when the site merged ranges
quartiles_of_ranges <- function(rows, scale = "whole", digits = 1) {
  quartile <- lapply(c(q25 = 0.25, median = 0.5, q75 = 0.75), function(prob) quartile_of_ranges(rows, prob, scale, digits))
  data.frame(n = sum(rows$n), median = quartile$median$value, median_low = quartile$median$low, median_high = quartile$median$high,
             q25 = quartile$q25$value, q25_low = quartile$q25$low, q25_high = quartile$q25$high,
             q75 = quartile$q75$value, q75_low = quartile$q75$low, q75_high = quartile$q75$high,
             cell_kind = "Median (IQR)", cell = quartile_cell(quartile$q25$text, quartile$median$text, quartile$q75$text), stringsAsFactors = FALSE)
}

# Stops when the ranges cannot be right: a count that is not a whole number, or a range that ends before it starts.
stop_unless_ranges <- function(ranges) {
  stop_unless_counts(ranges, "n")
  if (any(ranges$to < ranges$from, na.rm = TRUE)) stop("A range ends before it starts in ", sum(ranges$to < ranges$from, na.rm = TRUE), " row(s)")
}

# The rows of the sites that can be added up. A site writes one row without a count for a group with fewer than
# 11 patients: every row of that group of that site is then left out.
with_a_count <- function(rows, keys) {
  group_of_site <- do.call(paste, c(rows[c("site", keys)], sep = "\r"))
  rows[!group_of_site %in% group_of_site[is.na(rows$n)], ]
}

# Adds up the ranges of days of the sites and gives the median and the quartiles of each group and of all groups.
#   counts   columns site, group, from, to, n: how many patients of the group have a number of days in the range
#   outcome  the name of the outcome, for the column `outcome`
# Every quartile has its lowest and highest possible value (_low, _high), and a value when the two agree.
# The groups do not overlap, so their sum is every patient. `note` names the sites whose group is left out.
# Adapted from CLIF-HROHCA/code/post_processing/pool_aim2.R of the CLIF consortium (quartiles from count tables).
pool_counts <- function(counts, outcome) {
  stop_unless_ranges(counts)
  one_group <- function(rows, name) {
    used <- with_a_count(rows, "group")
    hiding <- sort(unique(rows$site[is.na(rows$n)]))
    data.frame(outcome = outcome, group = name, n_sites = length(unique(used$site)), quartiles_of_ranges(used),
               note = if (length(hiding)) paste("without the groups with fewer than 11 patients at:", paste(hiding, collapse = ", ")) else "",
               stringsAsFactors = FALSE)
  }
  groups <- unique(counts$group)
  by_group <- lapply(groups, function(name) one_group(counts[counts$group == name, ], name))
  bind_rows(c(by_group, list(one_group(counts, "All groups"))))
}

# The median and the quartiles of each variable and group of Table 1, from the ranges of values of the sites.
#   ranges  columns site, variable, group, scale, from, to, n
# For a measured value the quartile is read off the spread distribution (spread_quantile()), and _low and _high
# are its lowest and highest possible value. For a whole number it is as for the days of a stay.
pool_ranges <- function(ranges, digits = 1) {
  stop_unless_ranges(ranges)
  id <- do.call(paste, c(ranges[c("variable", "group")], sep = "\r"))
  one <- function(rows) {
    used <- with_a_count(rows, c("variable", "group"))
    hiding <- sort(unique(rows$site[is.na(rows$n)]))
    share <- rows$scale[1] == "continuous" && !anyNA(rows$to) && max(rows$to) <= 1       # a share or FiO2 needs two decimals
    quartiles <- quartiles_of_ranges(used, rows$scale[1], if (share) max(digits, 2) else digits)
    names(quartiles)[names(quartiles) %in% c("cell_kind", "cell")] <- c("median_cell_kind", "median_cell")
    data.frame(variable = rows$variable[1], group = rows$group[1], scale = rows$scale[1], n_sites = length(unique(used$site)), quartiles,
               note = if (length(hiding)) paste("without the sites with fewer than 11 patients:", paste(hiding, collapse = ", ")) else "",
               stringsAsFactors = FALSE)
  }
  bind_rows(lapply(unique(id), function(one_id) one(ranges[id == one_id, ])))
}

# ---- 10. numbers beside the estimates, and checks of the patient numbers -----------------------

# One number of the sites in a pooled estimate, added up. NA when a site has none. `hidden` names the sites that hid it.
sum_over_sites <- function(rows, column) {
  if (!nrow(rows) || !column %in% names(rows)) return(list(sum = NA_real_, hidden = character(0)))
  list(sum = sum(as.numeric(rows[[column]])), hidden = rows$site[is_hidden(rows, column) & is.na(rows[[column]])])
}

# Puts beside each pooled estimate the patients or days, the hospitalizations and the events of the sites in it,
# added up from the model files of the sites (n_rows, n_hospitalizations, n_events of model_specs).
# n_patients_or_days is days for a model of ventilator days and patients for a model of episodes.
# A number that one of these sites hid makes the sum unknown, and `note` says where.
with_model_counts <- function(pooled, specs) {
  columns <- c(n_patients_or_days = "n_rows", n_hospitalizations = "n_hospitalizations", n_events = "n_events")
  for (name in names(columns)) pooled[[name]] <- NA_real_
  for (i in seq_len(nrow(pooled))) {
    sites <- strsplit(pooled$sites[i], "; ", fixed = TRUE)[[1]]
    rows <- specs[specs$model == pooled$model[i] & specs$site %in% sites, ]
    for (name in names(columns)) {
      added <- sum_over_sites(rows, columns[[name]])
      pooled[[name]][i] <- if (length(sites) && nrow(rows) == length(sites)) added$sum else NA_real_
      if (length(added$hidden)) pooled$note[i] <- paste(c(pooled$note[i][pooled$note[i] != ""],
                                                           paste0(name, " is hidden at: ", paste(added$hidden, collapse = ", "))), collapse = "; ")
    }
  }
  pooled
}

# One flow diagram of a site as a table: one row for each line of each box, from top to bottom. n is NA where the site
# hid the number. NULL when the file is not there or cannot be read.
#   diagram  "cohort", "vent_days", "sat_days" or "sbt_days"
flow_rows <- function(folder, site, diagram) {
  path <- file.path(folder, "flow_diagrams", paste0("consort_", diagram, "_", site, ".json"))
  if (!file.exists(path) || !requireNamespace("jsonlite", quietly = TRUE)) return(NULL)
  file <- tryCatch(jsonlite::fromJSON(path, simplifyVector = FALSE), error = function(e) NULL)
  one_line <- function(node, line) data.frame(site = site, diagram = diagram, kind = node$kind, step = node$id, line = line$id, label = line$label,
                                              n = if (is.numeric(line$n)) as.numeric(line$n) else NA_real_, stringsAsFactors = FALSE)
  bind_rows(lapply(file$nodes, function(node) bind_rows(lapply(node$lines, function(line) one_line(node, line)))))
}

# The hospitalizations with a ventilator day in the flow diagram of a site. NA when the file or the number is not there.
flow_diagram_count <- function(folder, site) {
  rows <- flow_rows(folder, site, "vent_days")
  n <- rows$n[rows$step == "vent_days" & rows$line == "hospitalizations"]
  if (length(n) == 1) n else NA_real_
}

# Adds up the flow diagrams of the sites, line by line. A number that a site hid makes the sum unknown (n is NA), and
# n_shown is then the sum of the other sites. Stops when the sites do not have the same lines.
pool_flow <- function(rows) {
  keys <- c("diagram", "kind", "step", "line", "label")
  id <- do.call(paste, c(rows[keys], sep = "\r"))
  sites <- tapply(rows$site, rows$diagram, function(site) length(unique(site)))
  n_rows <- table(id)
  if (any(n_rows[id] != sites[rows$diagram])) stop("The flow diagrams of the sites do not have the same steps")
  pooled <- rows[!duplicated(id), keys]
  sum_by <- function(x) as.numeric(tapply(x, id, sum)[unique(id)])
  data.frame(pooled, n = sum_by(rows$n), n_shown = sum_by(ifelse(is.na(rows$n), 0, rows$n)), n_sites = as.numeric(sites[pooled$diagram]),
             n_sites_hidden = sum_by(is.na(rows$n)), row.names = NULL, stringsAsFactors = FALSE)
}

# Do two numbers agree? "not compared" when one of them is hidden or missing.
agreement_of <- function(holds) ifelse(is.na(holds), "not compared: a number is hidden or missing", ifelse(holds, "agree", "differ"))

# Do the numbers of patients of each site agree where they should? Two checks per site:
#   the flow diagram and Table 1 count the same hospitalizations, those with a ventilator day;
#   no model has more hospitalizations than Table 1: a model may leave some out, and never has more.
#   numbers  one row per site: flow_diagram, table1, largest_model
# It reports and sets nothing aside. A difference is a question for the site.
# Adapted from CLIF-HROHCA/code/post_processing/reconcile_aim_cohorts.R of the CLIF consortium (one row per site and check).
site_checks <- function(numbers) {
  same <- data.frame(site = numbers$site, check = "flow diagram = Table 1", first = numbers$flow_diagram, second = numbers$table1,
                     result = agreement_of(numbers$flow_diagram == numbers$table1), stringsAsFactors = FALSE)
  not_more <- data.frame(site = numbers$site, check = "no model has more hospitalizations than Table 1", first = numbers$largest_model,
                         second = numbers$table1, result = agreement_of(numbers$largest_model <= numbers$table1), stringsAsFactors = FALSE)
  checks <- rbind(same, not_more)
  checks[order(match(checks$site, numbers$site)), ]
}
