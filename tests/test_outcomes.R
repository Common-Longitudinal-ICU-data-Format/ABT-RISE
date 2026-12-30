# Rscript tests/test_outcomes.R from the study root. Synthetic only.
library(dplyr)
library(survival)
source("code/helper/outcomes.R")
set.seed(20261230)
n <- 600
x <- data.frame(hospitalization_id = seq_len(n), hospital_id = rep(1:20, each = 30),
                age = sample(20:80, n, TRUE), sex = sample(c("Female","Male"), n, TRUE),
                CCI = sample(0:8, n, TRUE), SAT_eligible_28d = 1, SBT_eligible_28d = 1,
                SAT_prop_final_primary_28d = runif(n), SBT_prop_final_2min_28d = runif(n))
x$death_28d <- rbinom(n, 1, plogis(-1 + rep(rnorm(20), each = 30)))
x$VFD_28 <- (1 - x$death_28d) * (6 + 8*x$SAT_prop_final_primary_28d + runif(n))
x$VFD_28[1:4] <- 0
x$SAT_eligible_28d[1:10] <- 0
x$SAT_prop_final_primary_28d[1:10] <- 0
x$event_fg <- factor(ifelse(x$death_28d == 1, "died", ifelse(x$VFD_28 == 0,"censored","extubated")),
                     levels=c("censored","extubated","died"))
x$time_fg <- ifelse(x$death_28d == 1, runif(n,3,25),28-x$VFD_28)
x$index_imv_hours <- c(48,rep(96,n-1))
x$SAT_prop_final_primary_48h <- runif(n)
x$SBT_prop_final_2min_48h <- runif(n)
x$SAT_eligible_48h <- x$SBT_eligible_48h <- 1
d <- exposure_data(x)
r <- analyse_vfd(d)
stopifnot(nrow(d) == n, sum(d$no_sat) == 10, all(r$overall$n == n),
          all(r$survivors$n == sum(x$death_28d == 0)),
          all(r$overall$scale == "days"), all(r$mortality$scale == "odds ratio"),
          abs(r$survivors$estimate[r$survivors$term=="SAT_prop_final_primary"] - 8) < 1)
s <- analyse_vfd(transform(d, hospital_id=1))
stopifnot(all(s$overall$n_hospitals == 1), all(is.finite(s$overall$std.error)))
fg <- liberation_model(x)
stopifnot(fg$n == n-1, nrow(fg$curve) == 26, all(diff(fg$curve$extubated) >= -1e-9))
states <- data.frame(hospitalization_id=c(1,1,1,2,2,3), start=c(0,2,4,0,1,0),
                     stop=c(2,4,28,1,3,28), state=c("imv","off","imv","imv","off","imv"),
                     event=c("off","imv","censored","off","dead","censored"))
p <- state_probabilities(states)
stopifnot(abs(p$dead[3] - 1/3)<1e-8, abs(p$imv[4] - 2/3)<1e-8,
          all(abs(p$imv+p$off+p$dead-1)<1e-8))

stopifnot(identical(death_on_day(c(1,0,1), as.POSIXct("2024-01-05 14:20:00",tz="UTC"),
                                  as.Date("2024-01-05")+c(0,0,1)), c(1L,0L,0L)))
daily <- summarise_delivery_by_day(data.frame(vent_day=1, SAT_eligible=c(0,1), SBT_eligible=0,
                  SAT_delivered_primary=c(0,1), SAT_delivered_modified=c(0,1),
                  SBT_delivered_2min=0, SBT_delivered_5min=0))
stopifnot(daily$rate_SAT_primary==100, is.na(daily$rate_SBT_2min))

no_events <- analyse_vfd(transform(d, death_28d=0))
stopifnot(is.na(no_events$mortality$estimate), all(is.finite(no_events$overall$estimate)))
stopifnot(liberation_model(transform(x, index_imv_hours=24))$n == 0)
cat("Synthetic outcome models passed\n")
