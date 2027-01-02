# Agreement of the algorithm with the flowsheet in Analysis 2: the metrics, the bootstrap and the jackknife.
#
# Every metric follows from the four cells of a 2x2 table: TP, TN, FP and FN, with the flowsheet as the reference.
# The functions take a matrix with these four columns and one row per table, and work on all rows at once.
# tests/test_outcomes.R checks them against a calculation that reads every day again.
#
# Why, with sources (PMID):
#   - The days of one hospitalization are not independent, so whole hospitalizations are drawn again in the
#     bootstrap (Genders 2012, PMID 23093680). The interval takes its correction from the jackknife
#     (Carpenter 2000, PMID 10797513).
#   - Kappa depends on how often a trial is charted, so it is read beside sensitivity and specificity
#     (McHugh 2012, PMID 23092060).
#   - A flowsheet that is charted on some days only biases sensitivity and specificity: verification bias
#     (Begg 1983, PMID 6871349). Hence only hospital-years that chart it are used (code/helper/flowsheet.R).

# One row per day, with a 1 in its cell. ref and idx are 0 or 1.
day_cells <- function(ref, idx) {
  cbind(TP = ref == 1 & idx == 1, TN = ref == 0 & idx == 0, FP = ref == 0 & idx == 1, FN = ref == 1 & idx == 0) + 0
}

# One row per hospitalization: its number of days in each cell. The rows keep the order of the data.
hospitalization_cells <- function(ref, idx, hospitalization) {
  stopifnot("A day has no hospitalization_id" = !is.na(hospitalization) & hospitalization != "")
  rowsum(day_cells(ref, idx), match(hospitalization, unique(hospitalization)))
}

# One row per hospital: its hospitalizations, and its number of days in each cell (D-91). A site can hold several
# hospitals. With one table per hospital the coordinating center can add up the hospitals of all sites, and show
# how much they differ. A hospital without a charted trial keeps its row, with TP and FN of 0. Days without a
# hospital share one row, in which hospital_id is NA. n_pairs is the four cells added up.
hospital_cells <- function(ref, idx, hospital, hospitalization) {
  hospitals <- sort(unique(hospital), na.last = TRUE)
  row <- match(hospital, hospitals)
  first_day <- !duplicated(data.frame(row, hospitalization))      # one day of each hospitalization in a hospital
  cells <- rowsum(day_cells(ref, idx), row)
  data.frame(hospital_id = hospitals, n_hospitalizations = as.vector(rowsum(first_day + 0, row)), cells,
             n_pairs = as.vector(rowSums(cells)), row.names = NULL)
}

# One row per replicate: hospitalizations drawn with replacement, each with all of its days.
bootstrap_cells <- function(cells, replicates) {
  n <- nrow(cells)
  draw <- function(i) colSums(cells[sample.int(n, replace = TRUE), , drop = FALSE])
  t(vapply(seq_len(replicates), draw, numeric(4)))
}

# One row per hospitalization: the table without its days.
jackknife_cells <- function(cells) {
  rep(colSums(cells), each = nrow(cells)) - cells
}

# The flowsheet is an imperfect reference standard, not a gold standard. Against such a reference the first two
# metrics are called positive and negative percent agreement, and accuracy is overall percent agreement
# (STARD 2015, Bossuyt, PMID 26511519; D-90). The numbers are the same. The files keep the short names in
# `metric`, so that earlier files still read, and carry the name for the paper in `reported_as`.
REPORTED_AS <- c(sensitivity = "Positive percent agreement", specificity = "Negative percent agreement",
                 accuracy = "Overall percent agreement")
reported_as <- function(metric) unname(ifelse(metric %in% names(REPORTED_AS), REPORTED_AS[metric], metric))

# The eight metrics of each table. A metric that divides by 0 is not defined: NA.
agreement_metrics <- function(cells) {
  TP <- cells[, "TP"]; TN <- cells[, "TN"]; FP <- cells[, "FP"]; FN <- cells[, "FN"]
  n <- TP + TN + FP + FN
  ratio <- function(top, bottom) ifelse(is.finite(bottom) & bottom > 0, top / bottom, NA_real_)
  observed <- (TP + TN) / n
  chance <- (TP + FN) / n * ((TP + FP) / n) + (TN + FP) / n * ((TN + FN) / n)
  out <- cbind(sensitivity = ratio(TP, TP + FN), specificity = ratio(TN, TN + FP), PPV = ratio(TP, TP + FP), NPV = ratio(TN, TN + FN),
               accuracy = ratio(TP + TN, n), F1 = ratio(2 * TP, 2 * TP + FP + FN),
               MCC = ratio(TP * TN - FP * FN, sqrt((TP + FP) * (TP + FN) * (TN + FP) * (TN + FN))),
               kappa = ratio(observed - chance, 1 - chance))
  rownames(out) <- NULL
  out
}
