# How the paper is reported

For the co-authors. This page says what kind of study ABT-RISE is, what it claims, which reporting guidelines the paper follows, and where the code produces what each section of the paper needs. It records a PI decision of 2027-01-01 ([decision log](DECISION_LOG.md), D-89). The statistical choices belong to the statistician.

## 1. What kind of study this is, and what it claims

ABT-RISE validates an EHR signature: a set of rules that finds spontaneous awakening trials (SAT) and spontaneous breathing trials (SBT) in charted ICU data. The paper moves away from the human flowsheet as a gold standard. It has three parts.

| Part | Question | Analysis |
|---|---|---|
| A. Agreement | How far does the signature agree with the trials that are charted in the flowsheet? | Analysis 2 |
| B. Construct validity by known effects | Do patients who get a trial that the signature detects have the better outcomes that the SAT and SBT trials showed? | Analyses 3 to 5 |
| C. Delivery between hospitals | How much do hospitals differ in delivery? This is the benchmarking | Analysis 6 |

What to expect in part B. Earlier extubation and more ventilator-free days are the most consistent known effects of SAT and SBT. Paired SAT and SBT gave about 3 more days breathing without assistance in the ABC trial (Girard 2008, PMID 18191684). A shorter ICU stay is consistent. A mortality benefit was seen mainly in that one trial, at one year, so mortality is a weak target and a secondary outcome (D-89). [outcomes.md](outcomes.md) has the models.

The paper says these six things in plain words:

1. The flowsheet is an imperfect reference standard, and its gaps are a limitation.
2. The outcome analysis tests construct validity. It does not estimate the causal effect of a trial.
3. The outcome analysis is not a target trial emulation.
4. The validity of an algorithm belongs to its data source and may not carry over to another.
5. The signature does not say whether a trial was passed, or what was done after it.
6. Local charting and workflow limit how far the results generalize.

## 2. The reporting guidelines

| Guideline | What it covers | Part | Role |
|---|---|---|---|
| STROBE for cohort studies (von Elm 2007, PMID 18064739) | Observational cohort studies | The whole paper | Main |
| RECORD (Benchimol 2015, PMID 26440803) | The extension of STROBE for routinely collected health data | The whole paper | Main, with STROBE |
| STARD 2015 (Bossuyt 2015, PMID 26511519) | Studies of diagnostic accuracy | Part A, Analysis 2 | For part A. The flowsheet is an imperfect reference standard, not a gold standard |
| TRIPOD-Cluster (Debray 2023, PMID 36750236) | Prediction models in clustered data | Results by hospital | By analogy: its clustered-data items only. The study has no prediction model, so TRIPOD does not apply as such |
| TARGET | Target trial emulations | None | Not used: the outcome analysis is not a target trial emulation |

General principles for validating algorithms in routinely collected data: Ehrenstein 2024, PMID 38754870.

## 3. Where the code produces what the paper reports

All files are in `output/intermediate_phi/results/` at the site. `output/final_no_phi/` holds those that leave it, with counts of 1 to 10 hidden and without most figures (D-93). The names of the R files start with `<site>_`. [output/README.md](../output/README.md) lists every shared file with the table or figure of the paper it goes into, and `code/coordinating/manuscript.R` makes those tables and figures from the pooled results (D-99).

| Section of the paper | What it reports | Guideline item | Where the code produces it |
|---|---|---|---|
| Methods: setting and data sources | Which data elements each site has, and the code version, definitions version and settings of each run | STROBE 5 and 8 | `data_checks/data_element_audit_<site>.csv`, `export_metadata_<site>.json` |
| Methods: the cohort | The rules that select the hospitalizations | STROBE 6; RECORD 6.1 | `config/abtrise_params.yaml`, `docs/DECISION_LOG.md` |
| Methods: the definitions | Every rule, threshold and code list for the SAT, the SBT, the outcomes and the covariates | STROBE 7; RECORD 7.1 | `config/abtrise_params.yaml`, `docs/DECISION_LOG.md`, `docs/variable_crosswalk.csv` |
| Methods: data cleaning | Values outside the CLIF ranges, and rows without a time | RECORD 12.2 | `docs/DECISION_LOG.md` (D-09, D-64), `data_checks/data_element_audit_<site>.csv` |
| Methods: the models | What each model was: its outcome, exposures, covariates, rows and hospitals | STROBE 12 | `diagnostics/model_specs_a345.csv` |
| Methods: how the sites are combined | The checks of the site folders, the pooling model, the heterogeneity between sites, and which sites and models are behind each pooled number | STROBE 12. No guideline covers federated pooling | `code/coordinating/README.md` (D-92, a draft). From the coordinating center's run: `methods_as_run.txt` and `disposition.csv` |
| Methods and Results: missing data | How much is missing, in the full cohort and in each analysis | STROBE 12(c) and 14(b) | `diagnostics/missingness_full_cohort.csv`, `diagnostics/missingness_analytic.csv`, `diagnostics/missingness_analysis_level_summary.csv` |
| Results: participants | The numbers at each step, with the reasons, and the flow diagrams | STROBE 13; RECORD 13.1; STARD 19 for part A | Figure 1 and eTable 1 of the paper. At the site, in `flow_diagrams/`: `consort_cohort_<site>.json/.png`, `consort_vent_days_<site>.*`, `consort_sat_days_<site>.*`, `consort_sbt_days_<site>.*`. Also `diagnostics/exclusion_waterfall.csv`, `diagnostics/exclusion_waterfall_a345.csv`, `diagnostics/fig_consort_file1.png`, `diagnostics/fig_consort_file2.png` |
| Methods and Results: days with an eligibility that is not known | How such days are handled, and how many there are | STARD 15 | `flow_diagrams/consort_sat_days_<site>.*`, `flow_diagrams/consort_sbt_days_<site>.*` |
| Results: the patients | Table 1, and the patients with and without a trial found (eTables 2 to 4) | STROBE 14(a); STARD 20 for part A | `diagnostics/table1_cohort_characteristics.csv`. For the pooled table: `diagnostics/table1_pooling.csv` (D-91) and `diagnostics/table1_ranges.csv` (D-95) |
| Results, part A | The hospital-years that chart the flowsheet, the cross tabulation of signature and flowsheet, and the estimates with their intervals | STARD 23 and 24 | Table 2, eTables 5 to 7 and eFigure 1. `diagnostics/flowsheet_documented_years.csv`, `A2_criterion/`. For each hospital: `A2_criterion/models/A2_confusion_by_hospital.csv` (D-91) |
| Results, part B | The outcomes, the main estimates and the sensitivity analyses | STROBE 15, 16 and 17 | Table 3, eTables 9 to 13 and the eFigures. `A3_tte_outcomes/`, `A4_VFD_outcomes/`, `A5_mort_outcomes/`. The additions: `A3_tte_outcomes/models/A3_known_effect_tests.csv` (D-87), `A3_tte_outcomes/models/A3_discordant_validity_coefs.csv` and `A3_discordant_cell_counts.csv` (discordant signature-vs-flowsheet construct validity), and `A5_mort_outcomes/models/A345_landmark_coefs.csv` (D-88). For pooled distributions: `A4_vfd_counts.csv` and `A5_los_counts.csv` (D-91) |
| Results, part C | Delivery in each hospital, and the differences between hospitals | STROBE 16; the clustered-data items of TRIPOD-Cluster, by analogy | Figure 2, eTable 8 and eFigure 2. `diagnostics/delivery_rates_by_hospital.csv`, `diagnostics/delivery_counts_by_hospital.csv` (D-91), `A6_benchmark_outcomes/`. The hospitals of all sites: the second round (D-97) |
| Discussion: limitations | The six statements of section 1 | STROBE 19 and 21; RECORD 19.1; STARD 26 for part A | Text of the paper |
| Other information | Where to find the code | RECORD 22.1 | This repository. `export_metadata_<site>.json` holds the code version of each run |

### How other papers compare a rule on the electronic record with a human record

Table 2 has every result that these papers give (D-100).

| Paper | Compared with | What it reports |
|---|---|---|
| King 2026, PMID 42427835, a preprint | Rules for SAT and SBT with chart review of 200 patient-days | Cohen κ |
| Lan 2015, PMID 26167484 | Electronic signatures of the ventilator bundle, sedation breaks and breathing trials among them, with chart review | The four cells; sensitivity and specificity with 95% CI |
| Valencia Morales 2023, PMID 37859860 | Automated extraction for an ICU registry at 11 sites with manual extraction | Percent agreement; κ with 95% CI; sensitivity and specificity |
| Galloway 2026, PMID 41518853 | Variables from the electronic record of 113 hospitals with manual abstraction | κ first; sensitivity, specificity and both predictive values |
| Ohbe 2026, PMID 41581913 | Administrative data of 4 ICUs with an ICU registry | Sensitivity and specificity |
| Lichtner 2026, PMID 41363995 | Automated check of ICU guidelines at 5 hospitals with human review | Accuracy of the system and of the human reviewers. The reviewers were right less often |

- **How many measures.** A checklist for validation studies, made from STARD, counts four or more measures of accuracy and their 95% CI as good reporting. It warns that predictive values change with how common the condition is (Benchimol 2011, PMID 21194889). Table 2 therefore gives the share of days with a trial by each source above the predictive values.
- **The names.** Those papers write sensitivity and specificity. The flowsheet is not a gold standard, so Table 2 writes positive and negative percent agreement, and its footnotes give the other names.

## 4. Not yet in the code or the plan

Since D-90 the code has three things this list held before. Analysis 2 names its metrics as agreement (`reported_as` in `A2_metrics.csv`: positive, negative and overall percent agreement). One table and one figure show every definition of the trials side by side (`diagnostics/sensitivity_definitions_all.csv`, `fig_sensitivity_definitions.png`). A list of every shared file, with its version and checksum, is in `<site>_shared_files_manifest.csv`.

Since D-91 the sites share what the coordinating center needs to add them up. Table 1 comes in counts, means and standard deviations, which can be pooled (`diagnostics/table1_pooling.csv`). Each hospital has its 2 by 2 table for each definition (`A2_criterion/models/A2_confusion_by_hospital.csv`), and its eligible days and trials for every definition (`diagnostics/delivery_counts_by_hospital.csv`). The ventilator-free days and the ICU stay come as hospitalizations per day (`A4_vfd_counts.csv`, `A5_los_counts.csv`), because percentiles cannot be pooled.

Considered and dropped: a negative control outcome (such as ICU hypoglycemia or routine labs) is confounded by held enteral feeds, insulin changes, illness severity, and ventilation duration, so a non-null result would be uninterpretable; E-values can be computed at the coordinating center if requested at peer review.

Still open:

- **A chart review of a sample of days.** Of the papers in section 3, those on SAT, SBT and the ventilator bundle compare with a review of the chart. This study compares with flowsheet entries and discordant outcome construct validity (`A3_discordant_validity_coefs.csv`), and leaves chart review for revision if reviewers require it.
- **The statistician's yes to how the sites are pooled.** A first draft of the coordinating center's script is in `code/coordinating/` (D-92). Every statistical choice in it is a draft default, and its [README](../code/coordinating/README.md) lists them.
- **The reference patient of Analysis 6.** The PI agreed to its values, and the statistician reviews them (D-96).

No guideline covers two features of this study: the federated pooling of aggregate results, and a rule-based signature of a care process that is validated by known effects. The paper describes both in its own words.

## 5. What was in the analysis plan, and what was added later

The analysis plan is version 8 of 2026-12-08. "Added" means added after it, with the date and the decision of the [decision log](DECISION_LOG.md). The paper labels each analysis in the same way. Where the log records that a rule was set before its results were seen, the paper says so (D-73, for the outcome of Analysis 3).

| Analysis | In the plan or added | Date | Decision |
|---|---|---|---|
| Analysis 2: agreement with the flowsheet, main definitions | Plan | 2026-12-08 | D-47 |
| Analysis 2: its sensitivities 2S3 to 2S6, and flowsheet coverage | Plan, written into the scripts later | 2026-12-31 | D-54 |
| Analysis 2: one line for each other definition of the trials (2S1, 2S2, 2S7 to 2S21) | As the definition, below | | |
| Analysis 3: discrete-time, Cox and Fine-Gray models | Plan | 2026-12-08 | D-47, D-53 |
| Analysis 3: which extubation counts (death or hospice within 48 hours), and the competing events | Added: the plan marked its 12-hour rule as interim | 2027-01-01 | D-73 |
| Analysis 3: four checks of that outcome | Added | 2027-01-01 | D-74 |
| Analysis 4: two-part model of ventilator-free days | Plan | 2026-12-08 | D-47 |
| Analysis 5: ICU stay, and death in hospital | Plan | 2026-12-08 | D-47, D-53 |
| A discharge to hospice counts as a death (28-day outcomes, Analysis 5) | Added: the study team | 2026-12-02, and the rules document of 2026-12-23 | DEV-23 |
| Analysis 6: delivery between hospitals | Plan. Its risk-standardized rates are not written | 2026-12-08 | D-53, D-54 |
| Covariates at time zero, ICU type, multiple imputation | Plan, written into the scripts later | 2026-12-31 | D-54 |
| Complete rows and episode means as sensitivities | Plan, written into the scripts later | 2026-12-31 | D-54 |
| S1 (modified SAT) and S2 (SBT of 5 minutes) | Plan | 2026-12-08 | D-47 |
| S3 to S8 | Added: the team's rules document | 2026-12-23 | D-57 |
| S3 turned round: dexmedetomidine must stop is the sensitivity | Changed | 2027-01-01 | D-78 |
| S8 as a rate without a model | Changed | 2027-01-01 | D-76 |
| S9 (a paralytic counts as off after 24 hours) | Added | 2026-12-31 | D-63 |
| S10 and S11 (PEEP of 5 for the trial, and for the night) | Added: team meeting of 2026-11-18, split in two later | 2027-01-01 | D-67, D-72 |
| S12 (the six eligible hours added up) | Added | 2027-01-01 | D-82 |
| S13 (a dose carried for 6 hours) | Added | 2027-01-01 | D-83 |
| S14 (a vasopressor limit of 0.1) | Added | 2027-01-01 | D-84 |
| Mean difference in ventilator-free days, final liberation from a landmark, daily states (section 4.7 of script 345) | Added, as sensitivities beyond the plan | 2026-12-30 | D-47, D-48 |
| The known-effect test of the daily model | Added, proposed: the statistician decides whether it is the main analysis | 2027-01-01 | D-87 |
| The episode models from a landmark of 48 hours | Added, proposed: the statistician decides whether it is the main analysis | 2027-01-01 | D-88 |
| Mortality as a secondary outcome | Changed: the plan gave it the same weight | 2027-01-01 | D-89 |
| Counts of what each rule does, started trials, and the days that two rules count differently | Added, counts without a model | 2027-01-01 | D-75, D-82, D-85 |
| How the sites are pooled | Added, a draft: the statistician decides | 2027-01-01 | D-92 |
| Patients with and without a trial found, described without a test | Added, from the first draft of the paper | 2027-01-01 | D-99 |
| The factors that go with delivery, pooled from the models of Analysis 6 | Added, from the first draft of the paper | 2027-01-01 | D-99 |
| F1 score of the agreement | Added, from the first draft of the paper | 2027-01-01 | D-99 |
| Agreement: >=50% overall charting + >=10% eligible-hospitalization delivery floor primary, 10% broader sensitivity (2S22, 2S23), suppressed summed-day measures and CI-free eFigure 1 dots when counts hidden, and further measures | Added | 2027-01-01 | D-100 |
| The hospitals of all sites compared in a second round | Added, after the CLIF proning study | 2027-01-01 | D-97 |
| One reference patient for Analysis 6 at every site | Changed: the plan has the site medians as an interim rule | 2027-01-01 | D-96 |
| Discordant signature-vs-flowsheet construct validity (4-group daily models, paired single-source models, and within-site contrast pooling) | Added | 2027-01-02 | `2027-01-02-rules-12` |
