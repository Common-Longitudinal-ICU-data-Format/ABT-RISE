# One way to fit, pool and record every regression model of the plan (Analyses 3 to 6).
#
# fit_model() takes one data set, or a list of imputed copies of it. It
#   1. chooses the covariates this site can estimate (check_covariates),
#   2. fits the model on each copy (fit_once),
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
            ztnb = "zero-truncated negative binomial 2 (log)", cox = "cause-specific Cox (Efron)",
            finegray = "Fine-Gray subdistribution hazard")

# The hospital term. Fine-Gray never has one (plan). No kind has one at a single-hospital site.
hospital_term <- function(kind, data) {
  if (kind == "finegray" || n_distinct(data$hospital_id) < 2) return(NULL)
  if (kind == "cox") "frailty(hospital_id, distribution = 'gamma')" else "(1 | hospital_id)"
}

fit_once <- function(kind, formula, data) {
  mixed <- grepl("| hospital_id", deparse1(formula), fixed = TRUE)
  switch(kind,
    logistic = if (mixed) {
      glmer(formula, data = data, family = binomial(),
            control = glmerControl(optimizer = "bobyqa", optCtrl = list(maxfun = 2e5)))
    } else {
      glm(formula, data = data, family = binomial())
    },
    nb       = glmmTMB(formula, data = data, family = nbinom2(link = "log")),
    ztnb     = glmmTMB(formula, data = data, family = truncated_nbinom2(link = "log")),
    cox      = coxph(formula, data = data, ties = "efron"),
    finegray = tidycmprsk::crr(formula, data = data, failcode = "extubated"))
}

# Coefficients and their covariance on the log scale, without any hospital effects.
fixed_effects <- function(fit) {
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
  numbers <- covariates[vapply(data[covariates], function(v) is.numeric(v) && !all(v %in% 0:1), logical(1))]
  vapply(numbers, function(name) signif(sd(data[[name]]), 2), 0)
}
in_units <- function(covariates, units) {
  if_else(covariates %in% names(units), paste0("I(", covariates, "/", units[covariates], ")"), covariates)
}
in_own_units <- function(effects, units) {
  if (!length(units)) return(effects)
  position <- match(names(effects$b), in_units(names(units), units))
  size <- if_else(is.na(position), 1, units[position])
  names(effects$b) <- if_else(is.na(position), names(effects$b), names(units)[position])
  list(b = effects$b / size, V = effects$V / outer(size, size))
}

hospital_variance <- function(fit) {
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
    if (is.numeric(v) && all(seen %in% 0:1) && min(patients(v == 0), patients(v == 1)) < MIN_GROUP)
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

# The category every other one is compared with, for the record.
reference_levels <- function(covariates, data) {
  categories <- covariates[vapply(data[covariates], function(v) is.factor(v) || is.character(v), logical(1))]
  levels <- vapply(categories, function(name) levels(factor(data[[name]]))[1], character(1))
  if (any(startsWith(covariates, "icu_"))) levels <- c(levels, icu_type = "medical")
  paste(names(levels), levels, sep = "=", collapse = "; ")
}

# ---- pooling --------------------------------------------------------------------

# Rubin's rules. One copy gives its own estimate and covariance back.
rubin <- function(effects) {
  m <- length(effects)
  estimates <- do.call(rbind, lapply(effects, `[[`, "b"))
  within <- Reduce(`+`, lapply(effects, `[[`, "V")) / m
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

# Everything the pooling needs from one copy, and its warnings. effects is NULL when the fit failed.
fit_copy <- function(kind, formula, data, units, per_fit) {
  messages <- character(0)
  tryCatch(
    withCallingHandlers({
      fit <- fit_once(kind, formula, data)
      effects <- in_own_units(fixed_effects(fit), units)
      if (!all(is.finite(diag(effects$V)))) stop("no standard errors")
      list(effects = effects, hospital_variance = hospital_variance(fit),
           per_fit = if (!is.null(per_fit)) per_fit(fit, data), messages = messages)
    }, warning = function(w) {
      messages <<- c(messages, conditionMessage(w))
      invokeRestart("muffleWarning")
    }, message = function(note) {        # glmer reports a hospital variance of zero this way (singular fit)
      messages <<- c(messages, conditionMessage(note))
      invokeRestart("muffleMessage")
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
  needed <- unique(unlist(lapply(c(response, exposures, also), function(term) all.vars(str2lang(term)))))
  known <- function(d) d[complete.cases(d[needed]), , drop = FALSE]
  copies <- lapply(copies, known)

  messages <- character(0)
  checks <- tryCatch(check_covariates(covariates, exposures, copies[[1]]), error = function(e) {
    messages <<- paste("not fitted:", conditionMessage(e))
    tibble::tibble(covariate = covariates, action = "dropped", reason = conditionMessage(e), vif = NA_real_, flag = "")
  })
  used <- checks$covariate[checks$action == "used"]
  cluster <- if (hospital) hospital_term(kind, copies[[1]])
  units <- if (kind == "logistic" && !is.null(cluster)) unit_sizes(used, na.omit(copies[[1]][used])) else numeric(0)
  formula <- reformulate(c(exposures, also, in_units(used, units), cluster), response)
  copies <- lapply(copies, function(d) d[complete.cases(d[all.vars(formula)]), , drop = FALSE])

  fits <- if (length(messages)) list() else in_parallel(copies, function(d) fit_copy(kind, formula, d, units, per_fit))
  messages <- c(messages, unlist(lapply(fits, `[[`, "messages")))
  fits <- Filter(function(fit) !is.null(fit$effects), fits)
  fitted <- length(fits) > 0

  pooled <- if (fitted) rubin(lapply(fits, `[[`, "effects"))
  tidy <- if (fitted) ratio_table(pooled) else no_estimates(exposures)
  if (length(messages)) {
    counts <- table(str_remove(str_remove(messages, "\n(.|\n)*"), " = [0-9.e-]+"))    # one line each, without the exact gradient
    messages <- paste0(names(counts), " (", counts, "x)")
  }
  result <- list(name = name, tidy = mutate(tidy, warnings = paste(messages, collapse = "; ")),
                 covariates = used, data = copies[[1]], n = nrow(copies[[1]]),
                 hospital_variance = if (fitted) mean(vapply(fits, `[[`, 0, "hospital_variance")) else NA_real_,
                 per_fit = lapply(fits, `[[`, "per_fit"), warnings = messages)

  d <- copies[[1]]
  events <- d[[outcome]]
  record_model(
    spec = tibble::tibble(
      spec_version = SPEC_VERSION, model = name, outcome = outcome,
      outcome_definition = unname(OUTCOME_DEFINITION[outcome]),
      exposures = paste(exposures, collapse = "; "),
      covariates_requested = paste(covariates, collapse = "; "), covariates_used = paste(used, collapse = "; "),
      covariates_dropped = paste(setdiff(covariates, used), collapse = "; "),
      reference_levels = reference_levels(used, d), family = unname(FAMILY[kind]),
      random_effects = if (is.null(cluster)) "none" else cluster, se_method = "model-based",
      missing_data = if (length(copies) > 1) "multiple imputation" else "complete rows", n_copies = length(copies),
      n_copies_fitted = length(fits), n_rows = nrow(d), n_hospitalizations = n_distinct(d$hospitalization_id),
      n_events = if (is.factor(events)) sum(events == "extubated") else if (all(events %in% 0:1)) sum(events) else NA_real_,
      n_hospitals = n_distinct(d$hospital_id), status = if (fitted) "fitted" else "not fitted"),
    checks = mutate(checks, model = name, .before = 1),
    covariance = if (fitted) covariance_table(name, pooled$V, names(pooled$b)))
  report_model(result, started)
  result
}

report_model <- function(model, started) {
  cat("\n--", model$name, "| rows:", model$n, "| seconds:", round(as.numeric(difftime(Sys.time(), started, units = "secs"))),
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
