# Rscript tests/test_coordinating.R from the study root. Made-up tables only: no data and no result of a site.
# Checks code/coordinating/: the pooling of the site estimates against values worked out by hand, the pooled
# Table 1 against the stacked made-up values, the sums of agreement and delivery, the count tables, the checks
# of the site folders, the figures, and one run of the whole script on three made-up sites.
#
# It needs the package metafor, which is not in renv.lock because the sites do not need it:
#   R_LIBS=<a library with metafor> Rscript --vanilla tests/test_coordinating.R
suppressPackageStartupMessages({
  library(dplyr); library(ggplot2); library(patchwork)
})
source("code/coordinating/combine_sites.R")     # loads pooling.R and figures.R. It does not run: nobody called the script
set.seed(20270101)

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
          !any(c("median", "q25", "q75") %in% names(t1)))                       # medians are not pooled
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

# One hospital, or hospitals that do not differ: the summed counts with a Wilson or an exact interval, and `method` says so.
alone <- pool_delivery(delivery[1, ])$pooled
alike <- pool_delivery(transform(delivery[1:3, ], n_eligible_days = 100, n_delivered = c(30, 31, 29)), interval_method = "exact")$pooled
equal <- pool_delivery(transform(delivery[1:3, ], n_eligible_days = 100, n_delivered = 30))$pooled
stopifnot(grepl("summed counts, Wilson interval: fewer than two hospitals", alone$method), near(alone$share_pooled, 20),
          near(c(alone$conf.low, alone$conf.high), 100 * as.numeric(prop.test(40, 200, correct = FALSE)$conf.int)),
          is.na(alone$tau2), is.na(alone$median_odds_ratio), is.na(alone$icc),
          grepl("summed counts, exact interval: the model finds no variation", alike$method), near(alike$share_pooled, 30),
          grepl("every hospital has the same share", equal$method), near(equal$share_pooled, 30),
          near(c(alike$conf.low, alike$conf.high), 100 * as.numeric(binom.test(90, 300)$conf.int)),
          near(unlist(count_interval(c(0, 10), 10, method = "exact")), c(0, binom.test(10, 10)$conf.int[1], binom.test(0, 10)$conf.int[2], 1)),
          near(median_odds_ratio(0), 1), near(latent_icc(0), 0))

# ---- count tables: the median and the quartiles of all patients ----------------------------------------
# ICU stay of two sites. 61 stands for more than 60 days.
stays <- data.frame(site = rep(c("A", "B"), each = 4), group = rep(c("Both", "Both", "Neither", "Neither"), 2),
                    ICU_LOS = c(2, 5, 3, 61, 2, 9, 40, 61), n = c(3, 1, 2, 2, 1, 2, 1, 3))
counted <- pool_counts(stays, "ICU_LOS", cap = 60)
both <- rep(c(2, 5, 9), c(4, 1, 2))
neither <- rep(c(3, 40, 61), c(2, 1, 5))
row <- function(group) counted[counted$group == group, ]
stopifnot(identical(counted$group, c("Both", "Neither", "All groups")), counted$n == c(7, 8, 15), counted$n_sites == 2,
          row("Both")$median == 2, row("Both")$median == median(both), row("Both")$q75 == quantile(both, 0.75),
          row("Both")$cell == "2 (2-7)", !row("Both")$above_cap,
          row("Neither")$median == 61, row("Neither")$above_cap, row("Neither")$cell == ">60 (30.8 to >60)",
          row("All groups")$median == median(c(both, neither)), row("All groups")$q25 == quantile(c(both, neither), 0.25))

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
  folder <- file.path(checks, paste0("from_", site), "output_to_share")
  write_file(small, folder, paste0("counts_", site, ".csv"))
  write_file(small, folder, paste0("other_", site, ".csv"))
  if (site == "B") write_file(data.frame(hospitalization_id = 1, recorded_dttm = "2020-01-01 10:00", n = 1), folder, "rows_B.csv")
  write_manifest(folder, site, if (site == "C") "rules-7" else "rules-8")
}
write_file(transform(small, n = 13), file.path(checks, "from_A", "output_to_share"), "other_A.csv")       # changed after the run
sites <- site_folders(checks)
checked <- check_sites(sites, c("counts_{site}.csv", "other_{site}.csv", "absent_{site}.csv", "rows_{site}.csv"), expected_sites = c("A", "B", "C", "D"))
status <- function(site, item) checked$status[checked$site == site & checked$item == item]
stopifnot(identical(sites$site, c("A", "B", "C")), all(basename(sites$folder) == "output_to_share"),
          status("A", "counts_{site}.csv") == "received", status("A", "other_{site}.csv") == "checksum differs",
          status("A", "absent_{site}.csv") == "missing", status("A", "manifest") == "received",
          status("B", "rows_{site}.csv") == "refused", grepl("hospitalization_id, recorded_dttm", checked$reason[checked$status == "refused"]),
          status("A", "definitions_version") == "received", status("C", "definitions_version") == "version differs",
          status("D", "folder") == "missing",
          identical(private_columns(c("hospital_id", "n", "Patient_ID", "death_dttm", "time")), c("Patient_ID", "death_dttm")))
# A refused file is never read. The rows of a changed file and of a site with another version are set aside.
stopifnot(is.null(read_all_sites(sites, "rows_{site}.csv")), nrow(read_all_sites(sites, "counts_{site}.csv")) == 3,
          identical(set_aside(sites$site, "other_{site}.csv", checked), c("checksum differs", NA, "version differs")),
          identical(set_aside(sites$site, "other_{site}.csv", checked, use_other_versions = TRUE, use_changed_files = TRUE), rep(NA_character_, 3)),
          identical(set_aside(sites$site, "rows_{site}.csv", checked, use_other_versions = TRUE), c(NA, "refused", NA)))

# Hospital rows that do not add up to the row of their site.
by_hospital <- data.frame(site = c("A", "A", "B", "B"), trial = "SAT", sensitivity_label = "primary", TP = c(5, 7, 4, 4), TN = c(9, 9, 2, 2))
by_site <- data.frame(site = c("A", "B"), trial = "SAT", sensitivity_label = "primary", TP = c(12, 9), TN = c(18, 4))
problems <- hospital_sum_problems(by_hospital, by_site, c("trial", "sensitivity_label"), c("TP", "TN"))
stopifnot(identical(problems$site, "B"), grepl("SAT primary", problems$reason),
          nrow(hospital_sum_problems(by_hospital, transform(by_site, TP = c(12, 8)), c("trial", "sensitivity_label"), c("TP", "TN"))) == 0,
          mark_file(checked, "counts_{site}.csv", "B", "does not add up", "x")$status[checked$site == "B" & checked$item == "counts_{site}.csv"] == "does not add up")

# ---- the figures: each one is drawn once and saved at its final size ------------------------------------
figures <- tempfile("coordinating_figures_")
dir.create(figures)
sat_sites <- pooled$by_site[pooled$by_site$term == "SAT_x", ]
forest_rows <- site_forest_rows(sat_sites, sat)
stopifnot(identical(forest_rows$kind, c("estimate", "estimate", "single", "single", "single", "pooled")),   # C, D and E are not in the pool
          identical(site_forest_rows(sat_sites[1, ], transform(sat, pooled = FALSE))$kind, "estimate"),   # one site: no pooled row
          identical(tail(site_forest_rows(sat_sites, transform(sat, pi.low = 0.5, pi.high = 3))$kind, 1), "prediction"),
          identical(forest_text(forest_rows)[c(1, 3)], c("1.11 (0.75-1.64)", "Not estimated")),
          identical(ratio_axis(must = c(0.8, 1.9), would = c(0.01, 50))$limits, c(0.25, 4)),                 # a wide interval does not stretch the axis
          identical(ratio_axis(must = c(0.8, 10), would = 1)$limits, c(1 / 16, 16)))
definitions <- data.frame(trial = rep(c("SAT", "SBT"), each = 3), definition = rep(c("S10_trial_peep5_SBT", "Main", "S2_5min_SBT"), 2),
                          pooled = c(TRUE, TRUE, FALSE, TRUE, TRUE, TRUE), estimate = c(1.2, 1.5, NA, 0.8, 2, 1.1))
definitions$conf.low <- definitions$estimate / 1.5
definitions$conf.high <- definitions$estimate * 1.5
stopifnot(identical(definition_forest_rows(definitions)$label[1:4], c("SAT", "Main", "S2 5min SBT", "S10 trial peep5 SBT")))
saved <- c(save_figure(site_forest(sat_sites, sat, "Odds ratio (95% CI)", show_weights = TRUE), file.path(figures, "sites"), 7, forest_height(6)),
           save_figure(definition_forest(definitions, "Odds ratio (95% CI)"), file.path(figures, "definitions"), 7, forest_height(8)),
           save_figure(delivery_plot(pooled_delivery$hospitals, pooled_delivery$pooled), file.path(figures, "delivery"), 5, 3.2))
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
write_site <- function(root, site, log_sat) {
  folder <- file.path(root, site)
  models <- c("A3_primary_discrete_time", "A3_S1_modified_SAT", "A3_known_effect_SBT_eligible_days", "A4_part2_landmark")
  write_file(model_rows_of(models[1], log_sat), folder, paste0("A3_tte_outcomes/models/", site, "_A3_dt_primary_coefs.csv"))
  write_file(data.frame(model = models, family = "binomial (logit)", covariates_used = "age", reference_levels = "sex=Female",
                        status = c("fitted", "fitted", "fitted", if (site == "C") "not fitted" else "fitted")),
             folder, paste0("diagnostics/", site, "_model_specs_a345.csv"))
  definitions <- rbind(model_rows_of(models[1], log_sat)[1:2, ], model_rows_of(models[2], log_sat + 0.1)[1:2, ])
  write_file(data.frame(analysis = "A3", outcome = "Extubation, per day (OR)", definition = rep(c("Main", "S1_modified_SAT"), each = 2),
                        trial = c("SAT", "SBT"), definitions),
             folder, paste0("diagnostics/", site, "_sensitivity_definitions_all.csv"))
  known <- transform(model_rows_of(models[3], log_sat)[2, ], term = "SBT_trial")
  write_file(data.frame(trial = "SBT", view = "eligible_days", question = "Eligible days only", known),
             folder, paste0("A3_tte_outcomes/models/", site, "_A3_known_effect_tests.csv"))
  write_file(transform(model_rows_of(models[4], log_sat, fitted = site != "C"), sensitivity = "landmark"),
             folder, paste0("A5_mort_outcomes/models/", site, "_A345_landmark_coefs.csv"))
  write_file(table1[table1$site == "A", -1], folder, paste0("diagnostics/", site, "_table1_pooling.csv"))
  write_file(cells[cells$site == "A", -1], folder, paste0("A2_criterion/models/", site, "_A2_confusion_by_hospital.csv"))
  site_cells <- cells[cells$site == "A", ] %>% group_by(trial, sensitivity_label) %>% summarise(across(c(TP, TN, FP, FN), sum), .groups = "drop")
  if (site == "B") site_cells$TP <- site_cells$TP + 1                           # the hospitals of site B do not add up to its site row
  write_file(site_cells, folder, paste0("A2_criterion/models/", site, "_A2_confusion_matrix.csv"))
  write_file(delivery[delivery$site == "A", -1], folder, paste0("diagnostics/", site, "_delivery_counts_by_hospital.csv"))
  write_file(data.frame(group = c("Both", "Neither"), VFD_28 = c(20, 0), n = c(30, 12)), folder, paste0("A4_VFD_outcomes/models/", site, "_A4_vfd_counts.csv"))
  if (site != "C") write_file(stays[stays$site == "A", -1], folder, paste0("A5_mort_outcomes/models/", site, "_A5_los_counts.csv"))
  writeLines(sprintf('{"site": "%s", "definitions_version": "rules-8"}', site), file.path(folder, paste0("export_metadata_", site, ".json")))
  write_manifest(folder, site, "rules-8")
}
input <- tempfile("coordinating_input_")
output <- tempfile("coordinating_output_")
for (i in 1:3) write_site(input, c("A", "B", "C")[i], y[i])
invisible(capture.output(run <- main(input, output)))

read_output <- function(file) read.csv(file.path(output, file), stringsAsFactors = FALSE)
expected <- c("disposition.csv", "table1_pooled.csv", "agreement_pooled.csv", "outcome_models_pooled.csv", "outcome_models_by_site.csv",
              "definitions_pooled.csv", "known_effect_pooled.csv", "landmark_pooled.csv", "delivery_pooled.csv", "delivery_by_hospital.csv",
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
          nrow(read_output("outcome_models_by_site.csv")) == 6, nrow(read_output("definitions_pooled.csv")) == 4)

# Site C has no landmark estimate: two sites are pooled, and the disposition says why C is not among them.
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
stopifnot(pooled_t1$n[pooled_t1$variable == "Age"] == 15, pooled_t1$n_sites == 3,
          pooled_agreement$n_sites[1] == 2, pooled_agreement$TP[1] == 2 * sum(cells$TP[cells$site == "A"]),
          pooled_days$n[pooled_days$outcome == "VFD_28" & pooled_days$group == "All groups"] == 3 * 42,
          pooled_days$n_sites[pooled_days$outcome == "ICU_LOS"] == 2,
          nrow(read_output("delivery_by_hospital.csv")) == 9)

methods <- readLines(file.path(output, "methods_as_run.txt"))
stopifnot(any(grepl("REML", methods)), any(grepl('test = "adhoc"', methods, fixed = TRUE)), any(grepl("^  metafor [0-9]", methods)),
          any(grepl("does not check a site's small counts", methods)), any(grepl("did not change during the run", methods)),
          any(grepl("does not add up", methods)))

# A second run into the same folder stops: the outputs of two runs must not mix.
stopifnot(stops(main(input, output)))

# A site that sends none of the count files: those products are skipped with the reason, and the run ends.
only_models <- tempfile("coordinating_models_only_")
for (i in 1:2) write_site(only_models, c("A", "B")[i], y[i])
count_files <- FILES[c("table1", "agreement", "delivery", "vfd_counts", "los_counts")]
for (site in c("A", "B")) unlink(site_file(file.path(only_models, site), site, count_files))
output_models <- tempfile("coordinating_output_models_")
invisible(capture.output(second <- main(only_models, output_models)))
stopifnot(length(second$skipped) == 6, all(vapply(unname(count_files), function(file) any(grepl(file, second$skipped, fixed = TRUE)), logical(1))),
          file.exists(file.path(output_models, c("outcome_models_pooled.csv", "disposition.csv", "methods_as_run.txt"))),
          !file.exists(file.path(output_models, c("table1_pooled.csv", "delivery_pooled.csv", "vfd_los_pooled.csv"))),
          any(grepl("^SKIPPED \\(6\\)", readLines(file.path(output_models, "methods_as_run.txt")))))

unlink(c(checks, figures, input, output, only_models, output_models), recursive = TRUE)
cat("Coordinating center passed\n")
