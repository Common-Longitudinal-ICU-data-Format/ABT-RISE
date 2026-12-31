# Note for the statistician: what changed on 2026-12-30 and 2026-12-31, and why

This covers the pull request [ABT-RISE #6](https://github.com/Common-Longitudinal-ICU-data-Format/ABT-RISE/pull/6) and its companion in CLIF Compass. Nothing here was run on patient data. The pull request waits for your review.

## The short version

Your analysis plan v8 (the Excel file) decides the models, and it is the only specification we worked from. The R scripts in the repository were older than the plan. On 2026-12-31 we corrected what gave a wrong number and wrote what was missing, so the scripts now follow the plan text, except for the two items in section 4 that are not written and the choices listed in section 5. To do this, the model part of `ABTRISE_345_outcomes_c.R` and of `ABTRISE_06_benchmarking_c.R` was rewritten: every model of the plan now goes through one function, `fit_model()` in `code/helper/models.R`. The added sensitivities of section 3 are fitted separately. **Please review these scripts as new code.** Section 5 lists each change.

What also changed is the outcome definition (VFD-28), four rules of the SAT and SBT signatures, and how two death sources are combined (section 2).

## 1. What stays exactly as in your plan

| Item | Status |
|---|---|
| A3: discrete-time logistic regression and Fine–Gray, co-primary; cause-specific Cox, secondary | Same models. Event coding, covariates and missing data now as in the plan (section 5) |
| A4: two-part model, mixed logistic for alive at 28 days and mixed negative binomial for VFD-28 among survivors | Same models. Covariates and missing data now as in the plan (section 5) |
| A5: zero-truncated negative binomial for ICU stay, mixed logistic for mortality | Same models. The response is in-hospital death. Covariates and missing data now as in the plan (section 5) |
| Flowsheet label: 1 for a charted delivery, 0 otherwise, on every ventilator day; charted days only as sensitivity (2S5, 2S6) | Unchanged |
| FiO2, PEEP or SpO2 not charted passes | Unchanged |

## 2. What changed, and the evidence

| Change | Before | Now | Why |
|---|---|---|---|
| VFD-28 (DEV-15) | 28 minus the calendar days with any ventilation (the plan: 28 minus the time to the first extubation). Zero for any recorded death, also after day 28 | Days from the final liberation to day 28. The liberation must last at least 48 hours by day 28, and a reintubation resets it. Zero only for a death within 28 days | Adapted from Yehya 2019, which asks for more than 48 hours. Matches CLIF Compass, so the paper and the dashboard report the same number |
| 28-day death (D-49) | Any recorded death | Death within 28 days of intubation, from two sources combined: an expired discharge, or a recorded death time. A recorded death more than 24 hours before a live discharge, or before the intubation, is ignored. Nobody is dropped | Your plan's definition. Death records are incomplete and disagree between sources (Wang 2026), and a composite is closer to the truth (Curtis 2018). `death_time_conflict` counts the disagreements per site |
| Sedatives for an SAT (DEV-17) | Propofol, lorazepam, midazolam | Also ketamine and dexmedetomidine: every continuous sedative must stop | The trials interrupted all sedative infusions (Kress 2000, Girard 2008). The one chart-validated EHR phenotype counts both drugs as sedatives (King 2026) |
| How long a charted dose runs (DEV-18) | Until the next entry, without limit | 12 hours. After that the infusion is taken as stopped, at a time nobody charted. That moment is never read as a stop, so it cannot make an SAT. A stop charted later counts from the time it was charted | Stops are often not charted (King 2026). No published standard gives the hours. 12 covers charting once per shift, and step 02 now writes `dose_entry_gaps.csv` so each site can check it |
| A vasopressor dose that could not be converted (DEV-19) | The night failed the hemodynamic check | The SBT day is indeterminate (`is_indeterminate`), a third category. R still reads it as not eligible, so no model changes | Shinkins 2013 recommends reporting inconclusive results explicitly instead of folding them into positive or negative |
| Full support before an SBT (DEV-20) | The row just before the switch | 60 unbroken minutes | A brief return to a controlled mode for suctioning or transport is not the start of a trial. No study sets this threshold. One hour is the period of rest on the ventilator tested in a randomized trial (Fernandez 2017), which we use by analogy |

DEV-17, DEV-18 and DEV-20 each have a one-line setting that returns to the plan's rule, listed in `docs/DECISION_LOG.md`. DEV-19 needs a code change.

One covariate follows from DEV-17: `sedation_prior`, and so `sedation_mean`, now also counts ketamine and dexmedetomidine. The plan names propofol, benzodiazepines, opioids and paralytics. `sedation_24h` already counted all sedatives, so the two would not have matched.

## 3. Added sensitivity analyses (section 4.7 of the outcome script)

None of these replaces a model of the plan. They are in `code/helper/outcomes.R`.

- Adjusted mean difference in VFD-28 in days, in all patients and in survivors, with mortality odds. Hospital-clustered HC1 errors.
- The same on the endpoint shared with Compass (expired discharge only).
- A landmark cohort at 48 hours (`analysis_files.landmark_hours`). Your plan proposes 24 and lists it as open. Eligibility needs five night hours, so a patient intubated after midnight has no opportunity before 24 hours. The landmark time should be fixed beforehand on clinical grounds (Dafni 2011). A landmark also pulls estimates toward no difference and loses power, and a time-dependent regression is sturdier (Wan 2026). Your day-level model is that regression, so the landmark stays a sensitivity.
- Daily probabilities of being on IMV, off IMV or dead, with returns to IMV (Aalen–Johansen).

## 4. What we need from you

1. **Negative binomial for survivor VFDs.** Survivors' VFDs are left-skewed (most are near 20 to 27). Lo 2025 notes a negative binomial fits that poorly and used a beta-binomial. A 2025 simulation found the count part of hurdle negative binomial models rejected too rarely (2.5% at a nominal 5%) and recommended a multistate model (Renard Triché 2025). Please check the fit. Modeling ventilator days among survivors instead would keep your two-part structure with a shape the model suits.
2. **Whole days.** The setup script takes `floor()` of the exact VFD-28 for your count model, because `nbinom2` warns on non-integer counts. Is that the rounding you want?
3. **The reference "Hajage, NEJM Evidence 2025".** PubMed lists no article by Hajage in NEJM Evidence. Hajage 2025 is in AJRCCM and is about multistate models. Which paper did you mean?
4. **Review of the new code.** Does it do what you meant? The choices the plan leaves open are in the table "Added on 2026-12-31" in section 5.
5. **ICU type.** The plan names medical, surgical, general, neuro and cardiac units. CLIF 2.1 has finer types. We count mixed neurological and neurosurgical units as neuro, cardiothoracic units as cardiac, and everything else as other. Each site's coding is in `icu_type_coding.csv`. Is that right?
6. **Two items not written.** Risk-standardized rates in A6, because the plan marks the choice as undecided. `derived_qc_daylevel.csv`, because the plan says the check needs revising. Please tell us what you want.
7. **Imputation.** The daily rows are imputed one by one, with the mean of the patient's other days as a predictor (Grund 2026). An imputation with patients as a level would be stricter and much slower. Is this enough? For the survival models, an imputation built around the model itself (`smcfcs`) does better when effects are large (Bonneville 2022). Do you want it?
8. **Infinite coefficients.** When nobody in a group has the event, we fix the infinite coefficient of that group and estimate the rest (D-55). Is that right, or do you prefer a penalized model (Firth)? For a covariate, our way gives the SAT and SBT estimates of the full model. When SAT or SBT itself has such a group, its estimate stays empty here, and Firth's method would give one.
9. **Frailty.** The cause-specific Cox model uses `frailty()` of `survival`, because the plan asks for a gamma frailty. Its help page says that `coxme` has superseded it, but `coxme` has normal effects only. Do you want to keep the gamma frailty?
10. **Specification version.** It is now `2026-12-31`. Please set `EXPECTED_SPEC_VERSION` in the coordinating center script to it. The definitions changed, so do not pool these results with ones made under 2026-12-08.
11. **Your reading script.** The coefficient files have new columns: `log_estimate`, `warnings` and `n`. A covariate without a finite estimate has an empty row. `hospital_variance` and `hospital_icc` are new too. The columns `effect` and `group` are gone. `std.error` is on the log scale in every file.

## 5. What changed in the R scripts

### Corrected on 2026-12-31, after the audit

| Where | Before | Now, as in the plan |
|---|---|---|
| A4 and A5, all models | Age, sex and CCI were required to enter the data set but were missing from the formulas | In the formulas, also in the sensitivities and under age 65 |
| A3, live extubation | Any extubation was the event | An extubation with death before it or within 12 hours after it is a terminal extubation. Fine–Gray counts it as death, the day-level models censor it |
| A3 Fine–Gray, after day 28 | An extubation or a death after day 28 was moved to day 28 and counted | Censored at day 28 |
| A3, day of death | `days_to_death == vent_day`, a fraction against a whole number, so no death ever matched | `vent_day - 1 < days_to_death_linked <= vent_day` |
| A3, time of death | The recorded time, also when it lies before the intubation | The linked death of D-49 (`days_to_death_linked`, new in File 2) |
| A3 Fine–Gray, hospital | `crr()` read `cluster(hospital_id)` as a covariate, the hospital number | No hospital term |
| A3, cumulative incidence files | Held the regression coefficients | Aalen–Johansen estimate for each whole day, 0 to 28 (`survfit`, the same estimate as `cuminc`, which stops when nobody died) |
| A5 mortality | Any recorded death, under the title in-hospital mortality | `death_in_hosp`. Any recorded death goes to `A5_mortality_anydeath_coefs.csv` |
| Table 1 | "Extubated within 28d" held any extubation, "In-hospital death" any recorded death | Each row holds what its label says |
| A6, risk-adjusted rate | For a patient with age, FiO2 and PEEP of 0 | For a patient at the site medians (`ref_rate`) |
| A6, percent male | Always 0: it looked for `M`, the data say `Male` | Correct share |
| A6, funnel center and ranking line | Unweighted mean of the hospital rates | Pooled rate |
| A2, confidence intervals | Computed below 20 days or 5 hospitalizations, although the script says they are not | Empty, with the reason in `bootstrap_note` |

Points for you that we did not change:

- **Exposure after the outcome.** The A4 and A5 delivery proportions use the whole ventilation, so they include days after day 28 (A4) and after the ICU stay (A5). `SAT_prop_final_primary_28d` and its siblings are in File 2.
- **Patient ICC in A6.** It is 1 when each patient has one day, so it does not measure what its name says.
- **A6 hospital agreement (CCC).** A hospital that never charts a trial enters with a flowsheet rate of 0, because the label is 0 and never empty.
- **Small groups.** Some shared files have a row for a hospital and age group with a single patient. The plan has no minimum group size. The PI needs to set one.

### Added on 2026-12-31, from the plan (D-54)

| Part of the plan | What the scripts do | Choice we made |
|---|---|---|
| Covariates at time zero | Fine–Gray, A4 and A5 adjust for SOFA, FiO2, PEEP, any vasopressor and any sedation on the calendar day of the intubation. Averages over the ventilation are a sensitivity | None |
| ICU type | 0/1 indicators in A3, A4 and A5, medical as reference. In A6 a second version of each model has them | See question 5 above |
| Missing covariates | Multiple imputation (`mice`), pooled with Rubin's rules. Complete rows are a sensitivity | 20 copies. Exposures and outcomes predict the covariates and are never filled |
| Covariate checks | A covariate that a site cannot estimate is dropped and listed with the reason. The variance inflation factor is reported | None |
| A2 sensitivities | 2S3 and 2S4 (delivered or screened) for internal quality control, 2S5 and 2S6 (days with a delivery field charted), coverage per hospital, and several trials on one day | None |
| Awakening after an SAT | Awake within 4 hours, and time to a RASS of 0 or higher and to the restart of sedation, with death competing | Reported at 1, 2, 4, 8, 12 and 24 hours |
| A6 | Pooled hospital effects, reference profile | Site medians, or the more common category |
| Records for pooling | `model_specs_*.csv`, `covariate_checks_*.csv` and `model_vcov_*.csv` | Covariances on the log scale |
| Multiple trials on a day, screens | File 1 has the number of delivery times and whether a screen was charted. The number of trials found is a lower limit, because the signature sees at most one a day | None |
| Diagnostics | Deaths around day 28, covariate summaries and quality flags, Table 1b as standardized differences, and the number of patients in each model | None |

### Corrected after a review of the new code (D-55)

| Where | Now | Why |
|---|---|---|
| A3, live extubation | Uses `extubation_day`, new in File 1. The plan's `extubated` is unchanged | `extubated` is 0 when the patient dies later on the same date. A patient extubated at 08:00 who dies at 23:00 is a live extubation by the 12-hour rule |
| Vasopressor covariate | A vasopressor running at any charted row of the day, as step 05 does for sedation (`vaso_prior`, `vaso_mean`, new in the files) | `NEE_prior` is a median. It is 0 when a vasopressor ran for less than half of the day |
| Sex | Any value other than Female or Male (F, M) is missing and is imputed. 0/1 stops the script, because the plan does not say which is male | A third group of a few patients cannot be estimated |
| Flowsheet gate in A2 | A site is in when a delivery field was charted on an eligible day | A site that charts only "No" was left out |
| A 0/1 covariate, sex or ICU type with a group in which nobody has the event | All rows stay. The rows of that group get a fixed effect that makes the event impossible, and the coefficient is reported as not estimable. So is any other term that the remaining rows cannot tell apart | The coefficient is infinite, and the model still reported numbers. The other terms keep the estimates and standard errors of the full model (Heinze 2002; Correia 2026): less than 0.02 standard errors apart in 480 simulated data sets over all kinds of model. Dropping the covariate can bias the others (Köll 2021). Leaving out the rows, as Stata's [`logit`](https://stata.com/manuals/rlogit.pdf) does, is exact in a plain logistic or Cox model (Kolassa 2023), but not in Fine–Gray, with the spline of the days, or in quasi-Poisson. A penalized model (Heinze 2001, 2002) is the alternative, see question 8 |
| Convergence | An imputed copy counts only when its fit converged to finite estimates. An effect of more than e^10 over the range of a term counts as infinite. `status` says fitted, fitted on some copies, or not fitted. A `glmer` fit that only misses the gradient limit counts when two optimizers agree | Before, only errors were caught. The authors of `lme4` call the agreement of optimizers [the gold standard](https://lme4.github.io/lme4/reference/convergence.html) for such a warning |
| Imputation of a day | Uses the mean of the patient's other days | The mean included the day's own value, which gives biased imputations (Grund 2026). In 200 simulated data sets with a true coefficient of -0.50, the average estimate moved from -0.475 to -0.501, and the 95% intervals held the true value in 96% instead of 90% |
| Survival time in the imputation | The event and the cumulative hazards of extubation and of death (Nelson–Aalen) | Recommended over the time itself (White 2009; Bonneville 2022). In our simulation it made no difference |
| Patient-only sensitivities of VFD-28 and ICU stay | `glm.nb` again. Quasi-Poisson on all copies where it fails or finds no dispersion | The plan's estimator and fallback, which the rewrite had replaced. Quasi-Poisson is a [usual choice](https://bbolker.github.io/mm_iowa2024/notes/troubleshooting.html) for counts without extra spread. Survivors' VFDs often have no extra spread, so expect the fallback there, see question 1 |

Three technical points. Fine–Gray calls `cmprsk::crr` directly, the function behind `tidycmprsk::crr`, because `tidycmprsk` always stops after 10 steps. The estimates are the same. In the mixed logistic models each number is divided by its standard deviation during the fit, because `glmer` did not converge well otherwise. The reported coefficients are per original unit. A model that cannot be fitted now leaves empty estimates and the reason in `warnings`, and the script goes on.

### Changed on 2026-12-30, in the setup script

- `VFD_28` and `death_28d` are set from the linked endpoint, with `floor()` for the count model. The disposition values stay available as `VFD_28_disposition` and `death_28d_disposition`. `alive_28d` and `survivor_28d` now mean alive at day 28 by `death_28d`. Before, they used `death_flag`, any recorded death.
- A vasopressor at a dose that is not known counts as a vasopressor in the `NEE_prior` and `NEE_mean` recodes. Before, it read as no vasopressor.
- Delivery by ventilator day uses eligible days as its denominator, and the line styles of the 2-minute and 5-minute SBT in that figure were swapped.

## 6. How it was checked

- 299 Python tests, `Rscript tests/test_outcomes.R` and `Rscript tests/test_models.R` pass on synthetic patients.
- The same 4,500 synthetic timelines give identical eligibility and delivery in ABT-RISE and in Compass.
- Steps 01 to 05 ran on the synthetic CLIF release (synth_clif_10k) on 2026-12-31 with the final code. That release has almost no usable death times and no flowsheet data. The R scripts therefore ran on copies with made-up deaths, flowsheet entries and gaps in the covariates: four hospitals, one hospital without flowsheets, and a hard case (no Charlson score, one ICU type, no SBT opportunity, only "No" charted, nobody awake). All four scripts completed each time. `epiR` could not be installed there, so a simple stand-in computed the CCC. The models have not been fitted on site data.

## 7. What that synthetic run showed

- **Infusions that end without a charted stop are the normal case there.** About nine in ten sedative and opioid infusions in that release end that way. That is why a lapsed dose is now taken as stopped (DEV-18): left as "not known", three quarters of the ventilator days could not be classified. On eligible days without a charted stop the delivery reason is `lapsed`, which you may want to report beside `no_stop`.
- **`ABTRISE_02_criterion_c.R` stopped with an error at a site without flowsheets.** After it printed that A2 is skipped, section 2.3b read `a2_sat_cm`, which only existed when A2 ran, and the diagnostics needed flowsheet data too. Fixed in this pull request, please check it: the results are set to `NULL` before the gate, and the diagnostics stand behind the same gate. No calculation changed.
- **Summer times at MIMIC were one hour off.** The software has no daylight saving time from 2100 on, so the night window ran from 23:00 to 06:00 on the shifted summer dates. Fixed (D-50). Sites with real dates are unaffected. MIMIC results made before this need a fresh run from step 01.
- **`epiR` needs system libraries.** It depends on `sf`, which needs GDAL, GEOS, PROJ and udunits. On a machine without them the automatic install fails and the setup script stops. `epiR` is used once, for `epi.ccc` in A6.

## References

- Bonneville EF, et al. Multiple imputation for cause-specific Cox models. Stat Methods Med Res. 2022. [doi:10.1177/09622802221102623](https://doi.org/10.1177/09622802221102623)
- Correia S, Guimarães P, Zylkin T. Verifying the existence of maximum likelihood estimates for generalized linear models. Econom Rev. 2026. [doi:10.1080/07474938.2026.2673989](https://doi.org/10.1080/07474938.2026.2673989)
- Curtis MD, et al. Development and validation of a high-quality composite real-world mortality endpoint. Health Serv Res. 2018. [doi:10.1111/1475-6773.12872](https://doi.org/10.1111/1475-6773.12872)
- Dafni U. Landmark analysis at the 25-year landmark point. Circ Cardiovasc Qual Outcomes. 2011. [doi:10.1161/CIRCOUTCOMES.110.957951](https://doi.org/10.1161/CIRCOUTCOMES.110.957951)
- Fernandez MM, et al. Reconnection to mechanical ventilation for 1 h after a successful spontaneous breathing trial reduces reintubation. Intensive Care Med. 2017. [doi:10.1007/s00134-017-4911-0](https://doi.org/10.1007/s00134-017-4911-0)
- Girard TD, et al. Awakening and Breathing Controlled trial. Lancet. 2008. [doi:10.1016/S0140-6736(08)60105-1](https://doi.org/10.1016/S0140-6736(08)60105-1)
- Grund S, Lüdtke O, Robitzsch A. Multiple imputation of multilevel data with single-level models. Behav Res Methods. 2026. [doi:10.3758/s13428-025-02915-9](https://doi.org/10.3758/s13428-025-02915-9)
- Heinze G, Schemper M. A solution to the problem of monotone likelihood in Cox regression. Biometrics. 2001. [doi:10.1111/j.0006-341X.2001.00114.x](https://doi.org/10.1111/j.0006-341X.2001.00114.x)
- Heinze G, Schemper M. A solution to the problem of separation in logistic regression. Stat Med. 2002. [doi:10.1002/sim.1047](https://doi.org/10.1002/sim.1047)
- King AJ, et al. An electronic phenotype series for measuring adherence to the Wake Up and Breathe protocol. Preprint, 2026. [PMC13345512](https://pmc.ncbi.nlm.nih.gov/articles/PMC13345512/)
- Kolassa JE, Zhang J. Inference in the presence of likelihood monotonicity for proportional hazards regression. Stat Neerl. 2023. [doi:10.1111/stan.12287](https://doi.org/10.1111/stan.12287)
- Köll S, et al. Bias reduction as a remedy to the consequences of infinite estimates in Poisson and Tobit regression. Preprint, 2021. [doi:10.48550/arXiv.2101.07141](https://doi.org/10.48550/arXiv.2101.07141)
- Kress JP, et al. Daily interruption of sedative infusions in critically ill patients undergoing mechanical ventilation. N Engl J Med. 2000. [doi:10.1056/nejm200005183422002](https://doi.org/10.1056/nejm200005183422002)
- Lo Y, et al. Two-part model for ventilator-free days in a cluster randomized cross-over clinical trial. BMC Med Res Methodol. 2025. [doi:10.1186/s12874-025-02653-8](https://doi.org/10.1186/s12874-025-02653-8)
- Renard Triché L, et al. What is the optimal approach to analyse ventilator-free days? A simulation study. Crit Care. 2025. [doi:10.1186/s13054-025-05474-9](https://doi.org/10.1186/s13054-025-05474-9)
- Shinkins B, et al. Diagnostic accuracy studies: how to report and analyse inconclusive test results. BMJ. 2013. [doi:10.1136/bmj.f2778](https://doi.org/10.1136/bmj.f2778)
- Wan F. On the statistical limitations of landmark analysis for addressing immortal time bias. Stat Med. 2026. [doi:10.1002/sim.70679](https://doi.org/10.1002/sim.70679)
- Wang Z, et al. Concordance of death information between two health systems serving the same region and the Social Security Administration Death Master File. JMIR Med Inform. 2026. [doi:10.2196/85136](https://doi.org/10.2196/85136)
- White IR, Royston P. Imputing missing covariate values for the Cox model. Stat Med. 2009. [doi:10.1002/sim.3618](https://doi.org/10.1002/sim.3618)
- Yehya N, et al. Reappraisal of ventilator-free days in critical care research. Am J Respir Crit Care Med. 2019. [PMC6812447](https://pmc.ncbi.nlm.nih.gov/articles/PMC6812447/)
