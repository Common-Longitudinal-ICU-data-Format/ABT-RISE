# What changed in the R code since commit 0882f68, and where we need your advice

For the study statistician, who wrote analysis plan v8 and the original R scripts. This document describes the R code at commit `1641fab`, with the definitions version `2027-01-01-rules-11`. Sections 3.K and 5.L of script 345 came after that commit (section 2.10).

## Start here

**Read in this order**

1. This page.
2. Section 1.0: the ten items for the meeting of 2027-01-06.
3. Section 2.9: the PI decisions of 2027-01-01, and what each one changes in the R results. Then section 2.10: the two proposed additions to the outcome analysis, and mortality as a secondary outcome (D-87 to D-89).
4. Section 2.2: what the three models of Analysis 3 count now. Then section 5.1: the sensitivity definitions S1 to S14.
5. Section 3: `fit_model()`, the one function that fits, pools and records every model. Please review it as new code.

The other sections are for looking things up. [decisions-for-review.md](decisions-for-review.md), section 4, has this round on one page. [reporting.md](reporting.md) says what kind of study this is, which reporting guidelines the paper follows, and what is not yet in the code or the plan.

**What changed, and when**

| When | What changed in R | Mark in this document | Where |
|---|---|---|---|
| Up to pull request 6 (commit `2e8538f`, 2026-12-31) | The scripts follow the text of plan v8: imputation, covariates at time zero, ICU type, one function for every model, records for pooling | No mark | Sections 2.1 to 2.8, and 3 |
| Pull request 7 (commit `4959b92`, 2026-12-31) and the rest of that day | The rules document of 2026-12-23: days with unknown eligibility, hospice as a death in A4 and A5, S3 to S9, the hospital-years of A2. Also the correction of `pearson_r` and the faster bootstrap | **(new)** | Sections 2.1 to 2.8, and 5 |
| 2027-01-01, PI decisions (log, D-69 to D-86) | The outcome of Analysis 3, its competing events and its four checks. S8 without a model. S10 to S14. Dexmedetomidine in the SAT. New SBT rules, a new weight rule and a count of the started trials in Python | **(2027-01-01)** | Section 2.9 lists them |
| 2027-01-01, PI decisions (log, D-87 to D-89), after commit `1641fab` | Two proposed additions to the outcome analysis, for your review: the known-effect test of the daily model (section 3.K of script 345) and the episode models from the landmark (section 5.L). They replace no model of the plan. Mortality is a secondary outcome: labels and text only | **(2027-01-01)** | Section 2.10, and item M1 |
| 2027-01-01, not a decision | The number of R processes follows from the machine. The log says what `glm.nb` reported when quasi-Poisson replaces it | **(new)** | Sections 2.1 and 3.3 |

**What you are asked to decide**

- **Section 1.0:** ten items for the meeting of 2027-01-06. Item M1 comes first: it is about what the outcome models are for. Its two proposed additions are coded (sections 3.K and 5.L of script 345), and you decide which analysis is the main one. Its models with the flowsheet trial are not coded. M9 and M10 are two new questions on Analysis 5.
- **Section 1.1:** six changes that the literature advises. Five are not in the code.
- **Section 1.2:** 30 numbered questions. Questions 6, 29 and 30 are closed.

Please give your advice on each. **The principal investigator (PI) makes the final decision**, and the decision log records it. One decision is yours: which outcome analysis is the main one (D-87, D-88).

**Words and names**

- **"Before"** means commit `0882f68`, your scripts. **"Now"** means commit `1641fab`.
- **"Rules document"** means the team document "SAT/SBT definitions: final rules" of 2026-12-23.
- **"Plan"** means the Excel file of analysis plan v8. "Decisions r32" is row 32 of its sheet Decisions. MV is the sheet Master Variables, OUT the sheet Outputs, OV the sheet Overview.
- **"Log"** means [DECISION_LOG.md](DECISION_LOG.md), which explains the DEV and D numbers.
- **File 1** has one row per ventilator day, **File 2** one row per hospitalization. The changes in how Python makes them are in [changes-python.md](changes-python.md).
- **Scripts:** 01 is `ABTRISE_01_setup_c.R`, 02 `ABTRISE_02_criterion_c.R`, 345 `ABTRISE_345_outcomes_c.R`, 06 `ABTRISE_06_benchmarking_c.R`. The other R files are in `code/helper/`.
- **"Section 4.7"** is always section 4.7 of script 345, the models beyond the plan. Section 2.8 of this document describes it.
- **Output files.** R writes the site name in front of every file name, for example `<site>_A3_endings.csv`. This document leaves it out. The count tables from Python have the site name at the end.

Contents: [1 Open questions](#1-open-questions) · [2 Changes in each analysis](#2-changes-in-each-analysis) · [3 Shared functions](#3-how-the-shared-functions-work) · [4 Outcomes](#4-the-outcomes) · [5 Sensitivity analyses](#5-sensitivity-analyses) · [6 Checks and limits](#6-checks-and-limits) · [References](#references)

## 1. Open questions

### 1.0 Items for the meeting of 2027-01-06

Twelve items, M1 to M12. M11 is the draft of the coordinating center's script, and M12 is three values and choices to confirm. M2 is a proposal, and nothing of it is coded. M1 has two proposed additions that are coded since 2027-01-01, and a proposal that is not coded. M3 to M10 ask about code that exists. The PI decides after your advice. In M1 you decide which analysis is the main one.

**M1. What the outcome models are for: two proposed additions (coded), and the flowsheet trial as the exposure (not coded).**

**(2027-01-01)** The aim, in the words of the PI: the paper validates the EHR signature and moves away from the human flowsheet as a gold standard. The outcome models are there to show that patients who get a trial that the signature detects have the better outcomes that the SAT and SBT trials showed. The flowsheet is an imperfect reference standard, and the outcome models do not judge the signature against it (D-89).

- **(2027-01-01) Two proposed additions now exist in the code, for your review.** Section 3.K of script 345 is the known-effect test of the daily model (D-87). Section 5.L fits the episode models from the landmark, and is proposed as the main episode analysis (D-88). They replace no model of the plan. Section 2.10 describes them.
- **(2027-01-01) You decide** which analysis is the main one: the models of the plan, or these additions.
- **(2027-01-01) Mortality is a secondary outcome** (D-89): the mortality model of Analysis 5 and part 1 of Analysis 4, alive at 28 days. The main known effects are extubation and ventilator-free days. No model changes: labels and text only.

The rest of this item is the earlier proposal on the flowsheet trial. It stays open. It would set two kinds of trial side by side, and the flowsheet is not the standard in it.

- **Now:** Analyses 3 to 5 use the trial of the rules only. The flowsheet trial is used in Analysis 2 (agreement by day) and in Analysis 6 (hospital rates).
- **Proposed:** fit the same models of Analyses 3 to 5 a second time with the flowsheet trial as the exposure (`flowsheet_SAT`, `flowsheet_SBT`), and report the two estimates side by side. Both fits use only the hospital-years that chart the flowsheet (section 2.6), so that they have the same patients and days.
- **Question:** do you agree with this design? If so, please advise on two points: (a) how to compare two estimates from the same patients; (b) whether the proportion of eligible days is the right exposure for a flowsheet that is charted on some days only.
- **(2027-01-01) A design that two advisors suggested.** It is a proposal for you, not a decision:
  1. Fit the same models twice on the same patient-days, once with the trial of the rules and once with the flowsheet trial.
  2. Show both estimates with their confidence intervals.
  3. Compare them by their ratio, with a bootstrap interval that resamples whole patients within hospitals.
  4. State the acceptable margin before looking at the estimates.
  5. As a secondary analysis, use four groups: both trials, the trial of the rules only, the flowsheet trial only, neither.
  6. Repeat the analysis with the exposure lagged by one day, because a switch to CPAP or a T-piece just before an extubation reads as a trial.

  A published example of the outcome model with charted SAT and SBT as daily exposures: Klompas 2016, PMID 27428482.

**M2. Three smaller additions (not coded).** Which of them do you want?

- (a) The reintubation table of section 2.9 (`a3_reintubation_<site>.csv`) with the flowsheet trial.
- (b) A third group of days in the PEEP sensitivity S10: a trial at a PEEP of 6 to 8 (with the advised change 2 of section 1.1). **(2027-01-01)** This group can be described from columns that exist: its trials are the trials of the main rule that are not trials of S10 (`SBT_delivered_2min` = 1 and `SBT_delivered_2min_trial_peep5` = 0). The proposal is a descriptive subgroup, not a third exposure level.
- (c) A model in which an extubation that does not count is its own outcome, for each kind of trial. A stronger association for the rules than for the flowsheet would suggest that the rules read the first step of a comfort extubation as a trial.

**M3. Three more sensitivities: S12, S13 and S14 (2027-01-01).**

- **Now:** each is one more line in each of Analyses 2 to 5 (section 5.1). No figure shows them. S1 and S2 are in two figures: the agreement figure (`fig_A2_metrics.png`, as 2S1 and 2S2) and the delivery rates by ventilator day (`fig_delivery_rates.png`). S3 to S14 are in no figure.
  - S12, the six eligible hours of the night added up: `2S17_hours_added_up_SAT` and `2S18_hours_added_up_SBT` in `A2_sensitivity_metrics.csv`, `3S12_hours_added_up` in `A3_sensitivity_coefs.csv` (discrete-time model only), and the same label with 4 and 5 in front in `A4_sensitivity_coefs.csv` and `A5_sensitivity_coefs.csv`.
  - S13, every running dose carried for 6 hours in place of 12 (D-83): `2S19_carry_6h_SAT` and `2S20_carry_6h_SBT`, and `3S13_carry_6h`, in the same files.
  - S14, a vasopressor limit of 0.1 in place of 0.2 for the SBT screen (D-84): `2S21_nee_01_SBT` and `3S14_nee_01_SBT`, in the same files. The SAT keeps its primary definition.
- **Questions:** (a) are three more lines in Analyses 2 to 5 acceptable? (b) Should S12, S13 or S14 also appear in a figure, and in which one?

**M4. The model that replaces `glm.nb` when it fails.**

- **Now:** two models without the hospital term use `MASS::glm.nb`: survivors' ventilator-free days (`A4_part2_VFD_patient_only_glm`) and the length of stay (`A5_ICU_LOS_patient_only_glm`). They are the patient-adjusted series of the adjustment figure (`fig_adj_comparison.png`). No main model uses `glm.nb`. It can fail to converge, or find no dispersion. When it fails on one imputed copy, all copies are fitted with quasi-Poisson, so that one kind of estimate is pooled (section 3.3). **(new)** The log line and the column `warnings` then say on how many copies `glm.nb` failed and what it reported. `model_type` in `A4_patient_only_coefs.csv` and `A5_patient_only_coefs.csv` names the model that was fitted. In the run on the synthetic release, the model of ventilator-free days took this path.
- **Question:** is this what you want when `glm.nb` fails? Options: (a) quasi-Poisson on all copies, as now; (b) no value for that model; (c) another model, which you name.

**M5. The share of rows that a complete-row model leaves out.**

- **Now:** the main models impute missing covariates, and complete rows are the sensitivity (`A345_complete_case_coefs.csv`, `A6_complete_case_coefs.csv`). Script 01 prints for each analysis the share of rows with a gap in an exposure, a covariate or, in A4 to A6, the outcome. It warns above 15%. The numbers are in `missingness_analysis_level_summary.csv` (`pct_excluded`), and `missingness_analysis_level_pervar.csv` names the variables. The A3 line counts all ventilator days 1 to 28, not only the rows of the model. `exclusion_waterfall_a345.csv` gives the patients of each main model and of its complete-row model.
- **Item:** please look at this share at each site before you read the complete-row sensitivity, and before you set the number of imputed copies (question 9).

**M6. Small counts in the shared files: decided (2027-01-01).**

- **Now:** the PI decided (D-93). Counts of 1 to 10 are hidden in a new last step, and a second count where a total would give one back. Your scripts do not change for this: they write full results, which stay at the site. Section 2.14 says what the files look like.
- **Question:** do you need a file or a figure that now stays at the site? The list of shared files is `SHARED` in `code/helper/disclosure.py`.

**M7. The four checks of the Analysis 3 outcome use the imputed copies of the main rule** (section 2.9). The imputation model holds the events of the main rule, not those of the check. Is that acceptable, or should each check impute again?

**M8. One competing level in Fine-Gray** (sections 2.2 and 4.1). `event_fg` = `competing` holds five kinds of ending. `A3_ending` and `A3_endings.csv` keep them apart. The cumulative incidence files show them as one curve. Should the cumulative incidence show them apart?

**M9. Whole days of the ICU stay (2027-01-01).**

- **Now:** the ICU stay is rounded up to whole days after the first (`ceiling`, in the data section of script 345). A stay of 1.01 days becomes 2, and the value 1 needs exactly 1.0 days. So the counts of the zero-truncated model effectively start at 2.
- **Question:** is that the intended count?

**M10. Early deaths and the mortality model of Analysis 5 (2027-01-01).**

- **Now:** the mortality model runs on the patients of the ICU-stay model, which leaves out stays of under one ICU day (`with_a5_outcomes` in script 345). Early deaths are then out of the mortality model.
- **Question:** is that intended? Question 22 and the advised change 5 of section 1.1 are about the same patients.

An independent review of the models found the points of M9 and M10.

**Also still due from you (D-80):** the test of the two options for a patient without any weight: a stand-in weight, which the code now uses, or a minimum dose (section 1.3).

**M11. (2027-01-01) The draft of the coordinating center's script (D-92).**

- **Now:** `code/coordinating/` holds a first draft that checks the folders of the sites, pools them and draws the figures (section 2.13). Its README lists every choice, each a named setting.
- **Questions:** (a) do you want to use this draft, change it, or keep your own script? (b) Random effects with REML and the modified Hartung-Knapp interval: with 2 to 4 sites this interval is very wide. Is it the interval to report, and from how many sites on do you report a prediction interval? (c) A site that dropped a covariate is left out of the pooled estimate by default (`REQUIRE_SAME_COVARIATES`). Should it be pooled with a note instead? (d) The hospitals are the only level of the mixed model of agreement and delivery: hospitals are not nested in sites. Do you agree? (e) Which models are primary in the pooled tables (`PRIMARY_MODELS`)? (f) The mixed model of the hospitals is fitted from 5 hospitals on (`MIN_HOSPITALS_FOR_MODEL`), and below that the counts are added up. An independent review found that its profile likelihood interval is too narrow with few hospitals, because it does not allow for estimating the variance between hospitals: in made-up data it covered the true share about 90 times in 100 with 5 hospitals and 93 with 10. A t distribution with (hospitals - 1) degrees of freedom covered 95 or more. Which interval, and from how many hospitals? The variance between hospitals, the median odds ratio and the intraclass correlation have no interval yet. (g) The count tables of ventilator-free days and ICU stay (D-91) give exact quartiles only when every count is there. If a site must hide counts under 10, the long stays are the first to go, and the pooled quartiles are then not known: the script says "not available" and names the site. If small counts must be hidden (M6), the sites should write the long stays as one row, such as "30 days or more". From which day on?
- **Not built, for your view:** the pooled models of Analysis 6, leaving one site out in turn, and a Bayesian interval for few sites.
- **(2027-01-01) What a literature search advises on these choices.** It is advice for you, not a decision, and nothing of it is coded:
  1. **Two or three sites:** a Bayesian random-effects model with a weakly informative half-normal prior on the variance between sites as the main estimate, and the modified Hartung-Knapp interval beside it. From four or five sites on, the modified Hartung-Knapp interval (Röver 2015, PMID 26573817; Friede and colleagues, doi:10.1002/jrsm.1217; Seide 2019, doi:10.1186/s12874-018-0618-3).
  2. **The mixed model of the hospitals:** the search suggests a parametric bootstrap or a Bayesian model for the intervals. We found no paper that tests this for a share with few hospitals, so it rests on our own simulation: see question (f) above.
  3. **Sites with other covariates:** odds ratios and hazard ratios that are adjusted for different covariates do not estimate the same quantity, so they should not share one pooled estimate. Pool the sites with the common covariates as the main result, and all sites as a sensitivity (Daniel and colleagues, doi:10.1002/bimj.201900297). The draft default, `REQUIRE_SAME_COVARIATES <- TRUE`, does the first part.
  4. **Small counts:** share the distribution of a skewed outcome as counts in bins with a minimum size, and say how much the hidden counts can move the pooled quartiles.
  5. **Agreement:** one model for positive and negative percent agreement together (bivariate), with the variance of each hospital from resampling its patients, in place of one model per metric (Reitsma 2005, PMID 16168343).
  6. **Imputation:** imputing within each site and pooling the site estimates afterwards is sound as the main analysis.
  7. **Negative control outcome:** state one beforehand and report its association. The search found no established negative control for ICU studies of weaning.

**M12. (2027-01-01) Choices of the PI to review (sections 2.14 and 2.15).**

- **The reference patient of Analysis 6 (D-96).** The values the PI agreed to on 2027-01-01: 65 years, male, Charlson index 3, SOFA 7, FiO2 0.40, PEEP 5, sedated, no vasopressor, medical ICU. Do you agree? Or do you prefer an average over one common population, which the literature search advises as the main rate? **A published alternative of CLIF** is in the proning study (Crit Care Med 2026, doi:10.1097/CCM.0000000000007148): each site fits the model, the coefficients are pooled into one global set, each site calculates the expected rate of each hospital with that set, and one Bayesian model compares the hospitals. All hospitals are then adjusted in the same way. It needs a second, short run at each site on File 1, which the site keeps, so it can be decided after the first run. It is written (D-97, section 2.15).
- **The ICU stay of the landmark models counts from the landmark (D-94).** Do you agree? It matters only if these models become the main episode analysis (M1). The proning study counts ventilator-free days from its own time zero, the time a patient became eligible, and not from the intubation or the admission.
- **The ranges of Table 1 (D-95)**, `TABLE1_GRIDS` in `code/helper/site_summaries.R`. Are they fine enough? They cannot be changed after the sites have run. The proning study reports means with standard deviations only, which `table1_pooling.csv` also gives exactly. The CLIF study of renal replacement therapy (preprint, doi:10.21203/rs.3.rs-11775140/v1) weights the medians of the sites, which is an approximation.

### 1.1 Six changes that the literature advises (five not implemented)

We searched Consensus on 2026-12-31 for each question that a paper can answer. We read abstracts and excerpts, not whole papers. For six methods, the literature does not support what the code does now. **Five of the six changes are not in the code.** The sixth came with the PI decisions of 2027-01-01 (D-77). Please say what you recommend for each, and why. The PI decides. Codex and Gemini were asked about changes 1, 2, 3, 5 and 6 without seeing our view, and advised the same. They should be settled before any site runs the models.

| | Advised change | Where | What the code does now | Questions |
|---|---|---|---|---|
| 1 | Do not use the proportion of days over the whole ventilation as the exposure of a main result. It is known only after the follow-up has started. Count the exposure up to a landmark and start the follow-up there, or let the day-level model be the only primary one | A3 Fine-Gray, A4, A5 | Uses that proportion. Landmark exposures existed only in section 4.7 of script 345. **(2027-01-01)** Section 5.L now fits the plan's episode models from the landmark, as a proposal beside them (D-88, section 2.10). You decide which is the main one | 19, 22, M1 |
| 2 | Separate "not eligible" and "eligibility unknown" from "eligible, no trial", each with its own indicator | A3, A4, A5 | Not eligible counts as no trial. Unknown days are left out of the day-level models, and are not marked anywhere else | 2, 3 |
| 3 | Replace the negative binomial for survivors' ventilator-free days with a beta-binomial, which cannot predict more than 28 days, or add it beside | A4 part 2 | Negative binomial, as in the plan | 4 |
| 4 | Add a patient intercept, and use one reference patient for all sites | A6 | Hospital intercept only, and a reference patient per site | 20 |
| 5 | Keep patients with less than one ICU day in the mortality model | A5 | Leaves them out of both models | 22, M10 |
| 6 | Censor at the exact elapsed time, not at a count of ventilator days | A3 Fine-Gray | **(2027-01-01) Done:** every event and every end of follow-up has its exact time (`A3_time`, D-77). Before, a patient without a known extubation or death was censored at `n_vent_days` | 29 |

Smaller additions, also **not implemented**: a penalized model when SAT or SBT itself has a group without events (10), intervals that suit few events (16), the number of imputed copies set for each site (9), a 24-hour landmark beside the 48-hour one (19), and no fixed limit of 10 patients for the confounders (13).

One point is not among the questions. The day-level models of A3 adjust for SOFA, FiO2, PEEP, sedation and vasopressor of the day before. An earlier SAT or SBT can change these values. Ordinary adjustment is then biased for the effect of a whole sequence of trials (Robins 2000). The estimate can be read as the association of a trial with extubation on the same day, given the state of the day before. We suggest reporting it that way. Do you agree? A marginal structural model could be a sensitivity analysis. It has been used for daily sedatives in critically ill children (Mody 2018). **(2027-01-01)** The known-effect test of section 3.K asks narrower questions of the same model: eligible days only, a trial that held, a trial not cut short, and the trial of the day before (D-87, section 2.10).

### 1.2 Questions

Please answer each with the letter you recommend, or "as it is now". The PI decides. The line **Literature** says what the papers support. It says so when we found nothing or did not search.

Questions 6, 29 and 30, and the part of question 24 on S8, are closed. They keep their numbers, because the log and other documents refer to them. All other questions are open.

**These can change the main results**

1. **Your own copy of the R scripts.**
   - The log says that the Excel plan is the only specification and that no newer scripts exist (D-54). The code was written on that basis. If you have changed your own copy since `0882f68`, two versions exist and would give two sets of results.
   - Options: (a) you have no newer version; (b) you have one, and we compare the two script by script before any site runs.

2. **Days and patients without an opportunity** (Decisions r31, open).
   - Options: (a) add indicators for "not eligible"; (b) use eligible days only; (c) leave it as it is.
   - Now: (c). A day that was not eligible has exposure 0, like an eligible day without a trial. A patient who was never eligible has a proportion of 0, like a patient who never got a trial. This holds for A3, A4 and A5. Only section 4.7 has the indicators.
   - Why it matters: patients who are not eligible are often sicker. Part of a trial's apparent benefit can be the benefit of being eligible.
   - **Literature: advises a change, (a).** Days on which a treatment cannot be given break the assumption that every patient could have received it (Zhu 2021). A study of ventilated ICU patients found that a variable for "could not be treated" is often a time-dependent confounder and is essential in such data (Jensen 2024). With the indicator in the model, the estimate for a trial compares eligible days only.

3. **Days on which eligibility is unknown (new).**
   - Options: (a) treat them as not eligible, exposure 0; (b) leave these days out; (c) keep them, with an indicator (`SAT_elig_unknown`, `SBT_elig_unknown`).
   - Now: (b) in the discrete-time and Cox models, as the rules document asks for the SBT (DEV-25). Since 2026-12-31 both trials also have unknown days when the entries of a paralytic ended without a charted stop (DEV-27), and these are left out too. **(2027-01-01)** An SBT day that fails only because the ventilator was in the mode category Other is unknown too (D-71). A vasopressor dose charted without a weight is now converted with another weight of the patient, or with the site median, so such a day is no longer unknown (D-79, D-80). In Fine-Gray, A4 and A5 an unknown day is not an eligible day, so it is in neither part of the proportion. A patient with unknown days only has a proportion of 0.
   - Why it matters: a day is left out when either trial is unknown. That also removes the other trial, and the extubation when it falls on that day. `A3_days_left_out.csv` gives the days left out per hospital. It does not give the extubations lost.
   - **Literature: advises (c) in A3, with (b) as a sensitivity.** No paper decides this exact case. The reasoning of question 2 applies: an unknown day should not be counted as a day without a trial. An indicator keeps the patient's rows complete. When missing data carry information, an indicator together with imputation reduced bias in simulations (Sperrin 2020, Choi 2018).

4. **Negative binomial for the survivors' ventilator-free days.**
   - Options: (a) keep it; (b) beta-binomial, as in Lo 2025; (c) model ventilator days among survivors instead; (d) a multistate model.
   - Now: (a), as in the plan.
   - Why: survivors' values are left-skewed, and a negative binomial fits that poorly (Lo 2025). In a simulation the count part of hurdle models rejected too rarely, 2.5% at a nominal 5%, and the authors recommend a multistate model (Renard Triché 2025). Option (c) keeps your two parts. Please check the fit.
   - **Literature: supports two parts, advises a change to part 2, (b) or (d).** Two parts were the most promising of the models compared in four ARDS trials (Verghis 2023), and they work with a cluster effect (Lo 2025). For the count part the evidence is against the negative binomial (above). In its favour: simpler models still estimated the group means adequately in one trial, although they fitted poorly (Granholm 2023). Part 2 compares survivors only. That can mislead when the exposure changes survival (Harhay 2019).

5. **Whole days for the count model.**
   - Options: (a) round down; (b) round to the nearest day; (c) round up.
   - Now: (a), because `nbinom2` expects whole numbers. The setup script rounds down, so the descriptive tables show whole days too.
   - **Literature: not searched.** This is a detail of the model chosen in question 4. With a beta-binomial or a multistate model, please check whether rounding is still needed.

6. **Live extubation. (2027-01-01) Closed: decided by the PI (D-73).**
   - The window is 48 hours, and a discharge to hospice counts like a death: an extubation followed by death or by a discharge to hospice within 48 hours is no event. Two of the four checks change the window: every extubation counts, and 7 days (section 2.9). The 12 hours of the plan are gone.
   - The day is still read from `extubation_day`, not from `extubated`, which is 0 when the patient dies later on the same day.
   - Why 48 hours: the consensus on weaning defines success as extubation without ventilatory support for 48 hours, and counts death within 48 hours after the extubation as failure (Boles 2007). Of 67 studies in a review, 30 defined extubation failure at 48 hours and 5 at 7 days (Torrini 2021). The rule needs no knowledge of why the tube was removed, which CLIF does not record.
   - Time to death after a terminal withdrawal of ventilation: in 1,505 adults who died, the median was 0.9 hours and the upper quartile 5.5 hours, and most died within 24 hours (Cooke 2010). Two other US cohorts found medians of 0.6 and 0.9 hours (Long 2015, Huynh 2013). A small Brazilian cohort found 2 days (Lacerda 2020), so a window of 12 hours misses some.
   - No study gives the time from a comfort extubation to the discharge to hospice. For that part the 48 hours are a judgment, and the check of 7 days shows how much depends on it.
   - `death_window_28d.csv` still counts the deaths in each window. Your view on the models is asked in items M7 and M8 of section 1.0.

7. **Two sources of death.**
   - Options: (a) combine them; (b) recorded death time only, with an unknown date left out, as in MV r52; (c) discharge only.
   - Now: (a), decided by the PI (D-49). Option (c) is a sensitivity in section 4.7. Please say whether the models need anything else for it.
   - Why: death records are incomplete and disagree between sources (Wang 2026), and a composite is closer to the truth (Curtis 2018).
   - **Literature: supports (a).** Adding outside sources raised the sensitivity for death in several large US databases (Curtis 2018, Zhang 2021). Missing deaths biased hazard ratios little when sensitivity was high, and more when it was low (Carrigan 2019). These are cancer cohorts. The share of linked deaths differs between sites, so (c) may be worth keeping as a sensitivity.

8. **Hospice (new), and the A5 outcome.**
   - Options: (a) hospice counts as a death in A4 and A5 but not in A3; (b) it counts everywhere; (c) deaths only everywhere.
   - Now **(2027-01-01)**: (b). In A4 and A5 a discharge to hospice is a death (DEV-23), and deaths only is a sensitivity. In A3 it counts with the deaths since D-73: on the ventilator it is a competing event, and within 48 hours after the first extubation that extubation does not count. The check `hospice_never` keeps the rule before. Until 2027-01-01 it was (a), decided by the study team.
   - Please check: a patient extubated on day 5 and sent to hospice on day 8 is still an event in A3 and a death in A4, because the discharge comes more than 48 hours after the extubation. The check `7d` counts this extubation as a competing event. The plan also asks how to pool A5 while sites switch the outcome (Decisions r46).
   - **Literature: supports hospice as death in A4 and A5. Nothing found on leaving it out of A3.** Hospice use shifts in-hospital mortality between hospitals (Law 2024). In trauma care, 20% of centers changed their performance status when hospice patients were counted as survivors (Kozar 2014). Two recent papers compare the composite with 30-day mortality directly (Prescott 2025, Law 2026). We could not see their results, so please read them. For A3, no study gives the time from a comfort extubation to the discharge to hospice, so the 48 hours are a judgment there (question 6).

9. **Imputation.**
   - Options: (a) as now; (b) patients as a level in the day-level imputation, which is stricter and much slower; (c) imputation built around each survival model (`smcfcs`), which does better when effects are large (Bonneville 2022).
   - Now: (a), 20 copies, days imputed one by one. The log asks you to confirm three details of section 3.4: the first day takes the time-zero values, a day uses the mean of the patient's other days, and survival times enter as cumulative hazards (D-55).
   - Also: is 20 enough? A common rule asks for at least as many copies as the percentage of incomplete rows.
   - **Literature: supports (a), with a condition.** Imputing row by row did well in many longitudinal settings (Huque 2018, Cao 2022). The imputation should still reflect the grouping used in the analysis (Wijesuriya 2025). The number of copies should follow the amount of missing information: at least the percentage of incomplete rows (White 2011), or a two-step calculation (von Hippel 2018). So 20 is a minimum, not a fixed number. For Fine-Gray, option (c) also exists (Bonneville 2025).

10. **Groups in which nobody has the event** (section 3.2).
    - Options: (a) fix the infinite coefficient and estimate the rest; (b) a penalized model (Firth); (c) drop the covariate.
    - Now: (a).
    - Why: for a covariate, (a) keeps the full adjustment. When SAT or SBT itself has such a group, its estimate stays empty here, and Firth's method would give one.
    - **Literature: supports (a) for a covariate, advises an addition for SAT and SBT, (b).** Penalized likelihood is the usual advice for separation (Heinze 2002, Mansournia 2018, Šinkovec 2019). It has limits: Firth's method kept considerable bias in sparse data in one comparison (Gosho 2021), and it distorts predicted probabilities (Hashibe 2026). So it could serve for the estimate of SAT or SBT, and not for the A6 rates.

11. **When does a fit count?** (section 3.3)
    - Options: (a) only a converged fit with finite estimates; (b) keep every number, with a warning, as before.
    - Now: (a). Whether an estimate is finite is decided from the data, before the fit **(new)**. It is our own code, so please review it. Please also confirm the rule that two optimizers must agree within 0.01.
    - **Literature: nothing found on our own test or on the limit of 0.01.** The principle behind the test is published (Correia 2026). What supports the aim: separation often goes unnoticed because of limits of the software (Mansournia 2018).

12. **When some of the 20 copies fail** (section 3.3).
    - Options: (a) pool the copies that worked and say so; (b) report no value.
    - Now: (b) **(new)**. All 20 copies must give an estimate. If one copy does not, for example because it did not converge, the model has no value at this site. Before, the copies that worked were pooled (D-55 (8)).
    - Why: Rubin's rules need every copy, and the copies that work can be a selected group. The cost: one copy that does not converge takes the whole model of a site away.
    - **Literature: only indirect.** A review of simulation studies says that failures can be systematic, and that they must always be counted and reported (Pawel 2025). This supports (b), or (a) with a clear report. `n_copies` and `n_copies_fitted` show how many copies failed at each site.

13. **Fewer than 10 patients in the smaller group.**
    - Options: (a) apply the limit to every 0/1 covariate; (b) to the ICU indicators only.
    - Now: (a). Sex is exempt, because it is text in the code.
    - **Literature: does not support a fixed limit.** The evidence for the related rule of 10 events per variable is weak (van Smeden 2016), and it can be relaxed when the aim is to adjust for confounding (Vittinghoff 2007). With very few events, bias is real (Peduzzi 1996). Dropping a covariate also means that sites adjust for different things. We advise (b), or a penalized model that keeps all covariates.

14. **Frailty in the Cox model.**
    - Options: (a) gamma frailty with `frailty()`; (b) normal effects with `coxme`.
    - Now: (a), because the plan asks for it. The help page of `frailty()` says that `coxme` has superseded it.
    - **Literature: supports (a).** A wrong shape of the frailty changed absolute risks, not relative risks (Gasparini 2019). In another study the bias was generally at most 10% (Hsu 2007).

15. **ICU type.**
    - Now: mixed neurological and neurosurgical units count as neuro, cardiothoracic units as cardiac, and every type outside the plan's five as other (D-54). `icu_type_coding.csv` shows the coding of each site.
    - Options: (a) keep; (b) tell us another coding.

16. **Confidence intervals.**
    - Options: (a) Wald type for all models; (b) profile likelihood where there is one copy and no hospital term.
    - Now: (a). Before, a site with one hospital got profile intervals in its logistic models, and the models without the hospital term did too.
    - Why it matters: the two differ when events are few.
    - **Literature: supports (a) when events are many, advises (b) when they are few.** Profile intervals did better in sparse data (Heinze 2002, Bull 2006). Robust Wald intervals can perform poorly in Cox models with few events (Shao 2026).

**Covariates and time**

17. **Time.**
    - *Time zero.* Options: (a) the calendar day of the intubation, as in the plan (MV r82-86); (b) the first 24 hours after the intubation. Now: (a). For an intubation at 23:00 this day is mostly before the ventilation. For one at 01:00 it is mostly after it. File 2 already has `SOFA_24h`, `FiO2_24h`, `PEEP_24h`, `vaso_24h` and `sedation_24h` for (b).
    - *Clock of the day-level models* (Decisions r26, open). Options: (a) the number of the ventilator day; (b) elapsed days since the intubation. Now: (a).
    - **Literature: no direct evidence for time zero, the clock was not searched.** The principle is that baseline values come from the start of follow-up, not later (Hernán 2016). Both windows can hold values from after a first trial. We advise (a) for time zero, with (b) as a sensitivity.

18. **Missing Charlson index, and the vasopressor.**
    - *Charlson index without ICD-10 codes* (Decisions r39, open). Options: (a) impute; (b) set to 0. Now: (a). A missing score stays missing in File 2 (D-60).
    - *Vasopressor.* Options: (a) 0/1, any charted row of the day before; (b) add the mean or maximum dose. Now: (a), as in the plan (MV r79). A vasopressor at an unknown dose counts as 1, and no data counts as 0. File 1 now has `NEE_prior_mean` and `NEE_prior_max` for (b) **(new)**. No model uses them (D-59).
    - **Literature: supports imputing the Charlson index. The vasopressor was not searched.** In health records a missing diagnosis and a negative one are hard to tell apart (Wells 2013). Imputation can reduce the bias, but not in every case (Weberpals 2024, Zhou 2023). Setting it to 0 could be a sensitivity.

19. **Landmark and the analyses beyond the plan.**
    - The plan proposes a 24-hour landmark (Decisions r27). The PI decided on 48 hours, as a sensitivity (D-48).
    - Options: (a) 48 hours only; (b) 24 hours as a second sensitivity. And for the other analyses of section 2.8: keep or drop.
    - **(2027-01-01)** Section 5.L of script 345 now fits the plan's own episode models from the 48-hour landmark, as a proposal (D-88, section 2.10). The landmark models of section 4.7 are unchanged.
    - Why 48: a patient intubated after midnight has no opportunity for a trial before 24 hours. The time should be set beforehand on clinical grounds (Dafni 2011). A landmark pulls estimates toward no difference and loses power, and a time-dependent model is sturdier (Wan 2026). Your day-level model is one.
    - **Literature: supports (a), plus (b).** Choose the landmark before the analysis, on clinical grounds, and look at more than one (Morgan 2019). In simulations a landmark did well when effects were small, and the time-dependent model had no bias (Mi 2016). An ICU study agrees on the time-dependent model and warns that a landmark can be biased (Jones 2016).

20. **The A6 rate.**
    - Options: (a) reference patient at the site medians; (b) one reference patient for all sites; (c) risk-standardized rates.
    - Now: (a), the interim rule of the plan. The PI decides (Decisions r41).
    - Also: should the medians be over patients instead of days, and should the reference ICU be the most common type of the site?
    - Also: a patient has many days in this model, and the model has no patient term. The standard errors ignore this. `icc_patient` was meant to show it, but it is 1 when each patient has one day. Options: (a) keep; (b) add a patient intercept.
    - **Literature: advises one reference patient for all sites, and a patient intercept.** Leaving out a level makes standard errors too small (Schmidt-Catran 2015) and moves its variance to the levels that stay (Leyland 2020). So the median odds ratio may be affected too. A rate standardized to each hospital's own patients should not be used to compare two hospitals directly (Shahian 2008). A common standard is preferred for that (Keele 2023, Goldberg 2026). One reference patient for all sites is such a standard. The method can change the ranking (Wu 2021). With few hospitals, the variance between them is itself biased (McNeish 2016), so the number of hospitals could be shown beside the median odds ratio.

**Who is in the analysis**

21. **Patients without a ventilator day.**
    - Options: (a) leave them out of A2 to A6; (b) leave them out of the day-level A3 only, and keep them in A4 and A5.
    - Now: (a), as before. The flow diagram calls them "never at risk in Analysis 3" **(new)**, but they are left out of every analysis.
    - Why: the rules document says to keep them in the outcomes of the hospitalization. With (b) their exposure would be 0 (question 2), and their time-zero values would be imputed.
    - **Literature: no direct evidence.** These patients had no day on which they could have had a trial. Giving them exposure 0 adds early deaths to the group without trials, which is the bias of question 22. We advise (a), with their number and deaths in the flow diagram.

22. **Exposure and stay in A4 and A5.**
    - *Days after the outcome.* The proportions use the whole ventilation, so also days after day 28 (A4) and after the ICU stay (A5). Options: (a) keep; (b) stop at day 28 with `SAT_prop_final_primary_28d` and its siblings, which are in File 2. Now: (a).
    - *Less than one ICU day.* Options: (a) out of both A5 models; (b) out of the length-of-stay model only. Now: (a). Early deaths are among those left out of the mortality model.
    - **Literature: advises a change in both.** *Days after the outcome.* An exposure built from information after the start of follow-up creates bias (Hernán 2016, Hernán 2024, Fu 2026). Competing risks can make it worse, and leaving out the early time does not fully repair it (Yang 2024). A proportion over the whole ventilation is such an exposure. It also depends on how long the patient was ventilated. In a simulation, exposure over the whole period was biased, and time-varying, landmark and clone-censor-weight methods were not (Duchesneau 2022). An ICU simulation found that a standard Cox model favours the treatment and that logistic regression may be biased too (Jones 2016). Stopping at day 28 is better than now, but does not solve it. The Fine-Gray model cannot simply take a daily exposure instead (Austin 2019). Section 4.7 already has landmark exposures. That model would need the severity covariates. **(2027-01-01)** Section 5.L has them: it fits the plan's episode models from the landmark, with the covariates at time zero (D-88). *Less than one ICU day.* Selecting patients because they survived long enough is selection bias (Yang 2024). We advise (b).

23. **Which hospital-years enter A2 (new).**
    - Now: a hospital-year is in when at least 10% of its hospitalizations have any field of the trial charted on a ventilator day (D-61), and a delivery field is charted, with any answer (D-100). The log asks you to confirm four choices: the 10%, with 50% as a sensitivity; the year is that of the intubation; a screen counts for the 10%, but screens alone are not enough; and the agreement in A6 uses the same days. SAT and SBT are judged apart. Days without a hospital are left out, because they belong to no hospital-year. A site that names no hospital at all counts as one hospital.
    - Also open: there is no minimum number of hospitalizations in a year. At a site that shifts the dates of each patient, the year is not a real year, so the rule sorts patients by chance there. Options for such a site: (a) as now; (b) judge the hospital as a whole.
    - **Literature: no limit found.** No paper in our search gives 10% or any other limit. Checking only some records can bias sensitivity and specificity strongly (Bhasin 2024). A hospital that never charts gives no information on agreement, so a rate of 0 should not enter it. This supports the same rule in A6.

24. **The sensitivity definitions of the trials (new).**
    - Please confirm the list S1 to S14 in section 5.1 and in which analyses each one runs.
    - Should Fine-Gray run them too? It is co-primary. Now only the discrete-time model does in A3.
    - **(2027-01-01)** S12, S13 and S14 are new. Item M3 of section 1.0 asks about them.
    - S8 counts an extubation soon after the stop as a delivered SAT. **(2027-01-01)** This part is closed: the PI decided on the advice below (D-76). S8 has a rate in `delivery_rates_by_hospital.csv` and no model. Before, the log kept it out of A3 and used it in A4 and A5 (D-57).
    - **Literature: advises no model for S8.** The extubation drives the ventilator-free days and the stay. An exposure must not contain later information (Hernán 2016). It can be described in A2 or A6.

**Files and pooling**

25. **What the coordinating center reads.**
    - **(2027-01-01)** A draft of a coordinating center script is now in `code/coordinating/` (section 2.13, item M11). Its setting for the version is `EXPECTED_DEFINITIONS_VERSION`.
    - Please set `EXPECTED_SPEC_VERSION` in the coordinating center script to `2027-01-01-rules-11` **(2027-01-01)**. Do not pool with results made under an earlier version: the SBT rules and the outcome of Analysis 3 differ.
    - **(2027-01-01)** The competing event in the Analysis 3 files is now called `competing`, not `died`: it also holds hospice, tracheostomy and leaving on the ventilator (`A3_fg_cumulative_incidence.csv`, `A3_fig_cif_curves.csv`). New files: `A3_outcome_checks_coefs.csv` and `A3_endings.csv`. New labels: `3S10_trial_peep5_SBT`, `3S11_night_peep5_SBT`, `3S12_hours_added_up`, `3S13_carry_6h` and `3S14_nee_01_SBT` in `A3_sensitivity_coefs.csv`, the same with 4 and 5 in front in the A4 and A5 files, and `2S15_trial_peep5_SBT`, `2S16_night_peep5_SBT`, `2S17_hours_added_up_SAT`, `2S18_hours_added_up_SBT`, `2S19_carry_6h_SAT`, `2S20_carry_6h_SBT` and `2S21_nee_01_SBT` in `A2_sensitivity_metrics.csv`. The label of S3 ends in `dex_off_SAT` now, not `dex_ok_SAT` (D-78). The A4 and A5 sensitivity files have no S8.
    - **(2027-01-01)** Two more new files, from the proposed additions of section 2.10: `A3_known_effect_tests.csv` in `A3_tte_outcomes/models/` (section 3.K, D-87) and `A345_landmark_coefs.csv` in `A5_mort_outcomes/models/` (section 5.L, D-88).
    - New columns in the coefficient files: `log_estimate`, `warnings`, `n`, `hospital_variance`, `hospital_icc`. The columns `effect` and `group` are gone. `std.error` is on the log scale in every file. A coefficient without a finite estimate has an empty row.
    - The plan calls Fine-Gray co-primary. The model name `A3_secondary_finegray` and the file `A3_fg_secondary_coefs.csv` still say secondary. Options: (a) rename; (b) keep the names so that your script still reads them.
    - `derived_qc_daylevel.csv` is not written, because the plan says the check needs revising. What should it do now?

26. **Impossible values.**
    - Options: (a) remove the row; (b) blank the value and impute it.
    - Now: (b) for ventilator settings and vital signs, which Python blanks before any rule **(new, D-09)**. For what is left, R still removes the row, as before: SOFA, FiO2 and PEEP of the day before, age, Charlson index, their means and VFD-28. One such value removes the whole day, and that day can hold the extubation.
    - **Literature: supports (b).** In a cohort of 309,556 patients, dropping records with missing data changed the patients' average characteristics and the incidence of the outcome. Imputation avoided this (Quesada 2024). That study is about missing values, not impossible ones.

27. **Small groups in shared files.** Some files have a row for a hospital and age group with a single patient. The new files per hospital have no minimum either. The plan sets none. The log says that CLIF projects share no group under 10 (D-58), but only one Python table applies it. The PI must set the rule. Which files would you need in full? Item M6 of section 1.0 puts this to the meeting.
    - **(2027-01-01) Decided (D-93):** counts of 1 to 10 are hidden.
    - **Literature: no agreed limit.** Hiding small counts is common, but alone it does not always protect them: hidden cells can be calculated from the totals (Matthews 2016). Leaving out or combining such rows, and not sharing the totals that reveal them, would avoid this.

28. **A reference we cannot find.** The plan cites "Hajage, NEJM Evidence 2025" for the two-part model. PubMed lists no article by Hajage in that journal. Hajage 2025 is in AJRCCM and is about multistate models. Which paper did you mean? The scripts no longer cite it for the two-part model. `outcomes.R` cites Hajage 2025 for the daily states only.
    - **Literature: not found.** Consensus did not find the paper either. For two parts, Lo 2025 and Verghis 2023 can be cited instead.

**Two times that are not exact (new)**

29. **When a patient without a known extubation or death is censored in Fine-Gray. (2027-01-01) Closed: decided by the PI (D-77).**
    - Options: (a) at `n_vent_days`, at most 28; (b) at the elapsed time to the end of the first ventilation, `index_imv_hours / 24` in File 2.
    - Now **(2027-01-01)**: (b), with the PI decisions of 2027-01-01 (D-73, D-77). The time is `A3_time` of File 2. A tracheostomy, a discharge to hospice on the ventilator and leaving the hospital on the ventilator are now competing events, which need their exact time. Two groups are still censored: a patient whose end of ventilation was not charted, at the last ventilator record (D-45), and a patient still in the first ventilation at day 28. Before, it was (a), as the plan says (MV r59). Please tell us if you see a problem with (b).
    - Why it matters: `n_vent_days` is a count of ventilator days. Extubation and death use the exact elapsed time. A short first night is no ventilator day, so the count can be lower than the elapsed time. It can also be higher. Such a patient can then leave the risk set too early or too late.
    - **Literature: advises a change, (b).** The Fine-Gray model weights patients by the distribution of the censoring times. In simulations, a wrong censoring distribution gave more bias and variance (Donoghoe 2017).

30. **Waking up charted after the extubation: decided, no answer needed.**
    - The PI decided on 2026-12-31 (DEV-28). `SAT_awakening_summary.csv` now has three groups 4 hours after the interruption: awake on the ventilator, extubated before waking up was charted, and not awake. A RASS after the extubation no longer counts. No model uses it.

### 1.3 Decided by the PI, or for the PI to decide

These change the models too.

- **(2027-01-01)** Decided (D-78): dexmedetomidine may keep running during the primary and the modified SAT, as the team agreed on 2026-12-23. "Must stop" is the sensitivity S3. From 2026-12-31 until then it was the other way round (DEV-17).
- **(2027-01-01)** Decided (D-72 to D-77, section 2.9): the two PEEP sensitivities S10 and S11, the outcome of Analysis 3 and its four checks, and S8 as a rate only.
- **(2027-01-01)** Decided (D-81, D-82): the six eligible hours of the night must be in a row, and S12 adds them up.
- **(2027-01-01)** Decided (D-83): the infusion limit of 12 hours is final. S13 carries every running dose, of every drug, for 6 hours.
- **(2027-01-01)** Decided (D-84): S14 has a vasopressor limit of 0.1 for the SBT screen. The main rule keeps 0.2.
- **(2027-01-01)** Decided (D-85): started trials are counted by how they went on, and none is called "failed". A count table from Python, no model (section 2.9).
- **(2027-01-01)** Decided (D-79, D-80): a vasopressor dose charted without a weight is converted with any weight of the patient, or with the site median when the patient has none. The SBT eligibility of that day is then known. The log notes that your test of the two options of the meeting of 2026-12-30 is still due: this stand-in weight, or a minimum dose (D-80). **(2027-01-01)** The bounds of the later check of the median weight are fixed (D-86): 50 kg and 120 kg in place of the median weight, or the 5th and 95th percentile of weight by sex at the site. The check is not coded.
- **(2027-01-01)** Proposed by the PI, for your review (D-87, D-88): the known-effect test of the daily model and the episode models from the landmark. They replace no model of the plan, and you decide which analysis is the main one (section 2.10).
- **(2027-01-01)** Decided (D-89): mortality is a secondary outcome. The paper follows STROBE with RECORD, and STARD for the comparison with the flowsheet ([reporting.md](reporting.md)).
- For the PI to decide, after your advice: the reference patient of A6 (Decisions r41, question 20), and the smallest count that a shared file may show (question 27, item M6).

### 1.4 Open points in the code

These are places where the code does not do what one expects from its description. We did not change them.

- **An infinite proportion also costs the other trial its estimate.** When the proportion of one trial separates the outcome, the whole model is empty (D-55). For a daily 0/1 exposure the other trial keeps its estimate.
- **The flow diagram gives one reason for two losses in A3.** Patients whose days are all unknown are counted under "exposure or outcome not known".
- **The check `transfers_censored` fits the two day-level models again without a change (2027-01-01).** A patient who leaves on the ventilator has no more rows in these models, under the main rule too. So the discrete-time and Cox rows of this check in `A3_outcome_checks_coefs.csv` repeat the main models, and only its Fine-Gray row can differ (section 2.9).
- **The share of complete rows that script 01 prints for A3 is not that of the model.** It counts all ventilator days 1 to 28. The models stop at the first extubation and leave out the days with unknown eligibility (item M5 of section 1.0).

## 2. Changes in each analysis

The column **Kind** says what a change is:

- **Correction**: to the text of the plan. The old code did something else, or lacked it.
- **Choice**: the plan leaves it open. We picked one, and you can pick another.
- **Departure**: from the plan.
- **Speed**: the same numbers in less time.
- **Proposal**: an addition for your review. It replaces no model of the plan.

The last column gives the question of section 1.2, or an item M of section 1.0. "None" means that nothing is open.

Words used below:

- **Daily covariates** (`covariates_day`): SOFA, FiO2 and PEEP of the day before, any sedation and any vasopressor on the day before (0/1), age, sex, Charlson index, ICU type.
- **Time-zero covariates** (`covariates_episode`): age, sex, Charlson index, ICU type, and SOFA, FiO2, PEEP, any vasopressor and any sedation on the calendar day of the intubation.
- **ICU type**: 0/1 indicators for surgical, general, neuro, cardiac and other. Medical is the reference.
- **Daily exposures**: `SAT_delivered_primary` and `SBT_delivered_2min`. Both are 0 on a day that was not eligible.
- **Episode exposures**: `SAT_prop_final_primary` and `SBT_prop_final_2min`, the delivered days divided by the eligible days of the followed ventilation. Both are 0 when no day was eligible.
- SAT and SBT are always in the model together.
- **Hospital intercept**: `(1 | hospital_id)`. It is left out at a site with one hospital, where a logistic model becomes `stats::glm`.

### 2.1 Changes that hold for several analyses

| Analysis | What changed | Why | Where | Kind | Question |
|---|---|---|---|---|---|
| A3 to A6 | Every model of the plan goes through one function. A model that cannot be fitted leaves empty estimates and the reason, and the script goes on | The old scripts repeated the same steps for each model | `fit_model()` in `models.R` | Choice | 11 |
| A3 to A6 | Missing covariates are imputed 20 times and pooled. Before, rows with a missing covariate were dropped. Complete rows are now the sensitivity | Decisions r38 | `imputation.R`, `rubin()` in `models.R` | Correction. The details are a choice | 9 |
| A3, A4, A5 | ICU type is in the models | Decisions r37, MV r67-72 | `icu_type()` in `plan.R`, script 01 | Correction | 15 |
| A3 Fine-Gray, A4, A5 | Covariates at time zero, with any vasopressor. Before, episode means without a vasopressor | Decisions r37. Episode means average over days after the exposure (Schisterman 2009, cited in the plan) | `time_zero()` in `plan.R` | Correction | 17 |
| A3 to A6 | The vasopressor covariate is 1 when a vasopressor ran at any charted row of the day, also at an unknown dose | The median of a day is 0 when it ran for less than half the day | `vaso_prior` of File 1, script 01 | Choice | 18 |
| A3, A6 | The first ventilator day has values for the day before: those of the calendar day of the intubation. The plan expects them to be missing | The time-zero values are read from that row | File 1, `time_zero()` | Departure (MV r76-78) | 9, 17 |
| A3 to A6 | Sex other than Female or Male is missing and is imputed. Sex coded 0/1 stops the script | A third group of a few patients cannot be estimated, and nothing says which code is male | `known_sex()` in `plan.R` | Choice | None |
| A3 to A6 | A 0/1 covariate with fewer than 10 patients in the smaller group is dropped | The plan sets 10 for the ICU indicators (MV r68-72) and says "sparse 0/1" for the others (OUT r102) | `check_copies()` in `models.R` | Choice | 13 |
| A3 to A6 | A group in which nobody has the event keeps its rows and gets a fixed effect | Its coefficient is infinite, and the old model still printed a number | `certain_groups()` in `models.R` | Choice | 10 |
| A3 to A6 | **(new)** Whether an estimate is finite is decided from the data. The first version rejected any effect above a factor of e^10 | That limit also rejected large estimates that are finite | `finite_columns()` in `models.R` | Choice | 11, 12 |
| A3 to A6 | A fit that did not converge gives no estimate, only the reason. Before, the numbers were kept with a warning | Such numbers are not estimates | `fit_copy()` in `models.R` | Choice | 11 |
| A3 to A6 | **(new)** A model has a pooled result only when every imputed copy has an estimate. The first version pooled the copies that worked | The copies that work can be a selected group | `fit_model()` in `models.R` | Choice | 12 |
| A3 to A5 | Confidence intervals are Wald type everywhere | All models go through one pooling step | `ratio_table()` in `models.R` | Choice | 16 |
| A3 to A6 | New files for pooling: what each model was, its covariate checks, its covariance matrix | Decisions r45, r48, OUT r100-103, r126 | `export_records()` in `models.R` | Correction | 25 |
| A3 to A6 | **(new)** The imputed copies of a model are fitted at the same time, each in its own R process. The number of processes follows from the machine: its physical cores less one, and at most one process for each 2 GB of memory. The environment variable `ABTRISE_CORES` sets it by hand. Windows uses one process. The log prints the number | A model is fitted up to 20 times. The first version used all cores less one, at most 8 | `cores_to_use()`, `cores_for()`, `GB_PER_PROCESS` and `in_parallel()` in `models.R` | Speed | None |
| A4, A5 | **(new)** When `glm.nb` fails in a model without the hospital term and quasi-Poisson replaces it, the log line and `warnings` say on how many copies it failed and what it reported | Before, the second fit replaced the messages of the first, so the reason was lost | `fit_model()` in `models.R` | Choice | M4 in section 1.0 |
| A3 Fine-Gray, A4, A5 | **(2027-01-01)** The episode models are fitted again from the landmark: the patients still on the first ventilation at 48 hours, with the trials counted up to then (section 2.10) | D-88. The proportion over the whole ventilation is known only when the ventilation is over | Section 5.L of script 345, `at_landmark()` in `outcomes.R` | Proposal | M1 |
| A4 part 1, A5 mortality | **(2027-01-01)** Mortality is reported as a secondary outcome. The models are unchanged | D-89. The trials do not support mortality as a reliable known effect | Labels and text only | PI decision | None |
| All | The specification version is `2027-01-01-rules-11` **(2027-01-01)**. It is written on every model record, and script 01 stops when File 1 or File 2 was made with another version | The definitions changed | `SPEC_VERSION` and `read_analysis_file()` in script 01, `config/abtrise_params.yaml` | Choice | 25 |

All analyses leave out hospitalizations without any ventilator day, now and before (question 21).

### 2.2 A3, time to extubation

| What changed | Why | Where | Kind | Question |
|---|---|---|---|---|
| **(2027-01-01)** The event is the first extubation that is not followed by death or by a discharge to hospice within 48 hours. An extubation that does not count is a competing event in Fine-Gray, at the time of the extubation, and ends the rows of the day-level models without an event. In the version before, the window was 12 hours and only a death counted. At commit `0882f68` any extubation was an event | D-73. Decisions r30 lists the window as open for the PI | `first_extubation.py` (step 05), `episode_events()` and `day_events()` in `plan.R` | PI decision | 6 |
| The extubation day is read from `extubation_day`, not `extubated` | `extubated` is 0 when the patient dies later on the same day. **(2027-01-01)** The day-level models need the day of every first extubation, and `extubation_cancelled` says whether it counts | `day_events()` | Departure (MV r57) | 6 |
| A death ends the patient's rows on the right day. Before, a fraction was compared with a whole number, so almost no death matched | MV r51 | `day_events()` | Correction | None |
| **(new)** The day of the extubation and of the death (`died_today`) comes from File 1. A ventilator day runs from 05:00 to 05:00 the next morning. **(2027-01-01)** An extubation that does not count ends the rows on its own day (`ended_today`). Before, a terminal extubation was counted as a death on the day of the extubation | DEV-21. An extubation at 03:00 used to fall on a date without a row, and the day-level models lost it | `day_events()`, File 1 | Departure (MV r51) | None |
| **(new)** Ventilator days on which SAT or SBT eligibility is not known are left out of the discrete-time and Cox models. `A3_days_left_out.csv` counts them per hospital and trial | DEV-25, DEV-27. "No trial" would be a guess on such a day. **(2027-01-01)** The mode category Other makes an SBT day unknown too (D-71) | `known_days()` in `plan.R`, script 345 | Departure (Decisions r8) | 3 |
| **(2027-01-01)** A discharge to hospice counts with the deaths in A3: on the ventilator it is a competing event on the discharge date, and within 48 hours after the extubation that extubation does not count. No count of deaths changes. In the version before it was not a death in A3, and such a patient was censored | D-73. The same patient sent to hospice with the tube in place or just after it came out is not a weaning success | `first_extubation.py`, `episode_events()` | PI decision | 8 |
| **(2027-01-01)** A tracheostomy, and leaving the hospital on the ventilator, are competing events in Fine-Gray. Before, these patients were censored | D-73. Censoring says that the patient is extubated later at the rate of the others, and a patient with a tracheostomy never is | `first_extubation.py` | PI decision | None |
| **(2027-01-01)** Step 05 decides the events, and File 2 carries them (`A3_event`, `A3_time`, `A3_ending`). R only gives them the names of the models. The third level of `event_fg` is `competing`. An early end of the follow-up counts at its exact time, not at the number of ventilator days | D-77. One definition for the models, the counts and the reintubation table | `first_extubation.py`, `episode_events()` | Choice | 29 |
| **(2027-01-01)** Four checks of this outcome, each with one change, fitted with all three models on the same rows (section 2.9) | D-74 | Section 3.C of script 345, `A3_CHECKS` in `plan.R` | PI decision | M7 in section 1.0 |
| **(2027-01-01)** The known-effect test of the daily model: the discrete-time model, for one trial at a time, in four views (section 2.10) | D-87. The daily models compare a day with a trial with every other day, eligible or not, and the trial and the extubation can fall on the same day | Section 3.K of script 345, `KNOWN_EFFECT_VIEWS` and `known_effect_days()` in `plan.R` | Proposal | M1 |
| Fine-Gray: events after day 28 are censored at day 28. Before, they were moved to day 28 and counted | MV r56-59 | `episode_events()` | Correction | None |
| Fine-Gray: no hospital term. Before, `cluster(hospital_id)` was read as a covariate: the hospital number | Decisions r33 | `hospital_term()` in `models.R` | Correction | None |
| Fine-Gray calls `cmprsk::crr` with up to 100 steps. Before, `tidycmprsk::crr`, which calls the same function and stops after 10 | A large coefficient needs more steps. The estimates are the same where both converge | `subdistribution_hazards()` in `models.R` | Choice | None |
| The cumulative incidence files hold the incidence curves. Before, they held regression coefficients | OV r4 | `cumulative_incidence()` in `plan.R` | Correction | None |
| **(new)** The flow diagram calls patients without a ventilator day never at risk | Rules document | Scripts 01 and 06 | Choice | 21 |

The three models now:

| | Discrete-time (co-primary) | Fine-Gray (co-primary) | Cause-specific Cox (secondary) |
|---|---|---|---|
| **Outcome** **(2027-01-01)** | `extub_live` | `time_fg`, `event_fg`: that extubation within 28 days; death, hospice, tracheostomy and leaving on the ventilator compete | `Surv(vent_day - 1, vent_day, extub_live)` |
| **Rows** | Ventilator days 1 to 28, up to the first extubation or death, with known SAT and SBT eligibility | One per hospitalization | As discrete-time |
| **Exposure** | Daily | Episode | Daily |
| **Covariates** | Daily, and `ns(vent_day, df = 3)` | Time-zero | Daily, no spline |
| **Hospital** | Hospital intercept | None at any site | `frailty(hospital_id, distribution = "gamma")` |
| **Function** | `lme4::glmer`, logit | `cmprsk::crr` | `survival::coxph`, Efron ties |
| **Reported** | Odds ratio per day | Subdistribution hazard ratio | Hazard ratio |

- A death and an extubation that does not count are censored in the day-level models. In Fine-Gray they compete, and so do a discharge to hospice on the ventilator, a tracheostomy and leaving the hospital on the ventilator **(2027-01-01)**. In the day-level models those three only end the rows.
- **(2027-01-01)** The follow-up of Fine-Gray ends without an event when the end of the ventilation was not charted (at the last ventilator record, D-45) and at day 28.
- The incidence curves are Aalen-Johansen estimates for whole days 0 to 28 (`survival::survfit`). The plan names `cuminc`. It gives the same estimate, but it fails when nobody died.
- The sensitivities of the day-level models (under 65, without the hospital term, complete rows) leave out the same days.

### 2.3 A4, VFD-28 in two parts

| What changed | Why | Where | Kind | Question |
|---|---|---|---|---|
| Alive at 28 days means no death within 28 days. Before, no recorded death at any time | Decisions r35, MV r53 | `alive_28d`, script 01 | Correction | None |
| **(new)** A discharge to hospice within 28 days counts as a death on that date: the patient is not alive at 28 days and has a VFD-28 of 0. Deaths only is a sensitivity (`A4_deaths_only_coefs.csv`). `pct_death` in `A4_vfd28_descriptive.csv` is now `pct_died_or_hospice` | DEV-23. A patient sent to hospice was a success with many ventilator-free days | File 2, script 01, section 4.D of script 345 | Choice (the plan lists hospice as open, Decisions r36) | 8 |
| VFD-28 counts from the final liberation, which must last 48 hours by day 28. The plan counts from the first extubation. The old code counted calendar days with any ventilation, and gave 0 for any recorded death | DEV-15, adapted from Yehya 2019, which asks for more than 48 hours. A reintubated patient got too many free days | File 2 | Departure (MV r47) | None |
| The count model uses complete days: `floor()` | `nbinom2` expects whole numbers | Script 01 | Choice | 5 |
| One death time from two sources. Nobody is dropped for an unknown date of death | D-49, Curtis 2018, Wang 2026 | File 2 | Departure (MV r52) | 7 |
| Age, sex and Charlson index are in the formulas. Before, they were required in the data but missing from the models | OV r5, MV r61-64 | Script 345 | Correction | None |
| Section 4.7: mean difference in days, a 48-hour landmark, daily state probabilities | Added by us, beyond the plan | `outcomes.R` | Choice | 19 |

| | Part 1 | Part 2 |
|---|---|---|
| **Outcome** | `alive_28d` | `VFD_28` in patients alive at day 28 |
| **Exposure** | Episode | Episode |
| **Covariates** | Time-zero | Time-zero |
| **Hospital** | Hospital intercept | Hospital intercept |
| **Function** | `lme4::glmer`, logit | `glmmTMB::glmmTMB`, `nbinom2`, log |
| **Reported** | Odds ratio of being alive | Ratio of ventilator-free days |

- **Why two parts:** the plan (OV r5). One zero-inflated model mixes death and liberation in one coefficient.
- **Death after day 28:** the days earned by day 28 stay (Decisions r35).
- **Part 2 compares survivors only.** It cannot be read without part 1. The figure says so.

### 2.4 A5, length of the index ICU stay, and mortality

| What changed | Why | Where | Kind | Question |
|---|---|---|---|---|
| The mortality outcome was any recorded death, under the title in-hospital mortality. Pull request 6 made it death in hospital | Decisions r36, MV r45 | Script 345 | Correction | None |
| **(new)** The mortality outcome is `died_or_hospice`: death in hospital, or a discharge to hospice at any time | DEV-23 | File 2, `fit_mortality()` in script 345 | Choice (Decisions r36) | 8 |
| **(new)** Two sensitivities: death in hospital (`A5_mortality_deaths_only_coefs.csv`) and any recorded death (`A5_mortality_anydeath_coefs.csv`) | They show what the hospice rule changes | Script 345 | Choice | 8 |
| Age, sex and Charlson index are in the formulas, as in A4 | OV r6, MV r61-64 | Script 345 | Correction | None |
| **(new)** Labels say "Index ICU Admission LOS" and "In-Hospital Death or Hospice Discharge" | Rules document | Scripts 345 and 06 | Choice | None |

| | Length of stay | Mortality |
|---|---|---|
| **Outcome** | `ICU_LOS`, index ICU stay in days, rounded up | `died_or_hospice` |
| **Exposure** | Episode | Episode |
| **Covariates** | Time-zero | Time-zero |
| **Hospital** | Hospital intercept | Hospital intercept |
| **Function** | `glmmTMB::glmmTMB`, `truncated_nbinom2`, log | `lme4::glmer`, logit |
| **Reported** | Ratio of days | Odds ratio of death or hospice discharge |

- **Patients with less than one ICU day are left out of both models**, as before (question 22). The cohort has no minimum ICU stay of 24 hours any more (DEV-11), so such patients exist.
- **Dispersion.** `A5_icu_los_overdispersion.csv` and the figure give the Pearson chi-square divided by the residual degrees of freedom of the fitted model. When a group has a fixed effect (section 3.2), its coefficient is not among the parameters that are counted. The number is a diagnostic only. No estimate and no standard error uses it.

### 2.5 A6, hospital benchmarking

| What changed | Why | Where | Kind | Question |
|---|---|---|---|---|
| The risk-adjusted rate is for a patient at the site medians (since D-96 for one patient, the same at every site). Before, for a patient with age, FiO2 and PEEP of 0 | Decisions r41 | `reference_patient()` in `plan.R`, `hospital_estimates()` in script 06 | Correction | 20 |
| **(new)** The rate is empty when the data say nothing about such a patient, that is, about that combination of covariates | Before this, the rate depended on the order of the covariates | `hospital_estimates()` | Correction of our own code | None |
| A second version of each model has the ICU type | Decisions r42 | Script 06 | Correction | None |
| Percent male is right. Before, it was always 0, because the code looked for `M` and the data say `Male` | OUT r80 | Script 06 | Correction | None |
| The funnel plot and the ranking use the pooled rate. Before, the unweighted mean of the hospital rates | A hospital with few days counted as much as one with many | Script 06 | Choice | None |
| **(new)** The agreement with the flowsheet uses the hospital-years that chart the trial, as A2 does | D-61. A hospital that never charts entered with a flowsheet rate of 0 | `run_a6_ccc()` in script 06 | Choice | 23 |
| **(new)** Rows without a hospital are left out of the raw rates and of the agreement | They counted as one more hospital | `raw_rates()`, `run_a6_ccc()` | Correction of our own code | None |
| **(new)** `pearson_r` in the `A6_*_ccc_results.csv` files is the Pearson correlation. Before, it repeated the CCC. The CCC and its limits were right | `epi.ccc()` returns no `r`, and R completed the name to `rho.c` | `run_a6_ccc()` | Correction | None |

| | |
|---|---|
| **Outcome** | `SAT_delivered_primary` on SAT-eligible days, and `SBT_delivered_2min` on SBT-eligible days: two models |
| **Exposure** | None. The hospital effect is what we report |
| **Covariates** | Age, sex, Charlson index, and SOFA, FiO2, PEEP, any sedation and any vasopressor on the day before. The second version adds the ICU type |
| **Hospital** | Hospital intercept |
| **Function** | `lme4::glmer`, logit |
| **Reported** | Median odds ratio, variance share of the hospitals, hospital effects, and for each hospital the delivery rate of the reference patient |

- **Median odds ratio:** `exp(sqrt(2 * variance) * qnorm(0.75))`.
- **Reference patient:** since D-96 the same at every site (`REFERENCE_PATIENT` in `plan.R`). The PI agreed to the values; you review them (item M12). Before, the site median of each number and the more common value of each 0/1 variable or category. The values are in `A6_reference_profile.csv`. The rate is 0 when the patient belongs to a group in which nobody had a trial.
- **Reference ICU type:** each indicator takes its own more common value. When no other type covers more than half of the days, the result is "medical", even at a site with few medical patients.
- **Limits of a hospital's rate:** they hold the uncertainty of the hospital effect only. They serve to compare hospitals and are too narrow for the rate itself.
- **Agreement with the flowsheet** (`epiR::epi.ccc`): needs at least 3 hospitals with at least 5 eligible days.
- **Not written:** risk-standardized rates (OUT r127). The plan marks the choice as undecided (question 20).

### 2.6 A2, agreement with the flowsheet

| What changed | Why | Where | Kind | Question |
|---|---|---|---|---|
| **(new)** Only hospital-years in which at least 10% of the hospitalizations have any field of the trial charted on a ventilator day. SAT and SBT apart, year of the intubation. `flowsheet_documented_years.csv` counts the years and hospitalizations that stay, and the hospitalizations without a hospital | D-61. In the other years an empty chart says nothing about the care | `hospital_years()` and `in_documented_years()` in `flowsheet.R`, script 01 | Choice | 23 |
| **(2027-01-01)** A delivery field must be charted in the hospital-year, with any answer. `flowsheet_documented_years.csv` also has a row for each hospital, the eligible days and the trials found | D-100. A hospital that charts only screens entered as one in which no trial was ever done | `hospital_years()` and `documented_years_summary()` in `flowsheet.R`. Test: `test_outcomes.R` | Choice | 23 |
| **(2027-01-01)** 2S24 and 2S25, patients ventilated for at least 24 hours, for the SAT and the SBT. Before, two files without the four cells | D-102. They can now be pooled by hospital | Script 02 | Correction | None |
| **(2027-01-01)** 2S22 and 2S23, hospital-years in which 50% of the hospitalizations have the trial charted | D-100. The 10% is a judgment | Script 02 | Choice | 23 |
| A site is in when a delivery field is charted on an eligible day of those years. Before, it needed at least one charted delivery | MV r33-34. A site that charts only "No" was left out | `site_has_flowsheet()` in script 01 | Correction | None |
| The script runs at a site without flowsheets. Before, it stopped with an error | OV r3 | Script 02 | Correction | None |
| No confidence interval below 20 eligible days or 5 hospitalizations. The reason is in `bootstrap_note` | The old script announced this rule but did not apply it | Script 02 | Correction | None |
| 2S3 to 2S6, flowsheet coverage, several deliveries on one day, ventilated at least 24 hours | OV r3, OUT r118-121 | `flowsheet.R`, script 02 | Correction | None |
| **(new)** Flowsheet completion is the share of eligible days with any field of the trial charted. Before, it was always 100% | The label is 0 on a day with an empty chart, so it is never missing | Script 02, diagnostics D1 and D8 (`flowsheet_completion` in `flowsheet.R`) | Correction | None |
| **(new)** 2S7 to 2S21, the other definitions of the trials, each on its own eligible days. **(2027-01-01)** 2S7 is now the SAT in which dexmedetomidine must stop. 2S15 is the stricter trial on the eligible days of the main rule, 2S16 the stricter night, 2S17 and 2S18 the SAT and the SBT with the eligible hours added up, 2S19 and 2S20 the SAT and the SBT with every running dose carried for 6 hours, and 2S21 the SBT with a vasopressor limit of 0.1 | D-57, D-63, D-72, D-78, D-82, D-83, D-84 | `OTHER_DEFINITIONS` in script 02 | Choice | 24, M3 |
| **(new)** The bootstrap and the jackknife add up the four cells of the 2x2 table per hospitalization. Before, each replicate read all days again. The random draws and every number are the same. On made-up data with 50,000 hospitalizations, one definition takes half a minute. Before, it took an estimated 24 minutes | The time at a large site grew with the square of its size | `agreement.R` (new), script 02. Test: `test_outcomes.R` compares both ways | Speed | None |

- **Compared:** `SAT_delivered_primary` with `flowsheet_SAT`, and `SBT_delivered_2min` with `flowsheet_SBT`, on eligible days.
- **Reported:** sensitivity, specificity, PPV, NPV, accuracy, F1, MCC, kappa. BCa bootstrap by hospitalization, 10,000 samples. The method is not changed.
- The 10% counts hospitalizations, not days. The rule applies to every result of A2, also by age group and in the diagnostics. The coverage table is the exception: it describes all hospital-years.
- File 1 holds only the first ICU ventilation (DEV-04). So the plan's limit to the first episode (Decisions r18) is met.
- The label is still 1 for a charted delivery and 0 otherwise, on every ventilator day. **(new)** A pass/fail text that starts with "no" or "not" no longer counts as a delivery. "Fail" still does (DEV-26).

### 2.7 Table 1 and the setup script

| What changed | Why | Where (script 01) | Kind | Question |
|---|---|---|---|---|
| "Extubated within 28d" and "In-hospital death" hold what they say. Before, any extubation and any recorded death | The labels were wrong | Section 2.10 | Correction | None |
| New Table 1b, ICU coding table, time-zero summary, deaths around day 28, awakening after an SAT | OUT r97-99, r128-129, r163-164 | Sections 2.5 to 2.10 | Correction | None |
| Delivery by ventilator day is divided by the eligible days. The line styles of the 2-minute and 5-minute SBT were swapped in that figure | OUT r10, r12 | `summarise_delivery_by_day()` in `outcomes.R` | Correction | None |
| **(new)** New rows: "SBT of at least 30 min", and "In-hospital death or hospice discharge" above "In-hospital death" | Rules document, DEV-23 | Section 2.10 | Choice | None |
| **(new)** New labels: "SBT initiation (2 min, primary)", "Index ICU admission LOS", "Ventilation episodes" | Rules document | Section 2.10 | Choice | None |
| **(new)** The deaths around day 28 also show "Death or discharge to hospice within 28 days" | DEV-23 | `death_window_28d.csv` | Choice | None |
| **(2027-01-01)** The deaths around day 28 have the line "First extubation that does not count: death or hospice within 48 h" in place of "Terminal extubation". The last line counts the patients who are left out of Fine-Gray because the end of the first ventilation is not known | D-73, D-77 | `death_window_28d.csv` | PI decision | None |
| **(new)** The delivery rates also give the 30-minute SBT and the number of days with unknown eligibility for each trial | DEV-25, DEV-27, D-57 | Section 2.7 | Choice | None |
| **(new)** The awakening results that need a RASS use only patients with at least one charted RASS. The time to the restart of sedation uses all | D-61. Without a RASS nobody can be seen to wake up | `awakening_summary()` and `interruption_times()` in `plan.R` | Choice | None |

- Table 1b compares patients who ever received a trial with those who never did, among eligible patients, as standardized mean differences.
- Awakening after an SAT: three groups at 4 hours (awake on the ventilator, extubated first, not awake; DEV-28), and the time to a RASS of 0 or higher and to the restart of sedation. Death competes. Shown at 1, 2, 4, 8, 12 and 24 hours. The unit is the interruption, so standard errors are not reported.
- Impossible values still remove a whole row (question 26).
- `derived_qc_daylevel.csv` (OUT r107) is not written (question 25).

### 2.8 Models beyond the plan (section 4.7 of script 345)

These are in `outcomes.R`. None replaces a model of the plan. All use complete rows. **(new)** The model of death goes through `fit_model()`, with the checks of section 3. The others do not. When the final liberation model has an infinite hazard ratio, the whole model is empty, with the reason.

| Model | Function | Errors |
|---|---|---|
| Mean difference in VFD-28 in days, in all patients and in survivors | `stats::lm` | Clustered by hospital (HC1), or HC3 with one hospital |
| Death within 28 days | `fit_model()`: `lme4::glmer`, or `stats::glm` with one hospital | Model based |
| Final liberation after the 48-hour landmark, death competing | `survival::finegray` and `survival::coxph`, Breslow ties | Robust, clustered by hospital, or by patient with one hospital |
| Daily probability of being ventilated, off the ventilator or dead | `survival::survfit`, Aalen-Johansen | None reported |

- They adjust for age, sex, Charlson index, and two indicators that no day was eligible (`no_sat`, `no_sbt`). They do not adjust for severity.
- The exposures stop at day 28 or at the landmark.
- **(new)** The first two models run on five data sets: the plan's endpoint and the endpoint shared with CLIF Compass, each with hospice as a death and with deaths only, and the landmark cohort. They also run with S1 and S2. S3 to S14 have no columns that stop at day 28 in File 2, so they are not used here.
- **(2027-01-01)** Section 5.L of script 345 is not part of section 4.7. It fits the plan's own episode models from the landmark, with the covariates at time zero, the imputed copies and `fit_model()` (D-88, section 2.10). The landmark models of section 4.7 are unchanged.
- **(new)** The final liberation and the daily states count deaths only (DEV-23). **(2027-01-01)** Analysis 3 no longer does: there a discharge to hospice counts with the deaths (D-73).

### 2.9 PI decisions of 2027-01-01 (2027-01-01)

The PI made these decisions on 2027-01-01. The log has each one with its reason and the rule it replaces (D-69 to D-89). D-87 to D-89 are in section 2.10. For the rules of Analysis 3 the PI stated that neither the PI nor the team had seen a result of an Analysis 3 model from any site or version (D-73). S12 was written down before any result (D-82). [changes-python.md](changes-python.md), part C, has the Python side.

**What a site's files now hold**

| Change | What it means for the models | Log |
|---|---|---|
| Full support also holds volume support, APRV, and pressure support with a PEEP above 8 | More days are eligible, and a step from a PEEP of 10 to 5 on low pressure support is a trial | D-69 |
| The mode category Blow by on a ventilator is a T-piece | More trials at a site that charts T-pieces this way | D-70 |
| APRV never passes the PEEP limit. In the mode category Other the support and the PEEP are not known | Days with APRV in the night are not eligible. A day that fails only for Other has `SBT_elig_unknown` = 1 and leaves the daily models | D-71 |
| S10 and S11 replace the single PEEP sensitivity | Section 5.1 | D-72 |
| The outcome of Analysis 3, and the File 2 columns that carry it | Section 2.2 and section 4.1 | D-73, D-77 |
| Four checks of that outcome | Below | D-74 |
| Count tables from Python | Below. No model reads them | D-75 |
| S8 has a rate and no model | Section 5.1. The A4 and A5 sensitivity files have no S8 | D-76 |
| Dexmedetomidine may keep running during an SAT, and alone it does not make a day eligible | The main SAT is the one that the team agreed on 2026-12-23. S3 is now the reverse: dexmedetomidine must stop (section 5.1) | D-78 |
| A vasopressor dose charted without a weight is converted with any weight of the patient, or with the site median when there is none | The SBT eligibility of such a day is known, so fewer days leave the daily models | D-79, D-80 |
| The six eligible hours of the night must be in a row: final | No change. The code already did this | D-81 |
| S12: the six eligible hours of the night added up, for both trials | Section 5.1. One more line in Analyses 2 to 5 (item M3 of section 1.0) | D-82 |
| The infusion limit of 12 hours is final | No change. The code already did this | D-83 |
| S13: every running dose, of every drug, carried for 6 hours, for both trials | Section 5.1. One more line in Analyses 2 to 5 (item M3 of section 1.0). A vasopressor whose dose has lapsed no longer counts as running, so some days pass the vasopressor screen sooner. A sedative that has lapsed no longer counts as running, so fewer days are SAT-eligible | D-83 |
| S14: a vasopressor limit of 0.1 for the SBT screen, in place of 0.2 | Section 5.1. One more line in Analyses 2 to 5 (item M3 of section 1.0). The SAT keeps its primary definition | D-84 |
| Started trials are counted by how they went on. None is called "failed" | A count table from Python, below. No model reads it. The name of its last group in every document is "started, not sustained to 30 minutes" | D-85 |
| Bounds for the later check of the median weight: 50 kg and 120 kg, or the 5th and 95th percentile of weight by sex at the site | No change. The check is not coded | D-86 |

**The checks of the outcome (section 3.C of script 345).** Each changes one thing. The events of the same day rows and of the same patients are decided again, and the discrete-time, Cox and Fine-Gray models are fitted on them. `A3_outcome_checks_coefs.csv` has the columns `check` and `what_changes` in front of the usual ones. The models are named `A3_discrete_time_<check>`, `A3_cox_<check>` and `A3_finegray_<check>`.

| `check` | What changes | File 2 columns |
|---|---|---|
| `every_extubation` | Every extubation counts, whatever follows it | `A3_event_every_extubation`, `A3_time_every_extubation`, `A3_extubation_cancelled_every_extubation` |
| `7d` | Death or hospice within 7 days of the extubation | `..._7d` |
| `hospice_never` | A discharge to hospice never counts: censored on the ventilator, ignored after the extubation | `..._hospice_never` |
| `transfers_censored` | Leaving for another acute hospital on the ventilator ends the follow-up | `..._transfers_censored` |

- The checks use the imputed copies of the main analysis. The imputation model holds the events of the main rule (item M7 of section 1.0).
- `transfers_censored` changes Fine-Gray only. In the two day-level models a patient who leaves on the ventilator has no more rows, under the main rule too. So the discrete-time and Cox rows of this check repeat the main models.

**Counts from Python, in the shared folder.** They are descriptive, and no model reads them.

| File | What it holds |
|---|---|
| `sbt_both_stabilities/sbt_rule_counts_<site>.csv` | Days that each SBT rule above moves |
| `sat_standard/sat_eligibility_hours_<site>.csv`, `sbt_both_stabilities/sbt_eligibility_hours_<site>.csv` | Ventilator days by whether they are eligible with the hours in a row and with the hours added up (S12), with the reason for which the main rule does not count the day |
| `sbt_both_stabilities/sbt_started_trials_<site>.csv` | Per hospital, the SBTs that started (2 minutes), by how they went on: `n_started`, `n_held_30min`, `n_ended_with_ventilation` (the first ventilation ended before the trial reached 30 minutes, for most by an extubation, so the trial was cut short and did not fail) and `n_not_sustained` (started, not sustained to 30 minutes, with the patient still on the ventilator) (D-85) |
| `a3_endings_<site>.csv` | Hospitalizations by ending, for the main rule and for 7 days, with and without an SBT. It counts every hospitalization of the cohort |
| `a3_death_records_<site>.csv` | Patients sent home soon after the extubation without a recorded death, and whether the site sees deaths after a discharge |
| `a3_trials_followed_<site>.csv` | Trials of the rules, trials found only by Blow by, and flowsheet trials: how many were followed within 48 hours by death or hospice, or by an extubation that does not count |
| `a3_reintubation_<site>.csv` | Every first extubation in three groups by the 24 hours before it, with reintubation within 48 hours and 7 days |

`A3_endings.csv` from script 345 counts the endings of the main rule for the hospitalizations that the R scripts keep: those with a ventilator day (question 21), without the rows that script 01 removes for an impossible value (question 26). So its total can be smaller than that of `a3_endings_<site>.csv`.

**Questions for you.** Three, all in section 1.0: M7 (the checks use the imputed copies of the main rule), M8 (one competing level for five kinds of ending) and M1 (the flowsheet trial as the exposure).

### 2.10 Two proposed additions to the outcome analysis, and mortality as secondary (2027-01-01)

PI decisions of 2027-01-01 (D-87 to D-89). Each answers a problem that biases toward the expected result. An independent review of the models found the first, and the second is the advised change 1 of section 1.1. The two additions are proposals for your review on 2027-01-06. They replace no model of the plan, and **you decide which analysis is the main one**. Both came after commit `1641fab`.

What the models are for: the paper validates the EHR signature and moves away from the human flowsheet as a gold standard. The outcome models are there to show that patients who get a trial that the signature detects have the better outcomes that the SAT and SBT trials showed. [outcomes.md](outcomes.md) says what the trials showed, and so what to expect.

**The known-effect test of the daily model (section 3.K of script 345, D-87)**

- **The problem:** the daily models of the plan, discrete-time logistic and Cox, compare a day with a trial with every other day, eligible or not. `SAT_delivered_*` and `SBT_delivered_*` are 0 on a day that is not eligible, and eligibility is not in the model (question 2). The trial and the extubation can also fall on the same day. A step-down made because the extubation was already planned then looks like a trial that works.
- **What is fitted:** the discrete-time model of the plan, for one trial at a time: the same outcome (`extub_live`), the same covariates, the same hospital term and the same spline of the ventilator day. In every view the other trial is adjusted for (`other_trial`, `other_eligible`).
- **Where:** `KNOWN_EFFECT_VIEWS` and `known_effect_days()` in `plan.R`. Section 3.K of script 345 fits the six models, named `A3_known_effect_<trial>_<view>`.

| View | What it compares | Trials |
|---|---|---|
| `eligible_days` | Only days eligible for that trial: a day with a trial against an eligible day without one | SBT, SAT |
| `held_30min` | The same, and the SBT must hold 30 minutes | SBT |
| `not_cut_short` | The same, and an SBT that the end of the ventilation cut short counts as no trial. It uses the new File 1 column `SBT_ended_with_ventilation` (0/1) | SBT |
| `day_before` | The trial of the day before, on days whose day before was eligible. The prior-day covariates move back one day too, so they are still measured before the trial. This view starts from every ventilator day, not only the days with known eligibility, so that the day before is always there | SBT, SAT |

- **Output:** `A3_known_effect_tests.csv` in `A3_tte_outcomes/models/`. Six rows, four for the SBT and two for the SAT: trial, view, question, odds ratio with its limits, rows, hospitals.
- **How to read it:** if the signature finds real trials, the association should hold in all views. `held_30min` and `not_cut_short` lean toward no association by design: a day with an extubation within 30 minutes of the start of the trial counts there as a day without a trial. So `eligible_days` and these two are two limits. An association that holds in both is not explained by the step-down before an extubation. One that is there in `eligible_days` only leaves the two explanations open, and `day_before` is then the view to read. It is still an association of one day's trial, not the effect of a trial.
- **Test:** `tests/test_outcomes.R`, section "the known-effect test of the daily model". For the File 1 column: `tests/test_analysis_files.py::test_file_1_says_which_trials_the_end_of_the_ventilation_cut_short`.

**The episode models from the landmark (section 5.L of script 345, D-88)**

- **The problem:** the episode models of the plan use as exposure the share of eligible days with a trial over the whole first ventilation (`SAT_prop_final_primary`, `SBT_prop_final_2min`). These are the Fine-Gray model of A3, both parts of A4 and both models of A5. That share is known only when the ventilation is over, and it is lower the longer the ventilation lasts. The exposure is computed from the follow-up it is meant to predict: immortal time (Hernán 2016, Dafni 2011). It biases toward the expected result (advised change 1 of section 1.1, questions 19 and 22).
- **What is fitted:** the same five models, with the same covariates at time zero and the same imputed copies, on the patients still on the first ventilation at the landmark (`analysis_files.landmark_hours`, 48 hours after intubation). The trials are counted up to the landmark only (the `*_landmark` columns of File 2). For Fine-Gray the clock starts at the landmark. Two more covariates, `no_sat` and `no_sbt`, mark patients without an eligible day before the landmark.
- **Where:** `at_landmark()` and `LANDMARK_OPPORTUNITY` in `outcomes.R`. Section 5.L of script 345 fits the models, named `A3_finegray_landmark`, `A4_part1_landmark`, `A4_part2_landmark`, `A5_LOS_landmark` and `A5_mortality_landmark`.
- **Output:** `A345_landmark_coefs.csv` in `A5_mort_outcomes/models/`.
- **Already there before, unchanged:** the simpler landmark sensitivity of section 4.7, a mean difference in ventilator-free days and a Fine-Gray model of final liberation, adjusted for age, sex and Charlson index only (section 2.8).
- **Limits:** fewer patients and events. It says nothing about what trials in the first 48 hours do for patients who left the ventilator before the landmark. Ventilator-free days are still counted from intubation. The ICU stay counts from the landmark since D-94 (section 2.14).
- **Test:** `tests/test_outcomes.R`, section "the episode models from the landmark".

**Mortality is a secondary outcome (D-89).** The mortality model of Analysis 5 (death or hospice) and part 1 of Analysis 4 (alive at 28 days) are reported as secondary. The trials do not support mortality as a reliable known effect. The main known effects are extubation and ventilator-free days. No code changes: labels and text only.

**Reporting (D-89).** The paper follows STROBE with RECORD, and STARD 2015 for Analysis 2. [reporting.md](reporting.md) has the guidelines with their PubMed IDs, the place of each output in the paper, and what is not yet in the code or the plan.

**Questions for you.** Which analysis is the main one (item M1 of section 1.0). Two further questions on Analysis 5 from the same review are items M9 and M10.

### 2.11 What the reporting guidelines asked for (2027-01-01)

PI decision of 2027-01-01 (D-90). No model and no number changes.

| Change | Where | What you see |
|---|---|---|
| Analysis 2 names its metrics as agreement, because the flowsheet is an imperfect reference standard | `REPORTED_AS` in `agreement.R`; the two exports and the figure labels of script 02 | `A2_metrics.csv` and `A2_sensitivity_metrics.csv` have a new column `reported_as`: positive, negative and overall percent agreement. `metric` keeps `sensitivity`, `specificity` and `accuracy`, so your code still reads the files |
| Every definition of the trials side by side | Section 5.F of script 345 | `diagnostics/sensitivity_definitions_all.csv` and `diagnostics/fig_sensitivity_definitions.png`: the main definition and S1 to S14, for each outcome model |
| The exposure rows carry their model | `exposure_rows()` in script 345 now starts from `coefficients_of()` | `A3_`, `A4_` and `A5_sensitivity_coefs.csv` have the new columns `model`, `n`, `n_hospitals`, `single_hosp`, `hospital_variance` and `hospital_icc` |
| A list of the shared files | End of `ABTRISE_run_all.R` | `<site>_shared_files_manifest.csv`: site, definitions version, code commit, file, size and checksum |

Section 2.12 adds what was still missing for pooling.

### 2.12 Files for the coordinating center (2027-01-01)

PI decision of 2027-01-01 (D-91). Five new files, so that the coordinating center can add the sites up without going back to a site. No model and no existing file changes.

| File | Written by | What it holds |
|---|---|---|
| `diagnostics/table1_pooling.csv` | `table1_pooling()` in `code/helper/site_summaries.R`, script 01 | Table 1 in numbers, for the groups Overall, SAT-Eligible, SBT-Eligible and Either-Eligible: counts, means and standard deviations for every variable. The medians stay for the site itself |
| `A2_criterion/models/A2_confusion_by_hospital.csv` | `hospital_cells()` in `code/helper/agreement.R`, script 02 | The 2 by 2 table of the signature against the flowsheet, for each hospital and each definition. Script 02 stops when the hospital rows do not add up to the site row |
| `diagnostics/delivery_counts_by_hospital.csv` | `delivery_counts_by_hospital()` in `code/helper/site_summaries.R`, script 01 | Eligible days and trials per hospital, for the main definition and S1 to S14, each on its own eligible days |
| `A4_VFD_outcomes/models/A4_vfd_counts.csv` | `counts_by_value()` in `code/helper/outcomes.R`, script 345 | Hospitalizations per whole day of ventilator-free days, by delivery group |
| `A5_mort_outcomes/models/A5_los_counts.csv` | The same function | Hospitalizations per whole day of ICU stay, by delivery group. Stays above 30 days are one range since D-95 |

**Why counts.** Medians and quartiles of the sites cannot be combined. Counts, means and standard deviations can. From the counts per day the coordinating center gets the exact quartiles of all sites together.

**Small counts.** Hidden since D-93 (section 2.14).

**Tests.** `tests/test_site_summaries.R`, which runs in CI.

### 2.13 A draft of the coordinating center's script (2027-01-01)

PI decision of 2027-01-01 (D-92). **A draft for your review: you own every statistical choice in it, and you decide whether it is used, changed or replaced by your own script.** No site runs it, and it changes no site output.

- **Where:** `code/coordinating/combine_sites.R` (the script, with every choice as a named setting at the top), `pooling.R`, `figures.R` and a [README](../code/coordinating/README.md) that lists every choice with its sources.
- **What it reads:** one folder per site, as the site shared it. It never reads patient data, and it refuses a file with a column that identifies a patient or holds a date and time.
- **What it checks:** the definitions version of each site, the checksum of each file against the site's manifest (D-90), the model family and covariates of each model (`model_specs_a345.csv`), and that the hospital rows of Analysis 2 add up to the site row (D-91). `disposition.csv` has every site, file and model with its status and reason. A model that a site could not fit is never counted as zero.
- **What it pools:**

| Product | Method, as a draft default |
|---|---|
| The SAT and SBT estimates of the outcome models, of every definition, of the known-effect test and of the landmark models | Random effects on the log scale, REML, the modified Hartung-Knapp interval (`metafor::rma.uni(method = "REML", test = "adhoc")`), tau-squared, I-squared, Q, a prediction interval from 3 sites, and the common-effect estimate beside it |
| Table 1 | Counts added up; means weighted by the patients with a value; an SD that holds the spread within and between the sites |
| Agreement with the flowsheet, and delivery, between hospitals | A binomial mixed model on the counts with a random intercept for each hospital, with the median odds ratio and the intraclass correlation; the summed counts beside it |
| Ventilator-free days and ICU stay | Median and quartiles from the added-up counts of D-91 |

- **Figures:** a forest plot of the sites for each association, one of all definitions for each outcome, and delivery by hospital, as vector PDF and PNG in the style that JAMA asks for.
- **What it needs:** the package `metafor`, which is not in `renv.lock`, because the sites do not need it.
- **Not built:** the pooled models of Analysis 6, leaving one site out in turn, a Bayesian interval for 2 to 4 sites.
- **Tested on:** made-up tables (`tests/test_coordinating.R`, which runs in CI on Linux) and copies of one synthetic site folder. It has never read results of a site.

**Question for you: M11** in section 1.0.

### 2.14 Before other sites run: small counts, ranges, one reference patient (2027-01-01)

PI decisions of 2027-01-01 (D-93 to D-96). They had to come before the other sites run, because nothing can be added to a folder afterwards without a new run. The definitions version is `2027-01-01-rules-9`.

| Change | Where | What you see |
|---|---|---|
| The R scripts write to `output/intermediate_phi/results/`, which stays at the site. Step 07 makes `output/final_no_phi/` from it | `out_dir` in `ABTRISE_config.R`; `code/07_share.py`, `code/helper/disclosure.py` | In the shared files an empty cell is hidden, and `NA` was never known. PNG files and the text versions of Table 1 stay at the site. `n.event` is gone from the cumulative incidence files |
| `ABTRISE_run_all.R` writes `run_status.json`. The manifest comes from step 07 | End of `ABTRISE_run_all.R` | A run with a failed script gives no folder to share. The manifest has the new columns `run_status` and `uncommitted_changes` |
| Counts in ranges | `range_grid()`, `count_in_ranges()` and `counts_by_group()` in `outcomes.R`, in place of `counts_by_value()` | `A4_vfd_counts.csv` and `A5_los_counts.csv` have the columns `group`, `from`, `to`, `n`. `to` is empty for an open range. Sites have different ranges, because small neighbours are merged |
| Table 1 in ranges, and who the patients are | `table1_ranges()` and `TABLE1_GRIDS` in `site_summaries.R`; `TABLE1_PEOPLE` in script 01 | New file `diagnostics/table1_ranges.csv`. New rows Race, Ethnicity and Preferred language in `table1_pooling.csv`. No model uses them |
| The ICU stay of the landmark models counts from the landmark | `at_landmark()` in `outcomes.R`, `ICU_LOS_after_landmark` in File 2 | `A5_LOS_landmark` in `A345_landmark_coefs.csv` has another outcome than before |
| One reference patient | `REFERENCE_PATIENT` and `reference_patient()` in `plan.R` | `A6_reference_profile.csv` holds the same values at every site, and the adjusted rates can be compared |

**What step 07 does not do.** Two shared files together can still give a small count back. The PI accepts this (D-98): the folders go to the coordinating center only, and small counts are censored there before anything is published.

**Tests.** `tests/test_disclosure.py`, and new parts of `tests/test_outcomes.R`, `tests/test_site_summaries.R`, `tests/test_models.R` and `tests/test_analysis_files.py`.

### 2.15 The second round: the hospitals of all sites (2027-01-01)

PI decision of 2027-01-01 (D-97), after the method of the CLIF proning study. It adds to Analysis 6 and replaces nothing. The first run of the sites does not wait for it.

| Step | Who | Command | Result |
|---|---|---|---|
| 1 | Coordinating center, after the first run | `Rscript code/coordinating/second_round.R coefficients <sites> <new folder>` | `global_coefficients.csv`, one set of coefficients for the SAT and one for the SBT. Send it to every site. It is a result of the study: never commit it |
| 2 | Each site | `Rscript --vanilla code/ABTRISE_second_round.R <file>`, then `uv run python code/08_share_second_round.py` | `output/final_no_phi_second_round/`: for each hospital the eligible days, the trials and the expected rate |
| 3 | Coordinating center | `Rscript code/coordinating/second_round.R hospitals <sites> <new folder>` | `hospital_variation_adjusted.csv`, `hospitals_adjusted.csv` and a figure |

- **Where the calculations are:** `code/helper/second_round.R` for a site, `code/coordinating/second_round_model.R` for the coordinating center.
- **What it assumes:** the days of one patient are independent, as in the other hospital models. A covariate that no site could estimate has the coefficient 0.
- **For you:** (a) the last model is fitted by maximum likelihood. The proning study uses Stan with weakly informative priors. With more than 20 hospitals the two should be close. Which do you want? (b) Should this comparison, or the adjusted rates with one reference patient (D-96), be the one in the paper? (c) The comment of section 6.3 of script 06 says that the hospital summary with mean covariates is for a pooled model. This round does the same with the patients themselves. Is the hospital summary still needed?
- **Test:** `tests/test_second_round.R`, against one model on all made-up days of 12 sites together.

### 2.16 The output folders, and the tables and figures of the paper (2027-01-01)

PI decision of 2027-01-01 (D-99). No model and no definition changed.

| Change | Where | What you see |
|---|---|---|
| The folders of the CLIF project template | `out_dir` in `ABTRISE_config.R` | `output/intermediate_phi/` and `output/final_no_phi/`. [output/README.md](../output/README.md) lists every shared file and its use in the paper |
| Patients with and without a trial found | `split_by_trial()` in `site_summaries.R`, called in script 01 | Four more groups in `table1_pooling.csv` and `table1_ranges.csv`: `SAT-Found`, `SAT-Not found`, `SBT-Found`, `SBT-Not found`. The two groups of a trial add up to its eligible patients |
| The flow diagrams are pooled | `pool_flow()` in `pooling.R` | `flow_pooled.csv` |
| The factors that go with delivery are pooled | `pool_delivery_factors()` in `combine_sites.R` | `delivery_factors_pooled.csv`, from `A6_SAT_glmm_coefs.csv` and `A6_SBT_glmm_coefs.csv` |
| The tables, figures and Results sentences of the paper | `manuscript.R`, `paper_tables.R` and `results_text.R` in `code/coordinating/` | Word, CSV, PDF and PNG files. [The list](../code/coordinating/README.md#the-tables-and-figures-of-the-paper) |

- **For you:** (a) the table of patients with and without a trial found is a description. It has no test, because a longer ventilation gives more days on which a trial can be found. Should it stay in the supplement? (b) Each coefficient of Analysis 6 is pooled on its own, like the outcome models. The second round pools them together with their covariances. Is the simpler way enough for a figure? (c) The F1 score stands beside positive and negative agreement in Table 2. It ignores the days without a trial in both sources.
- **Tests:** `tests/test_manuscript.R`, and new parts of `tests/test_site_summaries.R` and `tests/test_coordinating.R`.

### 2.17 Table 2, the agreement with the flowsheet (2027-01-01)

PI decision of 2027-01-01 (D-100). The metrics of a site and their bootstrap intervals are computed as before. Which hospital-years enter is stricter, so **every site runs again**. The version was `2027-01-01-rules-10`; section 2.18 has the next one.

| Change | Where | What you see |
|---|---|---|
| A hospital-year needs a charted delivery field | `hospital_years()` in `flowsheet.R` | Section 2.6 and question 23 |
| Hospitals with a hidden cell stay in the results | `hidden_hospitals_together()` in `pooling.R` | `n_hospitals_together` in `agreement_pooled.csv`. Before, a hospital with a cell of 1 to 10 days was left out |
| All measures of agreement, with an interval | `pool_agreement_measures()` in `pooling.R` | `agreement_measures.csv`: 16 measures for each definition |
| The hospitals one by one | `pool_the_agreement()` in `combine_sites.R` | `agreement_by_hospital.csv`, and the median and quartiles in `agreement_pooled.csv` |
| The hospital-years that were used, beside the others | `pool_documented_years()` in `pooling.R` | `flowsheet_years_pooled.csv` |
| Table 2, two tables of the supplement and a figure | `paper_tables.R` and `manuscript.R` | Table 2, eTable 5, eTable 6 and eFigure 1 |

- **For you:** (a) question 23. (b) The interval of κ, F1 and the other measures from the summed days is a jackknife over the hospitals with Student's t. In 2,000 made-up studies for each setting, with 5 to 30 very unequal hospitals, it covered the true value 91% to 94% of the time, and a normal interval 81% to 92%. Is that enough, or do you prefer another interval? (c) The percents of agreement come from a model of the hospitals, as before. They describe a hospital with an average effect, so they can differ from the share of the days in the same table. A footnote says so. (d) The prevalence-adjusted κ (PABAK) is in the supplement only.
- **Tests:** new parts of `tests/test_outcomes.R`, `tests/test_coordinating.R` and `tests/test_manuscript.R`.

### 2.18 The items of the paper (2027-01-01)

An audit of every table, figure and sensitivity analysis of the paper: [paper-items.md](paper-items.md) (D-101, D-102). No model and no definition changed. File 1, File 2 and the shared files have new columns and rows, so **every site runs again**, and the version is `2027-01-01-rules-11`.

| Change | Where | What you see |
|---|---|---|
| New lines of Table 1: body mass index, RASS, five drugs | `TABLE1_PEOPLE` and `GIVEN_ANY_DAY` in script 01, `TABLE1_GRIDS` in `site_summaries.R` | More rows in `table1_pooling.csv` and `table1_ranges.csv` |
| A trial is "found" by ventilator days 1 to 28 | `any_SAT_found` and `any_SBT_found` in script 01, `split_by_trial()` in `site_summaries.R` | eTables 3 and 4. **A correction:** a trial after day 28 counted before |
| Ventilated for at least 24 hours | 2S24 and 2S25 in script 02 | Rows of `A2_confusion_by_hospital.csv` and the files of the sensitivities. The two `A2_cohort_gate_sensitivity` files are gone |
| Agreement by age group, for each hospital | Script 02 | Rows `age_lt65` and `age_ge65` of `A2_confusion_by_hospital.csv` |
| The models below 65 years and those without the hospital are pooled | `MODEL_FILES` in `combine_sites.R` | eTable 10 |

- **For you:** the questions in [paper-items.md](paper-items.md#4-questions). Numbers 5 to 9 are statistical: the difference in ventilator-free days in days, a table of how the ventilation ended, missing values and small counts, quartiles from wide ranges, and which days count in "a trial was found".
- **Tests:** new parts of `tests/test_site_summaries.R`, `tests/test_coordinating.R` and `tests/test_manuscript.R`.

## 3. How the shared functions work

Every model of the plan in A3 to A6 goes through `fit_model()` in `code/helper/models.R`. **Please review it as new code.**

```text
fit_model(name, kind, outcome, exposures, covariates, data)      data = 20 imputed copies, or the observed rows

    keep the rows with a known outcome and known exposures
    drop the rows without a hospital, if the model has a hospital term
    leave out an exposure that has one value only
    stop if no exposure varies or nobody has the event
    decide which covariates this site can estimate, in every copy      3.1

    for each copy, several copies at the same time:                     3.3
        find the groups with a certain outcome, fix their effect        3.2
        decide which coefficients have a finite estimate                3.2
        fit the model, accept it only if it converged                   3.3

    if glm.nb failed on any copy: use quasi-Poisson on all copies       3.3
    if any copy has no estimate: no result for the model                3.3
    pool the finite estimates of all copies, Rubin's rules              3.3
    record what was fitted                                              3.5
```

### 3.1 Covariate checks

A covariate is dropped, with the reason, when it

1. is not recorded at the site,
2. has one value only,
3. is a 0/1 number with fewer than 10 patients in the smaller group (sex is text, so it is exempt), or
4. is fully determined by the other terms.

It must pass in every imputed copy, so that all copies have the same model. The outcome plays no part in these checks. An ICU type that is dropped joins the reference group. The variance inflation factor is reported and flagged above 5 and above 10. It drops nothing.

### 3.2 Infinite estimates (separation)

**Groups with a certain outcome.** Suppose nobody on a vasopressor was extubated. The coefficient of the vasopressor is then minus infinity. The other coefficients still have finite estimates: those of the full model, in which that one coefficient is a very large number (Heinze 2002, Correia 2026).

The code finds such groups before the fit. It looks at every 0/1 term, category and two-valued number, and at the ICU type. In a logistic model it also looks for groups in which everybody has the event. In a count model the "event" is a value above the lowest one.

- **All rows stay in the model.** The rows of such a group get a fixed effect of -100 on the log scale (+100 when everybody has the event, 20 instead of 100 in the Cox model).
- The coefficient of that group is reported as not estimable. So is any other coefficient that the remaining rows cannot tell apart.
- `cmprsk::crr` has no fixed effects, so it estimates a very large coefficient instead. **(new)** When all patients of the group leave before the first event, the column is left out. The rows stay.

Why not something simpler:

- Dropping the covariate removes the adjustment and can bias the other coefficients (Köll 2021).
- Dropping the rows, as Stata's [`logit`](https://stata.com/manuals/rlogit.pdf) does, is exact in a plain logistic or Cox model (Kolassa 2023). It is not exact in Fine-Gray, with the spline of the days, or in quasi-Poisson.
- A penalized model is the alternative (Heinze 2001, 2002). See question 10.

**Every other coefficient (new).** A number can separate the outcome too. The size of the estimate does not show it: a finite estimate can be large, and an infinite one stops wherever the optimizer does. So the data decide, before the fit:

1. Every row pulls the linear predictor to its own outcome: up for an event, down for none. In a count model a value above the lowest one pulls both ways. In a hazard model an event is compared with the patients at risk at that time.
2. At a finite maximum these pulls cancel out, each with a positive weight. Nonnegative least squares looks for such weights.
3. Where none exist, the likelihood rises for ever in some direction. The rows that this direction moves are set aside, and the test is repeated on the rest. A coefficient is finite when the remaining rows determine it.

This replaces the limit of e^10. The code is `finite_columns()`, `rows_out_of_balance()`, `pulls()` and `hazard_pulls()`.

**Limits of this test:**

- **It is our own code.** The principle is published (Correia 2026). The search for the weights is written here and stops after 1,000 steps. The copy is then not fitted, with the reason, so the model has no result.
- **An infinite number empties the whole model.** When a covariate or a proportion that is not a group separates the outcome, that copy is not fitted. One such copy is enough to leave the model without a result (section 3.3). A group with a certain outcome does not do this.
- **The rule for hazard models holds for two layouts only:** patients followed from time 0, and rows of one day each. These are the two layouts of A3. Rows of another length would need a new rule.
- **The hospital effects are not part of it.** They have a finite variance, so they cannot be infinite.

### 3.3 Convergence and pooling

- **Mixed logistic models.** Each number is divided by its standard deviation during the fit. The results are given per original unit. If the first optimizer reports a problem, a second one fits the model again. That fit counts when it is clean, or when only the gradient warning remains and both end at the same estimates (within 0.01 standard errors for the coefficients, and 0.01 for the hospital standard deviation). The authors of `lme4` call this agreement [the gold standard](https://lme4.github.io/lme4/reference/convergence.html).
- **A hospital variance of zero** is an estimate, not a failure. It gives a warning.
- **Pooling.** Rubin's rules on the log scale. The degrees of freedom are `(m - 1) * (1 + W / ((1 + 1/m) * B))^2`, with `m` copies, within-copy variance `W` and between-copy variance `B`. There is no correction for small samples. The intervals use the t distribution, or the normal distribution when there is one copy.
- **Models without the hospital term.** VFD-28 and length of stay use `MASS::glm.nb`, as in the plan (OUT r54, r66), and quasi-Poisson on all copies when `glm.nb` fails on one. `glm.nb` fails when it does not converge, and when it finds no dispersion. Quasi-Poisson is a [usual choice](https://bbolker.github.io/mm_iowa2024/notes/troubleshooting.html) for counts without extra spread. Survivors' ventilator-free days often have none, so expect it there. **(new)** Its standard errors count the infinite coefficients among the parameters, as the full model would. **(new)** The log line and `warnings` say on how many copies `glm.nb` failed and what it reported. `family` and `estimator` in `model_specs_a345.csv` name the model that was fitted. Item M4 of section 1.0 asks whether you want this.
- **Several copies at the same time (new).** The imputed copies of a model are fitted in separate R processes (`in_parallel()`). Each copy is fitted on its own, as before. `cores_to_use()` sets the number of processes: the physical cores of the machine less one, and at most one process for each 2 GB of memory (`GB_PER_PROCESS`). The environment variable `ABTRISE_CORES` sets the number by hand. Windows uses one process, because R cannot fork there. The log prints the number as "Copies fitted at the same time". A copy whose process ends early counts as not fitted, so the model has no result (see the table below).

What happens when a copy has a problem **(new)**:

| In one copy | That copy | The pooled result |
|---|---|---|
| A group has a certain outcome | Fitted | That coefficient is empty, the others are pooled |
| The effect of the ventilator days is infinite | Fitted | The spline and the intercept are empty, the others are pooled |
| Another number has an infinite coefficient | Not fitted | The whole model is empty |
| The fit does not converge | Not fitted | The whole model is empty. VFD-28 and length of stay without the hospital term first try quasi-Poisson on all copies |
| Neither SAT nor SBT has a finite estimate, or the outcome is predicted perfectly | Not fitted | The whole model is empty |
| The R process of the copy ends early | Not fitted | The whole model is empty |

### 3.4 Imputation (`code/helper/imputation.R`)

- **What is filled:** covariates only. A missing exposure or outcome stays missing.
- **How:** `mice`, 20 copies, 5 iterations, a fixed seed. One copy when nothing is missing.
- **Patient level:** age, sex, Charlson index, the time-zero values and ICU type. The predictors are the exposures, the outcomes of A3 to A5, the episode means and the hospital. Outcomes must be among the predictors (White, Royston and Wood 2011, cited in the plan). **(new)** The outcomes are the new main ones, with `died_or_hospice`. **(2027-01-01)** The events of A3 are those of the new rule: `event_fg` for the patients, and `extub_live` and `ended_today` for the days.
- **Survival time** enters through the event and two cumulative hazards: of the extubation and, **(2027-01-01)**, of the competing events together (`hazard_extubated`, `hazard_competing`). Before, the second one was the hazard of death (White 2009, Bonneville 2022). In our simulation this made no difference compared with the time itself (D-55).
- **Day level:** SOFA, FiO2 and PEEP of the day before. The first day takes the time-zero values of the same copy. The other days are imputed one by one, with the mean of the patient's **other** days as a predictor. A mean that includes the day's own value gives biased imputations (Grund 2026).
- **Days with unknown eligibility** are imputed with the rest and left out afterwards.
- **Under age 65:** the copies of the full cohort are used, not new ones.

### 3.5 What is recorded

`model_specs_a345.csv` and `model_specs_a6.csv` have one row per model:

- **What was asked:** specification version, model name, outcome and its definition in words, exposures, covariates requested.
- **What was fitted:** exposures estimated, covariates used and dropped, coefficients not estimable, reference levels, family, function, random effects, kind of standard error.
- **On what:** imputed or complete rows, copies made and copies fitted, rows, rows in a group with a certain outcome, hospitalizations, events, hospitals. **(new)** `n_rows_certain` is right also when the fit failed.
- **`status`:** fitted or not fitted. `warnings` in the coefficient files gives the reason.

`covariate_checks_*.csv` has the decision and reason for each covariate. `model_vcov_*.csv` has the covariances on the log scale, one row per pair of coefficients. Of the models of section 2.8, only the model of death is in these files (`A4_mortality_28d_*`).

## 4. The outcomes

### 4.1 Definitions

| Outcome | Definition | Where |
|---|---|---|
| **Any recorded death** `death_flag` | Discharged as expired, or a death time recorded at any date | File 2 |
| **Death in hospital** `death_in_hosp` | Discharged as expired, or a death within 24 hours of a live discharge. A death recorded before the intubation is ignored | File 2 |
| **Death or hospice** `died_or_hospice` **(new)** | Death in hospital, or a discharge to hospice at any time | File 2 |
| **Linked death** `days_to_death_linked` | One death time from two sources. Expired discharge: the discharge time. Live discharge: the recorded death time, ignored when it lies more than 24 hours before that discharge or before the intubation (D-49). Hospice is not a death here | File 2 |
| **Death within 28 days** `death_28d_linked` | A linked death or, **(new)**, a discharge to hospice, within 28 days of the intubation. `death_28d_linked_deaths_only` leaves hospice out | File 2 |
| **Alive at 28 days** `alive_28d` | 1 minus `death_28d_linked`. `alive_28d_deaths_only` is the same without hospice | Script 01 |
| **VFD-28** `VFD_28_linked` | 28 days minus the time of the final liberation, when the patient was off the ventilator for at least 48 hours by day 28. Zero when `death_28d_linked` is 1, and for a patient who never reached 48 hours off. A reintubation starts the count again. All episodes count, also through a tracheostomy. Exact elapsed time; R takes `floor()` | File 2 |
| **Extubation that does not count** `extubation_cancelled` **(2027-01-01)** | The first extubation is followed by the linked death, or by a discharge to hospice, within 48 hours (`A3_extubation_cancelled`). A death charted before the tube came out is a death on the ventilator | File 2, `plan.R` |
| **The event** `extub_live`, `event_fg` **(2027-01-01)** | The first extubation, when it counts | `plan.R` |
| **Competing event** `event_fg` = `competing` **(2027-01-01)** | Death on the ventilator, a discharge to hospice on the ventilator, an extubation that does not count, a tracheostomy, or leaving the hospital on the ventilator (`A3_ending` names which) | File 2 |
| **Death on a ventilator day** `died_today` **(new)** | The linked death falls between 05:00 of that day and 05:00 of the next. `ended_today` **(2027-01-01)** is also 1 on the day of an extubation that does not count | File 1, `plan.R` |

**Fine-Gray time (2027-01-01).** Every event within 28 days counts at its exact time (`A3_time`), and an extubation that does not count at the time of the extubation. A patient whose first ventilation ends after day 28 is censored at day 28. A patient whose end was not charted is censored at the last ventilator record (D-45). Before, such a patient was censored at `n_vent_days` (MV r59, question 29).

**A second endpoint** uses only the discharge: expired or, **(new)**, to hospice, within 28 days. CLIF Compass uses it too. File 2 calls it `death_28d` and `VFD_28`. Script 01 renames these to `death_28d_disposition` and `VFD_28_disposition`, and gives the plain names to the linked endpoint. **In R, `VFD_28` is therefore not the `VFD_28` of File 2.**

**The ventilator day (new).** The followed ventilation must cover at least 5 hours of 22:00 to 05:00 and be on at 05:00 (DEV-01, DEV-03, DEV-21). An extubation at 03:00 on January 3 belongs to January 2, and January 3 is then no ventilator day.

### 4.2 Which analysis uses which version

| Analysis | Main version | Discharge to hospice | Sensitivity |
|---|---|---|---|
| A3 discrete-time, Cox | `extub_live`: the first extubation, not followed by death or hospice within 48 hours **(2027-01-01)** | Within 48 hours after the extubation: that extubation is no event | The four checks of section 2.9 |
| A3 Fine-Gray | `event_fg`: that extubation within 28 days, with its competing events **(2027-01-01)** | On the ventilator: a competing event. Within 48 hours after the extubation: that extubation is a competing event | The four checks of section 2.9 |
| A4 parts 1 and 2 | `alive_28d`, `VFD_28` | A death on the discharge date, when within 28 days | Deaths only: `alive_28d_deaths_only`, `VFD_28_deaths_only` |
| A5 mortality | `died_or_hospice` | Counts at any time | `death_in_hosp`, and `death_flag` |
| Section 4.7, mean differences | Linked endpoint | As in A4 | Deaths only, and the discharge-only endpoint with and without hospice |
| Section 4.7, final liberation and daily states | Expired discharge only | Not a death | None |

## 5. Sensitivity analyses

### 5.1 Definitions of the trials

S1 and S2 are in the plan, S3 to S8 come from the rules document (D-57), S9 from a PI decision (D-63), S10 and S11 from the team meeting of 2026-11-18 and a PI decision of 2027-01-01 (D-67, D-72), and S12, S13 and S14 from PI decisions of 2027-01-01 (D-82, D-83, D-84). S5, S9, S12 and S13 change both trials. In the others the second trial keeps its primary definition. File 2 has the same names with `prop_final` instead of `delivered`.

| Label | What changes | File 1 column | Eligible days | Name in A2 |
|---|---|---|---|---|
| S1 | SAT: sedatives off, opioids not considered | `SAT_delivered_modified` | `SAT_eligible` | 2S1 |
| S2 | SBT of 5 minutes | `SBT_delivered_5min` | `SBT_eligible` | 2S2 |
| S3 **(2027-01-01)** | SAT: dexmedetomidine must stop like every other sedative, and alone it makes a day eligible. In the main rule it may keep running (D-78) | `SAT_delivered_dex_off` | `SAT_eligible_dex_off` | 2S7 |
| S4 **(new)** | SBT of at least 30 minutes | `SBT_delivered_30min` | `SBT_eligible` | 2S8 |
| S5 **(new)** | 5 hours of eligibility instead of 6 | `SAT_delivered_primary_5h`, `SBT_delivered_2min_5h` | `SAT_eligible_5h`, `SBT_eligible_5h` | 2S9 (SAT), 2S10 (SBT) |
| S6 **(new)** | S1 on days with a sedative running in the night | `SAT_delivered_modified_sedative` | `SAT_eligible_sedative` | 2S11 |
| S7 **(new)** | A setting that was never charted passes, as in the plan | `SBT_delivered_2min_missing_ok` | `SBT_eligible_missing_ok` | 2S12 |
| S8 **(new)** | SAT: an extubation within 30 minutes after the stop counts as delivered. **(2027-01-01)** A rate only, no model (D-76) | `SAT_delivered_or_extubated` | `SAT_eligible` | None |
| S9 **(new)** | A paralytic without a charted stop counts as off 24 hours after its last entry. In the main rule, eligibility stays unknown until its next entry | `SAT_delivered_primary_paralytic_24h`, `SBT_delivered_2min_paralytic_24h` | `SAT_eligible_paralytic_24h`, `SBT_eligible_paralytic_24h` | 2S13 (SAT), 2S14 (SBT) |
| S10 **(2027-01-01)** | A trial needs a PEEP of at most 5, also on CPAP, or a T-piece. The eligible days are those of the main rule, and a day whose only trial ran at a PEEP of 6 to 8 stays in, without a trial | `SBT_delivered_2min_trial_peep5` | `SBT_eligible` | 2S15 |
| S11 **(2027-01-01)** | The night needs a PEEP of at most 5 in place of 8. The trial is that of the main rule | `SBT_delivered_2min_night_peep5` | `SBT_eligible_night_peep5` | 2S16 |
| S12 **(2027-01-01)** | The six eligible hours of the night are added up; the main rule needs them in a row | `SAT_delivered_primary_added_up`, `SBT_delivered_2min_added_up` | `SAT_eligible_added_up`, `SBT_eligible_added_up` | 2S17 (SAT), 2S18 (SBT) |
| S13 **(2027-01-01)** | Every running dose, of every drug, is carried for 6 hours without a newer entry; the main rule carries it for 12 hours (D-83) | `SAT_delivered_primary_carry_6h`, `SBT_delivered_2min_carry_6h` | `SAT_eligible_carry_6h`, `SBT_eligible_carry_6h` | 2S19 (SAT), 2S20 (SBT) |
| S14 **(2027-01-01)** | A vasopressor limit of 0.1 mcg/kg/min of norepinephrine equivalents for the SBT screen, in place of 0.2 (D-84) | `SBT_delivered_2min_nee_01` | `SBT_eligible_nee_01` | 2S21 |

Where each one runs:

- **A2:** all but S8, under the names of the last column (`A2_sensitivity_metrics.csv`). Each uses its own eligible days.
- **A3:** S1 to S7 and S9 to S14, in the discrete-time model only (`A3_sensitivity_coefs.csv`). The Cox and Fine-Gray models use the primary definitions only (question 24).
- **A4 and A5:** S1 to S7 and S9 to S14, in both models of each (`A4_sensitivity_coefs.csv`, `A5_sensitivity_coefs.csv`). S8 is out **(2027-01-01)**.
- **Rates:** `delivery_rates_by_hospital.csv` also gives the trials of S10, the eligible days and the trials of S11, and the SATs of S8 **(2027-01-01)**. S12, S13 and S14 have no rate there. The two Python tables of section 2.9 count the days of S12.
- **Section 4.7:** S1 and S2 (`A4_sensitivity_mean_difference.csv`).
- **A6:** none.
- **Figures:** `fig_A2_metrics.png` shows 2S1 and 2S2, and `fig_delivery_rates.png` the rates of S1 and S2 by ventilator day. No figure shows S3 to S14 (item M3 of section 1.0).

Which days each one leaves out of the discrete-time model of A3, because eligibility is unknown (`UNKNOWN_DAYS` in `plan.R`). A day is left out when either of the two marks is 1.

| Label | SAT mark | SBT mark |
|---|---|---|
| S1, S2, S4, S10 | `SAT_elig_unknown` | `SBT_elig_unknown` |
| S3 **(2027-01-01)** | `SAT_elig_unknown_dex_off` | `SBT_elig_unknown` |
| S5 **(new)** | `SAT_elig_unknown_5h` | `SBT_elig_unknown_5h` |
| S6 **(new)** | `SAT_elig_unknown_sedative` | `SBT_elig_unknown` |
| S7 **(new)** | `SAT_elig_unknown` | `SBT_elig_unknown_missing_ok` |
| S9 **(new)** | `SAT_elig_unknown_paralytic_24h` | `SBT_elig_unknown_paralytic_24h` |
| S11 **(2027-01-01)** | `SAT_elig_unknown` | `SBT_elig_unknown_night_peep5` |
| S12 **(2027-01-01)** | `SAT_elig_unknown_added_up` | `SBT_elig_unknown_added_up` |
| S13 **(2027-01-01)** | `SAT_elig_unknown_carry_6h` | `SBT_elig_unknown_carry_6h` |
| S14 **(2027-01-01)** | `SAT_elig_unknown` | `SBT_elig_unknown_nee_01` |

- S10 changes the trial alone. It keeps the eligible days of the main rule, and so the marks of the main rule.
- **(2027-01-01)** S14 changes the SBT alone. The SAT keeps its primary definition, and so its mark of the main rule.
- In S7 an SBT day is unknown only for a vasopressor at an unknown dose, for a paralytic without a charted stop or, **(2027-01-01)**, for the mode category Other (D-71).

### 5.2 Other sensitivities

| Name | What it uses | Analysis |
|---|---|---|
| 2S3, 2S4 delivered or screened (internal quality control) | `flowsheet_SAT` or `sat_screen_done`; `flowsheet_SBT` or `sbt_screen_done` | A2 |
| 2S5, 2S6 days with a delivery field charted | `sat_delivery_*_raw`, `sbt_delivery_*_raw` | A2 |
| Ventilated at least 24 hours (point estimates) | `index_imv_hours` | A2 |
| Under 65 and 65 or older | `age` | A2, A6 hospital summary, Table 1 |
| Deaths only **(new)** | `*_deaths_only`, `death_in_hosp` | A4, A5, section 4.7 |
| Any recorded death | `death_flag` | A5 mortality |
| Complete rows | No imputation | A3, A4, A5, A6 |
| Episode means | `SOFA_mean`, `FiO2_mean`, `PEEP_mean`, `sedation_mean`, `vaso_mean` | A3 Fine-Gray, A4, A5 |
| Under age 65 | `age` | A3, A4, A5 |
| Without the hospital term | None | A3 discrete-time, A4, A5 |
| With the ICU type | `location_type` | A6 |
| Mean difference in days | `*_28d` exposures, `VFD_28_linked` | A4, section 4.7 |
| Same, discharge-only endpoint | `VFD_28_disposition`, `death_28d_disposition` | A4, section 4.7 |
| Same, 48-hour landmark | `*_landmark` exposures | A4, section 4.7 |
| Final liberation after the landmark | `liberation_event`, `liberation_time` | A3, section 4.7 |
| Daily state probabilities | `imv_states.parquet` | A4, section 4.7 |
| Known-effect test of the daily model, four views **(2027-01-01)**. Proposed (D-87) | The daily exposures on eligible days, `SBT_delivered_30min`, `SBT_ended_with_ventilation` | A3 discrete-time, section 3.K |
| Episode models from the landmark **(2027-01-01)**. Proposed as the main episode analysis (D-88) | `*_landmark` exposures, `no_sat`, `no_sbt` | A3 Fine-Gray, A4, A5, section 5.L |

For length of stay, the two series in the adjustment figure differ in the family too: the one with hospitals is zero-truncated, the one without is not.

## 6. Checks and limits

**Checked**

- `tests/test_outcomes.R` and `tests/test_models.R` use made-up patients only, and they do not run the four scripts. They passed on 2026-12-31 on commit `4959b92`. Every pull request runs them again: on Linux with the package versions of `renv.lock`, and on macOS and Windows with the current packages of CRAN. **(new)** They now also check the number of processes (`cores_for()`, `cores_to_use()`), the four names of `A3_CHECKS` and the marks of `UNKNOWN_DAYS`. **(2027-01-01)** `test_outcomes.R` also checks the rows of each view of the known-effect test (`known_effect_days()`) and the patients, trials and clock of the landmark models (`at_landmark()`).
- The test of section 3.2 is checked on made-up data for every kind of model: a large estimate that is finite is kept, and the same data without the deciding events give no estimate.
- All steps and all four R scripts ran on the synthetic CLIF release on 2026-12-31, set up as three sites, with the package versions of `renv.lock`. That release has almost no usable death times and no flowsheet data, so one of the three sites has made-up deaths and flowsheet entries. The real `epiR` was used, which showed the error in `pearson_r` (section 2.5).
- Steps 01 to 05 and the four R scripts ran to their end on the synthetic release again on 2027-01-01, with the rules of that date: the hospitals grouped into 4, 2 imputed copies, and 2 of the other trial definitions in Analysis 3 (S1 and S12 in the last run). That data has no flowsheet entries, so Analysis 2 was skipped, and the lines 2S17 and 2S18 have not run on data. An earlier run of that day found an error in section 3.C that the tests had not found. It is corrected. [outcomes.md](outcomes.md), "Synthetic checks", has the details.
- From the log (D-55), also not repeated: with a group in which nobody has the event, the other estimates stayed within 0.02 standard errors of the full model, in 480 simulated data sets. Leaving the day's own value out of the mean moved the average estimate from -0.475 to -0.501 when the true value was -0.50, in 200 simulated data sets. The 95% intervals held the true value in 96% instead of 90%.

**Limits**

- **The models have not been fitted on the data of any site.** The rules of the follow-up have not run on site data either. Look at the flow diagrams, `A3_days_left_out.csv` and `flowsheet_documented_years.csv` first.
- For the Methods (D-62): comfort-care days cannot be identified reliably and stay in. Ventilation at another hospital or in a later admission is not seen. **(2027-01-01)** In Analysis 3 an extubation followed by death or by a discharge to hospice within 48 hours does not count (D-73). That rule needs no such identification.
- Every model gives associations. Residual confounding, unequal opportunity and reverse timing limit them all.

**To run it**

- New R packages: `mice` and `sandwich`.
- **(new)** The models use several R processes on macOS and Linux (section 3.3). On a shared server, set `ABTRISE_CORES` before the run. If the models stop responding inside RStudio on a Mac, set `ABTRISE_CORES` to 1. The [README](../README.md) has the commands.
- `epiR` depends on `sf`, which needs the system libraries GDAL, GEOS, PROJ and udunits. Without them the automatic installation fails and the setup script stops. `epiR` is used once, in A6.

## References

The first list was already cited in this repository. The second was added for the literature check of 2026-12-31. We read it as abstracts and excerpts, not as whole papers. Schisterman 2009, Begg and Greenes 1983, White, Royston and Wood 2011, and Normand and Shahian 2007 are cited in the plan. The comments of the code also cite Konis 2007, Lawson and Hanson 1974, Rogers 2013, and Cameron and Miller 2015. We did not check these four. The references for the SAT and SBT rules are in [changes-python.md](changes-python.md).

**Already cited**

- Boles JM, et al. Weaning from mechanical ventilation. Eur Respir J. 2007. [doi:10.1183/09031936.00010206](https://doi.org/10.1183/09031936.00010206)
- Bonneville EF, et al. Multiple imputation for cause-specific Cox models. Stat Methods Med Res. 2022. [doi:10.1177/09622802221102623](https://doi.org/10.1177/09622802221102623)
- Correia S, Guimarães P, Zylkin T. Verifying the existence of maximum likelihood estimates for generalized linear models. Econom Rev. 2026. [doi:10.1080/07474938.2026.2673989](https://doi.org/10.1080/07474938.2026.2673989)
- Curtis MD, et al. Development and validation of a high-quality composite real-world mortality endpoint. Health Serv Res. 2018. [doi:10.1111/1475-6773.12872](https://doi.org/10.1111/1475-6773.12872)
- Dafni U. Landmark analysis at the 25-year landmark point. Circ Cardiovasc Qual Outcomes. 2011. [doi:10.1161/CIRCOUTCOMES.110.957951](https://doi.org/10.1161/CIRCOUTCOMES.110.957951)
- Grund S, Lüdtke O, Robitzsch A. Multiple imputation of multilevel data with single-level models. Behav Res Methods. 2026. [doi:10.3758/s13428-025-02915-9](https://doi.org/10.3758/s13428-025-02915-9)
- Heinze G, Schemper M. A solution to the problem of monotone likelihood in Cox regression. Biometrics. 2001. [doi:10.1111/j.0006-341X.2001.00114.x](https://doi.org/10.1111/j.0006-341X.2001.00114.x)
- Heinze G, Schemper M. A solution to the problem of separation in logistic regression. Stat Med. 2002. [doi:10.1002/sim.1047](https://doi.org/10.1002/sim.1047)
- Kolassa JE, Zhang J. Inference in the presence of likelihood monotonicity for proportional hazards regression. Stat Neerl. 2023. [doi:10.1111/stan.12287](https://doi.org/10.1111/stan.12287)
- Köll S, et al. Bias reduction as a remedy to the consequences of infinite estimates in Poisson and Tobit regression. Preprint, 2021. [doi:10.48550/arXiv.2101.07141](https://doi.org/10.48550/arXiv.2101.07141)
- Lo Y, et al. Two-part model for ventilator-free days in a cluster randomized cross-over clinical trial. BMC Med Res Methodol. 2025. [doi:10.1186/s12874-025-02653-8](https://doi.org/10.1186/s12874-025-02653-8)
- Pham T, et al. Weaning from mechanical ventilation in intensive care units across 50 countries (WEAN SAFE): a multicentre, prospective, observational cohort study. Lancet Respir Med. 2023. [doi:10.1016/S2213-2600(22)00449-0](https://doi.org/10.1016/S2213-2600(22)00449-0)
- Renard Triché L, et al. What is the optimal approach to analyse ventilator-free days? A simulation study. Crit Care. 2025. [doi:10.1186/s13054-025-05474-9](https://doi.org/10.1186/s13054-025-05474-9)
- Torrini F, et al. Prediction of extubation outcome in critically ill patients: a systematic review and meta-analysis. Crit Care. 2021. [doi:10.1186/s13054-021-03802-3](https://doi.org/10.1186/s13054-021-03802-3)
- Wan F. On the statistical limitations of landmark analysis for addressing immortal time bias. Stat Med. 2026. [doi:10.1002/sim.70679](https://doi.org/10.1002/sim.70679)
- Wang Z, et al. Concordance of death information between two health systems serving the same region and the Social Security Administration Death Master File. JMIR Med Inform. 2026. [doi:10.2196/85136](https://doi.org/10.2196/85136)
- White IR, Royston P. Imputing missing covariate values for the Cox model. Stat Med. 2009. [doi:10.1002/sim.3618](https://doi.org/10.1002/sim.3618)
- Yehya N, et al. Reappraisal of ventilator-free days in critical care research. Am J Respir Crit Care Med. 2019. [PMC6812447](https://pmc.ncbi.nlm.nih.gov/articles/PMC6812447/)

**Added for the literature check**

- Austin PC, Latouche A, Fine JP. A review of the use of time-varying covariates in the Fine-Gray subdistribution hazard competing risk regression model. Stat Med. 2019. [doi:10.1002/sim.8399](https://doi.org/10.1002/sim.8399)
- Bhasin A, et al. An online tool for correcting performance measures of electronic phenotyping algorithms for verification bias. ACI Open. 2024. [doi:10.1055/a-2402-5937](https://doi.org/10.1055/a-2402-5937)
- Bonneville EF, et al. Multiple imputation of missing covariates when using the Fine-Gray model. Stat Med. 2025. [doi:10.1002/sim.70166](https://doi.org/10.1002/sim.70166)
- Bull SB, Lewinger JP, Lee SSF. Confidence intervals for multinomial logistic regression in sparse data. Stat Med. 2006. [doi:10.1002/sim.2518](https://doi.org/10.1002/sim.2518)
- Cao Y, et al. Review and evaluation of imputation methods for multivariate longitudinal data with mixed-type incomplete variables. Stat Med. 2022. [doi:10.1002/sim.9592](https://doi.org/10.1002/sim.9592)
- Carrigan GJ, et al. An evaluation of the impact of missing deaths on overall survival analyses of advanced non-small cell lung cancer patients conducted in an electronic health records database. Pharmacoepidemiol Drug Saf. 2019. [doi:10.1002/pds.4758](https://doi.org/10.1002/pds.4758)
- Choi J, Dekkers OM, le Cessie S. A comparison of different methods to handle missing data in the context of propensity score analysis. Eur J Epidemiol. 2018. [doi:10.1007/s10654-018-0447-z](https://doi.org/10.1007/s10654-018-0447-z)
- Cooke CR, et al. Predictors of time to death after terminal withdrawal of mechanical ventilation in the ICU. Chest. 2010. [doi:10.1378/chest.10-0289](https://doi.org/10.1378/chest.10-0289)
- Donoghoe MW, Gebski V. The importance of censoring in competing risks analysis of the subdistribution hazard. BMC Med Res Methodol. 2017. [doi:10.1186/s12874-017-0327-3](https://doi.org/10.1186/s12874-017-0327-3)
- Duchesneau ED, et al. The timing, the treatment, the question: comparison of epidemiologic approaches to minimize immortal time bias in real-world data using a surgical oncology example. Cancer Epidemiol Biomarkers Prev. 2022. [doi:10.1158/1055-9965.epi-22-0495](https://doi.org/10.1158/1055-9965.epi-22-0495)
- Fu EL, et al. Starting right: aligning eligibility and treatment assignment at time zero when emulating a target trial. BMJ. 2026. [doi:10.1136/bmj-2025-084909](https://doi.org/10.1136/bmj-2025-084909)
- Gasparini A, et al. Impact of model misspecification in shared frailty survival models. Stat Med. 2019. [doi:10.1002/sim.8309](https://doi.org/10.1002/sim.8309)
- Goldberg D, et al. An assessment of hospital performance in emergency general surgery using direct and indirect standardization. Ann Surg Open. 2026. [doi:10.1097/as9.0000000000000632](https://doi.org/10.1097/as9.0000000000000632)
- Gosho M, et al. Bias in odds ratios from logistic regression methods with sparse data sets. J Epidemiol. 2021. [doi:10.2188/jea.je20210089](https://doi.org/10.2188/jea.je20210089)
- Granholm A, et al. Use of days alive without life support and similar count outcomes in randomised clinical trials. BMC Med Res Methodol. 2023. [doi:10.1186/s12874-023-01963-z](https://doi.org/10.1186/s12874-023-01963-z)
- Harhay MO, et al. Measuring and analyzing length of stay in critical care trials. Med Care. 2019. [doi:10.1097/mlr.0000000000001059](https://doi.org/10.1097/mlr.0000000000001059)
- Hashibe S, Hongo W, Shinozaki T. Caveats on using Firth's penalization in the model-based regression standardization for rare diseases. Stat Med. 2026. [doi:10.1002/sim.70644](https://doi.org/10.1002/sim.70644)
- Hernán MA, et al. Specifying a target trial prevents immortal time bias and other self-inflicted injuries in observational analyses. J Clin Epidemiol. 2016. [doi:10.1016/j.jclinepi.2016.04.014](https://doi.org/10.1016/j.jclinepi.2016.04.014)
- Hernán MA, et al. A structural description of biases that generate immortal time. Epidemiology. 2024. [doi:10.1097/ede.0000000000001808](https://doi.org/10.1097/ede.0000000000001808)
- Hsu L, Gorfine M, Malone KE. On robustness of marginal regression coefficient estimates and hazard functions in multivariate survival analysis of family data when the frailty distribution is mis-specified. Stat Med. 2007. [doi:10.1002/sim.2870](https://doi.org/10.1002/sim.2870)
- Huque MH, et al. A comparison of multiple imputation methods for missing data in longitudinal studies. BMC Med Res Methodol. 2018. [doi:10.1186/s12874-018-0615-6](https://doi.org/10.1186/s12874-018-0615-6)
- Huynh TN, et al. Factors associated with palliative withdrawal of mechanical ventilation and time to death after withdrawal. J Palliat Med. 2013. [doi:10.1089/jpm.2013.0142](https://doi.org/10.1089/jpm.2013.0142)
- Jensen AKG, et al. Identification and responses to positivity violations in longitudinal studies: an illustration based on invasively mechanically ventilated ICU patients. Biostat Epidemiol. 2024. [doi:10.1080/24709360.2024.2347709](https://doi.org/10.1080/24709360.2024.2347709)
- Jones MA, Fowler RA. Immortal time bias in observational studies of time-to-event outcomes. J Crit Care. 2016. [doi:10.1016/j.jcrc.2016.07.017](https://doi.org/10.1016/j.jcrc.2016.07.017)
- Keele LJ, et al. Hospital quality risk standardization via approximate balancing weights. Ann Appl Stat. 2023. [doi:10.1214/22-aoas1629](https://doi.org/10.1214/22-aoas1629)
- Kozar RA, et al. Are all deaths recorded equally? The impact of hospice care on risk-adjusted mortality. J Trauma Acute Care Surg. 2014. [doi:10.1097/ta.0000000000000130](https://doi.org/10.1097/ta.0000000000000130)
- Lacerda FH, et al. Mechanical ventilation withdrawal as a palliative procedure in a Brazilian intensive care unit. Rev Bras Ter Intensiva. 2020. [doi:10.5935/0103-507x.20200090](https://doi.org/10.5935/0103-507x.20200090)
- Law AC, et al. In-hospital vs 30-day sepsis mortality at US safety-net and non-safety-net hospitals. JAMA Netw Open. 2024. [doi:10.1001/jamanetworkopen.2024.12873](https://doi.org/10.1001/jamanetworkopen.2024.12873)
- Law AC, et al. Improved agreement between in-hospital and time-delimited mortality by including hospice discharges. Ann Am Thorac Soc. 2026. [doi:10.1093/annalsats/aaoag066](https://doi.org/10.1093/annalsats/aaoag066)
- Leyland AH, Groenewegen P. Apportioning variation in multilevel models. Book chapter, Springer. 2020. [doi:10.1007/978-3-030-34801-4_6](https://doi.org/10.1007/978-3-030-34801-4_6)
- Long AC, et al. Time to death after terminal withdrawal of mechanical ventilation. J Palliat Med. 2015. [doi:10.1089/jpm.2015.0115](https://doi.org/10.1089/jpm.2015.0115)
- Mansournia MA, et al. Separation in logistic regression: causes, consequences, and control. Am J Epidemiol. 2018. [doi:10.1093/aje/kwx299](https://doi.org/10.1093/aje/kwx299)
- Matthews GJ, Harel O, Aseltine RH. Privacy protection and aggregate health data: a review of tabular cell suppression methods (not) employed in public health data systems. Health Serv Outcomes Res Methodol. 2016. [doi:10.1007/s10742-016-0162-8](https://doi.org/10.1007/s10742-016-0162-8)
- McNeish DM. Estimation methods for mixed logistic models with few clusters. Multivariate Behav Res. 2016. [doi:10.1080/00273171.2016.1236237](https://doi.org/10.1080/00273171.2016.1236237)
- Mi X, et al. Use of the landmark method to address immortal person-time bias in comparative effectiveness research: a simulation study. Stat Med. 2016. [doi:10.1002/sim.7019](https://doi.org/10.1002/sim.7019)
- Mody K, et al. Benzodiazepines and development of delirium in critically ill children: estimating the causal effect. Crit Care Med. 2018. [doi:10.1097/ccm.0000000000003194](https://doi.org/10.1097/ccm.0000000000003194)
- Morgan CJ. Landmark analysis: a primer. J Nucl Cardiol. 2019. [doi:10.1007/s12350-019-01624-z](https://doi.org/10.1007/s12350-019-01624-z)
- Pawel S, et al. Handling missingness, failures, and non-convergence in simulation studies. Am Stat. 2025. [doi:10.1080/00031305.2025.2540002](https://doi.org/10.1080/00031305.2025.2540002)
- Peduzzi P, et al. A simulation study of the number of events per variable in logistic regression analysis. J Clin Epidemiol. 1996. [doi:10.1016/s0895-4356(96)00236-3](https://doi.org/10.1016/s0895-4356%2896%2900236-3)
- Prescott HC, et al. Concordance of 30-day mortality and in-hospital mortality or hospice discharge after sepsis. JAMA. 2025. [doi:10.1001/jama.2025.2526](https://doi.org/10.1001/jama.2025.2526)
- Quesada JA, Orozco-Beltrán D. Analysis of missing data in electronic health records of people with diabetes in primary care in Spain. Int J Med Inform. 2024. [doi:10.1016/j.ijmedinf.2024.105722](https://doi.org/10.1016/j.ijmedinf.2024.105722)
- Robins JM, Hernán MA, Brumback B. Marginal structural models and causal inference in epidemiology. Epidemiology. 2000. [doi:10.1097/00001648-200009000-00011](https://doi.org/10.1097/00001648-200009000-00011)
- Schmidt-Catran AW, Fairbrother M. The random effects in multilevel models: getting them wrong and getting them right. Eur Sociol Rev. 2015. [doi:10.1093/esr/jcv090](https://doi.org/10.1093/esr/jcv090)
- Shahian DM, Normand SLT. Comparison of "risk-adjusted" hospital outcomes. Circulation. 2008. [doi:10.1161/circulationaha.107.747873](https://doi.org/10.1161/circulationaha.107.747873)
- Shao Y, Guo X. Likelihood confidence intervals for misspecified Cox models. Stat Med. 2026. [doi:10.1002/sim.70472](https://doi.org/10.1002/sim.70472)
- Šinkovec H, Geroldinger A, Heinze G. Bring more data! A good advice? Removing separation in logistic regression by increasing sample size. Int J Environ Res Public Health. 2019. [doi:10.3390/ijerph16234658](https://doi.org/10.3390/ijerph16234658)
- Sperrin M, Martin GP. Multiple imputation with missing indicators as proxies for unmeasured variables: simulation study. BMC Med Res Methodol. 2020. [doi:10.1186/s12874-020-01068-x](https://doi.org/10.1186/s12874-020-01068-x)
- van Smeden M, et al. No rationale for 1 variable per 10 events criterion for binary logistic regression analysis. BMC Med Res Methodol. 2016. [doi:10.1186/s12874-016-0267-3](https://doi.org/10.1186/s12874-016-0267-3)
- Verghis RM, et al. Re-analysis of ventilator-free days (VFD) in acute respiratory distress syndrome (ARDS) studies. Trials. 2023. [doi:10.1186/s13063-023-07190-7](https://doi.org/10.1186/s13063-023-07190-7)
- Vittinghoff E, McCulloch CE. Relaxing the rule of ten events per variable in logistic and Cox regression. Am J Epidemiol. 2007. [doi:10.1093/aje/kwk052](https://doi.org/10.1093/aje/kwk052)
- von Hippel PT. How many imputations do you need? A two-stage calculation using a quadratic rule. Sociol Methods Res. 2018. [doi:10.1177/0049124117747303](https://doi.org/10.1177/0049124117747303)
- Weberpals J, et al. A principled approach to characterize and analyze partially observed confounder data from electronic health records. Clin Epidemiol. 2024. [doi:10.2147/clep.s436131](https://doi.org/10.2147/clep.s436131)
- Wells BJ, et al. Strategies for handling missing data in electronic health record derived data. eGEMs. 2013. [doi:10.13063/2327-9214.1035](https://doi.org/10.13063/2327-9214.1035)
- White IR, Royston P, Wood AM. Multiple imputation using chained equations: issues and guidance for practice. Stat Med. 2011. [doi:10.1002/sim.4067](https://doi.org/10.1002/sim.4067)
- Wijesuriya R, et al. Multiple imputation for longitudinal data: a tutorial. Stat Med. 2025. [doi:10.1002/sim.10274](https://doi.org/10.1002/sim.10274)
- Wu X, et al. A comparison of statistical methods for hospital performance assessment. J Hosp Adm. 2021. [doi:10.5430/jha.v10n3p32](https://doi.org/10.5430/jha.v10n3p32)
- Yang G, Burgess S, Schooling CM. Illustrating the structures of bias from immortal time using directed acyclic graphs. Int J Epidemiol. 2024. [doi:10.1093/ije/dyae176](https://doi.org/10.1093/ije/dyae176)
- Zhang Q, et al. Validation analysis of a composite real-world mortality endpoint for patients with cancer in the United States. Health Serv Res. 2021. [doi:10.1111/1475-6773.13669](https://doi.org/10.1111/1475-6773.13669)
- Zhou Y, et al. Missing data matter: an empirical evaluation of the impacts of missing EHR data in comparative effectiveness research. J Am Med Inform Assoc. 2023. [doi:10.1093/jamia/ocad066](https://doi.org/10.1093/jamia/ocad066)
- Zhu Y, et al. Core concepts in pharmacoepidemiology: violations of the positivity assumption in the causal analysis of observational data. Pharmacoepidemiol Drug Saf. 2021. [doi:10.1002/pds.5338](https://doi.org/10.1002/pds.5338)
