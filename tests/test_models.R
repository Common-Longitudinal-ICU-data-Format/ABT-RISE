# Rscript tests/test_models.R from the study root. Synthetic patients only.
# Checks code/helper/models.R, code/helper/imputation.R and the covariates of code/helper/plan.R.
suppressPackageStartupMessages({
  library(dplyr); library(tidyr); library(stringr); library(survival); library(lme4); library(glmmTMB); library(splines)
})
source("code/helper/plan.R")
source("code/helper/models.R")
source("code/helper/imputation.R")
source("code/helper/second_round.R")     # eligible_days(), which script 06 uses

# ---- how many processes at once -----------------------------------------------------------
# One core stays free, and each process needs 2 GB. What the system does not say sets no limit; nothing known is 1.
stopifnot(cores_for(16, 64) == 15, cores_for(16, 8) == 4, cores_for(2, 64) == 1, cores_for(1, 64) == 1,
          cores_for(NA, 16) == 8, cores_for(12, NA) == 11, cores_for(NA, NA) == 1, cores_for(8, 1) == 1,
          cores_to_use("6", windows = FALSE) == 6, cores_to_use("0", windows = FALSE) == 1,
          cores_to_use("16", windows = TRUE) == 1, cores_to_use("", windows = TRUE) == 1,
          cores_to_use("many", windows = FALSE) == cores_to_use("", windows = FALSE), N_CORES >= 1,
          is.na(memory_gb()) || memory_gb() > 0.5)
SPEC_VERSION <- "test"
near <- function(a, b, tolerance = 1e-6) isTRUE(all.equal(unname(a), unname(b), tolerance = tolerance))
set.seed(20261231)

# ---- time zero ------------------------------------------------------------------
# The first patient was intubated on 1 January, so the row of 2 January holds the values of time zero.
# Duplicate time-zero rows for one hospitalization collapse to a single row so left joins never fan out.
days <- data.frame(hospitalization_id = c("a", "a", "a", "b"), vent_start_date = as.Date("2100-01-01"),
                   icu_day_date = as.Date(c("2100-01-02", "2100-01-02", "2100-01-03", "2100-01-03")),
                   SOFA_prior = c(9, 9, 4, 7), FiO2_prior = c(.8, .8, .4, .5), PEEP_prior = c(10, 10, 5, 8),
                   NEE_prior = c(1L, 1L, 0L, 1L), sedation_prior = c(1L, 1L, 1L, 0L))
zero <- time_zero(days)
stopifnot(identical(zero$hospitalization_id, "a"), nrow(zero) == 1L, zero$SOFA_bl == 9, zero$FiO2_bl == .8, zero$PEEP_bl == 10,
          zero$vaso_bl == 1, zero$sedation_bl == 1, setequal(names(zero), c("hospitalization_id", TIME_ZERO)))

# ---- type of ICU -----------------------------------------------------------------
type <- icu_type(c("medical_icu", "Surgical_ICU", "mixed_neuro_icu", "cardiothoracic_surgical_icu", "burn_icu", NA))
stopifnot(identical(as.character(type), c("medical", "surgical", "neuro", "cardiac", "other", NA)))
coded <- add_icu_indicators(data.frame(icu_type = type))
stopifnot(identical(coded$icu_surgical, c(0L, 1L, 0L, 0L, 0L, NA)), all(rowSums(coded[1:5, ICU_INDICATORS]) == c(0, 1, 1, 1, 1)))

stopifnot(identical(known_sex(c("Female", " male", "F", "M", "Unknown", NA)), c("Female", "Male", "Female", "Male", NA, NA)),
          inherits(try(known_sex(c("0", "1")), silent = TRUE), "try-error"))

# ---- reference patient, delivered or never delivered --------------------------------
# The same patient at every site (D-95): no data of the site goes in. An ICU type that is not named is 0, the medical ICU.
typical <- reference_patient(c("age", "sex", "PEEP_prior", "icu_neuro"))
stopifnot(identical(typical, data.frame(age = 65, sex = "Male", PEEP_prior = 5, icu_neuro = 0)),
          inherits(try(reference_patient(c("age", "something_else")), silent = TRUE), "try-error"))
stopifnot(near(smd(c(2, 4, 6), c(1, 3, 5)), 0.5), is.na(smd(c(1, 1), c(1, 1))))
table_1b <- compare_groups(data.frame(age = c(60, 70, 80, 50, 60, 70), female = c(1, 1, 0, 0, 0, NA)),
                           c(TRUE, TRUE, TRUE, FALSE, FALSE, FALSE), c("age", "female"))
stopifnot(table_1b$smd[1] == 1, table_1b$delivered[2] == "2 (66.7%)", table_1b$n_missing[2] == 1)
# CCI is a number in both columns, also when one group has only the values 0 and 1.
few_values <- compare_groups(data.frame(CCI = c(0, 1, 1, 2, 3, 3)), rep(c(TRUE, FALSE), each = 3), "CCI")
stopifnot(few_values$delivered == "1 (0.5-1)", few_values$never_delivered == "3 (2.5-3)")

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
# Non-ICU binary indicators (such as vasopressor or eligibility flags) stay in the model even with fewer than 10 patients.
x$rare_vaso <- rep(c(1L, 0L), c(6, n - 6))
stopifnot(check_covariates("rare_vaso", exposures, x)$action == "used")
# A near-singular correlation matrix that passes qr(X) rank check returns NA VIF instead of crashing check_covariates().
poly_t <- seq(1, 2, length.out = n)
poly_cols <- paste0("poly_", 1:8)
for (k in 1:8) x[[poly_cols[k]]] <- poly_t^k
near_sing <- check_covariates(poly_cols, exposures, x)
stopifnot(all(near_sing$action == "used"), all(is.na(near_sing$vif)))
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
by_hand_ztnb <- glmmTMB(ICU_LOS ~ SAT + SBT + age + (1 | hospital_id), data = x, family = truncated_nbinom2(link = "log"))
stopifnot(abs(stays$tidy$log_estimate[stays$tidy$term == "SBT"] - .3) < .2,
          near(stays$tidy$log_estimate, glmmTMB::fixef(by_hand_ztnb)$cond, 1e-4),
          near(stays$tidy$std.error, sqrt(diag(as.matrix(vcov(by_hand_ztnb)$cond))), 1e-3))
stays_no_hosp <- quiet(fit_model("stay_no_hosp", "ztnb", "ICU_LOS", exposures, "age", x, hospital = FALSE))
by_hand_ztnb0 <- glmmTMB(ICU_LOS ~ SAT + SBT + age, data = x, family = truncated_nbinom2(link = "log"))
stopifnot(stays_no_hosp$status == "fitted",
          near(stays_no_hosp$tidy$log_estimate, glmmTMB::fixef(by_hand_ztnb0)$cond, 1e-4),
          near(stays_no_hosp$tidy$std.error, sqrt(diag(as.matrix(vcov(by_hand_ztnb0)$cond))), 1e-3))
x$VFD_28 <- rnbinom(n, mu = exp(1.8 + .25 * x$SAT - .01 * (x$age - 60)), size = 3)
nb_scaled <- quiet(fit_model("nb_scaled", "nb", "VFD_28", exposures, c("age", "CCI"), x))
by_hand_nb <- glmmTMB(VFD_28 ~ SAT + SBT + age + CCI + (1 | hospital_id), data = x, family = nbinom2(link = "log"))
stopifnot(nb_scaled$status == "fitted",
          near(nb_scaled$tidy$log_estimate, glmmTMB::fixef(by_hand_nb)$cond, 1e-4),
          near(nb_scaled$tidy$std.error, sqrt(diag(as.matrix(vcov(by_hand_nb)$cond))), 1e-3))

# Cox with few hospitals lists the hospitals among its coefficients. They are not terms of the model.
x$time <- rexp(n, .1); x$extub_live <- rbinom(n, 1, .7)
few <- x[x$hospital_id %in% c("H1", "H2", "H3"), ]
cox <- quiet(fit_model("cox", "cox", "extub_live", exposures, "age", few, response = "Surv(time, extub_live)"))
stopifnot(identical(cox$tidy$term, c("SAT", "SBT", "age")), all(is.finite(cox$tidy$std.error)))
x$event_fg <- factor(sample(c("censored", "extubated", "competing"), n, TRUE), levels = c("censored", "extubated", "competing"))
fine_gray <- quiet(fit_model("fg", "finegray", "event_fg", exposures, c("age", "sex"), x, response = "Surv(time, event_fg)"))
by_hand <- tidycmprsk::crr(Surv(time, event_fg) ~ SAT + SBT + age + sex, data = x, failcode = "extubated")
stopifnot(near(fine_gray$tidy$log_estimate, by_hand$cmprsk$coef), identical(fine_gray$tidy$term, c("SAT", "SBT", "age", "sexMale")))

# Everybody was extubated: a Cox and a Fine-Gray model still have an answer.
everybody <- mutate(x, extub_live = 1, event_fg = factor("extubated", levels(event_fg)))
for (model in list(quiet(fit_model("all out", "cox", "extub_live", exposures, "age", everybody, response = "Surv(time, extub_live)")),
                   quiet(fit_model("all out", "finegray", "event_fg", exposures, "age", everybody, response = "Surv(time, event_fg)"))))
  stopifnot(model$status == "fitted", is.finite(model$tidy$estimate))

# Without hospitals the plan has glm.nb. Where it fails, quasi-Poisson.
no_hospitals <- quiet(fit_model("glm.nb", "nb_glm", "ICU_LOS", exposures, "age", x, hospital = FALSE))
stopifnot(near(no_hospitals$tidy$log_estimate, coef(MASS::glm.nb(ICU_LOS ~ SAT + SBT + age, x)), 1e-5),
          no_hospitals$estimator == "negative_binomial_glm", stays$estimator == "glmmTMB")
# Values without extra spread have no dispersion: glm.nb says "converged" and warns. All copies then use quasi-Poisson.
no_spread <- mutate(x, VFD_28 = 20 + rbinom(n, 7, .5))
narrow <- quiet(fit_model("narrow", "nb_glm", "VFD_28", exposures, "age", list(no_spread, no_spread), hospital = FALSE))
stopifnot(narrow$status == "fitted", narrow$estimator == "quasipoisson_glm", tail(records$specs$family, 1) == "quasi-Poisson (log)",
          near(narrow$tidy$log_estimate, coef(glm(VFD_28 ~ SAT + SBT + age, quasipoisson(), no_spread))))
fractions <- mutate(x, ICU_LOS = if_else(row_number() == 1, -1, as.numeric(ICU_LOS)))      # glm.nb refuses, and so does Poisson
stopifnot(quiet(fit_model("impossible", "nb_glm", "ICU_LOS", exposures, "age", fractions, hospital = FALSE))$status == "not fitted")

# The Cox model reports theta, the logistic model the intraclass correlation.
stopifnot(cox$hospital_variance >= 0, is.na(hospital_icc(cox)), near(hospital_icc(mixed), mixed$hospital_variance / (mixed$hospital_variance + pi^2 / 3)))

# Nothing is called fitted that has no answer: no death, no extubation, an exposure that never varies.
no_death <- quiet(fit_model("no death", "logistic", "death_in_hosp", exposures, "age", mutate(x[x$hospital_id == "H1", ], death_in_hosp = 0)))
no_extubation <- quiet(fit_model("no extubation", "cox", "extub_live", exposures, "age", mutate(x, extub_live = 0), response = "Surv(time, extub_live)"))
for (model in list(no_death, no_extubation)) stopifnot(model$status == "not fitted", is.na(model$tidy$estimate), nzchar(model$tidy$warnings))
no_sbt <- quiet(fit_model("no SBT", "logistic", "death_in_hosp", exposures, "age", mutate(x, SBT = 0)))
stopifnot(no_sbt$status == "fitted", is.finite(no_sbt$tidy$estimate[no_sbt$tidy$term == "SAT"]), is.na(no_sbt$tidy$estimate[no_sbt$tidy$term == "SBT"]))

# ---- a group in which nobody has the event --------------------------------------------------
# All deaths are in patients with a vasopressor, and there SAT makes no difference (10 of 20 and 40 of 80 die). A model
# without the vasopressor would show a protective SAT. The intercept, a patient without a vasopressor, is infinite too.
confounded <- data.frame(hospitalization_id = 1:200, hospital_id = "H1", vaso_bl = rep(c(1, 0), each = 100),
                         SAT = rep(c(1, 0, 1, 0), c(20, 80, 80, 20)), SBT = rep(0:1, 100),
                         death_in_hosp = c(rep(1:0, each = 10), rep(1:0, each = 40), rep(0, 100)))
adjusted <- quiet(fit_model("confounded", "logistic", "death_in_hosp", exposures, "vaso_bl", confounded))
full_model <- suppressWarnings(glm(death_in_hosp ~ SAT + SBT + vaso_bl, binomial(), confounded))
spec <- tail(records$specs, 1)
stopifnot(near(adjusted$tidy$estimate[adjusted$tidy$term == "SAT"], 1), near(adjusted$tidy$log_estimate[1:2], coef(full_model)[2:3], 1e-5),
          near(adjusted$tidy$std.error[1:2], sqrt(diag(vcov(full_model)))[2:3], 1e-5),
          is.na(adjusted$tidy$estimate[adjusted$tidy$term == "vaso_bl"]), adjusted$covariates == "vaso_bl",
          spec$not_estimable == "(Intercept); vaso_bl", spec$n_rows == 200, spec$n_rows_certain == 100, spec$covariates_dropped == "",
          grepl("nobody in the group vaso_bl = 0", tail(records$checks$reason, 1)))

# The same in Fine-Gray, Cox and the mixed model, against the full model with its (nearly) infinite coefficient.
x$unsedated <- as.integer(seq_len(n) %in% sample(n, 40))
y <- mutate(x, event_fg = replace(event_fg, unsedated == 1, "competing"), extub_live = if_else(unsedated == 1, 0, extub_live),
            death_in_hosp = if_else(unsedated == 1, 0, death_in_hosp))
with_unsedated <- c("age", "unsedated")
same_as_full <- function(model, b, V) {
  ours <- model$tidy[match(c("SAT", "SBT", "age"), model$tidy$term), ]
  theirs <- match(ours$term, names(b))
  stopifnot(model$status == "fitted", near(ours$log_estimate, b[theirs], 2e-3), near(ours$std.error, sqrt(diag(as.matrix(V)))[theirs], 2e-3))
}
full <- tidycmprsk::crr(Surv(time, event_fg) ~ SAT + SBT + age + unsedated, data = y, failcode = "extubated")$cmprsk
same_as_full(quiet(fit_model("separated", "finegray", "event_fg", exposures, with_unsedated, y, response = "Surv(time, event_fg)")), full$coef, full$var)
full <- suppressWarnings(coxph(Surv(time, extub_live) ~ SAT + SBT + age + unsedated, y))
same_as_full(quiet(fit_model("separated", "cox", "extub_live", exposures, with_unsedated, y, response = "Surv(time, extub_live)", hospital = FALSE)),
             coef(full), vcov(full))
without <- coxph(Surv(time, extub_live) ~ SAT + SBT + age + frailty(hospital_id, distribution = "gamma"), y[y$unsedated == 0, ])
same_as_full(quiet(fit_model("separated", "cox", "extub_live", exposures, with_unsedated, y, response = "Surv(time, extub_live)")),
             coef(without)[1:3], vcov(without)[1:3, 1:3])      # exact in a Cox model, where such rows add nothing
full <- suppressWarnings(suppressMessages(glmer(death_in_hosp ~ SAT + SBT + age + unsedated + (1 | hospital_id), y, binomial(), glmerControl(optimizer = "bobyqa"))))
same_as_full(quiet(fit_model("separated", "logistic", "death_in_hosp", exposures, with_unsedated, y)), fixef(full), suppressWarnings(vcov(full)))

counts <- mutate(y, VFD_28 = if_else(unsedated == 1, 0, rnbinom(n, mu = exp(2 + .3 * SAT), size = 2)))
full <- suppressWarnings(MASS::glm.nb(VFD_28 ~ SAT + SBT + age + unsedated, counts))
same_as_full(quiet(fit_model("separated", "nb_glm", "VFD_28", exposures, with_unsedated, counts, hospital = FALSE)), coef(full), vcov(full))
invisible(quiet(fit_model("separated", "nb", "VFD_28", exposures, with_unsedated, counts)))
stopifnot(tail(records$specs$status, 1) == "fitted", tail(records$specs$not_estimable, 1) == "unsedated")

# Also a sex, a type of ICU, and the type that the others are compared with.
wards <- mutate(x, icu_surgical = as.integer(seq_len(n) %% 3 == 1), icu_neuro = as.integer(seq_len(n) %% 3 == 2))
no_deaths_in <- function(rows) quiet(fit_model("group", "logistic", "death_in_hosp", exposures, c("sex", "icu_surgical", "icu_neuro"),
                                               mutate(wards, death_in_hosp = if_else({{ rows }}, 0, death_in_hosp))))
stopifnot(identical(no_deaths_in(sex == "Male")$not_estimable, "sex"), identical(no_deaths_in(icu_neuro == 1)$not_estimable, "icu_neuro"),
          identical(no_deaths_in(icu_neuro + icu_surgical == 0)$not_estimable, c("(Intercept)", "icu_surgical", "icu_neuro")))

# Rows with a certain outcome still count where the full model counts them. First: the censoring in Fine-Gray.
# Every patient of the group is censored on day 2, and that changes the weights of the others.
censored <- data.frame(hospitalization_id = 1:400, hospital_id = "H1", SAT = rep(0:1, each = 200), SBT = rep(0:1, 200),
                       time = rep(rep(c(1, 1.5, 3, 2), 2), c(10, 10, 80, 100, 60, 10, 30, 100)))
censored <- mutate(censored, age = seq_len(400) %% 7, vaso_bl = as.integer(time == 2),
                   event_fg = factor(case_when(time == 2 ~ "censored", time == 1 ~ "competing", TRUE ~ "extubated"), levels(x$event_fg)))
full <- cmprsk::crr(censored$time, censored$event_fg, as.matrix(censored[c("SAT", "SBT", "age", "vaso_bl")]), failcode = "extubated", cencode = "censored", maxiter = 100)
same_as_full(quiet(fit_model("censored", "finegray", "event_fg", exposures, c("age", "vaso_bl"), censored, response = "Surv(time, event_fg)")),
             full$coef, full$var)
# Second: the days that place the spline of the discrete-time model.
stay <- c(rep(28, 200), sample(2:14, 200, TRUE))
daily <- data.frame(hospitalization_id = rep(1:400, stay), hospital_id = "H1", sedation_prior = rep(rep(1:0, each = 200), stay),
                    last = rep(stay, stay), vent_day = sequence(stay))
daily <- mutate(daily, SAT = rbinom(n(), 1, if_else(vent_day > 10, .8, .1)), SBT = rbinom(n(), 1, .5), age = rnorm(n()),
                extub_live = as.integer(vent_day == last & sedation_prior == 0 & runif(n()) < .8))
full <- suppressWarnings(glm(extub_live ~ SAT + SBT + age + sedation_prior + ns(vent_day, df = 3), binomial(), daily))
same_as_full(quiet(fit_model("spline", "logistic", "extub_live", exposures, c("age", "sedation_prior"), daily, also = "ns(vent_day, df = 3)")),
             coef(full), vcov(full))
# Third: the dispersion of the quasi-Poisson model. Here the group is a number with two values.
flat <- mutate(x, CCI = as.integer(seq_len(n) %% 3 > 0), VFD_28 = CCI * (20 + rbinom(n, 7, .5)))
full <- glm(VFD_28 ~ SAT + SBT + age + CCI, quasipoisson(), flat)
two_valued <- quiet(fit_model("dispersion", "nb_glm", "VFD_28", exposures, c("age", "CCI"), flat, hospital = FALSE))
same_as_full(two_valued, coef(full), vcov(full))
stopifnot(two_valued$estimator == "quasipoisson_glm", identical(two_valued$not_estimable, c("(Intercept)", "CCI")))

# Two hospitals, and in one of them nobody has the event: the model that is recorded is the model that was fitted.
two_hospitals <- mutate(x, hospital_id = if_else(seq_len(n) %% 3 == 0, "H1", "H2"), vaso_bl = as.integer(hospital_id == "H2"),
                        death_in_hosp = vaso_bl * death_in_hosp)
invisible(quiet(fit_model("two hospitals", "logistic", "death_in_hosp", exposures, "vaso_bl", two_hospitals)))
spec <- tail(records$specs, 1)
stopifnot(spec$random_effects == "(1 | hospital_id)", spec$estimator == "glmer", spec$n_hospitals == 2)

# Deaths only with sedation, and there the vasopressor equals SAT. Only their joint effect is known: neither gets an estimate.
joint <- expand.grid(SAT = 0:1, SBT = 0:1, sedation_prior = 0:1, i = 1:50)
joint <- mutate(joint, hospitalization_id = row_number(), hospital_id = "H1", NEE_prior = if_else(sedation_prior == 1, SAT, 1L - SAT),
                death_in_hosp = as.integer(sedation_prior == 1 & i <= if_else(SAT == 1, 40, 10)))
alike <- quiet(fit_model("alike", "logistic", "death_in_hosp", exposures, c("NEE_prior", "sedation_prior"), joint))
stopifnot(identical(alike$not_estimable, c("(Intercept)", "SAT", "NEE_prior", "sedation_prior")), is.na(alike$tidy$estimate[alike$tidy$term == "SAT"]),
          near(alike$tidy$estimate[alike$tidy$term == "SBT"], 1), sum(alike$tidy$term == "SAT") == 1,
          tail(records$specs$exposures_estimated, 1) == "SBT")

# The baseline is certain in one of two copies only: its coefficient has no average.
some_die <- mutate(confounded, death_in_hosp = replace(death_in_hosp, 101:105, 1))
moved <- mutate(some_die, vaso_bl = replace(vaso_bl, 101:105, 1))
baseline <- quiet(fit_model("baseline", "logistic", "death_in_hosp", exposures, "vaso_bl", list(some_die, moved)))
stopifnot(baseline$status == "fitted", identical(baseline$tidy$term[is.finite(baseline$tidy$estimate)], exposures))

# A script can ask what is certain for a patient of its own: here one without a vasopressor, one with, and one not known.
asked <- quiet(fit_model("asked", "logistic", "death_in_hosp", exposures, "vaso_bl", confounded,
                         per_fit = function(fit, data, certain_effect) certain_effect(data.frame(SAT = 0, SBT = 0, vaso_bl = c(0, 1, NA)))))
stopifnot(identical(asked$per_fit[[1]] < 0, c(TRUE, FALSE, NA)))

# An exposure without the event in one group has no estimate. The other exposure has.
yes_no <- mutate(x, SBT = rbinom(n, 1, .5), extub_live = if_else(SBT == 1, 0, extub_live))
no_event <- quiet(fit_model("SBT", "cox", "extub_live", exposures, "age", yes_no, response = "Surv(time, extub_live)"))
stopifnot(is.finite(no_event$tidy$estimate[no_event$tidy$term == "SAT"]), is.na(no_event$tidy$estimate[no_event$tidy$term == "SBT"]),
          tail(records$specs$exposures, 1) == "SAT; SBT", tail(records$specs$exposures_estimated, 1) == "SAT")
# The group can lose its last event when a row with a gap leaves.
late <- mutate(x, vaso_bl = as.integer(seq_len(n) %% 2), age = if_else(vaso_bl == 1 & death_in_hosp == 1, NA, age))
stopifnot(identical(quiet(fit_model("late", "logistic", "death_in_hosp", exposures, c("age", "vaso_bl"), late))$not_estimable, "vaso_bl"))
# A number that separates the outcome has no finite estimate. Neither have two exposures that are the same.
one <- x[x$hospital_id == "H1", ]
cut <- quiet(fit_model("cut", "logistic", "death_in_hosp", exposures, "CCI", mutate(one, CCI = if_else(death_in_hosp == 1, CCI + 100, CCI))))
twins <- quiet(fit_model("twins", "logistic", "death_in_hosp", exposures, "age", mutate(x, SBT = SAT)))
stopifnot(cut$status == "not fitted", twins$status == "not fitted", grepl("cannot be told apart", twins$tidy$warnings))
# Two exposures that nearly agree have finite estimates with wide limits.
near_twins <- expand.grid(SAT = c(0, 1/28, 27/28, 1), other = 0:1, i = 1:10)
near_twins <- mutate(near_twins, hospitalization_id = row_number(), hospital_id = "H1", death_in_hosp = as.integer(i <= 5),
                     SBT = SAT + other * if_else(SAT < .5, 1/28, -1/28))
stopifnot(quiet(fit_model("near twins", "logistic", "death_in_hosp", exposures, character(0), near_twins))$status == "fitted")

# ---- finite or infinite ------------------------------------------------------------------------
# A large coefficient can be finite: here 2 deaths among 28 patients with SAT on 1 day of 7, none among 12 with daily SAT.
tail_of <- function(model, term) unlist(model$tidy[model$tidy$term == term, c("log_estimate", "std.error")])
large <- data.frame(hospitalization_id = 1:600, hospital_id = "H1", SAT = rep(c(0, 1/7, 1), c(560, 28, 12)), SBT = rep(0:1, 300),
                    death_in_hosp = rep(c(1, 0, 1, 0), c(140, 420, 2, 38)))
sparse <- quiet(fit_model("sparse", "logistic", "death_in_hosp", exposures, character(0), large))
stopifnot(sparse$status == "fitted", near(tail_of(sparse, "SAT"), c(-10.268, 5.173), 1e-3), abs(tail_of(sparse, "SBT")[1]) < 1e-6)
# Without the two deaths it is infinite, although glm() stops at a number. In many rows it stops early, at a small one.
none <- mutate(large, death_in_hosp = if_else(SAT > 0, 0, death_in_hosp))
many <- none[rep(1:600, 100), ]
for (d in list(none, many)) {
  model <- quiet(fit_model("infinite", "logistic", "death_in_hosp", exposures, character(0), d))
  stopifnot(is.na(tail_of(model, "SAT")), tail(records$specs$not_estimable, 1) == "SAT")
}
# The same data as a count, with a hospital term, and as a hazard: all patients without an event leave on day 28.
large <- mutate(large, hospital_id = rep(1:6, 100), VFD_28 = death_in_hosp * (1 + seq_len(600) %% 5), ICU_LOS = 1 + VFD_28, extub_live = death_in_hosp,
                time = if_else(death_in_hosp == 1, 1 + seq_len(600) %% 25, 28),
                event_fg = factor(if_else(death_in_hosp == 1, "extubated", "censored"), levels(x$event_fg)))
none <- mutate(large, across(c(death_in_hosp, VFD_28, extub_live), \(v) if_else(SAT > 0, 0, v)), ICU_LOS = 1 + VFD_28,
               time = if_else(SAT > 0, 28, time), event_fg = replace(event_fg, SAT > 0, "censored"))
kinds <- list(list("logistic", "death_in_hosp", "death_in_hosp"), list("nb", "VFD_28", "VFD_28"), list("ztnb", "ICU_LOS", "ICU_LOS"),
              list("nb_glm", "VFD_28", "VFD_28"), list("cox", "extub_live", "Surv(time, extub_live)"), list("finegray", "event_fg", "Surv(time, event_fg)"))
for (k in kinds) {
  fit_to <- function(d) quiet(fit_model(paste("large", k[[1]]), k[[1]], k[[2]], exposures, character(0), d, response = k[[3]], hospital = k[[1]] != "nb_glm"))
  finite <- fit_to(large)
  stopifnot(finite$status == "fitted", tail_of(finite, "SAT")[1] < -8, is.na(tail_of(fit_to(none), "SAT")))
}
# The rule itself. A hazard compares each event with the patients still at risk, and with those who died in Fine-Gray.
finite_of <- function(kind, event, z, until = NA, from = -Inf) finite_columns(pulls(kind, event, cbind(one = 1, z), data.frame(from, until)))
stopifnot(finite_of("logistic", c(FALSE, TRUE, FALSE, TRUE), 1:4) == c("one", "z"), !length(finite_of("logistic", c(FALSE, FALSE, TRUE, TRUE), 1:4)),
          finite_of("nb", c(TRUE, TRUE, FALSE), c(1, 3, 2)) == c("one", "z"), !length(finite_of("nb", c(TRUE, TRUE, FALSE), c(1, 1, 2))),
          !length(finite_of("cox", c(TRUE, TRUE, FALSE), 3:1, 1:3)), finite_of("cox", c(TRUE, TRUE, FALSE), c(2, 3, 1), 1:3) == "z",
          finite_of("cox", c(TRUE, TRUE), 1:2, c(1, 1)) == "z",                     # two events at one time
          !length(finite_of("cox", c(TRUE, FALSE, TRUE), c(2, 1, 9), c(1, 1, 2), c(0, 0, 1))))     # day 2 is not compared with day 1

# Nobody is extubated after day 1. The effect of the days is infinite, and the exposures keep the estimates of day 1.
first_day <- mutate(daily, extub_live = if_else(vent_day == 1, rbinom(n(), 1, .3), 0L))
only_day_1 <- glm(extub_live ~ SAT + SBT + age, binomial(), first_day[first_day$vent_day == 1, ])
days_out <- quiet(fit_model("days", "logistic", "extub_live", exposures, "age", first_day, also = "ns(vent_day, df = 3)"))
same_as_full(days_out, coef(only_day_1), vcov(only_day_1))
stopifnot(days_out$not_estimable == "ns(vent_day, df = 3)")

# Every patient of a group leaves before the first event: the group is in no risk set, but it counts in the number of rows.
early <- mutate(x, vaso_bl = as.integer(seq_len(n) <= 30), time = if_else(vaso_bl == 1, 0.5, 1 + time),
                event_fg = replace(event_fg, vaso_bl == 1, "censored"))
full <- cmprsk::crr(early$time, early$event_fg, as.matrix(early[c("SAT", "SBT", "age")]), failcode = "extubated", cencode = "censored")
left_early <- quiet(fit_model("early", "finegray", "event_fg", exposures, c("age", "vaso_bl"), early, response = "Surv(time, event_fg)"))
names(full$coef) <- c("SAT", "SBT", "age")
same_as_full(left_early, full$coef, full$var)
stopifnot(left_early$not_estimable == "vaso_bl", left_early$n == n, tail(records$specs$n_rows_certain, 1) == 30)

# Imputed copies. In the first copy the only death with SAT stands alone, so SAT is infinite there. No average exists.
unit <- data.frame(hospitalization_id = 1:600, hospital_id = "H1", icu_surgical = as.integer(1:600 <= 30 & 1:600 != 12), SAT = as.integer(1:600 <= 15),
                   SBT = as.integer(1:600 %in% 11:25), death_in_hosp = as.integer((1:600 > 30 & 1:600 %% 3 == 1) | 1:600 == 12))
other_unit <- mutate(unit, icu_surgical = replace(icu_surgical, 31, 1L))
stopifnot(quiet(fit_model("second copy", "logistic", "death_in_hosp", exposures, "icu_surgical", other_unit))$status == "fitted")
one_infinite <- quiet(fit_model("one infinite", "logistic", "death_in_hosp", exposures, "icu_surgical", list(unit, other_unit)))
spec <- tail(records$specs, 1)
stopifnot(one_infinite$status == "not fitted", is.na(one_infinite$tidy$estimate), spec$n_rows_certain == 30, spec$n_copies_fitted == 1,
          spec$not_estimable == "SAT; SBT; icu_surgical")
# The same when one copy predicts the outcome perfectly, and for the infinite term of a copy that is not fitted.
perfect <- mutate(confounded, death_in_hosp = vaso_bl)
overlap <- mutate(perfect, vaso_bl = replace(vaso_bl, c(1, 21, 101, 182), c(0, 0, 1, 1)))
stopifnot(quiet(fit_model("overlap", "logistic", "death_in_hosp", exposures, "vaso_bl", overlap))$status == "fitted",
          quiet(fit_model("perfect", "logistic", "death_in_hosp", exposures, "vaso_bl", list(overlap, perfect)))$status == "not fitted")
# Estimates that only some of the copies have are not pooled.
half <- quiet(fit_model("half", "logistic", "death_in_hosp", exposures, character(0), list(large, none), hospital = FALSE))
stopifnot(all(is.na(half$tidy$estimate)), half$status == "not fitted", tail(records$specs$n_copies_fitted, 1) == 1)

# The infinite coefficient is a parameter too: 1,200 rows and 5 coefficients leave 1,195 degrees of freedom.
full <- glm(VFD_28 ~ SAT + SBT + age + CCI, quasipoisson(), flat)
stopifnot(near(two_valued$tidy$std.error[1:3], sqrt(diag(vcov(full)))[2:4], 1e-6))

# ---- Analysis 6 ----------------------------------------------------------------------------------
# The functions of the script, without running it.
script <- parse("code/ABTRISE_06_benchmarking_c.R")
for (e in script) if (is.call(e) && identical(e[[1]], quote(`<-`)) && is.call(e[[3]]) &&
                      (identical(e[[3]][[1]], quote(`function`)) || deparse1(e[[2]]) %in% c("SAT", "SBT"))) eval(e)

# A row without a hospital is no hospital: not in the raw rates, and not in the agreement, which needs three.
h <- data.frame(hospital_id = rep(c("H1", "H2", NA), each = 200), day = 1:200, SAT_eligible = 1)
h <- mutate(h, SAT_delivered_primary = as.integer(day <= rep(c(50, 100, 180), each = 200)), flowsheet_SAT = as.integer(day <= rep(c(60, 110, 30), each = 200)))
rates <- raw_rates(eligible_days(h, SAT))
stopifnot(identical(rates$hospital_id, c("H1", "H2")), rates$raw_rate == c(.25, .5),
          is.null(quiet(run_a6_ccc("SAT", "SAT_delivered_primary", "flowsheet_SAT", "SAT_eligible", h))))

# Outside the surgical unit, where nobody is delivered, a patient has both sedation and a vasopressor or neither. So nothing is known
# about the reference patient, who has only the vasopressor, whatever the order of the covariates. Neither: the observed rate.
i <- seq_len(600)
outside <- data.frame(hospitalization_id = i, hospital_id = rep(letters[1:4], 150), SAT_eligible = 1, icu_surgical = as.integer(i <= 100),
                      sedation_prior = as.integer(i > 350 | i <= 20), NEE_prior = as.integer((i > 20 & i <= 100) | i > 350),
                      SAT_delivered_primary = as.integer((i > 100 & i <= 150) | i > 400))
for (order in list(c("sedation_prior", "NEE_prior"), c("NEE_prior", "sedation_prior"))) {
  a6 <- quiet(run_a6("test", SAT, list(outside), outside, c(order, "icu_surgical")))
  stopifnot(a6$model$status == "fitted", is.na(a6$reference$ref_rate), is.na(a6$blups$risk_adj_rate), is.finite(a6$blups$blup))
  asked <- quiet(fit_model("asked", "logistic", "SAT_delivered_primary", character(0), c(order, "icu_surgical"), eligible_days(outside, SAT), hospital = FALSE,
                           per_fit = hospital_estimates(data.frame(sedation_prior = 0, NEE_prior = 0, icu_surgical = 0))))
  stopifnot(near(plogis(asked$per_fit[[1]]$reference), .2))
}

# Only benign reports of glmer() are no failure: singular fit, or gradient/eigenvalue rescale warnings when optimizers agree.
stopifnot(!length(glmer_problems(0, "boundary (singular) fit: see help('isSingular')")),
          length(glmer_problems(0, "Hessian is numerically singular: parameters are not uniquely determined")) == 1,
          length(glmer_problems(1, NULL)) == 1,
          benign_glmer_problems("Model failed to converge with max|grad| = 0.003 (tol = 0.002)"),
          benign_glmer_problems("Model is nearly unidentifiable: large eigenvalue ratio\n - Rescale variables?"),
          !benign_glmer_problems("Hessian is numerically singular: parameters are not uniquely determined"))

# Rows without a hospital are left out when there is a hospital term, and are not a hospital of their own.
unknown_hospital <- quiet(fit_model("unknown hospital", "logistic", "death_in_hosp", exposures, "age",
                                    mutate(x, hospital_id = if_else(hospital_id == "H6", NA, hospital_id))))
stopifnot(unknown_hospital$n_hospitals == 5, unknown_hospital$n == n * 5 / 6)

# The hospital term follows the rows of the model. Hospital H2 has no CCI, so one hospital is left.
left <- quiet(fit_model("one left", "logistic", "death_in_hosp", exposures, "CCI",
                        mutate(x[x$hospital_id %in% c("H1", "H2"), ], CCI = if_else(hospital_id == "H2", NA, CCI))))
stopifnot(left$status == "fitted", left$n_hospitals == 1, left$estimator == "binomial_glm")

# A model that cannot be fitted says so and does not stop the script.
nobody <- quiet(fit_model("nobody", "finegray", "event_fg", exposures, "age", mutate(x, event_fg = factor("censored", levels(event_fg))),
                          response = "Surv(time, event_fg)"))
stopifnot(all(is.na(nobody$tidy$estimate)), identical(nobody$tidy$term, exposures), nzchar(nobody$tidy$warnings[1]))

# ---- the records ----------------------------------------------------------------------------
spec <- records$specs[records$specs$model == "mortality", ]
stopifnot(spec$n_events == sum(x$death_in_hosp), spec$n_rows == n, spec$n_hospitals == 6,
          spec$covariates_dropped == "icu_other; age_twice; empty", spec$reference_levels == "sex=Female; icu_type=medical",
          spec$random_effects == "(1 | hospital_id)", spec$missing_data == "complete rows", spec$status == "fitted",
          records$specs$random_effects[records$specs$model == "fg"] == "none",
          records$specs$status[records$specs$model == "nobody"] == "not fitted")
# The type that the ICU indicators are compared with is the one that is left.
# When ICU adjustment was requested but every ICU indicator was dropped (e.g., medical-only site), icu_type is still recorded (S5).
no_medical <- data.frame(icu_type = rep(c("surgical", "general"), 50)) %>% add_icu_indicators()
medical_only <- mutate(x, icu_type = factor("medical", levels = ICU_TYPES)) %>% add_icu_indicators()
invisible(quiet(fit_model("medical_only", "logistic", "death_in_hosp", exposures, c("age", "sex", ICU_INDICATORS), medical_only)))
stopifnot(reference_levels("icu_surgical", no_medical) == "icu_type=general",
          reference_levels("icu_surgical", add_icu_indicators(data.frame(icu_type = ICU_TYPES))) == "icu_type=medical+general+neuro+cardiac+other",
          reference_levels(c("age", "sex"), medical_only, requested = c("age", "sex", ICU_INDICATORS)) == "sex=Female; icu_type=medical",
          tail(records$specs$reference_levels, 1) == "sex=Female; icu_type=medical")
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

# Copies are pooled by the name of the coefficient, never by its place.
swapped <- lapply(fits, fixed_effects)
swapped[[2]] <- list(b = rev(swapped[[2]]$b), V = swapped[[2]]$V[5:1, 5:1])
stopifnot(near(rubin(swapped)$b, rubin(lapply(fits, fixed_effects))$b), near(rubin(swapped)$V, rubin(lapply(fits, fixed_effects))$V))
# A covariate that one copy cannot estimate is left out of all of them, and the categories are the same in all.
two <- list(mutate(x, other = rnorm(n)), mutate(x, other = 2 * age))
both_copies <- quiet(fit_model("two copies", "logistic", "death_in_hosp", exposures, c("age", "other"), two))
stopifnot(both_copies$status == "fitted", both_copies$covariates == "age")
categories <- same_categories(list(data.frame(sex = c("F", "M")), data.frame(sex = c("E", "M"))), "sex")
stopifnot(identical(levels(categories[[1]]$sex), c("E", "F", "M")), identical(levels(categories[[2]]$sex), c("E", "F", "M")))
different <- quiet(fit_model("different", "logistic", "death_in_hosp", exposures, "sex",
                             list(x, x, mutate(x, sex = if_else(sex == "Male", "Unknown", sex)))))
stopifnot(all(is.finite(different$tidy$estimate)) || different$status != "fitted")

# Gaps are filled, everything else stays, and an empty column stays empty.
gaps$empty <- NA_real_
gaps$SAT[1:3] <- NA
copies <- fill_gaps(gaps, c("age", "CCI", "empty"), c("SAT", "SBT", "death_in_hosp"), 2, 1)
stopifnot(length(copies) == 2, !anyNA(copies[[1]]$CCI), all(is.na(copies[[1]]$empty)), sum(is.na(copies[[1]]$SAT)) == 3,
          identical(copies[[1]]$age, gaps$age), !identical(copies[[1]]$CCI, copies[[2]]$CCI),
          identical(copies[[1]]$CCI[!is.na(gaps$CCI)], gaps$CCI[!is.na(gaps$CCI)]))

# Nothing else varies: the gap is drawn from the observed values.
alone <- fill_gaps(data.frame(CCI = c(1, 2, 3, NA, NA), age = 60), c("CCI", "age"), character(0), 2, 1)
stopifnot(length(alone) == 2, all(alone[[1]]$CCI %in% 1:3), identical(alone[[1]]$CCI[1:3], c(1, 2, 3)))

# Multi-hospital site (25 hospitals) imputing 6-level icu_type needs MaxNWts > 1000 for nnet::multinom.
many_hosp <- data.frame(
  hospital_id = factor(rep(paste0("H", 1:25), length.out = 500)),
  icu_type = factor(sample(ICU_TYPES, 500, TRUE), levels = ICU_TYPES),
  age = rnorm(500, 60, 10), CCI = rpois(500, 2), SOFA_bl = rpois(500, 6), FiO2_bl = runif(500, 0.3, 0.8),
  PEEP_bl = sample(5:12, 500, TRUE), vaso_bl = rbinom(500, 1, 0.4), sedation_bl = rbinom(500, 1, 0.7),
  sex = factor(sample(c("Female", "Male"), 500, TRUE)),
  SAT_prop_final_primary = runif(500), SBT_prop_final_2min = runif(500),
  alive_28d = rbinom(500, 1, 0.7), VFD_28 = rpois(500, 12), ICU_LOS = 1 + rpois(500, 6),
  died_or_hospice = rbinom(500, 1, 0.3), SOFA_mean = rnorm(500, 6, 2), FiO2_mean = runif(500, 0.3, 0.8),
  PEEP_mean = runif(500, 5, 12), hazard_extubated = runif(500), hazard_competing = runif(500))
many_hosp$icu_type[1:25] <- NA
filled_many <- fill_gaps(many_hosp, "icu_type", setdiff(names(many_hosp), "icu_type"), 1, 1)
stopifnot(!anyNA(filled_many[[1]]$icu_type),
          all(c("SAT_prop_final_primary_landmark", "SBT_prop_final_2min_landmark",
                "SAT_eligible_landmark", "SBT_eligible_landmark") %in% PATIENT_PREDICTORS))

# A column with one value has nothing to impute from: it keeps its gap, and the model leaves it out.
one_value <- mutate(gaps, vaso_bl = c(NA, rep(0, n - 1)))
stopifnot(sum(is.na(fill_gaps(one_value, c("CCI", "vaso_bl"), "SAT", 2, 1)[[1]]$vaso_bl)) == 1, !length(to_fill(one_value, "vaso_bl")))

# The mean of a patient's other days leaves the day's own value out. A single charted day has no other one.
stopifnot(identical(mean_of_others(c(2, 4, NA, 9)), c(6.5, 5.5, 5, 3)), identical(mean_of_others(c(7, NA)), c(NA, 7)))
# The cumulative hazards by hand: 1 of 4 is extubated at time 1, 1 of 3 dies at 2, 1 of 2 is extubated at 3.
hazards <- add_hazards(data.frame(time_fg = c(1, 2, 3, 28, NA), event_fg = factor(c("extubated", "competing", "extubated", "censored", NA),
                                                                                 levels(x$event_fg))))
stopifnot(near(hazards$hazard_extubated[1:4], c(1/4, 1/4, 3/4, 3/4)), near(hazards$hazard_competing[1:4], c(0, 1/3, 1/3, 1/3)),
          is.na(hazards$hazard_competing[5]))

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
                      vent_start_date = as.Date("2100-01-01"), icu_day_date = as.Date("2100-01-01") + rep(1:2, each = n),
                      NEE_prior = 0, SAT_eligible = 1, SBT_eligible = 1, SAT_delivered_primary = rbinom(2 * n, 1, .5),
                      SBT_delivered_2min = 0, extub_live = 0, ended_today = 0)
day_rows$SOFA_prior[1:50] <- NA
hosp$SOFA_bl[1:50] <- NA                     # the same measurement: day 1 is the day of the intubation
day_rows$SOFA_prior[n + 1:50] <- NA
N_IMPUTATIONS <- 3
both <- quiet(impute_covariates(hosp, day_rows))
second <- both$days[[2]]
stopifnot(identical(second$SOFA_prior[1:n], both$patients[[2]]$SOFA_bl))
stopifnot(length(both$patients) == 3, length(both$days) == 3, !anyNA(both$patients[[1]]$CCI), !anyNA(second$SOFA_prior),
          identical(second$hospitalization_id, day_rows$hospitalization_id),
          identical(second$CCI, both$patients[[2]]$CCI[match(second$hospitalization_id, both$patients[[2]]$hospitalization_id)]),
          all(rowSums(both$patients[[1]][ICU_INDICATORS]) == (both$patients[[1]]$icu_type != "medical")))
stopifnot(length(quiet(impute_covariates(filter(hosp, !is.na(CCI), !is.na(icu_type), !is.na(SOFA_bl)), filter(day_rows, !is.na(SOFA_prior))))$days) == 1)

imputed <- quiet(fit_model("imputed", "logistic", "death_in_hosp", exposures, c("age", "CCI"), both$patients))
observed <- quiet(fit_model("observed", "logistic", "death_in_hosp", exposures, c("age", "CCI"), hosp))
stopifnot(imputed$n == n, observed$n == n - 200, tail(records$specs$missing_data, 2) == c("multiple imputation", "complete rows"))

# Analysis 6 has covariates but no exposure.
no_exposure <- quiet(fit_model("benchmark", "logistic", "death_in_hosp", character(0), c("age", "CCI"), x,
                               per_fit = function(fit, data, certain_effect) nrow(data)))
failed <- quiet(fit_model("benchmark", "logistic", "death_in_hosp", character(0), "age", mutate(x, death_in_hosp = 1)))
stopifnot(nrow(failed$tidy) == 1, is.na(failed$tidy$estimate), grepl("one value only", failed$tidy$warnings))
stopifnot(no_exposure$tidy$term == c("(Intercept)", "age", "CCI"), no_exposure$per_fit[[1]] == n)

# A site without any usable row still finishes the script.
nobody <- quiet(fit_model("nobody", "logistic", "death_in_hosp", exposures, c("age", "sex"), mutate(x, SAT = NA_real_)))
stopifnot(nobody$n == 0, all(is.na(nobody$tidy$estimate)), all(grepl("not fitted", nobody$tidy$warnings)))

# Adjusting a daily A3 model for eligibility recovers the true delivered-vs-eligible-not-delivered effect
# even when ineligible days have a much lower extubation probability.
elig_df <- data.frame(
  hospitalization_id = seq_len(2000), hospital_id = "H1", vent_day = sample(1:5, 2000, TRUE),
  SAT_eligible = rbinom(2000, 1, 0.5), SBT_eligible = rbinom(2000, 1, 0.5), age = rnorm(2000, 60, 10))
elig_df$SAT_delivered_primary <- ifelse(elig_df$SAT_eligible == 1, rbinom(2000, 1, 0.5), 0L)
elig_df$SBT_delivered_2min <- ifelse(elig_df$SBT_eligible == 1, rbinom(2000, 1, 0.5), 0L)
# True log-OR of delivery on eligible days is 0 (null), while eligibility itself strongly increases extubation.
elig_df$extub_live <- rbinom(2000, 1, plogis(-3 + 2.2 * elig_df$SAT_eligible + 2.2 * elig_df$SBT_eligible))
adj_elig <- quiet(fit_model("elig_adj", "logistic", "extub_live", c("SAT_delivered_primary", "SBT_delivered_2min"),
                            c("SAT_eligible", "SBT_eligible", "age"), elig_df, also = "ns(vent_day, df = 3)",
                            eligibility = c(SAT_delivered_primary = "SAT_eligible", SBT_delivered_2min = "SBT_eligible")))
unadj_elig <- quiet(fit_model("elig_unadj", "logistic", "extub_live", c("SAT_delivered_primary", "SBT_delivered_2min"),
                              "age", elig_df, also = "ns(vent_day, df = 3)"))
stopifnot(adj_elig$status == "fitted",
          identical(adj_elig$exposures, c("SAT_delivered_primary", "SBT_delivered_2min")),
          abs(adj_elig$tidy$log_estimate[adj_elig$tidy$term == "SBT_delivered_2min"]) < 0.35,
          unadj_elig$tidy$log_estimate[unadj_elig$tidy$term == "SBT_delivered_2min"] > 0.8)

# When every SBT-eligible day has an SBT (zero eligible untreated days) while ineligible days exist,
# SBT_delivered_2min must be marked unestimable (NA) rather than dropping SBT_eligible and comparing against ineligible days,
# across both discrete-time logistic and cause-specific Cox fits.
all_treated <- transform(elig_df, SBT_delivered_2min = SBT_eligible, tstart = vent_day - 1, tstop = vent_day)
elig_map <- c(SAT_delivered_primary = "SAT_eligible", SBT_delivered_2min = "SBT_eligible")
dt_all_trt <- quiet(fit_model("dt_all_trt", "logistic", "extub_live", names(elig_map),
                              c("SAT_eligible", "SBT_eligible", "age"), all_treated,
                              also = "ns(vent_day, df = 3)", eligibility = elig_map))
cox_all_trt <- quiet(fit_model("cox_all_trt", "cox", "extub_live", names(elig_map),
                               c("SAT_eligible", "SBT_eligible", "age"), all_treated,
                               response = "Surv(tstart, tstop, extub_live)", eligibility = elig_map))
stopifnot(dt_all_trt$status == "fitted",
          is.na(dt_all_trt$tidy$estimate[dt_all_trt$tidy$term == "SBT_delivered_2min"]),
          is.finite(dt_all_trt$tidy$estimate[dt_all_trt$tidy$term == "SAT_delivered_primary"]),
          "SBT_eligible" %in% dt_all_trt$covariates,
          cox_all_trt$status == "fitted",
          is.na(cox_all_trt$tidy$estimate[cox_all_trt$tidy$term == "SBT_delivered_2min"]),
          is.finite(cox_all_trt$tidy$estimate[cox_all_trt$tidy$term == "SAT_delivered_primary"]),
          "SBT_eligible" %in% cox_all_trt$covariates)

# Blanking an impossible sedation_prior value to NA gets imputed by impute_covariates() (no partial NAs left for Round 2).
sed_days <- day_rows
sed_days$sedation_prior <- sample(0:1, nrow(sed_days), TRUE)
sed_days$sedation_prior[c(1, 2, n + 3)] <- NA
sed_hosp <- hosp
sed_hosp$sedation_bl <- sample(0:1, nrow(sed_hosp), TRUE)
sed_imp <- quiet(impute_covariates(sed_hosp, sed_days))
stopifnot("sedation_prior" %in% DAY_TARGETS,
          !anyNA(sed_imp$days[[1]]$sedation_prior),
          all(sed_imp$days[[1]]$sedation_prior %in% c(0, 1)),
          identical(sed_imp$days[[1]]$sedation_prior[1:2], sed_imp$patients[[1]]$sedation_bl[1:2]))

cat("Synthetic models passed\n")
