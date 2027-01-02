# One way to fit, pool and record every regression model of the plan (Analyses 3 to 6).
#
# fit_model() takes one data set, or a list of imputed copies of it. It
#   1. chooses the covariates this site can estimate in every copy (check_copies). The outcome has no part in this,
#   2. finds what each copy can estimate (what_can_be_estimated), fits the model (fit_copy) and accepts only a fit that converged,
#   3. pools the copies with Rubin's rules (rubin),
#   4. records what was fitted. export_records() writes the records for the coordinating center.
# A model that cannot be fitted gives empty estimates and the reason. It does not stop the script.
#
# tests/test_models.R checks this file on synthetic patients.
#
# Why, with sources (PMID; docs/changes-r.md has the full list):
#   - Day-level logistic model: on one row per patient and day it gives nearly the same effect as a Cox model
#     with a time-dependent exposure (D'Agostino 1990, PMID 2281238).
#   - Fine-Gray: a patient with a competing event stays in the risk set, and a wrong model of the censoring
#     biases it (Donoghoe 2017, PMID 28376736). It cannot take a daily exposure (Austin 2019, PMID 31660633).
#   - Cox with a gamma frailty for the hospital: a wrong frailty shape changes absolute risks more than hazard
#     ratios (Gasparini 2019, PMID 31328285).
#   - Few hospitals make the hospital variance uncertain (McNeish 2016, PMID 27802068). The ICC is on the latent
#     scale, variance / (variance + pi^2 / 3) (Merlo 2006, PMID 16537344).
#   - An infinite estimate (separation) is reported as "not estimable". Software often misses it (Mansournia
#     2018, PMID 29020135), and the penalized estimate of Firth can still be biased and distort predicted rates
#     (Heinze 2002, PMID 12210625; Gosho 2021, PMID 34565762).
#   - No fixed limit of ten events per covariate: it has weak support for confounder adjustment (van Smeden
#     2016, PMID 27881078; Vittinghoff 2007, PMID 17182981). Very few events still bias (Peduzzi 1996, PMID 8970487).
#   - Ventilator-free days: death and duration are two things, so two parts (Yehya 2019, PMID 31034248). The
#     negative binomial part fits skewed survivors poorly: alternatives are open (Granholm 2023, PMID 37316785;
#     Renard Triche 2025, PMID 40537834). ICU stay is skewed and never zero (Harhay 2019, PMID 30664613).
#   - The copies are pooled with Rubin's rules, and only when every copy could be fitted (White 2011, PMID 21225900).

MIN_GROUP <- 10   # plan: a 0/1 ICU type indicator with fewer than 10 patients in the smaller group is dropped

# What each response means. The coordinating center pools only models with the same definition, family and requested covariates.
OUTCOME_DEFINITION <- c(
  extub_live    = "first extubation, not followed by death or a discharge to hospice within 48 h",
  event_fg      = "that extubation within 28 days; death, hospice, tracheostomy and leaving on the ventilator compete",
  alive_28d     = "no death and no discharge to hospice within 28 days of intubation",
  alive_28d_deaths_only = "no death within 28 days of intubation",
  VFD_28        = "complete days alive after the final liberation of at least 48 h, by day 28; 0 after death or discharge to hospice",
  VFD_28_deaths_only = "complete days alive after the final liberation of at least 48 h, by day 28; 0 after death",
  ICU_LOS       = "days in the index ICU, rounded up",
  died_or_hospice = "death in hospital, or discharge to hospice at any time",
  death_in_hosp = "death in hospital: discharged expired, or death within 24 h of discharge",
  death_flag    = "any recorded death",
  SAT_delivered_primary = "SAT_delivered_primary on an SAT-eligible day",
  SBT_delivered_2min = "SBT_delivered_2min on an SBT-eligible day",
  death_28d     = "death within 28 days of intubation, by the endpoint of the model name (code/helper/outcomes.R)"
)

# ---- the kinds of model ---------------------------------------------------------

FAMILY <- c(logistic = "binomial (logit)", nb = "negative binomial 2 (log)",
            nb_glm = "negative binomial 2 (log)", quasi_glm = "quasi-Poisson (log)",
            ztnb = "zero-truncated negative binomial 2 (log)", cox = "cause-specific Cox (Efron)",
            finegray = "Fine-Gray subdistribution hazard")

# The hospital term. Fine-Gray never has one (plan). No kind has one when the rows come from one hospital.
hospital_term <- function(kind, data) {
  if (kind == "finegray" || n_distinct(data$hospital_id, na.rm = TRUE) < 2) return(NULL)
  if (kind == "cox") "frailty(hospital_id, distribution = 'gamma')" else "(1 | hospital_id)"
}

# Without this, glmmTMB() and glmer() silently leave out a term that the others determine.
TELLS_TERMS_APART <- glmmTMBControl(rank_check = "stop")
GLMMTMB_BFGS <- glmmTMBControl(rank_check = "stop", optimizer = stats::optim, optArgs = list(method = "BFGS"))

fit_glmmtmb <- function(formula, data, family) {
  fit <- tryCatch(glmmTMB(formula, data = data, family = family, control = TELLS_TERMS_APART), error = function(e) NULL)
  if (!is.null(fit) && !did_not_converge(fit)) return(fit)
  fallback <- glmmTMB(formula, data = data, family = family, control = GLMMTMB_BFGS)
  if (!did_not_converge(fallback)) warning("glmmTMB nlminb did not converge; BFGS fallback used")
  fallback
}

fit_once <- function(kind, formula, data) {
  mixed <- grepl("| hospital_id", deparse1(formula), fixed = TRUE)
  switch(kind,
    # start: glm's own starting values ignore the offset of the rows with a certain outcome (see fit_copy).
    logistic  = if (mixed) mixed_logistic(formula, data) else glm(formula, data = data, family = binomial(), etastart = start),
    # The plan's models without hospitals: glm.nb, and quasi-Poisson where that fails (see fit_model).
    nb_glm    = MASS::glm.nb(formula, data = data, etastart = start),
    quasi_glm = glm(formula, data = data, family = quasipoisson(), etastart = start),
    nb        = fit_glmmtmb(formula, data, nbinom2(link = "log")),
    ztnb      = fit_glmmtmb(formula, data, truncated_nbinom2(link = "log")),
    cox       = coxph(formula, data = data, ties = "efron"),
    finegray  = subdistribution_hazards(formula, data))
}

# cmprsk::crr() is the function behind tidycmprsk::crr(). It is called directly because a very large coefficient
# (see "groups with a certain outcome") needs more than the 10 steps that tidycmprsk always uses.
subdistribution_hazards <- function(formula, data) {
  outcome <- model.response(model.frame(formula, data))
  cmprsk::crr(outcome[, "time"], outcome[, "status"], model.matrix(formula, data)[, -1, drop = FALSE],
              failcode = match("extubated", attr(outcome, "states")), cencode = 0, maxiter = 100)
}

# glmer() also reports a problem when its check of the gradient or eigenvalue ratio misses a strict limit at the right
# answer. Its authors (?lme4::convergence) take the agreement of optimizers as the test: then the warning is a false
# alarm. So a second optimizer fits the model again. That fit is accepted when it has no problem, or when only gradient
# or eigenvalue rescale warnings appear and both end at the same coefficients and hospital variance. Any other problem,
# such as a singular Hessian (the data do not determine the parameters), is a failed fit.
benign_glmer_problems <- function(notes) all(grepl("max\\|grad\\||large eigenvalue", notes))

mixed_logistic <- function(formula, data) {
  attempt <- function(...) suppressMessages(suppressWarnings(
    glmer(formula, data = data, family = binomial(), control = glmerControl(check.rankX = "stop.deficient", ...))))
  problems <- function(fit) glmer_problems(fit@optinfo$conv$opt, fit@optinfo$conv$lme4$messages)
  fit <- attempt(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))
  if (length(problems(fit))) {
    first <- fit
    fit <- attempt(optimizer = "nlminbwrap")
    if (!benign_glmer_problems(problems(fit))) stop("did not converge: ", problems(fit)[1])
    if (length(problems(fit))) {
      se_first <- tryCatch(sqrt(diag(as.matrix(vcov(first)))), error = function(e) NA_real_)
      moved <- abs(lme4::fixef(fit) - lme4::fixef(first)) / se_first
      spread_moved <- abs(lme4::getME(fit, "theta") - lme4::getME(first, "theta"))
      if (!isTRUE(max(moved, spread_moved) < 0.01)) stop("did not converge: two optimizers end at different estimates")
      warning("glmer reports a convergence problem, but two optimizers end at the same estimates")
    }
  }
  if (lme4::isSingular(fit)) warning("the hospital variance is estimated as zero (singular fit)")
  fit
}
# "boundary (singular) fit" means a hospital variance of zero. That is an estimate, not a failure (?lme4::isSingular).
glmer_problems <- function(code, notes) {
  notes <- unlist(notes)
  c(if (any(code != 0)) "the optimizer stopped early", notes[!grepl("boundary (singular) fit", notes, fixed = TRUE)])
}

# TRUE when the estimator itself says that it did not reach a maximum. coxph() only warns (see fit_copy).
did_not_converge <- function(fit) {
  if (inherits(fit, "glmmTMB")) return(fit$fit$convergence != 0 || !isTRUE(fit$sdr$pdHess))
  if (inherits(fit, "crr")) return(!isTRUE(fit$converged))
  if (inherits(fit, "negbin") && !is.null(fit$th.warn)) return(TRUE)     # no dispersion found; converged says TRUE
  inherits(fit, "glm") && !fit$converged
}

estimator <- function(fit) {
  if (inherits(fit, "negbin")) return("negative_binomial_glm")
  if (inherits(fit, "glm")) return(paste0(fit$family$family, "_glm"))
  c(glmerMod = "glmer", glmmTMB = "glmmTMB", crr = "crr", coxph.penal = "coxph", coxph = "coxph")[[class(fit)[1]]]
}

# Coefficients and their covariance on the log scale, without any hospital effects.
fixed_effects <- function(fit) {
  effects <- coefficients_and_covariance(fit)
  dimnames(effects$V) <- list(names(effects$b), names(effects$b))
  effects
}
coefficients_and_covariance <- function(fit) {
  if (inherits(fit, "glmerMod")) return(list(b = lme4::fixef(fit), V = as.matrix(vcov(fit))))
  if (inherits(fit, "glmmTMB"))  return(list(b = glmmTMB::fixef(fit)$cond, V = as.matrix(vcov(fit)$cond)))
  if (inherits(fit, "crr"))      return(list(b = fit$coef, V = fit$var))
  b <- coef(fit)
  fixed <- !startsWith(names(b), "gamma:")     # coxph lists the frailties of up to five hospitals here
  list(b = b[fixed], V = as.matrix(vcov(fit))[fixed, fixed, drop = FALSE])
}

# glmer() and glmmTMB() converge slowly when covariates differ much in size, such as age and FiO2. These models
# therefore use each number in units of its standard deviation, written in the formula as I(age/12),
# and in_own_units() gives the coefficients per year, per point and so on again. The model is the same.
unit_sizes <- function(covariates, data) {
  vapply(covariates[is_quantity(covariates)], function(name) {
    s <- sd(data[[name]])
    if (!is.finite(s) || s == 0) 1 else signif(s, 2)
  }, 0)
}
in_units <- function(covariates, units) {
  if_else(covariates %in% names(units), paste0("I(", covariates, "/", units[covariates], ")"), covariates)
}
in_own_units <- function(effects, units) {
  if (!length(units)) return(effects)
  position <- match(names(effects$b), in_units(names(units), units))
  size <- if_else(is.na(position), 1, units[position])
  terms <- if_else(is.na(position), names(effects$b), names(units)[position])
  list(b = setNames(effects$b / size, terms), V = structure(effects$V / outer(size, size), dimnames = list(terms, terms)))
}

# Variance of the hospital effects on the log scale. For Cox it is theta, the variance of the gamma frailty.
hospital_variance <- function(fit) {
  if (inherits(fit, "coxph.penal")) return(as.numeric(fit$history[[1]]$theta))
  if (inherits(fit, "glmerMod")) return(as.numeric(lme4::VarCorr(fit)$hospital_id[1]))
  if (inherits(fit, "glmmTMB") && length(glmmTMB::VarCorr(fit)$cond))
    return(as.numeric(glmmTMB::VarCorr(fit)$cond$hospital_id[1]))
  NA_real_
}

# ---- covariates -----------------------------------------------------------------

# Which covariates can be estimated here, and why the others cannot.
# One row per covariate: action (used, dropped), reason, and the variance inflation factor.
check_covariates <- function(covariates, exposures, data) {
  patients <- function(rows) n_distinct(data$hospitalization_id[which(rows)])
  reason <- vapply(covariates, function(name) {
    v <- data[[name]]
    if (is.null(v) || all(is.na(v))) return("not recorded at this site")
    seen <- unique(v[!is.na(v)])
    if (length(seen) < 2) return("one value only")
    if (startsWith(name, "icu_") && is.numeric(v) && all(seen %in% 0:1) && min(patients(v == 0), patients(v == 1)) < MIN_GROUP)
      return(paste("fewer than", MIN_GROUP, "patients in the smaller group"))
    ""
  }, character(1))

  # A covariate that the terms before it determine exactly.
  usable <- covariates[reason == ""]
  complete <- droplevels(data[complete.cases(data[c(exposures, usable)]), , drop = FALSE])
  if (!nrow(complete)) stop("no patient has every covariate: ", paste(usable, collapse = ", "))
  X <- model.matrix(reformulate(c(exposures, usable)), complete)
  independent <- qr(X)
  aliased <- setdiff(seq_len(ncol(X)), independent$pivot[seq_len(independent$rank)])
  term_of <- c("(Intercept)", exposures, usable)[attr(X, "assign") + 1]
  reason[intersect(term_of[aliased], usable)] <- "determined by the other terms"

  kept <- term_of %in% c(exposures, covariates[reason == ""])
  inflation <- setNames(rep(NA_real_, ncol(X)), term_of)
  if (sum(kept) > 1 && !any(aliased %in% which(kept)))
    inflation[kept] <- tryCatch(diag(solve(cor(X[, kept, drop = FALSE]))),
                                error = function(e) rep(NA_real_, sum(kept)))
  tibble::tibble(covariate = covariates, action = if_else(reason == "", "used", "dropped"), reason = unname(reason),
                 vif = vapply(covariates, function(name) suppressWarnings(max(inflation[names(inflation) == name])), 0)) %>%
    mutate(vif = if_else(is.finite(vif), round(vif, 2), NA_real_),
           flag = case_when(vif > 10 ~ "VIF above 10", vif > 5 ~ "VIF above 5", TRUE ~ ""))
}

# A covariate is used when it can be estimated in every imputed copy, so that all copies have the same model.
check_copies <- function(covariates, exposures, copies) {
  check <- function(d) check_covariates(covariates, exposures, d)
  checks <- check(copies[[1]])
  for (copy in copies[-1]) {
    other <- check(copy)
    only_here <- checks$action == "used" & other$action == "dropped"
    checks$action[only_here] <- "dropped"
    checks$reason[only_here] <- paste(other$reason[only_here], "(in an imputed copy)")
  }
  checks
}

# The rows with the event. In a count model that is any value above the lowest one, 0 or (zero-truncated) 1.
event_rows <- function(kind, y) {
  switch(kind, nb = , nb_glm = , quasi_glm = y > 0, ztnb = y > 1, as.character(y) %in% c("1", "extubated"))
}

# ---- groups with a certain outcome -------------------------------------------------
#
# When nobody in a group has the event, the coefficient of that group is infinite. The other terms still have their
# estimates: those of the full model, where the infinite coefficient is a very large number (Heinze and Schemper 2002;
# Correia, Guimaraes and Zylkin 2026). To reach them, every row stays in the model and
#   1. each row of such a group gets a fixed effect on the log scale, -100, that makes the event impossible (certain_effect),
#   2. a term is estimated only if the other rows can tell its effect from all others (identified_columns).
# The group's own coefficient, and any other that these rows cannot tell apart, is reported as not estimable. In a
# logistic model all this also holds for a group in which everybody has the event, with +100.
#
# Leaving out the covariate would remove the adjustment and can create an effect. Leaving out the rows would change
# what they still decide: the weights for censoring in Fine-Gray, the spline of the days and the dispersion (D-55).

# Far more than the other terms can add up to, also where the spline of the days extrapolates (by 50 in a test). Cox has
# no such spline, and coxph() with a frailty loses its precision from about 40.
certain_size <- function(kind) if (kind == "cox") 20 else 100

# What defines the groups: each term with two values or with categories, and the type of ICU.
groupings <- function(terms, data) {
  icu <- terms[startsWith(terms, "icu_")]
  in_groups <- function(name) !is.numeric(data[[name]]) || n_distinct(data[[name]]) <= 2
  c(Filter(in_groups, setdiff(terms, icu)), if (length(icu)) "icu_type")
}
# The group of every row in one grouping.
group_of <- function(grouping, terms, data) {
  if (grouping != "icu_type") return(as.character(data[[grouping]]))
  icu <- terms[startsWith(terms, "icu_")]
  c("the reference", icu)[1 + as.matrix(data[icu]) %*% seq_along(icu)]
}

# All groups with a certain outcome. Without the rows of one group, another one can lose its last event.
certain_groups <- function(kind, event, terms, data) {
  groups <- list()
  repeat {
    open <- certain_effect(groups, terms, data) == 0
    found <- if (!predicted_perfectly(kind, event[open])) first_certain_group(kind, event[open], terms, data[open, , drop = FALSE])
    if (is.null(found)) return(groups)
    groups <- c(groups, list(found))
  }
}
predicted_perfectly <- function(kind, event) !any(event) || (kind == "logistic" && all(event))
first_certain_group <- function(kind, event, terms, data) {
  for (grouping in groupings(terms, data)) {
    share <- tapply(event, group_of(grouping, terms, data), mean)
    certain <- share[share == 0 | (kind == "logistic" & share == 1)]
    if (length(certain))
      return(list(grouping = grouping, group = names(certain)[1], effect = certain_size(kind) * if (certain[[1]] == 0) -1 else 1))
  }
  NULL
}
describe_group <- function(group, kind) {
  paste(if (group$effect < 0) "nobody" else "everybody", "in the group", group$grouping, "=", group$group,
        if (kind %in% c("logistic", "cox", "finegray")) "has the event" else "is above the lowest value")
}

# The fixed effect of every row: 0 unless it belongs to one of the groups.
certain_effect <- function(groups, terms, data) {
  effect <- rep(0, nrow(data))
  for (group in groups) effect[which(effect == 0 & group_of(group$grouping, terms, data) == group$group)] <- group$effect
  effect
}

# The coefficients that the rows of X determine: without such a column, the others can describe less.
identified_columns <- function(X) {
  rank_of <- function(columns) qr(X[, columns, drop = FALSE])$rank
  everything <- seq_len(ncol(X))
  if (rank_of(everything) == ncol(X)) return(colnames(X))
  colnames(X)[vapply(everything, function(column) rank_of(everything[-column]) < rank_of(everything), logical(1))]
}
# The first columns that together describe all of X.
independent_columns <- function(X) {
  decomposition <- qr(X)
  colnames(X)[sort(decomposition$pivot[seq_len(decomposition$rank)])]
}

# Can these rows be described by the rows of X? If not, X says nothing about them.
described_by <- function(X, rows) {
  vapply(seq_len(nrow(rows)), function(i) !anyNA(rows[i, ]) && qr(rbind(X, rows[i, ]))$rank == qr(X)$rank, logical(1))
}

# ---- finite or infinite ------------------------------------------------------------
#
# The groups above do not show everything: a number can separate the outcome too, and its coefficient is then infinite.
# The size of the estimate does not tell. A finite one can be large, and an infinite one stops wherever the optimizer does.
#
# The data decide, before the fit. Each row pulls the coefficients to its own outcome. At a finite maximum the score is zero:
# the pulls, with positive weights, cancel out. If no positive weights can do that, what is left over is a direction in which the
# likelihood rises for ever. A coefficient is finite when the rows that this direction does not move determine it
# (Konis 2007; Correia, Guimaraes and Zylkin 2026). Hospital effects have a finite variance and do not change this.

finite_columns <- function(pulls) {
  repeat {
    pulls <- pulls[rowSums(abs(pulls)) > 0, , drop = FALSE]
    if (!nrow(pulls)) return(character(0))
    moved <- rows_out_of_balance(pulls)
    if (!any(moved)) return(identified_columns(pulls))
    pulls <- pulls[!moved, , drop = FALSE]
  }
}

# The rows that the left-over direction moves, none when the pulls can cancel out. This is nonnegative least squares
# (Lawson and Hanson 1974): give a weight to the row that reduces the rest most, solve, drop a row whose weight would be negative.
rows_out_of_balance <- function(pulls) {
  pulls <- qr.Q(qr(pulls[, independent_columns(pulls), drop = FALSE]))      # the same rows in units that do not matter
  pulls <- pulls / sqrt(rowSums(pulls^2))
  total <- colSums(pulls)                                                   # every row has at least the weight 1
  left_over <- total
  used <- integer(0)
  extra <- numeric(0)
  for (step in 1:1000) {
    movement <- drop(pulls %*% left_over)
    if (min(movement) > -1e-8) return(movement > 1e-6)
    used <- c(used, which.min(movement))
    extra <- c(extra, 0)
    repeat {
      balance <- qr(t(pulls[used, , drop = FALSE]))
      best <- qr.coef(balance, -total)
      if (all(best > 0)) break
      share <- min((extra / (extra - best))[best <= 0])                     # as far as all weights stay positive
      extra <- extra + share * (best - extra)
      used <- used[extra > 1e-12]
      extra <- extra[extra > 1e-12]
    }
    extra <- best
    left_over <- qr.resid(balance, total)
  }
  stop("cannot decide whether the estimates are finite")
}

# The pull of each row, by the kind of model. A row with the event pulls its linear predictor up and one without pulls it down.
# In a count model a value above the lowest one pulls both ways, because it has a best mean.
pulls <- function(kind, event, X, time) {
  switch(kind, logistic = ifelse(event, 1, -1) * X, cox = , finegray = hazard_pulls(event, X, time$from, time$until),
         rbind(-X, X[event, , drop = FALSE]))
}

# In a hazard model each event pulls its own row above every row at risk at that time (from < time <= until).
# It is enough to compare a row with the last event it was at risk for, and each event with the next one: the rest follows.
# That holds for patients followed from time 0 and for rows of one day each, the two forms of the plan.
hazard_pulls <- function(event, X, from, until) {
  first <- which(event)[!duplicated(until[event])]        # one event of each time
  first <- first[order(until[first])]
  last <- first[replace(findInterval(until, until[first]), until < min(until[first]), NA)]
  at_risk <- which(from < until[last])
  tied <- which(event)
  following <- first[-1]
  before <- first[-length(first)]
  chained <- from[following] < until[before]
  rbind(X[last[at_risk], , drop = FALSE] - X[at_risk, , drop = FALSE], X[tied, , drop = FALSE] - X[last[tied], , drop = FALSE],
        X[before[chained], , drop = FALSE] - X[following[chained], , drop = FALSE])
}

# The times between which each row is at risk. In Fine-Gray a patient with a competing event stays at risk.
time_at_risk <- function(kind, model, data) {
  times <- as.matrix(model.response(model.frame(reformulate("1", model$response), data)))
  data.frame(from = if (ncol(times) == 3) times[, 1] else -Inf,
             until = if_else(kind == "finegray" & data[[model$outcome]] == "competing", Inf, times[, ncol(times) - 1]))
}

# Text covariates get the same categories, and so the same reference, in every copy.
same_categories <- function(copies, covariates) {
  for (name in covariates[!vapply(copies[[1]][covariates], is.numeric, logical(1))]) {
    categories <- sort(unique(unlist(lapply(copies, function(d) as.character(d[[name]])))))
    copies <- lapply(copies, function(d) { d[[name]] <- factor(d[[name]], levels = categories); d })
  }
  copies
}

# The category every other one is compared with, for the record. Without a dropped indicator the ICU types are
# compared with medical units. A dropped type joins the reference, and at a site without medical units it is the reference.
# Record icu_type whenever ICU adjustment was requested (`requested`), including when every ICU indicator was dropped (S5).
# data holds the rows of all copies: an imputed type can be in the reference of one copy only.
reference_levels <- function(covariates, data, requested = covariates) {
  categories <- covariates[vapply(data[covariates], function(v) is.factor(v) || is.character(v), logical(1))]
  levels <- vapply(categories, function(name) levels(factor(data[[name]]))[1], character(1))
  indicators <- covariates[startsWith(covariates, "icu_")]
  if (any(startsWith(requested, "icu_"))) {
    others <- if (length(indicators)) data[rowSums(data[indicators]) == 0, , drop = FALSE] else data
    types <- if (is.null(others$icu_type)) "medical" else intersect(ICU_TYPES, as.character(others$icu_type))
    levels <- c(levels, icu_type = paste(types, collapse = "+"))
  }
  paste(names(levels), levels, sep = "=", collapse = "; ")
}

# ---- pooling --------------------------------------------------------------------

# Rubin's rules, for the coefficients in `finite`. One copy gives its own estimate and covariance back.
rubin <- function(effects, finite = names(effects[[1]]$b)) {
  m <- length(effects)
  terms <- intersect(finite, names(effects[[1]]$b))
  estimates <- do.call(rbind, lapply(effects, function(copy) copy$b[terms]))
  within <- Reduce(`+`, lapply(effects, function(copy) copy$V[terms, terms, drop = FALSE])) / m
  if (m == 1) return(list(b = estimates[1, ], V = within, df = Inf))
  between <- cov(estimates)
  extra <- (1 + 1 / m) * diag(between)
  list(b = colMeans(estimates), V = within + (1 + 1 / m) * between,
       df = (m - 1) * (1 + diag(within) / extra)^2)      # infinite where the copies agree
}

# One row per term. estimate and its limits are ratios. std.error is on the log scale for every model.
ratio_table <- function(pooled) {
  se <- sqrt(diag(pooled$V))
  margin <- qt(0.975, pooled$df) * se
  tibble::tibble(term = names(pooled$b), estimate = exp(pooled$b), std.error = se, statistic = pooled$b / se,
                 p.value = 2 * pt(-abs(pooled$b / se), pooled$df),
                 conf.low = exp(pooled$b - margin), conf.high = exp(pooled$b + margin),
                 log_estimate = pooled$b)
}

no_estimates <- function(terms) {
  tibble::tibble(term = terms, estimate = NA_real_, std.error = NA_real_, statistic = NA_real_, p.value = NA_real_,
                 conf.low = NA_real_, conf.high = NA_real_, log_estimate = NA_real_)
}

# ---- the fit of one copy ----------------------------------------------------------

# Why these outcome values cannot be modelled, or "".
outcome_problem <- function(kind, y) {
  if (!length(y)) return("no rows")
  if (kind %in% c("cox", "finegray")) return(if (any(event_rows(kind, y))) "" else "no event")
  if (length(unique(y)) < 2) return("the outcome has one value only")
  ""
}

# The coefficients of a fit that reached a maximum. Any other fit is an error.
accepted_effects <- function(fit) {
  if (did_not_converge(fit)) stop("did not converge")
  effects <- fixed_effects(fit)
  if (!all(is.finite(effects$b))) stop("a coefficient cannot be estimated")
  if (!isTRUE(all(diag(effects$V) > 0 & is.finite(diag(effects$V))))) stop("no standard errors")
  effects
}

# The design: one column per coefficient, and the term of each column. of_rows() gives the design of any other rows.
design_of <- function(names, data) {
  frame <- model.frame(reformulate(if (length(names)) names else "1"), data)
  X <- model.matrix(terms(frame), frame)
  list(X = X, term_of = setNames(c("(Intercept)", names)[attr(X, "assign") + 1], colnames(X)), of_rows = function(rows)
    model.matrix(terms(frame), model.frame(terms(frame), rows, na.action = na.pass, xlev = .getXlevels(terms(frame), frame))))
}

# What one copy can estimate, before the fit. `model` holds what all copies share (see fit_model).
#   data            the rows, with their fixed effect in the column certain and the starting values in start
#   terms           the terms to fit. One that adds nothing to the ones before it is left out
#   finite          the columns of the design whose coefficients have a finite estimate
#   unknown         the reason for each term that has none, named by the term
#   n_certain, df   the rows with a certain outcome, and the degrees of freedom left by all coefficients, infinite ones too
#   certain_effect  the fixed effect of any rows, NA for a row that this copy says nothing about
what_can_be_estimated <- function(kind, model, data) {
  adjusted <- c(model$exposures, model$covariates)
  event <- event_rows(kind, data[[model$outcome]])
  groups <- certain_groups(kind, event, adjusted, data)
  data$certain <- certain_effect(groups, adjusted, data)
  data$start <- data$certain + if (kind %in% c("nb_glm", "quasi_glm")) log(mean(data[[model$outcome]])) else 0

  open <- data$certain == 0
  design <- design_of(c(adjusted, model$also), data)
  X <- design$X[open, , drop = FALSE]
  time <- if (kind %in% c("cox", "finegray")) time_at_risk(kind, model, data)
  perfect <- predicted_perfectly(kind, event[open])
  finite <- if (perfect) character(0) else finite_columns(pulls(kind, event[open], X, time[open, ]))
  not_identified <- if (perfect) PERFECT
                    else if (length(groups)) paste0(paste(vapply(groups, describe_group, "", kind), collapse = "; "), ": no finite estimate")
                    else "the terms cannot be told apart"
  unknown <- unknown_terms(design$term_of, identified_columns(X), finite, not_identified)
  if (!is.null(time)) unknown <- unknown[names(unknown) != "(Intercept)"]             # a hazard model has none

  list(data = data, terms = setdiff(design$term_of[independent_columns(X)], "(Intercept)"), finite = finite, unknown = unknown,
       n_certain = sum(!open), df = nrow(data) - qr(design$X)$rank,
       certain_ever_at_risk = is.null(time) || perfect || any(time$until[!open] >= min(time$until[event])),
       certain_effect = function(rows) {
         effect <- certain_effect(groups, adjusted, rows)
         if_else(effect == 0 & !described_by(X, design$of_rows(rows)), NA, effect)
       })
}

PERFECT    <- "the covariates predict the outcome perfectly"
SEPARATION <- "the data pull it one way only (separation)"

# A term is unknown when no column of it has a finite coefficient, or when the coefficient of any column is infinite.
unknown_terms <- function(term_of, identified, finite, not_identified) {
  infinite <- term_of[setdiff(identified, finite)]
  unknown <- setdiff(term_of, setdiff(term_of[finite], infinite))
  setNames(if_else(unknown %in% infinite & not_identified != PERFECT, SEPARATION, not_identified), unknown)
}

# Why a copy with these unknown terms is not fitted, or "". An infinite effect of
# the days, and of the intercept with it, is no reason: the other terms keep their estimates.
copy_problem <- function(model, unknown) {
  if (PERFECT %in% unknown) return(PERFECT)
  if (length(model$exposures) && all(model$exposures %in% names(unknown)))
    return(paste0("no exposure can be estimated, ", unknown[[model$exposures[1]]]))
  separated <- setdiff(names(unknown)[unknown == SEPARATION], c("(Intercept)", model$also))
  if (length(separated)) paste("no finite estimate of", paste(separated, collapse = ", "), "(separation)") else ""
}

# The right side of the formula. crr() has no offset, so it estimates the size of the fixed effect. It cannot do so when all
# these rows leave before the first event. They are in no risk set then, and need no effect.
right_side <- function(kind, model, copy) {
  fixed <- if (kind != "finegray") "offset(certain)" else if (copy$certain_ever_at_risk) "certain"
  c(in_units(copy$terms, model$units), if (copy$n_certain) fixed, model$cluster)
}

# Everything the pooling needs from one copy, and its warnings. effects is missing when the fit failed.
fit_copy <- function(kind, model, data) {
  messages <- character(0)
  copy <- NULL
  result <- tryCatch(
    withCallingHandlers({
      copy <- what_can_be_estimated(kind, model, data)
      messages <- vapply(unique(copy$unknown), function(reason)
        paste0(paste(names(copy$unknown)[copy$unknown == reason], collapse = ", "), " not estimable, ", reason), "")
      problem <- copy_problem(model, copy$unknown)
      if (problem != "") stop(problem)

      terms <- right_side(kind, model, copy)
      fit <- fit_once(kind, reformulate(if (length(terms)) terms else "1", model$response), copy$data)
      if (kind == "quasi_glm") fit$df.residual <- copy$df        # the dispersion of the full model
      list(effects = in_own_units(accepted_effects(fit), model$units),
           hospital_variance = hospital_variance(fit), estimator = estimator(fit),
           per_fit = if (!is.null(model$per_fit)) model$per_fit(fit, copy$data, copy$certain_effect))
    }, warning = function(w) {
      # coxph() only warns when it has no answer.
      if (grepl("Ran out of iterations|may be infinite", conditionMessage(w))) stop("did not converge: ", conditionMessage(w))
      messages <<- c(messages, conditionMessage(w))
      invokeRestart("muffleWarning")
    }),
    error = function(e) { messages <<- c(messages, paste("not fitted:", conditionMessage(e))); NULL })
  c(result, copy[c("finite", "unknown", "n_certain")], list(messages = unname(messages)))
}

# The copies are independent, so they run at the same time. How many at once follows from the machine:
#   - its physical cores, less one for the system. A second thread on the same core adds little to a model fit;
#   - its memory: each process fits its own copy, and 2 GB for each is a judgment, not a measurement.
# The environment variable ABTRISE_CORES overrides both. Windows cannot fork: one after the other there.
GB_PER_PROCESS <- 2

# Memory of the machine in GB, or NA when the system does not say.
memory_gb <- function() {
  bytes <- tryCatch(switch(Sys.info()[["sysname"]],
    Linux  = 1024 * as.numeric(gsub("\\D", "", grep("^MemTotal", readLines("/proc/meminfo"), value = TRUE))),
    Darwin = as.numeric(system2("sysctl", c("-n", "hw.memsize"), stdout = TRUE)),
    NA_real_), error = function(e) NA_real_)
  bytes / 1024^3
}

cores_for <- function(cores, gb) {
  limits <- c(cores - 1, floor(gb / GB_PER_PROCESS))
  if (all(is.na(limits))) 1 else max(1, min(limits, na.rm = TRUE))
}

cores_to_use <- function(asked = Sys.getenv("ABTRISE_CORES"), windows = .Platform$OS.type == "windows") {
  if (windows) return(1)
  asked <- suppressWarnings(as.integer(asked))
  if (!is.na(asked)) return(max(1, asked))
  physical <- parallel::detectCores(logical = FALSE)
  cores_for(if (is.na(physical)) parallel::detectCores() else physical, memory_gb())
}
N_CORES <- cores_to_use()
in_parallel <- function(copies, one) {
  results <- parallel::mclapply(copies, one, mc.cores = min(N_CORES, length(copies)))
  lapply(results, function(r) if (is.list(r)) r else list(messages = "not fitted: the process of this copy ended early"))
}

# ---- one model ------------------------------------------------------------------

# name       label of the model in every shared file
# response   left side of the formula; outcome is the column whose definition is recorded
# data       a data set, or a list of imputed copies. Rows with a gap in the formula are left out,
#            so the observed data give the complete-case model and imputed copies the main one.
# also       terms that are neither exposure nor covariate (the baseline hazard)
# per_fit    optional function(fit, data, certain_effect): what the script needs from each fit. certain_effect(rows)
#            gives the fixed effect of any rows, which a prediction for them needs in the column `certain`. It is NA when the
#            data say nothing about such a row
fit_model <- function(name, kind, outcome, exposures, covariates, data, response = outcome, also = NULL,
                      hospital = TRUE, per_fit = NULL, eligibility = NULL) {
  started <- Sys.time()
  copies <- if (is.data.frame(data)) list(data) else data
  complete <- function(copies, terms) {
    columns <- unique(unlist(lapply(terms, function(term) all.vars(str2lang(term)))))
    lapply(copies, function(d) d[complete.cases(d[columns]), , drop = FALSE])
  }
  needed <- c(response, exposures, also)
  copies <- complete(copies, needed)
  messages <- character(0)

  # A row without a hospital has no place in a model with a hospital term.
  if (hospital && !is.null(hospital_term(kind, copies[[1]])) && anyNA(copies[[1]]$hospital_id)) {
    messages <- paste(sum(is.na(copies[[1]]$hospital_id)), "rows without a hospital are left out")
    copies <- complete(copies, "hospital_id")
  }

  # An exposure that never varies (no SBT at this site) has no effect to estimate. The other one still has.
  # When an exposure has a paired eligibility indicator, require both eligible treated and eligible untreated days;
  # otherwise the rank check would drop eligibility and compare treated days against ineligible days.
  missing_contrast <- function(d, exps) {
    if (!length(eligibility)) return(character(0))
    Filter(function(exp_name) {
      elig_col <- eligibility[[exp_name]]
      if (is.na(elig_col) || !elig_col %in% names(d)) return(FALSE)
      elig <- d[[elig_col]] == 1
      trt  <- d[[exp_name]]
      !any(elig & trt == 0, na.rm = TRUE) || !any(elig & trt == 1, na.rm = TRUE)
    }, intersect(names(eligibility), exps))
  }
  constant <- exposures[vapply(copies[[1]][exposures], function(v) length(unique(v)) < 2, logical(1))]
  varying  <- setdiff(exposures, constant)
  if (length(constant)) messages <- c(messages, paste(constant, "has one value only and is left out"))
  no_contrast <- missing_contrast(copies[[1]], varying)
  if (length(no_contrast)) {
    varying <- setdiff(varying, no_contrast)
    messages <- c(messages, paste(no_contrast, "has no eligible untreated days and is not estimable"))
  }
  problem  <- outcome_problem(kind, copies[[1]][[outcome]])
  if (problem == "" && length(exposures) && !length(varying)) problem <- "no exposure varies"

  run_checks <- function(exps) {
    tryCatch(check_copies(covariates, exps, copies), error = function(e) {
      if (problem == "") problem <<- conditionMessage(e)
      tibble::tibble(covariate = covariates, action = "dropped", reason = conditionMessage(e), vif = NA_real_, flag = "")
    })
  }
  checks <- run_checks(varying)
  used <- checks$covariate[checks$action == "used"]

  # The rows of the model are now known. The hospital term and the units depend on them.
  copies <- same_categories(complete(copies, c(needed, used)), used)
  dropped_contrast <- missing_contrast(copies[[1]], varying)
  if (length(dropped_contrast)) {
    varying <- setdiff(varying, dropped_contrast)
    messages <- c(messages, paste(dropped_contrast, "has no eligible untreated days and is not estimable"))
    if (problem == "" && length(exposures) && !length(varying)) problem <- "no exposure varies"
    checks <- run_checks(varying)
    used <- checks$covariate[checks$action == "used"]
    copies <- same_categories(complete(copies, c(needed, used)), used)
  }
  if (problem == "") problem <- outcome_problem(kind, copies[[1]][[outcome]])
  cluster <- if (hospital) hospital_term(kind, copies[[1]])
  scale_units <- (kind == "logistic" && !is.null(cluster)) || kind %in% c("nb", "ztnb")
  model <- list(outcome = outcome, response = response, exposures = varying, covariates = used, also = also, cluster = cluster,
                units = if (scale_units) unit_sizes(used, copies[[1]]) else numeric(0), per_fit = per_fit)

  if (problem != "") messages <- c(messages, paste("not fitted:", problem))
  fit_all <- function(kind) if (problem == "") in_parallel(copies, function(d) fit_copy(kind, model, d)) else list()
  fits <- fit_all(kind)
  # The plan's fallback for glm.nb. All copies change together, so that one kind of estimate is pooled.
  n_failed <- sum(vapply(fits, function(fit) is.null(fit$effects), logical(1)))
  if (kind == "nb_glm" && n_failed) {
    why <- unique(unlist(lapply(fits, `[[`, "messages")))   # what glm.nb said, which the new fits would replace
    messages <- c(messages, paste0("glm.nb failed on ", n_failed, " of ", length(copies), " copies, quasi-Poisson used",
                                   if (length(why)) paste0(" (glm.nb: ", paste(why, collapse = "; "), ")")))
    kind <- "quasi_glm"
    fits <- fit_all(kind)
  }
  messages <- c(messages, unlist(lapply(fits, `[[`, "messages")))

  # An estimate that is infinite in one copy has no average, so it is unknown, also when that copy was not fitted.
  checked <- Filter(function(fit) !is.null(fit$finite), fits)
  finite <- Reduce(intersect, lapply(checked, `[[`, "finite"))
  unknown <- c(character(0), unlist(lapply(checked, `[[`, "unknown")))
  unknown <- unknown[!duplicated(names(unknown))]
  n_certain <- max(0, unlist(lapply(checked, `[[`, "n_certain")))
  fits <- Filter(function(fit) !is.null(fit$effects), fits)
  n_fitted <- length(fits)
  # Rubin's rules need every copy. The copies that could be fitted are a selection, and their average can be biased.
  if (n_fitted && n_fitted < length(copies)) {
    messages <- c(messages, paste("not fitted: only", n_fitted, "of", length(copies), "copies have an estimate"))
    fits <- list()
  }
  status <- if (length(fits)) "fitted" else "not fitted"

  # The covariates among the unknown terms were used: the adjustment is complete.
  checks <- mutate(checks, reason = if_else(covariate %in% names(unknown), unname(unknown[covariate]), reason))

  pooled <- if (length(fits)) rubin(lapply(fits, `[[`, "effects"), finite)
  estimated <- intersect(exposures, names(pooled$b))
  tidy <- if (length(fits)) bind_rows(ratio_table(pooled), no_estimates(union(setdiff(exposures, estimated), names(unknown))))
          else no_estimates(if (length(exposures)) exposures else "(Intercept)")
  if (length(messages)) {
    counts <- table(str_remove(messages, "\n(.|\n)*"))    # one line each
    messages <- paste0(names(counts), " (", counts, "x)")
  }
  d <- copies[[1]]
  result <- list(name = name, kind = kind, exposures = exposures, tidy = mutate(tidy, warnings = paste(messages, collapse = "; ")),
                 covariates = used, not_estimable = names(unknown), data = d, n = nrow(d),
                 n_hospitals = n_distinct(d$hospital_id, na.rm = TRUE),
                 hospital_variance = if (length(fits)) mean(vapply(fits, `[[`, 0, "hospital_variance")) else NA_real_,
                 estimator = if (length(fits)) paste(unique(vapply(fits, `[[`, "", "estimator")), collapse = " and ") else NA_character_,
                 per_fit = lapply(fits, `[[`, "per_fit"), warnings = messages, status = status)

  events <- d[[outcome]]
  record_model(
    spec = tibble::tibble(
      spec_version = SPEC_VERSION, model = name, outcome = outcome,
      outcome_definition = unname(OUTCOME_DEFINITION[outcome]),
      exposures = paste(exposures, collapse = "; "), exposures_estimated = paste(estimated, collapse = "; "),
      covariates_requested = paste(covariates, collapse = "; "), covariates_used = paste(used, collapse = "; "),
      covariates_dropped = paste(setdiff(covariates, used), collapse = "; "),
      not_estimable = paste(names(unknown), collapse = "; "),
      reference_levels = reference_levels(used, bind_rows(lapply(copies, select, any_of(c(used, "icu_type")))), requested = covariates), family = unname(FAMILY[kind]), estimator = result$estimator,
      random_effects = if (is.null(cluster)) "none" else cluster, se_method = "model-based",
      missing_data = if (length(copies) > 1) "multiple imputation" else "complete rows", n_copies = length(copies),
      n_copies_fitted = n_fitted, n_rows = nrow(d),
      n_rows_certain = n_certain, n_hospitalizations = n_distinct(d$hospitalization_id),
      n_events = if (is.factor(events)) sum(events == "extubated") else if (all(events %in% 0:1)) sum(events) else NA_real_,
      n_hospitals = result$n_hospitals, status = status),
    checks = mutate(checks, model = name, .before = 1),
    covariance = if (length(fits)) covariance_table(name, pooled$V, names(pooled$b)))
  report_model(result, started)
  result
}

# Intraclass correlation of a mixed logistic model: the share of the hospitals in the latent variance.
hospital_icc <- function(model) if (model$kind == "logistic") model$hospital_variance / (model$hospital_variance + pi^2 / 3) else NA_real_

report_model <- function(model, started) {
  cat("\n--", model$name, "|", model$status, "| rows:", model$n, "| seconds:", round(as.numeric(difftime(Sys.time(), started, units = "secs"))),
      "| covariates:", paste(model$covariates, collapse = ", "), "\n")
  if (length(model$warnings)) cat("   Warnings:", paste(model$warnings, collapse = "; "), "\n")
  exps <- model$exposures
  exposures <- filter(model$tidy, term %in% exps)
  if (nrow(exposures)) print(as.data.frame(select(exposures, term, estimate, conf.low, conf.high, p.value)), row.names = FALSE)
}

# ---- records for the coordinating center ------------------------------------------

records <- new.env()
clear_records <- function() for (part in c("specs", "checks", "covariances")) records[[part]] <- NULL
clear_records()

record_model <- function(spec, checks, covariance) {
  records$specs <- bind_rows(records$specs, spec)
  records$checks <- bind_rows(records$checks, checks)
  records$covariances <- bind_rows(records$covariances, covariance)
}

# Log scale, one row per pair of terms.
covariance_table <- function(name, V, terms) {
  tibble::tibble(model = name, term_1 = rep(terms, times = length(terms)), term_2 = rep(terms, each = length(terms)),
                 covariance = as.vector(V))
}

export_records <- function(analysis) {
  export_csv(records$specs,       "diagnostics", paste0("model_specs_", analysis, ".csv"))
  export_csv(records$checks,      "diagnostics", paste0("covariate_checks_", analysis, ".csv"))
  export_csv(records$covariances, "diagnostics", paste0("model_vcov_", analysis, ".csv"))
}
