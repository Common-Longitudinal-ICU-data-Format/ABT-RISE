# Outcome analysis and Compass crosswalk

## Rebuild and compare

Rebuild from step 01. Script 01 of R stops when File 1 or File 2 was made with another definitions version than its own (`SPEC_VERSION`, now `2027-01-02-rules-12`). Keep any prior analysis directory and reports separately. The original method is available at revision `0882f68`. Use a clean output directory for the new estimates. The analysis requires timezone-aware instants retained by step 01. Step 05 writes File 1, File 2 and the local interval file `imv_states.parquet`. All three contain individual-level data. Run only in an approved environment, and review aggregate outputs for disclosure before sharing.

Compare the same index hospitalization, IMV start, confirmed IMV runs and discharge with Compass v10. Compare File 2 `VFD_28` to Compass `vfd28`, and `VFD_28_deaths_only` to Compass `vfd28_hospice_free`. Compass can link encounters and include multiple episodes. Its native day screens and IMV preprocessing differ. Use its ABT-RISE study mode for SAT/SBT comparison on the step 02 timeline. Compare eligibility times, indeterminate days, both awakening indicators and the 2- and 5-minute breathing indicators. The signature rules are DEV-10 to DEV-28 in the [decision log](DECISION_LOG.md); `code/helper/trial_contract.py` holds the ones both projects share and is identical in Compass. Only eligible days enter each delivery denominator.

## Endpoint

The clock starts at index IMV initiation. Use the final confirmed exit from invasive ventilation through 672 elapsed hours, including ventilation via tracheostomy. A return through that instant cancels all prior time off IMV. An exit after discharge cannot confirm liberation. Unresolved ventilation scores zero. Require 48 consecutive hours off by the cutoff and compare before rounding. Credit the whole final interval in days. `VFD_28` is rounded to hundredths, as in Compass, and `VFD_28_linked` is exact. Exactly 48 hours earns 2 days. Liberation on elapsed day 27 earns zero. This is a local adaptation of [Yehya et al., Table 3](https://pmc.ncbi.nlm.nih.gov/articles/PMC6812447/#tbl3), which specifies more than 48 hours.

The common endpoint uses expired discharge at or before the cutoff for `death_28d`. A discharge to hospice counts as a death on the discharge date (DEV-23). Assign these patients zero, including after extubation. Ignore later deaths. After live discharge off IMV assume continued survival and freedom from IMV. Flag early live discharge and incomplete observation with `vfd_incomplete`. Score discharge on IMV zero. Missing or invalid stay boundaries, unrecognized dispositions or unconfirmed index ventilation have missing outcomes. The common endpoint cannot establish all-cause mortality after discharge.

The linked endpoint combines the expired discharge and the recorded death time. It is the outcome of the analysis plan and of the R models. An expired discharge is the death, at the discharge time. After a live discharge a recorded death counts, unless it lies more than 24 hours before that discharge or before the intubation. `death_time_conflict` flags these records and every other disagreement beyond 24 hours, and no hospitalization is dropped for one (D-49). Validate ascertainment at each site before interpreting differences. `days_to_death_linked` is the day of that death. Analysis 3 uses it (D-52).

A discharge to hospice counts as follows (rule 10 of the team document of 2026-12-23):

| Analysis | Discharge to hospice | Deaths only |
|---|---|---|
| A3, first extubation | Counts with the deaths (D-73): on the ventilator it is a competing event on the discharge date, and within 48 hours after the first extubation that extubation does not count. No count of deaths changes | Check `hospice_never`: censored on the ventilator, ignored after the extubation (`A3_outcome_checks_coefs.csv`) |
| A4, alive at 28 days and VFD-28 | A death on the discharge date, when within 28 days of intubation | Sensitivity: `*_deaths_only` columns, `A4_deaths_only_coefs.csv` |
| A5, mortality | An event at any time (`died_or_hospice`) | Sensitivity: `death_in_hosp`, `A5_mortality_deaths_only_coefs.csv` |

Any recorded death (`death_flag`) stays the third version of A5. `liberation_event` and the ventilation states count deaths only.

## Analysis 3: the end of the first ventilation

PI decisions of 2027-01-01 (D-73 to D-77). The outcome is the first extubation in the study hospital within 28 days that is not followed by death or by a discharge to hospice within 48 hours. Anything that makes it impossible is a competing event. Step 05 decides the ending of each hospitalization (`code/helper/first_extubation.py`) and writes it to File 2 as `A3_ending`, `A3_event` and `A3_time`, in days from the intubation.

| Ending (`A3_ending`) | Event | Time |
|---|---|---|
| `extubated` | The event | The extubation |
| `extubation, then death`; `extubation, then hospice` | Competing: the extubation does not count | The extubation |
| `died on ventilator` | Competing | The death |
| `hospice on ventilator` | Competing | The discharge |
| `tracheostomy` | Competing | The tracheostomy |
| `tracheostomy not charted`: left the hospital on the ventilator, not for an acute hospital or hospice | Competing | The discharge |
| `transferred on ventilator`: left for another acute hospital | Competing | The discharge |
| `end not charted`: the last ventilator record is more than 24 hours before the death or the discharge (D-45) | Censored | That record |
| `on ventilator at day 28`: whatever happened later | Censored | Day 28 |

The ending is empty when the discharge category does not close the stay and no extubation within 28 days is seen. A patient who leaves the hospital alive and has no recorded death is alive: `a3_death_records_<site>.csv` counts these patients and shows whether the site sees deaths after a discharge. The 48 hours look beyond day 28 for an extubation on day 27 or 28.

Two tables count the endings. `a3_endings_<site>.csv` from step 05 counts every hospitalization of the cohort, for the main rule and for 7 days. `A3_endings.csv` from script 345 counts the main rule for the hospitalizations that the R scripts keep, which all have a ventilator day. In R the third level of `event_fg` is `competing` (`episode_events()` in `code/helper/plan.R`).

The daily models take the same rule: an extubation that does not count is no event and ends the rows (`extub_live`, `ended_today`). Every other ending only ends the rows.

Four checks change one thing each, and the three models are fitted again on the same rows (`A3_outcome_checks_coefs.csv`, D-74):

| Check | What changes |
|---|---|
| `every_extubation` | Every extubation counts, whatever follows it (rules document of 2026-12-23) |
| `7d` | Death or hospice within 7 days of the extubation |
| `hospice_never` | A discharge to hospice never counts: censored on the ventilator, ignored after the extubation (the rule before D-73) |
| `transfers_censored` | Leaving for another acute hospital on the ventilator ends the follow-up |

The checks use the imputed copies of the main analysis. `transfers_censored` changes the Fine–Gray model only: in the daily models such a patient has no more rows under the main rule either, so these two models repeat the main ones.

A reintubation is not part of the outcome. `a3_reintubation_<site>.csv` describes it for every first extubation, and the model of final liberation in section 4.7 needs 48 hours off the ventilator.

## What the outcome models are for, and what to expect

PI decisions of 2027-01-01 (D-87 to D-89). The paper validates the EHR signature and moves away from the human flowsheet as a gold standard. The outcome models are there to show that patients who get a trial that the signature detects have the better outcomes that the SAT and SBT trials showed. They are a test of the signature: they do not estimate the effect of a trial. [reporting.md](reporting.md) has the reporting structure.

What the trials showed, and so what to expect:

| Outcome | What the trials showed | Analysis |
|---|---|---|
| Earlier extubation, and more ventilator-free days | The most consistent known effects of SAT and SBT. Paired SAT and SBT gave about 3 more days breathing without assistance in the ABC trial (Girard 2008, PMID 18191684) | A3, and the ventilator-free days of A4 |
| Shorter ICU stay | Consistent | A5, length of stay |
| Mortality | A benefit was seen mainly in that one trial, at one year. Mortality is a weak target | A5 mortality, and alive at 28 days in A4: secondary outcomes (D-89) |

Two additions to the outcome analysis are proposed, for the statistician's review on 2027-01-06. They replace no model of the plan. The statistician decides which analysis is the main one.

### The known-effect test of the daily model (section 3.K of script 345, D-87)

The daily models of the plan now adjust for trial eligibility (`SAT_eligible`, `SBT_eligible`, or each sensitivity's eligibility column via `ELIGIBLE_DAYS`) so delivery coefficients contrast delivered days against eligible non-delivered days rather than pooling ineligible days into the reference. Because a trial and extubation can still fall on the same day, a step-down made for an already-planned extubation can bias same-day associations upward.

The known-effect test fits the discrete-time model for one trial at a time: the same outcome (`extub_live`), the same covariates, the same hospital term and the same spline of the ventilator day. In every view the other trial is adjusted for (`other_trial`, `other_eligible`). The views are `KNOWN_EFFECT_VIEWS`, and `known_effect_days()` makes their rows, both in `code/helper/plan.R`.

| View | What it compares | Trials |
|---|---|---|
| `eligible_days` | Only days eligible for that trial: a day with a trial against an eligible day without one | SBT, SAT |
| `held_30min` | Eligible days where the SBT held at least 30 minutes vs no SBT; shorter SBTs (`<30` min) are adjusted via a separate `excluded_sbt` indicator rather than folded into the `no SBT` reference | SBT |
| `not_cut_short` | Eligible days where an SBT was not cut short by ventilation end (`SBT_ended_with_ventilation == 0`) vs no SBT; cut-short SBTs are adjusted via a separate `excluded_sbt` indicator rather than folded into the `no SBT` reference | SBT |
| `sbt_breakdown` | Four-level non-overlapping breakdown against `no SBT`: `SBT_held_30min` (`>=30` min), `SBT_short_not_cut_short` (`<30` min, not cut short), and `SBT_cut_short` (ended with ventilation before 30 min) | SBT |
| `day_before` | Exploratory lagged view: the trial of the consecutive prior day (`vent_day - lag(vent_day) == 1`), on days whose prior day was eligible. Prior-day covariates move back one day too so they remain measured before the trial | SBT, SAT |

How to read it. Read `eligible_days` together with `sbt_breakdown`, `held_30min`, and `not_cut_short`. Because shorter and cut-short SBTs are separated from the `no SBT` reference rather than folded into it, `SBT_held_30min` and `SBT_short_not_cut_short` isolate trials that were not cut short by a rapid planned extubation without contaminating the untreated reference group. An association that persists in `held_30min` and `not_cut_short` is not explained by brief pre-extubation step-downs. Treat `day_before` as **exploratory only**: patients whose same-day trial leads to extubation leave the risk set that day, so lagging selects patients who remained ventilated after a trial (depletion of susceptibles). Under unmeasured readiness, this selection can attenuate or invert the lagged OR even for a genuinely beneficial trial; a null or inverse `day_before` OR does **not** invalidate the signature. It is still an association of one day's trial, not the causal effect of a trial.

### The episode models from the landmark (section 5.L of script 345, D-88)

The episode models of the plan are the Fine–Gray model of A3, alive at 28 days and ventilator-free days in A4, and ICU stay and death or hospice in A5. Their exposure is the share of eligible days with a trial over the whole first ventilation (`SAT_prop_final_primary`, `SBT_prop_final_2min`). That share is known only when the ventilation is over, and it is lower the longer the ventilation lasts. The exposure is computed from the follow-up it is meant to predict: immortal time (Hernán 2016, PMID 27237061; Dafni 2011, PMID 21586725). It biases toward the expected result.

Section 5.L fits the same five models, with the same covariates at time zero and the same imputed copies, on the patients still on the first ventilation at the landmark (`analysis_files.landmark_hours`, 48 hours after intubation). The trials are counted up to the landmark only (the `*_landmark` columns of File 2). For Fine–Gray the clock starts at the landmark (`at_landmark()` in `code/helper/outcomes.R`). Two more covariates, `no_sat` and `no_sbt`, mark patients without an eligible day before the landmark. It is proposed as the main episode analysis.

Its limits:

- It has fewer patients and events.
- It says nothing about what trials in the first 48 hours do for patients who left the ventilator before the landmark.
- Ventilator-free days are still counted from intubation. The ICU stay counts from the landmark (D-94).

The simpler landmark sensitivity of section 4.7 was there before and is unchanged: a mean difference in ventilator-free days and a Fine–Gray model of final liberation, adjusted for age, sex and comorbidity only.

### Mortality is a secondary outcome (D-89)

The death or hospice model of A5 and part 1 of A4, alive at 28 days, are reported as secondary. The trials do not support mortality as a reliable known effect. The main known effects are extubation and ventilator-free days. No code changes: labels and text only.

### Output of the additions

| File | Section | What it holds |
|---|---|---|
| `A3_tte_outcomes/models/A3_known_effect_tests.csv` | 3.K | Nine rows: seven for the SBT (`eligible_days`, `held_30min`, `not_cut_short`, three `sbt_breakdown` levels, `day_before`) and two for the SAT (`eligible_days`, `day_before`) |
| `A3_tte_outcomes/models/A3_discordant_validity_coefs.csv` | 3.M | Four-group signature-vs-flowsheet daily models (`sig_only`, `fs_only`, `both` vs `neither`) and paired single-source models on identical rows across qualifying hospital-years (`primary` 50%+10% and `10pct` 10%+10% gates) |
| `A3_tte_outcomes/models/A3_discordant_cell_counts.csv` | 3.M | Disclosure-protected day, event, and hospitalization counts across the four discordant groups by trial and gate |
| `A5_mort_outcomes/models/A345_landmark_coefs.csv` | 5.L | The coefficients of the five episode models from the 48-hour landmark (complete calendar-day trial windows only) |

### Files that can be added up across sites (D-91)

Percentiles of the sites cannot be combined, so two files hold counts: `A4_VFD_outcomes/models/A4_vfd_counts.csv` has the hospitalizations per range of ventilator-free days, and `A5_mort_outcomes/models/A5_los_counts.csv` those per range of ICU stay, both by delivery group. A range is one day or more: a site merges neighbouring days until each range has 11 patients, and stays above 30 days are one range (D-95). [changes-r.md](changes-r.md), section 2.12, has the other three files.

## Statistical interpretation

The analysis plan v8 (SBTSAP_Analysis_Plan_v8.xlsx, 2026-12-08) decides the models. The PI confirmed this on 2026-12-30. The R scripts were corrected to the plan's text on 2026-12-31 (D-53). What the plan asks for and the scripts lacked was added the same day (D-54): covariates at time zero, ICU type, multiple imputation and the records for pooling. A review of that code led to D-55. Section 4.7 of `ABTRISE_345_outcomes_c.R` adds sensitivity analyses that the plan does not list. None of them replaces a model of the plan. Sections 3.K and 5.L are the two proposed additions of 2027-01-01 (D-87, D-88), described above. They replace no model of the plan either, and the statistician decides which analysis is the main one.

| Analysis | Primary, as in the plan | Added sensitivities (section 4.7) |
|---|---|---|
| A3 time to extubation | Discrete-time logistic regression and Fine–Gray, co-primary. Cause-specific Cox, secondary. | Fine–Gray model of final sustained liberation after the landmark |
| A4 VFD-28 | Two-part model: mixed logistic regression for alive at 28 days, then mixed negative binomial regression of VFD-28 among survivors | Adjusted mean difference in days in all patients and in survivors, with mortality odds. The same on the Compass endpoint, in the landmark cohort, and with S1 and S2 below, the only other definitions counted over the same 28 days |
| A5 index ICU admission LOS, and in-hospital death or hospice discharge | Zero-truncated negative binomial and mixed logistic regression | None in section 4.7. Deaths in hospital only, and any recorded death |

Since 2027-01-01 the mortality model of A5 and part 1 of A4, alive at 28 days, are reported as secondary outcomes (D-89). The models are as in the plan.

### Sensitivity definitions of the trials

S1 and S2 are in the plan. S3 to S8 come from the team document of 2026-12-23 (D-57), S9 from a PI decision of 2026-12-31 (D-63), S10 and S11 from the team meeting of 2026-11-18 and a PI decision of 2027-01-01 (D-67, D-72), and S12, S13 and S14 from PI decisions of 2027-01-01 (D-82, D-83, D-84). File 1 holds a daily column for each and File 2 the proportion of its eligible days. Step 03 or 04 makes each one with the same functions and one thing changed.

| Label | What changes | File 1 | Used in | Name in A2 |
|---|---|---|---|---|
| S1 | SAT: sedatives off, opioids not considered | `SAT_delivered_modified` | A2 to A5 | 2S1 |
| S2 | SBT of 5 minutes | `SBT_delivered_5min` | A2 to A5 | 2S2 |
| S3 | SAT: dexmedetomidine must stop like every other sedative, and alone it makes a day eligible. In the main rule it may keep running (D-78) | `SAT_delivered_dex_off` | A2 to A5 | 2S7 |
| S4 | SBT of at least 30 minutes | `SBT_delivered_30min` | A2 to A5 | 2S8 |
| S5 | 5 hours of eligibility instead of 6, both trials. A trial can then start from 03:00 on, not 04:00 | `SAT_delivered_primary_5h`, `SBT_delivered_2min_5h` | A2 to A5 | 2S9 (SAT), 2S10 (SBT) |
| S6 | S1 on days with a sedative running in the night | `SAT_delivered_modified_sedative` | A2 to A5 | 2S11 |
| S7 | A setting that was never charted passes, as in the Excel | `SBT_delivered_2min_missing_ok` | A2 to A5 | 2S12 |
| S8 | SAT: an extubation within 30 minutes after the stop counts as delivered | `SAT_delivered_or_extubated` | A rate only, in `delivery_rates_by_hospital.csv` (D-76) | None |
| S9 | A paralytic without a charted stop counts as off 24 hours after its last entry, both trials. Without this limit, eligibility stays unknown until the next entry | `SAT_delivered_primary_paralytic_24h`, `SBT_delivered_2min_paralytic_24h` | A2 to A5 | 2S13 (SAT), 2S14 (SBT) |
| S10 | A trial needs a PEEP of at most 5, also on CPAP, or a T-piece. The eligible days are those of the main rule, and a day whose only trial ran at a PEEP of 6 to 8 stays in, without a trial | `SBT_delivered_2min_trial_peep5` | A2 to A5 | 2S15 |
| S11 | The night needs a PEEP of at most 5 in place of 8. The trial is that of the main rule | `SBT_delivered_2min_night_peep5` | A2 to A5 | 2S16 |
| S12 | The six eligible hours of the night are added up. The main rule needs them in a row (D-81, D-82) | `SAT_delivered_primary_added_up`, `SBT_delivered_2min_added_up` | A2 to A5 | 2S17 (SAT), 2S18 (SBT) |
| S13 | Every running dose, of every drug, is carried for 6 hours without a newer entry, both trials. The main rule carries it for 12 hours (D-83) | `SAT_delivered_primary_carry_6h`, `SBT_delivered_2min_carry_6h` | A2 to A5 | 2S19 (SAT), 2S20 (SBT) |
| S14 | A vasopressor limit of 0.1 mcg/kg/min of norepinephrine equivalents for the SBT screen, in place of 0.2. SBT only (D-84) | `SBT_delivered_2min_nee_01` | A2 to A5 | 2S21 |

In Analysis 3 the discrete-time model runs S1 to S7 and S9 to S14. The Cox and Fine–Gray models use the primary definitions only. Analyses 4 and 5 run them in both of their models. The lists are `DAY_ALTERNATIVES` and `EPISODE_ALTERNATIVES` in `code/helper/plan.R`, and `OTHER_DEFINITIONS` in `ABTRISE_02_criterion_c.R`.

S8 has no model: the extubation would be part of the exposure and of the outcome at once, and it drives the ventilator-free days and the stay.

For S12, two tables from Python count the ventilator days that are eligible by one rule and not by the other: `sat_eligibility_hours_<site>.csv` and `sbt_eligibility_hours_<site>.csv` (D-82).

S13 is built from a second table of step 02, `output/intermediate_phi/wide_dataset_carry_6h.parquet`, which is row-level and never shared. For the SBT screen, a vasopressor whose dose has lapsed no longer counts as running, so with 6 hours some days pass the vasopressor screen sooner. For the SAT, a sedative that has lapsed no longer counts as running, so fewer days are eligible. `dose_entry_gaps_<site>.csv` shows how often the running doses of a site go 6, 12 and 24 hours without a newer entry (D-83).

In S14 the SAT keeps its primary definition. The limit of 0.2 of the main rule says who could be considered for weaning, and 0.1 is nearer to who is safe to extubate (D-84).

The main SBT definition needs 2 minutes: the trial started. S4 needs 30 minutes: the trial held. `sbt_started_trials_<site>.csv` from step 04 counts the started trials per hospital by how they went on: `n_held_30min`; `n_ended_with_ventilation`, where the first ventilation ended, for most by an extubation, before the trial reached 30 minutes, so the trial was cut short and did not fail; and `n_not_sustained`, started, not sustained to 30 minutes, with the patient still on the ventilator. No trial is called "failed" (D-85).

An SBT day is unknown when FiO2, PEEP or SpO2 was never charted, the ventilator was in the mode category Other, whose support and PEEP cannot be read (D-71), or a vasopressor ran at an unknown dose, and nothing else fails (`SBT_elig_unknown`, DEV-19 and DEV-25). An SAT or SBT day is also unknown when the entries of a paralytic ended without a charted stop (`SAT_elig_unknown`, `SBT_elig_unknown`, DEV-27). Such a day is left out of the eligible days, and is not counted as ineligible. The discrete-time and Cox models leave it out when either mark is set, because "no trial" would be a guess. `A3_days_left_out.csv` gives the numbers per hospital. S3, S5, S6, S7, S9 and S11 to S14 have other eligible days, so they leave out their own unknown days (`UNKNOWN_DAYS` in `code/helper/plan.R`):

| Label | SAT mark | SBT mark |
|---|---|---|
| S3 | `SAT_elig_unknown_dex_off` | `SBT_elig_unknown` |
| S5 | `SAT_elig_unknown_5h` | `SBT_elig_unknown_5h` |
| S6 | `SAT_elig_unknown_sedative` | `SBT_elig_unknown` |
| S7 | `SAT_elig_unknown` | `SBT_elig_unknown_missing_ok` |
| S9 | `SAT_elig_unknown_paralytic_24h` | `SBT_elig_unknown_paralytic_24h` |
| S11 | `SAT_elig_unknown` | `SBT_elig_unknown_night_peep5` |
| S12 | `SAT_elig_unknown_added_up` | `SBT_elig_unknown_added_up` |
| S13 | `SAT_elig_unknown_carry_6h` | `SBT_elig_unknown_carry_6h` |
| S14 | `SAT_elig_unknown` | `SBT_elig_unknown_nee_01` |

S1, S2, S4 and S10 keep the eligible days of the main rule, and so its two marks.

### Which flowsheet days count

Analysis 2 and the hospital agreement of Analysis 6 use only hospital-years in which at least 50% of the hospitalizations have any field of the trial charted, and at least 10% of the hospitalizations with an eligible day have a delivery field charted on an eligible day, with any answer (D-100, updated 2027-01-01): a hospital that charts only screens or stray delivery entries says nothing about delivery. 2S22 and 2S23 use 10% overall charting in place of 50% while keeping the 10% eligible-hospitalization delivery floor. A hospitalization without a hospital belongs to no hospital-year and is left out, unless the site names no hospital at all. `flowsheet_documented_years.csv` gives the years, hospitalizations, eligible days and trials that stay, beside all of them. The awakening summary uses only interruptions with a charted RASS. A RASS after the end of the first ventilation does not count, because it does not show that the interruption woke a ventilated patient. Patients extubated within 4 hours before waking up was charted are a group of their own (`awakening_group`, DEV-28).

Covariates of the plan's models: age, sex, Charlson score and type of the index ICU (medical is the reference) in all of A3 to A5. The day-level models add the values of the prior day. Fine–Gray, A4 and A5 add the values at time zero, the calendar day of the intubation: SOFA, FiO2, PEEP, any vasopressor and any sedation. A vasopressor counts when it was running at any charted row of the day (`vaso_prior`), as sedation does, because the daily median `NEE_prior` is 0 after a short course. Averages over the whole ventilation can be changed by the trials themselves, so they moved to a sensitivity (`A345_episode_means_sensitivity_coefs.csv`).

Missing covariates are imputed 20 times and the fits are pooled with Rubin's rules. The copies of a model are fitted at the same time, in as many R processes as the cores and the memory of the machine allow (`cores_to_use()` in `code/helper/models.R`). The environment variable `ABTRISE_CORES` sets the number, and Windows uses one. Exposures and outcomes help to predict them and are never filled themselves. The day after the intubation takes the same filled values as time zero. The daily rows are imputed one by one. The mean of the patient's other days is a predictor and stands in for the dependence between days. A survival time predicts through the event and its cumulative hazards. Complete rows are the sensitivity (`A345_complete_case_coefs.csv`, `A6_complete_case_coefs.csv`). A covariate that a site cannot estimate (not recorded, one value, fewer than 10 patients in one group, or determined by the others) is dropped, and listed with the reason in `covariate_checks_a345.csv` and `covariate_checks_a6.csv`. `model_specs_*.csv` states what each model used, and `model_vcov_*.csv` holds its covariance on the log scale. `status` in `model_specs_*.csv` says whether the model was fitted. It is only when every copy converged to finite estimates: an average over the copies that could be fitted would be a selection. `n_copies_fitted` counts those copies. When nobody in one group of a 0/1 covariate has the event, its coefficient is infinite. The rows of that group then stay in the model with a fixed effect that makes the event impossible, which gives the other terms the estimates and standard errors of the full model. `not_estimable` names the terms without an estimate and `n_rows_certain` counts these rows, and `exposures_estimated` names the exposures that have an estimate. `hospital_variance` is the variance of the hospital effects on the log scale, for Cox the variance of the gamma frailty. `hospital_icc` is given for the mixed logistic models. The coordinating center pools only models with the same specification, so it compares `exposures_estimated`, `covariates_used` and `reference_levels` too.

Two 28-day endpoints leave step 05. The plan's models use the linked one: death within 28 days of intubation, at an expired discharge or by the recorded death time after a live discharge. The disposition endpoint (expired discharge only) is the one shared with Compass and is a sensitivity. The plan's count model needs whole days, so R models the number of complete ventilator-free days, `floor(VFD_28_linked)`. That column is not rounded, so 2 days, 23 hours and 59 minutes give 2 complete days.

The landmark is `analysis_files.landmark_hours`, 48 hours (D-48). The plan proposes 24 and lists it as open. Eligibility needs six night hours, so a patient intubated after midnight has no opportunity before 24 hours. The landmark cohort holds patients on the index ventilation and under follow-up at the landmark, and counts eligibility and confirmed delivery up to it only. A landmark removes exposure that follows the outcome. It also excludes early events and compares patients treated by the landmark with those treated later or never, which pulls estimates toward no difference. Section 5.L fits the plan's own episode models from the same landmark (D-88, above).

The added mean-difference models adjust for age, sex and Charlson score, with indicators for no SAT and no SBT opportunity. The mortality models beside them go through the same checks as the models of the plan, so an infinite odds ratio is reported as not estimable. They use hospital-clustered HC1 covariance with t limits on the number of hospitals minus one, or HC3 for a single hospital. Each coefficient compares 0 with 100% delivery on eligible days. Residual confounding, unequal opportunity and reverse timing limit every model here to associations.

For the descriptive multistate sensitivity, the [Aalen–Johansen approach](https://pubmed.ncbi.nlm.nih.gov/40315144/) allows transitions between IMV and off IMV, with death absorbing. Follow observed device states up to discharge or day 28. Live discharge censors this analysis and can be informative. See also the [2025 methods comparison](https://pmc.ncbi.nlm.nih.gov/articles/PMC12180158/), which found that the count part of hurdle and zero-inflated negative binomial models rejected too rarely and recommended a multistate model. The statistician should check the fit of the negative binomial part: VFD-28 among survivors is left-skewed.

The limits of the A6 risk-adjusted rates hold for the given reference rate: they carry the uncertainty of the hospital effect, not of the rate itself.

Points that the plan lists as open. The statistician advises, and the PI decides: the clock for the day-level models (ordinal ventilator day or elapsed days), the reference patient and risk-standardized rates in A6, and how finer ICU types map to the plan's five (D-54).

## Synthetic checks

Run `uv run --frozen python -m pytest tests`, `Rscript tests/test_outcomes.R` and `Rscript tests/test_models.R` from this repository. `test_outcomes.R` checks the definitions of the plan, the flowsheet references and the added sensitivities on synthetic patients, and that the four analysis scripts parse and still hold the plan's models. It also checks the rows of each view of the known-effect test (D-87) and the patients, trials and clock of the landmark models (D-88). `test_models.R` checks imputation, covariate checks, fitting, pooling and the number of R processes. Neither runs the four scripts, which need a File 1 and File 2.

Runs of the whole pipeline on the synthetic CLIF release, on 2027-01-01 and with the rules of that date:

- Steps 01 to 05 ran end to end, and the four R scripts then ran to their end on those files. For that run the 100 hospitals of the release, about ten patients each, were grouped into 4, because a mixed model with 100 such hospitals takes minutes for each imputed copy. It used 2 imputed copies and 2 of the other trial definitions in Analysis 3.
- After S12 was added, the same run was repeated with S1 and S12 in Analysis 3, and again ran to its end. That data has no flowsheet entries, so Analysis 2 was skipped there: its lines 2S17 and 2S18 have not run on data.
- After S13, S14 and sections 3.K and 5.L were added, the same run was repeated with S1 and S14 in Analysis 3, and again ran to its end. All six fits of the known-effect test and all five models from the landmark were fitted. Analysis 2 was skipped again, so its lines 2S19 to 2S21 have not run on data.
- A run with 20 copies and every definition that Analysis 3 then ran, S1 to S7 and S9 to S11, passed all models up to the first outcome check of section 3.C, where it found an error that is corrected.

These runs found errors that the unit tests had not, so run the whole pipeline on synthetic data after a change. For a direct implementation comparison, see the Compass audit guide. These checks do not validate discrimination, chart documentation or clinical effects.
