# The comparison of the hospitals of all sites in two rounds (D-97): what the coordinating center calculates.
# second_round.R is the script. tests/test_second_round.R checks this file against one model on all made-up days.
#
# The method is that of the proning study of the CLIF consortium (Crit Care Med 2026, doi:10.1097/CCM.0000000000007148;
# CLIF_Proning_Incidence_Severe_ARF, code/03_summary_CLIF_prone_incidence_allsite_eda.Rmd for the coefficients and
# code/05_summary_CLIF_prone_incidence_bayesian_hierarchical.Rmd for the hospitals, Apache 2.0). One difference: the proning
# study fits the model of the hospitals with Stan and weakly informative priors, and this one by maximum likelihood, like
# the other hospital models here. With more than 20 hospitals the two are close. The statistician decides.

# One set of coefficients from those of the sites. Slopes are pooled jointly by the inverse of their marginal
# covariance submatrix so site-level baseline differences and single-hospital glm intercept variances cannot leak
# into or shrink the pooled slopes. When "(Intercept)" is present, it is pooled separately with DerSimonian-Laird
# random-effects inverse-variance weights across sites.
#   models  one list per site: estimate, a named vector, and covariance, a matrix with the same names
# A site that dropped a covariate adds nothing to its coefficient.
pool_coefficients <- function(models) {
  terms <- unique(unlist(lapply(models, function(model) names(model$estimate))))
  pool_block <- function(block) {
    precision <- matrix(0, length(block), length(block), dimnames = list(block, block))
    weighted <- setNames(numeric(length(block)), block)
    for (model in models) {
      own <- intersect(names(model$estimate), block)
      if (!length(own)) next
      weight <- solve(model$covariance[own, own, drop = FALSE])
      precision[own, own] <- precision[own, own] + weight
      weighted[own] <- weighted[own] + drop(weight %*% model$estimate[own])
    }
    solve(precision, weighted)
  }
  if (!"(Intercept)" %in% terms || length(terms) == 1) return(pool_block(terms))

  slopes <- setdiff(terms, "(Intercept)")
  pooled_slopes <- pool_block(slopes)

  has_int <- vapply(models, function(m) "(Intercept)" %in% names(m$estimate), logical(1))
  y <- vapply(models[has_int], function(m) unname(m$estimate[["(Intercept)"]]), numeric(1))
  v <- vapply(models[has_int], function(m) unname(m$covariance["(Intercept)", "(Intercept)"]), numeric(1))
  if (length(y) == 1 || !all(is.finite(v) & v > 0)) {
    pooled_int <- mean(y)
  } else {
    w0 <- 1 / v
    ybar <- sum(w0 * y) / sum(w0)
    q <- sum(w0 * (y - ybar)^2)
    denom <- sum(w0) - sum(w0^2) / sum(w0)
    tau2 <- if (denom > 0) max(0, (q - (length(y) - 1)) / denom) else 0
    w <- 1 / (v + tau2)
    pooled_int <- sum(w * y) / sum(w)
  }
  c(`(Intercept)` = pooled_int, pooled_slopes)[terms]
}

# Every term of the model of Analysis 6, in the order of the file for the sites. A term that no site could estimate, because
# (almost) all patients had the same value, has the coefficient 0: it cannot tell the patients of two hospitals apart.
A6_TERMS <- c("(Intercept)", "age", "sexMale", "CCI", "SOFA_prior", "FiO2_prior", "PEEP_prior", "sedation_prior", "NEE_prior")
every_term <- function(estimate) {
  unknown <- setdiff(names(estimate), A6_TERMS)
  if (length(unknown)) stop("Analysis 6 has no term ", paste(unknown, collapse = ", "))
  setNames(ifelse(A6_TERMS %in% names(estimate), estimate[A6_TERMS], 0), A6_TERMS)
}

# The hospitals of one trial. The expected rate is the offset: what is left is how much a hospital differs from what the
# average hospital would do for the same patients.
#   rows  site, hospital_id, n_eligible_days, n_delivered, expected_rate. An empty count was hidden at the site
# Returns
#   summary    share_pooled, the rate of an average hospital for the average patient, with a t interval (hospitals - 1 degrees of
#              freedom, as in pooling.R), and the variation between hospitals: tau2, the median odds ratio and its limits (profile likelihood)
#   hospitals  for each hospital its odds ratio against the average hospital, and `share`, its rate in percent for the average
#              patient of all sites. The limits hold the uncertainty of the hospital effect only, so they compare hospitals
# The days of one patient are taken as independent, which raises the variation slightly.
compare_hospitals <- function(rows, level = 0.95, min_hospitals = 5) {
  known <- !is.na(rows$n_delivered) & !is.na(rows$expected_rate) & !is.na(rows$n_eligible_days) &
    rows$n_eligible_days > 0 & rows$expected_rate > 0 & rows$expected_rate < 1 &
    rows$n_delivered >= 0 & rows$n_delivered <= rows$n_eligible_days
  used <- rows[known, ]
  median_odds_ratio <- function(sd) exp(sqrt(2) * sd * qnorm(0.75))
  summary <- data.frame(n_sites = length(unique(used$site)), n_hospitals = nrow(used), n_hospitals_left_out = sum(!known), n_eligible_days = sum(used$n_eligible_days),
                        n_delivered = sum(used$n_delivered), share_pooled = NA_real_, conf.low = NA_real_, conf.high = NA_real_, tau2 = NA_real_, median_odds_ratio = NA_real_, median_odds_ratio.low = NA_real_, median_odds_ratio.high = NA_real_,
                        method = paste("fewer than", min_hospitals, "hospitals"))
  none <- data.frame(site = character(0), hospital_id = character(0), odds_ratio = numeric(0), share = numeric(0), conf.low = numeric(0), conf.high = numeric(0))
  if (nrow(used) < min_hospitals) return(list(summary = summary, hospitals = none))

  used$hospital <- factor(paste(used$site, used$hospital_id, sep = ": "))
  said <- character(0)
  fit <- tryCatch(withCallingHandlers(
    lme4::glmer(cbind(n_delivered, n_eligible_days - n_delivered) ~ 1 + offset(qlogis(expected_rate)) + (1 | hospital), used, family = binomial,
                control = lme4::glmerControl(optimizer = "bobyqa")),
    warning = function(w) { said <<- c(said, conditionMessage(w)); invokeRestart("muffleWarning") },
    message = function(m) { said <<- c(said, trimws(conditionMessage(m))); invokeRestart("muffleMessage") }),
    error = function(e) e)
  if (inherits(fit, "error")) {
    summary$method <- paste("not fitted:", conditionMessage(fit))
    return(list(summary = summary, hospitals = none))
  }
  if (!is.null(fit@optinfo$conv$opt) && any(fit@optinfo$conv$opt != 0)) {
    summary$method <- paste(c("not fitted: optimizer did not converge", unique(said)), collapse = " | ")
    return(list(summary = summary, hospitals = none))
  }
  # The effects and the mean are read before the profile: confint() changes the fitted model in memory, and the effects read
  # after it are wrong (lme4 2.1-0).
  effects <- lme4::ranef(fit, condVar = TRUE)$hospital
  own <- match(used$hospital, rownames(effects))
  effect <- effects[own, 1]
  se <- sqrt(attr(effects, "postVar")[1, 1, ])[own]
  mean_se <- sqrt(vcov(fit)[1, 1])
  average <- lme4::fixef(fit)[[1]] + qlogis(sum(used$expected_rate * used$n_eligible_days) / sum(used$n_eligible_days))

  sd_hospitals <- sqrt(lme4::VarCorr(fit)$hospital[1])
  limits <- tryCatch(suppressMessages(suppressWarnings(confint(fit, parm = "theta_", method = "profile", level = level, quiet = TRUE))), error = function(e) matrix(NA_real_, 1, 2))
  if (is.na(limits[1, 1]) && !is.na(limits[1, 2])) limits[1, 1] <- 0
  summary$tau2 <- sd_hospitals^2
  summary$median_odds_ratio <- median_odds_ratio(sd_hospitals)
  summary$median_odds_ratio.low <- median_odds_ratio(limits[1, 1])
  summary$median_odds_ratio.high <- median_odds_ratio(limits[1, 2])
  summary$method <- paste(c("binomial mixed model with the expected rate as offset; limits by profile likelihood", unique(said)), collapse = " | ")

  z <- qnorm(1 - (1 - level) / 2)
  k <- nrow(used)
  around <- average + c(0, -1, 1) * qt(1 - (1 - level) / 2, k - 1) * mean_se * sqrt(k / (k - 1))
  summary[c("share_pooled", "conf.low", "conf.high")] <- as.list(100 * plogis(around))
  list(summary = summary,
       hospitals = data.frame(site = used$site, hospital_id = used$hospital_id, odds_ratio = exp(effect), share = 100 * plogis(average + effect),
                              conf.low = 100 * plogis(average + effect - z * se), conf.high = 100 * plogis(average + effect + z * se)))
}
