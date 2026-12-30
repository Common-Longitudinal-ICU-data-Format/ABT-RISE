# Outcome associations. Episode summaries are descriptive. A fixed landmark
# separates exposure ascertainment from follow-up in the competing-risk analysis.
exposure_data <- function(x, window = "28d", linked = FALSE) {
  suffix <- paste0("_", window)
  required_window <- paste0(c("SAT_eligible","SBT_eligible","SAT_prop_final_primary",
                              "SBT_prop_final_2min"), suffix)
  if (!all(required_window %in% names(x))) stop("Rebuild ABT-RISE from step 01 for windowed exposures")
  cols <- grep(paste0("^(SAT|SBT)_(prop_final_|eligible).*", suffix, "$"), names(x), value = TRUE)
  for (v in cols) x[[sub(paste0(suffix, "$"), "", v)]] <- x[[v]]
  if (linked) {
    x$death_28d <- x$death_28d_linked
    x$VFD_28 <- x$VFD_28_linked
  }
  x$no_sat <- as.integer(x$SAT_eligible == 0)
  x$no_sbt <- as.integer(x$SBT_eligible == 0)
  required <- c("SAT_prop_final_primary", "SBT_prop_final_2min", "no_sat", "no_sbt",
                "age", "sex", "CCI", "hospital_id", "death_28d", "VFD_28")
  x[complete.cases(x[required]), , drop = FALSE]
}

varying_terms <- function(d, terms) {
  terms[vapply(d[terms], function(v) length(unique(v)) > 1L, logical(1))]
}

unavailable <- function(d, scale, reason) {
  tibble::tibble(term=NA_character_, estimate=NA_real_, conf.low=NA_real_, conf.high=NA_real_,
                 p.value=NA_real_, n=nrow(d), n_hospitals=n_distinct(d$hospital_id),
                 scale=scale, reason=reason)
}

# Retain survivors with zero VFD. Estimate absolute day differences, with
# hospital-clustered HC1 and t(G-1) limits or HC3 for a single site.
days_model <- function(d, terms, clustered) {
  rhs <- varying_terms(d, terms)
  if (!length(rhs) || n_distinct(d$VFD_28) < 2)
    return(unavailable(d, "days", "No variation in outcomes or predictors"))
  fit <- lm(reformulate(rhs, "VFD_28"), data = d)
  if (df.residual(fit) <= 0) return(unavailable(d, "days", "No residual degrees of freedom"))
  g <- length(unique(d$hospital_id))
  use_cluster <- clustered && g > 1
  v <- if (use_cluster) sandwich::vcovCL(fit, cluster=d$hospital_id, type="HC1") else
    sandwich::vcovHC(fit, type="HC3")
  df <- if (use_cluster) g - 1 else df.residual(fit)
  se <- sqrt(diag(v))
  b <- coef(fit)[names(se)]
  margin <- qt(.975, df) * se
  tibble::tibble(term=names(se), estimate=unname(b), std.error=unname(se),
                 statistic=b/se, p.value=2*pt(-abs(b/se), df),
                 conf.low=b-margin, conf.high=b+margin, n=nrow(d), n_hospitals=g,
                 scale="days", variance=if (use_cluster) "hospital HC1" else "HC3")
}

analyse_vfd <- function(d, sat="SAT_prop_final_primary", sbt="SBT_prop_final_2min", clustered=TRUE) {
  d <- d[complete.cases(d[c(sat,sbt)]), , drop=FALSE]
  terms <- c(sat, sbt, "no_sat", "no_sbt", "age", "sex", "CCI")
  g <- length(unique(d$hospital_id))
  rhs <- varying_terms(d, terms)
  if (n_distinct(d$death_28d) < 2 || !length(rhs)) {
    mortality <- unavailable(d, "odds ratio", "No variation in mortality or predictors")
  } else if (clustered && g > 1) {
    model <- lme4::glmer(reformulate(c(rhs, "(1 | hospital_id)"), "death_28d"),
                         data=d, family=binomial(), control=lme4::glmerControl(optimizer="bobyqa"))
    mortality <- broom.mixed::tidy(model, effects="fixed", conf.int=TRUE, exponentiate=TRUE)
    mortality$singular <- lme4::isSingular(model)
  } else {
    model <- glm(reformulate(rhs, "death_28d"), data=d, family=binomial())
    mortality <- broom::tidy(model, conf.int=TRUE, exponentiate=TRUE)
  }
  list(overall=days_model(d, terms, clustered),
       mortality=mutate(mortality, scale="odds ratio", n=nrow(d), n_hospitals=g),
       survivors=days_model(d[d$death_28d == 0, , drop=FALSE], terms, clustered))
}

# Only use observed times with subjects at risk. Export integer-day probabilities,
# never individual transition times. Aalen-Johansen supports recurrent IMV.
daily_probabilities <- function(fit, days, states) {
  s <- summary(fit, times=days)
  out <- data.frame(day=s$time)
  for (state in states) out[[state]] <- s$pstate[, match(state, fit$states)]
  out
}

state_probabilities <- function(states) {
  states$state <- factor(states$state, levels=c("imv","off","dead"))
  states$event <- factor(states$event, levels=c("censored","imv","off","dead"))
  fit <- survfit(Surv(start, stop, event) ~ 1, data=states, id=hospitalization_id, istate=state,
                 se.fit=FALSE)
  daily_probabilities(fit, 1:28, c("imv","off","dead"))
}

liberation_model <- function(x) {
  d <- exposure_data(x, "48h")
  d <- filter(d, index_imv_hours > 48, time_fg > 2, !is.na(event_fg))
  terms <- varying_terms(d, c("SAT_prop_final_primary","SBT_prop_final_2min",
                              "no_sat","no_sbt","age","sex","CCI"))
  # Keep cluster identifiers through expansion. The event clock starts at
  # the 48h landmark. Times on the exported curve are days from intubation.
  d$followup <- d$time_fg - 2
  d$group_id <- if (n_distinct(d$hospital_id)>1) d$hospital_id else d$hospitalization_id
  if (!length(terms) || !any(d$event_fg == "extubated")) {
    return(list(tidy=unavailable(d, "subdistribution hazard ratio", "No liberation events or predictors"),
                curve=data.frame(day=NA_real_, extubated=NA_real_, died=NA_real_), n=nrow(d)))
  }
  expanded <- finegray(reformulate(c(terms, "group_id"), "Surv(followup, event_fg)"),
                       data=d, etype="extubated")
  model <- coxph(reformulate(terms, "Surv(fgstart, fgstop, fgstatus)"),
                 data=expanded, weights=fgwt, cluster=group_id, ties="breslow")
  fit <- survfit(Surv(followup, event_fg) ~ 1, data=d, se.fit=FALSE)
  curve <- daily_probabilities(fit, 1:26, c("extubated","died"))
  curve$day <- curve$day + 2
  list(tidy=broom::tidy(model, conf.int=TRUE, exponentiate=TRUE), curve=curve, n=nrow(d))
}

# File 1 contains a calendar date, not the number of elapsed days from intubation.
# Step 05 writes local wall times without a zone. Read their dates without shifting.
death_on_day <- function(death_28d, discharge_dttm, icu_day_date) {
  as.integer(coalesce(death_28d == 1 & as.Date(discharge_dttm, tz="UTC") == icu_day_date, FALSE))
}

summarise_delivery_by_day <- function(df) {
  rate <- function(delivered, eligible) {
    use <- which(eligible == 1)
    if (!length(use)) return(NA_real_)
    round(100 * mean(delivered[use]), 1)
  }
  df %>% group_by(vent_day) %>%
    summarise(n_days=n(), n_SAT_eligible=sum(SAT_eligible), n_SBT_eligible=sum(SBT_eligible),
              rate_SAT_primary=rate(SAT_delivered_primary, SAT_eligible),
              rate_SAT_modified=rate(SAT_delivered_modified, SAT_eligible),
              rate_SBT_2min=rate(SBT_delivered_2min, SBT_eligible),
              rate_SBT_5min=rate(SBT_delivered_5min, SBT_eligible), .groups="drop")
}
