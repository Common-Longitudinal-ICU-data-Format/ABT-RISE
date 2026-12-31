# One way to fit, pool and record every regression model of the plan (Analyses 3 to 6).
#
# fit_model() takes one data set, or a list of imputed copies of it. It
#   1. chooses the covariates this site can estimate in every copy (check_copies). The outcome has no part in this,
#   2. fits the model on each copy (fit_copy) and accepts only a fit that converged to finite estimates,
#   3. pools the copies with Rubin's rules (rubin),
#   4. records what was fitted. export_records() writes the records for the coordinating center.
# A model that cannot be fitted gives empty estimates and the reason. It does not stop the script.
#
# tests/test_models.R checks this file on synthetic patients.

MIN_GROUP <- 10   # plan: a 0/1 covariate with fewer than 10 patients in the smaller group is dropped

# What each response means. The coordinating center pools only models with the same definition.
OUTCOME_DEFINITION <- c(
  extub_live    = "live extubation: no death before it or within 12 h after it",
  event_fg      = "live extubation within 28 days; death within 28 days competes",
  alive_28d     = "no death within 28 days of intubation",
  VFD_28        = "complete days alive after the final liberation of at least 48 h, by day 28",
  ICU_LOS       = "days in the index ICU, rounded up",
  death_in_hosp = "death in hospital: discharged expired, or death within 24 h of discharge",
  death_flag    = "any recorded death",
  SAT_delivered_primary = "SAT_delivered_primary on an SAT-eligible day",
  SBT_delivered_2min = "SBT_delivered_2min on an SBT-eligible day"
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

fit_once <- function(kind, formula, data) {
  mixed <- grepl("| hospital_id", deparse1(formula), fixed = TRUE)
  switch(kind,
    # start: glm's own starting values ignore the offset of the rows with a certain outcome (see fit_copy).
    logistic  = if (mixed) mixed_logistic(formula, data) else glm(formula, data = data, family = binomial(), etastart = start),
    # The plan's models without hospitals: glm.nb, and quasi-Poisson where that fails (see fit_model).
    nb_glm    = MASS::glm.nb(formula, data = data, etastart = start),
    quasi_glm = glm(formula, data = data, family = quasipoisson(), etastart = start),
    nb        = glmmTMB(formula, data = data, family = nbinom2(link = "log"), control = TELLS_TERMS_APART),
    ztnb      = glmmTMB(formula, data = data, family = truncated_nbinom2(link = "log"), control = TELLS_TERMS_APART),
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

# glmer() also reports a problem when its check of the gradient misses a strict limit at the right answer. Its authors
# (?lme4::convergence) take the agreement of optimizers as the test: then the warning is a false alarm. So a second
# optimizer fits the model again. That fit is accepted when it has no problem, or when only the gradient is reported
# and both end at the same coefficients and the same hospital variance. Any other problem, such as a singular Hessian
# (the data do not determine the parameters), is a failed fit.
mixed_logistic <- function(formula, data) {
  attempt <- function(...) suppressMessages(suppressWarnings(
    glmer(formula, data = data, family = binomial(), control = glmerControl(check.rankX = "stop.deficient", ...))))
  problems <- function(fit) glmer_problems(fit@optinfo$conv$opt, fit@optinfo$conv$lme4$messages)
  fit <- attempt(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5))
  if (length(problems(fit))) {
    first <- fit
    fit <- attempt(optimizer = "nlminbwrap")
    if (!all(grepl("max|grad|", problems(fit), fixed = TRUE))) stop("did not converge: ", problems(fit)[1])
    if (length(problems(fit))) {
      moved <- abs(lme4::fixef(fit) - lme4::fixef(first)) / sqrt(diag(as.matrix(vcov(first))))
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

# glmer() converges slowly when covariates differ much in size, such as age and FiO2. The mixed logistic
# model therefore uses each number in units of its standard deviation, written in the formula as I(age/12),
# and in_own_units() gives the coefficients per year, per point and so on again. The model is the same.
unit_sizes <- function(covariates, data) {
  vapply(covariates[is_quantity(covariates)], function(name) signif(sd(data[[name]]), 2), 0)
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
    if (is.numeric(v) && !is_quantity(name) && all(seen %in% 0:1) && min(patients(v == 0), patients(v == 1)) < MIN_GROUP)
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
    inflation[kept] <- diag(solve(cor(X[, kept, drop = FALSE])))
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
    if (!any(event[open]) || (kind == "logistic" && all(event[open]))) stop("the covariates predict the outcome perfectly")
    found <- first_certain_group(kind, event[open], terms, data[open, , drop = FALSE])
    if (is.null(found)) return(groups)
    groups <- c(groups, list(found))
  }
}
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
# data holds the rows of all copies: an imputed type can be in the reference of one copy only.
reference_levels <- function(covariates, data) {
  categories <- covariates[vapply(data[covariates], function(v) is.factor(v) || is.character(v), logical(1))]
  levels <- vapply(categories, function(name) levels(factor(data[[name]]))[1], character(1))
  indicators <- covariates[startsWith(covariates, "icu_")]
  if (length(indicators)) {
    others <- data[rowSums(data[indicators]) == 0, , drop = FALSE]
    types <- if (is.null(others$icu_type)) "medical" else intersect(ICU_TYPES, as.character(others$icu_type))
    levels <- c(levels, icu_type = paste(types, collapse = "+"))
  }
  paste(names(levels), levels, sep = "=", collapse = "; ")
}

# ---- pooling --------------------------------------------------------------------

# Rubin's rules, for the terms that every copy could estimate: one that is infinite in some copy has no average.
# One copy gives its own estimate and covariance back.
rubin <- function(effects) {
  m <- length(effects)
  terms <- Reduce(intersect, lapply(effects, function(copy) names(copy$b)))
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

# The check after the fit, for what the groups above do not show, such as a number that separates the outcome. Its
# coefficient grows until the optimizer stops. The limit: over the range of the term, a factor of e^10 (22,000).
# The standard error is no test: it is also large when two exposures nearly agree, and small in a quasi-Poisson model.
LARGEST_EFFECT <- 10
infinite_columns <- function(b, X) {
  shared <- intersect(names(b), colnames(X))
  range_of <- apply(X[, shared, drop = FALSE], 2, function(v) diff(range(v)))
  shared[abs(b[shared]) * range_of > LARGEST_EFFECT]
}

# The coefficients of a fit that reached a maximum. Any other fit is an error.
accepted_effects <- function(fit) {
  if (did_not_converge(fit)) stop("did not converge")
  effects <- fixed_effects(fit)
  if (!all(is.finite(effects$b))) stop("a coefficient cannot be estimated")
  if (!isTRUE(all(diag(effects$V) > 0 & is.finite(diag(effects$V))))) stop("no standard errors")
  effects
}

# What one copy can estimate, before the fit. `model` holds what all copies share (see fit_model).
#   data        the rows, with their fixed effect in the column certain and the starting values in start
#   X           the design of the rows without a certain outcome, and term_of, the term of each of its columns
#   identified  the columns whose coefficients these rows determine
#   unknown     the reason for each term that has no such coefficient, named by the term
what_can_be_estimated <- function(kind, model, data) {
  adjusted <- c(model$exposures, model$covariates)
  groups <- certain_groups(kind, event_rows(kind, data[[model$outcome]]), adjusted, data)
  data$certain <- certain_effect(groups, adjusted, data)
  data$start <- data$certain + if (kind %in% c("nb_glm", "quasi_glm")) log(mean(data[[model$outcome]])) else 0

  terms <- c(adjusted, model$also)
  X <- model.matrix(reformulate(if (length(terms)) terms else "1"), data)
  term_of <- setNames(c("(Intercept)", terms)[attr(X, "assign") + 1], colnames(X))
  X <- X[data$certain == 0, , drop = FALSE]
  identified <- identified_columns(X)

  unknown <- setdiff(term_of, term_of[identified])
  if (kind %in% c("cox", "finegray")) unknown <- setdiff(unknown, "(Intercept)")      # these models have none
  reason <- if (length(groups)) paste0(paste(vapply(groups, describe_group, "", kind), collapse = "; "), ": no finite estimate")
            else "the terms cannot be told apart"
  list(data = data, X = X, term_of = term_of, identified = identified, unknown = setNames(rep(reason, length(unknown)), unknown),
       certain_effect = function(rows) certain_effect(groups, adjusted, rows))
}

# The right side of the formula. A term that adds nothing to the ones before it is left out.
right_side <- function(kind, model, copy) {
  terms <- setdiff(copy$term_of[independent_columns(copy$X)], "(Intercept)")
  fixed <- if (any(copy$data$certain != 0)) if (kind == "finegray") "certain" else "offset(certain)"   # crr() has no offset
  c(in_units(terms, model$units), fixed, model$cluster)
}

# Everything the pooling needs from one copy, and its warnings. effects is NULL when the fit failed.
fit_copy <- function(kind, model, data) {
  messages <- character(0)
  tryCatch(
    withCallingHandlers({
      copy <- what_can_be_estimated(kind, model, data)
      unknown <- copy$unknown
      if (length(unknown)) messages <- paste0(paste(names(unknown), collapse = ", "), " not estimable, ", unknown[[1]])
      if (length(model$exposures) && all(model$exposures %in% names(unknown))) stop("no exposure can be estimated, ", unknown[[1]])

      terms <- right_side(kind, model, copy)
      fit <- fit_once(kind, reformulate(if (length(terms)) terms else "1", model$response), copy$data)
      effects <- in_own_units(accepted_effects(fit), model$units)
      kept <- intersect(names(effects$b), copy$identified)
      separated <- infinite_columns(effects$b[kept], copy$X[, !copy$term_of %in% model$also, drop = FALSE])
      if (length(separated)) stop("no finite estimate of ", paste(separated, collapse = ", "), " (separation)")
      list(effects = list(b = effects$b[kept], V = effects$V[kept, kept, drop = FALSE]),
           unknown = unknown, n_certain = sum(copy$data$certain != 0),
           hospital_variance = hospital_variance(fit), estimator = estimator(fit),
           per_fit = if (!is.null(model$per_fit)) model$per_fit(fit, copy$data, copy$certain_effect), messages = messages)
    }, warning = function(w) {
      # coxph() only warns when it has no answer.
      if (grepl("Ran out of iterations|may be infinite", conditionMessage(w))) stop("did not converge: ", conditionMessage(w))
      messages <<- c(messages, conditionMessage(w))
      invokeRestart("muffleWarning")
    }),
    error = function(e) list(messages = c(messages, paste("not fitted:", conditionMessage(e)))))
}

# The copies are independent, so they run at the same time. Windows cannot fork: one after the other there.
N_CORES <- if (.Platform$OS.type == "windows") 1 else min(8, max(1, parallel::detectCores() - 1, na.rm = TRUE))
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
#            gives the fixed effect of any rows, which a prediction for them needs in the column `certain`
fit_model <- function(name, kind, outcome, exposures, covariates, data, response = outcome, also = NULL,
                      hospital = TRUE, per_fit = NULL) {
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
  constant <- exposures[vapply(copies[[1]][exposures], function(v) length(unique(v)) < 2, logical(1))]
  varying  <- setdiff(exposures, constant)
  if (length(constant)) messages <- c(messages, paste(constant, "has one value only and is left out"))
  problem  <- outcome_problem(kind, copies[[1]][[outcome]])
  if (problem == "" && length(exposures) && !length(varying)) problem <- "no exposure varies"

  checks <- tryCatch(check_copies(covariates, varying, copies), error = function(e) {
    if (problem == "") problem <<- conditionMessage(e)
    tibble::tibble(covariate = covariates, action = "dropped", reason = conditionMessage(e), vif = NA_real_, flag = "")
  })
  used <- checks$covariate[checks$action == "used"]

  # The rows of the model are now known. The hospital term and the units depend on them.
  copies <- same_categories(complete(copies, c(needed, used)), used)
  if (problem == "") problem <- outcome_problem(kind, copies[[1]][[outcome]])
  cluster <- if (hospital) hospital_term(kind, copies[[1]])
  model <- list(outcome = outcome, response = response, exposures = varying, covariates = used, also = also, cluster = cluster,
                units = if (kind == "logistic" && !is.null(cluster)) unit_sizes(used, copies[[1]]) else numeric(0), per_fit = per_fit)

  if (problem != "") messages <- c(messages, paste("not fitted:", problem))
  fit_all <- function(kind) if (problem == "") in_parallel(copies, function(d) fit_copy(kind, model, d)) else list()
  fits <- fit_all(kind)
  # The plan's fallback for glm.nb. All copies change together, so that one kind of estimate is pooled.
  n_failed <- sum(vapply(fits, function(fit) is.null(fit$effects), logical(1)))
  if (kind == "nb_glm" && n_failed) {
    messages <- c(messages, paste("glm.nb failed on", n_failed, "of", length(copies), "copies, quasi-Poisson used"))
    kind <- "quasi_glm"
    fits <- fit_all(kind)
  }
  messages <- c(messages, unlist(lapply(fits, `[[`, "messages")))
  fits <- Filter(function(fit) !is.null(fit$effects), fits)
  status <- if (!length(fits)) "not fitted" else if (length(fits) < length(copies)) "fitted on some copies" else "fitted"

  # Terms that some copy could not estimate. The covariates among them were used: the adjustment is complete.
  unknown <- c(character(0), unlist(lapply(fits, `[[`, "unknown")))
  unknown <- unknown[!duplicated(names(unknown))]
  checks <- mutate(checks, reason = if_else(covariate %in% names(unknown), unname(unknown[covariate]), reason))

  pooled <- if (length(fits)) rubin(lapply(fits, `[[`, "effects"))
  estimated <- intersect(exposures, names(pooled$b))
  tidy <- if (length(fits)) bind_rows(ratio_table(pooled), no_estimates(union(setdiff(exposures, estimated), names(unknown))))
          else no_estimates(if (length(exposures)) exposures else "(Intercept)")
  if (length(messages)) {
    counts <- table(str_remove(messages, "\n(.|\n)*"))    # one line each
    messages <- paste0(names(counts), " (", counts, "x)")
  }
  d <- copies[[1]]
  result <- list(name = name, kind = kind, tidy = mutate(tidy, warnings = paste(messages, collapse = "; ")),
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
      reference_levels = reference_levels(used, bind_rows(lapply(copies, select, any_of(c(used, "icu_type"))))), family = unname(FAMILY[kind]), estimator = result$estimator,
      random_effects = if (is.null(cluster)) "none" else cluster, se_method = "model-based",
      missing_data = if (length(copies) > 1) "multiple imputation" else "complete rows", n_copies = length(copies),
      n_copies_fitted = length(fits), n_rows = nrow(d),
      n_rows_certain = max(0, unlist(lapply(fits, `[[`, "n_certain"))), n_hospitalizations = n_distinct(d$hospitalization_id),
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
  exposures <- filter(model$tidy, str_detect(term, "^S[AB]T_"))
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
