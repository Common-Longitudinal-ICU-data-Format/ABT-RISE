# Outcome analysis and Compass crosswalk

## Rebuild and compare

Rebuild from step 01. Keep any prior analysis directory and reports separately. The original method is available at revision `0882f68`. Use a clean output directory for the new estimates. The analysis requires timezone-aware instants retained by step 01. Step 05 writes File 1, File 2 and the local interval file `imv_states.parquet`. All three contain individual-level data. Run only in an approved environment, and review aggregate outputs for disclosure before sharing.

Compare the same index hospitalization, IMV start, confirmed IMV runs and discharge with Compass v10. Compare File 2 `VFD_28` to Compass `vfd28_hospice_free`. The dashboard also reports a hospice-adjusted outcome. Compass can link encounters and include multiple episodes. Its native day screens and IMV preprocessing differ. Use its ABT-RISE study mode for SAT/SBT comparison on the step 02 timeline. Compare eligibility times, indeterminate days, both awakening indicators and the 2- and 5-minute breathing indicators. The signature rules of 2026-12-30 are DEV-17 to DEV-20 in the [decision log](DECISION_LOG.md); `code/helper/trial_contract.py` holds the ones both projects share and is identical in Compass. Only eligible days enter each delivery denominator.

## Endpoint

The clock starts at index IMV initiation. Use the final confirmed exit from invasive ventilation through 672 elapsed hours, including ventilation via tracheostomy. A return through that instant cancels all prior time off IMV. An exit after discharge cannot confirm liberation. Unresolved ventilation scores zero. Require 48 consecutive hours off by the cutoff and compare before rounding. Credit the whole final interval in days. `VFD_28` is rounded to hundredths, as in Compass, and `VFD_28_linked` is exact. Exactly 48 hours earns 2 days. Liberation on elapsed day 27 earns zero. This is a local adaptation of [Yehya et al., Table 3](https://pmc.ncbi.nlm.nih.gov/articles/PMC6812447/#tbl3), which specifies more than 48 hours.

The common endpoint uses expired discharge at or before the cutoff for `death_28d`. Assign these deaths zero, including after extubation. Ignore later deaths. After live discharge off IMV assume continued survival and freedom from IMV. Flag early live discharge and incomplete observation with `vfd_incomplete`. Score discharge on IMV zero. Missing or invalid stay boundaries, unrecognized dispositions or unconfirmed index ventilation have missing outcomes. The common endpoint cannot establish all-cause mortality after discharge.

The linked endpoint combines the expired discharge and the recorded death time. It is the outcome of the analysis plan and of the R models. An expired discharge is the death, at the discharge time. After a live discharge a recorded death counts, unless it lies more than 24 hours before that discharge or before the intubation. `death_time_conflict` flags these records and every other disagreement beyond 24 hours, and no hospitalization is dropped for one (D-49). Validate ascertainment at each site before interpreting differences. `days_to_death_linked` is the day of that death. Analysis 3 uses it (D-52). Analysis 5 uses in-hospital death (`death_in_hosp`), with any recorded death (`death_flag`) as its sensitivity.

## Statistical interpretation

The analysis plan v8 (SBTSAP_Analysis_Plan_v8.xlsx, 2026-12-08) decides the models. The PI confirmed this on 2026-12-30. The R scripts were corrected to the plan's text on 2026-12-31 (D-53). They still lack what only the statistician's scripts of 2026-12-08 hold, such as time-zero covariates. Section 4.7 of `ABTRISE_345_outcomes_c.R` adds sensitivity analyses that the plan does not list. None of them replaces a model of the plan.

| Analysis | Primary, as in the plan | Added sensitivities (section 4.7) |
|---|---|---|
| A3 time to extubation | Discrete-time logistic regression and Fine–Gray, co-primary. Cause-specific Cox, secondary. | Fine–Gray model of final sustained liberation after the landmark |
| A4 VFD-28 | Two-part model: mixed logistic regression for alive at 28 days, then mixed negative binomial regression of VFD-28 among survivors | Adjusted mean difference in days in all patients and in survivors, with mortality odds. The same on the Compass endpoint and in the landmark cohort |
| A5 ICU stay and mortality | Zero-truncated negative binomial and mixed logistic regression | None |

Two 28-day endpoints leave step 05. The plan's models use the linked one: death within 28 days of intubation, at an expired discharge or by the recorded death time after a live discharge. The disposition endpoint (expired discharge only) is the one shared with Compass and is a sensitivity. The plan's count model needs whole days, so R models the number of complete ventilator-free days, `floor(VFD_28_linked)`. That column is not rounded, so 2 days, 23 hours and 59 minutes give 2 complete days.

The landmark is `analysis_files.landmark_hours`, 48 hours (D-48). The plan proposes 24 and lists it as open. Eligibility needs five night hours, so a patient intubated after midnight has no opportunity before 24 hours. The landmark cohort holds patients on the index ventilation and under follow-up at the landmark, and counts eligibility and confirmed delivery up to it only. A landmark removes exposure that follows the outcome. It also excludes early events and compares patients treated by the landmark with those treated later or never, which pulls estimates toward no difference.

The added mean-difference models adjust for age, sex and Charlson score, with indicators for no SAT and no SBT opportunity. They use hospital-clustered HC1 covariance with t limits on the number of hospitals minus one, or HC3 for a single hospital. Each coefficient compares 0 with 100% delivery on eligible days. Residual confounding, unequal opportunity and reverse timing limit every model here to associations.

For the descriptive multistate sensitivity, the [Aalen–Johansen approach](https://pubmed.ncbi.nlm.nih.gov/40315144/) allows transitions between IMV and off IMV, with death absorbing. Follow observed device states up to discharge or day 28. Live discharge censors this analysis and can be informative. See also the [2025 methods comparison](https://pmc.ncbi.nlm.nih.gov/articles/PMC12180158/), which found that the count part of hurdle and zero-inflated negative binomial models rejected too rarely and recommended a multistate model. The statistician should check the fit of the negative binomial part: VFD-28 among survivors is left-skewed.

Points left to the statistician, because the plan lists them as open or the scripts in this repository predate its 2026-12-08 update: the clock for the day-level models (ordinal ventilator day or elapsed days), the 12-hour rule for a live extubation, time-zero covariates and ICU type in A4 and A5, multiple imputation, and the competing death in the Fine–Gray model (any recorded death here, death within 28 days in the plan).

## Synthetic checks

Run `uv run --frozen python -m pytest tests` and `Rscript tests/test_outcomes.R` from this repository. The R test uses dplyr, survival, lme4, broom, broom.mixed, tibble and sandwich. It checks the added sensitivities on synthetic patients, and that the four analysis scripts parse and still hold the plan's two-part model. It does not fit the plan's models: those need the full package list of `ABTRISE_01_setup_c.R` and a File 1 and File 2. The whole pipeline, steps 01 to 05 and `ABTRISE_run_all.R`, ran end to end on the synthetic CLIF release on 2026-12-31. For a direct implementation comparison, see the Compass audit guide. These checks do not validate discrimination, chart documentation or clinical effects.
