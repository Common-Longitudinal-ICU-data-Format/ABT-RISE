# Agreement of the algorithm with the flowsheet in Analysis 2: the metrics, the bootstrap and the jackknife.
#
# Every metric follows from the four cells of a 2x2 table: TP, TN, FP and FN, with the flowsheet as the reference.
# The functions take a matrix with these four columns and one row per table, and work on all rows at once.
# tests/test_outcomes.R checks them against a calculation that reads every day again.

# One row per day, with a 1 in its cell. ref and idx are 0 or 1.
day_cells <- function(ref, idx) {
  cbind(TP = ref == 1 & idx == 1, TN = ref == 0 & idx == 0, FP = ref == 0 & idx == 1, FN = ref == 1 & idx == 0) + 0
}

# One row per hospitalization: its number of days in each cell. The rows keep the order of the data.
hospitalization_cells <- function(ref, idx, hospitalization) {
  stopifnot("A day has no hospitalization_id" = !is.na(hospitalization) & hospitalization != "")
  rowsum(day_cells(ref, idx), match(hospitalization, unique(hospitalization)))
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
