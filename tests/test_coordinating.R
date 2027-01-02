# Rscript tests/test_coordinating.R from the study root. Made-up tables only: no data and no result of a site.
# Checks code/coordinating/: the pooling of the site estimates against values worked out by hand, the pooled
# Table 1 against the stacked made-up values, the sums of agreement and delivery, the count tables, the checks
# of the site folders, the figures, and runs of the whole script on made-up sites: three good ones, and ten that
# send trouble of one kind each.
#
# It needs the package metafor, which is not in renv.lock because the sites do not need it:
#   R_LIBS=<a library with metafor> Rscript --vanilla tests/test_coordinating.R
# With the package bayesmeta it also checks the Bayesian sensitivity. Without it, those checks are left out and the
# test says so at its end: the script itself then leaves the Bayesian columns empty.
suppressPackageStartupMessages({
  library(dplyr); library(ggplot2); library(patchwork)
})
source("code/coordinating/combine_sites.R")     # loads pooling.R and figures.R. It does not run: nobody called the script
set.seed(20270101)
BAYES_TAU_PRIOR_SCALE <- NA                     # the Bayesian sensitivity takes a second for each estimate: only the tests that check it turn it on
has_bayesmeta <- requireNamespace("bayesmeta", quietly = TRUE)

near <- function(a, b, tolerance = 1e-6) length(a) == length(b) && all(abs(a - b) < tolerance)
stops <- function(code) inherits(try(code, silent = TRUE), "try-error")

# ---- three sites with the same standard error: every number by hand --------------------------------
# With equal standard errors the weights are equal. The pooled estimate is then the plain mean, which is also the
# common-effect inverse-variance mean. REML gives tau-squared = variance of the estimates - squared standard error.
# The Hartung-Knapp standard error is the standard deviation of the estimates / square root of the number of sites.
y <- c(0.1, 0.4, 0.7)
se <- 0.2
three <- pool_estimates(y, rep(se, 3), c("A", "B", "C"))
s <- three$summary
hk_se <- sd(y) / sqrt(3)
stopifnot(s$pooled, s$n_units == 3,
          near(s$estimate, mean(y)), near(s$common_estimate, mean(y)),
          near(s$tau2, var(y) - se^2, 1e-4),
          near(s$std.error, hk_se, 1e-4),
          near(c(s$conf.low, s$conf.high), mean(y) + c(-1, 1) * qt(0.975, 2) * hk_se, 1e-4),
          near(c(s$common_conf.low, s$common_conf.high), mean(y) + c(-1, 1) * qnorm(0.975) * se / sqrt(3)),
          near(s$q, sum((y - mean(y))^2) / se^2), s$q_df == 2,
          near(s$i2, 100 * (var(y) - se^2) / var(y), 1e-2),
          near(c(s$pi.low, s$pi.high), mean(y) + c(-1, 1) * qt(0.975, 2) * sqrt(hk_se^2 + var(y) - se^2), 1e-4),
          near(three$units$weight, rep(100 / 3, 3)), all(three$units$used))

# The prediction interval of Riley has one degree of freedom less. Below the minimum number of sites there is none.
riley <- pool_estimates(y, rep(se, 3), c("A", "B", "C"), settings = pooling_settings(prediction = "Riley"))$summary
four_needed <- pool_estimates(y, rep(se, 3), c("A", "B", "C"), settings = pooling_settings(min_sites_for_prediction = 4))$summary
stopifnot(near(c(riley$pi.low, riley$pi.high), mean(y) + c(-1, 1) * qt(0.975, 1) * sqrt(hk_se^2 + var(y) - se^2), 1e-3),
          is.na(four_needed$pi.low), is.na(four_needed$pi.high))

# ---- two sites with different standard errors, by hand ---------------------------------------------
# With two sites REML has one contrast, the difference d of the estimates, with variance v1 + v2 + 2 * tau-squared.
# So tau-squared = (d^2 - v1 - v2) / 2. The weights are 1 / (v + tau-squared).
y2 <- c(0.1, 0.7)
se2 <- c(0.1, 0.2)
tau2 <- ((y2[1] - y2[2])^2 - sum(se2^2)) / 2
w <- 1 / (se2^2 + tau2)
mu <- sum(w * y2) / sum(w)
hk_se2 <- sqrt(sum(w * (y2 - mu)^2) / ((2 - 1) * sum(w)))
two <- pool_estimates(y2, se2, c("A", "B"))
stopifnot(near(tau2, 0.155), near(mu, 0.375),
          near(two$summary$tau2, tau2, 1e-4), near(two$summary$estimate, mu, 1e-4), near(two$summary$std.error, hk_se2, 1e-4),
          near(c(two$summary$conf.low, two$summary$conf.high), mu + c(-1, 1) * qt(0.975, 1) * hk_se2, 1e-3),
          near(two$units$weight, 100 * w / sum(w), 1e-2),
          near(two$summary$common_estimate, sum(y2 / se2^2) / sum(1 / se2^2)),
          is.na(two$summary$pi.low))                                       # two sites: no prediction interval

# ---- estimates that lie on one point: the interval does not collapse ---------------------------------
# Plain Hartung-Knapp takes its standard error from the spread of the estimates, which is zero here.
# The test "adhoc" keeps the usual standard error, with the t distribution.
same <- pool_estimates(rep(0.3, 3), rep(se, 3), c("A", "B", "C"))$summary
plain <- pool_estimates(rep(0.3, 3), rep(se, 3), c("A", "B", "C"), settings = pooling_settings(interval = "knha"))$summary
stopifnot(near(same$tau2, 0), near(same$std.error, se / sqrt(3)),
          near(c(same$conf.low, same$conf.high), 0.3 + c(-1, 1) * qt(0.975, 2) * se / sqrt(3)),
          plain$std.error < 1e-8)

# ---- one site passes through; a site without an estimate is left out, never counted as zero ------------
one <- pool_estimates(0.25, 0.1, "A", low = 0.02, high = 0.48)
stopifnot(!one$summary$pooled, one$summary$n_units == 1, one$summary$estimate == 0.25, one$summary$std.error == 0.1,
          one$summary$conf.low == 0.02, one$summary$conf.high == 0.48, is.na(one$summary$tau2), one$units$weight == 100)

gap <- pool_estimates(c(0.1, NA, 0.7), c(0.1, 0.3, 0.2), c("A", "B", "C"))
stopifnot(gap$summary$n_units == 2, identical(gap$units$used, c(TRUE, FALSE, TRUE)), gap$units$left_out_because[2] == "no estimate",
          near(gap$summary$estimate, two$summary$estimate), near(gap$summary$conf.low, two$summary$conf.low),   # as if B were not there
          !near(gap$summary$estimate, mean(c(0.1, 0, 0.7))))
nothing <- pool_estimates(c(NA, NA), c(0.1, 0.2), c("A", "B"))$summary
stopifnot(nothing$n_units == 0, !nothing$pooled, is.na(nothing$estimate))

# At another level one site alone gets normal limits from its standard error, and the note says which limits they are.
ninety <- pool_estimates(0.25, 0.1, "A", low = 0.02, high = 0.48, settings = pooling_settings(level = 0.90))$summary
stopifnot(near(c(ninety$conf.low, ninety$conf.high), 0.25 + c(-1, 1) * qnorm(0.95) * 0.1), grepl("90%", ninety$note),
          grepl("its own 95% limits", one$summary$note))

# ---- a coefficient table: statuses, the pooled ratios and the disposition ------------------------------
# Site C could not fit the model. Site D fitted another family. Site E sent a standard error on another scale.
coefficients <- data.frame(
  site = rep(c("A", "B", "C", "D", "E"), each = 2), model = "M1", term = rep(c("SAT_x", "SBT_x"), 5),
  log_estimate = c(0.1, 0.2, 0.4, 0.3, NA, NA, 0.5, 0.5, 0.7, 0.1), std.error = 0.2,
  warnings = rep(c(NA, NA, "not fitted: nobody has the event", NA, NA), each = 2), stringsAsFactors = FALSE)
coefficients$estimate <- exp(coefficients$log_estimate)
coefficients$estimate[coefficients$site == "E"] <- coefficients$log_estimate[coefficients$site == "E"]      # not a ratio
coefficients$conf.low <- exp(coefficients$log_estimate - 1.96 * 0.2)
coefficients$conf.high <- exp(coefficients$log_estimate + 1.96 * 0.2)
specs <- data.frame(site = c("A", "B", "C", "D", "E"), model = "M1", status = c("fitted", "fitted", "not fitted", "fitted", "fitted"),
                    family = c("binomial (logit)", "binomial (logit)", "binomial (logit)", "quasi-Poisson (log)", "binomial (logit)"),
                    covariates_used = "age; sex", reference_levels = "sex=Female", stringsAsFactors = FALSE)
marked <- row_status(coefficients, specifications = compare_specifications(specs))
status_of <- function(site) unique(marked$status[marked$site == site])
stopifnot(status_of("A") == "received", status_of("B") == "received", status_of("C") == "not fitted",
          status_of("D") == "specification differs", status_of("E") == "not usable",
          marked$reason[marked$site == "C"] == "not fitted: nobody has the event")

pooled <- pool_ratios(marked, c("model", "term"), pooling_settings())
sat <- pooled$pooled[pooled$pooled$term == "SAT_x", ]
stopifnot(nrow(pooled$pooled) == 2, sat$n_sites == 2, sat$sites == "A; B", sat$n_sites_with_rows == 5, sat$pooled,
          near(sat$estimate, exp(0.25), 1e-4), near(sat$common_estimate, exp(0.25)),
          identical(pooled$by_site$used, rep(c(TRUE, TRUE, FALSE, FALSE, FALSE), 2)))       # the rows of one term stand together

# One group that cannot be pooled gives an empty row with the message. The other groups are still pooled.
fails_for_sbt <- function(estimate, ...) {
  if (any(abs(estimate - 0.2) < 1e-9, na.rm = TRUE)) stop("no convergence here")
  pool_estimates(estimate, ...)
}
partly <- pool_ratios(marked, c("model", "term"), pooling_settings(), pool_one = fails_for_sbt)$pooled
stopifnot(nrow(partly) == 2, partly$pooled[partly$term == "SAT_x"], !partly$pooled[partly$term == "SBT_x"],
          is.na(partly$estimate[partly$term == "SBT_x"]), grepl("no convergence here", partly$note[partly$term == "SBT_x"]))

# ---- sensitivity analyses of a pooled estimate -------------------------------------------------------
# A Bayesian random-effects model: a half-normal prior with scale 0.5 on the standard deviation between sites and a flat
# prior on the mean. It is computed, not simulated, so it gives the same numbers every time. With three sites its
# interval is narrower than the Hartung-Knapp interval, which is why it is the row to read with few sites.
if (has_bayesmeta) {
  bayes <- bayes_pool(y, rep(se, 3), scale = 0.5, level = 0.95)
  direct_bayes <- bayesmeta::bayesmeta(y = y, sigma = rep(se, 3), tau.prior = function(tau) bayesmeta::dhalfnormal(tau, scale = 0.5))
  stopifnot(near(bayes$estimate, mean(y), 1e-4), near(bayes$estimate, direct_bayes$qposterior(mu.p = 0.5)),
            near(c(bayes$conf.low, bayes$conf.high), as.numeric(direct_bayes$post.interval(mu.level = 0.95, method = "central"))),
            near(bayes$tau, direct_bayes$qposterior(tau.p = 0.5)), bayes$conf.low > s$conf.low, bayes$conf.high < s$conf.high,
            identical(bayes_pool(y, rep(se, 3), scale = 0.5, level = 0.95), bayes),                                       # no simulation
            bayes_pool(y, rep(se, 3), scale = 0.1, level = 0.95)$conf.high < bayes$conf.high,                             # the prior matters with three sites
            all(is.na(unlist(bayes_pool(y, rep(se, 3), scale = NA, level = 0.95)[c("estimate", "conf.low", "conf.high", "tau")]))),   # turned off
            is.na(bayes_pool(y, rep(se, 3), scale = 0.5, level = 0.95, installed = FALSE)$estimate),                      # without the package
            grepl("bayesmeta is not installed", bayes_pool(y, rep(se, 3), scale = 0.5, level = 0.95, installed = FALSE)$note),
            is.na(bayes_pool(0.25, 0.1, scale = 0.5, level = 0.95)$estimate))                                             # one site is not pooled
  with_bayes <- pool_ratios(marked, c("model", "term"), pooling_settings(bayes_tau_scale = 0.5))$pooled
  stopifnot(all(is.na(pooled$pooled$bayes_estimate)), near(with_bayes$bayes_estimate[with_bayes$term == "SAT_x"], exp(0.25), 1e-4),
            all(with_bayes$bayes_conf.low < with_bayes$bayes_estimate), all(with_bayes$bayes_tau > 0))
}
# Without the package the numbers are empty and the note says why. Turned off, or with one site, there is nothing to compute.
stopifnot(is.na(bayes_pool(y, rep(se, 3), scale = 0.5, level = 0.95, installed = FALSE)$estimate),
          grepl("bayesmeta is not installed", bayes_pool(y, rep(se, 3), scale = 0.5, level = 0.95, installed = FALSE)$note),
          all(is.na(unlist(bayes_pool(y, rep(se, 3), scale = NA, level = 0.95)[c("estimate", "conf.low", "conf.high", "tau")]))),
          is.na(bayes_pool(0.25, 0.1, scale = 0.5, level = 0.95)$estimate), all(is.na(pooled$pooled$bayes_estimate)))

# Leaving one site out in turn: each row is the pooled estimate of the other sites, as a refit gives it.
four_y <- c(0.1, 0.4, 0.7, 0.2)
four_se <- c(0.2, 0.2, 0.2, 0.3)
left <- leave_one_out(four_y, four_se, c("A", "B", "C", "D"), pooling_settings())
without_a <- pool_estimates(four_y[-1], four_se[-1], c("B", "C", "D"))$summary
without_c <- pool_estimates(four_y[-3], four_se[-3], c("A", "B", "D"))$summary
stopifnot(identical(left$site_left_out, c("A", "B", "C", "D")), all(left$n_sites == 3),
          near(unlist(left[1, c("estimate", "conf.low", "conf.high", "tau2")]), unlist(without_a[c("estimate", "conf.low", "conf.high", "tau2")]), 1e-5),
          near(unlist(left[3, c("estimate", "conf.low", "conf.high", "tau2")]), unlist(without_c[c("estimate", "conf.low", "conf.high", "tau2")]), 1e-5),
          nrow(leave_one_out(four_y[1:2], four_se[1:2], c("A", "B"), pooling_settings())) == 0)                       # from three sites on
left_ratios <- leave_one_out_ratios(pool_ratios(transform(marked, status = "received", reason = ""), c("model", "term"), pooling_settings())$by_site,
                                    c("model", "term"), pooling_settings())
stopifnot(nrow(left_ratios) == 8, identical(unique(left_ratios$term), c("SAT_x", "SBT_x")),                           # 4 sites with an estimate in each term
          all(left_ratios$conf.low < left_ratios$estimate), all(left_ratios$estimate > 0))

# All sites of the same family and outcome, whatever their covariates: the main estimate leaves out the site with
# other covariates, and the columns all_sites_ pool it with the others. A site with another family is in neither.
three_specs <- data.frame(site = c("A", "B", "C", "D"), model = "M1", status = "fitted", family = c(rep("binomial (logit)", 3), "quasi-Poisson (log)"),
                          covariates_used = c("age; sex", "age; sex", "age", "age; sex"), reference_levels = "sex=Female", stringsAsFactors = FALSE)
four_sites <- coefficients[coefficients$site %in% c("A", "B", "D", "E") & coefficients$term == "SAT_x", ]
four_sites$site <- c("A", "B", "C", "D")
four_sites$estimate <- exp(four_sites$log_estimate)
every_site <- pool_ratios(row_status(four_sites, specifications = compare_specifications(three_specs)), c("model", "term"), pooling_settings())$pooled
of_three <- pool_estimates(four_sites$log_estimate[1:3], four_sites$std.error[1:3], c("A", "B", "C"))$summary
stopifnot(every_site$n_sites == 2, every_site$sites == "A; B", every_site$all_sites_n == 3,
          near(every_site$all_sites_estimate, exp(of_three$estimate), 1e-5), near(every_site$all_sites_conf.low, exp(of_three$conf.low), 1e-5),
          sat$all_sites_n == sat$n_sites, near(sat$all_sites_estimate, sat$estimate))                                   # nobody left out for covariates: the same

disposition <- model_dispositions(marked, c("A", "B", "C", "D", "E", "F"), "M2")
in_disposition <- function(site, model) disposition$status[disposition$site == site & disposition$item == model]
stopifnot(nrow(disposition) == 12, in_disposition("A", "M1") == "received", in_disposition("C", "M1") == "not fitted",
          in_disposition("D", "M1") == "specification differs", in_disposition("E", "M1") == "not usable",
          in_disposition("F", "M1") == "missing", in_disposition("A", "M2") == "missing")    # a site and a model that nobody sent

# Other covariates: left out when the same ones are required, pooled with a note when not. No specification: left out.
other <- transform(specs[1:3, ], status = "fitted", family = "binomial (logit)", covariates_used = c("age; sex", "age; sex", "age"))
stopifnot(identical(is.na(compare_specifications(other)$problem), c(TRUE, TRUE, FALSE)),
          all(is.na(compare_specifications(other, require_same_covariates = FALSE)$problem)),
          compare_specifications(other, require_same_covariates = FALSE)$note[3] != "",
          all(row_status(coefficients[1:2, ])$status == "specification differs"),
          identical(measure_of(c("binomial (logit)", "cause-specific Cox (Efron)", "Fine-Gray subdistribution hazard",
                                 "zero-truncated negative binomial 2 (log)")),
                    c("Odds ratio", "Hazard ratio", "Subdistribution hazard ratio", "Rate ratio")))

# ---- Table 1: the pooled mean and SD are those of all made-up patients in one table ---------------------
ages <- list(A = c(34, 51, 67, 70, 45), B = c(80, 22, 59), C = 41)            # site C has one patient, so no SD
female <- list(A = c(1, 0, 1, NA, 0), B = c(1, 1, 0), C = 0)                  # one value of site A is not known
table1 <- bind_rows(lapply(names(ages), function(site) data.frame(
  site = site, variable = c("Age", "Sex"), kind = c("continuous", "categorical"), level = c(NA, "Female"), group = "Overall",
  n_group = length(ages[[site]]), n_missing = c(0, sum(is.na(female[[site]]))),
  n = c(length(ages[[site]]), sum(female[[site]], na.rm = TRUE)),
  mean = c(mean(ages[[site]]), NA), sd = c(sd(ages[[site]]), NA), stringsAsFactors = FALSE)))
t1 <- pool_table1(table1)
age <- t1[t1$variable == "Age", ]
sex <- t1[t1$variable == "Sex", ]
everyone <- unlist(ages)
stopifnot(near(age$mean, mean(everyone)), near(age$sd, sd(everyone)), age$n == 9, age$n_sites == 3,
          age$cell == sprintf("%.1f (%.1f)", mean(everyone), sd(everyone)), age$cell_kind == "Mean (SD)",
          sex$n == 4, sex$n_group == 9, sex$n_missing == 1, near(sex$percent, 100 * 4 / 8),
          sex$cell == "4 (50.0)", sex$cell_kind == "No. (%)",
          near(pool_table1(table1, percent_of = "all")$percent[2], 100 * 4 / 9),
          all(is.na(t1$median)))                                                # no ranges were given: no pooled median
# A site that gives no SD for several patients: the pooled SD is not known. It is not taken as zero.
stopifnot(is.na(pooled_sd(c(5, 3), c(50, 60), c(NA, 10))), near(pooled_sd(c(1, 1), c(50, 60), c(NA, NA)), sd(c(50, 60))))

# ---- agreement: the cells add up, and the metrics are those of all made-up days ------------------------
days <- data.frame(site = rep(c("A", "B"), c(300, 200)), hospital_id = c(rep(c("H1", "H2", "H3"), each = 100), rep(NA, 200)),
                   ref = rbinom(500, 1, 0.4))
days$idx <- ifelse(rbinom(500, 1, 0.8) == 1, days$ref, 1 - days$ref)           # the signature agrees on 8 days in 10
cells <- days %>%
  group_by(site, hospital_id) %>%
  summarise(trial = "SAT", sensitivity_label = "primary", idx_var = "SAT_delivered_primary", n_hospitalizations = 10,
            TP = sum(ref == 1 & idx == 1), TN = sum(ref == 0 & idx == 0), FP = sum(ref == 0 & idx == 1),
            FN = sum(ref == 1 & idx == 0), n_pairs = n(), .groups = "drop") %>%
  as.data.frame()
agreement <- pool_agreement(cells)$pooled
metric <- function(name, column = "from_summed_cells") agreement[[column]][agreement$metric == name]
observed <- mean(days$ref == days$idx)
chance <- mean(days$ref) * mean(days$idx) + (1 - mean(days$ref)) * (1 - mean(days$idx))
stopifnot(nrow(agreement) == 6, agreement$TP == sum(cells$TP), agreement$FN == sum(cells$FN), agreement$n_pairs == 500,
          metric("Positive percent agreement", "n_hospitals") == 4,               # site B names no hospital: one hospital
          near(metric("Positive percent agreement"), 100 * mean(days$idx[days$ref == 1])),
          near(metric("Negative percent agreement"), 100 * mean(days$idx[days$ref == 0] == 0)),
          near(metric("Overall percent agreement"), 100 * observed),
          near(metric("Positive predictive value"), 100 * mean(days$ref[days$idx == 1])),
          near(metric("Negative predictive value"), 100 * mean(days$ref[days$idx == 0] == 0)),
          near(metric("Kappa"), (observed - chance) / (1 - chance)))

# ---- agreement: the hospitals with a hidden cell stay, as one row of their site -------------------------
hidden <- cells
hidden[1, c("TP", "n_pairs")] <- NA                                               # two hospitals of site A hid a cell
hidden[2, c("FN", "n_pairs")] <- NA
site_totals <- cells %>% group_by(site, trial, sensitivity_label) %>% summarise(across(all_of(CELLS), sum), n_hospitalizations = 30, .groups = "drop") %>% as.data.frame()
kept <- hidden_hospitals_together(hidden, site_totals)
from_kept <- pool_agreement(kept)$pooled
unknown_site <- hidden_hospitals_together(hidden, transform(site_totals, TP = ifelse(site == "A", NA, TP)))          # the site hid its own row
stopifnot(nrow(kept) == 3, kept$n_hospitals_in_row == c(1, 2, 1), kept$n_hospitalizations == c(10, 20, 10), colSums(kept[CELLS]) == colSums(cells[CELLS]),
          kept$n_pairs == c(100, 200, 200), from_kept$n_pairs == 500, from_kept$n_hospitals_compared == 4, from_kept$n_hospitals_together == 2, from_kept$n_hospitals_left_out == 0,
          near(from_kept$from_summed_cells, agreement$from_summed_cells), identical(hidden_hospitals_together(cells, site_totals)[names(cells)], cells),
          identical(unknown_site[names(hidden)], hidden), pool_agreement(unknown_site)$pooled$n_hospitals_left_out == 2)

# ---- every measure of agreement: by hand, and the jackknife ---------------------------------------------
# TP 20, TN 15, FP 5, FN 10: agreement 0.70, by chance 0.50.
by_hand <- measures_of_cells(cbind(TP = 20, TN = 15, FP = 5, FN = 10))[1, ]
stopifnot(identical(names(by_hand), AGREEMENT_MEASURES$measure),
          near(by_hand, c(50, 60, -10, 200 / 3, 75, 70, (200 / 3 + 75) / 2, 80, 60, 40 / 55, 30 / 45, 0.4, 0.4, 250 / sqrt(25 * 30 * 20 * 25), (2 / 3) / 0.25, (1 / 3) / 0.75)),
          is.na(measures_of_cells(cbind(TP = 0, TN = 5, FP = 1, FN = 0))[1, c("Positive percent agreement", "Positive likelihood ratio")]))
measures <- pool_agreement_measures(cells, min_hospitals = 4)
of_measure <- function(name) measures[measures$measure == name, ]
loo <- vapply(1:4, function(i) { one <- colSums(cells[-i, CELLS]); kappa_of_cells(one[["TP"]], one[["TN"]], one[["FP"]], one[["FN"]]) }, 1)
half <- qt(0.975, 3) * sqrt(3 / 4 * sum((loo - metric("Kappa"))^2))
in_shares <- measures$estimate[match(names(AGREEMENT_SHARES), measures$measure)]
stopifnot(nrow(measures) == 16, measures$n_rows == 4, near(of_measure("Kappa")$estimate, metric("Kappa")), near(in_shares, vapply(names(AGREEMENT_SHARES), metric, 1)),
          near(c(of_measure("Kappa")$conf.low, of_measure("Kappa")$conf.high), metric("Kappa") + c(-1, 1) * half),
          all(is.na(pool_agreement_measures(cells)$conf.low)),                                                       # 4 hospitals: no interval
          near(pool_agreement_measures(transform(cells, TN = 1e6, FP = 0), min_hospitals = 4)$conf.high[5], 100))    # not above 100%
# The jackknife of a mean is the interval of Student: hospitals of one size, and the share of days with a trial.
equal <- data.frame(trial = "SAT", sensitivity_label = "primary", TP = c(10, 20, 30, 40, 25), TN = 100 - c(10, 20, 30, 40, 25), FP = 0, FN = 0)
student <- t.test(equal$TP)
stopifnot(near(unlist(pool_agreement_measures(equal)[1, c("estimate", "conf.low", "conf.high")]), c(student$estimate, student$conf.int)))

# ---- the hospital-years that chart the trial ------------------------------------------------------------
charted_years <- function(site, used) data.frame(site, trial = "SAT", hospital_id = c("all", "H1"), n_hospitals = c(3, 1), n_hospitals_used = used, n_years = c(9, 3), n_years_used = 2 * used,
                                                 n_years_screen_only = 1, n_hospitalizations = 900, n_hospitalizations_used = 200 * used, n_eligible_days = 2000,
                                                 n_eligible_days_used = 400 * used, n_delivered = 500, n_delivered_used = 100 * used, n_hospitalizations_no_hospital = 0)
both <- pool_documented_years(rbind(charted_years("A", 1), charted_years("B", 0)))
stopifnot(nrow(both) == 1, both$n_sites == 2, both$n_sites_used == 1, both$n_hospitals == 6, both$n_hospitals_used == 1, both$n_years == 18, both$n_hospitalizations == 1800,
          both$n_hospitalizations_used == 200, both$n_delivered == 1000, is.null(both$n_hospitalizations_no_hospital))

# ---- shares of hospitals: the mixed model, and the summed counts when it cannot be fitted ---------------
# Six hospitals that differ. The model is fitted here once more, directly, and must give the same share.
delivery <- data.frame(site = rep(c("A", "B"), each = 3), hospital_id = as.character(1:6), trial = "SBT", definition = "Main",
                       delivered_column = "SBT_delivered_2min", eligible_column = "SBT_eligible", n_vent_days = 500, n_eligible_days = c(200, 150, 300, 250, 20, 0), n_delivered = c(40, 75, 210, 50, 15, 0))
pooled_delivery <- pool_delivery(delivery, min_total_for_range = 30)
d <- pooled_delivery$pooled
with_days <- delivery[delivery$n_eligible_days > 0, ]
direct <- lme4::glmer(cbind(n_delivered, n_eligible_days - n_delivered) ~ 1 + (1 | hospital_id), data = with_days, family = binomial)
direct_tau2 <- as.data.frame(lme4::VarCorr(direct))$vcov[1]
stopifnot(d$n_hospitals == 5, d$n_sites == 2, d$events == 390, d$total == 920,               # the hospital without eligible days is left out
          near(d$share_overall, 100 * 390 / 920),
          near(d$share_pooled, 100 * plogis(lme4::fixef(direct)[[1]]), 1e-3), near(d$tau2, direct_tau2, 1e-4),
          near(d$median_odds_ratio, exp(sqrt(2 * direct_tau2) * qnorm(0.75)), 1e-3),
          near(d$icc, direct_tau2 / (direct_tau2 + pi^2 / 3), 1e-4),
          d$conf.low < d$share_pooled, d$share_pooled < d$conf.high, grepl("mixed model", d$method), grepl("profile", d$method),
          d$n_hospitals_in_range == 4, near(d$hospital_min, 20), near(d$hospital_max, 70),   # the hospital with 20 days is not in the range
          nrow(pooled_delivery$hospitals) == 5, near(pooled_delivery$hospitals$share[1], 20))

# The main interval of that share: the Wald standard error with a t distribution with (hospitals - 1) degrees of freedom,
# widened by the square root of hospitals / (hospitals - 1), because the variance between hospitals is estimated too low
# with few of them. By hand: a logit of 0 with a standard error of 0.5 from 5 hospitals.
by_hand <- c(-1, 1) * qt(0.975, 4) * 0.5 * sqrt(5 / 4)
direct_logit <- lme4::fixef(direct)[[1]]
direct_se <- sqrt(as.numeric(vcov(direct)[1, 1]))
direct_profile <- suppressMessages(confint(direct, method = "profile", quiet = TRUE))
stopifnot(near(t_interval(0, 0.5, hospitals = 5, level = 0.95), by_hand), near(by_hand, c(-1.5520, 1.5520), 1e-4),
          near(t_interval(0, 0.5, hospitals = 5, level = 0.90), c(-1, 1) * qt(0.95, 4) * 0.5 * sqrt(5 / 4)),
          near(c(d$conf.low, d$conf.high), 100 * plogis(direct_logit + c(-1, 1) * qt(0.975, 4) * direct_se * sqrt(5 / 4)), 1e-2),
          grepl("t interval", d$method))
# Sensitivity: the profile likelihood interval of the share. The variance between hospitals, the median odds ratio and
# the intraclass correlation take their limits from the profile likelihood interval of the standard deviation between hospitals.
sd_limits <- direct_profile[".sig01", ]
stopifnot(near(c(d$profile.low, d$profile.high), 100 * plogis(direct_profile["(Intercept)", ]), 1e-2),
          d$conf.low < d$profile.low, d$profile.high < d$conf.high,                              # with 5 hospitals the t interval is the wider one
          near(c(d$tau2.low, d$tau2.high), sd_limits^2, 1e-3), d$tau2.low <= d$tau2, d$tau2 <= d$tau2.high,
          near(c(d$median_odds_ratio.low, d$median_odds_ratio.high), median_odds_ratio(sd_limits^2), 1e-3),
          near(c(d$icc.low, d$icc.high), latent_icc(sd_limits^2), 1e-3))
# A lower limit that the profile cannot find is the smallest value there can be: no variance, a median odds ratio of 1.
no_lower <- variation_limits(c(NA, 0.8))
stopifnot(no_lower$tau2.low == 0, near(no_lower$tau2.high, 0.64), no_lower$median_odds_ratio.low == 1, no_lower$icc.low == 0,
          near(no_lower$icc.high, latent_icc(0.64)), all(is.na(unlist(variation_limits(c(NA, NA))))))

# One hospital, or hospitals that do not differ: the summed counts with a Wilson or an exact interval, and `method` says so.
alone <- pool_delivery(delivery[1, ])$pooled
alike <- pool_delivery(transform(delivery[1:3, ], n_eligible_days = 100, n_delivered = c(30, 31, 29)), interval_method = "exact", min_hospitals = 2)$pooled
equal <- pool_delivery(transform(delivery[1:3, ], n_eligible_days = 100, n_delivered = 30), min_hospitals = 2)$pooled
few <- pool_delivery(delivery[1:4, ])$pooled                      # four hospitals that differ, fewer than the model needs
four <- pool_delivery(delivery[1:4, ], min_hospitals = 4)$pooled
stopifnot(grepl("summed counts, Wilson interval: fewer than two hospitals", alone$method), near(alone$share_pooled, 20),
          near(c(alone$conf.low, alone$conf.high), 100 * as.numeric(prop.test(40, 200, correct = FALSE)$conf.int)),
          is.na(alone$tau2), is.na(alone$median_odds_ratio), is.na(alone$icc), is.na(alone$profile.low), is.na(alone$tau2.high),
          grepl("summed counts, exact interval: the model finds no variation", alike$method), near(alike$share_pooled, 30),
          grepl("every hospital has the same share", equal$method), near(equal$share_pooled, 30),
          grepl("summed counts, Wilson interval: fewer than 5 hospitals", few$method), is.na(few$tau2), is.na(few$median_odds_ratio),
          near(few$share_pooled, few$share_overall), grepl("mixed model", four$method),
          grepl("days as independent", few$method), grepl("days as independent", alone$method),   # the interval of summed days is too narrow, and says so
          near(c(alike$conf.low, alike$conf.high), 100 * as.numeric(binom.test(90, 300)$conf.int)),
          near(unlist(count_interval(c(0, 10), 10, method = "exact")), c(0, binom.test(10, 10)$conf.int[1], binom.test(0, 10)$conf.int[2], 1)),
          near(median_odds_ratio(0), 1), near(latent_icc(0), 0))

# What glmer says: a convergence message in any wording sends the row to the summed counts. Another warning is kept in `method`.
stopifnot(did_not_converge("Model failed to converge with max|grad| = 0.01"), did_not_converge("convergence code 1 from bobyqa"),
          !did_not_converge("Model is nearly unidentifiable: large eigenvalue ratio"), !did_not_converge(character(0)),
          grepl("nearly unidentifiable", mixed_model_method("Model is nearly unidentifiable: large eigenvalue ratio")),
          grepl("^binomial mixed model of the hospitals; main interval: t interval.*sensitivity: profile likelihood interval$", mixed_model_method(character(0))),
          grepl("the profile likelihood failed", mixed_model_method(character(0), has_profile = FALSE)))
# A count is a whole number of zero or more, and there are never more trials than eligible days.
stopifnot(stops(pool_delivery(transform(delivery, n_delivered = c(40.5, 75, 210, 50, 15, 0)))),
          stops(pool_delivery(transform(delivery, n_delivered = c(-1, 75, 210, 50, 15, 0)))),
          stops(pool_delivery(transform(delivery, n_delivered = c(201, 75, 210, 50, 15, 0)))))

# ---- agreement, sensitivity: positive and negative percent agreement in one model --------------------------
# Twelve made-up hospitals that differ in both. The bivariate model is fitted here once more, directly.
hospitals_12 <- data.frame(site = rep(c("A", "B", "C"), each = 4), hospital_id = as.character(1:12), trial = "SAT", sensitivity_label = "primary",
                           idx_var = "SAT_delivered_primary", n_hospitalizations = 40)
hospital_effect <- rnorm(12, 0, 0.7)
positives <- 400
negatives <- 600
hospitals_12$TP <- rbinom(12, positives, plogis(1 + hospital_effect + rnorm(12, 0, 0.4)))
hospitals_12$FN <- positives - hospitals_12$TP
hospitals_12$TN <- rbinom(12, negatives, plogis(2 - 0.5 * hospital_effect + rnorm(12, 0, 0.4)))
hospitals_12$FP <- negatives - hospitals_12$TN
hospitals_12$n_pairs <- positives + negatives
together <- pool_agreement(hospitals_12, min_hospitals_for_bivariate = 10)$pooled
long <- data.frame(hospital = rep(hospitals_12$hospital_id, 2), metric = rep(c("positive", "negative"), each = 12),
                   events = c(hospitals_12$TP, hospitals_12$TN), others = c(hospitals_12$FN, hospitals_12$FP))
direct_two <- lme4::glmer(cbind(events, others) ~ 0 + metric + (0 + metric | hospital), data = long, family = binomial,
                          control = lme4::glmerControl(optimizer = "bobyqa"))
of_metric <- function(table, name, column) table[[column]][table$metric == name]
two <- c("Positive percent agreement", "Negative percent agreement")
stopifnot(!lme4::isSingular(direct_two),
          near(of_metric(together, two[1], "bivariate_share"), 100 * plogis(lme4::fixef(direct_two)[["metricpositive"]]), 1e-3),
          near(of_metric(together, two[2], "bivariate_share"), 100 * plogis(lme4::fixef(direct_two)[["metricnegative"]]), 1e-3),
          near(of_metric(together, two[1], "bivariate_correlation"), attr(lme4::VarCorr(direct_two)$hospital, "correlation")[1, 2], 1e-3),
          of_metric(together, two[1], "bivariate.low") < of_metric(together, two[1], "bivariate_share"),
          of_metric(together, two[1], "bivariate_share") < of_metric(together, two[1], "bivariate.high"),
          all(is.na(together$bivariate_share[!together$metric %in% two])), all(together$bivariate_note[together$metric %in% two] == ""))
# With fewer hospitals than the minimum the two are not modelled together, and the note says so.
too_few <- pool_agreement(hospitals_12[1:8, ], min_hospitals_for_bivariate = 10)$pooled
stopifnot(all(is.na(too_few$bivariate_share)), all(grepl("fewer than 10 hospitals", too_few$bivariate_note[too_few$metric %in% two])))

# ---- count tables: the median and the quartiles from ranges of days -------------------------------------
# A site writes how many patients have a number of days in each range, both ends included. It merges neighbouring days
# until a range holds at least 11 patients, so no count is hidden and the sites have different ranges. The last range may
# be open. Each quartile is computed twice, with every patient at the start of his range and at its end: the true
# quartile lies between the two. Here are the made-up patients of two sites, and the ranges that each site writes.
stay_of <- list(A = rep(c(1, 2, 3, 4, 5, 7, 9, 35, 44), c(12, 14, 6, 7, 4, 5, 3, 1, 1)),
                B = rep(c(1, 2, 3, 6, 8, 33, 50), c(5, 8, 11, 9, 4, 6, 7)))
stays <- data.frame(site = rep(c("A", "B"), each = 4), group = "Both", from = c(1, 2, 3, 5, 1, 3, 4, 31), to = c(1, 2, 4, NA, 2, 3, 30, NA),
                    n = c(12, 14, 13, 14, 13, 11, 13, 13))
everyone_stays <- unlist(stay_of)
counted <- pool_counts(stays, "ICU_LOS")
both <- counted[counted$group == "Both", ]
stopifnot(sum(stays$n) == length(everyone_stays), identical(counted$group, c("Both", "All groups")), counted$n == 103, counted$n_sites == 2,
          median(everyone_stays) == 3, both$median_low == 3, both$median_high == 4, is.na(both$median),              # the true median, 3, lies between
          quantile(everyone_stays, 0.25) == 2, both$q25 == 2, both$q25_low == 2, both$q25_high == 2,                  # known exactly
          quantile(everyone_stays, 0.75) == 7, both$q75_low == 5, is.na(both$q75_high), is.na(both$q75),              # in an open range at its end
          both$cell == "3 to 4 (2; >4)", both$cell_kind == "Median (IQR)", all(counted$note == ""))
# Ranges of one day each are the days themselves: the quartiles are then exactly those of all patients.
single_days <- data.frame(site = c("A", "A", "B", "B", "B"), group = "Both", from = c(1, 2, 1, 2, 3), to = c(1, 2, 1, 2, 3), n = c(12, 11, 11, 13, 12))
as_patients <- rep(single_days$from, single_days$n)
exact <- pool_counts(single_days, "VFD_28")[1, ]
stopifnot(exact$median == median(as_patients), exact$q25 == quantile(as_patients, 0.25), exact$q75 == quantile(as_patients, 0.75),
          exact$median_low == exact$median_high, exact$cell == "2 (1-2)", exact$outcome == "VFD_28")
# A group of a site with fewer than 11 patients has one row without a count: that group of that site is left out, and named.
small_group <- rbind(stays, data.frame(site = c("A", "B"), group = "Neither", from = c(2, NA), to = c(6, NA), n = c(20, NA)))
with_small <- pool_counts(small_group, "ICU_LOS")
neither <- with_small[with_small$group == "Neither", ]
stopifnot(neither$n == 20, neither$n_sites == 1, neither$median_low == 2, neither$median_high == 6, grepl("fewer than 11 patients at: B", neither$note),
          with_small$n[with_small$group == "All groups"] == 123, grepl("B", with_small$note[with_small$group == "All groups"]),
          with_small$note[with_small$group == "Both"] == "",
          stops(pool_counts(transform(stays, n = n + 0.5), "ICU_LOS")),                                               # a count is a whole number
          stops(pool_counts(transform(stays, to = from - 1), "ICU_LOS")))                                             # a range ends after it starts

# ---- what the independent review of this code found: each case gave a wrong number or none ---------------
# Table 1: a level that one site does not have. That site still counts in the denominator of the level.
types <- data.frame(site = c("A", "B", "B", "C"), variable = "Hospital type", kind = "categorical", group = "Overall",
                    level = c("Academic", "Academic", "Community", NA), n = c(1000, 300, 100, 0),
                    n_group = c(1000, 400, 400, 50), n_missing = c(0, 0, 0, 50), mean = NA, sd = NA, stringsAsFactors = FALSE)
hospital_types <- pool_table1(types)
stopifnot(identical(hospital_types$level, c("Academic", "Community")),              # site C has no value at all: no row of its own
          near(hospital_types$percent, 100 * c(1300, 100) / 1400), near(sum(hospital_types$percent), 100),
          hospital_types$n_group == 1450, hospital_types$n_missing == 50, hospital_types$n_sites == 3,
          near(pool_table1(types, percent_of = "all")$percent, 100 * c(1300, 100) / 1450))
# Table 1: a level that a site hid because it is small. The site hides a second level too, so that the first cannot be
# worked out. What is left of the group for the hidden levels is known: here site A shows 400 of its 500 patients, so
# its two hidden levels hold 100 together, each 1 to 99. Site C also hides how many patients have no value: 1 to 10.
# The made-up truth: site A has 92 and 8 patients in the hidden levels, site C has 5 in its hidden level and 5 without a value.
race <- data.frame(site = rep(c("A", "B", "C"), each = 3), variable = "Race", kind = "categorical", group = "Overall",
                   level = rep(c("White", "Black", "Other"), 3), n = c(400, NA, NA, 200, 60, 20, 150, 40, NA),
                   n_group = rep(c(500, 300, 200), each = 3), n_missing = rep(c(0, 20, NA), each = 3), mean = NA, sd = NA, stringsAsFactors = FALSE)
races <- pool_table1(race)
level_row <- function(level) races[races$level == level, ]
true_n <- c(White = 750, Black = 92 + 60 + 40, Other = 8 + 20 + 5)
true_known <- 500 + 280 + 195
stopifnot(identical(races$level, c("White", "Black", "Other")),
          level_row("White")$n == 750, level_row("White")$n_low == 750, level_row("White")$n_high == 750, level_row("White")$n_sites_hidden == 0,
          is.na(level_row("Black")$n), level_row("Black")$n_low == 1 + 60 + 40, level_row("Black")$n_high == 99 + 60 + 40, level_row("Black")$n_sites_hidden == 1,
          is.na(level_row("Other")$n), level_row("Other")$n_low == 1 + 20 + 1, level_row("Other")$n_high == 99 + 20 + 9, level_row("Other")$n_sites_hidden == 2,
          all(races$n_low <= true_n), all(true_n <= races$n_high),                                                  # the truth lies in every range
          near(level_row("Black")$percent_low, 100 * 101 / (500 + 280 + 199)), near(level_row("Black")$percent_high, 100 * 199 / (500 + 280 + 191)),
          all(races$percent_low <= 100 * true_n / true_known), all(100 * true_n / true_known <= races$percent_high),
          level_row("Black")$cell == "101 to 199 (10.3 to 20.5)", level_row("White")$cell == "750 (76.6 to 77.2)",  # the count is known, the share is not quite
          is.na(level_row("White")$percent), all(races$n_sites == 3))
# Without a hidden cell the range is one point, and the row reads as before.
stopifnot(all(hospital_types$n_low == hospital_types$n), all(hospital_types$n_high == hospital_types$n), all(hospital_types$n_sites_hidden == 0),
          near(hospital_types$percent_low, hospital_types$percent), near(hospital_types$percent_high, hospital_types$percent))

# Table 1: medians and quartiles from ranges. For a measured value such as age, a range holds the values from its start up to,
# not including, its end. The sites have different ranges, so the count of a range is spread evenly over its width, and the
# quartile is read off the added-up distribution. By hand: one site with 10 patients from 0 to 10 and 10 from 10 to 20.
# Spread evenly, the median is 10 and the quartiles are 5 and 15. A second site with 20 patients from 0 to 20 changes nothing.
by_tens <- data.frame(site = "A", variable = "Age", group = "Overall", scale = "continuous", from = c(0, 10), to = c(10, 20), n = c(10, 10))
one_range <- data.frame(site = "B", variable = "Age", group = "Overall", scale = "continuous", from = 0, to = 20, n = 20)
tens <- pool_ranges(by_tens)
stopifnot(tens$median == 10, tens$q25 == 5, tens$q75 == 15, tens$median_low == 5, tens$median_high == 15, tens$n == 20,
          tens$median_cell == "10.0 (5.0-15.0)", tens$median_cell_kind == "Median (IQR)",
          pool_ranges(rbind(by_tens, one_range))$median == 10, pool_ranges(rbind(by_tens, one_range))$q75 == 15)
# Against made-up patients: three sites with ages in ranges of their own, one with an open first and last range.
age_of <- list(A = round(rnorm(400, 62, 14), 1), B = round(rnorm(250, 55, 16), 1), C = round(rnorm(300, 68, 12), 1))
in_ranges <- function(site, edges) {
  counts <- table(cut(age_of[[site]], edges, right = FALSE))
  data.frame(site = site, variable = "Age", group = "Overall", scale = "continuous", from = ifelse(is.finite(head(edges, -1)), head(edges, -1), NA),
             to = ifelse(is.finite(edges[-1]), edges[-1], NA), n = as.numeric(counts))
}
age_ranges <- rbind(in_ranges("A", c(0, 40, 50, 55, 60, 65, 70, 75, 80, 120)), in_ranges("B", c(-Inf, 35, 45, 52, 58, 64, 70, 78, Inf)),
                    in_ranges("C", c(0, 50, 60, 66, 70, 74, 80, 120)))
everyone_age <- unlist(age_of)
pooled_age <- pool_ranges(age_ranges)
true_age <- quantile(everyone_age, c(0.25, 0.5, 0.75), names = FALSE)
from_ranges <- unlist(pooled_age[c("q25", "median", "q75")])
stopifnot(pooled_age$n == 950, all(unlist(pooled_age[c("q25_low", "median_low", "q75_low")]) <= true_age),
          all(true_age <= unlist(pooled_age[c("q25_high", "median_high", "q75_high")])), all(abs(from_ranges - true_age) < 1.5),   # within a fraction of a range
          !near(from_ranges[2], median(vapply(age_of, median, 0)), 0.05))                                           # not a median of the site medians
# A whole number such as the comorbidity score has ranges with both ends included, like the days of a stay.
scores <- transform(stays, variable = "Charlson Comorbidity Index", group = "Overall", scale = "whole")
stopifnot(pool_ranges(scores)$median_low == 3, pool_ranges(scores)$median_high == 4, is.na(pool_ranges(scores)$median),
          pool_ranges(scores)$median_cell == "3 to 4 (2; >4)")
# A site merged a large range with small neighbours: 504 patients from 0 to 1, all but at most 10 of them from 0 to 0.001.
rare_drug <- data.frame(site = "A", variable = "Lorazepam", group = "Overall", scale = "continuous", from = 0, to = 1, n = 504, most_from = 0, most_to = 0.001, outside = 10)
stopifnot(pool_ranges(rare_drug)$median_cell == "0.00 (0.00-0.00)", pool_ranges(rare_drug)$median < 0.001, pool_ranges(rare_drug)$median_high <= 0.001, pool_ranges(rare_drug)$q75_high <= 0.001, pool_ranges(rare_drug)$n == 504)
# Nobody outside: only empty ranges were merged, and the last one was open.
nobody_outside <- data.frame(site = "A", variable = "Episodes", group = "Overall", scale = "whole", from = 0, to = NA, n = 1043, most_from = 1, most_to = 1, outside = 0)
stopifnot(pool_ranges(nobody_outside)$median == 1, pool_ranges(nobody_outside)$median_cell == "1 (1-1)")
# So few patients that the ones outside could hold the quartile: the limits say so.
few_patients <- transform(rare_drug, n = 30)
stopifnot(pool_ranges(few_patients)$median_high <= 0.001, pool_ranges(few_patients)$q75_high == 1)
# A site with fewer than 11 patients in a group sends no count. The pooled Table 1 then says whom the median describes.
too_few <- data.frame(site = "B", variable = "Age", group = "Overall", scale = "continuous", from = 0, to = NA, n = NA)
without_b <- pool_table1(table1, ranges = rbind(transform(by_tens, site = "A"), too_few))
without_b <- without_b[without_b$variable == "Age" & without_b$group == "Overall", ]
stopifnot(identical(unlist(without_b[c("median", "median_n", "median_n_sites")], use.names = FALSE), c(10, 20, 1)),
          isTRUE(grepl("fewer than 11 patients: B", without_b$median_note)))
# The pooled Table 1 takes the medians beside the means. A variable without ranges has none.
medians_beside <- pool_table1(table1, ranges = transform(by_tens, site = "A"))
stopifnot(medians_beside$median[medians_beside$variable == "Age"] == 10, medians_beside$median_cell[medians_beside$variable == "Age"] == "10.0 (5.0-15.0)",
          is.na(medians_beside$median[medians_beside$variable == "Sex"]), all(is.na(t1$median)), "median_low" %in% names(t1))

# A site that gives patients and no mean: the mean and the SD of all patients are not known.
stopifnot(is.na(pooled_mean(c(100, 5), c(NA, 60))), is.na(pooled_sd(c(100, 5), c(NA, 60), c(NA, 6))),
          near(pooled_mean(c(0, 5), c(NA, 60)), 60))                               # a site without a value adds nothing

# Shares: a hospital with an empty count is left out of every metric of its definition, and the row says how many.
empty_cell <- cells
empty_cell$FP[1] <- NA
with_gap <- pool_agreement(empty_cell)$pooled
shares_with_gap <- with_gap[with_gap$metric != "Kappa", ]
stopifnot(all(with_gap$n_hospitals_left_out == 1), all(shares_with_gap$n_hospitals == 3), all(with_gap$TP == sum(cells$TP[-1])),
          all(with_gap$FP == sum(cells$FP[-1])), !is.na(with_gap$from_summed_cells[with_gap$metric == "Kappa"]),
          all(agreement$n_hospitals_left_out == 0),
          pool_delivery(transform(delivery, n_delivered = c(NA, 75, 210, 50, 15, 0)))$pooled$n_hospitals_left_out == 1,
          d$n_hospitals_left_out == 0)
# The same hospital twice in one file would count twice.
stopifnot(stops(pool_delivery(rbind(delivery, delivery[1, ]))))

# Estimates: the check of the scale works for a ratio below 1, whose log is negative.
below_one <- data.frame(site = c("A", "B", "C", "D"), model = "M1", term = "SAT_x", log_estimate = c(-0.6, -0.4, -0.5, -0.3),
                        std.error = 0.2, stringsAsFactors = FALSE)
below_one$estimate <- exp(below_one$log_estimate)
below_one$estimate[3:4] <- below_one$log_estimate[3:4]                           # two sites send the log in place of the ratio
below_one$conf.low <- exp(below_one$log_estimate - 1.96 * 0.2)
below_one$conf.high <- exp(below_one$log_estimate + 1.96 * 0.2)
same_specs <- data.frame(site = c("A", "B", "C", "D"), model = "M1", family = "binomial (logit)", problem = NA_character_, note = "")
scale_checked <- row_status(below_one, specifications = same_specs)
stopifnot(identical(scale_checked$status, c("received", "received", "not usable", "not usable")),
          grepl("log_estimate is not the log of estimate", scale_checked$reason[3]))
# A standard error that is too large for the limits is not on the log scale.
wide <- transform(below_one[1:2, ], std.error = c(0.2, 0.9))
stopifnot(identical(row_status(wide, specifications = same_specs)$status, c("received", "not usable")),
          grepl("standard error", row_status(wide, specifications = same_specs)$reason[2]))
# Two rows of one site for one model and term are not two sites.
twice <- pool_ratios(row_status(rbind(below_one[1:2, ], below_one[2, ], below_one[2, ]), specifications = same_specs), c("model", "term"), pooling_settings())
stopifnot(twice$pooled$n_sites == 1, twice$pooled$sites == "A", !twice$pooled$pooled,
          all(grepl("several rows of this site", twice$by_site$left_out_because[twice$by_site$site == "B"])))

# What most sites have needs more than half of them. Without a majority nothing is the reference.
stopifnot(identical(majority(c("a", "a", "b")), "a"), is.na(majority(c("a", "b"))), is.na(majority(c("a", "a", "b", "b"))),
          identical(majority("a"), "a"), is.na(majority(character(0))))
split_specs <- transform(specs[c(1, 2, 4, 5), ], status = "fitted", family = "binomial (logit)", covariates_used = c("age; sex", "age; sex", "age", "age"),
                         covariates_requested = c("age; sex", "age; sex", "age", "age"))      # what the sites asked for differs, two against two
stopifnot(all(grepl("no covariates and reference levels that most sites have", compare_specifications(split_specs)$problem)),
          all(is.na(compare_specifications(split_specs, require_same_covariates = FALSE)$problem)),
          all(grepl("no model family that most sites have", compare_specifications(transform(split_specs, family = c("a", "a", "b", "b")))$problem)))
# Another outcome definition is another model, whatever its covariates.
other_outcome <- transform(split_specs[1:3, ], covariates_used = "age", covariates_requested = "age",
                           outcome_definition = c("extubation", "extubation", "liberation"))
stopifnot(identical(is.na(compare_specifications(other_outcome)$problem), c(TRUE, TRUE, FALSE)),
          grepl("outcome definition", compare_specifications(other_outcome)$problem[3]))

# The sites are compared by the covariates they asked for. A site drops a 0/1 covariate that fewer than 10 of its patients
# have, or that has one value only: adjusting for a covariate that (almost) nobody has changes nothing, so the site still
# estimates the same quantity. It is pooled, and the note names the covariate. A covariate dropped for another reason, or
# one that nothing explains, is another specification.
asked <- "age; sex; icu_other"
dropping <- data.frame(site = c("A", "B", "C", "D"), model = "M1", status = "fitted", family = "binomial (logit)", covariates_requested = asked,
                       covariates_used = c(asked, "age; sex", "age; sex", "age; icu_other"), reference_levels = "sex=Female; icu_type=medical",
                       stringsAsFactors = FALSE)
why_dropped <- data.frame(site = c("B", "C", "D"), model = "M1", covariate = c("icu_other", "icu_other", "sex"), action = "dropped",
                          reason = c("fewer than 10 patients in the smaller group", "determined by the other covariates", "one value only"),
                          stringsAsFactors = FALSE)
explained <- compare_specifications(dropping, checks = why_dropped)
stopifnot(identical(is.na(explained$problem), c(TRUE, TRUE, FALSE, TRUE)), explained$note[1] == "",
          grepl("dropped at the site, fewer than 10 patients: icu_other", explained$note[2]),
          grepl("dropped at the site, one value only: sex", explained$note[4]), grepl("icu_other", explained$problem[3]),
          identical(is.na(compare_specifications(dropping)$problem), c(TRUE, FALSE, FALSE, FALSE)),           # without the sites' checks nothing is explained
          identical(is.na(compare_specifications(dropping, require_same_covariates = FALSE, checks = why_dropped)$problem), rep(TRUE, 4)))
# The note of a site that is pooled stands in its row, and so in the disposition table.
dropped_rows <- row_status(transform(coefficients[1:4, ], estimate = exp(log_estimate)), specifications = explained)
stopifnot(all(dropped_rows$status == "received"), all(grepl("dropped at the site", dropped_rows$reason[dropped_rows$site == "B"])),
          all(dropped_rows$reason[dropped_rows$site == "A"] == ""))

# Realistic ICU-type reference merging: sites dropping sparse ICU indicators record "icu_type=medical+<dropped>".
# Sites with medical ICU whose dropped ICU types are harmless (including a medical-only site dropping all ICU indicators, S5)
# still pool; a site lacking medical ICU (including surgical-only) or with an unexplained drop does not.
icu_asked <- "age; sex; icu_surgical; icu_neuro; icu_cardiac; icu_other"
icu_specs <- data.frame(
  site = c("S1", "S2", "S3", "S4", "S5", "S6", "S7", "S8"), model = "M1", status = "fitted", family = "binomial (logit)",
  covariates_requested = icu_asked,
  covariates_used = c(icu_asked, "age; sex; icu_surgical; icu_cardiac; icu_other", "age; sex; icu_surgical; icu_neuro; icu_other",
                      "age; sex; icu_surgical; icu_other", "age; sex; icu_surgical; icu_neuro; icu_cardiac; icu_other",
                      "age; sex; icu_surgical; icu_cardiac; icu_other", "age; sex", "age; sex"),
  reference_levels = c("sex=Female; icu_type=medical", "sex=Female; icu_type=medical+neuro", "sex=Female; icu_type=medical+cardiac",
                       "sex=Female; icu_type=medical+neuro+cardiac", "sex=Female; icu_type=surgical", "sex=Female; icu_type=medical+neuro",
                       "sex=Female; icu_type=medical", "sex=Female; icu_type=surgical"),
  stringsAsFactors = FALSE)
icu_checks <- data.frame(
  site = c("S2", "S3", "S4", "S4", "S6", rep("S7", 4), rep("S8", 4)), model = "M1",
  covariate = c("icu_neuro", "icu_cardiac", "icu_neuro", "icu_cardiac", "icu_neuro",
                rep(c("icu_surgical", "icu_neuro", "icu_cardiac", "icu_other"), 2)),
  action = "dropped",
  reason = c("fewer than 10 patients in the smaller group", "one value only", "fewer than 10 patients in the smaller group",
             "one value only", "determined by the other terms", rep("one value only", 8)),
  stringsAsFactors = FALSE)
icu_compared <- compare_specifications(icu_specs, checks = icu_checks)
stopifnot(identical(is.na(icu_compared$problem), c(TRUE, TRUE, TRUE, TRUE, FALSE, FALSE, TRUE, FALSE)),
          grepl("icu_neuro", icu_compared$note[2]), grepl("icu_cardiac", icu_compared$note[3]),
          grepl("reference levels", icu_compared$problem[5]), grepl("reference levels", icu_compared$problem[6]),
          grepl("icu_surgical", icu_compared$note[7]), grepl("reference levels", icu_compared$problem[8]))

# ---- the folders of the sites: files, checksums, versions, and files that are refused -------------------
write_file <- function(table, folder, file) {
  dir.create(dirname(file.path(folder, file)), recursive = TRUE, showWarnings = FALSE)
  write.csv(table, file.path(folder, file), row.names = FALSE)
}
# The manifest of a site: every file of its folder with its checksum, as the site's run writes it.
write_manifest <- function(folder, site, version) {
  files <- setdiff(list.files(folder, recursive = TRUE), paste0(site, "_shared_files_manifest.csv"))
  write_file(data.frame(site = site, definitions_version = version, code_commit = NA, written = "2027-01-01 12:00:00", file = files,
                        bytes = file.size(file.path(folder, files)), md5 = unname(tools::md5sum(file.path(folder, files)))),
             folder, paste0(site, "_shared_files_manifest.csv"))
}
checks <- file.path(tempfile("coordinating_checks_"))
small <- data.frame(group = "Both", VFD_28 = 3, n = 12)
for (site in c("A", "B", "C")) {
  folder <- file.path(checks, paste0("from_", site), "final_no_phi")
  write_file(small, folder, paste0("counts_", site, ".csv"))
  write_file(small, folder, paste0("other_", site, ".csv"))
  if (site == "B") write_file(data.frame(hospitalization_id = 1, recorded_dttm = "2020-01-01 10:00", n = 1), folder, "rows_B.csv")
  write_manifest(folder, site, if (site == "C") "rules-7" else "rules-8")
}
write_file(transform(small, n = 13), file.path(checks, "from_A", "final_no_phi"), "other_A.csv")       # changed after the run
sites <- site_folders(checks)
checked <- check_sites(sites, c("counts_{site}.csv", "other_{site}.csv", "absent_{site}.csv", "rows_{site}.csv"), expected_sites = c("A", "B", "C", "D"))
status <- function(site, item) checked$status[checked$site == site & checked$item == item]
stopifnot(identical(sites$site, c("A", "B", "C")), all(basename(sites$folder) == "final_no_phi"),
          status("A", "counts_{site}.csv") == "received", status("A", "other_{site}.csv") == "checksum differs",
          status("A", "absent_{site}.csv") == "missing", status("A", "manifest") == "received",
          status("B", "rows_{site}.csv") == "refused", grepl("hospitalization_id, recorded_dttm", checked$reason[checked$status == "refused"]),
          status("A", "definitions_version") == "received", status("C", "definitions_version") == "version differs",
          status("D", "folder") == "missing",
          identical(private_columns(c("hospital_id", "n", "Patient_ID", "death_dttm", "time")), c("Patient_ID", "death_dttm")))
# A refused file is never read. The rows of a changed file and of a site with another version are set aside.
stopifnot(is.null(read_all_sites(sites, "rows_{site}.csv")), nrow(read_all_sites(sites, "counts_{site}.csv")) == 3,
          identical(set_aside(sites$site, "other_{site}.csv", checked), c("checksum differs", NA, "version differs")),
          identical(set_aside(sites$site, "other_{site}.csv", checked, use_other_versions = TRUE), c("checksum differs", NA, NA)),
          identical(set_aside(sites$site, "rows_{site}.csv", checked, use_other_versions = TRUE), c(NA, "refused", NA)))
no_version <- checked
no_version$status[no_version$site == "B" & no_version$item == "definitions_version"] <- "missing"
stopifnot(identical(set_aside(sites$site, "counts_{site}.csv", no_version), c(NA, "version not known", "version differs")),
          identical(set_aside(sites$site, "counts_{site}.csv", no_version, use_other_versions = TRUE), rep(NA_character_, 3)),
          stops(check_sites(sites[c(1, 3), ], "counts_{site}.csv")),                       # rules-8 against rules-7: no majority
          check_sites(sites[c(1, 3), ], "counts_{site}.csv", expected_version = "rules-7")$status[2] == "version differs")

# Hospital rows that do not add up to the row of their site.
by_hospital <- data.frame(site = c("A", "A", "B", "B"), trial = "SAT", sensitivity_label = "primary", TP = c(5, 7, 4, 4), TN = c(9, 9, 2, 2))
by_site <- data.frame(site = c("A", "B"), trial = "SAT", sensitivity_label = "primary", TP = c(12, 9), TN = c(18, 4))
problems <- hospital_sum_problems(by_hospital, by_site, c("trial", "sensitivity_label"), c("TP", "TN"))
stopifnot(identical(problems$site, "B"), grepl("SAT primary", problems$reason),
          nrow(hospital_sum_problems(by_hospital, transform(by_site, TP = c(12, 8)), c("trial", "sensitivity_label"), c("TP", "TN"))) == 0,
          mark_file(checked, "counts_{site}.csv", "B", "does not add up", "x")$status[checked$site == "B" & checked$item == "counts_{site}.csv"] == "does not add up")
# A site hides its small counts, so a hidden cell is normal: that definition is not compared, the row says how many were
# not, and the file is used. The check still fails closed for the rest: a cell that was never known, or hospital rows
# without a row of their site, cannot be checked, and neither counts as adding up.
sum_keys <- c("trial", "sensitivity_label")
hidden_cell <- hospital_sum_problems(transform(by_hospital, TP = c(5, NA, 4, 5)), by_site, sum_keys, c("TP", "TN"))
unknown_cell <- hospital_sum_problems(transform(by_hospital, TP = c(5, NA, 4, 5), hidden_counts = ""), by_site, sum_keys, c("TP", "TN"))
no_site_row <- hospital_sum_problems(by_hospital, by_site[1, ], sum_keys, c("TP", "TN"))
check_fails <- fail_closed(c("A", "B"), function() stop("the two tables do not fit together"))
stopifnot(problems$status == "does not add up",
          identical(hidden_cell$site, "A"), hidden_cell$status == "received", grepl("1 of 1 definitions not compared", hidden_cell$reason),
          identical(unknown_cell$site, "A"), unknown_cell$status == "cannot be checked", grepl("not known", unknown_cell$reason),
          identical(no_site_row$site, "B"), no_site_row$status == "cannot be checked", grepl("no site row", no_site_row$reason),
          identical(check_fails$site, c("A", "B")), all(check_fails$status == "cannot be checked"), all(grepl("do not fit together", check_fails$reason)),
          nrow(fail_closed(c("A", "B"), function() problems[0, ])) == 0)

# ---- the guards of the folders: what cannot be verified is not used ------------------------------------
# Every folder below has one kind of trouble. `plain` writes a folder with one count file and its manifest.
guards <- tempfile("coordinating_guards_")
guard_files <- c("counts_{site}.csv", "tables/other_{site}.csv")
plain <- function(site, count, folder = file.path(guards, site), before_manifest = function(folder) NULL) {
  write_file(data.frame(group = "Both", VFD_28 = 3, n = count), folder, paste0("counts_", site, ".csv"))
  before_manifest(folder)
  write_manifest(folder, site, "rules-8")
  invisible(folder)
}
with_mark <- function(columns, folder, file) {           # a CSV file that starts with a byte order mark
  dir.create(dirname(file.path(folder, file)), recursive = TRUE, showWarnings = FALSE)
  writeBin(c(as.raw(c(0xef, 0xbb, 0xbf)), charToRaw(paste0(columns, "\n1,2\n"))), file.path(folder, file))
}
plain("A", 12)
unlink(file.path(plain("B", 13), "B_shared_files_manifest.csv"))                                   # no manifest
writeLines('{"site": "B", "definitions_version": "rules-8"}', file.path(guards, "B", "export_metadata_B.json"))
write_file(small, plain("C", 14), "tables/other_C.csv")                                            # a file that the manifest does not list
folder_d <- plain("D", 15, before_manifest = function(folder) write_file(small, folder, "tables/other_D.csv"))
manifest_d <- read.csv(file.path(folder_d, "D_shared_files_manifest.csv"), stringsAsFactors = FALSE)
write_file(transform(manifest_d, file = gsub("/", "\\", file, fixed = TRUE)), folder_d, "D_shared_files_manifest.csv")   # written on Windows by another tool
cat('"E","rules-8",NA,"2027-01-01","x.csv",1,"abc","one field too many","and another"\n', file = file.path(plain("E", 16), "E_shared_files_manifest.csv"), append = TRUE)
plain("F", 17, before_manifest = function(folder) writeLines("rows of patients", file.path(folder, "patients_F.parquet")))
plain("G", 18, before_manifest = function(folder) with_mark("patient_id,n", folder, "tables/other_G.csv"))
plain("H", 20)
plain("I", 20)                                                                                   # the same content as H under another name
plain("K", 19, folder = file.path(guards, "upload", "K"), before_manifest = function(folder) with_mark("hospital_id,n", folder, "tables/other_K.csv"))
plain("L", 21, folder = file.path(guards, "two", "L"))
plain("M", 22, folder = file.path(guards, "two", "M"))
for (name in c(".hidden", "__MACOSX", "notes")) dir.create(file.path(guards, name))
writeLines("a note", file.path(guards, "notes", "readme.txt"))

guard_sites <- site_folders(guards, guard_files)
not_shared <- other_folders(guards, guard_files)
guarded <- check_sites(guard_sites, guard_files, expected_version = "rules-8")
guard <- function(site, item, column = "status") guarded[[column]][guarded$site == site & guarded$item == item]
md5_b <- unname(tools::md5sum(file.path(guards, "B", "counts_B.csv")))
stopifnot(identical(guard_sites$site, c("A", "B", "C", "D", "E", "F", "G", "H", "I", "K")),      # K is one level deeper; no hidden folder
          identical(sort(not_shared$folder), c("notes", "two")), grepl("several", not_shared$reason[not_shared$folder == "two"]),
          guard("A", "counts_{site}.csv") == "received", guard("A", "content") == "received",
          guard("B", "manifest") == "missing", guard("B", "counts_{site}.csv") == "not verified", grepl(md5_b, guard("B", "counts_{site}.csv", "reason")),
          guard("C", "counts_{site}.csv") == "received", guard("C", "tables/other_{site}.csv") == "not verified",
          guard("D", "counts_{site}.csv") == "received", guard("D", "tables/other_{site}.csv") == "received",
          guard("E", "manifest") == "not usable", guard("E", "counts_{site}.csv") == "not verified",
          guard("F", "patients_F.parquet") == "refused", guard("F", "counts_{site}.csv") == "received",
          guard("G", "tables/other_{site}.csv") == "refused", grepl("patient_id", guard("G", "tables/other_{site}.csv", "reason")),
          guard("H", "content") == "same content", guard("I", "content") == "same content", grepl("I", guard("H", "content", "reason")),
          guard("K", "tables/other_{site}.csv") == "received")
# What is not verified, and a site that sent the content of another, is set aside. An accepted md5 lets one reviewed file in.
accepted <- check_sites(guard_sites, guard_files, expected_version = "rules-8", accepted_checksums = md5_b)
stopifnot(identical(set_aside(guard_sites$site, "counts_{site}.csv", guarded),
                    c(NA, "not verified", NA, NA, "not verified", NA, NA, "same content", "same content", NA)),
          identical(set_aside(guard_sites$site, "tables/other_{site}.csv", guarded)[c(3, 7)], c("not verified", "refused")),
          accepted$status[accepted$site == "B" & accepted$item == "counts_{site}.csv"] == "accepted by checksum",
          is.na(set_aside(guard_sites$site, "counts_{site}.csv", accepted)[2]),
          set_aside(guard_sites$site, "counts_{site}.csv", accepted)[5] == "not verified")      # only the file with that md5
# The byte order mark is taken off in any locale, so that the first column keeps its name: patient_id is refused, hospital_id is read.
marked_file <- file.path(guards, "G", "tables", "other_G.csv")
locale <- Sys.getlocale("LC_CTYPE")
invisible(Sys.setlocale("LC_CTYPE", "C"))
columns_in_c_locale <- csv_columns(marked_file)
invisible(Sys.setlocale("LC_CTYPE", locale))
others_read <- read_all_sites(guard_sites, "tables/other_{site}.csv")
stopifnot(identical(columns_in_c_locale, c("patient_id", "n")), identical(csv_columns(marked_file), c("patient_id", "n")),
          identical(sort(unique(others_read$site)), c("C", "D", "K")), "hospital_id" %in% names(others_read))   # G is refused and never read
# Columns that look like an identifier, a date or a time are refused by their pattern. Counts and names of hospitals and sites are not.
refused_names <- c("subject_id", "hadm_id", "stay_id", "csn", "recorded_dttm_min", "death_date", "admission_time", "birth_year", "zip_code", "pat_mrn")
allowed_names <- c("hospital_id", "site_id", "n_hospitalizations", "time", "death_time_conflict", "n_patients", "idx_var", "median")
stopifnot(identical(private_columns(c(refused_names, allowed_names)), refused_names),
          identical(is_raw_data(c("a.parquet", "b.RDS", "c.csv", "d.sas7bdat", "e.png", "f.tsv", "g.json")), c(TRUE, TRUE, FALSE, TRUE, FALSE, TRUE, FALSE)))

# One site's file with a cell that is not a number, without a line, or with an impossible count: that site is named
# with the reason, and the files of the other sites are read.
reading <- tempfile("coordinating_reading_")
write_file(small, file.path(reading, "A"), "counts_A.csv")
write_file(transform(small, n = "<11"), file.path(reading, "B"), "counts_B.csv")
dir.create(file.path(reading, "C"))
invisible(file.create(file.path(reading, "C", "counts_C.csv")))                                 # a file without a line
write_file(transform(small, n = 2.5), file.path(reading, "D"), "counts_D.csv")
write_file(data.frame(hospital_id = "1", n_eligible_days = 10, n_delivered = 11), file.path(reading, "E"), "counts_E.csv")
read <- read_sites(site_folders(reading, "counts_{site}.csv"), "counts_{site}.csv")
why <- function(site) read$problems$reason[read$problems$site == site]
stopifnot(identical(unique(read$table$site), "A"), identical(read$problems$site, c("B", "C", "D", "E")),
          grepl("column n", why("B")), grepl("<11", why("B"), fixed = TRUE), grepl("cannot be read", why("C")),
          grepl("whole number", why("D")), grepl("n_delivered", why("E")))
# A file without a column that its kind must have cannot be used either, and the reason names the column.
without_column <- read_sites(site_folders(reading, "counts_{site}.csv")[1, ], "counts_{site}.csv", required = c("group", "from", "to", "n"))
stopifnot(is.null(without_column$table), without_column$problems$site == "A", grepl("no column: from, to", without_column$problems$reason))

# An empty cell is a count that the site hid on purpose. "NA" is a count that was never known. The two are kept apart.
write_file(data.frame(hospital_id = c("1", "2", "3"), TP = c("40", "", "NA"), TN = c("", "5", "7")), file.path(reading, "A"), "cells_A.csv")
cells_read <- read_all_sites(site_folders(reading, "counts_{site}.csv")[1, ], "cells_{site}.csv")
stopifnot(identical(cells_read$TP, c(40L, NA, NA)), identical(cells_read$hidden_counts, c("TN", "TP", "")),
          identical(is_hidden(cells_read, "TP"), c(FALSE, TRUE, FALSE)), identical(is_hidden(cells_read, "TN"), c(TRUE, FALSE, FALSE)),
          identical(is_hidden(data.frame(TP = c(1, NA)), "TP"), c(FALSE, TRUE)))            # a table made by hand: an empty count is a hidden one

# The manifest says whether the site's run was complete, and whether its code had changes that were not committed.
# A run that was not complete is set aside. Uncommitted changes are reported and the site is used.
runs <- tempfile("coordinating_runs_")
with_run <- function(site, count, run_status, uncommitted) {
  folder <- plain(site, count, folder = file.path(runs, site))
  manifest <- read.csv(file.path(folder, paste0(site, "_shared_files_manifest.csv")), stringsAsFactors = FALSE)
  write_file(transform(manifest, run_status = run_status, uncommitted_changes = uncommitted), folder, paste0(site, "_shared_files_manifest.csv"))
}
with_run("A", 31, "complete", "false")
with_run("B", 32, "failed: 04_sbt_both.py", "false")
with_run("C", 33, "complete", "true")
plain("D", 34, folder = file.path(runs, "D"))                                                  # a manifest without the two columns
run_sites <- site_folders(runs, guard_files)
run_checked <- check_sites(run_sites, guard_files, expected_version = "rules-8")
of_run <- function(site, item, column = "status") run_checked[[column]][run_checked$site == site & run_checked$item == item]
stopifnot(of_run("A", "run_status") == "received", of_run("B", "run_status") == "run not complete", grepl("04_sbt_both.py", of_run("B", "run_status", "reason")),
          of_run("C", "uncommitted_changes", "reason") == "true", of_run("A", "uncommitted_changes", "reason") == "false",
          of_run("D", "run_status") == "missing",
          identical(set_aside(run_sites$site, "counts_{site}.csv", run_checked), c(NA, "run not complete", NA, NA)))

# Beside each pooled estimate stand the patients or days and the events of the sites in it, added up from the sites'
# model files. A number that one of those sites hid makes the sum unknown, and the note says where.
model_numbers <- data.frame(site = c("A", "B", "C"), model = "M1", n_rows = c(900, 700, 500), n_hospitalizations = c(300, 250, 200),
                            n_events = c(120, NA, 80), stringsAsFactors = FALSE)
summed <- with_model_counts(data.frame(model = "M1", term = c("SAT_x", "SBT_x"), sites = c("A; C", "A; B; C"), note = "", stringsAsFactors = FALSE), model_numbers)
stopifnot(identical(summed$n_patients_or_days, c(1400, 2100)), identical(summed$n_hospitalizations, c(500, 750)),
          summed$n_events[1] == 200, is.na(summed$n_events[2]), summed$note[1] == "", grepl("n_events is hidden at: B", summed$note[2]),
          all(is.na(with_model_counts(data.frame(model = "M1", term = "SAT_x", sites = "", note = ""), model_numbers)$n_events)))

# Do the numbers of patients of a site agree where they should? The flow diagram, Table 1 and the models count the same
# hospitalizations: those with a ventilator day. A model may leave some out, and never has more. Reported, and nothing is set aside.
numbers <- data.frame(site = c("A", "B", "C", "D"), flow_diagram = c(300, 310, 300, 300), table1 = c(300, 300, 300, NA),
                      largest_model = c(300, 290, 305, 300), stringsAsFactors = FALSE)
agree <- site_checks(numbers)
result_of <- function(site, check) agree$result[agree$site == site & agree$check == check]
stopifnot(identical(unique(agree$check), c("flow diagram = Table 1", "no model has more hospitalizations than Table 1")),
          result_of("A", "flow diagram = Table 1") == "agree", result_of("B", "flow diagram = Table 1") == "differ",
          result_of("D", "flow diagram = Table 1") == "not compared: a number is hidden or missing",
          result_of("B", "no model has more hospitalizations than Table 1") == "agree",
          result_of("C", "no model has more hospitalizations than Table 1") == "differ", nrow(agree) == 8)
# The number of the flow diagram is read from the site's file of ventilator days.
flow_line <- function(id, label, n) list(id = id, label = label, n = n)
flow_file <- function(site_folder, site, few, left, diagram = "vent_days") {
  nodes <- list(list(kind = "box", id = "icu_days", lines = list(flow_line("days", "Days in the ICU", 9000))),
                list(kind = "exclusion", id = "not_vent_day", lines = list(flow_line("total", "Excluded", 9000 - left), flow_line("few", "A rare reason", few))),
                list(kind = "box", id = "vent_days", lines = list(flow_line("days", "Ventilator days", left), flow_line("hospitalizations", "Hospitalizations", 300))))
  folder <- file.path(site_folder, "flow_diagrams")
  dir.create(folder, recursive = TRUE, showWarnings = FALSE)
  writeLines(jsonlite::toJSON(list(diagram = diagram, nodes = nodes), auto_unbox = TRUE, null = "null"), file.path(folder, paste0("consort_", diagram, "_", site, ".json")))
}
flow_file(file.path(reading, "A"), "A", 20, 4000)
stopifnot(flow_diagram_count(file.path(reading, "A"), "A") == 300, is.na(flow_diagram_count(file.path(reading, "B"), "B")))

# The flow diagrams are added up line by line. A number that one site hid makes the sum unknown, and the sum of the others is kept.
flow_file(file.path(reading, "B"), "B", NULL, 5000)
both <- bind_rows(flow_rows(file.path(reading, "A"), "A", "vent_days"), flow_rows(file.path(reading, "B"), "B", "vent_days"))
flow <- pool_flow(both)
stopifnot(identical(flow$line, c("days", "total", "few", "days", "hospitalizations")), identical(flow$n, c(18000, 9000, NA, 9000, 600)),
          identical(flow$n_shown, c(18000, 9000, 20, 9000, 600)), identical(flow$n_sites_hidden, c(0, 0, 1, 0, 0)), all(flow$n_sites == 2),
          is.null(flow_rows(file.path(reading, "C"), "C", "vent_days")),
          inherits(try(pool_flow(both[-1, ]), silent = TRUE), "try-error"))        # the sites must have the same steps

# ---- the figures: each one is drawn once and saved at its final size ------------------------------------
figures <- tempfile("coordinating_figures_")
dir.create(figures)
sat_sites <- pooled$by_site[pooled$by_site$term == "SAT_x", ]
forest_rows <- site_forest_rows(sat_sites, sat)
stopifnot(identical(forest_rows$kind, c("estimate", "estimate", "single", "single", "single", "pooled")),   # C, D and E are not in the pool
          identical(site_forest_rows(sat_sites[1, ], transform(sat, pooled = FALSE))$kind, "estimate"),   # one site: no pooled row
          identical(tail(site_forest_rows(sat_sites, transform(sat, pi.low = 0.5, pi.high = 3))$kind, 1), "prediction"),
          identical(forest_text(forest_rows)[c(1, 3)], c("1.11 (0.75-1.64)", "Not estimated")),
          identical(ratio_text(c(0.004, 0.02, 1.234, 12.34, 123.4, NA)), c("<0.01", "0.02", "1.23", "12.3", "123", "")),   # never "0.00" for a ratio
          identical(ratio_axis(must = c(0.8, 1.9), would = c(0.01, 50))$limits, c(0.25, 4)),                 # a wide interval does not stretch the axis
          identical(ratio_axis(must = c(0.8, 10), would = 1)$limits, c(1 / 16, 16)),
          identical(interval_name(0.95), "95% CI"), identical(interval_name(0.9), "90% CI"),                 # the labels follow the level
          identical(forest_header(0.9), "Estimate (90% CI)"))
definitions <- data.frame(trial = rep(c("SAT", "SBT"), each = 3), definition = rep(c("S10_trial_peep5_SBT", "Main", "S2_5min_SBT"), 2),
                          pooled = c(TRUE, TRUE, FALSE, TRUE, TRUE, TRUE), estimate = c(1.2, 1.5, NA, 0.8, 2, 1.1))
definitions$conf.low <- definitions$estimate / 1.5
definitions$conf.high <- definitions$estimate * 1.5
stopifnot(identical(definition_forest_rows(definitions)$label[1:4], c("SAT", "Main definition", "S2: SBT of 5 minutes", "S10: trial at PEEP of 5 or less")),
          identical(definition_label("S99_new_rule"), "S99 new rule"))                       # a name without a label is still shown
# Every definition that the sites fit or count has a label for the figure.
site_definitions <- unique(unlist(regmatches(plan <- readLines("code/helper/plan.R", warn = FALSE), gregexpr("\\bS[0-9]+_[A-Za-z0-9_]+(?= *= *c\\()", plan, perl = TRUE))))
stopifnot(length(site_definitions) >= 13, all(c(site_definitions, "S8_or_extubated_SAT", "Main") %in% names(DEFINITION_LABELS)))
saved <- c(save_figure(site_forest(sat_sites, sat, "Odds ratio (95% CI)", show_weights = TRUE), file.path(figures, "sites"), 7, forest_height(6)),
           save_figure(definition_forest(definitions, "Odds ratio (95% CI)"), file.path(figures, "definitions"), 7, forest_height(8)),
           save_figure(delivery_plot(pooled_delivery$hospitals, pooled_delivery$pooled), file.path(figures, "delivery"), 5, 3.2))
# A computer without the Cairo devices still gets its figures. Each device is tried once on a small drawing in a temporary
# file, and the first one that writes a file is used. Here the first fails and the second opens nothing.
tried <- working_device(list(broken = function(path, width, height) stop("the Cairo module cannot be loaded"),
                             nothing = function(path, width, height) invisible(NULL),
                             plain = function(path, width, height) grDevices::pdf(path, width = width, height = height, family = "Helvetica")),
                        "Helvetica", ".pdf")
without_cairo <- choose_devices(skip = c("cairo_pdf", "png, type cairo"))
use_devices(without_cairo)
fallback_font <- figure_font()
fallback_files <- save_figure(site_forest(sat_sites, sat, "Odds ratio (95% CI)", show_weights = TRUE), file.path(figures, "fallback"), 7, forest_height(6))
use_devices(choose_devices())
stopifnot(tried == "plain", stops(working_device(list(broken = function(path, width, height) stop("no device")), "Helvetica", ".pdf")),
          without_cairo$pdf == "pdf with Helvetica", without_cairo$png == "png", without_cairo$font == "Helvetica", fallback_font == "Helvetica",
          file.exists(fallback_files), file.size(fallback_files) > 1000,
          stops(save_figure(ggplot(), file.path(figures, "no_such_folder", "figure"), width = 7, height = 3)),   # a figure that is not written stops
          !file.exists("Rplots.pdf"))
# When no site can be used, no definition has an estimate: the figure is still drawn, and every row says so.
none_estimated <- save_figure(definition_forest(transform(definitions, pooled = FALSE, estimate = NA_real_, conf.low = NA_real_, conf.high = NA_real_),
                                                "Odds ratio (95% CI)"), file.path(figures, "none"), 7, forest_height(8))
stopifnot(file.exists(none_estimated))
# The plot is built before its file is opened. Built while the file was open, the first figure of a session had a gap above its axis title.
device_at_build <- NULL
invisible(save_figure({ device_at_build <- grDevices::dev.cur(); ggplot() }, file.path(figures, "built_first"), 7, 3))
stopifnot(device_at_build == 1)
stopifnot(file.exists(saved), file.size(saved) > 1000, sum(grepl("[.]pdf$", saved)) == 3, sum(grepl("[.]png$", saved)) == 3,
          stops(save_figure(ggplot(), file.path(figures, "wrong_width"), width = 6, height = 3)),
          stops(save_figure(ggplot(), file.path(figures, "too_high"), width = 7, height = 10)),
          is.null(theme_jama()$panel.grid$colour), inherits(theme_jama()$plot.title, "element_blank"))       # no gridlines, no title

# ---- the whole script on three made-up sites --------------------------------------------------------
# Every site sends the same kinds of file. Their SAT estimates are the three of the first test, so the pooled odds
# ratio is known. Site C could not fit the landmark model, and sends no table of ICU stays.
model_rows_of <- function(model, log_sat, fitted = TRUE) {
  data.frame(term = c("SAT_delivered_primary", "SBT_delivered_2min", "age"), model = model,
             log_estimate = if (fitted) c(log_sat, 0.2, 0.01) else NA, std.error = if (fitted) c(0.2, 0.3, 0.01) else NA,
             warnings = if (fitted) NA else "not fitted: nobody has the event", n = 400, n_hospitals = 2, single_hosp = FALSE) %>%
    mutate(estimate = exp(log_estimate), conf.low = exp(log_estimate - 1.96 * std.error), conf.high = exp(log_estimate + 1.96 * std.error),
           p.value = 0.5)
}
write_site <- function(root, site, log_sat, version = checkout_version(), site_cells = cells[cells$site == "A", -1],
                       site_delivery = delivery[delivery$site == "A", -1]) {
  folder <- file.path(root, site)
  models <- c("A3_primary_discrete_time", "A3_S1_modified_SAT", "A3_known_effect_SBT_eligible_days", "A4_part2_landmark",
              "A3_discordant_SAT_primary_4grp")
  write_file(model_rows_of(models[1], log_sat), folder, paste0("A3_tte_outcomes/models/", site, "_A3_dt_primary_coefs.csv"))
  write_file(data.frame(model = models, family = "binomial (logit)", covariates_used = "age", reference_levels = "sex=Female",
                        status = c("fitted", "fitted", "fitted", if (site == "C") "not fitted" else "fitted", "fitted")),
             folder, paste0("diagnostics/", site, "_model_specs_a345.csv"))
  definitions <- rbind(model_rows_of(models[1], log_sat)[1:2, ], model_rows_of(models[2], log_sat + 0.1)[1:2, ])
  write_file(data.frame(analysis = "A3", outcome = "Extubation, per day (OR)", definition = rep(c("Main", "S1_modified_SAT"), each = 2),
                        trial = c("SAT", "SBT"), definitions),
             folder, paste0("diagnostics/", site, "_sensitivity_definitions_all.csv"))
  known <- transform(model_rows_of(models[3], log_sat)[2, ], term = "SBT_trial")
  write_file(data.frame(trial = "SBT", view = "eligible_days", question = "Eligible days only", known),
             folder, paste0("A3_tte_outcomes/models/", site, "_A3_known_effect_tests.csv"))
  disc_site <- transform(model_rows_of(models[5], log_sat)[1:2, ], term = c("SAT_sig_only", "SAT_fs_only"))
  write_file(data.frame(trial = "SAT", gate = "primary", model_role = "four_group", disc_site),
             folder, paste0("A3_tte_outcomes/models/", site, "_A3_discordant_validity_coefs.csv"))
  write_file(data.frame(model = models[5],
                        term_1 = c("SAT_sig_only", "SAT_fs_only", "SAT_sig_only", "SAT_fs_only"),
                        term_2 = c("SAT_sig_only", "SAT_fs_only", "SAT_fs_only", "SAT_sig_only"),
                        covariance = c(0.04, 0.09, 0.01, 0.01)),
             folder, paste0("diagnostics/", site, "_model_vcov_a345.csv"))
  write_file(transform(model_rows_of(models[4], log_sat, fitted = site != "C"), sensitivity = "landmark"),
             folder, paste0("A5_mort_outcomes/models/", site, "_A345_landmark_coefs.csv"))
  write_file(table1[table1$site == "A", -1], folder, paste0("diagnostics/", site, "_table1_pooling.csv"))
  write_file(site_cells, folder, paste0("A2_criterion/models/", site, "_A2_confusion_by_hospital.csv"))
  site_row <- site_cells %>% group_by(trial, sensitivity_label) %>% summarise(across(c(TP, TN, FP, FN), sum), .groups = "drop")
  if (site == "B") site_row$TP <- site_row$TP + 1                               # the hospitals of site B do not add up to its site row
  write_file(site_row, folder, paste0("A2_criterion/models/", site, "_A2_confusion_matrix.csv"))
  write_file(charted_years(site, 1)[-1], folder, paste0("diagnostics/", site, "_flowsheet_documented_years.csv"))
  write_file(site_delivery, folder, paste0("diagnostics/", site, "_delivery_counts_by_hospital.csv"))
  write_file(by_tens[-1], folder, paste0("diagnostics/", site, "_table1_ranges.csv"))
  write_file(data.frame(group = c("Both", "Neither"), from = c(20, 0), to = c(20, 0), n = c(30, 12)), folder, paste0("A4_VFD_outcomes/models/", site, "_A4_vfd_counts.csv"))
  if (site != "C") write_file(stays[stays$site == "A", -1], folder, paste0("A5_mort_outcomes/models/", site, "_A5_los_counts.csv"))
  for (diagram in names(FLOW_FILES)) flow_file(folder, site, 20, 4000, diagram)
  for (trial in c("SAT", "SBT")) {
    factors <- c("(Intercept)", "age", if (trial == "SBT") "sedation_prior")                    # every SAT-eligible day has a sedative: no estimate
    write_file(transform(model_rows_of("", log_sat)[seq_along(factors), ], term = factors, trial = trial, model = NULL), folder,
               paste0("A6_benchmark_outcomes/models/", site, "_A6_", trial, "_glmm_coefs.csv"))
  }
  writeLines(sprintf('{"site": "%s", "definitions_version": "%s"}', site, version), file.path(folder, paste0("export_metadata_", site, ".json")))
  write_manifest(folder, site, version)
}
input <- tempfile("coordinating_input_")
output <- tempfile("coordinating_output_")
for (i in 1:3) write_site(input, c("A", "B", "C")[i], y[i])
BAYES_TAU_PRIOR_SCALE <- 0.5                    # this run has the Bayesian sensitivity; the others leave it out to stay fast
invisible(capture.output(run <- main(input, output)))
BAYES_TAU_PRIOR_SCALE <- NA

read_output <- function(file) read.csv(file.path(output, file), stringsAsFactors = FALSE)
expected <- c("disposition.csv", "flow_pooled.csv", "delivery_factors_pooled.csv", "table1_pooled.csv", "agreement_pooled.csv", "agreement_measures.csv", "agreement_by_hospital.csv",
              "flowsheet_years_pooled.csv", "outcome_models_pooled.csv", "outcome_models_by_site.csv",
              "definitions_pooled.csv", "known_effect_pooled.csv", "discordant_validity_pooled.csv", "landmark_pooled.csv", "delivery_pooled.csv", "delivery_by_hospital.csv",
              "vfd_los_pooled.csv", "methods_as_run.txt")
figure_files <- list.files(file.path(output, "figures"))
stopifnot(file.exists(file.path(output, expected)),
          c("forest_A3_primary_discrete_time_SAT_delivered_primary.pdf", "forest_A3_primary_discrete_time_SAT_delivered_primary.png",
            "forest_definitions_A3_Extubation_per_day_OR.pdf", "delivery_by_hospital.pdf", "delivery_by_hospital.png") %in% figure_files)

# The pooled odds ratio of the SAT is the one worked out by hand above. Covariates are not pooled.
models <- read_output("outcome_models_pooled.csv")
main_sat <- models[models$model == "A3_primary_discrete_time" & models$term == "SAT_delivered_primary", ]
stopifnot(!"age" %in% models$term, main_sat$role == "primary", main_sat$measure == "Odds ratio", main_sat$n_sites == 3, main_sat$pooled,
          near(main_sat$estimate, exp(mean(y)), 1e-4), near(main_sat$tau2, var(y) - se^2, 1e-4),
          near(main_sat$conf.low, exp(mean(y) - qt(0.975, 2) * hk_se), 1e-3), near(main_sat$common_estimate, exp(mean(y)), 1e-4),
          nrow(read_output("outcome_models_by_site.csv")) == 6, nrow(read_output("definitions_pooled.csv")) == 4,
          !has_bayesmeta || (near(main_sat$bayes_estimate, exp(mean(y)), 1e-3) && main_sat$bayes_conf.low > main_sat$conf.low &&
                             main_sat$bayes_conf.high < main_sat$conf.high && main_sat$bayes_tau > 0),   # the narrower interval with three sites
          has_bayesmeta || is.na(main_sat$bayes_estimate))

# Site C has no landmark estimate: two sites are pooled, and the disposition says why C is not among them.
disc_pooled_e2e <- read_output("discordant_validity_pooled.csv")
disc_contrast_e2e <- disc_pooled_e2e[disc_pooled_e2e$model_role == "contrast_sig_vs_fs", ]
stopifnot(nrow(disc_contrast_e2e) == 1L, disc_contrast_e2e$n_sites == 3L,
          disc_contrast_e2e$measure == "Ratio of odds ratios",
          disc_contrast_e2e$term == "SAT_sig_only_vs_fs_only",
          near(disc_contrast_e2e$estimate, exp(mean(y - 0.2)), 1e-4))
landmark <- read_output("landmark_pooled.csv")
final <- read_output("disposition.csv")
final_status <- function(site, item) final$status[final$site == site & final$item == item]
stopifnot(landmark$n_sites == 2, landmark$sites == "A; B", landmark$n_sites_with_rows == 3,
          final_status("C", "A4_part2_landmark") == "not fitted", final_status("A", "A4_part2_landmark") == "received",
          final_status("C", FILES[["los_counts"]]) == "missing", final_status("A", FILES[["los_counts"]]) == "received",
          final_status("B", FILES[["agreement"]]) == "does not add up", final_status("A", FILES[["agreement"]]) == "received",
          final_status("A", "A5_mortality_logistic") == "missing")                 # a secondary model that no site sent

# Counts add up over the sites that can be used. The agreement of site B is set aside.
pooled_t1 <- read_output("table1_pooled.csv")
pooled_agreement <- read_output("agreement_pooled.csv")
pooled_days <- read_output("vfd_los_pooled.csv")
stopifnot(pooled_t1$n[pooled_t1$variable == "Age"] == 15, pooled_t1$n_sites == 3, pooled_t1$median[pooled_t1$variable == "Age"] == 10,
          pooled_agreement$n_sites[1] == 2, pooled_agreement$TP[1] == 2 * sum(cells$TP[cells$site == "A"]),
          pooled_days$n[pooled_days$outcome == "VFD_28" & pooled_days$group == "All groups"] == 3 * 42,
          pooled_days$n_sites[pooled_days$outcome == "ICU_LOS"] == 2,
          nrow(read_output("delivery_by_hospital.csv")) == 9)

methods <- readLines(file.path(output, "methods_as_run.txt"))
stopifnot(any(grepl("REML", methods)), any(grepl('test = "adhoc"', methods, fixed = TRUE)), any(grepl("^  metafor [0-9]", methods)),
          any(grepl("does not check a site's small counts", methods)), any(grepl("did not change during the run", methods)),
          any(grepl("does not add up", methods)), any(grepl(if (has_bayesmeta) "Sensitivity B, columns bayes_: a Bayesian random-effects model" else "Sensitivity B, columns bayes_: EMPTY", methods)))

# A second run into the same folder stops: the outputs of two runs must not mix.
stopifnot(stops(main(input, output)))

# A site that sends none of the count files: those products are skipped with the reason, and the run ends.
only_models <- tempfile("coordinating_models_only_")
for (i in 1:2) write_site(only_models, c("A", "B")[i], y[i])
count_files <- c(FILES[c("table1", "agreement", "delivery", "vfd_counts", "los_counts")], FLOW_FILES)
for (site in c("A", "B")) unlink(site_file(file.path(only_models, site), site, count_files))
output_models <- tempfile("coordinating_output_models_")
invisible(capture.output(second <- main(only_models, output_models)))
stopifnot(length(second$skipped) == 7, any(grepl("no site sent a flow diagram", second$skipped)),
          all(vapply(unname(FILES[c("table1", "agreement", "delivery", "vfd_counts", "los_counts")]), function(file) any(grepl(file, second$skipped, fixed = TRUE)), logical(1))),
          file.exists(file.path(output_models, c("outcome_models_pooled.csv", "disposition.csv", "methods_as_run.txt"))),
          nrow(read.csv(file.path(output_models, "outcome_models_leave_one_out.csv"))) == 0,        # two sites: nobody to leave out
          !file.exists(file.path(output_models, c("table1_pooled.csv", "delivery_pooled.csv", "vfd_los_pooled.csv"))),
          any(grepl("^SKIPPED \\(7\\)", readLines(file.path(output_models, "methods_as_run.txt")))))

# The sites must have run the definitions version of this checkout: the one in config/abtrise_params.yaml, which
# script 01 carries as SPEC_VERSION. Sites with another version are set aside, and nothing of theirs is pooled.
stopifnot(grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}-rules-[0-9]+$", checkout_version()),
          any(grepl(paste0('SPEC_VERSION <- "', checkout_version(), '"'), readLines("code/ABTRISE_01_setup_c.R", warn = FALSE), fixed = TRUE)),
          identical(expected_version("this checkout"), checkout_version()), identical(expected_version("rules-1"), "rules-1"),
          is.null(expected_version(NULL)))
other_version <- tempfile("coordinating_other_version_")
for (i in 1:2) write_site(other_version, c("A", "B")[i], y[i], version = "2026-01-01-rules-1")
output_version <- tempfile("coordinating_output_version_")
invisible(capture.output(third <- main(other_version, output_version)))
third_status <- read.csv(file.path(output_version, "disposition.csv"), stringsAsFactors = FALSE)
third_models <- read.csv(file.path(output_version, "outcome_models_pooled.csv"), stringsAsFactors = FALSE)
stopifnot(all(third_status$status[third_status$item == "definitions_version"] == "version differs"),
          all(third_models$n_sites == 0), !any(third_models$pooled),
          !file.exists(file.path(output_version, c("table1_pooled.csv", "delivery_pooled.csv"))),
          any(grepl(paste("Expected definitions version:", checkout_version()), readLines(file.path(output_version, "methods_as_run.txt")), fixed = TRUE)))

# ---- the whole script when sites send trouble: each kind is named, and the other sites are pooled --------
# Three good sites with the SAT estimates of the first test (one of them a folder too deep), and seven sites with
# one kind of trouble each. The pooled odds ratio must again be the one worked out by hand.
change_file <- function(folder, site, pattern, change) {          # rewrites one file of a site
  path <- site_file(folder, site, pattern)
  write.csv(change(read.csv(path, colClasses = "character", check.names = FALSE)), path, row.names = FALSE)
}
first_cell <- function(column, value) function(table) { table[[column]][1] <- value; table }
trouble <- tempfile("coordinating_trouble_")
site_path <- function(site) file.path(trouble, site)
version <- checkout_version()
write_site(trouble, "G1", y[1])
writeLines("rows of patients", file.path(site_path("G1"), "patients.parquet"))                    # a raw-data file beside the shared files
write_manifest(site_path("G1"), "G1", version)
write_site(trouble, "G2", y[2])
write_site(file.path(trouble, "upload"), "K", y[3])                                               # one folder too deep
change_file(file.path(trouble, "upload", "K"), "K", FILES[["agreement"]], first_cell("TP", NA))   # a cell that was never known: its sums cannot be checked
write_manifest(file.path(trouble, "upload", "K"), "K", version)
write_site(trouble, "P", 0.9)                                                                     # cells that are not numbers, an impossible count, a file without a line
change_file(site_path("P"), "P", FILES[["table1"]], first_cell("n", "<11"))
change_file(site_path("P"), "P", MODEL_FILES[["main"]][1], first_cell("std.error", "<0.001"))
change_file(site_path("P"), "P", FILES[["delivery"]], first_cell("n_delivered", 999))
invisible(file.create(site_file(site_path("P"), "P", FILES[["vfd_counts"]])))
write_manifest(site_path("P"), "P", version)
write_site(trouble, "N", 0.8)                                                                     # no manifest
unlink(file.path(site_path("N"), "N_shared_files_manifest.csv"))
write_site(trouble, "V", 0.85)                                                                    # no definitions version anywhere
unlink(file.path(site_path("V"), "export_metadata_V.json"))
write_manifest(site_path("V"), "V", NA)
write_site(trouble, "T1", 0.6)                                                                    # one site sent twice under two names
write_site(trouble, "T2", 0.6)
write_site(trouble, "S", 0.5)                                                                     # other covariates than most sites
change_file(site_path("S"), "S", FILES[["specifications"]], function(table) transform(table, covariates_used = "age; sex"))
change_file(site_path("S"), "S", FILES[["agreement"]], first_cell("TP", ""))                      # a cell that the site hid because it is small
write_manifest(site_path("S"), "S", version)
for (name in c("__MACOSX", "notes")) dir.create(file.path(trouble, name))
writeLines("a note", file.path(trouble, "notes", "readme.txt"))

output_trouble <- tempfile("coordinating_output_trouble_")
invisible(capture.output(troubled <- main(trouble, output_trouble)))
read_trouble <- function(file) read.csv(file.path(output_trouble, file), stringsAsFactors = FALSE)
record <- read_trouble("disposition.csv")
recorded <- function(site, item, column = "status") record[[column]][record$site == site & record$item == item]

# The bad cells of site P are named with their column, and only its own files are left out.
stopifnot(recorded("P", FILES[["table1"]]) == "not usable", grepl("column n", recorded("P", FILES[["table1"]], "reason")),
          recorded("P", MODEL_FILES[["main"]][1]) == "not usable", grepl("std.error", recorded("P", MODEL_FILES[["main"]][1], "reason")),
          recorded("P", FILES[["delivery"]]) == "not usable", grepl("n_delivered", recorded("P", FILES[["delivery"]], "reason")),
          recorded("P", FILES[["vfd_counts"]]) == "not usable", grepl("cannot be read", recorded("P", FILES[["vfd_counts"]], "reason")),
          recorded("P", FILES[["agreement"]]) == "received")
# What cannot be verified is not used: no manifest, no version, the same content twice, sums that cannot be checked.
stopifnot(recorded("N", "manifest") == "missing", all(record$status[record$site == "N" & record$kind == "file"] %in% c("not verified", "missing")),
          recorded("V", "definitions_version") == "missing", recorded("V", "A3_primary_discrete_time") == "version not known",
          recorded("T1", "content") == "same content", recorded("T2", "content") == "same content", grepl("T2", recorded("T1", "content", "reason")),
          recorded("K", FILES[["agreement"]]) == "cannot be checked", recorded("G1", FILES[["agreement"]]) == "received",
          recorded("S", FILES[["agreement"]]) == "received", grepl("1 of 1 definitions not compared", recorded("S", FILES[["agreement"]], "reason")),
          all(read_trouble("agreement_pooled.csv")$n_hospitals_left_out == 0),                       # the site row of S gives the hidden cell
          recorded("G1", "patients.parquet") == "refused", recorded("S", "A3_primary_discrete_time") == "specification differs",
          recorded("notes", "folder") == "not a shared folder", !"__MACOSX" %in% record$site, !"upload" %in% record$site)

# Every product is made from the sites that are left, and the pooled odds ratio is the one worked out by hand.
trouble_models <- read_trouble("outcome_models_pooled.csv")
trouble_sat <- trouble_models[trouble_models$model == "A3_primary_discrete_time" & trouble_models$term == "SAT_delivered_primary", ]
sites_of <- function(file, column = "sites") unique(read_trouble(file)[[column]])
stopifnot(trouble_sat$sites == "G1; G2; K", near(trouble_sat$estimate, exp(mean(y)), 1e-4), near(trouble_sat$tau2, var(y) - se^2, 1e-4),
          identical(sites_of("table1_pooled.csv"), "G1; G2; K; S"), identical(sort(sites_of("delivery_by_hospital.csv", "site")), c("G1", "G2", "K", "S")),
          all(read_trouble("agreement_pooled.csv")$n_sites %in% c(4, NA)),                          # G1, G2, S and P; not K
          identical(unique(read_trouble("vfd_los_pooled.csv")$n_sites), c(4L, 5L)),                 # the stays of P can be read, its ventilator-free days cannot
          !"P" %in% read_trouble("outcome_models_by_site.csv")$site,
          length(troubled$errors) == 0, exit_status(troubled) == 0)

# methods_as_run.txt ties the outputs to the inputs and to the settings, and names what was not used.
trouble_methods <- readLines(file.path(output_trouble, "methods_as_run.txt"))
said <- function(text) any(grepl(text, trouble_methods, fixed = TRUE))
settings_in_script <- sub(" <-.*$", "", grep("^[A-Z][A-Z0-9_]+ <- ", readLines("code/coordinating/combine_sites.R", warn = FALSE), value = TRUE))
settings_in_script <- setdiff(settings_in_script, c("MODEL_FILES", "FILES", "FLOW_FILES", "EXPECTED_FILES", "COEFFICIENT_COLUMNS", "REQUIRED_COLUMNS", "COORDINATING", "SETTINGS"))
stopifnot(said(paste("Input folder:", normalizePath(trouble))), said("Commit of this checkout:"),
          any(grepl("^  G1: .*manifest written 2027-01-01 12:00:00.*md5 of the manifest [0-9a-f]{32}", trouble_methods)),
          setequal(settings_in_script, SETTINGS), all(vapply(SETTINGS, function(name) said(paste0("  ", name, " <- ")), logical(1))),
          said("MIN_HOSPITALS_FOR_MODEL <- 5"), said("ACCEPTED_CHECKSUMS <- character(0)"), !said("USE_CHANGED_FILES"),
          !said("SMALL_COUNT_MAX"), !said("ICU_STAY_CAP"), file.exists(file.path(output_trouble, "site_checks.csv")),
          said("PDF device:"), said("PNG device:"), said("font"),
          said("not verified"), said("same content"), said("too narrow with few"), said("days of one patient"),
          any(grepl("A3_primary_discrete_time: 1 of 5 fitted sites left out for the specification", trouble_methods, fixed = TRUE)))

# Three sites give no prediction interval: it needs ten. One site alone carries nothing: each primary estimate is also
# given without each site in turn.
left_out <- read_trouble("outcome_models_leave_one_out.csv")
stopifnot(is.na(trouble_sat$pi.low), nrow(left_out) == 6, setequal(left_out$site_left_out, c("G1", "G2", "K")), all(left_out$n_sites == 2),
          near(left_out$estimate[left_out$term == "SAT_delivered_primary" & left_out$site_left_out == "K"], exp(mean(y[1:2])), 1e-4),
          all(is.na(trouble_models$bayes_estimate)), said("Sensitivity B, columns bayes_: not computed"))      # turned off at the top of this test

# ---- a study of the real size: 12 sites and 24 hospitals -----------------------------------------------
# Every product is made. The prediction interval is there, and so are the estimate without each site in turn, the
# estimate over all sites whatever their covariates, the mixed model of 24 hospitals and the bivariate model of agreement.
# (The Bayesian sensitivity takes 3 seconds for each estimate of 12 sites: the run of three sites above checks it.)
# They send what the paper needs as well: Table 1 from the code of the sites (code/helper/site_summaries.R), a check of the
# outcome models, and whole flow diagrams.
site_code <- new.env()
for (file in c("outcomes.R", "site_summaries.R")) sys.source(file.path("code", "helper", file), site_code)
paper <- new.env()
sys.source(file.path("code", "coordinating", "paper_tables.R"), paper)
paper_files <- function(folder, site, n = 400) {
  lines <- paper$TABLE1_LINES
  variables <- data.frame(variable = lines$variable, kind = ifelse(lines$show == "median", "continuous", "categorical"), column = lines$variable)
  values <- function(variable, show) switch(show, median = sample(site_code$TABLE1_GRIDS[[variable]]$from, n, TRUE), yes = site_code$yes_no(rbinom(n, 1, 0.4)),
                                            levels = factor(sample(c("first", "second"), n, TRUE)))
  patients <- data.frame(Map(values, lines$variable, lines$show))
  names(patients) <- lines$variable
  patients$share <- runif(n) * rbinom(n, 1, 0.5)
  groups <- list(Overall = patients, `SAT-Eligible` = patients[1:300, ], `SBT-Eligible` = patients[101:400, ])
  groups <- c(groups, site_code$split_by_trial(groups[[2]], "share", "SAT"), site_code$split_by_trial(groups[[3]], "share", "SBT"))
  write_file(site_code$table1_pooling(groups, variables), folder, paste0("diagnostics/", site, "_table1_pooling.csv"))
  write_file(site_code$table1_ranges(groups, variables), folder, paste0("diagnostics/", site, "_table1_ranges.csv"))
  write_file(model_rows_of("A5_mortality_anydeath", 0.1), folder, paste0("A5_mort_outcomes/models/", site, "_A5_mortality_anydeath_coefs.csv"))

  box <- function(id, ..., kind = "box") list(kind = kind, id = id, lines = list(...))
  trial_days <- function(delivery) list(
    box("vent_days", flow_line("days", "Ventilator days", 4000)),
    box("not_eligible", flow_line("total", "Excluded", 2500), flow_line("early", "First day", 1500), flow_line("other", "Another reason", 1000), kind = "exclusion"),
    box("eligible", flow_line("days", "Eligible days", 1500), flow_line("hospitalizations", "Hospitalizations", 300)),
    box(delivery, flow_line("delivered", "Trial found", 600), flow_line("none", "No trial", 900), kind = "panel"))
  diagrams <- list(
    cohort = list(box("all", flow_line("hospitalizations", "Hospitalizations", 900), flow_line("patients", "Patients", 800)),
                  box("age", flow_line("total", "Excluded", 400), flow_line("young", "Younger than 18 y", 400), kind = "exclusion"),
                  box("cohort", flow_line("hospitalizations", "Hospitalizations", 500), flow_line("patients", "Patients", 450))),
    vent_days = list(box("vent_days", flow_line("days", "Ventilator days", 4000), flow_line("hospitalizations", "Hospitalizations", n), flow_line("patients", "Patients", 380))),
    sat_days = trial_days("primary_delivery"), sbt_days = trial_days("SBT_delivery_2min_primary"))
  for (diagram in names(diagrams)) writeLines(jsonlite::toJSON(list(diagram = diagram, nodes = diagrams[[diagram]]), auto_unbox = TRUE), site_file(folder, site, FLOW_FILES[[diagram]]))
}
study <- tempfile("coordinating_study_")
study_sites <- sprintf("S%02d", 1:12)
study_log_sat <- round(rnorm(12, 0.3, 0.25), 3)
for (i in 1:12) {
  two_hospitals <- data.frame(hospital_id = paste0("H", 1:2), trial = "SAT", sensitivity_label = "primary", idx_var = "SAT_delivered_primary",
                              n_hospitalizations = 50, TP = rbinom(2, 300, plogis(rnorm(2, 1.2, 0.6))), TN = rbinom(2, 500, plogis(rnorm(2, 2, 0.6))))
  two_hospitals <- transform(two_hospitals, FP = 500 - TN, FN = 300 - TP, n_pairs = 800)
  eligible <- c(400, 250) + i
  two_delivered <- data.frame(hospital_id = paste0("H", 1:2), trial = "SBT", definition = "Main", delivered_column = "SBT_delivered_2min",
                              eligible_column = "SBT_eligible", n_vent_days = 900, n_eligible_days = eligible,
                              n_delivered = rbinom(2, eligible, plogis(rnorm(2, -0.5, 0.7))))
  write_site(study, study_sites[i], study_log_sat[i], site_cells = two_hospitals, site_delivery = two_delivered)
  paper_files(file.path(study, study_sites[i]), study_sites[i])
  change_file(file.path(study, study_sites[i]), study_sites[i], FILES[["specifications"]], function(table) rbind(table, transform(table[1, ], model = "A5_mortality_anydeath")))
  write_manifest(file.path(study, study_sites[i]), study_sites[i], version)
}
change_file(file.path(study, "S12"), "S12", FILES[["specifications"]], function(table) transform(table, covariates_used = "age; sex"))   # other covariates
write_manifest(file.path(study, "S12"), "S12", version)
output_study <- tempfile("coordinating_output_study_")
study_seconds <- system.time(invisible(capture.output(studied <- main(study, output_study))))[["elapsed"]]
read_study <- function(file) read.csv(file.path(output_study, file), stringsAsFactors = FALSE)
study_models <- read_study("outcome_models_pooled.csv")
study_sat <- study_models[study_models$model == "A3_primary_discrete_time" & study_models$term == "SAT_delivered_primary", ]
eleven <- pool_estimates(study_log_sat[1:11], rep(se, 11), study_sites[1:11], settings = pooling_settings(min_sites_for_prediction = 10))$summary
twelve <- pool_estimates(study_log_sat, rep(se, 12), study_sites)$summary
study_agreement <- read_study("agreement_pooled.csv")
study_delivery <- read_study("delivery_pooled.csv")
study_factors <- read_study("delivery_factors_pooled.csv")
study_found <- subset(read_study("table1_pooled.csv"), variable == "Sex" & level == "first")
of_group <- function(group) study_found$n[study_found$group == group]
stopifnot(length(studied$skipped) == 0, file.exists(file.path(output_study, c(expected, "outcome_models_leave_one_out.csv"))),
          study_sat$n_sites == 11, near(study_sat$estimate, exp(eleven$estimate), 1e-5),                               # S12 has other covariates
          near(c(study_sat$pi.low, study_sat$pi.high), exp(c(eleven$pi.low, eleven$pi.high)), 1e-5),                   # 11 sites: a prediction interval
          study_sat$all_sites_n == 12, near(study_sat$all_sites_estimate, exp(twelve$estimate), 1e-5),
          nrow(read_study("outcome_models_leave_one_out.csv")) == 22,                                                  # 11 sites in each of 2 terms
          all(study_agreement$n_hospitals[study_agreement$metric != "Kappa"] == 24), study_delivery$n_hospitals == 24,
          grepl("mixed model", study_delivery$method), !is.na(study_delivery$tau2),
          all(!is.na(study_agreement$bivariate_share[study_agreement$metric %in% two])),
          # The factors of delivery are pooled like the outcome models, without the intercept. All 12 sites have one model.
          identical(study_factors$term, c("age", "age", "sedation_prior")), identical(study_factors$trial, c("SAT", "SBT", "SBT")),
          all(study_factors$n_sites == 12), near(study_factors$estimate[1], exp(0.2), 1e-5), all(study_factors$measure == "Odds ratio"),
          of_group("SAT-Found") + of_group("SAT-Not found") == of_group("SAT-Eligible"),
          study_seconds < 40)

# The tables and figures of the paper come from the pooled results with the script manuscript.R, as the coordinating
# center runs it. tests/test_manuscript.R checks the numbers in them.
if (requireNamespace("flextable", quietly = TRUE)) {
  paper <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"), c("--vanilla", "code/coordinating/manuscript.R", shQuote(output_study)), stdout = TRUE, stderr = TRUE))
  cat(grep("NOT MADE|Error", paper, value = TRUE), sep = "\n")
  stopifnot(is.null(attr(paper, "status")), any(paper == "Every table and figure was made."),
            file.exists(file.path(output_study, "manuscript_tables", c("main_tables.docx", "supplement_tables.docx", "results_text.docx", "table_3.csv", "etable_3.csv"))),
            file.exists(file.path(output_study, "manuscript_figures", c("figure_1.pdf", "figure_2.png", "figure_legends.docx"))))
} else cat("The package flextable is not installed: manuscript.R was not run\n")

# The output folder is checked before anything is written: not inside the input, and nothing is created when the run stops early.
given_twice <- tempfile("coordinating_given_twice_")
write_site(file.path(given_twice, "first"), "A", y[1])
write_site(file.path(given_twice, "second"), "A", y[2])
never_made <- tempfile("coordinating_never_made_")
stopifnot(stops(main(trouble, file.path(trouble, "pooled"))), !dir.exists(file.path(trouble, "pooled")),
          stops(main(trouble, file.path(trouble, "G1", "pooled"))),
          stops(main(given_twice, never_made)), !dir.exists(never_made))

# The totals of a site are used only from a file that can be used: with another checksum, the hospitals of the site are set aside too.
changed_total <- new.env()
changed_total$sites <- troubled$sites[troubled$sites$site %in% c("G1", "S"), ]
changed_total$checked <- check_sites(changed_total$sites, EXPECTED_FILES, expected_version = version)
changed_total$checked <- mark_file(changed_total$checked, FILES[["agreement_main"]], "S", "checksum differs", "the file was changed")
check_agreement_sums(changed_total)
status_of_hospitals <- with(changed_total$checked, status[item == FILES[["agreement"]]][match(c("G1", "S"), site[item == FILES[["agreement"]]])])
stopifnot(identical(status_of_hospitals, c("received", "cannot be checked")))
# Every site hid a cell in its own total too: there is no agreement to pool, and the product says so.
nothing_shown <- new.env()
nothing_shown$sites <- troubled$sites[troubled$sites$site == "S", ]
nothing_shown$checked <- check_sites(nothing_shown$sites, EXPECTED_FILES, expected_version = version)
change_file(nothing_shown$sites$folder, "S", FILES[["agreement"]], function(table) transform(table, TP = ""))
change_file(nothing_shown$sites$folder, "S", FILES[["agreement_main"]], function(table) transform(table, TP = ""))
nothing_shown$skipped <- nothing_shown$errors <- character(0)
invisible(capture.output(product(nothing_shown, "agreement", function() pool_the_agreement(nothing_shown))))
stopifnot(length(nothing_shown$errors) == 0, grepl("hid a cell", nothing_shown$skipped))

# A product that stops for an error ends the script with status 2. A product that no site sent does not.
outcome <- new.env()
outcome$skipped <- outcome$errors <- character(0)
invisible(capture.output(product(outcome, "no files", function() skip("no site sent counts")),
                         product(outcome, "broken", function() stop("subscript out of bounds"))))
stopifnot(length(outcome$skipped) == 2, identical(outcome$errors, "broken: subscript out of bounds"), exit_status(outcome) == 2)
# Rscript writes a space in the path of the script as "~+~".
stopifnot(identical(folder_of_script(c("R", "--file=/a/path~+~with space/code/coordinating/combine_sites.R")), "/a/path with space/code/coordinating"),
          is.null(folder_of_script(c("R", "--no-echo"))))

# ---- discordant construct validity contrasts (within-site sig_only - fs_only from vcov) ----
disc_coefs <- data.frame(
  site = rep(c("A", "B"), each = 3),
  trial = "SAT", gate = "primary", model_role = "four_group",
  model = "A3_discordant_SAT_primary_4grp",
  term = rep(c("SAT_sig_only", "SAT_fs_only", "SAT_both"), 2),
  log_estimate = c(0.80, 0.30, 1.10, 0.60, 0.20, 0.90),
  std.error = c(0.20, 0.25, 0.22, 0.15, 0.20, 0.18),
  n = 400, n_hospitals = 2, single_hosp = FALSE, aside = NA_character_, stringsAsFactors = FALSE
) %>%
  mutate(estimate = exp(log_estimate),
         conf.low = exp(log_estimate - 1.96 * std.error),
         conf.high = exp(log_estimate + 1.96 * std.error),
         p.value = 0.05)
disc_vcov <- data.frame(
  site = rep(c("A", "B"), each = 4),
  model = "A3_discordant_SAT_primary_4grp",
  term_1 = rep(c("SAT_sig_only", "SAT_fs_only", "SAT_sig_only", "SAT_fs_only"), 2),
  term_2 = rep(c("SAT_sig_only", "SAT_fs_only", "SAT_fs_only", "SAT_sig_only"), 2),
  covariance = c(0.04, 0.0625, 0.015, 0.015, 0.0225, 0.04, 0.01, 0.01),
  stringsAsFactors = FALSE
)
contrasts <- discordant_contrasts(disc_coefs, disc_vcov)
se_a <- sqrt(0.04 + 0.0625 - 2 * 0.015)
se_b <- sqrt(0.0225 + 0.04 - 2 * 0.01)
stopifnot(nrow(contrasts) == 2L,
          identical(contrasts$model_role, c("contrast_sig_vs_fs", "contrast_sig_vs_fs")),
          identical(contrasts$term, c("SAT_sig_only_vs_fs_only", "SAT_sig_only_vs_fs_only")),
          near(contrasts$log_estimate, c(0.50, 0.40)),
          near(contrasts$std.error, c(se_a, se_b)),
          near(contrasts$estimate, exp(c(0.50, 0.40))),
          near(contrasts$conf.low, exp(c(0.50, 0.40) - qnorm(0.975) * c(se_a, se_b))),
          near(contrasts$conf.high, exp(c(0.50, 0.40) + qnorm(0.975) * c(se_a, se_b))))
# A site whose vcov file was set aside does not contribute a contrast.
flagged_contrasts <- discordant_contrasts(disc_coefs, disc_vcov, vcov_aside = c(A = NA_character_, B = "checksum differs"))
stopifnot(is.na(flagged_contrasts$aside[flagged_contrasts$site == "A"]),
          flagged_contrasts$aside[flagged_contrasts$site == "B"] == "checksum differs")
# Pooling the contrasts across sites works through pool_ratios().
disc_specs <- data.frame(site = c("A", "B"), model = "A3_discordant_SAT_primary_4grp",
                         family = "binomial (logit)", problem = NA_character_, note = "",
                         covariates_differ = FALSE, stringsAsFactors = FALSE)
disc_pooled <- pool_ratios(row_status(contrasts, contrasts$aside, disc_specs),
                           c("trial", "gate", "model_role", "model", "term"), pooling_settings())$pooled
stopifnot(nrow(disc_pooled) == 1L, disc_pooled$n_sites == 2L, disc_pooled$pooled,
          disc_pooled$estimate > exp(0.40), disc_pooled$estimate < exp(0.50))

# Coordinating exposure_rows() excludes SAT_eligible*/SBT_eligible* covariates while keeping all trial exposure terms.
elig_terms <- data.frame(
  term = c("SAT_delivered_primary", "SBT_delivered_2min", "SAT_eligible", "SBT_eligible",
           "SBT_eligible_night_peep5", "SAT_sig_only", "SBT_held_30min", "age"),
  stringsAsFactors = FALSE)
stopifnot(identical(exposure_rows(elig_terms)$term,
                    c("SAT_delivered_primary", "SBT_delivered_2min", "SAT_sig_only", "SBT_held_30min")))

unlink(c(checks, guards, reading, runs, figures, input, output, only_models, output_models, other_version, output_version, trouble, output_trouble,
         given_twice, study, output_study), recursive = TRUE)
if (!has_bayesmeta) cat("The package bayesmeta is not installed: the Bayesian sensitivity was not checked\n")
cat("Coordinating center passed\n")
