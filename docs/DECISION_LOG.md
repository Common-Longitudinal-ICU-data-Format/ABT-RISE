# ABT-RISE decision log (analysis plan v8 rework)

Scope so far: step 01 (cohort) and step 02 (wide table). Steps 03-05 are not reworked yet.

The Excel files are the reference: `ABTRISE_engineer_handoff_v8.xlsx` (IDs such as P8, 1.18, C1)
and `SBTSAP_Analysis_Plan_v8.xlsx`. The code follows them unless a deviation is listed in section 1.
Line numbers for every row are in `variable_crosswalk.csv`. All counts are from the synthetic
MIMIC demo data, run of 2026-12-15.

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
| DEV-09 | P26, P29, 1.8, 1.9, C6 | SAT and SBT eligible after 6 continuous hours in the night window | 5 continuous hours for both. Set in the YAML; steps 03 and 04 do not read it yet. | Study team, 2026-12-15; the Excel will be updated. The window is now 7 h long (DEV-01). | Not measured yet | `sat.eligibility_hours: 6`, `sbt.eligibility_hours: 6` |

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

## 4. Keeping this up to date

After a code change run `uv run python code/helper/sync_docs.py`. It refreshes the line numbers in the
YAML comments and in the crosswalk. A test fails when they are out of date.
