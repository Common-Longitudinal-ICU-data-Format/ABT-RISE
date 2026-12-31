# ABT-RISE decision log (analysis plan v8 rework)

Scope: step 01 (cohort), step 02 (wide table), step 03 (SAT), step 04 (SBT) and step 05 (File 1 and File 2 for R).

The Excel files are the reference: `ABTRISE_engineer_handoff_v8.xlsx` (IDs such as P8, 1.18, C1)
and `SBTSAP_Analysis_Plan_v8.xlsx`. The code follows them unless a deviation is listed in section 1.
Line numbers for every row are in `variable_crosswalk.csv`. All counts are from the synthetic
MIMIC demo data, runs of 2026-12-29.

## 1. Deviations from the Excel

| ID | Excel rows | Excel says | Code does | Reason | Effect on demo data | Back to the Excel rule |
|---|---|---|---|---|---|---|
| DEV-01 | P25, P33, 1.5, 1.8, 1.9, 1.19 | Night window 22:00-06:00 | 22:00-05:00 | Study team, 2026-12-15 | 113,757 to 113,049 ventilator days | `night_window.end_hour: 6` |
| DEV-02 | P24, P33, 1.5 | Ventilator days are calendar days of the index ICU stay | Nights outside the ICU also count; only the ventilation matters. `icu_day` 1 is still the day of ICU arrival, so earlier days are 0, -1, ... | Study team, 2026-12-29. Replaces the rule of 2026-12-15 (in the ICU for the whole night). | See DEV-03 | No switch; needs a code change |
| DEV-03 | P33, 1.5 | Any IMV charted in the night window makes a ventilator day | The first ICU ventilation must cover at least 5 hours of 22:00-05:00, and IMV must be charted in that night | Study team, 2026-12-29. Replaces the rule of 2026-12-15 (ventilated for the whole night). | DEV-02, DEV-03 and DEV-11 together: 77,918 to 83,531 ventilator days, in 22,302 hospitalizations | `night_window.min_imv_hours: 0` |
| DEV-04 | P33, 1.5, 1.19 | Every night with IMV on or after the intubation date counts, including after a reintubation; `imv_episode_num` marks the episode. The plan (Decisions sheet, First IMV episode) is final for A2, first episode only, and open for A3-A6. | Only days of the first ICU ventilation count. Days after a reintubation (15,777) and from the tracheostomy on (10,288) are dropped. | Study team, 2026-12-15: first ventilation only, and ventilator days without gaps | 113,049 to 86,984 days | No switch; needs a code change |
| DEV-05 | P8, 2.11, C1 | Extubation = close of IMV episode 1 of the hospitalization | Extubation = close of the first episode in progress during the index ICU stay | Study team, 2026-12-15: first ventilation in the ICU. An episode that ended before the ICU is not followed. | 7 hospitalizations use episode 2 | `imv.first_episode_in_index_icu: false` |
| DEV-06 | P1, P3 | Index ICU stay = first ICU stay of at least 24 h with IMV | Index ICU stay = first ICU stay that holds 6 continuous hours of the first ICU ventilation. A later ventilation never replaces the first one. | Study team, 2026-12-15 (first ventilation) and 2026-12-29 (6 hours) | See DEV-11 | No single switch; needs a code change |
| DEV-07 | 2.21 | Four classes: noninvasive/low-flow, high-flow/NIPPV, trach collar, none | Adds `other` for a device that is in none of the classes | The Excel gives no rule for such devices | 166 hospitalizations, all with device `other` | Add the device to `extubation_qc.target_classes` |
| DEV-08 | 2.22 | Tiers A, B, D | Adds `no co-charting` when an extubation has no second time to compare | The Excel gives no tier for this case | 22,818 hospitalizations | Needs a rule from the study team |
| DEV-09 | P26, P29, 1.8, 1.9, C6 | SAT and SBT eligible after 6 continuous hours in the night window | 5 continuous hours for both. The column `no_6h_window` keeps its Excel name (3.1, 3.2). | Study team, 2026-12-15; the Excel will be updated. The window is now 7 h long (DEV-01). | SAT-eligible days 43,100 to 44,324; primary SAT days 15,794 to 16,627; modified 19,997 to 20,968. SBT-eligible days 24,819 to 27,102; primary SBT days 10,729 to 12,230; 5-min 10,720 to 12,219 | `sat.eligibility_hours: 6`, `sbt.eligibility_hours: 6` |
| DEV-10 | P31, 1.12, 1.13, C7 | The row just before the switch must be a controlled mode or pressure support above 8 (C7) | Rows in the pressure support/CPAP mode with no pressure support charted are skipped. The last row with known support must be a controlled mode or pressure support above 8. The SBT still starts at the first charted low-support row. | Study team, 2026-12-18. The ventilator fill carries pressure support forward only within the same mode, so the first PS/CPAP row after a controlled mode often has none: PRVC, then PS/CPAP with no pressure support, then PS 5. The Excel decision (SAT-SBT Definitions) asks that low support follow a controlled mode or pressure support above 8, and this one does. Typical gap from the last controlled row to the low-support row: 36 min. | Primary SBT days 11,169 to 12,230 (41.2% to 45.1%); 5-min 11,160 to 12,219. `not_from_high` days 1,260 to 197 | `sbt.skip_blank_ps_before_switch: false` |
| DEV-11 | P1 | ICU stay of at least 24 h with IMV charted in it | No minimum ICU stay. Between intubation and the outcome of the first ICU ventilation (extubation, tracheostomy, death or discharge on the ventilator) the patient must be in one ICU stay for 6 hours without a break. Intubation and outcome can be anywhere. | Study team, 2026-12-29 | 31,427 to 27,709 hospitalizations; 5,905 are excluded for fewer than 6 hours | No single switch; needs a code change |
| DEV-12 | P3, P13, P20 | The wide table holds the index ICU stay only | It holds the index ICU stay and the followed ventilation, from the earlier start to the later end. The same goes for the ventilator, laboratory, flowsheet and score columns. | Follows from DEV-02 and DEV-11: nights outside the ICU count, so their data are needed | 149,502 of 12,896,910 rows are outside the ICU stay, in 4,837 hospitalizations. Without them 2,107 ventilator days would have no ventilator data at night. | No switch; needs a code change |
| DEV-13 | P29, 1.9, C7 | Controlled mode or pressure support above 8 inside the same continuous hours as the other conditions | It is needed only at some time of the night (from 22:00) before the 5 hours are reached; any length counts. The other conditions still hold for 5 hours in a row. The switch from it is checked at delivery (C7). | Study team, 2026-12-29 (PI question 8) | SBT-eligible days 28,722 to 31,867; primary SBT days 12,900 to 13,839; 5-min 12,889 to 13,826 | `sbt.mode_whole_time: true` |
| DEV-14 | P28, 1.9 | A missing NEE passes the hemodynamic check | It still passes when no vasopressor is charted. A vasopressor charted with a dose that could not be converted fails, until its next usable dose or stop (column `nee_unconverted` in the wide table). | PI, 2026-12-29 (question 11) | None: every vasopressor dose in the demo data converts | No switch; needs a code change |
| DEV-15 | 2.12 | Original first extubation rule, then calendar days with any IMV | Final sustained liberation through 28 elapsed days, including all recurrent IMV. See [outcome definitions](outcomes.md). | PI alignment with Compass V10-25, 2026-12-30 | Requires a fresh step 05 and outcome refit. Earlier estimates refer to the former definition. | No switch |
| DEV-16 | 2.7b, 2.7c, P30 | IMV episodes from the state machine, which stops at the tracheostomy | Going back on the ventilator after a tracheostomy counts as a new episode | PI, 2026-12-29 (question 18) | Higher in 1,268 hospitalizations (whole stay) and 1,056 (index ICU stay). Up to 36, when a patient goes between trach collar and ventilator every day. | No switch; needs a code change |
| DEV-17 | P13, P27, 1.10, 1.11 | Sedatives: propofol, lorazepam, midazolam. Dexmedetomidine and ketamine are not read | Every continuous sedative must be off for the primary and the modified SAT: ketamine and dexmedetomidine too. A patient on one of them alone is eligible. A day on opioids only stays eligible and is marked `opioid_only`. The mark describes the night: a sedative that starts later that day and is then stopped can still make a modified SAT (D-26). `sedation_prior` counts the two drugs too, as `sedation_24h` does. | PI, 2026-12-30, on the evidence: the trials interrupted every sedative infusion (Kress 2000, Girard 2008), and the one chart-validated EHR phenotype counts both drugs as sedatives (King 2026). Replaces the study team's exception for dexmedetomidine of 2026-12-23, which stays available as a sensitivity. | Not run yet: needs a fresh run from step 01 | `medications.sedatives` without the two drugs. For the 2026-12-23 rule, move dexmedetomidine to `medications.allowed_during_sat` |
| DEV-18 | P13, P26, P27 | A dose is carried forward until the next charted dose or stop | A running dose is carried 12 hours without a newer entry. After that the infusion is taken as stopped, at a time nobody charted. It no longer counts as running, and that moment is never read as a stop, so it cannot make an SAT (delivery reason `lapsed`). An SAT starts at a charted stop. If the stop is charted only after the lapse, the 30 minutes count from that stop, if the drug still ran at some time of that night or later. A 0 charted for a drug that lapsed before the night only tidies up the chart, and with opioids only there is then no sedative to stop (D-26) (clarified 2026-12-31). In the wide table a charted stop is a dose of 0 and a lapsed dose is null. A charted stop lasts until the next entry. Each lapse has its own row in the wide table (`expiry_row`). Step 02 writes `dose_entry_gaps.csv` (counts and shares only): how long running doses go without a newer entry at this site. | PI, 2026-12-30. Stops are often not charted (King 2026), so an unlimited carry keeps a stopped infusion running on every later night. No published standard gives the number of hours: 12 covers charting once per shift, and each site's gap table is the evidence to confirm or change it. A first run on synthetic data, where entries end without a stop, showed that leaving the dose "not known" after the lapse would make most later ventilator days unclassifiable; taken as stopped, they are simply not on sedation. | Not run yet on site data: needs a fresh run from step 02 | A very large `medications.carry_hours` |
| DEV-19 | P28, P29, 1.9 | A missing NEE passes the hemodynamic check | A vasopressor that runs at a dose that could not be converted makes NEE not known, for at most the carry limit of DEV-18. That entry replaces the earlier dose of the drug, also when it is charted beside the stop of a bag change. A night like that cannot show stability. If the other vasopressors alone are over the limit, it has failed. Eligible = known to hold for 5 hours. Indeterminate (`is_indeterminate`, reason `unknown`) = not eligible, but it would be if that dose were within the limit. The full support of DEV-13 must then come before the time at which the 5 hours would have been reached. SBT only. Replaces the second half of DEV-14, where such a dose failed. FiO2, PEEP and SpO2 keep the Excel rule: a value that is not charted passes. | PI, 2026-12-30. Inconclusive results are reported as their own category (Shinkins 2013). | Not run yet on site data: needs a fresh run from step 02 | No switch; needs a code change |
| DEV-20 | P31, 1.12, 1.13 | The row just before the switch must be full support | Full support must have run 60 minutes without a break, right up to the switch (or to the blank rows of DEV-10). A short return to a controlled mode, for suctioning or a procedure, is not the start of an SBT. | Study team, 2026-12-23, and PI, 2026-12-30 | Not run yet: needs a fresh run of step 04 | `sbt.minimum_full_support_minutes: 0` |

The ventilator-day counts in DEV-01 and DEV-04 are from the runs of 2026-12-15, before DEV-11.

**Known effect of DEV-03.** Row 1.18 sets `extubated` = 1 on the ventilator day whose date holds the
extubation. A patient extubated soon after midnight can have fewer than 5 ventilated hours that night, so
that date is not a ventilator day. This affects 207 extubated patients with ventilator days. The study team
accepts this (2026-12-29). File 2 still has the extubation time.

The counts in DEV-05, DEV-07 to DEV-10, D-17 to D-19 with their table, D-23 and D-28 to D-44 that are not
repeated in the checks below are from the December 15 to 19 runs with the earlier cohort.

## 2. Open points in the Excel that the code follows

Marked "pending" in the Excel. The code already uses the proposed rule.

| Excel rows | Rule in the code | Waiting for |
|---|---|---|
| P6, C1 | Intubation = IMV with no other device for 15 min | PI and engineer |
| 2.21, C1 | Tracheostomy or trach collar is a transition, not an extubation. The patient stays in the cohort. | PI and engineer |
| 2.20 | `intubation_left_censored` = 1 when no other device is charted before the intubation. 80% on the demo data, 33.2% at Rush in the Excel, so check the definition. | PI and engineer |

Two further points were settled from the Excel: nights where charting stops before 05:00 while the
patient is still ventilated count (P25 asks for IMV charted in the window), and hospitalizations with
IMV charted but no confirmed episode are excluded, because there is no ventilation to follow (DEV-11).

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
| D-24 | An SAT must start before the first ICU ventilation ends, and its 30 minutes must fit before that end. The end is `imv_outcome_time` of step 01: extubation, tracheostomy, death, discharge, or the last ventilator record. | Study team: only the first ventilation is followed. Until 2026-12-29 only extubation and tracheostomy were used. The other outcomes remove 191 primary and 256 modified days, where the drugs stopped less than 30 minutes before the end or after it. |
| D-25 | An SAT must start before midnight; its 30 minutes may run past midnight | The day is a calendar day (1.6), and the interruption itself is real |
| D-26 | A drug is off when its dose is 0 or a stop is charted (study team, 2026-12-29). Modified SAT: this must happen to a sedative that was running, after the threshold, or the day is a primary SAT day. With opioids only there is no sedative zero or stop to find. | The Excel says both "interruption starts after the threshold (primary and modified)" and "includes every primary SAT day". Counting every day with the sedatives off for 30 min, also when none was running, would give 26,750 modified days instead of 21,843. |
| D-27 | Awakening counts a RASS charted later than the interruption, not at the same minute. Follow-up ends at `imv_outcome_time`; only the outcome "died on ventilator" is a competing event. | 1.23 says "after". When the end is not charted (D-45), follow-up ends at the last ventilator record and a later death does not count. |
| D-28 | The Python step no longer makes UpSet plots, confusion-matrix pictures or bootstrap intervals for SAT. The CONSORT shows the failure reasons, and `delivery_concordance_summary.csv` has the counts and point estimates when a site charts SAT delivery. | The R step does the criterion validity with intervals clustered by hospitalization (A2). The old Python intervals ignored that clustering. |
| D-29 | Table 1 covers ventilator days only | The old "Overall" column also counted ICU days without ventilation |
| D-30 | SBT times follow the SAT rules: the switch is charted at or after the moment the 5 hours are reached, before midnight, and not after the first ICU ventilation ends (`imv_outcome_time`). The 2 or 5 minutes may run past midnight. On the ventilator they must fit before that end, as in D-24: later rows only carry its last settings on. A T-piece charted as the device ends the ventilation, and its trial goes on (2026-12-31). On 1,854 eligible days the patient was already on low support at that moment; the 1,643 without a later switch count as not delivered. | Same rules for both trials (D-23 to D-25). |
| D-31 | Replaced by DEV-10 (2026-12-18): a blank pressure support before the switch is skipped. | Study team |
| D-32 | `resp_unstable` and `hemo_unstable` mean that this condition alone did not hold for 5 hours in a row, whatever a vasopressor dose that is not known was. `no_controlled_mode` means that there was no controlled mode or pressure support above 8 in the night before the 5 hours were reached, or in the whole night when they were not. | The Excel names the columns without a definition. |
| D-33 | CPAP = mode pressure support/CPAP with pressure support charted as 0 | CLIF has one category for both. The limits are the same today (8), and a blank pressure support fails, as the Excel says. |
| D-34 | T-piece is read from the device or the mode name. The mode name is carried forward like the pressure support, while device and mode stay the same (2026-12-31; before, the next vital sign ended the trial). **Check at each site.** | The demo data has no T-piece. A site that charts it as a device has a second effect in step 01: after 30 minutes the episode closes as an extubation (P8), although the patient still has the tube. |
| D-35 | Step 04 takes the outcome and the prior-day columns from `sat_day_level.parquet` | They do not depend on the trial, and SOFA is calculated once. Step 04 stops when the two files hold different days. |
| D-36 | D-28 and D-29 also hold for SBT. `code/helper/plots.py` is deleted because nothing uses it. | Same reasons |
| D-37 | Resolved 2026-12-30. Later deaths do not change VFD or survival at day 28. File 2 supplies the common endpoint and separate linked sensitivity. | [Outcome definitions](outcomes.md) |
| D-38 | Delivery columns in File 1 (1.10-1.13) are 0 on days that are not eligible | The Excel format is 0/1; the day-level files hold null there. All proportions count only eligible days, so nothing else changes. |
| D-39 | First-24 h covariates (2.19): from `intubation_time` to 24 h later (`analysis_files.first_hours`). SOFA_24h = worst clifpy SOFA, as SOFA_prior. FiO2_24h and PEEP_24h = medians, vaso_24h = NEE above 0 or a vasopressor at a dose that is not known, sedation_24h = a sedative, opioid or paralytic, as the prior-day columns. | The Excel says only "first-24 h summaries" and "as the matching time-zero covariates". Since DEV-12 the wide table also has the doses from intubation to ICU arrival. |
| D-40 | File 2 has every cohort hospitalization, also the 5,407 without a ventilator day | R profiles and then drops them (`zero_vent_day_profile.csv`), as with the old files. Their proportions are 0 and their means are empty. |
| D-41 | `imv_episode_num` is the episode number of the followed ventilation | Only days of that ventilation are ventilator days (DEV-04), so it is the episode in progress on every day. It is 2 on 18 days of 7 patients whose first episode ended before the ICU (DEV-05). The planned A2 filter "episode 1" would drop them. |
| D-42 | `NEE_prior` stays empty when no vasopressor had been charted yet (38% of ventilator days) | The Excel asks for the median. R sets an empty value to 0, which is right here. `NEE_mean` is the mean over the days with a value. |
| D-43 | Not exported any more: the mapped flowsheet values without `_raw`, the screening counts and `flowsheet_*_attempted`. `site_has_flowsheet_*` is TRUE/FALSE. | Excel 1.15-1.17 ask for the raw text with the `_raw` suffix and the delivery counts only; 1.17d says drop. No R script reads them. TRUE/FALSE is the format in Master Variables. |
| D-44 | Shared file `analysis_files_columns_<site>.csv`: every File 1 and File 2 column with its type and number of empty values | Counts only. Shows at each site which data elements are missing. |
| D-45 | `imv_outcome` and `imv_outcome_time` in `cohort.parquet`: extubated, tracheostomy, died on ventilator, discharged on ventilator, or end not charted. The last one is used when the last ventilator record is more than 24 h before death or discharge (`imv.outcome_max_gap_hours`); the time is then that record. These 977 hospitalizations stay in the cohort (study team, 2026-12-29). | Without it they would count as died or discharged on the ventilator, often days after the last ventilator record. |
| D-46 | Weight for the dose conversion: latest weight at or before the dose; else the first weight later in the same hospitalization; else the latest weight of an earlier hospitalization. A weight more than 365 days before the dose is not used (`medications.weight_fallbacks`, `medications.weight_max_age_days`). Without any weight the conversion fails (DEV-14). | Study team, 2026-12-29. The Excel (P9) gives no order. Done by clifpy. It matters only for doses charted without /kg: 4 rows in the demo data, all with a weight before the dose. |
| D-47 | The analysis plan v8 (SBTSAP_Analysis_Plan_v8.xlsx) decides wherever it and the code differ. Kept from the plan: the flowsheet label (1 = delivery charted, 0 otherwise, on every ventilator day), the rule that FiO2, PEEP or SpO2 not charted passes, and the two-part model for VFD-28. The analyses added in this repository (mean difference in days, landmark cohort, the endpoint shared with Compass, recurrent IMV states) are sensitivities in section 4.7 of `ABTRISE_345_outcomes_c.R`. Decisions of the study team after the plan's date stay as the deviations DEV-01 to DEV-20, each with its way back to the plan's rule. | PI, 2026-12-30. See [outcome definitions](outcomes.md). |
| D-48 | Landmark for the sensitivity analyses at 48 hours (`analysis_files.landmark_hours`); the plan proposes 24 and lists it as open. It stays a sensitivity. | PI, 2026-12-30. A landmark pulls estimates toward no difference and loses power, and a time-dependent regression, which the plan's day-level model is, is the sturdier analysis (Wan 2026). The time is set beforehand on clinical grounds (Dafni 2011): eligibility needs 5 night hours, so a patient intubated after midnight has no opportunity before 24 hours, and only at 48 hours has every patient had one. |
| D-49 | Two death sources are combined and nobody is dropped. An expired discharge is the death, at the discharge time. After a live discharge a recorded death counts, unless it lies before that discharge by more than `death.in_hospital_window_hours` (24), or before the intubation; such a record is ignored. `death_time_conflict` marks these records and every other disagreement beyond the window, for the site to count. | PI, 2026-12-30. Death records are incomplete and disagree between sources (Wang 2026); a composite of sources is closer to the truth than one of them (Curtis 2018). The plan already counts a death within 24 hours of discharge as in-hospital. Before, a hospitalization with a disagreement had no linked endpoint and left the models. |
| D-50 | Site local time comes from Python's `zoneinfo` rules when dates reach 2037 or later (`code/helper/localtime.py`): the calendar day, the night window, the SOFA day and the exposure windows. Earlier dates keep the polars conversion. | 2026-12-31. polars has no daylight saving time from 2100 on (seen in 1.38.1, the locked version, and in 1.44.2), so on the shifted dates of MIMIC the summer night ran from 23:00 to 06:00. Checked on synthetic data: output on real dates is unchanged, and the same data moved by 96 years, to 2114-2121, gives the same nights, flags and outcomes. The source files must hold UTC times written with daylight saving time in effect. A time without a zone in 2037 or later stops step 01 with an error, because clifpy would read it an hour off in summer. MIMIC results made before this need a fresh run from step 01. |
| D-51 | Known limit, not changed: steps 02 to 04 read the night on the local clock. On the two nights a year when the clock changes, the 5 hours of eligibility are 4 or 6 elapsed hours if they span the change. In autumn the repeated hour cannot be told apart. Outcomes, exposure windows and SOFA windows use elapsed time and are not affected. | 2026-12-31. Two nights in 365, and by at most one hour. An exact rule needs the wide table in UTC, which changes every step after it. |
| D-52 | The death used in Analysis 3 is the linked one of D-49, shipped as `days_to_death_linked`. `days_to_death` and `death_flag` stay in File 2 as recorded. `death_in_hosp` follows the same rule: after a live discharge, a death recorded more than 24 hours before it, or before the intubation, is ignored. | Audit of 2026-12-31. Analysis 3 read the recorded time, so a wrong record could give a death before the intubation. `death_in_hosp` had no lower limit, so a death recorded days before a live discharge counted as in-hospital. That also set `imv_outcome` to "died on ventilator". |
| D-53 | R scripts corrected to the text of the plan: live and terminal extubation, death by day 28 and `died_today` (`code/helper/plan.R`); age, sex and CCI in A4 and A5; `death_in_hosp` as the A5 response, any recorded death as its sensitivity; no hospital term in Fine-Gray; cumulative incidence files that hold the curves; the A6 rate for a patient at the site medians; the funnel centered at the pooled rate. | Audit of 2026-12-31. The scripts here are older than plan v8. These points gave a wrong number and had one clear correction in the plan. The rest of the plan is D-54. |
| D-54 | The rest of plan v8 is written in the R scripts. Covariates at time zero, ICU type and multiple imputation in A3 to A6 (`code/helper/plan.R`, `imputation.R`, `models.R`); episode means and complete rows as sensitivities; the A2 sensitivities 2S3 to 2S6, flowsheet coverage and several trials on a day (`code/helper/flowsheet.R`); awakening after an SAT; the files that record each model for pooling. Choices the plan leaves open: 20 imputed copies; mixed neurological and neurosurgical units count as neuro, cardiothoracic units as cardiac, and any type outside the plan's five as other; a 0/1 covariate with fewer than 10 patients in the smaller group is dropped and recorded. Not written: risk-standardized rates in A6 and `derived_qc_daylevel.csv`. | PI, 2026-12-31: the Excel plan is the only specification, no newer scripts exist. The two items left out are marked as undecided or to be revised in the plan. The statistician confirms the open choices. |
| D-55 | Corrections after the Codex review of the R code of D-54. **Data, step 05:** (1) `extubation_day` marks the date of extubation also when the patient died later that day. Analysis 3 uses it with the 12-hour rule. `extubated` keeps the definition 1.18 of the plan, where a death on the same date has priority. (2) `vaso_prior` = any vasopressor on the prior day. R uses it for the 0/1 vasopressor covariate. (3) `{sat,sbt}_screen_done` and `{sat,sbt}_delivery_count` keep a day's screen and its number of delivery times. **R:** (4) a sex other than Female or Male is missing and is imputed. (5) The flowsheet gate asks whether a delivery field was charted on an eligible day, whatever it says. (6) The day after the intubation takes its prior-day values from the time-zero values of the same imputed copy. (7) A 0/1 covariate is dropped and listed when nobody in one of its groups has the event, and in logistic models also when everybody in one group has it. A covariate must be estimable in every copy. (8) A fit counts only when it converged. `glmer` is fitted again with a second optimizer when it reports a problem, and accepted if that one has none or both agree. (9) The patient-only sensitivities of VFD-28 (A4) and ICU stay (A5) use `glm.nb` again, as the plan says, with quasi-Poisson where that fails. | (1) An extubation at 08:00 with death at 23:00 is a live extubation by the 12-hour rule, but 1.18 hid it. (2) `NEE_prior` is the median of the day, which is 0 after a short course. (3) The last text of a day hides an earlier entry. (5) A site that charts only "No" does chart deliveries. (6) Otherwise two values are imputed for one measurement. (7) Its coefficient is infinite. (8) An unconverged estimate is not an estimate. (9) D-54 had replaced them by mistake. The statistician confirms (6) to (8). |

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

- Doses charted before the followed time (the earlier of ICU arrival and intubation) are not used. An
  infusion already running then appears with its first charting after it. This touches 161 ventilator days.
- 2 ventilator days have no rows in the wide table on their date because nothing is charted after midnight.
  Steps 03 and 04 must start from `cohort_days.parquet` so these days are not lost.

### Step 03 check

SAT-eligible days 46,996 of 83,531 ventilator days; primary SAT 17,314 (36.8%); modified 21,843 (46.5%).
Eligibility and delivery were calculated a second time, row by row in plain Python, for 1,500 random
hospitalizations (5,737 ventilator days, 3,278 eligible). All flags and times agreed.

On 3,429 eligible days everything was stopped but not held for 30 minutes on the ventilator; on
1,698 of them the patient was extubated that day. The Excel rule (1.10) does not count them.

### Step 04 check

SBT-eligible days 31,867 of 83,531 ventilator days; primary SBT (2 min) 13,839 (43.4%); 5 min 13,826.
Eligibility, delivery and the failure reason were calculated a second time, row by row in plain Python,
for 1,500 random hospitalizations (5,731 ventilator days, 2,180 eligible, 959 primary SBTs). All flags and times agreed.

The 2-minute and 5-minute definitions differ on 13 days only, so the 5-minute sensitivity analysis will
show almost the same result.

Against the SBT flowsheet (`sbt_delivery_pass_fail`, 31,867 eligible days): sensitivity 0.66,
specificity 0.68, kappa 0.32. The demo data is synthetic, so this only shows that the table works.

### Step 05 check

File 1: 83,531 rows (every ventilator day), 51 columns. File 2: 27,709 rows (every cohort hospitalization),
47 columns. Every column of 1.1-1.26 and 2.1-2.22 is there except 1.17d (Excel: drop). The sums match
steps 03 and 04: SAT-eligible 46,996, primary SAT 17,314, modified 21,843, SBT-eligible 31,867, SBT 2 min
13,839, 5 min 13,826. Ventilator days start at 1 without gaps. One row is outside the R impossible-value
ranges (PEEP_prior 60, limit 30), so R flags it.

Historical check of the superseded calendar-day endpoint.

`VFD_28` was counted a second time from the charted IMV rows only. Of 14,480 extubated survivors, 13,969 are
equal and 473 differ by one day (probably a ventilation that ended after midnight, with the last IMV row before it).
The other 38 differ more, probably because a charted row is not needed on every ventilated day (patients who left
on the ventilator, long gaps between rows).

The R scripts in this repository are the version before the v8 update: they read none of the new
columns. Every column they read is in the new files.

## 4. Keeping this up to date

After a code change run `uv run python code/helper/sync_docs.py`. It refreshes the line numbers in the
YAML comments and in the crosswalk. A test fails when they are out of date.
