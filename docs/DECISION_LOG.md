# ABT-RISE decision log (analysis plan v8 rework)

Scope: step 01 (cohort), step 02 (wide table), step 03 (SAT), step 04 (SBT) and step 05 (File 1 and File 2 for R).

The Excel files are the reference: `ABTRISE_engineer_handoff_v8.xlsx` (IDs such as P8, 1.18, C1)
and `SBTSAP_Analysis_Plan_v8.xlsx`. The code follows them unless a deviation is listed in section 1.
Line numbers for every row are in `variable_crosswalk.csv`. All counts are from the synthetic
MIMIC demo data, runs of 2026-12-15 (steps 01-03), 2026-12-18 (step 04) and 2026-12-19 (step 05).

## 1. Deviations from the Excel

| ID | Excel rows | Excel says | Code does | Reason | Effect on demo data | Back to the Excel rule |
|---|---|---|---|---|---|---|
| DEV-01 | P25, P33, 1.5, 1.8, 1.9, 1.19 | Night window 22:00-06:00 | 22:00-05:00 | Study team, 2026-12-15 | 113,757 to 113,049 ventilator days | `night_window.end_hour: 6` |
| DEV-02 | P33, 1.5 | Any IMV charted in the night window makes a ventilator day | The patient must also be in the ICU for the whole window. Arriving at midnight makes the next day the first possible day. | Study team, 2026-12-15: a day needs full 22:00-05:00 data | 86,984 to 82,149 days | `night_window.require_full_night: false` |
| DEV-03 | P33, 1.5 | As above | The patient must be on the ventilator for the whole window: intubated by 22:00, not extubated or trached before 05:00 | Study team, 2026-12-15: ventilated from 10 to 5 | 82,149 to 77,918 days | `night_window.require_full_night_imv: false` |
| DEV-04 | P33, 1.5, 1.19 | Every night with IMV on or after the intubation date counts, including after a reintubation; `imv_episode_num` marks the episode. The plan (Decisions sheet, First IMV episode) is final for A2, first episode only, and open for A3-A6. | Only days of the first ICU ventilation count. Days after a reintubation (15,777) and from the tracheostomy on (10,288) are dropped. | Study team, 2026-12-15: first ventilation only, and ventilator days without gaps | 113,049 to 86,984 days | No switch; needs a code change |
| DEV-05 | P8, 2.11, C1 | Extubation = close of IMV episode 1 of the hospitalization | Extubation = close of the first episode in progress during the index ICU stay | Study team, 2026-12-15: first ventilation in the ICU. An episode that ended before the ICU is not followed. | 7 hospitalizations use episode 2 | `imv.first_episode_in_index_icu: false` |
| DEV-06 | P1, P3 | Index ICU stay = first ICU stay of at least 24 h with IMV | Same, but that stay must also hold the first ICU ventilation | Study team, 2026-12-15: any ICU stay, but it must be the first ventilation | 69 hospitalizations excluded (shown in the CONSORT) | `cohort.index_icu_has_first_imv: false` |
| DEV-07 | 2.21 | Four classes: noninvasive/low-flow, high-flow/NIPPV, trach collar, none | Adds `other` for a device that is in none of the classes | The Excel gives no rule for such devices | 166 hospitalizations, all with device `other` | Add the device to `extubation_qc.target_classes` |
| DEV-08 | 2.22 | Tiers A, B, D | Adds `no co-charting` when an extubation has no second time to compare | The Excel gives no tier for this case | 22,818 hospitalizations | Needs a rule from the study team |
| DEV-09 | P26, P29, 1.8, 1.9, C6 | SAT and SBT eligible after 6 continuous hours in the night window | 5 continuous hours for both. The column `no_6h_window` keeps its Excel name (3.1, 3.2). | Study team, 2026-12-15; the Excel will be updated. The window is now 7 h long (DEV-01). | SAT-eligible days 43,100 to 44,324; primary SAT days 15,794 to 16,627; modified 19,997 to 20,968. SBT-eligible days 24,819 to 27,102; primary SBT days 10,729 to 12,230; 5-min 10,720 to 12,219 | `sat.eligibility_hours: 6`, `sbt.eligibility_hours: 6` |
| DEV-10 | P31, 1.12, 1.13, C7 | The row just before the switch must be a controlled mode or pressure support above 8 (C7) | Rows in the pressure support/CPAP mode with no pressure support charted are skipped. The last row with known support must be a controlled mode or pressure support above 8. The SBT still starts at the first charted low-support row. | Study team, 2026-12-18. The ventilator fill carries pressure support forward only within the same mode, so the first PS/CPAP row after a controlled mode often has none: PRVC, then PS/CPAP with no pressure support, then PS 5. The Excel decision (SAT-SBT Definitions) asks that low support follow a controlled mode or pressure support above 8, and this one does. Typical gap from the last controlled row to the low-support row: 36 min. | Primary SBT days 11,169 to 12,230 (41.2% to 45.1%); 5-min 11,160 to 12,219. `not_from_high` days 1,260 to 197 | `sbt.skip_blank_ps_before_switch: false` |

Ventilator-day counts in DEV-01 to DEV-04 are cumulative, applied in the order 01, 04, 02, 03.

**Known effect of DEV-02 and DEV-03.** Row 1.18 sets `extubated` = 1 on the ventilator day whose
date holds the extubation. When a patient is extubated between midnight and 05:00, that date is no
longer a ventilator day, so File 1 has no row for the event. This affects 250 extubations in
patients who have earlier ventilator days, and 1,846 in patients with no ventilator day at all.
Row 1.18 is kept as written and the event is not moved to another day (study team, 2026-12-15). File 2 still has
the extubation time.

## 2. Open points in the Excel that the code follows

Marked "pending" in the Excel. The code already uses the proposed rule.

| Excel rows | Rule in the code | Waiting for |
|---|---|---|
| P6, C1 | Intubation = IMV with no other device for 15 min | PI and engineer |
| 2.21, C1 | Tracheostomy or trach collar is a transition, not an extubation. The patient stays in the cohort. | PI and engineer |
| 2.20 | `intubation_left_censored` = 1 when no other device is charted before the intubation. 80% on the demo data, 33.2% at Rush in the Excel, so check the definition. | PI and engineer |
| 1.9, C7 | SBT mode condition: controlled mode or pressure support above 8 for the whole 5 hours, like every other condition. 27,102 eligible days. If it only had to be true at some time of the night: 30,437. Without it: 47,135. | PI |

Two further points were settled from the Excel: nights where charting stops before 05:00 while the
patient is still ventilated count (P25 asks for IMV charted in the window), and hospitalizations with
IMV charted but no confirmed episode (151) stay in the cohort (P1). R removes hospitalizations
without ventilator days.

## 3. Technical decisions

| ID | Decision | Reason |
|---|---|---|
| D-01 | clifpy 3.0.1, called directly; no wrapper around it | Study team. The Excel describes clifpy 2.1.0. |
| D-02 | Polars everywhere in the cohort code. clifpy returns the Charlson score as pandas, and it is converted at once. | Study team |
| D-03 | duckdb is held below version 2 | clifpy uses a duckdb function that version 2 removed |
| D-04 | One parameter file, `config/abtrise_params.yaml`. Site paths stay in `clif_config.json`. | Study team; R reads the site file too |
| D-05 | Only needed columns are read. A missing required column stops the run; a missing optional one becomes null and is listed in `data_element_audit_<site>.csv`. | Sites differ in what they chart |
| D-06 | CLIF 3.0 category names are mapped to the 2.1 names | The clifpy ventilator fill matches the 2.1 names |
| D-07 | A patient intubated before the ICU keeps the true intubation time | Time to extubation starts at intubation |
| D-08 | The run stops if ventilator days of a hospitalization have a gap | Study team: ventilator days must be continuous |
| D-09 | Impossible values are kept and reported, not removed. Switch: `cleaning.clifpy_outlier_ranges`. | The Excel does not ask for removal |
| D-10 | Free text (`text_value`) is counted, never listed, in shared files | It could identify a patient |
| D-11 | Trimmed cohort copies of five CLIF tables are saved in `output_phi/clif_cohort/` for SOFA | clifpy SOFA fails on the empty `lab_specimen_category` column |
| D-12 | CONSORT diagrams are saved as PNG and JSON. The JSON files of several sites can be added up with `code/helper/consort.py`. | Study team |
| D-13 | `assessment_quality.csv` is replaced by `flowsheet_charting_matrix` and `data_element_audit` | Row 3.4 |
| D-14 | Support scripts are in `code/helper/` | Study team |
| D-15 | Every run writes `medication_units_<site>.csv`: incoming units, target unit and resulting unit per medication | Study team; unit check at each site |
| D-16 | No target unit for sedatives, opioids and paralytics | The Excel gives none (P10) and only uses given or not given, dose above 0 (P16-P18, P41, 1.8, 1.10, 1.22). Their dose columns can hold mixed units, so amounts must not be compared or averaged. |
| D-17 | Sedation, paralytic and NEE summaries (P16-P19) are calculated after the doses are carried forward | The old order looked only at the drugs charted at that minute. A paralytic looked stopped as soon as another drug was charted, and sedation looked as if it never stopped. |
| D-18 | A stop is dose 0. When a stop and a dose share a time (bag or rate change), the dose is kept. | The old code averaged the two, which halved the dose. This happens 296,822 times in the demo data. |
| D-19 | Ventilator settings are carried forward only while the device stays the same, pressure support and tidal volume only while the mode also stays the same | The old code carried old pressure support into other modes. CPAP with no charted pressure support must fail as an SBT (1.12), so a missing value must stay missing. |
| D-20 | The wide table has no eligibility and no own ventilator-day rule. `is_vent_day` and `vent_day` come from `cohort_days.parquet`. | One definition, in step 01 |
| D-21 | When a flowsheet field has both yes and no at the same time, yes counts; the last text is kept | The Excel gives no rule. Does not occur in the demo data. |
| D-22 | MAP and the SOFA labs are in the wide table as charted, not carried forward | Study team asked for all data elements; SOFA itself is calculated by clifpy |
| D-23 | A charted state (device, dose) lasts until the next charted row, and nothing is assumed after the last row. The 5 hours are counted that way, so the time before the first row of the night counts when the patient was already in that state. | Same rule as the wide table. Counting only from the first to the last charted row of the night gives 44,250 eligible days instead of 44,324. |
| D-24 | An SAT must start by the end of the first ICU ventilation (extubation or tracheostomy) and its 30 minutes must fit before it | Study team: only the first ventilation is followed. Removes 127 primary and 164 modified days. |
| D-25 | An SAT must start before midnight; its 30 minutes may run past midnight | The day is a calendar day (1.6), and the interruption itself is real |
| D-26 | Modified SAT: a sedative that was running must stop after the threshold, or the day is a primary SAT day. With opioids only there is no sedative to stop. **Please confirm with the PI.** | The Excel says both "interruption starts after the threshold (primary and modified)" and "includes every primary SAT day". Counting every day with sedatives at zero for 30 min would give 25,604 modified days instead of 20,968, mostly opioid-only days where nothing was interrupted. |
| D-27 | Awakening counts a RASS charted later than the interruption, not at the same minute. Death is a competing event when it happens in hospital and the first ventilation has no charted end; a death time before the last ventilator record is moved to that record. | 1.23 says "after". 5,280 of 11,920 death times are exactly midnight, so they look like dates, not times. |
| D-28 | The Python step no longer makes UpSet plots, confusion-matrix pictures or bootstrap intervals for SAT. The CONSORT shows the failure reasons, and `delivery_concordance_summary.csv` has the counts and point estimates when a site charts SAT delivery. | The R step does the criterion validity with intervals clustered by hospitalization (A2). The old Python intervals ignored that clustering. |
| D-29 | Table 1 covers ventilator days only | The old "Overall" column also counted ICU days without ventilation |
| D-30 | SBT times follow the SAT rules: the switch is charted at or after the moment the 5 hours are reached, before midnight, and not after the first ICU ventilation ends. The 2 or 5 minutes may run past midnight. | Same rules for both trials (D-23 to D-25). 767 switches are charted exactly at that moment. The end of the first ventilation removes 30 days. |
| D-31 | Replaced by DEV-10 (2026-12-18): a blank pressure support before the switch is skipped. | Study team |
| D-32 | `resp_unstable`, `hemo_unstable` and `no_controlled_mode` mean that this condition alone did not hold for 5 hours in a row | The Excel names the columns without a definition. The old code set them only when the condition was never met in the night, which left 7,835 excluded days without a reason. Now it is 161. |
| D-33 | CPAP = mode pressure support/CPAP with pressure support charted as 0 | CLIF has one category for both. The limits are the same today (8), and a blank pressure support fails, as the Excel says. |
| D-34 | T-piece is read from the device or the mode name. **Check at each site.** | The demo data has no T-piece. A site that charts it as a device has a second effect in step 01: after 30 minutes the episode closes as an extubation (P8), although the patient still has the tube. |
| D-35 | Step 04 takes the outcome and the prior-day columns from `sat_day_level.parquet` | They do not depend on the trial, and SOFA is calculated once. Step 04 stops when the two files hold different days. |
| D-36 | D-28 and D-29 also hold for SBT. `code/helper/plots.py` is deleted because nothing uses it. | Same reasons |
| D-37 | `VFD_28` is a whole number: 28 minus `time_to_extubation`, rounded to the nearest day. **Please confirm with the PI** (nearest day or whole days only). | The handoff gives 28 - time_to_extubation from the unrounded time (C2). The Master Variables sheet gives "Integer 0-28", and R fits it with a negative binomial, which needs whole numbers. Rounding down instead would change 3,308 of the 9,647 patients with 1-28 free days. |
| D-38 | Delivery columns in File 1 (1.10-1.13) are 0 on days that are not eligible | The Excel format is 0/1; the day-level files hold null there. All proportions count only eligible days, so nothing else changes. |
| D-39 | First-24 h covariates (2.19): from `intubation_time` to 24 h later (`analysis_files.first_hours`). SOFA_24h = worst clifpy SOFA, as SOFA_prior. FiO2_24h and PEEP_24h = medians, vaso_24h = NEE above 0, sedation_24h = a sedative, opioid or paralytic, as the prior-day columns. | The Excel says only "first-24 h summaries" and "as the matching time-zero covariates". Doses charted before the ICU stay are not used (P13), which touches the 3,637 patients with ventilator days who were intubated before the ICU. |
| D-40 | File 2 has every cohort hospitalization, also the 10,932 without a ventilator day | R profiles and then drops them (`zero_vent_day_profile.csv`), as with the old files. Their proportions are 0 and their means are empty. |
| D-41 | `imv_episode_num` is the episode number of the followed ventilation | Only days of that ventilation are ventilator days (DEV-04), so it is the episode in progress on every day. It is 2 on 18 days of 7 patients whose first episode ended before the ICU (DEV-05). The planned A2 filter "episode 1" would drop them. |
| D-42 | `NEE_prior` stays empty when no vasopressor had been charted yet (38% of ventilator days) | The Excel asks for the median. R sets an empty value to 0, which is right here. `NEE_mean` is the mean over the days with a value. |
| D-43 | Not exported any more: the mapped flowsheet values without `_raw`, the screening counts and `flowsheet_*_attempted`. `site_has_flowsheet_*` is TRUE/FALSE. | Excel 1.15-1.17 ask for the raw text with the `_raw` suffix and the delivery counts only; 1.17d says drop. No R script reads them. TRUE/FALSE is the format in Master Variables. |
| D-44 | Shared file `analysis_files_columns_<site>.csv`: every File 1 and File 2 column with its type and number of empty values | Counts only. Shows at each site which data elements are missing. |

### Effect of D-17 to D-19 on the ventilator nights

Rows charted 22:00-05:00 on ventilator days, at the 1,572,838 times found in both versions.

| Condition | Old rows | New rows | Nights changed (of 77,918) |
|---|---|---|---|
| On a sedative or opioid | 1,366,787 | 1,063,652 | 20,797 |
| On a paralytic | 19,915 | 83,449 | 3,659 |
| NEE above 0.2 | 92,187 | 192,824 | 8,123 |
| Pressure support above 8 | 397,503 | 231,924 | 9,763 |
| Controlled mode or pressure support above 8 | 1,130,577 | 1,114,187 | 1,520 |

Two limits to know about:

- Doses charted before the ICU stay are not used, as the Excel says (P13). An infusion already running
  at ICU arrival appears with its first charting in the ICU. This touches 192 ventilator days.
- 9 ventilator days have no rows in the wide table because nothing is charted after midnight. Steps 03
  and 04 must start from `cohort_days.parquet` so these days are not lost.

### Step 03 check

Eligibility and delivery were calculated a second time, row by row in plain Python, for 1,500 random
hospitalizations (5,626 ventilator days, 3,163 eligible). All flags and times agreed.

Of the 3,719 eligible days where everything was stopped but not held for 30 minutes on the ventilator,
1,461 were extubated within 30 minutes of the stop. The Excel rule (1.10) does not count them.

### Step 04 check

Eligibility, delivery and the failure reason were calculated a second time, row by row in plain Python,
for 1,500 random hospitalizations (5,612 ventilator days, 1,955 eligible, 845 primary SBTs). All flags and times agreed (rerun 2026-12-18 with DEV-10).

The 2-minute and 5-minute definitions differ on 11 days only, because 99% of the low-support periods
last 20 minutes or longer as charted. The 5-minute sensitivity analysis will show almost the same result.

Against the SBT flowsheet (`sbt_delivery_pass_fail`, 27,102 eligible days): sensitivity 0.72,
specificity 0.68, kappa 0.36. The demo data is synthetic, so this only shows that the table works.

### Step 05 check

File 1: 77,918 rows (every ventilator day), 51 columns. File 2: 31,427 rows (every cohort hospitalization),
47 columns. Every column of 1.1-1.26 and 2.1-2.22 is there except 1.17d (Excel: drop). The sums match
steps 03 and 04: SAT-eligible 44,324, primary SAT 16,627, modified 20,968, SBT-eligible 27,102, SBT 2 min
12,230, 5 min 12,219. Ventilator days start at 1 without gaps, and no value is outside the R
impossible-value ranges, so R removes no row.

The R scripts in this repository are the version before the v8 update: they read none of the new
columns. Every column they read is in the new files.

## 4. Keeping this up to date

After a code change run `uv run python code/helper/sync_docs.py`. It refreshes the line numbers in the
YAML comments and in the crosswalk. A test fails when they are out of date.
