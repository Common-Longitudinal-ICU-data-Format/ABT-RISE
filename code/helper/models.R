# One way to fit, pool and record every regression model of the plan (Analyses 3 to 6).
#
# fit_model() takes one data set, or a list of imputed copies of it. It
#   1. chooses the covariates this site can estimate in every copy (check_copies),
#   2. fits the model on each copy (fit_copy) and accepts only a fit that converged,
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
            nb_glm = "negative binomial 2 (log)",
            ztnb = "zero-truncated negative binomial 2 (log)", cox = "cause-specific Cox (Efron)",
            finegray = "Fine-Gray subdistribution hazard")

# The hospital term. Fine-Gray never has one (plan). No kind has one when the rows come from one hospital.
hospital_term <- function(kind, data) {
  if (kind == "finegray" || n_distinct(data$hospital_id) < 2) return(NULL)
  if (kind == "cox") "frailty(hospital_id, distribution = 'gamma')" else "(1 | hospital_id)"
}

fit_once <- function(kind, formula, data) {
  mixed <- grepl("| hospital_id", deparse1(formula), fixed = TRUE)
  switch(kind,
    logistic = if (mixed) mixed_logistic(formula, data) else glm(formula, data = data, family = binomial()),
    # The plan's model without hospitals: glm.nb, and quasi-Poisson where that fails.
    nb_glm   = tryCatch(MASS::glm.nb(formula, data = data), error = function(e) {
      warning("glm.nb failed, quasi-Poisson used: ", conditionMessage(e))
      glm(formula, data = data, family = quasipoisson())
    }),
    nb       = glmmTMB(formula, data = data, family = nbinom2(link = "log")),
    ztnb     = glmmTMB(formula, data = data, family = truncated_nbinom2(link = "log")),
    cox      = coxph(formula, data = data, ties = "efron"),
    finegray = tidycmprsk::crr(formula, data = data, failcode = "extubated"))
}

# glmer() reports a problem whenever its own check of the maximum misses a strict limit, also at the right
# answer. lme4 (?convergence) advises to fit again with another optimizer. The fit is accepted when that one has
# no problem, or when both end at the same place.
mixed_logistic <- function(formula, data) {
  attempt <- function(control) suppressMessages(suppressWarnings(
    glmer(formula, data = data, family = binomial(), control = control)))
  notes <- function(fit) unlist(fit@optinfo$conv$lme4$messages)
  problems <- function(fit) c(if (any(fit@optinfo$conv$opt != 0)) "the optimizer stopped early",
                              grep("singular", notes(fit), value = TRUE, invert = TRUE))
  fit <- attempt(glmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5)))
  if (length(problems(fit))) {
    first <- fit
    fit <- attempt(glmerControl(optimizer = "nlminbwrap"))
    if (length(problems(fit))) {
      moved <- abs(lme4::fixef(fit) - lme4::fixef(first)) / sqrt(diag(as.matrix(vcov(first))))
      if (!isTRUE(max(moved) < 0.01)) stop("did not converge: two optimizers end at different estimates")
      warning("glmer reports a convergence problem, but two optimizers end at the same estimates")
    }
  }
  if (lme4::isSingular(fit)) warning("the hospital variance is estimated as zero (singular fit)")
  fit
}

# TRUE when the estimator itself says that it did not reach a maximum. coxph() only warns (see fit_copy).
did_not_converge <- function(fit) {
  if (inherits(fit, "glmmTMB")) return(fit$fit$convergence != 0 || !isTRUE(fit$sdr$pdHess))
  if (inherits(fit, "tidycrr")) return(!isTRUE(fit$cmprsk$converged))
  inherits(fit, "glm") && !fit$converged
}

estimator <- function(fit) {
  if (inherits(fit, "negbin")) return("negative_binomial_glm")
  if (inherits(fit, "glm")) return(paste0(fit$family$family, "_glm"))
  c(glmerMod = "glmer", glmmTMB = "glmmTMB", tidycrr = "crr", coxph.penal = "coxph", coxph = "coxph")[[class(fit)[1]]]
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
  if (inherits(fit, "tidycrr"))  return(list(b = fit$cmprsk$coef, V = fit$cmprsk$var))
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
# event: which rows have the event, for the models of an event. A 0/1 covariate with a group in which nobody has it
# has an infinite coefficient. binary = TRUE when everybody having it is a problem too (logistic, not survival).
check_covariates <- function(covariates, exposures, data, event = NULL, binary = FALSE) {
  patients <- function(rows) n_distinct(data$hospitalization_id[which(rows)])
  reason <- vapply(covariates, function(name) {
    v <- data[[name]]
    if (is.null(v) || all(is.na(v))) return("not recorded at this site")
    seen <- unique(v[!is.na(v)])
    if (length(seen) < 2) return("one value only")
    if (is.numeric(v) && !is_quantity(name) && all(seen %in% 0:1) && min(patients(v == 0), patients(v == 1)) < MIN_GROUP)
      return(paste("fewer than", MIN_GROUP, "patients in the smaller group"))
    if (is.numeric(v) && !is_quantity(name) && all(seen %in% 0:1) && !is.null(event)) {
      if (!any(event[which(v == 0)]) || !any(event[which(v == 1)])) return("nobody in one group has the event")
      if (binary && (all(event[which(v == 0)]) || all(event[which(v == 1)]))) return("everybody in one group has the event")
    }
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

# The rows with the event, or NULL for a count.
event_rows <- function(kind, y) if (kind %in% c("logistic", "cox", "finegray")) as.character(y) %in% c("1", "extubated")

# A covariate is used when it can be estimated in every imputed copy, so that all copies have the same model.
check_copies <- function(kind, outcome, covariates, exposures, copies) {
  check <- function(d) check_covariates(covariates, exposures, d, event_rows(kind, d[[outcome]]), binary = kind == "logistic")
  checks <- check(copies[[1]])
  for (copy in copies[-1]) {
    other <- check(copy)
    only_here <- checks$action == "used" & other$action == "dropped"
    checks$action[only_here] <- "dropped"
    checks$reason[only_here] <- paste(other$reason[only_here], "(in an imputed copy)")
  }
  checks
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

# Rubin's rules. One copy gives its own estimate and covariance back.
rubin <- function(effects) {
  m <- length(effects)
  terms <- names(effects[[1]]$b)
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
  if (kind %in% c("cox", "finegray") && !any(event_rows(kind, y))) return("no event")
  if (length(unique(y)) < 2) return("the outcome has one value only")
  ""
}

# Everything the pooling needs from one copy, and its warnings. effects is NULL when the fit failed.
fit_copy <- function(kind, formula, data, units, per_fit) {
  messages <- character(0)
  tryCatch(
    withCallingHandlers({
      fit <- fit_once(kind, formula, data)
      if (did_not_converge(fit)) stop("did not converge")
      effects <- in_own_units(fixed_effects(fit), units)
      if (!all(is.finite(effects$b))) stop("a coefficient cannot be estimated")
      if (!isTRUE(all(diag(effects$V) > 0 & is.finite(diag(effects$V))))) stop("no standard errors")
      list(effects = effects, hospital_variance = hospital_variance(fit), estimator = estimator(fit),
           per_fit = if (!is.null(per_fit)) per_fit(fit, data), messages = messages)
    }, warning = function(w) {
      if (grepl("Ran out of iterations", conditionMessage(w))) stop("did not converge")    # coxph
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
# per_fit    optional function(fit, data): what the script needs from each fit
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

  # An exposure that never varies (no SBT at this site) has no effect to estimate. The other one still has.
  constant <- exposures[vapply(copies[[1]][exposures], function(v) length(unique(v)) < 2, logical(1))]
  varying  <- setdiff(exposures, constant)
  messages <- if (length(constant)) paste(constant, "has one value only and is left out") else character(0)
  problem  <- outcome_problem(kind, copies[[1]][[outcome]])
  if (problem == "" && length(exposures) && !length(varying)) problem <- "no exposure varies"

  checks <- tryCatch(check_copies(kind, outcome, covariates, varying, copies), error = function(e) {
    if (problem == "") problem <<- conditionMessage(e)
    tibble::tibble(covariate = covariates, action = "dropped", reason = conditionMessage(e), vif = NA_real_, flag = "")
  })
  used <- checks$covariate[checks$action == "used"]

  # The rows of the model are now known. The hospital term and the units depend on them.
  copies <- same_categories(complete(copies, c(needed, used)), used)
  if (problem == "") problem <- outcome_problem(kind, copies[[1]][[outcome]])
  cluster <- if (hospital) hospital_term(kind, copies[[1]])
  units <- if (kind == "logistic" && !is.null(cluster)) unit_sizes(used, copies[[1]]) else numeric(0)
  formula <- reformulate(c(varying, also, in_units(used, units), cluster, if (!length(c(varying, also, used, cluster))) "1"), response)

  if (problem != "") messages <- c(messages, paste("not fitted:", problem))
  fits <- if (problem == "") in_parallel(copies, function(d) fit_copy(kind, formula, d, units, per_fit)) else list()
  messages <- c(messages, unlist(lapply(fits, `[[`, "messages")))
  fits <- Filter(function(fit) !is.null(fit$effects), fits)
  same_terms <- vapply(fits, function(fit) setequal(names(fit$effects$b), names(fits[[1]]$effects$b)), logical(1))
  if (!all(same_terms)) messages <- c(messages, rep("not pooled: other coefficients than the first copy", sum(!same_terms)))
  fits <- fits[same_terms]
  status <- if (!length(fits)) "not fitted" else if (length(fits) < length(copies)) "fitted on some copies" else "fitted"

  pooled <- if (length(fits)) rubin(lapply(fits, `[[`, "effects"))
  tidy <- if (length(fits)) bind_rows(ratio_table(pooled), no_estimates(constant))
          else no_estimates(if (length(exposures)) exposures else "(Intercept)")
  if (length(messages)) {
    counts <- table(str_remove(messages, "\n(.|\n)*"))    # one line each
    messages <- paste0(names(counts), " (", counts, "x)")
  }
  d <- copies[[1]]
  result <- list(name = name, kind = kind, tidy = mutate(tidy, warnings = paste(messages, collapse = "; ")),
                 covariates = used, data = d, n = nrow(d), n_hospitals = n_distinct(d$hospital_id),
                 hospital_variance = if (length(fits)) mean(vapply(fits, `[[`, 0, "hospital_variance")) else NA_real_,
                 estimator = if (length(fits)) paste(unique(vapply(fits, `[[`, "", "estimator")), collapse = " and ") else NA_character_,
                 per_fit = lapply(fits, `[[`, "per_fit"), warnings = messages, status = status)

  events <- d[[outcome]]
  record_model(
    spec = tibble::tibble(
      spec_version = SPEC_VERSION, model = name, outcome = outcome,
      outcome_definition = unname(OUTCOME_DEFINITION[outcome]),
      exposures = paste(exposures, collapse = "; "),
      covariates_requested = paste(covariates, collapse = "; "), covariates_used = paste(used, collapse = "; "),
      covariates_dropped = paste(setdiff(covariates, used), collapse = "; "),
      reference_levels = reference_levels(used, d), family = unname(FAMILY[kind]), estimator = result$estimator,
      random_effects = if (is.null(cluster)) "none" else cluster, se_method = "model-based",
      missing_data = if (length(copies) > 1) "multiple imputation" else "complete rows", n_copies = length(copies),
      n_copies_fitted = length(fits), n_rows = nrow(d), n_hospitalizations = n_distinct(d$hospitalization_id),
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
