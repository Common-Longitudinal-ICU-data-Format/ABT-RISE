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

All files are in `output_to_share/`. The names of the R files start with `<site>_`.

| Section of the paper | What it reports | Guideline item | Where the code produces it |
|---|---|---|---|
| Methods: setting and data sources | Which data elements each site has, and the code version, definitions version and settings of each run | STROBE 5 and 8 | `data_element_audit_<site>.csv`, `export_metadata_<site>.json` |
| Methods: the cohort | The rules that select the hospitalizations | STROBE 6; RECORD 6.1 | `config/abtrise_params.yaml`, `docs/DECISION_LOG.md` |
| Methods: the definitions | Every rule, threshold and code list for the SAT, the SBT, the outcomes and the covariates | STROBE 7; RECORD 7.1 | `config/abtrise_params.yaml`, `docs/DECISION_LOG.md`, `docs/variable_crosswalk.csv` |
| Methods: data cleaning | Values outside the CLIF ranges, and rows without a time | RECORD 12.2 | `docs/DECISION_LOG.md` (D-09, D-64), `data_element_audit_<site>.csv` |
| Methods: the models | What each model was: its outcome, exposures, covariates, rows and hospitals | STROBE 12 | `diagnostics/model_specs_a345.csv` |
| Methods and Results: missing data | How much is missing, in the full cohort and in each analysis | STROBE 12(c) and 14(b) | `diagnostics/missingness_full_cohort.csv`, `diagnostics/missingness_analytic.csv`, `diagnostics/missingness_analysis_level_summary.csv` |
| Results: participants | The numbers at each step, with the reasons, and the flow diagrams | STROBE 13; RECORD 13.1; STARD 19 for part A | `consort_cohort_<site>.json/.png`, `consort_vent_days_<site>.*`, `consort_sat_days_<site>.*`, `consort_sbt_days_<site>.*`, `diagnostics/exclusion_waterfall.csv`, `diagnostics/exclusion_waterfall_a345.csv`, `diagnostics/fig_consort_file1.png`, `diagnostics/fig_consort_file2.png` |
| Methods and Results: days with an eligibility that is not known | How such days are handled, and how many there are | STARD 15 | `consort_sat_days_<site>.*`, `consort_sbt_days_<site>.*` |
| Results: the patients | Table 1 | STROBE 14(a); STARD 20 for part A | `diagnostics/table1_cohort_characteristics.csv` |
| Results, part A | The hospital-years that chart the flowsheet, the cross tabulation of signature and flowsheet, and the estimates with their intervals | STARD 23 and 24 | `diagnostics/flowsheet_documented_years.csv`, `A2_criterion/` |
| Results, part B | The outcomes, the main estimates and the sensitivity analyses | STROBE 15, 16 and 17 | `A3_tte_outcomes/`, `A4_VFD_outcomes/`, `A5_mort_outcomes/`. The two proposed additions: `A3_tte_outcomes/models/A3_known_effect_tests.csv` (D-87) and `A5_mort_outcomes/models/A345_landmark_coefs.csv` (D-88) |
| Results, part C | Delivery in each hospital, and the differences between hospitals | STROBE 16; the clustered-data items of TRIPOD-Cluster, by analogy | `diagnostics/delivery_rates_by_hospital.csv`, `A6_benchmark_outcomes/` |
| Discussion: limitations | The six statements of section 1 | STROBE 19 and 21; RECORD 19.1; STARD 26 for part A | Text of the paper |
| Other information | Where to find the code | RECORD 22.1 | This repository. `export_metadata_<site>.json` holds the code version of each run |

## 4. Not yet in the code or the plan

Since D-90 the code has two things this list held before. Analysis 2 names its metrics as agreement (`reported_as` in `A2_metrics.csv`: positive, negative and overall percent agreement). One table and one figure show every definition of the trials side by side (`diagnostics/sensitivity_definitions_all.csv`, `fig_sensitivity_definitions.png`). A list of every shared file, with its version and checksum, is in `<site>_shared_files_manifest.csv`.

Still open:

- **A statement for each analysis whether it was in the plan or added later, with the date.** The decision log has the dates.
- **A negative control outcome.**
- **How the coordinating center pools the estimates of the sites and reports heterogeneity.** No script for it is in the repository yet.
- **A pooled Table 1.** The sites share medians and quartiles, which cannot be pooled. Means, standard deviations and counts can.
- **A pooled agreement with the variation between hospitals.** The sites share one 2 by 2 table per site, not one per hospital.
- **Delivery in each hospital for every definition.** The counts per hospital exist for the main definition and six of the others.
- **What to do with counts under 10 in shared files.** This is open ([decisions-for-review.md](decisions-for-review.md), section 1.4, point d).

No guideline covers two features of this study: the federated pooling of aggregate results, and a rule-based signature of a care process that is validated by known effects. The paper describes both in its own words.
