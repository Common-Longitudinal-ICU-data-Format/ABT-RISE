# The second round at a site (D-97): how many trials each hospital would have had on average in the consortium.
# ABTRISE_second_round.R loads this file. tests/test_second_round.R checks it.
#
# The method is that of the proning study of the CLIF consortium (Crit Care Med 2026, doi:10.1097/CCM.0000000000007148;
# CLIF_Proning_Incidence_Severe_ARF, code/02_local_CLIF_prone_incidence_global_risk_adjustment.Rmd, Apache 2.0):
#   round 1      each site fits the model of Analysis 6 on its own days (ABTRISE_06_benchmarking_c.R)
#   coordinating pools the coefficients of all sites into one set (code/coordinating/second_round.R)
#   round 2      each site gives every eligible day the probability of a trial with that one set, and sends for each
#                hospital the observed trials and the mean probability
#   coordinating compares the hospitals of all sites
# Every hospital is then adjusted in the same way. With the model of each site the adjustment differs between sites.

# One column per term of the model, named as in the coefficient files: (Intercept), age, sexMale, ...
# Site-wide unrecorded (all-NA) covariates fall back to REFERENCE_PATIENT defaults with a warning so Round 2
# never stops when a site lacks a covariate (for example CCI). Partial NAs still stop, catching broken imputation.
covariate_matrix <- function(days, covariates) {
  all_missing <- covariates[vapply(covariates, function(name) !name %in% names(days) || all(is.na(days[[name]])), TRUE)]
  if (length(all_missing) > 0) {
    for (name in all_missing) {
      default <- if (startsWith(name, "icu_")) 0 else REFERENCE_PATIENT[[name]]
      if (is.null(default)) stop("REFERENCE_PATIENT has no default for all-missing covariate: ", name)
      days[[name]] <- rep(default, nrow(days))
    }
    warning("Covariate(s) not recorded at this site; filled with REFERENCE_PATIENT defaults: ",
            paste(all_missing, collapse = ", "))
  }
  days$sex <- factor(days$sex, levels = c("Female", "Male"))
  missing <- covariates[vapply(days[covariates], anyNA, TRUE)]
  if (length(missing) > 0) stop("A covariate has no value on some days: ", paste(missing, collapse = ", "))
  mat <- model.matrix(reformulate(covariates), days)
  attr(mat, "imputed_missing_covariates") <- all_missing
  mat
}

# The days on which a trial was possible, and whether it was done. A6_TRIALS in plan.R names the columns.
eligible_days <- function(days, trial) {
  days %>%
    filter(.data[[trial$eligible]] == 1, !is.na(.data[[trial$delivered]])) %>%
    mutate(delivered = as.integer(.data[[trial$delivered]]))
}

# One row per known hospital: its eligible days, trials, unique patients, Kish clustering factor
# sum(m_i^2) / sum(m_i), and the rate expected with the pooled coefficients.
#   copies        the imputed copies of the days. The expected rate is the mean over them
#   observed      the days as charted, for the counts
#   coefficients  trial, term, log_estimate, from the coordinating center
expected_by_hospital <- function(copies, observed, coefficients, trial, covariates) {
  beta <- coefficients[coefficients$trial == trial, ]
  if (!nrow(beta)) stop("The coefficient file has nothing for the ", trial)
  imputed_covs <- character(0)
  expected <- bind_rows(lapply(copies, function(days) {
    days <- filter(eligible_days(days, A6_TRIALS[[trial]]), !is.na(hospital_id))
    if (!nrow(days)) return(NULL)
    x <- covariate_matrix(days, covariates)
    imputed_covs <<- union(imputed_covs, attr(x, "imputed_missing_covariates"))
    if (!setequal(colnames(x), beta$term))
      stop("The coefficient file and the model have different terms: ", paste(union(setdiff(beta$term, colnames(x)), setdiff(colnames(x), beta$term)), collapse = ", "))
    data.frame(hospital_id = as.character(days$hospital_id), probability = plogis(drop(x[, beta$term, drop = FALSE] %*% beta$log_estimate)))
  }))
  obs_elig <- eligible_days(observed, A6_TRIALS[[trial]]) %>%
    filter(!is.na(hospital_id)) %>%
    mutate(.cluster_id = if ("patient_id" %in% names(.)) coalesce(as.character(patient_id), as.character(hospitalization_id))
                         else as.character(hospitalization_id))
  counts <- obs_elig %>%
    group_by(hospital_id = as.character(hospital_id)) %>%
    summarise(n_eligible_days = n(), n_delivered = sum(delivered),
              n_patients = n_distinct(.cluster_id),
              deff_cluster = { m <- as.numeric(table(.cluster_id)); sum(m^2) / sum(m) },
              .groups = "drop")
  if (!nrow(counts)) {
    return(data.frame(trial = character(0), hospital_id = character(0),
                      n_eligible_days = integer(0), n_delivered = integer(0),
                      n_patients = integer(0), deff_cluster = numeric(0),
                      expected_rate = numeric(0), imputed_missing_covariates = character(0),
                      stringsAsFactors = FALSE))
  }
  rates <- expected %>% group_by(hospital_id) %>% summarise(expected_rate = mean(probability), .groups = "drop")
  data.frame(trial = trial, left_join(counts, rates, by = "hospital_id"),
             imputed_missing_covariates = paste(sort(imputed_covs), collapse = "; "),
             stringsAsFactors = FALSE)
}
