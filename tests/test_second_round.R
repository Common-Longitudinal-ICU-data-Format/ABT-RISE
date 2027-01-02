# Rscript --vanilla tests/test_second_round.R from the study root. Made-up patients only.
# The comparison of hospitals in two rounds (D-97), from the coefficients of the sites to the hospitals of all sites,
# against one model on all made-up days together, which the real study cannot fit because no patient leaves a site.
suppressPackageStartupMessages({library(dplyr); library(lme4)})
source("code/helper/plan.R")
source("code/helper/second_round.R")
source("code/coordinating/second_round_model.R")
set.seed(20270101)
near <- function(a, b, tolerance = 1e-6) length(a) == length(b) && all(abs(a - b) < tolerance)
stops <- function(code) inherits(try(code, silent = TRUE), "try-error")

# ---- pooling the coefficients: weighted by their precision, with their covariances ----------------------
one <- list(estimate = c(a = 1, b = 2), covariance = matrix(c(0.5, 0.1, 0.1, 0.2), 2, dimnames = list(c("a", "b"), c("a", "b"))))
two <- list(estimate = c(a = 3, b = 0), covariance = matrix(c(0.4, 0, 0, 0.9), 2, dimnames = list(c("a", "b"), c("a", "b"))))
by_hand <- solve(solve(one$covariance) + solve(two$covariance), solve(one$covariance) %*% one$estimate + solve(two$covariance) %*% two$estimate)
stopifnot(near(pool_coefficients(list(one, two)), by_hand[, 1]), identical(names(pool_coefficients(list(one, two))), c("a", "b")))
# A site that dropped a covariate says nothing about it, and still counts for the others. Its order does not matter.
short <- list(estimate = c(a = 3), covariance = matrix(0.4, 1, 1, dimnames = list("a", "a")))
with_short <- pool_coefficients(list(short, one))
stopifnot(identical(sort(names(with_short)), c("a", "b")), with_short[["a"]] > 1, with_short[["a"]] < 3)

# Intercept differences across sites must not leak into pooled slopes (even when single-hospital sites have tiny intercept variance).
hetero <- lapply(1:12, function(i) {
  int_true <- -2 + 0.4 * (i - 6.5)                                                    # strong site baseline heterogeneity
  slope_true <- -0.5
  x <- rnorm(500, mean = 0.5 * (i %% 3))
  y <- rbinom(500, 1, plogis(int_true + slope_true * x))
  fit <- glm(y ~ x, family = binomial)
  list(estimate = coef(fit), covariance = vcov(fit))
})
pooled_hetero <- pool_coefficients(hetero)
stopifnot(abs(pooled_hetero[["x"]] - (-0.5)) < 0.08)                                  # without intercept separation, slope shrinks >20%

# The file for the sites has every term of the model. One that no site could estimate is 0. The terms are those of the sites' model.
everyone <- every_term(c(b = 1, a = 2)[0])
stopifnot(all(everyone == 0), identical(unname(every_term(c(age = 0.2))[c("age", "CCI")]), c(0.2, 0)), stops(every_term(c(weight = 1))))

# ---- made-up study: 12 sites, 24 hospitals ---------------------------------------------------------------
n_hospitals <- 24
site_of <- rep(sprintf("S%02d", 1:12), times = c(1, 1, 1, 1, 1, 2, 2, 2, 2, 3, 4, 4))
effect <- rnorm(n_hospitals, 0, 0.6)
days <- bind_rows(lapply(seq_len(n_hospitals), function(h) {
  n <- round(exp(runif(1, log(400), log(1500))))
  sicker <- rnorm(1, 0, 2)                                                            # hospitals differ in their patients
  data.frame(site = site_of[h], hospital_id = paste0("H", h), hospitalization_id = seq_len(n), age = round(runif(n, 20, 90)), sex = sample(c("Female", "Male"), n, TRUE),
             CCI = rpois(n, 2), SOFA_prior = pmax(0, rnorm(n, 7 + sicker, 3)), FiO2_prior = runif(n, 0.3, 0.8), PEEP_prior = sample(5:10, n, TRUE),
             sedation_prior = rbinom(n, 1, 0.7), NEE_prior = rbinom(n, 1, 0.4), SAT_eligible = 1)
}))
truth <- c(`(Intercept)` = 1, age = -0.01, sexMale = 0.1, CCI = 0.02, SOFA_prior = -0.12, FiO2_prior = -1, PEEP_prior = -0.05, sedation_prior = 0.3, NEE_prior = -0.4)
covariates <- c("age", "sex", "CCI", "SOFA_prior", "FiO2_prior", "PEEP_prior", "sedation_prior", "NEE_prior")
stopifnot(identical(colnames(covariate_matrix(days, covariates)), A6_TERMS))
linear <- drop(covariate_matrix(days, covariates)[, names(truth)] %*% truth)
days$SAT_delivered_primary <- rbinom(nrow(days), 1, plogis(linear + effect[match(days$hospital_id, paste0("H", 1:n_hospitals))]))

# ---- round 1 at each site, and the pooled coefficients ---------------------------------------------------
formula <- reformulate(covariates, "SAT_delivered_primary")
round_1 <- lapply(split(days, days$site), function(d) {
  fit <- if (n_distinct(d$hospital_id) > 1) glm(update(formula, . ~ . + factor(hospital_id)), binomial, d) else glm(formula, binomial, d)
  list(estimate = coef(fit)[names(truth)], covariance = vcov(fit)[names(truth), names(truth)])
})
pooled <- pool_coefficients(round_1)
stopifnot(near(pooled[-1], truth[-1], 0.25), near(pooled[c("age", "SOFA_prior")], truth[c("age", "SOFA_prior")], 0.02))

# ---- round 2 at each site: observed and expected, per hospital ---------------------------------------------
coefficients <- data.frame(trial = "SAT", term = names(pooled), log_estimate = unname(pooled))
round_2 <- bind_rows(lapply(split(days, days$site), function(d) cbind(site = d$site[1], expected_by_hospital(list(d), d, coefficients, "SAT", covariates))))
stopifnot(identical(names(round_2), c("site", "trial", "hospital_id", "n_eligible_days", "n_delivered", "n_patients", "deff_cluster", "expected_rate", "imputed_missing_covariates")),
          nrow(round_2) == n_hospitals,
          sum(round_2$n_eligible_days) == nrow(days), sum(round_2$n_delivered) == sum(days$SAT_delivered_primary),
          all(round_2$n_patients == round_2$n_eligible_days), near(round_2$deff_cluster, rep(1, n_hospitals)),
          all(round_2$imputed_missing_covariates == ""))
first <- days[days$hospital_id == "H1", ]
# Repeated eligible days per patient yield exact n_patients and Kish cluster factor sum(m_i^2) / sum(m_i).
repeated <- first
repeated$hospitalization_id <- rep(seq_len(nrow(first) %/% 3 + 1), times = rep(3, nrow(first) %/% 3 + 1))[seq_len(nrow(first))]
rep_out <- expected_by_hospital(list(repeated), repeated, coefficients, "SAT", covariates)
m_rep <- as.numeric(table(repeated$hospitalization_id))
stopifnot(rep_out$n_patients == length(m_rep), near(rep_out$deff_cluster, sum(m_rep^2) / sum(m_rep)), rep_out$deff_cluster > 2)
# When patient_id is present, repeat hospitalizations of the same patient merge into one patient cluster.
repeat_adm <- transform(first, hospitalization_id = seq_len(nrow(first)),
                        patient_id = paste0("P", ((seq_len(nrow(first)) - 1L) %/% 2L) + 1L))
adm_out <- expected_by_hospital(list(repeat_adm), repeat_adm, coefficients, "SAT", covariates)
m_adm <- as.numeric(table(repeat_adm$patient_id))
stopifnot(adm_out$n_patients == length(m_adm), adm_out$n_patients < nrow(repeat_adm),
          near(adm_out$deff_cluster, sum(m_adm^2) / sum(m_adm)))
# A missing patient_id falling back to hospitalization_id never merges with another row's matching patient_id.
collide_r2 <- transform(first[1:2, ], hospitalization_id = c("2002", "1001"), patient_id = c("1001", NA_character_))
col_out <- expected_by_hospital(list(collide_r2), collide_r2, coefficients, "SAT", covariates)
stopifnot(col_out$n_patients == 2L, near(col_out$deff_cluster, 1))
by_hand <- mean(plogis(pooled[["(Intercept)"]] + pooled[["age"]] * first$age + pooled[["sexMale"]] * (first$sex == "Male") + pooled[["CCI"]] * first$CCI +
                         pooled[["SOFA_prior"]] * first$SOFA_prior + pooled[["FiO2_prior"]] * first$FiO2_prior + pooled[["PEEP_prior"]] * first$PEEP_prior +
                         pooled[["sedation_prior"]] * first$sedation_prior + pooled[["NEE_prior"]] * first$NEE_prior))
stopifnot(near(round_2$expected_rate[round_2$hospital_id == "H1"], by_hand))
# Imputed copies: the mean of the expected rates. The observed days come from the site's data, once.
older <- transform(first, age = age + 20)
both <- expected_by_hospital(list(first, older), first, coefficients, "SAT", covariates)
stopifnot(both$n_eligible_days == nrow(first), both$expected_rate < by_hand,
          near(both$expected_rate, mean(c(by_hand, expected_by_hospital(list(older), older, coefficients, "SAT", covariates)$expected_rate))))
# Partial NA in a covariate still stops (broken imputation), while a site-wide all-NA covariate falls back to REFERENCE_PATIENT with a warning.
partial_na <- first; partial_na$CCI[1] <- NA
all_na_cci <- transform(first, CCI = NA_real_)
warned <- FALSE
fallback_out <- withCallingHandlers(
  expected_by_hospital(list(all_na_cci), all_na_cci, coefficients, "SAT", covariates),
  warning = function(w) { warned <<- TRUE; invokeRestart("muffleWarning") })
ref_cci <- transform(first, CCI = REFERENCE_PATIENT$CCI)
ref_out <- expected_by_hospital(list(ref_cci), ref_cci, coefficients, "SAT", covariates)
stopifnot(warned, fallback_out$imputed_missing_covariates == "CCI",
          near(fallback_out$expected_rate, ref_out$expected_rate))
# A coefficient that the site cannot use, or a partial missing covariate, stops. Days without a hospital return 0 rows with full schema.
empty_r2 <- expected_by_hospital(list(transform(first, hospital_id = NA)), transform(first, hospital_id = NA), coefficients, "SAT", covariates)
stopifnot(stops(expected_by_hospital(list(first), first, rbind(coefficients, data.frame(trial = "SAT", term = "weight", log_estimate = 1)), "SAT", covariates)),
          stops(expected_by_hospital(list(first), first, coefficients[-2, ], "SAT", covariates)),
          stops(expected_by_hospital(list(first), first, coefficients, "SBT", covariates)),
          stops(expected_by_hospital(list(partial_na), partial_na, coefficients, "SAT", covariates)),
          nrow(empty_r2) == 0,
          identical(names(empty_r2), c("trial", "hospital_id", "n_eligible_days", "n_delivered", "n_patients", "deff_cluster", "expected_rate", "imputed_missing_covariates")))

# ---- the hospitals compared: as one model on all days would ------------------------------------------------
compared <- compare_hospitals(round_2)
all_days <- suppressWarnings(glmer(update(formula, . ~ . + (1 | hospital_id)), days, family = binomial, nAGQ = 0))
one_model <- ranef(all_days)$hospital_id[, 1][match(compared$hospitals$hospital_id, rownames(ranef(all_days)$hospital_id))]
two_rounds <- log(compared$hospitals$odds_ratio)
raw <- qlogis(round_2$n_delivered / round_2$n_eligible_days)[match(compared$hospitals$hospital_id, round_2$hospital_id)]
cat("correlation with one model on all days:", round(cor(two_rounds, one_model), 4), "| largest difference (log odds):", round(max(abs(two_rounds - one_model)), 3),
    "| raw rates:", round(cor(raw, one_model), 3), "\n")
mor <- function(variance) exp(sqrt(2 * variance) * qnorm(0.75))
cat("median odds ratio: two rounds", round(compared$summary$median_odds_ratio, 3), "| one model", round(mor(VarCorr(all_days)$hospital_id[1]), 3), "| truth", round(mor(0.36), 3), "\n")
stopifnot(compared$summary$n_hospitals == n_hospitals, compared$summary$n_sites == 12, cor(two_rounds, one_model) > 0.99, max(abs(two_rounds - one_model)) < 0.15,
          cor(two_rounds, one_model) > cor(raw, one_model),
          abs(log(compared$summary$median_odds_ratio) - log(mor(VarCorr(all_days)$hospital_id[1]))) < 0.1,
          compared$summary$median_odds_ratio.low < compared$summary$median_odds_ratio, compared$summary$median_odds_ratio < compared$summary$median_odds_ratio.high,
          all(compared$hospitals$conf.low < compared$hospitals$share & compared$hospitals$share < compared$hospitals$conf.high),
          compared$summary$conf.low < compared$summary$share_pooled, compared$summary$share_pooled < compared$summary$conf.high,
          near(compared$summary$share_pooled, 100 * plogis(mean(qlogis(compared$hospitals$share / 100) - two_rounds)), 0.01),
          all(compared$hospitals$share > 0 & compared$hospitals$share < 100), identical(order(compared$hospitals$odds_ratio), order(compared$hospitals$share)))
# A hospital whose count is hidden or whose expected_rate hits the 0/1 boundary is left out cleanly. Two hospitals are too few.
hidden <- round_2; hidden$n_delivered[3] <- NA; hidden$expected_rate[3] <- NA
boundary <- round_2; boundary$expected_rate[1] <- 0; boundary$expected_rate[2] <- 1
stopifnot(compare_hospitals(hidden)$summary$n_hospitals == n_hospitals - 1, compare_hospitals(hidden)$summary$n_hospitals_left_out == 1,
          compare_hospitals(boundary)$summary$n_hospitals == n_hospitals - 2, compare_hospitals(boundary)$summary$n_hospitals_left_out == 2,
          is.na(compare_hospitals(round_2[1:2, ])$summary$median_odds_ratio), nrow(compare_hospitals(round_2[1:2, ])$hospitals) == 0)
cat("Second round passed\n")
