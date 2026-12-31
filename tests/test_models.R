# Rscript tests/test_models.R from the study root. Synthetic patients only.
# Checks code/helper/models.R, code/helper/imputation.R and the covariates of code/helper/plan.R.
suppressPackageStartupMessages({
  library(dplyr); library(tidyr); library(stringr); library(survival); library(lme4); library(glmmTMB); library(splines)
})
source("code/helper/plan.R")
source("code/helper/models.R")
source("code/helper/imputation.R")
SPEC_VERSION <- "test"
near <- function(a, b, tolerance = 1e-6) isTRUE(all.equal(unname(a), unname(b), tolerance = tolerance))
set.seed(20261231)

# ---- time zero ------------------------------------------------------------------
# The first patient was intubated on 1 January, so the row of 2 January holds the values of time zero.
days <- data.frame(hospitalization_id = c("a", "a", "b"), vent_start_date = as.Date("2100-01-01"),
                   icu_day_date = as.Date(c("2100-01-02", "2100-01-03", "2100-01-03")),
                   SOFA_prior = c(9, 4, 7), FiO2_prior = c(.8, .4, .5), PEEP_prior = c(10, 5, 8),
                   NEE_prior = c(1L, 0L, 1L), sedation_prior = c(1L, 1L, 0L))
zero <- time_zero(days)
stopifnot(identical(zero$hospitalization_id, "a"), zero$SOFA_bl == 9, zero$FiO2_bl == .8, zero$PEEP_bl == 10,
          zero$vaso_bl == 1, zero$sedation_bl == 1, setequal(names(zero), c("hospitalization_id", TIME_ZERO)))

# ---- type of ICU -----------------------------------------------------------------
type <- icu_type(c("medical_icu", "Surgical_ICU", "mixed_neuro_icu", "cardiothoracic_surgical_icu", "burn_icu", NA))
stopifnot(identical(as.character(type), c("medical", "surgical", "neuro", "cardiac", "other", NA)))
coded <- add_icu_indicators(data.frame(icu_type = type))
stopifnot(identical(coded$icu_surgical, c(0L, 1L, 0L, 0L, 0L, NA)), all(rowSums(coded[1:5, ICU_INDICATORS]) == c(0, 1, 1, 1, 1)))

# ---- reference patient, delivered or never delivered --------------------------------
typical <- reference_patient(data.frame(age = c(40, 60, 90, 61), vaso = c(0, 1, 1, 1), sex = c("Male", "Female", "Male", "Male")),
                             c("age", "vaso", "sex"))
stopifnot(typical$age == 60.5, typical$vaso == 1, typical$sex == "Male")
stopifnot(near(smd(c(2, 4, 6), c(1, 3, 5)), 0.5), is.na(smd(c(1, 1), c(1, 1))))
table_1b <- compare_groups(data.frame(age = c(60, 70, 80, 50, 60, 70), female = c(1, 1, 0, 0, 0, NA)),
                           c(TRUE, TRUE, TRUE, FALSE, FALSE, FALSE), c("age", "female"))
stopifnot(table_1b$smd[1] == 1, table_1b$delivered[2] == "2 (66.7%)", table_1b$n_missing[2] == 1)

# ---- 1,200 patients in 6 hospitals ----------------------------------------------------
n <- 1200
x <- data.frame(hospitalization_id = seq_len(n), hospital_id = rep(paste0("H", 1:6), each = n / 6),
                SAT = runif(n), SBT = runif(n), age = rnorm(n, 60, 12), sex = sample(c("Female", "Male"), n, TRUE),
                CCI = rpois(n, 2), icu_surgical = rbinom(n, 1, .3), icu_other = rep(c(1, 0), c(4, n - 4)), empty = NA_real_)
x$age_twice <- 2 * x$age
hospital <- rep(rnorm(6, 0, .5), each = n / 6)
x$death_in_hosp <- rbinom(n, 1, plogis(-1 + log(.5) * x$SAT + .02 * (x$age - 60) + .3 * x$CCI - .6 + hospital))
x$ICU_LOS <- pmax(1L, rnbinom(n, mu = exp(1.5 + .3 * x$SBT), size = 3))
exposures <- c("SAT", "SBT")
wanted <- c("age", "sex", "CCI", "icu_surgical", "icu_other", "age_twice", "empty")

# ---- covariates a site cannot estimate ---------------------------------------------------
checks <- check_covariates(wanted, exposures, x)
why <- setNames(checks$reason, checks$covariate)
stopifnot(identical(checks$covariate[checks$action == "used"], c("age", "sex", "CCI", "icu_surgical")),
          why["icu_other"] == "fewer than 10 patients in the smaller group", why["empty"] == "not recorded at this site",
          why["age_twice"] == "determined by the other terms", all(checks$vif[1:4] < 1.1))
# Ten patients are counted, not ten days: the four patients of icu_other stay too few with ten days each.
stopifnot(check_covariates("icu_other", exposures, x[rep(seq_len(n), 10), ])$action == "dropped")
x$nearly_age <- x$age + rnorm(n, 0, 1)
stopifnot(all(check_covariates(c("age", "nearly_age"), exposures, x)$flag == "VIF above 10"))

# ---- one model ----------------------------------------------------------------------------
clear_records()
quiet <- function(expr) { capture.output(value <- expr); value }
mixed <- quiet(fit_model("mortality", "logistic", "death_in_hosp", exposures, wanted, x))
by_hand <- glmer(death_in_hosp ~ SAT + SBT + age + sex + CCI + icu_surgical + (1 | hospital_id), data = x, family = binomial(),
                 control = glmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5)))
stopifnot(near(mixed$tidy$log_estimate, fixef(by_hand), 1e-4), near(mixed$tidy$estimate, exp(fixef(by_hand)), 1e-4),
          near(mixed$tidy$std.error, sqrt(diag(as.matrix(vcov(by_hand)))), 1e-3),       # log scale
          near(mixed$tidy$conf.low, exp(fixef(by_hand) - qnorm(.975) * sqrt(diag(as.matrix(vcov(by_hand))))), 1e-3),
          near(mixed$hospital_variance, as.numeric(VarCorr(by_hand)$hospital_id), 1e-3))
one_hospital <- quiet(fit_model("one hospital", "logistic", "death_in_hosp", exposures, "age", x[x$hospital_id == "H1", ]))
stopifnot(near(one_hospital$tidy$log_estimate, coef(glm(death_in_hosp ~ SAT + SBT + age, binomial(), x[x$hospital_id == "H1", ]))),
          is.na(one_hospital$hospital_variance))
stays <- quiet(fit_model("stay", "ztnb", "ICU_LOS", exposures, "age", x))
stopifnot(abs(stays$tidy$log_estimate[stays$tidy$term == "SBT"] - .3) < .2)

# Cox with few hospitals lists the hospitals among its coefficients. They are not terms of the model.
x$time <- rexp(n, .1); x$extub_live <- rbinom(n, 1, .7)
few <- x[x$hospital_id %in% c("H1", "H2", "H3"), ]
cox <- quiet(fit_model("cox", "cox", "extub_live", exposures, "age", few, response = "Surv(time, extub_live)"))
stopifnot(identical(cox$tidy$term, c("SAT", "SBT", "age")), all(is.finite(cox$tidy$std.error)))
x$event_fg <- factor(sample(c("censored", "extubated", "died"), n, TRUE), levels = c("censored", "extubated", "died"))
fine_gray <- quiet(fit_model("fg", "finegray", "event_fg", exposures, c("age", "sex"), x, response = "Surv(time, event_fg)"))
by_hand <- tidycmprsk::crr(Surv(time, event_fg) ~ SAT + SBT + age + sex, data = x, failcode = "extubated")
stopifnot(near(fine_gray$tidy$log_estimate, by_hand$cmprsk$coef), identical(fine_gray$tidy$term, c("SAT", "SBT", "age", "sexMale")))

# A model that cannot be fitted says so and does not stop the script.
nobody <- quiet(fit_model("nobody", "finegray", "event_fg", exposures, "age", mutate(x, event_fg = factor("censored", levels(event_fg))),
                          response = "Surv(time, event_fg)"))
stopifnot(all(is.na(nobody$tidy$estimate)), identical(nobody$tidy$term, exposures), nzchar(nobody$tidy$warnings[1]))

# ---- the records ----------------------------------------------------------------------------
spec <- records$specs[records$specs$model == "mortality", ]
stopifnot(nrow(records$specs) == 6, spec$n_events == sum(x$death_in_hosp), spec$n_rows == n, spec$n_hospitals == 6,
          spec$covariates_dropped == "icu_other; age_twice; empty", spec$reference_levels == "sex=Female; icu_type=medical",
          spec$random_effects == "(1 | hospital_id)", spec$missing_data == "complete rows", spec$status == "fitted",
          records$specs$random_effects[records$specs$model == "fg"] == "none",
          records$specs$status[records$specs$model == "nobody"] == "not fitted")
covariance <- records$covariances[records$covariances$model == "mortality", ]
stopifnot(nrow(covariance) == 7^2, near(covariance$covariance[covariance$term_1 == "SAT" & covariance$term_2 == "SAT"],
                                        mixed$tidy$std.error[mixed$tidy$term == "SAT"]^2))

# ---- imputation --------------------------------------------------------------------------------
# Rubin's rules give the same answer as mice::pool.
gaps <- x[c("death_in_hosp", "SAT", "SBT", "age", "CCI")]
gaps$CCI[runif(n) < plogis(-1 + gaps$death_in_hosp)] <- NA
filled <- mice::mice(gaps, m = 5, maxit = 2, seed = 1, printFlag = FALSE)
fits <- lapply(1:5, function(i) glm(death_in_hosp ~ SAT + SBT + age + CCI, binomial(), mice::complete(filled, i)))
theirs <- summary(mice::pool(mice::as.mira(fits), dfcom = Inf))
ours <- ratio_table(rubin(lapply(fits, fixed_effects)))
stopifnot(near(ours$log_estimate, theirs$estimate), near(ours$std.error, theirs$std.error), near(ours$p.value, theirs$p.value, 1e-4))

# Gaps are filled, everything else stays, and an empty column stays empty.
gaps$empty <- NA_real_
gaps$SAT[1:3] <- NA
copies <- fill_gaps(gaps, c("age", "CCI", "empty"), c("SAT", "SBT", "death_in_hosp"), 2, 1)
stopifnot(length(copies) == 2, !anyNA(copies[[1]]$CCI), all(is.na(copies[[1]]$empty)), sum(is.na(copies[[1]]$SAT)) == 3,
          identical(copies[[1]]$age, gaps$age), !identical(copies[[1]]$CCI, copies[[2]]$CCI),
          identical(copies[[1]]$CCI[!is.na(gaps$CCI)], gaps$CCI[!is.na(gaps$CCI)]))

# Patients and their days. A day takes the covariates of its own patient and copy.
hosp <- transform(x, SAT_prop_final_primary = SAT, SBT_prop_final_2min = SBT, alive_28d = 1 - death_in_hosp, VFD_28 = 10, time_fg = time,
                  SOFA_bl = CCI + 3, FiO2_bl = .5, PEEP_bl = 5 + CCI, vaso_bl = icu_surgical, sedation_bl = 1,
                  SOFA_mean = CCI + 2, FiO2_mean = .4, PEEP_mean = 5 + CCI,
                  icu_type = icu_type(ifelse(icu_surgical == 1, "surgical_icu", "medical_icu")))
hosp$CCI[1:200] <- NA
hosp$icu_type[201:220] <- NA
hosp <- add_icu_indicators(hosp)
day_rows <- transform(hosp[rep(seq_len(n), 2), c("hospitalization_id", "hospital_id", "age", "sex", "CCI")], vent_day = rep(1:2, each = n),
                      SOFA_prior = rep(hosp$SOFA_bl, 2), FiO2_prior = runif(2 * n, .3, .9), PEEP_prior = 5, sedation_prior = 1,
                      NEE_prior = 0, SAT_eligible = 1, SBT_eligible = 1, SAT_delivered_primary = rbinom(2 * n, 1, .5),
                      SBT_delivered_2min = 0, extub_live = 0, died_today = 0)
day_rows$SOFA_prior[1:50] <- NA
N_IMPUTATIONS <- 3
both <- quiet(impute_covariates(hosp, day_rows))
second <- both$days[[2]]
stopifnot(length(both$patients) == 3, length(both$days) == 3, !anyNA(both$patients[[1]]$CCI), !anyNA(second$SOFA_prior),
          identical(second$hospitalization_id, day_rows$hospitalization_id),
          identical(second$CCI, both$patients[[2]]$CCI[match(second$hospitalization_id, both$patients[[2]]$hospitalization_id)]),
          all(rowSums(both$patients[[1]][ICU_INDICATORS]) == (both$patients[[1]]$icu_type != "medical")))
stopifnot(length(quiet(impute_covariates(filter(hosp, !is.na(CCI), !is.na(icu_type)), filter(day_rows, !is.na(SOFA_prior))))$days) == 1)

imputed <- quiet(fit_model("imputed", "logistic", "death_in_hosp", exposures, c("age", "CCI"), both$patients))
observed <- quiet(fit_model("observed", "logistic", "death_in_hosp", exposures, c("age", "CCI"), hosp))
stopifnot(imputed$n == n, observed$n == n - 200, tail(records$specs$missing_data, 2) == c("multiple imputation", "complete rows"))

# Analysis 6 has covariates but no exposure.
no_exposure <- quiet(fit_model("benchmark", "logistic", "death_in_hosp", character(0), c("age", "CCI"), x,
                               per_fit = function(fit, data) nrow(data)))
stopifnot(no_exposure$tidy$term == c("(Intercept)", "age", "CCI"), no_exposure$per_fit[[1]] == n)

# A site without any usable row still finishes the script.
nobody <- quiet(fit_model("nobody", "logistic", "death_in_hosp", exposures, c("age", "sex"), mutate(x, SAT = NA_real_)))
stopifnot(nobody$n == 0, all(is.na(nobody$tidy$estimate)), all(grepl("not fitted", nobody$tidy$warnings)))

cat("Synthetic models passed\n")
