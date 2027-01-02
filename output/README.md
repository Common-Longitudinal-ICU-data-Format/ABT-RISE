# The output of a run

Git ignores everything in this folder except this file. The layout is that of the [CLIF project template](https://github.com/Common-Longitudinal-ICU-data-Format/CLIF-Project-Template).

| Folder | Made by | Content | Share? |
|---|---|---|---|
| `intermediate_phi/` | Steps 01 to 06 | Row-level data, File 1 and File 2 (`analysis/`), and the full results with every small count (`results/`) | **Never** |
| `final_no_phi/` | Step 07 | The tables of `results/` listed below, with counts of 1 to 10 hidden | With the coordinating center only, after [your check](../README.md#5-check-and-share-the-results) |
| `final_no_phi_second_round/` | Step 08 | One table for the comparison of all hospitals, when the coordinating center asks for it | With the coordinating center only |

`results/` has the same folders and file names as `final_no_phi/`, and more: the figures, the text versions of Table 1 (`table1_cohort_characteristics.csv`, `table1b_delivered_vs_not_smd.csv`), and the data behind the figures. They stay at the site.

## Every file of `final_no_phi/`

The name of the site is left out here. Files of steps 01 to 05 end in `_<site>`, and files of step 06 start with `<site>_`. **Used in** says what the coordinating center makes from a file ([the paper's items](../code/coordinating/README.md#the-tables-and-figures-of-the-paper)). "Check" is a file that is read by a person and not pooled.

### `flow_diagrams/`

| File | Step | Content | Used in |
|---|---|---|---|
| `consort_cohort` | 01 | Hospitalizations, from all to the cohort | Figure 1 |
| `consort_vent_days` | 01 | Days in the ICU, to ventilator days | Figure 1 |
| `consort_sat_days`, `consort_sbt_days` | 03, 04 | Ventilator days, to eligible days and days with a trial | Figure 1, eTable 1 |

Each is a `.json` with the numbers and a `.png` with the drawing.

### `diagnostics/`

| File | Content | Used in |
|---|---|---|
| `table1_pooling.csv` | Table 1 as counts, means and SDs: all patients, those eligible for each trial, and those with and without a trial found | Table 1, eTables 2 to 4 |
| `table1_ranges.csv` | The same numbers as patients in fixed ranges, for the pooled medians | Table 1, eTables 3 and 4 |
| `delivery_counts_by_hospital.csv` | Eligible days and trials of each hospital, under each definition | Figure 2, eTable 8 |
| `sensitivity_definitions_all.csv` | Every outcome model under each definition of the trials | eFigures, one for each outcome |
| `model_specs_a345.csv`, `model_specs_a6.csv` | What each model was: family, outcome, covariates, rows, events | Decides which sites are pooled |
| `covariate_checks_a345.csv`, `covariate_checks_a6.csv` | Why a covariate was dropped | Decides which sites are pooled |
| `model_vcov_a345.csv`, `model_vcov_a6.csv` | The covariance matrix of each model | Second round; discordant contrast pooling |
| `delivery_rates_by_hospital.csv` | The rates of the main definitions, with the eligible days that are not known | Check |
| `delivery_rates_fig.csv`, `SA_age_split_delivery_rates_fig.csv` | Delivery by ventilator day, for everybody and by age group | Check |
| `SA_delivery_rates_by_age_group.csv` | Delivery in each hospital, by age group | Check |
| `SAT_awakening_summary.csv`, `SAT_interruption_times.csv` | What followed an interruption of sedation: awake, extubated, sedation again | Check |
| `missingness_full_cohort.csv`, `missingness_analytic.csv`, `missingness_analysis_level_summary.csv`, `missingness_analysis_level_pervar.csv` | Missing values in the cohort and in each analysis | Check |
| `baseline_covariates_summary.csv`, `covariate_quality_flags.csv`, `impossible_values.csv` | The covariates, and values outside their limits | Check |
| `sedation_agent_count_distribution.csv`, `sedation_cooccurrence_matrix.csv`, `sedation_distribution_fig.csv` | Which sedatives are given, and together | Check |
| `zero_sedation_profile.csv`, `zero_vent_day_profile.csv` | Patients without a sedative, and without a ventilator day | Check |
| `icu_type_coding.csv`, `death_window_28d.csv` | How the ICU types were grouped and how deaths were found | Check |
| `flowsheet_documented_years.csv` | Which hospital-years chart the SAT and the SBT, with their eligible days and trials, beside all years | Table 2, eTable 5 |
| `fig_adj_comparison_data.csv` | The outcome models with and without adjustment | Check |
| `session_info_a2.txt`, `session_info_a345.txt`, `session_info_a6.txt` | The R packages of the run | Check |

### `A2_criterion/`: the signature against the flowsheet

| File | Content | Used in |
|---|---|---|
| `models/A2_confusion_by_hospital.csv` | The four counts for each hospital and definition | Table 2, eTables 6 and 7, eFigure 1 |
| `models/A2_confusion_matrix.csv`, `models/A2_sensitivity_confusion_matrix.csv` | The same for the site | Must equal the sum of the hospitals |
| `models/A2_metrics.csv`, `models/A2_sensitivity_metrics.csv` | The agreement of the site, with bootstrap intervals | Check |
| `models/A2_flowsheet_coverage.csv`, `models/A2_multiplicity_assessment.csv` | How often each hospital charts the flowsheet, and days with several entries | Check |
| `models/A2_denominator_comparison.csv`, `models/A2_cohort_gate_sensitivity_wide.csv`, `models/A2_cohort_gate_sensitivity_delta.csv` | Agreement on other sets of days | Check |
| `models/A2_age_stratified_metrics.csv`, `models/A2_age_stratified_confusion_matrix.csv` | Agreement by age group | Check |
| `figures/A2_SAT_boot_dist.csv`, `figures/A2_SBT_boot_dist.csv`, `figures/A2_sensitivity_boot_dist.csv`, `figures/A2_age_stratified_boot_dist.csv` | The bootstrap copies | Check |
| `figures/A2_D4_kappa_by_ventday_data.csv`, `figures/A2_D4_kappa_by_ventday_age_stratified_data.csv` | Agreement by ventilator day | Check |

### `A3_tte_outcomes/`, `A4_VFD_outcomes/`, `A5_mort_outcomes/`: the outcomes

| File in `models/` | Content | Used in |
|---|---|---|
| `A3_dt_primary_coefs.csv`, `A3_fg_secondary_coefs.csv`, `A3_cox_secondary_coefs.csv` | Extubation: day by day, with competing events, and cause-specific | Table 3, eTables 11 and 12, eFigures by site |
| `A4_part1_alive28d_coefs.csv`, `A4_part2_vfd_survivors_coefs.csv` | Alive at 28 days, and ventilator-free days in survivors | The same |
| `A5_icu_los_coefs.csv`, `A5_mortality_coefs.csv` | ICU stay, and death in hospital or discharge to hospice | The same |
| `A3_known_effect_tests.csv`, `A345_landmark_coefs.csv` | The known-effect test, and the models from 48 hours | eTable 9 |
| `A3_discordant_validity_coefs.csv`, `A3_discordant_cell_counts.csv` | Four-group signature-vs-flowsheet daily construct validity models, paired single-source models, and cell/event counts | Discordant construct validity (`discordant_validity_pooled.csv`) |
| `A3_outcome_checks_coefs.csv`, `A4_deaths_only_coefs.csv`, `A5_mortality_deaths_only_coefs.csv`, `A5_mortality_anydeath_coefs.csv`, `A345_complete_case_coefs.csv`, `A345_episode_means_sensitivity_coefs.csv` | The checks of the outcome models | eTable 10 |
| `A4_vfd_counts.csv`, `A5_los_counts.csv` | Patients in ranges of days, by the trials found | eTable 13 |
| `A3_sensitivity_coefs.csv`, `A4_sensitivity_coefs.csv`, `A5_sensitivity_coefs.csv` | The definitions one analysis at a time; `sensitivity_definitions_all.csv` has them together | Check |
| `A3_dt_patient_only_coefs.csv`, `A4_patient_only_coefs.csv`, `A5_patient_only_coefs.csv` | The models without the hospital | Check |
| `A3_sensitivity_liberation_landmark.csv`, `A3_sensitivity_liberation_landmark_cif.csv`, `A4_sensitivity_mean_difference.csv`, `A4_multistate_probabilities.csv` | The sensitivities beyond the plan | Check |
| `A3_fg_cumulative_incidence.csv`, `A3_dt_primary_re_variance.csv`, `A3_days_left_out.csv`, `A5_icu_los_overdispersion.csv` | Curves, variance between hospitals, days left out, and the fit of the ICU stay model | Check |
| `A3_endings.csv` | How the ventilation ended, in the rows of the model. `outcome_counts/a3_endings.csv` has the whole cohort | Check |
| `A4_vfd28_descriptive.csv`, `A4_mortality_ascertainment.csv` | Ventilator-free days by the trials found, and where the deaths come from | Check |
| `SA_age65_A3_dt_coefs.csv`, `SA_age65_A3_cox_coefs.csv`, `SA_age65_A3_fg_coefs.csv`, `SA_age65_A3_fg_cumulative_incidence.csv`, `SA_age65_A4_coefs.csv`, `SA_age65_A5_coefs.csv` | The models by age group | Check |

### `A6_benchmark_outcomes/`: delivery between hospitals

| File in `models/` | Content | Used in |
|---|---|---|
| `A6_SAT_glmm_coefs.csv`, `A6_SBT_glmm_coefs.csv` | How the patient and the day before go with delivery | eFigure 2, second round |
| `A6_blups_risk_adj_rates.csv`, `A6_re_variance_mor.csv`, `A6_reference_profile.csv` | The adjusted rate of each hospital, the variation, and the reference patient | Check |
| `A6_ICUtype_glmm_coefs.csv`, `A6_ICUtype_re_variance_mor.csv`, `A6_ICUtype_blups_rates.csv`, `A6_complete_case_coefs.csv` | The same with the ICU type, and on complete rows | Check |
| `A6_hospital_aggregate_summary.csv`, `SA_age_split_A6_hospital_aggregate_summary.csv` | The mean patient of each hospital | Check |
| `A6_icc_patient_diagnostic.csv`, `A6_SAT_ccc_results.csv`, `A6_SBT_ccc_results.csv` | The correlation of the days of one patient, and the rates of the signature against those of the flowsheet | Check |

### The counts of steps 01 to 05

| File | Step | Content | Used in |
|---|---|---|---|
| `outcome_counts/a3_endings.csv`, `a3_reintubation.csv`, `a3_trials_followed.csv`, `a3_death_records.csv`, `before_eligibility.csv` | 05 | How the first ventilation ended, reintubation, what followed a trial, the limits of the death records, and what came before eligibility | Check |
| `sat_standard/sat_stats.csv`, `sbt_both_stabilities/sbt_stats.csv`, `delivery_concordance_summary.csv` in both | 03, 04 | The rates of each hospital, and the agreement with the flowsheet | Check |
| `sat_standard/sat_eligibility_hours.csv`, `sbt_both_stabilities/sbt_eligibility_hours.csv` | 03, 04 | Six hours in a row against six hours added up | Check |
| `sbt_both_stabilities/sbt_rule_counts.csv`, `sbt_started_trials.csv` | 04 | The days that each rule moves, and how the started trials went on | Check |
| `data_checks/data_element_audit.csv`, `flowsheet_charting_matrix.csv`, `sat_sbt_assessment_category_name_counts.csv`, `diagnosis_code_formats.csv` | 01 | What the site charts | Check |
| `data_checks/medication_units.csv`, `dose_conversion_counts.csv`, `dose_entry_gaps.csv` | 01, 02 | Units, doses that could not be converted, and how long a dose goes without a newer entry | Check |
| `data_checks/analysis_files_columns.csv` | 05 | The columns of File 1 and File 2, and how often each is empty | Check |
| `export_metadata.json`, `shared_files_manifest.csv` | 01, 07 | The code and settings of the run, and the checksum of each file | Every check of a site's folder |

`final_no_phi_second_round/` holds `A6_expected_by_hospital.csv` with its own manifest: for each hospital the eligible days, trials, expected rate, and any site-wide unrecorded covariates filled with reference defaults (`n_patients` and `deff_cluster` stay local in `intermediate_phi/second_round/`). It gives the adjusted Figure 2 and the last lines of eTable 8.
