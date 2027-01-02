---
title: Pre-Freeze Site Methodology and Statistical Robustness Fixes - Plan
type: fix
date: 2027-01-02
origin: docs/brainstorms/2027-01-01-abt-rise-pre-launch-grill.md
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-brainstorm
execution: code
---

# Pre-Freeze Site Methodology and Statistical Robustness Fixes - Plan

## Goal Capsule

- **Objective:** Federated CLIF sites produce bias-hardened, internally consistent, and poolable aggregate outputs for ABT-RISE convergent and construct validity analyses, eliminating site-side estimand leaks, early-death exclusions, row-dropping data loss, and numerical crashes before freezing the multi-site release.
- **Means:** Close the Council-verified pre-freeze gaps in one pull request spanning Python step-01/step-05 cohort and landmark builders, R site scripts (`01`, `345`, `06`, `second_round`), R helper modules (`plan.R`, `models.R`, `imputation.R`, `outcomes.R`, `site_summaries.R`, `second_round.R`), disclosure rules, and coordinating-center M1 contrast pooling (KTD1–KTD7).
- **Authority:** Product Contract (`R1`–`R14`) governs analytical behavior; Planning Contract (`KTD1`–`KTD7`) governs implementation mechanism; `docs/brainstorms/2027-01-01-abt-rise-pre-launch-grill.md` holds PI-settled scope.
- **Execution profile:** Single pull request (`pre-freeze-methodology-fixes` -> `main`), bumping `definitions_version` and `SPEC_VERSION` to `2027-01-02-rules-12`. Left open after CI passes and `sol-loop` approves; merging stays with the PI.
- **Stop conditions:** Any failure to reconcile a settled decision, any PHI/small-cell leak, or any failing test in Python (577+ tests) or R (all 6 test suites).

---

## Product Contract

### Summary

ABT-RISE is preparing to freeze site code for a 10–15 site federated CLIF study targeting AJRCCM without upfront chart review. This work closes every site-side methodological and robustness flaw identified by the 3-model Council audit and primary-literature check so that sites run once and coordinating-center pooling produces defensible construct validity and hospital benchmarking results.

### Problem Frame

PR #11 landed paper table generation, hardened small-cell disclosure, the `>=50%` + `>=10%` primary flowsheet gate, and coordinating-center pooling fixes. Site-level cohort, outcome, imputation, and benchmarking scripts still contain verified defects that the coordinating center cannot repair after sites run: A3 daily models conflate ineligible days with unperformed trials; D-87 SBT sensitivities dump extubated short trials into the untreated reference group and lag across missing days; the 48-hour landmark includes incomplete morning-2 days; M1 4-group discordant construct validity is missing; A5 drops `<1`-day deaths from mortality models and 1-truncates ICU LOS; impossible covariates delete entire person-days; A6 computes a biased residual ICC and ignores `observed_days`; and `models.R`/`imputation.R`/`second_round.R` contain verified crash paths on multi-site edge cases.

### Key Decisions

- **No upfront chart review; M1 carries discordant construct validity** `(session-settled: user-directed — chosen over 150-200 day upfront chart review: initial submission claims convergent and construct validity while keeping site IRB warm if reviewers require chart review at revision)`. Governs R1, R2.
- **Close all verified methodological gaps before site freeze** `(session-settled: user-directed — chosen over shipping Plan v8 as-is: prevents re-running 10-15 federated sites)`. Governs R1–R14.
- **Keep 2-minute SBT initiation primary with D-85/S4/D-87 breakdown** `(session-settled: user-approved — chosen over 30-minute primary: preserves delivery adherence while separating cut-short extubation trials from sustained SBTs)`. Governs R4.
- **Drop negative control outcome, 24h landmark, MSM/IPTW, Firth, ordinal/multistate VFD, 4-group A4/A5, and Hui-Walter LCM** `(session-settled: user-approved — chosen over building exploratory alternatives: avoids confounded ICU negative controls and pre-freeze scope creep)`. Governs Scope Boundaries.

### Requirements

**Construct validity and daily outcome estimands**

- R1. On qualifying flowsheet-charting hospital-years (both the `>=50%` + `>=10%` primary gate and the `>=10%` + `>=10%` sensitivity gate), fit per-trial daily discrete-time A3 models with a 4-group exposure (`neither` reference, `sig_only`, `fs_only`, `both`) plus paired single-source signature-only and flowsheet-only models on identical eligible rows, exporting coefficients, cell/event counts (disclosure-protected), and full covariance matrices so the coordinating center pools the within-site `sig_only - fs_only` contrast without bootstrapping.
- R2. Export and pool the M1 discordant validity outputs (`A3_discordant_validity_coefs.csv`, `A3_discordant_cell_counts.csv`) through `disclosure.py`, `output/README.md`, `pooling.R`, and `combine_sites.R`.
- R3. Adjust all A3 daily discrete-time and Cox models (main, `3S1`–`3S14` alternatives, outcome checks `3.C`, complete-case, patient-only, age `<65`) for trial eligibility (`SAT_eligible`, `SBT_eligible`, or each sensitivity's own eligibility columns) so trial delivery coefficients contrast delivered vs eligible-not-delivered days rather than pooling ineligible days into the reference.
- R4. Eliminate reference-group contamination in D-87 SBT known-effect views by modeling a 4-level non-overlapping SBT breakdown (`no SBT` reference, `held >=30m`, `<30m not cut short`, `cut short by ventilation end`) and separating cut-short trials from the `0` reference in `not_cut_short` and `held_30min`; guard `day_before` lags with `vent_day - lag(vent_day) == 1`; update `docs/outcomes.md` and `docs/changes-r.md` to warn that `day_before` can invert true effects via depletion of susceptibles.
- R5. Align daily A3 follow-up with Fine-Gray's 28-day elapsed cutoff so post-day-28 extubations and deaths (`A3_ending == "on ventilator at day 28"`) never register as daily `extub_live` or `ended_today` events.

**Landmark, A5 outcomes, and cohort integrity**

- R6. Require complete trial search windows (`day_end <= cutoff`) alongside `confirmed <= cutoff` in `window_exposures()` for the 48-hour landmark so incomplete morning-2 days cannot enter the denominator as untreated; add landmark exposure and eligibility variables to `PATIENT_PREDICTORS` in `imputation.R`.
- R7. Fix A5 M9 and M10: compute `ICU_LOS` for `ICU_LOS > 0` (`ceiling(ICU_LOS)`) so zero-truncated NB starts at 1 day and separation checks inspect `y > 1`; decouple `with_los` and `with_mortality` across all A5 fits (main, deaths-only, any-death, `5.S`, patient-only, complete-case, landmark, episode-means, age `<65`, and waterfall); set `died_or_hospice` and `death_in_hosp` to missing (`None`) for unclosed stays (`discharge_category` outside `CLOSED`) in `cohort.py`.
- R8. Change Q26 impossible-value handling in `ABTRISE_01_setup_c.R`: blank impossible covariate values (`SOFA_*`, `FiO2_*`, `PEEP_*`, `sedation_prior`, `CCI`) to `NA` for multiple imputation; retain hard row exclusion only for cohort/outcome errors (`age`, `VFD_28`) and immediately re-sync `df_pp_raw` to surviving `df_hosp_raw` hospitalizations; fix `single_hospital <- (n_hospitals < 2)`.

**Benchmarking, Round 2, and numerical robustness**

- R9. Replace the biased `patient_clustering()` ratio in `ABTRISE_06_benchmarking_c.R` with a true one-way random-effects ANOVA ICC, and pass `observed_days` rather than `model$data` to `hospital_rates()` so raw rates reflect observed eligible days.
- R10. Harden Round 2 (`code/helper/second_round.R`, `code/ABTRISE_second_round.R`): export `n_patients` and Kish cluster factor `deff_cluster = sum(m_i^2) / sum(m_i)` per hospital (disclosure-safe); replace site-wide all-NA covariates with `REFERENCE_PATIENT` defaults plus a warning instead of crashing; guard empty `expected` outputs before attaching `coefficients_md5`.
- R11. Harden `code/helper/models.R`, `code/helper/imputation.R`, `code/helper/outcomes.R`, `code/helper/plan.R`, `code/helper/site_summaries.R`, and `ABTRISE_345_outcomes_c.R`: wrap VIF `solve()` in `tryCatch`; extend `unit_sizes()` scaling and add `BFGS` optimizer fallback for `glmmTMB` (`nb`, `ztnb`); allow benign `large eigenvalue` rescale warnings in `mixed_logistic()` when optimizers agree within `0.01`; restrict `MIN_GROUP = 10` to `icu_*` indicators only; pass `MaxNWts = 5000` to `mice::mice()`; deduplicate `time_zero()` by `hospitalization_id`; narrow `liberation_model()` warning capture to convergence/infinite-coefficient warnings; use `VFD_DAYS` (`"whole"`) in `TABLE1_GRIDS`; fit patient-only A5 LOS with `ztnb` (`hospital = FALSE`) for likelihood parity in Section 7.
- R12. Remove the dropped negative-control-outcome bullet from `docs/reporting.md` §4 (recording why it was dropped).
- R13. Bump `definitions_version` and `SPEC_VERSION` to `2027-01-02-rules-12`, synchronize `README.md`, `CHANGELOG.md`, `docs/*`, `output/README.md`, and `code/helper/sync_docs.py`.

### Scope Boundaries

- **Explicit non-goals (considered and not built):**
  - Negative control outcome (hypoglycemia and ICU labs are confounded by feeding, insulin, and recovery trajectory; E-values from coordinating center if reviewers ask).
  - 24-hour landmark, MSM/IPTW, Firth penalization, ordinal (`clmm`) or covariate-adjusted multistate VFD models, 4-group A4/A5 models, and Hui-Walter latent class models (unanimously rejected by Council; zero pre-freeze benefit vs complexity/fragility).
  - Changing `flowsheet_days()` from calendar day to `05:00–05:00` (verified against `sat.py:165` and `sbt.py:242`: both algorithm delivery searches run `[eligible_time, midnight)` on calendar date `icu_day_date`, so `flowsheet_days()` already matches delivery clocks).
- **Deferred to Follow-Up Work:**
  - Two statistician Jan 6 calls (A4 Part 2 `betabinomial` vs supplementary `nbinom2`; Round 1 A6 patient random intercept vs Round 2 `deff_cluster`) and coordinating-center `PRIMARY_MODELS` promotion once statistician confirms.
  - Syncing locked ABT-RISE clinical rules into `clif-compass` v10 alongside G3 review.
  - Re-running Mac Studio Rush and MIMIC smoke tests (requires explicit PI run approval after this PR lands).

---

## Planning Contract

### Key Technical Decisions

- KTD1. **Three binary indicators (`<TRIAL>_sig_only`, `<TRIAL>_fs_only`, `<TRIAL>_both`) for M1 4-group daily models** `(session-settled: user-directed — chosen over 4-level factor or cross-site bootstrap: preserves ^S[AB]T_ exposure naming, fit_model() separation handling, and direct within-site sig_only - fs_only contrast variance from model_vcov_a345.csv)`. Governs R1, R2.
- KTD2. **Eligibility adjustment via `ELIGIBLE_DAYS[exposures]` in `fit_discrete_time()` and `fit_cox()`** — Reuses the single authoritative `ELIGIBLE_DAYS` map from `site_summaries.R` so main A3 and all 13 `3S1`–`3S14` sensitivities automatically pair each delivery indicator with its exact eligibility indicator. Governs R3.
- KTD3. **Complete calendar-day window (`day_end <= cutoff`) plus `confirmed <= cutoff` for 48h landmark in `window_exposures()`** — Aligns the landmark eligibility boundary with the exact midnight search cutoff used by `sat.py` and `sbt.py`, eliminating morning-2 clock truncation while preserving strict causal confirmation before `cutoff`. Leaves the 28-day window (`672h`) untouched. Governs R6.
- KTD4. **Shared `CLOSED` discharge set in `cohort.py` imported by `analysis_files.py`** — Single source of truth for closed discharge dispositions prevents circular imports and ensures `died_or_hospice`, `death_in_hosp`, `death_28d`, and `A3_event` agree on unclosed stays. Governs R7.
- KTD5. **One-way random-effects ANOVA ICC in `patient_clustering()`** — Computes `MSB`, `MSW`, and effective cluster size `n0 = (N - sum(n_i^2)/N)/(k - 1)` from Pearson residuals, giving `max(0, (MSB - MSW)/n0) / (max(0, (MSB - MSW)/n0) + MSW)` so independent daily residuals evaluate near 0 instead of ~0.35. Governs R9.
- KTD6. **Covariate blanking before row-level exclusion in `ABTRISE_01_setup_c.R`** — Blanking out-of-range covariates (`SOFA_*`, `FiO2_*`, `PEEP_*`, `sedation_prior`, `CCI`) to `NA` lets `mice` impute them without discarding extubation days, while `age` and `VFD_28` remain hard exclusions with File 1 re-synced to File 2. Governs R8.
- KTD7. **Version bump to `2027-01-02-rules-12`** — Distinct from PR #11 (`2027-01-02-rules-11`) and sibling draft PR #12 (`2027-01-01-rules-11`) so the coordinating center refuses any mix of pre-fix and post-fix site runs. Governs R13.

### High-Level Technical Design

```mermaid
flowchart TB
  PY["Python Steps 01 & 05 (cohort.py, analysis_files.py)"] --> F12["File 1 & File 2 (complete-day 48h landmark, NA unclosed stays)"]
  F12 --> R01["ABTRISE_01_setup_c.R (blank bad covariates -> NA, re-sync F1/F2, single_hospital < 2)"]
  R01 --> R345["ABTRISE_345_outcomes_c.R (A3 + eligibility, 4-level D-87, M1 4-group + paired, A5 split LOS/mort)"]
  R01 --> R06["ABTRISE_06_benchmarking_c.R (ANOVA ICC, observed_days raw rates)"]
  R01 --> R2["ABTRISE_second_round.R (n_patients, deff_cluster, NA covariate fallback, empty guard)"]
  R345 --> DISC["disclosure.py (protect M1 counts & Round 2 cluster counts)"]
  R2 --> DISC
  DISC --> CC["combine_sites.R & pooling.R (pool M1 4-group + within-site sig_only - fs_only contrast from vcov)"]
```

### Sequencing

1. `U1` (Python cohort & landmark) and `U2` (R helpers `models.R`, `imputation.R`, `outcomes.R`, `plan.R`, `site_summaries.R`) establish all foundational data and model primitives.
2. `U3` (`ABTRISE_01_setup_c.R`) and `U4` (`ABTRISE_345_outcomes_c.R`: A3 eligibility, D-87, M1 discordant, A5 M9/M10, Section 5.5 ZTNB) consume `U1` and `U2`.
3. `U5` (`ABTRISE_06_benchmarking_c.R`, `second_round.R`, `ABTRISE_second_round.R`) fixes A6 and Round 2.
4. `U6` (`disclosure.py`, `pooling.R`, `combine_sites.R`, `output/README.md`) wires disclosure and coordinating-center pooling for M1 and Round 2.
5. `U7` bumps `definitions_version` / `SPEC_VERSION` to `2027-01-02-rules-12`, updates docs (`outcomes.md`, `changes-r.md`, `reporting.md`, `CHANGELOG.md`, `README.md`, `DECISION_LOG.md`, `changes-python.md`, `decisions-for-review.md`), and runs `sync_docs.py`.

---

## Implementation Units

### U1. Python Cohort Discharge Ascertainment and Complete-Day 48h Landmark

- **Goal:** Ensure unclosed stays yield missing (`None`) in-hospital mortality indicators and the 48-hour landmark includes only complete eligible ventilator days.
- **Requirements:** R6, R7.
- **Dependencies:** None.
- **Files:** `code/helper/cohort.py`, `code/helper/analysis_files.py`, `tests/test_cohort.py`, `tests/test_analysis_files.py`.
- **Approach:**
  1. Move `CLOSED` into `code/helper/cohort.py` (re-exported in `code/helper/analysis_files.py` for compatibility) and guard `died_or_hospice` and `death_in_hosp` in `death_columns()` so rows whose `discharge_category` is outside `CLOSED` evaluate to `None` (per KTD4).
  2. In `window_exposures()` (`code/helper/analysis_files.py`), compute each day's midnight end (`day_end = instant((icu_day_date + 1 day), zone)`) and for `label == "landmark"` require `(at >= start) & (day_end <= cutoff)` while keeping `(eligible & (confirmed <= cutoff))` (per KTD3). Leave the `28d` window unchanged.
- **Patterns to follow:** Existing `instant()` timezone conversion in `window_exposures()` and `outcomes()` validity checks in `analysis_files.py`.
- **Test scenarios:**
  - `death_columns()` returns `None` for `died_or_hospice` and `death_in_hosp` when `discharge_category` is `"still admitted"` or `None`, while preserving `0`/`1` for closed categories (`Home`, `Expired`, `Hospice`).
  - `window_exposures()` excludes a morning-2 eligible day (`04:00` on day 2) when `intubation_time + 48h` is `08:00` on day 2 (`day_end` is midnight > `cutoff`), while including a complete day 1 (`day_end <= cutoff`) and still requiring `confirmed <= cutoff` (including DST-shifted years).
- **Verification:** `uv run --locked pytest tests/test_cohort.py tests/test_analysis_files.py` passes with new assertions.

### U2. R Helper Hardening (`plan.R`, `models.R`, `imputation.R`, `outcomes.R`, `site_summaries.R`)

- **Goal:** Fix all shared R helper bugs covering daily A3 day-28 censoring, D-87 non-contaminating exposures and consecutive-day lag, M1 row builder, model convergence/VIF/MIN_GROUP/scaling, `mice` stability + landmark predictors, `time_zero()` deduplication, `liberation_model()` warning capture, and whole-day VFD Table 1 grid.
- **Requirements:** R1, R4, R5, R6, R11.
- **Dependencies:** None.
- **Files:** `code/helper/plan.R`, `code/helper/models.R`, `code/helper/imputation.R`, `code/helper/outcomes.R`, `code/helper/site_summaries.R`, `tests/test_outcomes.R`, `tests/test_models.R`, `tests/test_site_summaries.R`.
- **Approach:**
  1. `plan.R`: update `day_events()` to clear `extub_live` and `ended_today` when `A3_ending == "on ventilator at day 28"`; update `known_effect_days()` to guard `day_before` with `vent_day - lag(vent_day) == 1L`, add a 4-level non-overlapping `sbt_breakdown` exposure (`SBT_held_30min`, `SBT_short_not_cut_short`, `SBT_cut_short` vs `no SBT`), and add a separate control indicator for excluded short/cut-short SBTs in `not_cut_short` and `held_30min` so they never contaminate the `0` reference; add `discordant_days(days, trial)` producing `<TRIAL>_sig_only`, `<TRIAL>_fs_only`, `<TRIAL>_both`, `<TRIAL>_sig_any`, `<TRIAL>_fs_any`, `other_trial`, `other_eligible` on eligible days; add `distinct(hospitalization_id, .keep_all = TRUE)` in `time_zero()`.
  2. `models.R`: allow `large eigenvalue` / `nearly unidentifiable` rescale warnings alongside `max|grad|` in `mixed_logistic()` when both optimizers agree within `< 0.01`; restrict `MIN_GROUP = 10` in `check_covariates()` to `startsWith(name, "icu_")`; wrap VIF `solve(cor(...))` in `tryCatch`; extend `unit_sizes()` scaling in `fit_model()` to `kind %in% c("logistic", "nb", "ztnb")` and add a `BFGS` optimizer fallback in `fit_once()` for `glmmTMB` when `nlminb` fails convergence or pdHess.
  3. `imputation.R`: pass `MaxNWts = 5000` to `mice::mice()`; add `SAT_prop_final_primary_landmark`, `SBT_prop_final_2min_landmark`, `SAT_eligible_landmark`, and `SBT_eligible_landmark` to `PATIENT_PREDICTORS`.
  4. `outcomes.R`: narrow `liberation_model()` `tryCatch` warning handler to convergence/infinite-coefficient warnings (`Ran out of iterations|may be infinite|converge`) via `withCallingHandlers` + `tryCatch`.
  5. `site_summaries.R`: set `TABLE1_GRIDS[["Ventilator-free days at 28d"]]` to `VFD_DAYS` (`range_grid("whole", 0:28, end = 28)`).
- **Patterns to follow:** Existing `fit_model()` optimizer agreement logic and `known_effect_days()` structure.
- **Test scenarios:**
  - `day_events()` sets `extub_live = 0` and `ended_today = 0` when `A3_ending == "on ventilator at day 28"`.
  - `known_effect_days()` drops non-consecutive lagged days (`vent_day` jumping `1 -> 3`) and separates cut-short SBTs from the `no SBT` reference in `sbt_breakdown`, `not_cut_short`, and `held_30min`.
  - `discordant_days()` builds mutually exclusive `sig_only`, `fs_only`, `both` indicators summing to `<= 1` with `neither` as all-zero reference.
  - `time_zero()` returns one row per hospitalization even with duplicate input rows.
  - `check_covariates()` drops sparse `icu_*` (<10 patients) while retaining a non-ICU binary covariate with 8 patients, and returns `NA` VIF instead of crashing on a near-singular correlation matrix.
  - `fit_model()` fits scaled `nb` and `ztnb` identically to unscaled reference fits and recovers via `BFGS` if `nlminb` fails.
  - `table1_ranges()` emits `scale == "whole"` for `"Ventilator-free days at 28d"` with integer bins `0..28`.
- **Verification:** `tests/test_outcomes.R`, `tests/test_models.R`, and `tests/test_site_summaries.R` pass.

### U3. Setup Script Impossible-Covariate Blanking and `single_hospital` Fix

- **Goal:** Prevent impossible covariate values from deleting extubation days or desynchronizing File 1 and File 2, and fix `single_hospital` when `n_hospitals == 0`.
- **Requirements:** R8.
- **Dependencies:** U1.
- **Files:** `code/ABTRISE_01_setup_c.R`, `tests/test_outcomes.R`.
- **Approach:**
  1. Change `single_hospital <- (n_hospitals == 1)` to `single_hospital <- (n_hospitals < 2)`.
  2. Split `impossible_ranges` into `covariate_impossible_ranges` (`SOFA_prior`, `FiO2_prior`, `PEEP_prior`, `sedation_prior`, `CCI`, `SOFA_mean`, `FiO2_mean`, `PEEP_mean`) whose out-of-range entries are set to `NA` (logged in `impossible_values.csv` with `action = "blanked_to_NA"`), and `cohort_impossible_ranges` (`age`, `VFD_28`) whose out-of-range rows are excluded from `df_hosp_raw` followed immediately by `df_pp_raw <- df_pp_raw %>% filter(hospitalization_id %in% df_hosp_raw$hospitalization_id)` (per KTD6).
- **Patterns to follow:** Existing `impossible_all` summary table and `waterfall` logging in `ABTRISE_01_setup_c.R`.
- **Test scenarios:**
  - Script parse check and unit assertions confirming `single_hospital <- (n_hospitals < 2)`, covariate blanking to `NA`, and File 1/File 2 re-sync after `cohort_impossible_ranges` filtering.
- **Verification:** `tests/test_outcomes.R` passes and `parse("code/ABTRISE_01_setup_c.R")` succeeds.

### U4. Outcomes Script Fixes (A3 Eligibility, D-87, M1 Discordant Models, A5 M9/M10 & ZTNB Parity)

- **Goal:** Close all outcome-model estimand and population bugs in `ABTRISE_345_outcomes_c.R` and add M1 4-group discordant + paired single-source daily models.
- **Requirements:** R1, R3, R4, R5, R7, R11.
- **Dependencies:** U2, U3.
- **Files:** `code/ABTRISE_345_outcomes_c.R`, `tests/test_outcomes.R`.
- **Approach:**
  1. Add eligibility adjustment (`unname(ELIGIBLE_DAYS[exposures])`) inside `fit_discrete_time()` and `fit_cox()` (per KTD2).
  2. Bound `df_dt` rows to elapsed day `<= 28` (`as.numeric(as.Date(icu_day_date) - as.Date(vent_start_date)) <= 28`) alongside `vent_day <= 28`.
  3. Update Section `3.K` (`known_effect`) to pass the uncontaminated extra indicator covariate for `held_30min` / `not_cut_short` and add the 4-level `sbt_breakdown` model (`SBT_held_30min`, `SBT_short_not_cut_short`, `SBT_cut_short`).
  4. Add Section `3.M` (M1 discordant construct validity, per KTD1): for each trial (`SAT`, `SBT`) and gate (`primary` 50%+10% and `10pct` 10%+10%), when the gate has eligible days with flowsheet delivery charted, filter `model_days` to qualifying hospital-years, construct `discordant_days()`, fit the 4-group model (`<TRIAL>_sig_only`, `<TRIAL>_fs_only`, `<TRIAL>_both`) plus paired single-source `<TRIAL>_sig_any` and `<TRIAL>_fs_any` models on identical rows, and export `A3_discordant_validity_coefs.csv` and `A3_discordant_cell_counts.csv`.
  5. Fix M9 and M10: change `ICU_LOS >= 1` to `ICU_LOS > 0`; replace `with_a5_outcomes` with separate `with_los` (`!is.na(ICU_LOS)`) and `with_mortality` (`!is.na(died_or_hospice)`) across main A5, deaths-only, any-death, `5.S`, `5.5`, `5.C`, `5.L`, `5.M`, Section 6 (`age < 65`), and waterfall logging.
  6. Update Section `5.5` (`a5_los_patient_only`) to fit `fit_los(..., hospital = FALSE)` (`ztnb`) instead of non-truncated `nb_glm` so Section 7 compares identical likelihoods.
- **Patterns to follow:** Section `3.K` (`known_effect`) and `fit_model()` conventions in `ABTRISE_345_outcomes_c.R`.
- **Test scenarios:**
  - Script parses cleanly and structural tests in `tests/test_outcomes.R` verify eligibility covariates in `fit_discrete_time`/`fit_cox`, decoupled `with_los`/`with_mortality`, `ICU_LOS > 0`, `ztnb` patient-only LOS, and Section `3.M` M1 exports.
  - End-to-end helper test fitting the M1 4-group model via `fit_model()` and verifying `records$covariances` contains `Cov(SAT_sig_only, SAT_fs_only)`.
- **Verification:** `tests/test_outcomes.R` and `tests/test_models.R` pass.

### U5. A6 ANOVA ICC, `observed_days` Fix, and Round 2 Hardening

- **Goal:** Fix A6 residual ICC and raw-rate denominator, export Round 2 patient-clustering statistics, and prevent Round 2 crashes on missing covariates or empty outputs.
- **Requirements:** R9, R10.
- **Dependencies:** U2, U3.
- **Files:** `code/ABTRISE_06_benchmarking_c.R`, `code/helper/second_round.R`, `code/ABTRISE_second_round.R`, `tests/test_second_round.R`, `tests/test_outcomes.R`.
- **Approach:**
  1. In `ABTRISE_06_benchmarking_c.R`, replace `var_patient`/`var_total` in `hospital_estimates()` and `patient_clustering()` with one-way random-effects ANOVA (`MSB`, `MSW`, `n0`, `var_patient = max(0, (MSB - MSW)/n0)`, `icc = var_patient / (var_patient + MSW)`, per KTD5) and pass `observed_days` to `hospital_rates(label, model, observed_days)`.
  2. In `code/helper/second_round.R`, compute `n_patients` and `deff_cluster = sum(m_i^2) / sum(m_i)` per hospital in `expected_by_hospital()`, and fill all-NA site covariates with `REFERENCE_PATIENT` defaults (recording a warning and `imputed_missing_covariates` column) in `covariate_matrix()` instead of stopping.
  3. In `code/ABTRISE_second_round.R`, guard `expected$coefficients_md5` assignment when `nrow(expected) == 0`.
- **Patterns to follow:** Existing `expected_by_hospital()` and `tests/test_second_round.R`.
- **Test scenarios:**
  - Simulated independent daily residuals (`true ICC = 0`, 200 patients x 3 days) produce ANOVA `icc_patient < 0.05` (previously ~0.33), while strongly clustered residuals (`true ICC = 0.5`) produce `icc_patient > 0.35`.
  - `expected_by_hospital()` returns exact `n_patients` and `deff_cluster` (`= 1` when 1 day/patient, `> 1` with repeated days), succeeds with a warning when `CCI` is all-`NA` at a site, and handles zero eligible days without error.
- **Verification:** `tests/test_second_round.R` and `tests/test_outcomes.R` pass.

### U6. Disclosure Rules and Coordinating-Center M1 Contrast Pooling

- **Goal:** Protect new M1 and Round 2 count columns at step 07/08 and pool M1 4-group, paired single-source, and within-site `sig_only - fs_only` contrasts at the coordinating center.
- **Requirements:** R1, R2, R10.
- **Dependencies:** U4, U5.
- **Files:** `code/helper/disclosure.py`, `code/coordinating/pooling.R`, `code/coordinating/combine_sites.R`, `output/README.md`, `tests/test_disclosure.py`, `tests/test_coordinating.R`, `tests/test_docs.py`.
- **Approach:**
  1. Register `A3_tte_outcomes/models/A3_discordant_validity_coefs.csv` (`Rule()`) and `A3_tte_outcomes/models/A3_discordant_cell_counts.csv` (`Rule(parts=(("n_events", "n_days"),), over=(("trial", "gate"), ("n_days", "n_events")))`) in `code/helper/disclosure.py`, and add `n_patients` to `over` on `A6_expected_by_hospital.csv` (with `deff_cluster` guarded when counts are hidden).
  2. Document both new shared files in `output/README.md` (checked by `test_docs.py`).
  3. Add `discordant_contrasts(coefs, vcov)` in `code/coordinating/pooling.R` computing `diff = b_sig_only - b_fs_only` and `se = sqrt(V_ss + V_ff - 2 * V_sf)` within each site from `model_vcov_a345.csv`, and add `pool_discordant_validity(run)` in `code/coordinating/combine_sites.R` writing `discordant_validity_pooled.csv` (4-group terms, single-source terms, and pooled `sig_only_vs_fs_only` contrast).
- **Patterns to follow:** Existing `pool_known_effect()` and `pool_ratios()` in `combine_sites.R` and `pooling.R`.
- **Test scenarios:**
  - `disclosure.py` suppresses small counts (`1..10`) in `A3_discordant_cell_counts.csv` (including complementary suppression across the 4 cells) and `n_patients` in `A6_expected_by_hospital.csv`.
  - `discordant_contrasts()` computes exact `log_estimate`, `std.error`, `conf.low`, `conf.high` matching hand calculation of `b_sig_only - b_fs_only` with nonzero covariance `V_sf`, and `pool_ratios()` pools the contrast cleanly across sites.
  - `test_docs.py` confirms every new `SHARED` and `combine_sites.R` file is listed in `output/README.md`.
- **Verification:** `tests/test_disclosure.py`, `tests/test_docs.py`, and `tests/test_coordinating.R` pass.

### U7. Documentation, Prespecified `day_before` Correction, and Version Bump (`2027-01-02-rules-12`)

- **Goal:** Bump definitions version to `2027-01-02-rules-12`, correct `day_before` reading advice, remove the dropped negative control item, and synchronize line-number references.
- **Requirements:** R4, R12, R13.
- **Dependencies:** U1–U6.
- **Files:** `config/abtrise_params.yaml`, `code/ABTRISE_01_setup_c.R`, `README.md`, `CHANGELOG.md`, `docs/DECISION_LOG.md`, `docs/changes-python.md`, `docs/changes-r.md`, `docs/decisions-for-review.md`, `docs/outcomes.md`, `docs/reporting.md`, `docs/variable_crosswalk.csv`.
- **Approach:**
  1. Update `definitions_version` and `SPEC_VERSION` from `2027-01-02-rules-11` to `2027-01-02-rules-12` (per KTD7) and add a top `CHANGELOG.md` entry summarizing U1–U6.
  2. Correct the misleading `day_before` guidance in `docs/outcomes.md` and `docs/changes-r.md` to explain depletion of susceptibles (exploratory only; a null or inverse lagged OR does not invalidate the signature).
  3. Remove the open "negative control outcome" bullet from `docs/reporting.md` §4 and record why ICU negative controls were dropped.
  4. Run `uv run python code/helper/sync_docs.py`.
- **Test scenarios:**
  - `tests/test_docs.py` and `tests/test_versions.py` verify line numbers, `output/README.md` coverage, and `SPEC_VERSION == definitions_version`.
- **Verification:** `sync_docs.py --check`, `ruff`, `pytest`, and all 6 R test suites pass.

---

## Verification Contract

| Suite / Check | Command | Covers |
|---|---|---|
| YAML line sync | `uv run python code/helper/sync_docs.py --check` | U7 |
| Python lint | `uvx ruff@0.17.8 check .` | U1, U6, U7 |
| Full Python test suite | `uv run --locked pytest -q` | U1, U6, U7 (all 577+ tests) |
| R outcomes & setup | `R_LIBS="<rlib>" Rscript --vanilla tests/test_outcomes.R` | U2, U3, U4, U5 |
| R models & imputation | `R_LIBS="<rlib>" Rscript --vanilla tests/test_models.R` | U2, U4 |
| R site summaries | `R_LIBS="<rlib>" Rscript --vanilla tests/test_site_summaries.R` | U2 |
| R second round | `R_LIBS="<rlib>" Rscript --vanilla tests/test_second_round.R` | U5 |
| R coordinating center | `R_LIBS="<rlib>" Rscript --vanilla tests/test_coordinating.R` | U6 |
| R manuscript tables/figures | `R_LIBS="<rlib>" Rscript --vanilla tests/test_manuscript.R` | U6 regression |

---

## Definition of Done

- All seven units (`U1`–`U7`) implemented cleanly on `pre-freeze-methodology-fixes` with no dead/experimental code or PHI/real-data outputs in tracked files.
- All checks in the Verification Contract pass locally with zero failures.
- `ce-simplify-code`, `ce-code-review`, and `sol-loop` (GPT-6.2 Sol) pass with no open blockers or `should` findings.
- Pull request opened against `main` (left unmerged for PI review) with CI passing, linked to the thread, and Ashley's Jan 6 review email drafted in local scratch and presented in chat.
