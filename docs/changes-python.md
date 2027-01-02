# What changed in the Python code since commit 0882f68

For the data scientist who wrote the original code and who reviews, maintains and reruns it.

## Read this first

**What still needs your review is pull request 9, which is open.** It holds all of part C. It also holds seven entries of parts A and B, which were written after pull request 7 was merged: step 02b of A20, and P3 to P8.

| Order | Read | Entries | Length | Where the code is |
|---|---|---|---|---|
| 1 | [decisions-for-review.md](decisions-for-review.md), section 3: what to check, and what to confirm on site data | | half a page | |
| 2 | **Part C**: its table in [section 1](#1-summary), then [section 8](#8-part-c-pi-decisions-of-2027-01-01). The PI decisions of 2027-01-01 (log, D-69 to D-89) | 15: C1 to C15 | about 4,700 words | Pull request 9, open |
| 3 | A20 in [section 6](#6-part-a-merged-in-pull-request-6), and P3 to P8 in [section 7](#7-part-b-rules-of-2026-12-23-and-pi-decisions-of-2026-12-31) | 7 | about 1,100 words | Pull request 9, open: commits `687acbc`, `0f97b73` and `f63c8ce` |
| 4 | The rest of **part B**: the rules document of 2026-12-23 and the PI decisions of 2026-12-31 | 22 of its 28 | about 3,400 words | Merged: pull request 7, commit `4959b92` |
| 5 | The rest of **part A**: drug rules, VFD-28 and local time | 21 of its 22 | about 2,500 words | Merged: pull request 6, commit `2e8538f` |

- **Part C** changes the main SBT rule (C1 to C3), the main SAT rule (C9), the weight behind a vasopressor dose (C10) and the outcome of Analysis 3 (C5). So the definitions version is `2027-01-01-rules-11`, and every file must be made again ([section 3](#3-what-to-rerun)).
- **Part A** (22 entries, about 2,700 words) is merged: pull request 6, commit `2e8538f`. Every statement was read in the code of that commit. Its Python tests passed on 2026-12-31 (299 tests, made-up patients only).
- **Part B** (28 entries, about 4,300 words) up to P2 is merged too: pull request 7, commit `4959b92`. It was compared with the code of that commit on 2026-12-31. Its 398 Python tests passed.
- **Names of today.** Every function, file, setting, column and test named here exists under that name at commit `1641fab`, also in parts A and B. Where part C renamed or removed one, the entry gives the name of today or says that it is gone. At that commit all 537 Python tests pass. C12 to C15 came after that commit, and with them the suite has 546 tests. They read made-up patients only and take under a minute.
- **Pull request 8** (merged, commit `db431c8`) changed no rule. In Python it changed only what a style check asked for: the order of imports, `zip(..., strict=True)` and `UTC`.

How to review one change: read its row in the table of section 1, open the function named under "Where", then run the test.

```bash
git diff 0882f68 2e8538f -- code/helper/sat.py         # part A, one file at a time
git diff 2e8538f 4959b92 -- code/helper/sat.py         # part B up to P2
git diff 4959b92 f63c8ce -- code/helper/sat.py         # step 02b of A20, and P3 to P8
git diff f63c8ce 1641fab -- code/helper/sbt.py         # part C
uv run python -m pytest tests/test_sat.py -k lapse     # one test or a group
uv run python -m pytest tests                          # all of them
```

Words used here:

- **Eligible time**: the moment at which the conditions have held for enough hours in a row during the night.
- **Followed ventilation**: the first ventilation in the ICU, from intubation to its outcome. Only its days are ventilator days.
- **Low support**: the settings that count as an SBT. **Full support**: a controlled mode, volume support, APRV, pressure support above 8, or the pressure support mode with a PEEP above 8 (C1).
- **Lapse**: a dose had no newer entry for 12 hours, so it no longer counts as running. In the sensitivity `carry_6h` the limit is 6 hours (C12).
- **Excel**: analysis plan v8. **Log**: [DECISION_LOG.md](DECISION_LOG.md), where the DEV and D numbers are explained. **PI**: principal investigator.
- **Rules document**: "SAT/SBT definitions: final rules" of the study team, 2026-12-23.
- **Main rule** and **sensitivity**: the main rule gives the columns without a suffix, such as `SBT_eligible`. A sensitivity is the same rule with one thing changed, and its columns end in its name, such as `SBT_eligible_5h`. S3 and S8 to S14 are the numbers that R gives them ([changes-r.md](changes-r.md), section 5.1).

The changes in R are in [changes-r.md](changes-r.md).

Contents: [summary](#1-summary) · [pipeline map](#2-map-of-the-pipeline) · [what to rerun](#3-what-to-rerun) · [columns](#4-new-and-changed-columns) · [example patient](#5-one-made-up-patient) · [part A](#6-part-a-merged-in-pull-request-6) · [part B](#7-part-b-rules-of-2026-12-23-and-pi-decisions-of-2026-12-31) · [part C](#8-part-c-pi-decisions-of-2027-01-01) · [open points](#9-open-points) · [references](#10-references)

## 1. Summary

**Definition**: a study rule changed, so results change on purpose. **Bug fix**: the code did not do what the rule says. **Robustness**: the rule is the same, and the code now runs or fails more safely.

### Part A: merged

| Id | Change | Kind | Log |
|---|---|---|---|
| A1 | Ketamine and dexmedetomidine count as sedatives. For dexmedetomidine, changed by C9 | definition | DEV-17 |
| A2 | A running dose is carried 12 hours, then it lapses | definition | DEV-18 |
| A3 | An SAT needs a charted stop; a lapse is never a stop | definition | DEV-18, D-26 |
| A4 | Eligible days without a sedative at night are marked `opioid_only` | definition | DEV-17 |
| A5 | A vasopressor at an unknown dose makes the SBT day indeterminate | definition | DEV-19 |
| A6 | Full support must run 60 minutes right up to the SBT | definition | DEV-20 |
| A7 | SBT minutes stop counting when the followed ventilation ends | bug fix | D-30 |
| A8 | A T-piece charted as a mode name is recognized and carried forward | bug fix | D-34 |
| A9 | A vasopressor dose that cannot be converted replaces the dose before it | bug fix | DEV-19 |
| A10 | A drug that starts exactly at 05:00 did not run in the night | bug fix | none |
| A11 | VFD-28 is the final time off the ventilator, in elapsed days | definition | DEV-15 |
| A12 | One linked death from two sources; impossible death records are ignored | definition and bug fix | D-49, D-52 |
| A13 | Trials are also counted up to 48 hours and up to 28 days after intubation | definition (added) | D-48 |
| A14 | New local file with every change between on and off the ventilator | definition (added) | DEV-15 |
| A15 | Vasopressor on the day before = any running dose; an unknown dose is flagged | definition | D-55 |
| A16 | `extubation_day` marks an extubation also when the patient died that day | definition (added) | D-55 |
| A17 | Flowsheet: screen done and number of deliveries per day | definition (added) | D-55 |
| A18 | Mode name, discharge category and diagnosis format are matched in lower case | bug fix | none |
| A19 | Local time is right on shifted dates; outcomes use elapsed time | bug fix | D-50, D-51 |
| A20 | SOFA is calculated in batches, in its own step 02b. The step is in pull request 9 | robustness | D-56 |
| A21 | New shared table: how long doses go without a newer entry | robustness | DEV-18 |
| A22 | The settings check refuses other VFD-28 limits | robustness | none |

### Part B: rules of 2026-12-23 and PI decisions of 2026-12-31

R, V and S are the numbers of the work list for the rules document. P1 to P3 are decisions of the PI of 2026-12-31. P4 and P5 came from a check of what JHU needs. R1 to P2 are merged (pull request 7). P3 to P8 are in pull request 9.

| Id | Change | Kind | Log |
|---|---|---|---|
| R1 | Dexmedetomidine must stop for an SAT, as in A1; "may run" is a new sensitivity. Reversed by C9 | definition (added) | DEV-17 |
| R2 | The 12-hour carry stays. Confirmed as final by C12 | no change | DEV-18 |
| R3 | SBT eligibility needs 60 unbroken minutes of full support, and no low support when the hours are complete | definition | DEV-13, DEV-22 |
| R4 | PS/CPAP mode without a charted pressure support counts as CPAP | definition | DEV-10, D-33 |
| R5 | 2 minutes is called "SBT initiation"; 30 minutes is reported beside it | definition (added) | D-57 |
| R6 | The outcome window of a day runs from 05:00 to 05:00 the next morning | definition | DEV-21 |
| R7, R8 | VFD-28 rules, done in part A (A11) | no change | DEV-15 |
| R9 | 6 hours in a row for SAT and SBT, 5 hours as a sensitivity. Confirmed as final by C11 | definition | DEV-09 withdrawn |
| R10 | Discharge to hospice counts as a death in the 28-day outcomes | definition | DEV-23 |
| R11 | FiO2, PEEP or SpO2 never charted: the day is unknown, not eligible | definition | DEV-25 |
| R12 | Names of length of stay and of the ventilation count | labels only | none |
| R13 | A patient extubated outside the ICU is left out of the cohort | definition | DEV-11 |
| R14 | Delivery is searched from the eligible time, 04:00 at the earliest | follows from R9 | D-30 |
| V2 | Device "Other", and a trach collar without the tracheostomy flag, are skipped | definition | DEV-24 |
| V5 | Prior-day NEE also as mean and maximum | definition (added) | D-59 |
| V6 | Impossible ventilator settings and vital signs become blank | robustness | D-09 |
| V7 | Every spelling of ICD-10-CM is read for the Charlson index | bug fix | D-60 |
| V8 | "No" in a delivery pass/fail field means not delivered | definition | DEV-26 |
| V11 | `no_6h_window` means only that the hours were not reached | definition | none |
| S | Sensitivity versions of the SAT | definition (added) | D-57 |
| P1 | A paralytic whose entries ended without a charted stop: the day is unknown, not eligible | definition | DEV-27 |
| P2 | Three groups for waking up within 4 hours after an SAT | definition | DEV-28 |
| P3 | Sensitivity: a paralytic without a charted stop counts as off 24 hours after its last entry | definition (added) | D-63 |
| P4 | A row without its time is left out. Times in nanoseconds are tested in a full run | bug fix | D-64 |
| P5 | SOFA does not depend on how a site spells its categories | bug fix | D-65 |
| P6 | The discharge categories of CLIF 3.0 are read, so these patients get their 28-day outcome | bug fix | D-66 |
| P7 | Sensitivity: a PEEP limit of 5 in place of 8 for the SBT. Replaced by C4 | definition (added) | D-67 |
| P8 | Counts of what happened before a patient was first eligible | output (added) | D-68 |

### Part C: PI decisions of 2027-01-01

| Id | Change | Kind | Log |
|---|---|---|---|
| C1 | Full support also holds volume support, APRV, and the pressure support mode with a PEEP above 8 | definition | D-69 |
| C2 | The mode category Blow by on a ventilator is a T-piece | definition | D-70 |
| C3 | APRV never passes the PEEP limit. In the mode category Other the eligibility is not known | definition | D-71 |
| C4 | Two PEEP sensitivities in place of one: the trial alone, and the night alone | definition (changed) | D-72 |
| C5 | Step 05 decides how the first ventilation ended, for Analysis 3 | definition | D-73, D-74, D-77 |
| C6 | Counts of what each new rule does, and a reintubation table | output (added) | D-75 |
| C7 | S8 has a rate and no model | R only | D-76 |
| C8 | Each rule says why, with the PubMed ID of its source. The search for stretches no longer sorts the table on every call | comments, robustness | none |
| C9 | Dexmedetomidine may keep running during an SAT. The sensitivity is the reverse | definition | D-78 |
| C10 | A dose charted without /kg uses any weight of the patient, and the median weight of the site when there is none | definition | D-79, D-80 |
| C11 | The six eligible hours must be in a row: final. A sensitivity adds them up, and two tables count the days that differ | definition (confirmed), sensitivity (added) | D-81, D-82 |
| C12 | The infusion limit of 12 hours is final. A sensitivity carries every running dose for 6 hours, from a second table of step 02 | definition (confirmed), sensitivity (added) | D-83 |
| C13 | A sensitivity with a vasopressor limit of 0.1 for the SBT screen | sensitivity (added) | D-84 |
| C14 | Started trials are counted by how they went on. None is called "failed" | output (added) | D-85 |
| C15 | File 1 says which started SBTs the end of the ventilation cut short, for the known-effect test in R | column (added) | D-85, D-87 |
| C16 | A last step makes the folder to share and hides small counts. All steps write to `output/intermediate_phi/results/` | output | D-93 |
| C17 | File 2 has the ICU stay after the landmark, and race, ethnicity and language for the description of the patients | columns (added) | D-94, D-95 |
| C18 | File 1 and File 2 have the body mass index, the RASS, ketamine and dexmedetomidine for the description of the patients | columns (added) | D-101 |

D-86 fixes the bounds of a later check of the median weight. It is not coded, so it has no entry (section 9, point 3). D-87 is a proposed addition to the outcome analysis in R, for the statistician's review: C15 is its Python part. D-88, the episode models from the landmark, and D-89, mortality as a secondary outcome and the reporting guidelines, change no Python code. D-88 reads the `*_landmark` columns that File 2 has since A13. [changes-r.md](changes-r.md), section 2.10, has all three. D-90 and D-91 change the R output only: sections 2.11 and 2.12 there.

Part C also has three small changes without a decision, for Windows and for a site without git. They are at the end of section 8.

## 2. Map of the pipeline

Every step is a marimo file with little logic. The rules are in `code/helper/`, the numbers and lists in `config/abtrise_params.yaml`. "Private" is `output/intermediate_phi/` (patient rows, never shared). "Shared" is `output/intermediate_phi/results/` (counts only), from which step 07 makes `output/final_no_phi/` (C16).

| Step | Reads | Writes, private | Writes, shared | Rules in |
|---|---|---|---|---|
| 01 `01_cohort.py` | The nine CLIF tables listed in `clif_tables` of the YAML | `cohort`, `cohort_days`, `imv_episodes`, `resp_waterfall_cohort`, `vitals_cohort`, `labs_cohort`, `meds_cohort`, `assessments_cohort`, and `clif_cohort/` for SOFA | Two flow diagrams, the audit, five count tables and the run record | `cohort.py`, `cohort_tables.py`, `elements.py`, `comorbidity.py`, `localtime.py`, `sofa.py` |
| 02 `02_wide_dataset.py` | The files of step 01 | `wide_dataset`: one row per charted time, plus a row for a lapse that falls between charted times. `wide_dataset_carry_6h`: the same table with every running dose carried for 6 hours (C12) | One count table | `wide.py`, `trial_contract.py` |
| 02b `02b_sofa.py` | `cohort`, `cohort_days`, `clif_cohort/` | `sofa_days`, `sofa_first_hours` | nothing | `sofa.py` |
| 03 `03_sat.py` | `cohort`, `cohort_days`, `wide_dataset`, `wide_dataset_carry_6h`, `assessments_cohort`, `sofa_days` | `sat_standard/sat_day_level`: one row per calendar day | SAT flow diagram, Table 1, rates, the count of C11, agreement | `sat.py`, `trials.py`, `reports.py` |
| 04 `04_sbt_both.py` | As step 03, without `sofa_days`, plus the day file of step 03 | `sbt_both_stabilities/sbt_day_level` | The same for SBT, and the counts of C6 and C14 | `sbt.py`, `trials.py`, `trial_contract.py`, `reports.py` |
| 05 `05_analysis_dataset.py` | `cohort`, both day files, `wide_dataset`, `resp_waterfall_cohort`, `sofa_first_hours` | `analysis/file1_person_period`, `analysis/file2_hospitalization_level`, `analysis/imv_states` | Six count tables | `analysis_files.py`, `first_extubation.py`, `reports.py` |

Private files are parquet. Steps 03 and 04 also put a copy of their day file under `output/intermediate_phi/analysis/` for R.

**Every file that the steps write to the shared folder.** The entry in brackets added the file. A file without one was there at `0882f68`.

| Step | Files in `output/intermediate_phi/results/` |
|---|---|
| 01 | `consort_cohort_<site>` and `consort_vent_days_<site>` (each `.json` and `.png`), `data_element_audit_<site>.csv`, `dose_conversion_counts_<site>.csv` (two more columns, C10), `medication_units_<site>.csv`, `flowsheet_charting_matrix_<site>.csv`, `sat_sbt_assessment_category_name_counts.csv`, `diagnosis_code_formats_<site>.csv`, `export_metadata_<site>.json` |
| 02 | `dose_entry_gaps_<site>.csv` (A21) |
| 02b | nothing |
| 03 | `consort_sat_days_<site>` (`.json` and `.png`). In `sat_standard/`: `table1.csv`, `table1.json`, `sat_stats_<site>.csv`, `sat_eligibility_hours_<site>.csv` (C11), and `delivery_concordance_summary.csv` at a site that charts SAT deliveries |
| 04 | `consort_sbt_days_<site>` (`.json` and `.png`). In `sbt_both_stabilities/`: `table1.csv`, `table1.json`, `sbt_stats_<site>.csv`, `sbt_rule_counts_<site>.csv` (C6), `sbt_eligibility_hours_<site>.csv` (C11), `sbt_started_trials_<site>.csv` (C14), and `delivery_concordance_summary.csv` at a site that charts SBT deliveries |
| 05 | `a3_endings_<site>.csv`, `a3_death_records_<site>.csv`, `a3_reintubation_<site>.csv`, `a3_trials_followed_<site>.csv` (C6), `before_eligibility_<site>.csv` (P8), `analysis_files_columns_<site>.csv` |

New since `0882f68`: the step `02b_sofa.py`, and the modules `comorbidity.py`, `first_extubation.py` (part C), `localtime.py`, `sofa.py`, `trial_contract.py` and `versions.py`. `trial_contract.py` is shared with the CLIF Compass project: both repositories hold the same file. Change it in both, or in neither.

## 3. What to rerun

**Rerun everything, from step 01, and then R.** Do not mix files of different versions. The shared files carry `definitions_version`, now `2027-01-01-rules-11`: never pool results of two versions.

- Every step, and R, stops when one of its input files has another version (`versions.py`). So after a change of version, a run that starts later than step 01 stops with an error.
- Part A: step 01 reads two more drugs, and it stores exact times (`*_instant` columns) that step 05 needs. Step 05 stops with an error when they are missing.
- Part B changes step 01 again: cohort (R13), ventilator days (R6), devices (V2), limits (V6) and Charlson (V7).
- Part C changes step 01 (the weight for a dose, C10), step 02 (the second table, C12), step 03 (C9, C11, C12), step 04 (C1 to C4, C6, C11 to C14) and step 05 (C5, C6, and the columns of C12, C13 and C15).
- Keep earlier results in another folder. Numbers from before and after are not comparable.
- Sites with shifted dates (MIMIC) need this most: their summer nights were read one hour late (A19).
- Step 02b calculates SOFA, which steps 03 and 05 then read (A20). `run_all.sh` and `run_all.ps1` run it.
- Low memory: set `sofa_batch_size` in `clif_config.json` below 10000, and go on from step 02b.

After any code change, run `uv run python code/helper/sync_docs.py`. It refreshes the line numbers in the YAML and in the crosswalk, and a test fails when they are old.

Run the whole pipeline on synthetic data too, not only the unit tests. In part B that run found a missing column that no unit test had found (R1).

First things to look at after a rerun at a new site. All are counts in the shared folder:

1. `dose_entry_gaps_<site>.csv`: a large `share_over_12h` means that many running doses lapse (A2). `share_over_6h` shows how many lapse when a dose is carried for 6 hours (C12).
2. `diagnosis_code_formats_<site>.csv`: which ICD formats the site has (A18).
3. `analysis_files_columns_<site>.csv`: columns that are empty.
4. The flow diagrams: how many days are "Not known" (A5, R11, P1, C3).
5. `dose_conversion_counts_<site>.csv`: `n_rows_median_weight` and `n_hospitalizations_median_weight`, the doses converted with the median weight of the site (C10).
6. `sbt_rule_counts_<site>.csv`: the days that the mode category Other makes unknown, and the trials found only by Blow by (C2, C3, C6).
7. `a3_endings_<site>.csv`: patients who left on the ventilator with no tracheostomy charted (C5, C6).
8. `sat_eligibility_hours_<site>.csv` and `sbt_eligibility_hours_<site>.csv`: the days that differ between six hours in a row and six hours added up (C11).
9. `sbt_started_trials_<site>.csv`: per hospital, the trials that started, that held 30 minutes, that ended with the ventilation, and that were started, not sustained to 30 minutes (C14).

## 4. New and changed columns

At commit `1641fab` File 1 has 98 columns and File 2 has 107. With C12 and C13, File 1 has 107 and File 2 has 110. With C15, File 1 has 108. Each is named below under the part that added it, and again where a later part changed its values. The lists come from the code: `PLAN`, `SENSITIVITY`, `OTHER_UNKNOWN`, `file1` and `file2` in `analysis_files.py`, and `file2_columns` in `first_extubation.py`. "values" means: the same column, other values.

### File 1, one row per ventilator day

Part A:

| Column | Type | Meaning | Change |
|---|---|---|---|
| `sat_screen_done`, `sbt_screen_done` | 0/1 | A screen result, or "screen performed = yes", at any time of the day | new, A17 |
| `sat_delivery_count`, `sbt_delivery_count` | integer | Number of different times with a charted delivery | new, A17 |
| `extubation_day` | 0/1 | The extubation falls on this day, whether or not the patient died later that day | new, A16 |
| `NEE_unknown_prior` | 0/1 | A vasopressor ran at an unknown dose on the day before | new, A15 |
| `vaso_prior` | 0/1 | A vasopressor ran at any charted row of the day before | new, A15 |
| `SAT_eligible`, `SAT_delivered_primary`, `SAT_delivered_modified` | 0/1 | As before, with the new drug rules | values, A1 to A3 |
| `SBT_eligible`, `SBT_delivered_2min`, `SBT_delivered_5min` | 0/1 | As before, with the new SBT rules | values, A2, A5 to A9 |
| `SAT_prop_primary`, `SAT_prop_modified`, `SBT_prop_2min`, `SBT_prop_5min` | 0 to 1 | Share of the earlier eligible days with a trial | values, they follow |
| `sedation_prior` | 0/1 | Every drug in the sedative list, an opioid or a paralytic on the day before | values, A1, A2 |
| `NEE_prior` | number | Median NEE of the day before, without the rows added for a lapse | values, A2, A9 |
| `propofol_prior_flag`, `fentanyl_prior_flag`, `hydromorphone_prior_flag`, `morphine_prior_flag`, `lorazepam_prior_flag`, `midazolam_prior_flag`, `nmb_prior_flag` | 0/1 | The drug ran on the day before, without the rows added for a lapse | values, A2 |
| `awakening_4h`, `time_to_RASS0_h`, `RASS0_event`, `time_to_reinit_h`, `reinit_event` | mixed | The awakening columns. They follow the primary SAT of the day | values, A1 to A3 |

Part B:

| Column | Type | Meaning | Change |
|---|---|---|---|
| `died_today` | 0/1 | The linked death falls in the 05:00 to 05:00 window of the day. Hospice is not a death here. | new, R6 |
| `extubated`, `extubation_day` | 0/1 | Belong to the day that owns the 05:00 to 05:00 window | values, R6 |
| `SBT_delivered_30min` | 0/1 | Low support for at least 30 minutes | new, R5 |
| `SBT_elig_unknown` | 0/1 | Not eligible, but would be if the values that are not known were good | new, R11 |
| `SBT_elig_unknown_5h`, `SBT_elig_unknown_missing_ok` | 0/1 | The same for the two sensitivities with other eligible days. A day can be certain with 5 hours and unknown with 6. | new, R11 |
| `SAT_elig_unknown`, `SAT_elig_unknown_5h`, `SAT_elig_unknown_sedative` | 0/1 | Not eligible, but would be if no paralytic had run after its entries ended | new, P1 |
| `SAT_eligible_5h`, `SAT_delivered_primary_5h`, `SBT_eligible_5h`, `SBT_delivered_2min_5h` | 0/1 | 5 hours in a row instead of 6 | new, R9 |
| `SBT_eligible_missing_ok`, `SBT_delivered_2min_missing_ok` | 0/1 | The Excel rule: a value never charted passes | new, R11 |
| `SAT_eligible_paralytic_24h`, `SAT_delivered_primary_paralytic_24h`, `SBT_eligible_paralytic_24h`, `SBT_delivered_2min_paralytic_24h` | 0/1 | A paralytic without a charted stop counts as off 24 hours after its last entry | new, P3 |
| `SAT_elig_unknown_paralytic_24h`, `SBT_elig_unknown_paralytic_24h` | 0/1 | The days that are still unknown with that limit | new, P3 |
| `SAT_eligible_sedative`, `SAT_delivered_modified_sedative` | 0/1 | Only eligible days with a sedative in the night (`opioid_only` is false) | new, S |
| `SAT_delivered_or_extubated` | 0/1 | Primary SAT, or extubated within 30 minutes after all drugs stopped | new, S |
| `NEE_prior_mean`, `NEE_prior_max` | number | Mean and maximum NEE of the day before | new, V5 |
| `RASS_charted` | 0/1 | The patient has at least one charted RASS until the end of the first ventilation. Filled with the other awakening columns. | new, D-61 |
| `awakening_group` | text | `awake`, `extubated first` or `not awake`, 4 hours after the interruption | new, P2 |
| `awakening_4h` | 0/1 | 1 for `awake` only. A RASS after the extubation no longer counts. | values, P2 |
| `flowsheet_SAT`, `flowsheet_SBT`, `sat_delivery_count`, `sbt_delivery_count` | 0/1, integer | "No" in the pass/fail field no longer counts as delivered | values, V8 |

Part C:

| Column | Type | Meaning | Change |
|---|---|---|---|
| `SAT_eligible`, `SAT_elig_unknown`, every `SAT_delivered_*` and `SAT_prop_*` | as before | Other values: dexmedetomidine may keep running, and alone it does not make a day eligible | values, C9 |
| `SAT_eligible_dex_off`, `SAT_elig_unknown_dex_off`, `SAT_delivered_dex_off` | 0/1 | The SAT when dexmedetomidine must stop too, and alone makes a day eligible | new, C9. The three `*_dex_ok` columns of R1 are gone |
| `time_to_reinit_h`, `reinit_event` | as before | Other values: a restart of dexmedetomidine is no longer a restart of sedation | values, C9 |
| `SBT_eligible`, `SBT_elig_unknown`, every `SBT_delivered_*` and `SBT_prop_*` | as before | Other values: C1, C2 and C3 change the main rule | values, C1 to C3 |
| `SBT_delivered_2min_trial_peep5` | 0/1 | The SBT when the trial needs a PEEP of at most 5, on the eligible days of the main rule (`SBT_eligible`) | new, C4. The `*_peep5` columns of P7 are gone |
| `SBT_eligible_night_peep5`, `SBT_delivered_2min_night_peep5`, `SBT_elig_unknown_night_peep5` | 0/1 | The SBT when the night needs a PEEP of at most 5 | new, C4 |
| `SAT_eligible_added_up`, `SAT_elig_unknown_added_up`, `SAT_delivered_primary_added_up`, `SBT_eligible_added_up`, `SBT_elig_unknown_added_up`, `SBT_delivered_2min_added_up` | 0/1 | Both trials when the six eligible hours of the night are added up | new, C11 |
| `SAT_eligible_carry_6h`, `SAT_elig_unknown_carry_6h`, `SAT_delivered_primary_carry_6h`, `SBT_eligible_carry_6h`, `SBT_elig_unknown_carry_6h`, `SBT_delivered_2min_carry_6h` | 0/1 | Both trials when every running dose is carried for 6 hours | new, C12 |
| `SBT_eligible_nee_01`, `SBT_elig_unknown_nee_01`, `SBT_delivered_2min_nee_01` | 0/1 | The SBT with a vasopressor limit of 0.1 | new, C13 |
| `SBT_ended_with_ventilation` | 0/1 | A started SBT that the end of the first ventilation cut short. 0 on every other day | new, C15 |
| `NEE_prior`, `NEE_prior_mean`, `NEE_prior_max`, `NEE_unknown_prior` | as before | Other values where a dose is charted without /kg: a dose that was unknown for lack of a weight is now converted | values, C10 |

Not changed by name or rule since `0882f68`: `hospitalization_id`, `hospital_id`, `hospital_type`, `location_type`, `vent_start_date`, `vent_day`, `icu_day`, `icu_day_date`, `imv_episode_num`, `flowsheet_SAT_documented`, `flowsheet_SBT_documented`, `sat_delivery_pass_fail_count`, `sbt_delivery_pass_fail_count`, `SOFA_prior`, `FiO2_prior`, `PEEP_prior`, and the eight flowsheet texts: `sat_screen_pass_fail_raw`, `sat_screen_performed_raw`, `sat_delivery_pass_fail_raw`, `sat_delivery_performed_raw`, `sbt_screen_pass_fail_raw`, `sbt_screen_performed_raw`, `sbt_delivery_pass_fail_raw`, `sbt_delivery_performed_raw`. Their values can still follow a changed rule: which days are ventilator days (R6), blank settings (V6) and SOFA (P5).

### File 2, one row per hospitalization

Part A:

| Column | Type | Meaning | Change |
|---|---|---|---|
| `VFD_28` | number, 2 decimals (was a whole number) | Final time off the ventilator up to 28 elapsed days; 0 for an expired discharge by day 28. The same endpoint as CLIF Compass `vfd28`. | redefined, A11 |
| `VFD_28_linked` | number, not rounded | The same, but 0 for a linked death by day 28. R uses this one. | new, A12 |
| `death_28d` | 0/1 | Expired discharge within 28 days of intubation | new, A11 |
| `death_28d_linked` | 0/1 | Linked death within 28 days of intubation | new, A12 |
| `days_to_death_linked` | number | Days from intubation to the linked death, also after day 28 | new, A12 |
| `death_time_conflict` | true/false | The two death sources disagree beyond the window, or the record lies before the intubation | new, A12 |
| `vfd_incomplete` | true/false | Not fully observed: discharged alive before day 28, an open ventilation, or stay data that cannot be used | new, A11 |
| `liberation_event` | text | `extubated` (for good), `died` or `censored` | new, A11 |
| `liberation_time` | number | Days from intubation to that event | new, A11 |
| `SAT_eligible_landmark`, `SBT_eligible_landmark`, `SAT_eligible_28d`, `SBT_eligible_28d` | integer | Eligible days up to the landmark, or up to day 28 | new, A13 |
| `SAT_prop_final_primary_landmark`, `SAT_prop_final_modified_landmark`, `SBT_prop_final_2min_landmark`, `SBT_prop_final_5min_landmark`, `SAT_prop_final_primary_28d`, `SAT_prop_final_modified_28d`, `SBT_prop_final_2min_28d`, `SBT_prop_final_5min_28d` | 0 to 1 | Trials confirmed in that window, divided by its eligible days | new, A13 |
| `landmark_hours` | integer | The landmark that was used (48) | new, A13 |
| `index_imv_hours` | number | Hours from intubation to the outcome of the followed ventilation | new, A13 |
| `NEE_unknown_mean`, `vaso_mean` | 0 to 1 | Share of the ventilator days with the prior-day flag | new, A15 |
| `discharge_dttm` | local time | Discharge | new |
| `death_in_hosp` | 0/1 | Expired discharge, or a death within 24 hours before or after the discharge | values, A12 |
| `vaso_24h` | 0/1 | Now also a vasopressor at an unknown dose | values, A15 |
| `sedation_24h` | 0/1 | Now every drug in the sedative list | values, A1 |
| `CCI` | integer | More spellings of the ICD format are recognized | values, A18 |
| `discharge_category` | text | Now in lower case | values, A18 |
| `SAT_prop_final_primary`, `SAT_prop_final_modified`, `SBT_prop_final_2min`, `SBT_prop_final_5min`, `n_vent_days` | number | Follow File 1 | values |
| `bmi`, `RASS_mean`, `ketamine_mean`, `dexmedetomidine_mean` | number | The last weight and height of the hospitalization, and means of File 1 columns over the ventilator days. For Table 1 only | new |
| `SOFA_mean`, `FiO2_mean`, `PEEP_mean`, `NEE_mean`, `sedation_mean`, `propofol_mean`, `fentanyl_mean`, `hydromorphone_mean`, `morphine_mean`, `lorazepam_mean`, `midazolam_mean`, `nmb_mean` | number | Means of the File 1 columns over the ventilator days. They follow File 1 | values |

`death_flag` and `days_to_death` still hold the record as charted, also when it is impossible. Use the linked columns for analysis.

When a stay cannot be scored, `VFD_28` and the columns built with it are empty, not 0. This happens with an unknown discharge category, times in the wrong order or no confirmed first ventilation.

Part B:

| Column | Type | Meaning | Change |
|---|---|---|---|
| `died_or_hospice` | 0/1 | Death in hospital, or discharge to hospice at any time of the stay | new, R10 |
| `death_28d`, `VFD_28`, `vfd_incomplete`, `death_28d_linked`, `VFD_28_linked` | as before | Discharge to hospice within 28 days counts as a death on that date | values, R10 |
| `death_28d_deaths_only`, `VFD_28_deaths_only`, `death_28d_linked_deaths_only`, `VFD_28_linked_deaths_only` | as the column without the suffix | The same outcome when hospice is a live discharge | new, R10 |
| `SAT_prop_final_primary_5h`, `SAT_prop_final_modified_sedative`, `SAT_prop_final_or_extubated` | 0 to 1 | Proportion for each SAT sensitivity, over its own eligible days | new, R9, S |
| `SBT_prop_final_30min`, `SBT_prop_final_2min_5h`, `SBT_prop_final_2min_missing_ok` | 0 to 1 | The same for the SBT | new, R5, R9, R11 |
| `SAT_prop_final_primary_paralytic_24h`, `SBT_prop_final_2min_paralytic_24h` | 0 to 1 | The same with the 24-hour limit for a paralytic | new, P3 |

Part C:

| Column | Type | Meaning | Change |
|---|---|---|---|
| Every `SAT_prop_final_*` and `SBT_prop_final_*` | as before | Other values: they follow File 1 | values, C1 to C3, C9 |
| `SAT_prop_final_dex_off` | 0 to 1 | Proportion for the sensitivity in which dexmedetomidine must stop | new, C9. `SAT_prop_final_dex_ok` of R1 is gone |
| `SBT_prop_final_2min_trial_peep5`, `SBT_prop_final_2min_night_peep5` | 0 to 1 | Proportions for the two PEEP sensitivities | new, C4. `SBT_prop_final_2min_peep5` of P7 is gone |
| `SAT_prop_final_primary_added_up`, `SBT_prop_final_2min_added_up` | 0 to 1 | Proportions with the eligible hours added up | new, C11 |
| `SAT_prop_final_primary_carry_6h`, `SBT_prop_final_2min_carry_6h` | 0 to 1 | Proportions with every running dose carried for 6 hours | new, C12 |
| `SBT_prop_final_2min_nee_01` | 0 to 1 | Proportion with a vasopressor limit of 0.1 | new, C13 |
| `imv_outcome` | text | How the first ventilation ended, as step 01 found it: `extubated`, `tracheostomy`, `died on ventilator`, `discharged on ventilator`, `end not charted` | new, C5 |
| `A3_ending` | text | The ending that Analysis 3 uses (C5) | new, C5 |
| `A3_event`, `A3_time`, `A3_extubation_cancelled` | text, days, true/false | `extubated`, `competing` or `censored`; its time from the intubation; and whether the first extubation does not count | new, C5 |
| `A3_event_<check>`, `A3_time_<check>`, `A3_extubation_cancelled_<check>` | the same | The same for each of the four checks: `<check>` is `every_extubation`, `7d`, `hospice_never` or `transfers_censored`. Twelve columns | new, C5 |
| `NEE_mean`, `NEE_unknown_mean` | as before | Other values where a dose is charted without /kg: they follow File 1 | values, C10 |

The sensitivities have no proportion before each day, no landmark column and no 28-day column. `days_to_death_linked` stays the time of the death itself. It is empty for a patient sent to hospice without a recorded death, also when `death_28d_linked` is 1.

Not changed by name or rule since `0882f68`: `hospitalization_id`, `hospital_id`, `hospital_type`, `location_type`, `age`, `sex`, `mv_count_in_whole_hospitalization`, `mv_count_in_index_icu_stay`, `ICU_LOS`, `death_flag`, `days_to_death`, `extubation_flag`, `time_to_extubation`, `site_has_flowsheet_sat`, `site_has_flowsheet_sbt`, `intubation_dttm`, `extubation_method`, `hours_to_first_SBT_elig`, `SOFA_24h`, `FiO2_24h`, `PEEP_24h`, `intubation_left_censored`, `extubation_target`, `extubation_confidence_tier`. Their values can still follow a changed rule: the cohort (R13), the devices that end a ventilation (V2) and SBT eligibility.

### Day files of steps 03 and 04

New columns: `opioid_only` (SAT, A4) and `is_indeterminate` (SBT, A5, and SAT, P1). New reason codes: `lapsed` for an SAT that was not delivered (A3), and `unknown` for a day that is not eligible (A5, P1). Part B adds the column and reason `already_low_support` (R3), the three `SBT_delivery_30min` columns (R5) and `died_today` (R6). `sat_first_delivery_time` and `sbt_first_delivery_time` hold the first charted trial of the day (P8).

Part C adds to the SBT day file `mode_without_peep` and `unreadable_mode` (C3), and six true / false columns named `rule_<name>` (C6). Both day files hold the eligibility and delivery of each sensitivity under its File 1 name, so they also gain the `*_dex_off`, `*_night_peep5`, `*_trial_peep5`, `*_added_up`, `*_carry_6h` and `*_nee_01` columns. The SBT day file also has `SBT_ended_with_ventilation` (C14). Since C15 File 1 has it too, as 0/1.

## 5. One made-up patient

Fictional, times only. FiO2 0.40, PEEP 5 and SpO2 96% are charted all the time, with no vasopressor and no paralytic. Propofol and fentanyl are charted often enough that neither dose lapses.

| Time | What is charted |
|---|---|
| Jan 1, 14:00 | Intubated in the ICU. Controlled mode, propofol and fentanyl. |
| Jan 2, 09:00 | Stop charted for both drugs |
| Jan 2, 09:20 | Mode PS/CPAP, pressure support blank |
| Jan 2, 09:30 | Mode PS/CPAP, pressure support 5 |
| Jan 2, 10:05 | Back to the controlled mode |
| Jan 2, 10:15 | Both drugs restarted |
| Jan 3, 03:00 | Extubated in the ICU, never ventilated again |
| Jan 10, 14:00 | Discharged home |

How the rules read it. Both columns were checked by running the functions of that version on these times. The table stops at part B: part C has its own cases in the tests that each entry of section 8 names.

| Question | Part A | Part B |
|---|---|---|
| Is Jan 2 a ventilator day? | Yes. Ventilated all night, 22:00 to 05:00. | Yes |
| Eligible time for SAT and SBT | 03:00 (22:00 + 5 h) | 04:00 (22:00 + 6 h, R9). For the SBT, full support ran at least 60 minutes before 04:00, and there was no low support at 04:00 (R3). |
| Trials count from | 03:00 to midnight | 04:00 to midnight (R14) |
| SAT on Jan 2 | Delivered at 09:00. Both drugs were off until 10:15, longer than 30 minutes, on the ventilator. | The same |
| SBT on Jan 2 | Starts at 09:30. The blank row is skipped. | Starts at 09:20. The blank row is CPAP with PEEP 5 (R4). |
| Minutes of low support | 35: the 2 and 5 minute rules are met | 45: the 2, 5 and 30 minute rules are met |
| Is Jan 3 a ventilator day? | Yes. 22:00 to 03:00 is 5 hours. The day even counts as eligible at 03:00, the minute of the extubation, so it has an opportunity that nobody could use. | No. The outcome came before 05:00 (R6). |
| Which day gets the extubation? | Jan 3 | Jan 2, whose window runs from Jan 2 05:00 to Jan 3 05:00 (R6) |
| VFD-28 | 26.46. Extubated 37 hours after intubation: (672 - 37) / 24. | The same |
| VFD-28 if discharged to hospice instead | 26.46 | 0 (R10). `VFD_28_deaths_only` stays 26.46. |

The search for a trial and the outcome window have different ends. The search ends at midnight. The outcome window ends at 05:00 the next morning. A stop at 00:30 on Jan 3 is therefore not a trial of Jan 2, but an extubation at 00:30 on Jan 3 is an outcome of Jan 2.

## 6. Part A: merged in pull request 6

"Switch" is the way back to the earlier rule. All settings are in `config/abtrise_params.yaml`. All functions are in `code/helper/`.

Part A describes commit `2e8538f`. One thing is newer: step 02b of A20 is in pull request 9. Where part B or part C later renamed a function or a test, the entry gives the name of today.

### A1. Ketamine and dexmedetomidine are sedatives

**Changed on 2027-01-01 by C9, for dexmedetomidine only:** it stays in the list of sedatives, but it may keep running during an SAT, and alone it does not make a day eligible. Ketamine is as described here.

- **Before:** the sedatives were propofol, lorazepam and midazolam. The two other drugs were not read.
- **Now:** all five are sedatives. A patient on any of them can be eligible, and all must be off for an SAT.
- **Why:** PI decision of 2026-12-30 (DEV-17). The trials interrupted the sedative infusions (Kress 2000, Girard 2008), and an EHR definition checked against charts counts both drugs as sedatives (King 2026). The PI confirmed it on 2026-12-31 (R1).
- **Where:** `sat.py`: `running`, `eligible_state`, `delivery`. `params.py`: `all_medications`.
- **Switch:** take the two drugs out of `medications.sedatives`.
- **Columns:** all SAT columns, `sedation_prior`, `sedation_mean`, `sedation_24h`. These last three follow the same list.
- **Test:** `test_sat.py`: `test_every_other_sedative_must_stop` for ketamine, and `test_dexmedetomidine_must_stop_in_the_sensitivity` for the rule of this entry, which is now the sensitivity of C9. `test_analysis_files.py`: `test_sedation_prior_counts_every_sedative_and_the_paralytics`.

### A2. A running dose is carried 12 hours

- **Before:** a dose was carried forward without a limit until the next entry.
- **Now:** a running dose holds for 12 hours. Without a newer entry it is then empty (null) and no longer counts as running. A charted stop is 0 and holds until the next entry. This applies to every continuous drug, also vasopressors. After the lapse of a paralytic, eligibility is not known (P1).
- **Why:** PI decision of 2026-12-30 (DEV-18). Stops are often not charted (King 2026), so an old dose kept running on every later night. 12 hours covers charting once per shift. It is a practical choice: no published standard was found.
- **Where:** `trial_contract.py`: `limit_carry`. `wide.py`: `carry_forward`. The added rows have `expiry_row` = true in the wide table.
- **Switch:** a very large `medications.carry_hours`. The old setting `wide.forward_fill_medications` is gone.
- **Columns:** everything that uses a dose: SAT and SBT eligibility and delivery, NEE, sedation and the agent flags.
- **Test:** `test_wide.py`: `test_a_running_dose_is_carried_to_the_limit_then_it_lapses`, `test_the_limit_covers_charting_once_per_shift`, `test_a_newer_entry_or_a_stop_keeps_the_dose_known`.

### A3. An SAT needs a charted stop

- **Before:** an SAT began when no drug ran any more. With the unlimited carry of A2 that was always a charted 0.
- **Now:** a stop must be charted. A lapse alone gives the reason `lapsed`. If the stop is charted after the lapse, the 30 minutes count from that stop. The drug must still have run after the start of that night (22:00).
- **Why:** DEV-18. Nobody charted when a lapsed infusion ended. The drug counts as off after the lapse and not as unknown, because otherwise most later days of such a patient could not be classified. Report the reason `lapsed` beside `no_stop`.
- **Where:** `sat.py`: `charted_stops`, `interruptions`, `delivery`.
- **Switch:** none for this part. With a very large `carry_hours` nothing lapses.
- **Columns:** `SAT_delivered_primary`, `SAT_delivered_modified`, their proportions and the awakening columns.
- **Test:** `test_sat.py`: `test_a_lapse_is_never_a_stop`, `test_a_stop_charted_after_the_lapse_counts_from_that_stop`, `test_a_late_stop_counts_only_for_a_drug_that_still_ran_in_that_night`.

### A4. Days on opioids only are marked

- **Before:** such days were eligible and could not be told apart.
- **Now:** they stay eligible, and the day file has `opioid_only`. The mark describes the night only. A sedative started later that day can still give a modified SAT.
- **Why:** an opioid may be given for pain (DEV-17).
- **Where:** `sat.py`: `eligibility`. This code was in `03_sat.py` before.
- **Switch:** not needed. No rule reads the mark.
- **Columns:** `opioid_only` in the SAT day file. It is not in File 1.
- **Test:** `test_sat.py`: `test_opioid_only_days_are_eligible_and_flagged`, `test_opioid_only_describes_the_night_and_a_sedative_stopped_later_still_counts`.

### A5. An unknown vasopressor dose makes the SBT day indeterminate

- **Before:** a vasopressor dose that could not be converted failed the hemodynamic check.
- **Now:** the check is not known. If the day would be eligible with that dose within the limit, it gets `is_indeterminate` and the reason `unknown`. It is not eligible. If the other vasopressors alone are above the limit, the check fails.
- **Why:** PI decision of 2026-12-30 (DEV-19). Unknown is not the same as unstable, and inconclusive results should be reported as their own group (Shinkins 2013).
- **Where:** `sbt.py`: `hemodynamic_stable`, `eligibility`. `trials.py`: `night_eligibility`.
- **Switch:** none.
- **Columns:** the reason and `is_indeterminate` in the SBT day file. Such a day has `SBT_eligible` = 0, as before.
- **Test:** `test_sbt.py`: `test_limits`, `test_an_unknown_dose_does_not_move_the_mark`.

### A6. Full support must run 60 minutes right up to the SBT

- **Before:** only the last row with known support before the switch had to be full support.
- **Now:** full support must have run for 60 minutes without a break. Rows with a blank pressure support just before the switch are skipped. They add no time.
- **Why:** study team, 2026-12-23, and PI, 2026-12-30 (DEV-20). A short return to a controlled mode, for suctioning for example, is not the start of an SBT. No study was found that sets the 60 minutes. The nearest is a trial in which one hour back on the ventilator was the rest period after an SBT (Fernandez 2017), so this is an analogy.
- **Where:** `trial_contract.py`: `follows_full_support`. `sbt.py`: `delivery`.
- **Switch:** `sbt.minimum_full_support_minutes: 0`.
- **Columns:** `SBT_delivered_2min`, `SBT_delivered_5min` and their proportions.
- **Test:** `test_sbt.py`: `test_full_support_must_run_an_hour_without_a_break_before_the_switch`, `test_blank_rows_add_no_time_to_the_full_support`.

### A7. SBT minutes end with the followed ventilation

- **Before:** the start of low support was compared with the end of the followed ventilation, but its length was not. Carried settings after that end could complete the 2 minutes.
- **Now:** on the ventilator, only minutes before that end count. A T-piece charted as the device is the exception: it ends the ventilation, and the trial goes on.
- **Why:** bug. The SAT already had this rule (D-24, D-30).
- **Where:** `sbt.py`: `delivery`, `on_t_piece_device`.
- **Switch:** none.
- **Columns:** `SBT_delivered_2min`, `SBT_delivered_5min` and their proportions.
- **Test:** `test_sbt.py`: `test_time_on_the_ventilator_counts_up_to_the_end_of_the_followed_ventilation`, `test_a_trial_that_moves_from_pressure_support_to_a_t_piece_goes_on`.

### A8. A T-piece charted as a mode name

- **Before:** `mode_name` kept the spelling of the site, and it was not carried forward. The next vital sign ended the trial.
- **Now:** it is in lower case without spaces at the ends, and it is carried while device and mode stay the same.
- **Why:** bug (D-34).
- **Where:** `elements.py`: `STANDARD_COLUMNS`. `wide.py`: `carry_forward`. Setting `wide.forward_fill_same_mode`.
- **Switch:** take `mode_name` out of `wide.forward_fill_same_mode`.
- **Columns:** `SBT_delivered_2min`, `SBT_delivered_5min`.
- **Test:** `test_wide.py`: `test_a_mode_name_is_carried_like_the_other_ventilator_settings`. `test_elements.py`: `test_standardize_canonicalizes_category_format_and_mode_name`.

### A9. A vasopressor dose that cannot be converted

- **Before:** the dose before it was carried on beside the flag. When it was charted together with the stop of a bag change, it was read as a stop.
- **Now:** it replaces the earlier dose. The drug runs at an unknown dose until its next entry, for at most 12 hours. NEE then holds only the other vasopressors.
- **Why:** bug (DEV-19).
- **Where:** `wide.py`: `doses`, `dose_summaries`. `trial_contract.py`: `NO_DOSE`.
- **Switch:** none.
- **Columns:** `NEE_prior`, `NEE_mean`, `SBT_eligible`.
- **Test:** `test_wide.py`: `test_a_dose_that_could_not_be_converted_replaces_the_earlier_dose`, `test_a_vasopressor_bag_change_is_not_a_stop`.

### A10. A drug that starts exactly at 05:00

- **Before:** it counted as given during the night.
- **Now:** it does not. The night ends just before 05:00.
- **Why:** bug at the boundary. The log has no entry for it.
- **Where:** `trials.py`: `any_in_night`.
- **Switch:** none.
- **Columns:** `has_paralytics`, `no_sedation`, `opioid_only` and the reason in the day files. Eligibility does not change.
- **Test:** `test_sat.py`: `test_a_drug_started_when_the_night_ends_did_not_run_in_it`.

### A11. VFD-28 is the final time off the ventilator

- **Before:** 28 minus the calendar days with any ventilation. It was 0 when a death was recorded at any time, also after day 28.
- **Now:** 672 elapsed hours from the intubation, minus the time of the last extubation. All ventilation episodes count, also after a tracheostomy.
  - It is 0 with less than 48 hours off, with an expired discharge by day 28, or when the ventilation did not end before discharge.
  - The 48 hours are compared before rounding.
  - After a live discharge the patient is assumed to stay off the ventilator. `vfd_incomplete` marks a discharge before day 28.
- **Why:** PI decision of 2026-12-30 to use the same outcome as CLIF Compass (DEV-15, D-37). Details are in [outcomes.md](outcomes.md).
- **Where:** `analysis_files.py`: `outcomes`. It replaces `ventilated_days`.
- **Switch:** none. The old version is in commit `0882f68`.
- **Columns:** `VFD_28`, `death_28d`, `vfd_incomplete`, `liberation_event`, `liberation_time`.
- **Test:** `test_analysis_files.py`: `test_final_liberation`, `test_expired_disposition_even_without_linked_time`, `test_elapsed_daylight_saving_and_compass_rounding`.

### A12. One linked death from two sources

- **Before:** `death_in_hosp` accepted any death recorded up to 24 hours after discharge, also one recorded days before a live discharge. That could also set the ventilation outcome to "died on ventilator".
- **Now:**
  - An expired discharge is the death, at the discharge time.
  - After a live discharge a recorded death counts, unless it lies more than 24 hours before the discharge, or before the intubation. Such a record is ignored and flagged.
  - Nobody is dropped for a disagreement.
- **Why:** PI decision of 2026-12-30 (D-49). The missing lower limit was a bug (D-52).
- **Where:** `analysis_files.py`: `outcomes`. `cohort.py`: `in_hospital_death`.
- **Switch:** none. The 24 hours are `death.in_hospital_window_hours`.
- **Columns:** `death_28d_linked`, `days_to_death_linked`, `VFD_28_linked`, `death_time_conflict`, `death_in_hosp`.
- **Test:** `test_analysis_files.py`: `test_two_death_sources_are_combined_and_nobody_is_dropped`, `test_a_recorded_death_before_the_intubation_is_a_wrong_record`. `test_cohort.py`: `test_in_hospital_death`.

### A13. Trials counted up to a landmark and up to day 28

- **Before:** only the proportion over the whole ventilation.
- **Now:** also up to 48 hours and up to 28 days after intubation. A trial counts only when its 30, 2 or 5 minutes are complete by then.
- **Why:** for the sensitivity analyses in R. The PI chose 48 hours on 2026-12-30 (D-48); the Excel proposes 24. A patient intubated after midnight has no opportunity for a trial before 24 hours.
- **Where:** `analysis_files.py`: `window_exposures`, `file2`.
- **Switch:** `analysis_files.landmark_hours: 24`.
- **Columns:** the twelve `*_landmark` and `*_28d` columns, `landmark_hours`, `index_imv_hours`.
- **Test:** `test_analysis_files.py`: `test_confirmation_must_precede_landmark`, `test_the_landmark_holds_in_the_summer_of_a_shifted_year`.

### A14. Changes between on and off the ventilator

- **Before:** no such file.
- **Now:** step 05 writes `imv_states.parquet`: periods on and off the ventilator until day 28 or discharge, each with the event that ends it. It holds patient rows, so it stays at the site.
- **Why:** for the multistate sensitivity analysis ([outcomes.md](outcomes.md)).
- **Where:** `analysis_files.py`: `outcomes`, second result.
- **Switch:** not needed. No primary analysis reads it.
- **Columns:** none in File 1 or File 2.
- **Test:** `test_analysis_files.py`: `test_recurrent_states_and_late_competitor`.

### A15. Vasopressor on the day before

- **Before:** File 1 had only the median NEE. It is 0 when a vasopressor ran for less than half of the charted rows.
- **Now:** `vaso_prior` is 1 when a vasopressor ran at any charted row of the day before, also at an unknown dose. `NEE_unknown_prior` marks the unknown dose. The rows added for a lapse are left out of all prior-day values. The benzodiazepines have their own list, `medications.benzodiazepines`.
- **Why:** D-55, point 2.
- **Where:** `trials.py`: `prior_day`. `analysis_files.py`: `file1`, `first_hours`.
- **Switch:** none. `NEE_prior` is still there.
- **Columns:** `vaso_prior`, `NEE_unknown_prior`, `vaso_mean`, `NEE_unknown_mean`, `vaso_24h`.
- **Test:** `test_sat.py`: `test_a_short_vasopressor_course_counts`. `test_analysis_files.py`: `test_day_flags_beyond_the_excel`, `test_first_hours_window`.

### A16. The day of extubation, also when the patient died

- **Before:** only `extubated`, which is 0 when the patient died on the same date.
- **Now:** `extubation_day` is 1 in that case too. `extubated` keeps the definition of the Excel (row 1.18).
- **Why:** R decides by the hours after the extubation whether it counts, not by the calendar day (D-55, point 1). Since part C the window is 48 hours and step 05 decides (C5).
- **Where:** `trials.py`: `day_outcome`. `analysis_files.py`: `file1`.
- **Switch:** use `extubated`.
- **Columns:** `extubation_day`.
- **Test:** `test_sat.py`: `test_death_outranks_extubation_on_the_same_day`. `test_analysis_files.py`: `test_day_flags_beyond_the_excel`.

### A17. Flowsheet: screen done and number of deliveries

- **Before:** File 1 had the last text of the day, which hides earlier entries.
- **Now:** it also says whether a screen was done, and at how many different times a delivery was charted. The labels `flowsheet_SAT` and `flowsheet_SBT` did not change here (V8 changes them).
- **Why:** sensitivity analyses of the flowsheet comparison (D-55, point 3).
- **Where:** `trials.py`: `flowsheet_days`.
- **Switch:** not needed.
- **Columns:** `sat_screen_done`, `sbt_screen_done`, `sat_delivery_count`, `sbt_delivery_count`.
- **Test:** `test_sat.py`: `test_flowsheet_entries_of_one_day_are_not_reduced_to_the_last`.

### A18. Spelling of categories

- **Before:** the diagnosis format had to be written exactly `ICD10CM`. Other spellings gave no Charlson score and no message.
- **Now:** mode name, discharge category and diagnosis format are put in lower case and trimmed before they are compared. **If a site has diagnosis rows but none in the ICD-10-CM format, step 01 stops with an error that lists the formats it found.** A site with ICD-9 only cannot run step 01.
- **Why:** bug. Rows were lost silently.
- **Where:** `elements.py`: `canonical_value`, `STANDARD_COLUMNS`. `comorbidity.py`: `calculate_cci` (new).
- **Switch:** none. Add more spellings in `vocabulary`.
- **Columns:** `CCI`, and `discharge_category`, which is now lower case text. Sex and race keep the spelling of the site.
- **Test:** `test_comorbidity.py`: `test_calculate_cci_normalizes_diagnosis_format_before_scoring`, `test_calculate_cci_fails_when_diagnoses_exist_but_format_is_unsupported`. `test_elements.py`: `test_standardize_canonicalizes_category_format_and_mode_name`, `test_standardize_preserves_demographic_display_categories`.

### A19. Local time on shifted dates, and elapsed time

- **Before:** polars has no daylight saving time from the year 2100 on. On shifted dates the summer night ran from 23:00 to 06:00.
- **Now:**
  - Dates from 2037 on use Python's `zoneinfo` rules. Earlier dates take the same path as before.
  - Step 01 stops when a time in 2037 or later has no time zone.
  - Step 01 also stores exact times, so outcomes are real elapsed hours across a clock change.
- **Why:** bug (D-50). One limit stays: on the two nights a year when the clock changes, eligibility reads the local clock (D-51).
- **Where:** `localtime.py` (new). `elements.py`: `_refuse_shifted_times_without_a_zone`, `site_wall_clock`. `cohort.py`: `icu_days`, `night_rows`. `01_cohort.py`: the `*_instant` columns.
- **Switch:** none.
- **Columns:** at a site with shifted dates, almost all. Elsewhere only outcomes that span a clock change.
- **Test:** `test_localtime.py`. `test_cohort.py`: `test_a_summer_night_is_the_same_on_shifted_dates`.

### A20. SOFA in batches, in its own step

**Two commits.** The batches are in part A (`2e8538f`): SOFA was then still calculated inside steps 03 and 05. Step 02b, `read_sofa` and `discard` came on 2026-12-31 in commit `687acbc`, which is in pull request 9 and not merged.

- **Before:** clifpy got all patients at once, inside steps 03 and 05, with the large tables of those steps still in memory. It could run out of memory.
- **Now:** step 02b calculates SOFA, about 10,000 hospitalizations at a time, in batches of nearly equal size. It prints a line after each batch. Steps 03 and 05 read its two files. Step 01 removes the files of an earlier run, and steps 03 and 05 stop when a day or a patient has no score. The score is the same.
- **Why:** memory at large sites (D-56). The batches and the step come from the branch `JHU_Hot_Fix`, which was made for the run at JHU.
- **Where:** `02b_sofa.py` (new). `sofa.py`: `worst_sofa`, `read_sofa`, `discard`.
- **Switch:** a very large `sofa_batch_size` in `clif_config.json`.
- **Columns:** none.
- **Limit:** clifpy cannot score a batch in which no patient has an SpO2. Step 02b then says so.
- **Test:** `test_sofa.py`: `test_batches_are_even_and_give_the_result_of_one_run`, `test_sofa_of_another_cohort_is_refused`, `test_a_batch_without_oxygen_saturation_says_what_to_do`.

### A21. How long doses go without a newer entry

- **Before:** no such table.
- **Now:** step 02 writes `dose_entry_gaps_<site>.csv`: per drug group, the number of gaps, the median gap, its 95th and 99th percentile, the share of gaps over 6, 12 and 24 hours, and the number of running doses that were the last entry of their drug (`n_without_next`).
- **Why:** each site can check whether 12 hours suits its charting (DEV-18).
- **Where:** `wide.py`: `entry_gaps`.
- **Switch:** not needed.
- **Columns:** none.
- **Test:** `test_wide.py`: `test_entry_gaps_show_how_many_running_doses_would_lapse`.

### A22. The settings check

- **Before:** `analysis_files.vfd_days` could be changed.
- **Now:** every step stops at the start unless it is 28 and `minimum_free_hours` is 48. R expects these two numbers.
- **Why:** so that Python and R cannot drift apart.
- **Where:** `params.py`: `validate`.
- **Switch:** none. To change the numbers, change Python and R together.
- **Columns:** none.
- **Test:** `test_analysis_files.py`: `test_window_contract_cannot_silently_drift`.

`pyproject.toml` did not change in part A.

## 7. Part B: rules of 2026-12-23 and PI decisions of 2026-12-31

Sources: the rules document, team meetings, and the Excel. The table in section 1 gives the log entry of each change. "Before" is commit `2e8538f`.

**Where the code is.** R1 to P2 and the small changes at the end are merged: pull request 7, commit `4959b92`. P3 to P8 were written later on 2026-12-31. They are in pull request 9, which is open: P3 and P4 in commit `687acbc`, P5 in `0f97b73`, and P6 to P8 in `f63c8ce`.

**None of this has run on site data yet**, only on made-up and synthetic patients.

**Check against CLIF Compass.** Compass has its own code for the SAT and SBT rules. The Compass project reports that the two agree on 6,300 synthetic timelines and on every day of a synthetic run of this pipeline (its `docs/audit/abt-rise.md` describes the comparison). That shows that the code follows the rules, not that the rules find real trials. The comparison was made with the rules of part B. Part C changed the main rules after it (C1 to C3, C9), so it does not cover them.

Part C renamed or replaced some functions, settings and tests of part B. The entries give the name of today.

### R1. Dexmedetomidine must stop, and "may run" is a sensitivity

**Reversed on 2027-01-01 by C9:** dexmedetomidine may keep running, and "must stop" is the sensitivity. C9 also renamed the setting, the columns and the tests of this entry.

- **Before and now:** the rule of A1. All five sedatives must be off for an SAT, and dexmedetomidine alone makes a day eligible.
- **New:** a sensitivity with the rule of the rules document: dexmedetomidine may keep running, and it does not make a day eligible on its own.
- **Why:** PI decision of 2026-12-30, confirmed on 2026-12-31 (DEV-17). In the ABC and PILOT trials an SAT meant stopping all sedatives and the analgesics used for sedation (Alkhateeb 2023). The large dexmedetomidine trials also used daily sedation stops (Jakob 2012). Some newer protocols let it run, but only as a helper (Boncyk 2024). The rules document of 2026-12-23 says the opposite, and C9 now follows it.
- **Where:** `medications.sedatives` in the YAML. `sat.py`: `sensitivities` runs the same functions with another list of the drugs that may keep running. That list is `sat.may_keep_running` since C9.
- **Switch:** none needed. Both versions are in File 1.
- **Columns:** since C9 the two versions have changed places. The columns without a suffix hold "may keep running". `SAT_eligible_dex_off`, `SAT_elig_unknown_dex_off` and `SAT_delivered_dex_off` hold "must stop". The three `*_dex_ok` columns of part B are gone.
- **Test:** `test_sat.py`: `test_every_other_sedative_must_stop`, `test_dexmedetomidine_may_keep_running_during_an_sat`, `test_dexmedetomidine_must_stop_in_the_sensitivity`.

### R2. The 12-hour carry stays

- **Before and now:** the same as A2. A lapse is never a stop.
- **Why:** the rules document proposes 6 hours until one site has answered. The PI kept 12 hours on 2026-12-30 and 2026-12-31 (DEV-18). A cohort of four children's hospitals used limits of 12, 24, 24 and 72 hours, by the charting of each center (Smith 2026). No study was found that compares 6 with 12 hours. Since 2027-01-01 the 12 hours are final, and 6 hours is a sensitivity (C12).
- **Where:** `medications.carry_hours`.
- **Switch:** not needed since C12: the sensitivity `carry_6h` shows the effect of 6 hours, and `medications.carry_hours` must stay above 6.
- **Columns:** none.
- **Test:** `test_wide.py`: `test_the_limit_covers_charting_once_per_shift`.

### R3. One hour of full support makes the night eligible

- **Before:** any length of full support in the night, before the hours were complete, was enough (DEV-13).
- **Now:** at least 60 unbroken minutes between 22:00 and that moment. The patient must also not be on low support already. A switch exactly at that moment is a delivery, not a reason to leave the day out.
- **Why:** rules document and team meeting of 2026-12-23. A patient already on low support has started the trial before.
- **Where:** `sbt.py`: `started_from_full_support` (new), used in `eligibility`.
- **Switch:** `sbt.eligibility_full_support_minutes: 1` and `sbt.exclude_already_low_support: false`. Use 1, not 0: with 0, full support that only begins at that moment also counts.
- **Columns:** `SBT_eligible` and all SBT delivery columns. New reason `already_low_support`.
- **Note:** the 60 minutes right before the switch (A6) stay in the code beside this rule.
- **Test:** `test_sbt.py`: `test_full_support_is_needed_for_an_hour_before_the_mark`, `test_a_patient_already_on_low_support_at_the_mark_is_not_eligible`.

### R4. A blank pressure support in PS/CPAP mode is CPAP

- **Before:** a blank pressure support was unknown. It was neither low nor full support, and it was skipped before a switch (DEV-10).
- **Now:** with a PEEP of 8 or less it is read as pressure support 0, which is low support. The blank stays unknown when the PEEP is above 8, or when a pressure support above 8 is charted next in the same stretch of that mode. An unknown row is skipped before a switch, as before (DEV-10). It is never full support.
- **Why:** rules document. It overrides the Excel, which says that it does not qualify.
- **Where:** `sbt.py`: `read_blank_support` (new), called in `eligibility` and `delivery`.
- **Switch:** `sbt.blank_ps_is_cpap: false`.
- **Columns:** all SBT columns. A trial can now start earlier, at the first blank row.
- **Test:** `test_sbt.py`: `test_blank_pressure_support_is_cpap_unless_a_high_one_is_charted_next`, `test_blank_pressure_support_at_a_high_peep_is_skipped_too`. The old rule is tested with the setting off: `test_blank_pressure_support_rows_are_skipped`.

### R5. SBT initiation, and 30 minutes

- **Before:** 2 minutes was called the primary SBT, 5 minutes the sensitivity.
- **Now:** 2 minutes stays the primary rule and is called "SBT initiation". 30 minutes is reported beside it. 5 minutes stays the sensitivity of the Excel. Since C14 a table counts the started trials by how they went on.
- **Why:** rules document.
- **Where:** `sbt.py`: `DELIVERY`, `TITLES`. `analysis_files.py`: `PLAN` and `SENSITIVITY`, two lists that replace `DELIVERY`, `ELIGIBLE`, `ROLLING` and `FINAL`.
- **Switch:** not needed. The length is `sbt.delivery_min_long`.
- **Columns:** `SBT_delivered_30min`, `SBT_prop_final_30min`.
- **Test:** `test_sbt.py`: `test_thirty_minutes_is_reported_beside_the_two_minutes`.

### R6. The outcome window runs from 05:00 to 05:00

- **Before:** an extubation or a death belonged to its calendar date. A patient extubated at 03:00 still had a ventilator day on that date, because 22:00 to 03:00 is 5 hours.
- **Now:**
  - The event belongs to the day whose window holds it. An event at 03:00 on Jan 3 belongs to Jan 2.
  - A ventilator day also needs the ventilation to be on at 05:00, so Jan 3 is not one. At 05:00 exactly it still counts.
  - The death is the linked one of A12. Before, it was the recorded time.
- **Why:** rules document. An extubation soon after midnight often had no ventilator day to belong to (DEV-03). King 2026 also gives an extubation in the early morning to the day before.
- **Where:** `trials.py`: `day_outcome`. `cohort.py`: `icu_days`, and `linked_death` (moved out of `outcomes`).
- **In R:** `plan.R` uses this `died_today`. Since part C an extubation that does not count ends the rows on its day like a death (`ended_today`, C5).
- **Switch:** `night_window.outcome_until_night_end: false`. The linked death stays.
- **Columns:** number of rows of File 1, `vent_day`, `extubated`, `extubation_day`, new `died_today`, `n_vent_days`, all proportions and means.
- **Test:** `test_sat.py`: `test_a_day_runs_until_the_end_of_the_next_night`, `test_the_day_of_death_is_the_linked_death_of_file_2`. `test_cohort.py`: `test_a_vent_day_is_still_ventilated_at_the_end_of_the_night`, `test_five_ventilated_hours_are_enough_without_rule_6`.

### R7 and R8. VFD-28

Done in part A: see A11. Nothing to review except the hospice rule (R10).

### R9. Six hours in a row

- **Before:** 5 hours for both trials (DEV-09).
- **Now:** 6 hours for both, inside the same night of 22:00 to 05:00. The earliest eligible time is 04:00.
- **Why:** rules document and Excel. The PI confirmed "in a row" as final on 2027-01-01 (C11). C11 also adds a sensitivity with the hours added up.
- **Where:** settings `sat.eligibility_hours` and `sbt.eligibility_hours`. The 5-hour versions are in `sensitivities` of `sat.py` and `sbt.py`.
- **Switch:** set both to 5. `sensitivity.eligibility_hours` must stay 5, because the column names end in `_5h`.
- **Columns:** all SAT and SBT columns, and the four `*_5h` columns of eligibility and delivery in File 1.
- **Note:** a ventilator day still needs only 5 ventilated hours (`night_window.min_imv_hours`). A patient intubated at 23:30 has a ventilator day that can never be eligible.
- **Test:** `test_sat.py` and `test_sbt.py`: `test_exactly_six_hours_is_enough`. `test_sat.py`: `test_five_hours_instead_of_six`. `test_sbt.py`: `test_the_sensitivity_definitions`.

### R10. Hospice counts as a death

- **Before:** a discharge to hospice was a live discharge.
- **Now:** within 28 days of intubation it counts as a death on the discharge date. The mortality of Analysis 5 is `died_or_hospice`: death in hospital, or discharge to hospice at any time. Analysis 3 stayed with deaths only until part C (C5).
- **Why:** rules document.
- **Where:** `analysis_files.py`: `outcomes`, `deaths_only` (new). `cohort.py`: `death_columns`, which sets the death flags.
- **Switch:** `death.hospice_counts_as_death: false`. It does not change `died_or_hospice`.
- **Columns:** new `died_or_hospice` and the four `*_deaths_only`. All 28-day columns change, also `VFD_28` and `death_28d`, except the times to an event below.
- **Comparison with CLIF Compass:** Compass has the same hospice rule. Compare `VFD_28` with its `vfd28`, and `VFD_28_deaths_only` with its `vfd28_hospice_free`.
- **Not changed:** `liberation_event`, `liberation_time`, `days_to_death_linked` and `imv_states.parquet` count deaths only. A discharge to hospice is a live discharge there. The outcome panel of the cohort flow diagram shows hospice on its own line.
- **Test:** `test_analysis_files.py`: `test_a_discharge_to_hospice_within_28_days_counts_as_a_death`, `test_a_death_or_a_hospice_after_day_28_leaves_the_patient_alive_at_28_days`. `test_cohort.py`: `test_died_or_discharged_to_hospice`.

### R11. A value never charted is unknown

- **Before:** FiO2, PEEP or SpO2 that was not charted passed the check, as the Excel says.
- **Now:** the check is unknown, and the day is left out of the eligible days. "Never charted" means: no value at that time, also not one carried forward. A value outside its limit still fails, whatever the others are.
- **Two possible times:** a value that is first charted during the night can move the time at which the 6 hours are complete. Suppose SpO2 is first charted at 23:00. The hours are known to be complete at 05:00, but if SpO2 was good before 23:00 they were complete at 04:00. A trial that runs from 04:30 past 05:00 is then under way too early, or it is delivered. The day is unknown. So the two checks of R3 (an hour of full support, not on low support already) run at both times. Before the review they ran at one time only, and such a day counted as a certain failure. Times between the two are not tried.
- **Why:** rules document. It overrides the Excel.
- **Where:** `sbt.py`: `respiratory_stable`, `eligibility`, `started_from_full_support`.
- **Switch:** `sbt.missing_values_pass: true`.
- **Columns:** `SBT_eligible`, new `SBT_elig_unknown`, and the two `*_missing_ok` columns with the old rule. `SBT_elig_unknown` also covers the unknown vasopressor dose (A5). R leaves these days out of the daily models of Analysis 3. The sensitivities with 5 hours and `missing_ok` leave out their own unknown days.
- **Test:** `test_sbt.py`: `test_a_value_never_charted_passes_only_in_the_sensitivity`, `test_a_day_is_unknown_when_only_the_missing_value_decides_that_the_trial_began_too_early`, `test_the_sensitivity_definitions`. `test_analysis_files.py`: `test_a_day_with_unknown_sbt_eligibility_is_not_eligible_and_is_marked`.

### R12. Names

Labels only, no value changes. In Python (`reports.py`: `TABLE1`, `table1`) the length of stay is now "Index ICU admission LOS, days", and the row with the hospital length of stay is gone. In R (`ABTRISE_01_setup_c.R`) the ventilation count says whether it covers the index ICU stay or the whole hospitalization.

### R13. Extubated outside the ICU: not in the cohort

- **Before:** intubation and outcome could be anywhere (DEV-11).
- **Now:** a patient extubated outside the ICU is left out. A patient who died, got a tracheostomy or was still ventilated elsewhere stays in.
- **Why:** PI, meeting of 2026-12-23.
- **Where:** `cohort.py`: `follow_ventilation`.
- **Switch:** `cohort.extubation_in_icu: false`.
- **Columns:** fewer rows in both files. The cohort flow diagram gets the line "Extubated outside the ICU".
- **Test:** `test_cohort.py`: `test_an_extubation_must_be_in_the_icu`.

### R14. Start of the search for a trial

- **Before and now:** from the eligible time on. With R9 this is 04:00 at the earliest. In the sensitivity with 5 hours it is 03:00.
- **Why:** the Excel (D-30), and PI decision of 2026-12-31 to keep it. 05:00 was named as an alternative.
- **Where:** `in_search` in `sat.py` (new, taken out of `interruptions`), `delivery` in `sbt.py`.
- **Switch:** none.
- **Columns:** none.
- **Test:** `test_sat.py`: `test_stop_at_the_moment_of_eligibility_counts`. `test_sbt.py`: `test_switch_at_the_moment_of_eligibility_counts`.

### V2. Devices that are skipped

- **Before:** a device "Other" for 30 minutes ended the ventilation as an extubation. Every trach collar counted as a tracheostomy.
- **Now:** "Other" is skipped, and the device before goes on. A trach collar is skipped too when no tracheostomy was charted up to then. A site that never charts the tracheostomy flag keeps every trach collar.
- **Why:** some sites chart T-piece trials as a trach collar (DEV-24).
- **Where:** `cohort.py`: `known_devices` (new), called in `01_cohort.py` before the waterfall of clifpy.
- **Switch:** `imv.skipped_devices: []` and `imv.trach_collar_needs_flag: false`.
- **Columns:** extubation times, ventilator days, VFD-28, episode counts, cohort size.
- **Limit:** the exclusion "trach collar in the first 24 hours" still sees every trach collar, as the Excel says (section 9, point 6).
- **Test:** `test_cohort.py`: `test_a_device_that_says_nothing_is_skipped`, `test_a_trach_collar_counts_from_the_first_flag_and_at_a_site_without_the_flag`.

### V5. NEE of the day before

- **Before:** median only.
- **Now:** also mean and maximum.
- **Why:** the median is 0 when a vasopressor ran for less than half of the charted rows.
- **Where:** `trials.py`: `prior_day`. `analysis_files.py`: `PRIOR`.
- **Switch:** not needed.
- **Columns:** `NEE_prior_mean`, `NEE_prior_max`.
- **Test:** `test_sat.py`: `test_a_short_vasopressor_course_counts`.

### V6. Limits for ventilator settings and vital signs

- **Before:** impossible values were kept (D-09). The switch `cleaning.clifpy_outlier_ranges` was all or nothing, and off.
- **Now:** the clifpy limits are used for ventilator settings and vital signs, before any rule. An impossible value becomes blank, and the value before it is carried on.
- **Why:** an impossible FiO2 should not decide eligibility. Rules document. The Excel does not ask for it (D-09). Laboratory values and doses are kept.
- **Where:** `01_cohort.py`, before each call of `clifpy.apply_outlier_handling`.
- **Switch:** `cleaning.clifpy_outlier_tables: []`. Names of other tables can be added. The old setting is gone.
- **Columns:** `SBT_eligible`, `FiO2_prior`, `PEEP_prior`, `FiO2_24h`, `PEEP_24h`, and the doses that use a weight.
- **Test:** `test_cohort.py`: `test_impossible_values_become_blank_and_the_limits_themselves_stay`.

### V7. Names of the ICD-10 format

- **Before:** only `ICD10CM`, in any case, was accepted (A18). "ICD-10-CM" or "icd10" alone stopped step 01.
- **Now:** these names are mapped to the same format. Names of ICD-9 are mapped too, but ICD-9 codes still give no Charlson score, and a site with ICD-9 only still stops in step 01.
- **Why:** bug.
- **Where:** `vocabulary.diagnosis_code_format`, read by `_standard` in `elements.py`.
- **Switch:** remove the names from the vocabulary.
- **Columns:** `CCI`.
- **Test:** `test_comorbidity.py`: `test_every_spelling_of_icd_10_is_read`.

### V8. "No" in a delivery pass/fail field

- **Before:** any text in the pass/fail field counted as a delivery.
- **Now:** a text whose first word is "no" or "not" means not delivered. "Fail" still means delivered and failed.
- **Why:** "No" is not a result. Rules document (DEV-26).
- **Where:** `trials.py`: `flowsheet_days`. It now takes the settings as an argument.
- **Switch:** `assessments.not_delivered_words: []`.
- **Columns:** `flowsheet_SAT`, `flowsheet_SBT`, `sat_delivery_count`, `sbt_delivery_count`. The older `*_delivery_pass_fail_count` still counts every entry, also a "No".
- **Test:** `test_sat.py`: `test_flowsheet_label`.

### V11. The column `no_6h_window`

- **Before:** the opposite of eligible, whatever the reason. It was also true on days that are not ventilator days.
- **Now:** true when the conditions never held long enough in a row. Empty on days that are not ventilator days. An SBT day that fails only for lack of full support has false here.
- **Why:** the name and the values did not agree.
- **Where:** `eligibility` in `sat.py` and `sbt.py`.
- **Switch:** none.
- **Columns:** `no_6h_window` in the two day files.
- **Test:** `test_sat.py`: `test_days_that_are_not_ventilator_days_are_never_eligible`. `test_sbt.py`: `test_a_patient_already_on_low_support_at_the_mark_is_not_eligible`.

### S. Sensitivity versions of the SAT

- **Before:** none.
- **Now:** two more definitions. One uses only eligible days with a sedative in the night. The other also counts a patient who was extubated within 30 minutes after all drugs stopped.
- **Why:** a day on opioids only has no sedative to stop. A patient extubated soon after the stop fails the 30-minute rule, although the trial went well.
- **Where:** `sat.py`: `sensitivities`, `extubated_after_stop`. To make these possible, `interruptions` was split into `drugs_off`, `end_of_search`, `in_search` and `stops_of_the_day`. The rule of A3 did not change.
- **Switch:** not needed. The 30 minutes are `sensitivity.extubated_within_min`.
- **Columns:** `SAT_eligible_sedative`, `SAT_delivered_modified_sedative`, `SAT_delivered_or_extubated`, and their proportions in File 2.
- **Test:** `test_sat.py`: `test_the_modified_sat_on_days_with_a_sedative`, `test_extubated_soon_after_the_stop`. `test_analysis_files.py`: `test_each_sensitivity_definition_has_its_own_days`.

### P1. A paralytic without a charted stop makes the day unknown

- **Before:** 12 hours after its last entry a paralytic counted as off. A patient who was still paralysed could count as eligible for an SAT or an SBT.
- **Now:** eligibility is then not known, until the next entry of that drug. The day is left out of the eligible days and gets the reason `unknown`, unless something else fails. A charted stop ends the doubt, and one that is charted late counts from that time.
- **Why:** PI decision of 2026-12-31 (DEV-27), after a review by Codex. It is the logic of A5 and R11.
- **Look at this first at a new site:** where no stop is charted for a paralytic, all later days of that patient are unknown. The flow diagrams count them.
- **Where:** `sat.py`: `no_paralytic` (new), used in `eligible_state` of `sat.py` and `sbt.py`. `sat.py`: `eligibility` now uses `night_eligibility`, like the SBT. The shared file `trial_contract.py` did not change.
- **Switch:** none.
- **Columns:** new `SAT_elig_unknown`, `SAT_elig_unknown_5h` and `SAT_elig_unknown_sedative`, and the same mark for the dexmedetomidine sensitivity, which is `SAT_elig_unknown_dex_off` since C9. `SAT_elig_unknown_sedative` is 0 on a night without a sedative: that day cannot count in this sensitivity, whatever the paralytic did. `SBT_elig_unknown`, `SBT_elig_unknown_5h` and `SBT_elig_unknown_missing_ok` now cover the paralytic too. New `is_indeterminate` in the SAT day file. R leaves a day out of the daily models of Analysis 3 when either trial is unknown.
- **Test:** `test_wide.py`: `test_a_paralytic_without_a_charted_stop_is_not_known_after_twelve_hours`. `test_sat.py` and `test_sbt.py`: `test_a_paralytic_whose_entries_ended_makes_the_day_unknown`. `test_sat.py`: `test_a_day_without_a_sedative_is_known_not_to_count_in_the_sedative_sensitivity`.

### P2. Three groups for waking up

- **Before:** `awakening_4h` was 1 for a RASS of 0 or higher within 4 hours after the interruption, also when it was charted after the extubation.
- **Now:** `awakening_group` is `awake` (on the ventilator), `extubated first` (before waking up was charted) or `not awake`. `awakening_4h` is 1 for `awake` only.
- **Why:** PI decision of 2026-12-31 (DEV-28). A RASS after the extubation cannot show that the patient woke up before it, and "not awake" would be wrong for a patient who did well. Descriptive tables only.
- **Where:** `sat.py`: `awakening`.
- **Switch:** none.
- **Columns:** new `awakening_group`, and the values of `awakening_4h`.
- **Test:** `test_sat.py`: `test_three_groups_four_hours_after_the_stop`.

### P3. A 24-hour limit for a paralytic, as a sensitivity

- **Before:** the main rule (P1) only. Eligibility stays unknown until the next entry of the drug, however long that takes.
- **Now:** the main rule is the same. The new sensitivity `paralytic_24h` counts the drug as off 24 hours after its last entry, for SAT and SBT. Between 12 and 24 hours eligibility is unknown there too.
- **Why:** PI decision of 2026-12-31 (D-63). No study gives a limit. At a site that charts no stops for paralytics the main rule leaves out many days, and this shows whether they matter.
- **Where:** `sat.py`: `paralytics_off_after` writes the dose 0 from that time on, and `sensitivities` of `sat.py` and `sbt.py` run the same functions on that table. The 24 hours end at their exact time, also between two charted rows.
- **Switch:** `sensitivity.paralytic_off_hours` must stay 24, because the column names end in `_paralytic_24h`.
- **Columns:** in File 1 `SAT_eligible_paralytic_24h`, `SAT_elig_unknown_paralytic_24h`, `SAT_delivered_primary_paralytic_24h`, `SBT_eligible_paralytic_24h`, `SBT_elig_unknown_paralytic_24h` and `SBT_delivered_2min_paralytic_24h`. In File 2 `SAT_prop_final_primary_paralytic_24h` and `SBT_prop_final_2min_paralytic_24h`.
- **Test:** `test_sat.py` and `test_sbt.py`: `test_a_paralytic_counts_as_off_24_hours_after_its_last_entry_in_the_sensitivity`. `test_sat.py`: `test_a_paralytic_that_is_given_again_runs_again_in_the_sensitivity`.

### P4. Rows without a time, and times in nanoseconds

- **Before:** step 01 stopped with "invalid or out-of-range datetime" when some charted rows have no time. We found this on synthetic data. Two earlier fixes were lost in the rework: `b8b65f6` left out these rows in step 05, and `a213a1c` on the branch `JHU_Hot_Fix` read a death time in nanoseconds.
- **Now:** step 01 leaves out a row without its time in `adt`, `respiratory_support`, `vitals`, `labs`, `medication_admin_continuous` and `patient_assessments`. The audit counts the rows first. Every time is read in microseconds, whatever unit the site stores.
- **Why:** a row without a time cannot be placed in the stay (D-64).
- **Where:** `elements.py`: `ROW_TIME`, `usable`, `standardize`. `sofa.py`: `source_rows`.
- **Switch:** none.
- **Columns:** none. A full run on synthetic data with all times in nanoseconds and with added rows without a time gives the same files as the run without them.
- **Test:** `test_elements.py`: `test_a_row_without_its_time_is_left_out_and_counted`, `test_times_in_nanoseconds_become_microseconds`.

### P5. SOFA with any spelling

- **Before:** clifpy read the categories for SOFA as the site spells them, and it looks for exact names. With `imv` instead of `IMV`, the higher points for the lungs were lost without a message. A site without an optional ventilator column, such as `lpm_set`, could not run.
- **Now:** the source rows for SOFA get the names that clifpy looks for, and every column that it asks for.
- **Why:** bug (D-65). CLIF 3.0 uses lower case.
- **Where:** `sofa.py`: `source_rows`, used in `01_cohort.py`.
- **Switch:** none.
- **Columns:** `sofa_prior`, `SOFA_prior`, `SOFA_mean` and `SOFA_24h`, at a site with other names than those of CLIF 2.1. Elsewhere none.
- **Test:** `test_sofa.py`: `test_the_score_does_not_depend_on_how_a_site_writes_its_data`, with clifpy itself.

### P6. Discharge categories of CLIF 3.0

- **Before:** the 28-day outcomes knew the discharge categories of CLIF 2.1 only. At a site with CLIF 3.0 a patient sent to a nursing facility (`snf`), a long-term hospital (`ltach`), rehabilitation (`acute_ip_rehab`) and some other places had no 28-day outcome, without a message.
- **Now:** the names of CLIF 3.0 are read as those of 2.1. Step 05 prints every discharge category that still gives no outcome, and for how many hospitalizations. Two more names are mapped (`blow_by`, `l_and_d`), and Table 1 writes a race the same way at every site.
- **Why:** bug (D-66).
- **Where:** `vocabulary` in the YAML. `analysis_files.py`: `without_an_outcome`. `reports.py`: `level_name`.
- **Switch:** none.
- **Columns:** `death_28d`, `VFD_28` and the columns built on them, at a site with CLIF 3.0. Elsewhere none.
- **Test:** `test_elements.py`: `test_every_name_of_clif_3_0_reads_as_its_name_in_2_1`. `test_analysis_files.py`: `test_every_known_discharge_closes_the_stay`, `test_a_discharge_category_that_is_not_known_is_reported`. They use the lists in clifpy. `test_reports.py`: `test_a_level_has_one_name_at_every_site`.

### P7. A PEEP limit of 5, as a sensitivity

**Replaced on 2027-01-01 by C4**, which splits it in two. The one sensitivity of this entry, its columns and its test are gone.

- **Before:** a PEEP limit of 8 only.
- **Now:** the main rule is the same. One sensitivity had a limit of 5 for the 6 hours of the night, for the trial and for CPAP at once. C4 made two of it: `night_peep5` and `trial_peep5`.
- **Why:** team meeting of 2026-11-18 (D-67). Sites differ in the PEEP they use by default, so the rate of eligible days can change much at some of them.
- **Where:** `sbt.py`: `sensitivities`, which runs the same functions with the limits changed.
- **Switch:** `sensitivity.peep_max` must stay 5, because the column names end in `_peep5`.
- **Columns:** those of C4.
- **Test:** `test_sbt.py`: `test_a_peep_limit_of_5_for_the_night_or_for_the_trial`, `test_a_peep_never_charted_is_unknown_with_the_limit_of_5_too`.

### P8. Counts of events before eligibility

- **Before:** no output showed them.
- **Now:** `before_eligibility_<site>.csv` counts, for SAT and SBT: patients ever eligible, patients never eligible by how their ventilation ended, and patients with a trial charted in the flowsheet before they were first eligible. At a site without such charting the last counts are empty.
- **Why:** team meeting of 2026-11-11 (D-68). The numbers describe a limitation. Nobody is excluded.
- **Where:** `reports.py`: `before_eligibility`. `trials.py`: `flowsheet_days` adds the first charted time. Step 05 writes the file.
- **Switch:** none.
- **Columns:** none in File 1 or File 2. The day files gain `sat_first_delivery_time` and `sbt_first_delivery_time`.
- **Test:** `test_reports.py`: `test_events_before_the_first_eligible_time`.

### Small changes outside the work list

- `awakening` in `sat.py` adds `RASS_charted`. Without any RASS charted until the end of the first ventilation, "not awake" only means that nobody wrote it down. R summarizes awakening only for patients with a charted RASS (D-61).
- `versions.py` (new): steps 01 to 05 write the version of the definitions into `cohort`, `wide_dataset`, the two SOFA files, the two day files, File 1 and File 2. Each step, and R, refuses a file of another version. Before, a step that was not run again could mix two sets of rules. Test: `test_versions.py`.
- `without_nan` in `elements.py` reads a value that is not a number (NaN) as missing, also in the source files for SOFA. In polars a NaN is larger than any number, so it read as a running dose or an awake patient. Test: `test_elements.py`: `test_a_value_that_is_not_a_number_is_no_value`.
- Table 1 of steps 03 and 04 has a column for the days with unknown eligibility. They were among the ineligible days.
- `with_missing_columns` in `elements.py` adds columns that a site does not have, now also to the source rows of SOFA. Robustness.
- `validate` in `params.py` refuses a drug that may keep running during an SAT and is not a sedative (the list is `sat.may_keep_running` since C9), other values of `sensitivity.eligibility_hours` and unknown table names in `cleaning.clifpy_outlier_tables`. Robustness. Test: `test_analysis_files.py`: `test_only_a_sedative_may_keep_running_in_the_sensitivity`.
- `charting_matrix` in `cohort_tables.py` lists a charted flowsheet value only when at least 10 hospitalizations have it (`assessments.list_value_from_hospitalizations`). The others are added up. This table is shared, and a text typed for one patient could identify that patient (D-58). Test: `test_cohort.py`: `test_a_flowsheet_value_of_a_few_patients_is_not_listed`.
- `pyproject.toml`: only the description changed in part B. `run_all.sh` and `run_all.ps1`: only the instructions for R changed in part B. Later both scripts got step 02b (A20), and `pyproject.toml` got `tzdata` (section 8).

Two errors of commit `2e8538f` with a recorded death time are corrected in part B:

- `trials.day_outcome`: a wrong death record on the date of extubation set `extubated` to 0 (R6).
- `cohort.follow_ventilation`: with an expired discharge and a much later death record, a patient who died on the ventilator got the outcome "end not charted". The first ventilation now ends at the same linked death that File 2 uses: the discharge time of an expired patient, whatever was recorded (D-52). So the last ventilator day also holds the death. Nothing charted after it counts: ventilator settings make no ventilator day, and a tube charted out is no extubation (`first_episode`). Cases in `test_cohort.py` cover it.

## 8. Part C: PI decisions of 2027-01-01

The PI made these decisions on 2027-01-01, before anyone had seen a result of Analysis 3. The log has the reasons and the rules they replace (D-69 to D-89). C1 to C3 change the main SBT rule, C9 the main SAT rule, C10 the weight behind a vasopressor dose and C5 the outcome of Analysis 3, so every file must be made again. C12 to C15 change no main rule. D-86 is not coded. D-88 and D-89 change no Python code.

**Where the code is.** Pull request 9, which is open: the commits from `3492c4c` to `1641fab`. Every name below was checked against the code of `1641fab`. C12 to C15 came after that commit.

**The switches of part C.** All are in `config/abtrise_params.yaml`. "Stops" means that `validate` in `params.py` refuses the value at the start of every step.

| Entry | Setting | Value | The other value |
|---|---|---|---|
| C1 | `sbt.controlled_modes` | six modes, with `volume support` and `aprv` | Without these two: the list of part B. The PEEP part of C1 has no switch |
| C2 | `sbt.t_piece_modes` | `[blow by]` | `[]`: Blow by is not read as a T-piece |
| C3 | `sbt.modes_without_peep` | `[aprv]` | `[]`: the PEEP column is read in APRV too |
| C3 | `sbt.unreadable_modes` | `[other]` | `[]`: in the mode Other the PEEP is read as charted, and the row is neither full nor low support |
| C4 | `sensitivity.peep_max` | 5 | Stops: the column names end in `_peep5` |
| C5 | `first_extubation.hospice_counts` | true | false: the rule of the check `hospice_never` becomes the main rule |
| C5 | `first_extubation.transfer_competes` | true | false: the rule of the check `transfers_censored` becomes the main rule |
| C5 | `first_extubation.transfer_category` | `acute care hospital` | Another discharge category counts as the transfer with the tube in place |
| C5 | `first_extubation.cancel_hours`, `first_extubation.cancel_hours_long`, `first_extubation.follow_up_days` | 48, 168, 28 | Stops: the column names and the R scripts need these numbers |
| C6 | `first_extubation.before_extubation_hours` | 24 | Another window for the three groups of the reintubation table |
| C6 | `first_extubation.reintubation_hours` | `[48, 168]` | Stops: the column names end in `_48h` and `_7d` |
| C9 | `sat.may_keep_running` | `[dexmedetomidine]` | `[]`: every sedative must stop, the rule of part B |
| C10 | `medications.impute_missing_weight` | true | false: no stand-in weight. The dose is not converted, and the SBT screen of that day is not known |
| C10 | `medications.weight_fallbacks` | four steps | The first three alone give the order of part B, without its limit of 365 days |
| C11 | `sat.eligibility_in_a_row`, `sbt.eligibility_in_a_row` | true | Stops on false: the sensitivity `added_up` is that rule |
| C12 | `sensitivity.carry_hours` | 6 | Stops: the column names end in `_carry_6h`. `medications.carry_hours` must be longer |
| C13 | `sensitivity.nee_max` | 0.1 | Stops: the column names end in `_nee_01`. `sbt.nee_max` must be higher |

### C1. Full support: volume support, APRV, and a PEEP above that of a trial

- **Before:** full support was a controlled mode (AC-VC, pressure control, PRVC, SIMV) or pressure support above 8. Pressure support 5 with a PEEP of 10 was neither full nor low support.
- **Now:** the modes volume support and APRV are full support too, and so is the pressure support mode with a PEEP above that of a trial (8, or the CPAP limit), whatever the pressure support. A step from a PEEP of 10 to 5 on pressure support 5 is therefore a trial. AVAPS is not full support. A T-piece and the mode category Other never are.
- **Why:** D-69. None of these are the settings of a trial.
- **Where:** `sbt.py`: `full_support`, `trial_peep_max`.
- **Switch:** take `volume support` and `aprv` out of `sbt.controlled_modes` for the modes of part B. The PEEP part has no switch.
- **Columns:** every SBT column.
- **Note:** CLIF 2.1 has no category for APRV. CLIF Compass also counts AVAPS.
- **Test:** `test_sbt.py`: `test_the_row_before_must_be_full_support`, `test_every_controlled_mode_is_eligible`, `test_limits`.

### C2. The mode category Blow by is a T-piece

- **Before:** a T-piece was read from the device category and from the site's mode name (A8). The mode category Blow by was not read, so a ventilator row in it was neither full nor low support.
- **Now:** on a ventilator device it is a T-piece in every rule: it is a trial, a patient on it when the hours are reached is already on low support, and it is never full support, whatever pressure support is carried forward on the row. Blow by as a device is oxygen off the ventilator and is not read.
- **Why:** D-70. CLIF 2.1 records a T-piece on a ventilator this way.
- **Where:** `sbt.py`: `on_t_piece_mode`, `low_support`, `full_support`.
- **Switch:** `sbt.t_piece_modes: []`.
- **Columns:** every SBT column, at a site that charts T-pieces this way.
- **Test:** `test_sbt.py`: `test_what_counts_as_low_support`, `test_blow_by_on_the_ventilator_is_a_t_piece_in_the_night_too`, `test_blow_by_is_not_read_without_its_setting`.

### C3. APRV never passes the PEEP limit, and the mode Other is not known

- **Before:** the PEEP column was read in every mode. In APRV it can hold the low pressure, often 0, so a patient on heavy support passed the limit. The mode category Other was neither full nor low support, and its PEEP counted as charted.
- **Now:**
  - A row in a mode without a PEEP (`sbt.modes_without_peep`: APRV) never passes the PEEP limit, also in the sensitivity in which a value never charted passes.
  - In a mode that does not say what the ventilator does (`sbt.unreadable_modes`: Other) the support and the PEEP are not known, whatever is charted. FiO2 and SpO2 are still read, and a value that fails settles the day. A day that fails only for such rows is not eligible and not ineligible: `is_indeterminate`, reason `unknown`. This also holds when the hour of full support is there only if Other was full support.
  - A row in Other is never low support and never the full support before a switch.
- **Why:** D-71.
- **Where:** `sbt.py`: `respiratory_stable`, `support_unknown`, `in_mode`, `eligibility`, `started_from_full_support`.
- **Switch:** `sbt.modes_without_peep: []` and `sbt.unreadable_modes: []` give the rule before.
- **Columns:** `SBT_eligible`, `SBT_elig_unknown` and what follows from them. New in the day file: `mode_without_peep` and `unreadable_mode`, true when such a mode ran in the night.
- **Note:** a CLIF 2.1 site charts APRV as Other. Its days with APRV in the night become unknown and leave the daily models. `sbt_rule_counts_<site>.csv` counts them (C6).
- **Test:** `test_sbt.py`: `test_a_day_that_fails_only_for_the_mode_other_is_not_known`, `test_the_mode_other_stays_unknown_when_a_value_never_charted_passes`, `test_the_mode_other_is_unknown_when_full_support_is_needed_all_night`, `test_aprv_is_full_support_and_never_passes_the_peep_limit`.

### C4. Two PEEP sensitivities in place of one

- **Before:** `peep5` (P7) had a limit of 5 for the night, the trial and CPAP at once.
- **Now:**
  - `trial_peep5` (S10): a trial needs a PEEP of at most 5, also on CPAP, or a T-piece. The eligible days are those of the main rule. A day whose only trial ran at a PEEP of 6 to 8 stays eligible, without a trial. A step from a PEEP of 8 to 5 on low pressure support is a trial here, because of C1.
  - `night_peep5` (S11): the night needs a PEEP of at most 5. The trial is that of the main rule.
- **Why:** D-72. A sensitivity should change one thing.
- **Where:** `sbt.py`: `sensitivities`, `stricter_trial`. `analysis_files.py`: `SENSITIVITY`.
- **Switch:** `sensitivity.peep_max` must stay 5, because the column names end in `_peep5`.
- **Columns:** the `*_trial_peep5` and `*_night_peep5` columns of File 1 and File 2. The `*_peep5` columns of P7 are gone.
- **Test:** `test_sbt.py`: `test_a_peep_limit_of_5_for_the_night_or_for_the_trial`, `test_a_step_from_peep_8_to_5_on_low_pressure_support_is_a_trial_with_the_limit_of_5`, `test_a_night_on_low_support_at_peep_8_adds_no_day_to_the_limit_of_5`.

### C5. How the first ventilation ended, for Analysis 3

- **Before:** R built the events of Analysis 3 from the death: an extubation was live unless the patient died within 12 hours after it. A discharge to hospice did not count, and a patient with a tracheostomy or one who left on the ventilator was censored.
- **Now:** step 05 decides the ending of each hospitalization, and File 2 carries it.
  - The outcome is the first extubation within 28 days that is not followed by the linked death, or by a discharge to hospice, within 48 hours.
  - Competing events: death on the ventilator, a discharge to hospice on the ventilator, an extubation that does not count, a tracheostomy, leaving the hospital on the ventilator for anything but an acute hospital or hospice (a tracheostomy that was not charted), and leaving for another acute hospital.
  - Censored: the end of the ventilation was not charted (at the last ventilator record, D-45), and anything after day 28.
  - Empty: the discharge category does not close the stay, and no extubation within 28 days is seen.
  - Every time is exact, in days from the intubation. An extubation that does not count has the time of the extubation. The 48 hours look beyond day 28.
  - Four checks change one thing each (`checks`): `every_extubation`, `7d`, `hospice_never`, `transfers_censored`.
- **Why:** D-73, D-74, D-77.
- **Where:** `first_extubation.py`: `ending`, `event`, `time`, `endings`, `checks`, `file2_columns`. `05_analysis_dataset.py`. `analysis_files.py`: `file2`. A check is the same settings with one value changed (`checks`), as every sensitivity is.
- **Switch:** `first_extubation.hospice_counts: false` and `first_extubation.transfer_competes: false` make the rule of a check the main rule. `first_extubation.transfer_category` names the discharge category of a transfer. `first_extubation.cancel_hours`, `first_extubation.cancel_hours_long` and `first_extubation.follow_up_days` must stay 48 and 168 hours and 28 days, because of the column names and the R scripts: the run stops otherwise.
- **Columns:** new `imv_outcome`, `A3_ending`, `A3_event`, `A3_time`, `A3_extubation_cancelled`, and the last three for each check. No 28-day outcome and no count of deaths changes.
- **Note:** a death recorded long before a live discharge is not used (A12), so it cannot cancel an extubation. A patient sent home without a recorded death is alive.
- **In R:** `plan.R`: `episode_events` gives the columns the names of the models. The third level of `event_fg` is `competing`.
- **Test:** `test_first_extubation.py`: `test_how_the_first_ventilation_ended`, `test_each_check_changes_one_thing`, `test_an_extubation_on_day_27_looks_beyond_day_28`, `test_without_a_discharge_category_that_closes_the_stay_only_an_extubation_is_known`.

### C6. Counts of what each rule does, and a reintubation table

All are counts for the shared folder. No model reads them. Since D-93 small counts are hidden before they leave the site (C16).

| File | Step | What it holds |
|---|---|---|
| `sbt_both_stabilities/sbt_rule_counts_<site>.csv` | 04 | Days and hospitalizations: not eligible for the PEEP limit alone; APRV in the night; unknown with the mode Other in the night; a trial at a PEEP of 6 to 8 only; already on low support at a PEEP of 6 to 8; a trial found only by Blow by |
| `a3_endings_<site>.csv` | 05 | Hospitalizations by ending, for the main rule and for 7 days, with and without an SBT on any day. Every cohort hospitalization is counted, also those without a ventilator day (D-40); `A3_endings.csv` of R script 345 counts only those in the models |
| `a3_death_records_<site>.csv` | 05 | First extubations that count, followed by a live discharge within 7 days and no recorded death; and recorded deaths after a live discharge (0 means the site sees no death outside the hospital) |
| `a3_trials_followed_<site>.csv` | 05 | Trials of the rules, trials found only by Blow by, and flowsheet trials: how many were followed within 48 hours by death or hospice, or by a first extubation that does not count |
| `a3_reintubation_<site>.csv` | 05 | Every first extubation in three groups by the 24 hours before it: an SBT was counted; no new SBT, but already on trial settings when the hours of the night were reached; neither. Reintubated within 48 hours, died or sent to hospice within 48 hours without a reintubation, neither, and reintubated within 7 days |

- **Before:** no such files.
- **Now:** the five files of the table.
- **Why:** D-75.
- **Where:** `sbt.py`: `rule_flags`, `rule_counts`. `first_extubation.py`: `ending_counts`, `discharged_alive`, `trials_followed`, `before_extubation`, `reintubation_table`. Steps 04 and 05 write the files.
- **How the counts of step 04 are made:** each compares the main rule with the same rule after one change.
- **Switch:** none for the files. `first_extubation.before_extubation_hours` (24) sets the hours before the extubation for the three groups. `first_extubation.reintubation_hours` must stay 48 and 168.
- **Columns:** none in File 1 or File 2. The SBT day file has one true / false column for each count of step 04: `rule_peep_alone`, `rule_mode_without_peep`, `rule_unknown_unreadable_mode`, `rule_trial_only_above_peep5`, `rule_already_low_above_peep5` and `rule_trial_only_by_blow_by`.
- **Note:** the three 48-hour columns of the reintubation table add up to the extubations. A reintubation is any new ventilation episode of the stay that starts after the first extubation, also one after a tracheostomy. A patient who left the hospital before a window ended counts as not reintubated, and is counted.
- **Test:** `test_sbt.py`: `test_the_counts_of_what_each_rule_does`. `test_first_extubation.py`: `test_the_reintubation_table_adds_up`, `test_trials_followed_by_death_or_by_an_extubation_that_does_not_count`, `test_the_endings_are_counted_by_rule_and_by_sbt`, `test_patients_sent_home_without_a_death_record_are_counted`.

### C7. S8 has a rate and no model

No Python change. Python still writes `SAT_delivered_or_extubated` and its proportion `SAT_prop_final_or_extubated`. R no longer fits a model with it and reports its rate (D-76, [changes-r.md](changes-r.md), section 5.1).

### C8. Reasons with their sources in the code, and a faster search for stretches

- **Before:** the code gave a rule and its log entry, but not the clinical reason. `trials.spells`, which finds the stretches in which a condition holds, sorted the wide table on every call.
- **Now:**
  - **Reasons.** The numbers and lists of `config/abtrise_params.yaml` that a clinical rule rests on have a line `# Why:` above them, with the PubMed ID of the source.
  - The first lines of `sat.py`, `sbt.py`, `cohort.py`, `trials.py`, `analysis_files.py`, `first_extubation.py`, `sofa.py` and `comorbidity.py` give the reasons of that file's rules.
  - The R helpers (`plan.R`, `models.R`, `imputation.R`, `outcomes.R`, `agreement.R`) and the headers of scripts 02, 345 and 06 do the same for the statistical choices.
  - **Where no study sets a number, the comment says "judgment".** These are: 6 hours in a row, the hours of the night, 2 and 5 minutes of a trial, 30 minutes off sedation, 60 minutes of full support, the 12-hour carry of a dose, RASS of 0 or higher, the PEEP of 8, the limits of a ventilation episode, and the 48 hours to a discharge to hospice.
  - **Faster.** `trials.spells` no longer sorts. Steps 03 and 04 sort the wide table once after reading, and call `spells` about a hundred times. **The wide table must be sorted by hospitalization and time when a rule is called.** `sbt.rule_flags` reuses the strict trial that `sensitivities` already made.
  - **Shorter.** One function says "discharged to" (`cohort.discharged_to`). `sbt.full_support` is empty in a mode that cannot be read, so "not known" has one spelling. R uses the name `extubation_cancelled`, as Python does.
- **Why:** no decision of the log. The reasons were in the log and in these documents, and the code now carries them too. Each PubMed ID was checked against its PubMed record, or comes from the DOI of a source that these documents already cited. A number is quoted only when it was found in the abstract or the full text. Without the sort, the rules of step 04 took about half the time in a review on made-up tables of 0.8 and 4 million rows, with identical results.
- **Where:** `trials.py`: `spells`. `03_sat.py` and `04_sbt_both.py`: the sort after reading. `cohort.py`: `discharged_to`. `sbt.py`: `full_support`, `rule_flags`. The comments are in the files named above.
- **Switch:** none.
- **Columns:** none. The analysis files are identical before and after.
- **Test:** all of `tests/`. `test_first_extubation.py`: `test_the_names_of_the_checks`.

### C9. Dexmedetomidine may keep running during an SAT

- **Before:** all five sedatives had to be off for an SAT, and dexmedetomidine alone made a day eligible (R1). "May keep running" was the sensitivity `dex_ok`.
- **Now:** the other way round. In the main rule dexmedetomidine may keep running during the primary and the modified SAT, and alone it does not make a day eligible. Ketamine must stop. In the sensitivity `dex_off` dexmedetomidine must stop too, and alone it makes a day eligible.
- **Why:** PI, 2027-01-01 (D-78). It is what the team agreed in the meeting of 2026-12-23 and wrote as rule 1 of its rules document. The decision log has the evidence on both sides.
- **Where:** `sat.py`: `drugs_of` leaves out the drugs of `sat.may_keep_running` wherever the SAT rules list the sedatives; `sensitivities` runs the same functions with that list empty.
- **Switch:** `sat.may_keep_running: []` gives the rule before.
- **Columns:** `SAT_eligible`, `SAT_elig_unknown`, every `SAT_delivered_*` and the proportions built on them. New `SAT_eligible_dex_off`, `SAT_elig_unknown_dex_off`, `SAT_delivered_dex_off` and `SAT_prop_final_dex_off`; the `*_dex_ok` columns are gone. As a covariate (`sedation_prior`, `sedation_24h`) dexmedetomidine still counts as sedation.
- **Note:** the time to a restart of sedation after an SAT (`time_to_reinit_h`) no longer counts dexmedetomidine as a restart.
- **Test:** `test_sat.py`: `test_dexmedetomidine_may_keep_running_during_an_sat`, `test_dexmedetomidine_alone_does_not_make_a_day_eligible`, `test_dexmedetomidine_must_stop_in_the_sensitivity`, `test_every_other_sedative_must_stop`.

### C10. The weight for a vasopressor dose charted without /kg

- **Before:** three weights were tried: the latest at or before the dose, the first later one of the hospitalization, the latest of an earlier hospitalization. A weight more than 365 days old was not used. Without a weight the dose was not converted, and the SBT screen of that day was not known.
- **Now:** a fourth weight is tried, the first of a later hospitalization, and the limit of 365 days is gone (D-79). A cohort patient who still has no weight gets a stand-in weight: the median of the first weights of the cohort hospitalizations at the site, of the same sex where sex is charted (D-80). The dose is converted with it.
- **Not changed:** a dose whose unit cannot be read is still not known (DEV-19).
- **Why:** PI, 2027-01-01. The patient's own weight at another time is better than none, and the day should not be lost. The stand-in is the first of the two options of the meeting of 2026-12-30. The PI confirmed that method on 2027-01-01; the statistician's test of the two options is still due.
- **Where:** `cohort_tables.py`: `stand_in_weights` makes one weight row per such hospitalization, `name_stand_in_weights` writes `site_median` in `_weight_source`, and `conversion_counts` counts these doses. `01_cohort.py` adds the rows to the weights that clifpy reads, and carries sex in `patient_stays`.
- **Switch:** `medications.impute_missing_weight: false` gives no stand-in: the dose is not converted, and the SBT screen of that day is not known. `medications.weight_fallbacks` holds the order of the four weights. The setting `medications.weight_max_age_days` is gone.
- **Columns:** no new column in File 1 or File 2. The values of the NEE columns and of SBT eligibility change where a dose is charted without /kg. `dose_conversion_counts_<site>.csv` has two more columns: `n_rows_median_weight` and `n_hospitalizations_median_weight`. Please look at them after a run: when they are not small, the screen should be run both ways (section 9, point 3).
- **Test:** `test_cohort.py`: `test_weight_for_the_dose_conversion`, `test_a_patient_without_any_weight_gets_the_median_weight_of_the_cohort`.

### C11. Six hours in a row, and the same hours added up

- **Before:** the conditions had to hold for 6 hours in a row in the night. The notes of one meeting said "added up", and nothing in the code could answer how many days that would change.
- **Now:** in a row is final, as the analysis plan and the rules document say (D-81). A new sensitivity, `added_up`, adds up the stretches of the night in which the conditions hold: 6 hours in all are enough (D-82). It is S12 in R.
- **What differs:** the night is 7 hours, so both rules allow one hour that fails. In a row, that hour lies at the start or the end of the night. Added up, it can lie anywhere, so one stray value at 01:00 no longer fails the day.
- **Why:** PI, 2027-01-01, before any result. No trial or guideline sets a night rule of either kind; the log has the sources.
- **Where:** `trials.py`: `held_in_night` and `night_eligibility` take `in_a_row`. With the hours added up, `eligible_time` is the time at which their sum reaches 6 hours. `sat.py` and `sbt.py`: `sensitivities` runs the same rules with `eligibility_in_a_row` false for `added_up`. For the SBT the flags of one condition alone (`resp_unstable`, `hemo_unstable`) follow the same rule, and full support is checked before that `eligible_time`. `reports.py`: `eligibility_switches` makes the two count tables, and steps 03 and 04 write them.
- **Switch:** `sat.eligibility_in_a_row` and `sbt.eligibility_in_a_row`. They must be true: the run stops otherwise, because the sensitivity is the other rule.
- **Columns:** File 1 has six more and File 2 two more (section 4). New tables `sat_standard/sat_eligibility_hours_<site>.csv` and `sbt_both_stabilities/sbt_eligibility_hours_<site>.csv`: ventilator days by `eligible_in_a_row`, `eligible_added_up` and `reason_in_a_row`. On a day that switches, `too_short` means a break of the sedation or of the ventilation, and `resp_unstable` or `hemo_unstable` names the SBT condition that broke the hours.
- **Test:** `test_sat.py`: `test_the_hours_of_the_night_can_be_added_up`, `test_the_sensitivity_with_the_hours_added_up`, `test_days_that_switch_between_the_two_rules_are_counted`. `test_sbt.py`: `test_the_hours_of_the_night_can_be_added_up`. `test_analysis_files.py`: `test_the_hours_added_up_have_their_columns_in_both_files`.

### C12. The infusion limit of 12 hours is final, and 6 hours is a sensitivity

- **Before:** a running dose was carried for 12 hours (A2, R2), and the limit was an open point. Nothing in the code could answer how many days 6 hours would change.
- **Now:** 12 hours is final (D-83). After the limit the dose is not known to run, and that moment is never read as a stop. A new sensitivity, `carry_6h`, runs the same rules with every running dose, of every drug, carried for 6 hours. It changes both trials. It is S13 in R.
- **What differs:** for the SBT screen, a vasopressor whose dose has lapsed no longer counts as running, so with 6 hours some days pass the vasopressor screen sooner. For the SAT, a sedative that has lapsed no longer counts as running, so fewer days are eligible.
- **Why:** PI, 2027-01-01. The team meeting of 2026-12-23 proposed 6 hours, to be confirmed by a colleague; that answer never came. No study or charting standard sets either number: judgment. With 6 hours, a dose charted once before 22:00 lapses before 04:00, so that night cannot reach its 6 eligible hours, and eligibility would follow how often a unit charts. 12 hours covers a unit that charts an unchanged infusion once per shift. So 12 hours is the main rule and 6 hours is shown beside it.
- **Where:** `02_wide_dataset.py` writes a second table, `output/intermediate_phi/wide_dataset_carry_6h.parquet`, built by the same functions with the 6-hour limit. It is row-level and never shared. `03_sat.py` and `04_sbt_both.py` read it. `sat.py` and `sbt.py`: `sensitivities` takes it as the new argument `wide_6h` and runs the same rules on it.
- **Switch:** `sensitivity.carry_hours`. It must be 6: the run stops otherwise, because the column names end in `_carry_6h`. `medications.carry_hours` must be longer.
- **Columns:** File 1 has six more and File 2 two more (section 4). No new table: `dose_entry_gaps_<site>.csv` (A21) shows how often the running doses of a site go 6, 12 and 24 hours without a newer entry.
- **Test:** `test_sat.py`: `test_a_dose_carried_for_six_hours_only`. `test_sbt.py`: `test_the_table_with_doses_carried_for_six_hours_has_its_own_columns`. `test_analysis_files.py`: `test_the_six_hour_carry_and_the_lower_vasopressor_limit_have_their_columns`.

### C13. A vasopressor limit of 0.1 for the SBT screen, as a sensitivity

- **Before:** one vasopressor limit for the SBT screen: at most 0.2 mcg/kg/min of norepinephrine equivalents (`sbt.nee_max`).
- **Now:** the main rule is unchanged. A new sensitivity, `nee_01`, runs the same rules with a vasopressor limit of 0.1 (D-84). SBT only: the SAT keeps its primary definition. It is S14 in R.
- **Why:** PI, 2027-01-01. The limit of 0.2 is the readiness criterion of WEAN SAFE (Pham 2023, PMID 36693401): it says who could be considered for weaning. In a cohort study, extubation on more than 0.1 mcg/kg/min was followed by more reintubation than extubation after vasopressors were stopped, and extubation on 0.1 or less was not (Zarrabian 2022, PMID 35107416). So 0.1 is nearer to who is safe to extubate. The ABC trial (Girard 2008, PMID 18191684) is not a source for the vasopressor limit: it allowed far less vasopressor.
- **Where:** `sbt.py`: `sensitivities` runs the same rules with `sbt.nee_max` set to `sensitivity.nee_max`.
- **Switch:** `sensitivity.nee_max`. It must be 0.1: the run stops otherwise, because the column names end in `_nee_01`. `sbt.nee_max` must be higher.
- **Columns:** File 1 has three more and File 2 one more (section 4).
- **Test:** `test_sbt.py`: `test_a_vasopressor_limit_of_one_tenth`. `test_analysis_files.py`: `test_the_six_hour_carry_and_the_lower_vasopressor_limit_have_their_columns`.

### C14. Started trials, counted by how they went on

- **Before:** no such table. Nothing told a trial that the end of the ventilation cut short from a trial that was not sustained.
- **Now:** step 04 writes `sbt_both_stabilities/sbt_started_trials_<site>.csv`, a count table per hospital for the shared folder (D-85). No model reads it. Its columns are `site`, `hospital_id` and four counts:
  - `n_started`: the main SBT definition, 2 minutes, was met. The trial started.
  - `n_held_30min`: the 30-minute definition (S4) was met too. The trial held.
  - `n_ended_with_ventilation`: the first ventilation ended, for most by an extubation, before the trial reached 30 minutes. The trial was cut short and did not fail.
  - `n_not_sustained`: the trial started and was not held 30 minutes, and the patient was still on the ventilator. Only this group can hold stopped or failed trials. It also holds short changes of the settings that were never meant as a trial, such as suctioning or transport.
- **Name:** the last group is "started, not sustained to 30 minutes" in every document, never "failed". The last three counts add up to `n_started`.
- **Why:** PI, 2027-01-01. Trials of 30 and of 120 minutes find the same patients (Esteban 1999, PMID 9927366), which supports 30 minutes for "held". A failure needs signs of distress, which the ventilator settings do not show.
- **Where:** `sbt.py`: `ventilation_ended_in_trial` is true when the first ventilation ended before a started trial reached `sbt.delivery_min_long`. `reports.py`: `started_trials` makes the table. `04_sbt_both.py` adds the day column and writes the file.
- **Switch:** not needed. The 30 minutes are `sbt.delivery_min_long`.
- **Columns:** none in File 1 or File 2. The SBT day file `sbt_day_level.parquet` has the new true / false column `SBT_ended_with_ventilation`. Since C15 File 1 has it too.
- **Test:** `test_sbt.py`: `test_a_trial_cut_short_by_the_end_of_the_ventilation_did_not_fail`, `test_started_trials_are_counted_by_how_they_went_on`.

### C15. File 1 says which started trials the end of the ventilation cut short

- **Before:** the column `SBT_ended_with_ventilation` was in the SBT day file only (C14). R could not tell a started SBT that the end of the ventilation cut short from any other started SBT.
- **Now:** File 1 has the column `SBT_ended_with_ventilation`, as 0/1. It is 1 on a day with a started SBT that the end of the first ventilation cut short, and 0 on every other day. No rule changes, and no other column changes. The definitions version stays `2027-01-01-rules-9`, which has not been released.
- **Why:** PI, 2027-01-01 (D-85, D-87). The known-effect test of the daily model in R, a proposed addition for the statistician's review, counts such a trial as no trial in one of its four views (`not_cut_short`). A step-down made because the extubation was already planned can look like a trial that works, and this view leaves those trials out.
- **Where:** `analysis_files.py`: `file1` takes the column from the SBT day file and writes it as 0/1. `sbt.py`: `ventilation_ended_in_trial` makes it, unchanged since C14.
- **Switch:** not needed.
- **Columns:** File 1 has one more, `SBT_ended_with_ventilation` (section 4). File 2 has none.
- **In R:** `plan.R`: `known_effect_days` reads it for the view `not_cut_short`. Section 3.K of script 345 fits the models ([changes-r.md](changes-r.md), section 2.10).
- **Test:** `test_analysis_files.py`: `test_file_1_says_which_trials_the_end_of_the_ventilation_cut_short`.

### C16. The folder to share is made in one last step

- **Before:** every step wrote to the folder to share, then `output_to_share/`, small counts were shown as they are, and files of an earlier run stayed in the folder.
- **Now:** every step writes to `RESULTS`, `output/intermediate_phi/results/`. Step 07, `code/07_share.py`, makes `SHARE`, `output/final_no_phi/`, with the rules of `code/helper/disclosure.py`: `protect()` for a table, `protect_diagram()` for a flow diagram, `merge_ranges()` for a table of ranges, and the list `SHARED` of what leaves the site. A new shared file needs a line there, or it stays at the site.
- **Why:** PI, 2027-01-01 (D-93), after the rule of the CLIF project template.
- **Test:** `tests/test_disclosure.py`.

### C17. New columns of File 2

- **Now:** `ICU_LOS_after_landmark`, in days, negative for a patient who left the first ICU before the landmark (D-94). `race`, `ethnicity` and `language` with one name per category in CLIF 2.1 and 3.0 (D-95). No model reads the last three. `age` is in completed years, as CLIF defines it: a patient charted as 65.9 is 65.
- **Test:** `tests/test_analysis_files.py`.

### C18. Columns for Table 1

- **Now:** File 1 has `RASS_prior`, the median RASS of the day before, without values outside -5 to 4, and `ketamine_prior_flag` and `dexmedetomidine_prior_flag`. File 2 has `RASS_mean`, `ketamine_mean`, `dexmedetomidine_mean` and `bmi`, from the last weight and height of the hospitalization. No model reads them.
- **Why:** the first draft of the paper has them in Table 1 (D-101).
- **Where:** `analysis_files.py`: `AGENTS`, `file1` and `file2`.
- **Test:** `tests/test_analysis_files.py`.

### Small changes of part C without a decision

Three changes for Windows and for a site without git. They change no rule and no column. They came with the tests on Linux, macOS and Windows (commit `57e791e`).

- `params.py` sets UTF-8 for what a step prints. A Windows console is not UTF-8, so a step run by hand could stop when it printed a table. Every step loads `params.py` first. `run_all.ps1` already did this for a whole run.
- `export_metadata` in `cohort_tables.py` no longer stops at a site without git, for example when the code was downloaded as a zip file. The commit and the branch in `export_metadata_<site>.json` are then empty.
- `pyproject.toml` lists `tzdata`. Windows has no time zone database of its own, and `localtime.py` needs one. Until then the package came in only with pandas.

None of the three has its own test.

## 9. Open points

No longer open, because the PI decided them:

- The search for a trial starts when the 6 hours are complete, 04:00 at the earliest (R14, 2026-12-31).
- A paralytic without a charted stop has no time limit in the main rule (P1), and one of 24 hours in a sensitivity (P3, 2026-12-31).
- Dexmedetomidine may keep running during an SAT (C9, 2027-01-01). This reverses R1, and the code now follows rule 1 of the rules document.
- The six eligible hours of the night must be in a row, and the hours added up are a sensitivity (C11, 2027-01-01).
- The infusion limit of 12 hours is final, and 6 hours is a sensitivity (C12, 2027-01-01). Until then this was point 1 of the list below.

For the PI, the study team and the statistician. The same four points are in [decisions-for-review.md](decisions-for-review.md), section 1.4:

1. **The source for the PEEP limit of 8 in the SBT screen.** The comment on the oxygenation screen in `config/abtrise_params.yaml` (`sbt.fio2_max`, `sbt.peep_max`) describes it as the study team's limit. An advisor reports that the ABC trial screened at a PEEP of 8 or less. The PI will confirm that sentence in the paper before the code cites it.
2. **Outcome models with the flowsheet trial.** Not coded. Analyses 3 to 5 use the trial of the rules only. File 1 has the flowsheet trial of each day (`flowsheet_SAT`, `flowsheet_SBT`). File 2 has no proportion of it. The PI decides after the advice of the statistician ([changes-r.md](changes-r.md), section 1.0, item M1).
3. **A check of the median weight (C10).** The same doses treated as not known, and a low and a high weight in place of the median. The bounds are fixed (D-86): 50 kg and 120 kg, or the 5th and 95th percentile of weight by sex at the site. It will be added only if the counts at the sites are not small: `n_rows_median_weight` and `n_hospitalizations_median_weight` in `dose_conversion_counts_<site>.csv` (D-80). The statistician's test of the two options of the meeting of 2026-12-30 is also still due.
4. **Counts under 10 in the shared files.** Decided: they are hidden (D-93, C16).

For the sites:

5. **T-piece (A8, C2).** Each site must check how it charts a T-piece: as a device, as a mode name (`sbt.t_piece_names`) or as the mode category Blow by (`sbt.t_piece_modes`). As a device it also ends the ventilation after 30 minutes (D-34, D-70).
6. **Trach collar in the first 24 hours (V2).** It still excludes the patient, also without a charted tracheostomy. A T-piece trial charted as a trach collar on the first day therefore removes the patient (DEV-24).
7. **Site data.** The rules of part B have not run on site data. Look at the flow diagrams and at the number of unknown SBT days first, then at the other counts of section 3.

About the code:

8. **Clock change.** The windows of the trials (landmark and 28 days) use elapsed time (D-51). `FiO2_24h`, `PEEP_24h`, `vaso_24h`, `sedation_24h` and `hours_to_first_SBT_elig` use the local clock. They can be one hour off when the clock changes inside the window.

## 10. References

Only for rules that are in the code. The references for the outcomes and the models are in [changes-r.md](changes-r.md). Part C gives its sources as PubMed IDs beside each rule in the code (C8) and in the log.

- Alkhateeb T, et al. Comparison of SAT and SBT conduct during the ABC trial and PILOT trial. J Intensive Care Med. 2023. [doi:10.1177/08850666231213337](https://doi.org/10.1177/08850666231213337). For R1 and P2.
- Boncyk C, et al. Inhaled sedation versus propofol in respiratory failure in the ICU (INSPiRE-ICU1): protocol. BMJ Open. 2024. [doi:10.1136/bmjopen-2024-086946](https://doi.org/10.1136/bmjopen-2024-086946). For R1.
- Boles JM, et al. Weaning from mechanical ventilation. Eur Respir J. 2007. [doi:10.1183/09031936.00010206](https://doi.org/10.1183/09031936.00010206). For C5.
- Fernandez MM, et al. Reconnection to mechanical ventilation for 1 h after a successful spontaneous breathing trial. Intensive Care Med. 2017. [doi:10.1007/s00134-017-4911-0](https://doi.org/10.1007/s00134-017-4911-0). For A6, by analogy only.
- Girard TD, et al. Awakening and Breathing Controlled trial. Lancet. 2008. [doi:10.1016/S0140-6736(08)60105-1](https://doi.org/10.1016/S0140-6736%2808%2960105-1). For A1 and R1.
- Jakob SM, et al. Dexmedetomidine vs midazolam or propofol for sedation during prolonged mechanical ventilation: two randomized controlled trials. JAMA. 2012. [doi:10.1001/jama.2012.304](https://doi.org/10.1001/jama.2012.304). For R1.
- King AJ, et al. An electronic phenotype series for measuring adherence to the Wake Up and Breathe protocol. Preprint, 2026. [PMC13345512](https://pmc.ncbi.nlm.nih.gov/articles/PMC13345512/). For A1, R1, A2 and R6.
- Kress JP, et al. Daily interruption of sedative infusions. N Engl J Med. 2000. [doi:10.1056/nejm200005183422002](https://doi.org/10.1056/nejm200005183422002). For A1 and R1.
- Shinkins B, et al. Diagnostic accuracy studies: how to report and analyse inconclusive test results. BMJ. 2013. [doi:10.1136/bmj.f2778](https://doi.org/10.1136/bmj.f2778). For A5 and R11.
- Smith TM, et al. Adherence to sedative weaning opportunities and length of stay for critically ill children. JAMA Netw Open. 2026. [doi:10.1001/jamanetworkopen.2026.29399](https://doi.org/10.1001/jamanetworkopen.2026.29399). For R2.
