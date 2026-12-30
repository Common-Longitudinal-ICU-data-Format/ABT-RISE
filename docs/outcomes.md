# Outcome analysis and Compass crosswalk

## Rebuild and compare

Rebuild from step 01. Keep any prior analysis directory and reports separately. The original method is available at revision `0882f68`. Use a clean output directory for the new estimates. The analysis requires timezone-aware instants retained by step 01. Step 05 writes File 1, File 2 and the local interval file `imv_states.parquet`. All three contain individual-level data. Run only in an approved environment, and review aggregate outputs for disclosure before sharing.

Compare the same index hospitalization, IMV start, confirmed IMV runs and discharge with Compass v10. Compare File 2 `VFD_28` to Compass `vfd28_hospice_free`. The dashboard also reports a hospice-adjusted outcome. Compass can link encounters and include multiple episodes. Its native day screens and IMV preprocessing differ. Use its ABT-RISE study mode for SAT/SBT comparison on the step 02 timeline. Compare eligibility times, both awakening indicators and the 2- and 5-minute breathing indicators. Only eligible days enter each delivery denominator.

## Endpoint

The clock starts at index IMV initiation. Use the final confirmed exit from invasive ventilation through 672 elapsed hours, including ventilation via tracheostomy. A return through that instant cancels all prior time off IMV. An exit after discharge cannot confirm liberation. Unresolved ventilation scores zero. Require 48 consecutive hours off by the cutoff and compare before rounding. Credit the whole final interval in days rounded to hundredths. Exactly 48 hours earns 2 days. Liberation on elapsed day 27 earns zero. This is a local adaptation of [Yehya et al., Table 3](https://pmc.ncbi.nlm.nih.gov/articles/PMC6812447/#tbl3), which specifies more than 48 hours.

The common endpoint uses expired discharge at or before the cutoff for `death_28d`. Assign these deaths zero, including after extubation. Ignore later deaths. After live discharge off IMV assume continued survival and freedom from IMV. Flag early live discharge and incomplete observation with `vfd_incomplete`. Score discharge on IMV zero. Missing or invalid stay boundaries, unrecognized dispositions or unconfirmed index ventilation have missing outcomes. The common endpoint cannot establish all-cause mortality after discharge.

The linked sensitivity uses recorded death time, falling back to expired discharge. `death_time_conflict` flags implausible timing relative to intubation or discharge. Exclude conflicts from that sensitivity. Validate ascertainment at each site before interpreting differences. Keep any recorded death (`death_flag`, Analysis 5) separate from the 28-day endpoint.

## Statistical interpretation

Analysis 4 includes eligible and never-eligible hospitalizations from the study analysis cohort with at least one ventilator day and complete outcomes and baseline covariates. Recompute delivery proportions through 28 days using confirmed signals. Include separate indicators for no SAT and no SBT opportunity. Each coefficient compares a 0 to 100 percentage point difference in the corresponding delivery proportion, holding the other variables fixed. Adjust for age, sex and Charlson score. Full-episode severity averages could reflect later events and are excluded from this model. Residual confounding, unequal opportunities and reverse timing limit interpretation to associations.

Estimate the adjusted mean difference in VFDs in days by linear regression with hospital-clustered HC1 covariance and t limits with number of hospitals minus one degrees of freedom. Use HC3 for a single hospital. Review uncertainty carefully when there are few hospitals. Fit logistic regression for death with a hospital random intercept when multiple hospitals contribute. Report the survivor-only mean difference as a secondary description, including survivors with zero days. Conditioning on survival can select different populations. Compare modified SAT, 5-minute SBT, linked death and landmark sensitivities separately. Retain the age-under-65 analysis. These estimates have different scales from legacy survival odds and survivor count ratios.

Analysis 3 retains the daily first-extubation association. Its separate Fine–Gray analysis and the Analysis 4 landmark sensitivity include only those still on index IMV and under follow-up at 48 hours. Freeze eligibility and confirmed delivery at that landmark. The Fine–Gray event is final sustained liberation in a day-28 survivor, timed at final exit. Death through day 28 takes priority. Otherwise censor at the earlier of discharge and day 28. Estimate subdistribution hazard ratios with robust clustering and report unadjusted cumulative incidence by elapsed day. Daily same-day associations remain vulnerable to timing bias.

For the descriptive multistate sensitivity, the [Aalen–Johansen approach](https://pubmed.ncbi.nlm.nih.gov/40315144/) allows transitions between IMV and off IMV, with death absorbing. Follow observed device states up to discharge or day 28. Carry the last recorded state until the next switch or end of follow-up. Live discharge censors this analysis and can be informative. Daily state probabilities answer a different question from final sustained liberation. See also the [2025 methods comparison](https://pmc.ncbi.nlm.nih.gov/articles/PMC12180158/).

## Synthetic checks

Run `uv run --frozen python -m pytest tests` and `Rscript tests/test_outcomes.R` from this repository. The R test uses dplyr, survival, lme4, broom, broom.mixed, tibble and sandwich. For a direct implementation comparison, see the Compass audit guide. These checks do not validate discrimination, chart documentation or clinical effects.
