# ABT-RISE

Awakening & Breathing Trial Rule-based ICU Signature from EHR. A federated study of the [CLIF consortium](https://clif-icu.com). Coordinating center: Rush University Medical Center.

> [!IMPORTANT]
> **Sites: wait for the message of the coordinating center before you run this version.** Then make a [fresh clone](#1-get-the-code) and start from step 01. Results of earlier versions cannot be pooled with this one. The [changelog](CHANGELOG.md) lists the versions.

Status: the code is tested on made-up and synthetic data. No model has been fitted on the data of a site yet.

Definitions version: `2027-01-01-rules-9`. See [When the version changes](#when-the-version-changes).

## What to read first

| You are | Read first | Then |
|---|---|---|
| A site analyst who runs the code | This page: [the required tables](#required-clif-tables-and-fields), [the five steps](#detailed-instructions-for-running-the-project) and [If something goes wrong](#if-something-goes-wrong) | The [changelog](CHANGELOG.md), for the version you run |
| A clinical co-author | [Decisions for review](docs/decisions-for-review.md), sections 1 and 2 | [Reporting](docs/reporting.md) and [outcome definitions](docs/outcomes.md). The [decision log](docs/DECISION_LOG.md), to look up one decision by its ID, such as `D-73` |
| A data scientist | [Decisions for review](docs/decisions-for-review.md), section 3 | [Changes in Python](docs/changes-python.md), part C, and [Contributing](CONTRIBUTING.md) |
| A statistician | [Decisions for review](docs/decisions-for-review.md), section 4 | [Changes in R](docs/changes-r.md), sections 1.0, 2.2 and 2.9 to 2.13, [Outcome definitions](docs/outcomes.md) and [Reporting](docs/reporting.md) |

## CLIF VERSION

2.1

The code also maps the CLIF 3.0 names of the categories it uses to the 2.1 names (`vocabulary` in [`config/abtrise_params.yaml`](config/abtrise_params.yaml)). Upper and lower case do not matter in the categories that the rules use.

## Objective

Validate a rule-based algorithm that finds spontaneous awakening trials (SAT) and spontaneous breathing trials (SBT) in routine ICU data. Each site runs the same code on its own data and shares only aggregate files.

The paper validates this EHR signature and moves away from the human flowsheet as a gold standard. The flowsheet is an imperfect reference standard: Analysis 2 reports how far the signature agrees with it. The outcome models of Analyses 3 to 5 are there to show that patients who get a trial that the signature detects have the better outcomes that the SAT and SBT trials showed. Extubation and ventilator-free days are the main known effects, and mortality is a secondary outcome. [Reporting](docs/reporting.md) says what kind of study this is and what it claims.

| Analysis | Question |
|---|---|
| A2, criterion validity | Does the algorithm agree with the trials that nurses chart in the flowsheet? |
| A3, time to extubation | Are trial days followed by earlier extubation? |
| A4, ventilator-free days | Are trials associated with survival and ventilator-free days at 28 days? |
| A5, ICU stay and mortality | Are trials associated with the index ICU admission length of stay (LOS) and mortality? |
| A6, benchmarking | How much do hospitals differ in delivery, and does the algorithm rank them as the flowsheet does? |

## Documentation

| Document | Read it for |
|---|---|
| [Outcome definitions](docs/outcomes.md) | How survival, ventilator-free days, the outcome of Analysis 3 and the sensitivity definitions S1 to S14 are calculated, and what the outcome models are for |
| [Reporting](docs/reporting.md) | What kind of study this is and what it claims, the reporting guidelines the paper follows, where the code produces what each section of the paper reports, and what is not yet in the code or the plan |
| [Decisions for review](docs/decisions-for-review.md) | **Start here to review.** Each clinical decision with its evidence and the team meeting that agreed it, what the PI decided alone, and what each reviewer should check |
| [Decision log](docs/DECISION_LOG.md) | Every decision of the study, and every departure from the analysis plan, with its reason |
| [Variable crosswalk](docs/variable_crosswalk.csv) | Each variable of the analysis plan, its column and the line of code that makes it |
| [Changes in Python](docs/changes-python.md), [changes in R](docs/changes-r.md) | What changed in the code since December 2026, and why |
| [Changelog](CHANGELOG.md) | The versions of the definitions, and which results can be pooled |
| [Coordinating center](code/coordinating/README.md) | How the folders of the sites are checked and combined, and the statistical choices that wait for the statistician. A draft |
| [Contributing](CONTRIBUTING.md) | How to change the code, and how to run the tests |

## Required CLIF tables and fields

See the [CLIF data dictionary](https://clif-icu.com/data-dictionary/data-dictionary-2.1.0) and the [ETL guide](https://clif-icu.com/etl-guide) for how to build the tables.

- Put all nine tables in one folder, as `clif_<table>.parquet` or `clif_<table>.csv`. Example: `clif_vitals.parquet`.
- A missing **required** column stops the run and is named in the error.
- A missing **optional** column is filled with blanks and listed in `data_element_audit_<site>.csv`. The run goes on, but rules that need it find less. Please map as many as you can.
- A row without its time (`recorded_dttm`, `admin_dttm`, `lab_result_dttm`, `in_dttm`) is left out. `pct_of_rows` of that column in the audit file shows how many rows have a time.

| Table | Required | Optional | Used for |
|---|---|---|---|
| `patient` | `patient_id`, `death_dttm` | `sex_category`, `race_category`, `ethnicity_category`, `language_category` | Deaths, Table 1 |
| `hospitalization` | `patient_id`, `hospitalization_id`, `admission_dttm`, `discharge_dttm`, `age_at_admission`, `discharge_category` | none | Cohort, outcomes |
| `adt` | `hospitalization_id`, `in_dttm`, `out_dttm`, `location_category` | `hospital_id`, `hospital_type`, `location_type` | ICU stays, hospital, ICU type |
| `respiratory_support` | `hospitalization_id`, `recorded_dttm`, `device_category` | `device_name`, `mode_name`, `mode_category`, `tracheostomy`, `fio2_set`, `lpm_set`, `peep_set`, `tidal_volume_set`, `resp_rate_set`, `resp_rate_obs`, `pressure_support_set`, `peak_inspiratory_pressure_set` | Ventilation, SBT |
| `vitals` | `hospitalization_id`, `recorded_dttm`, `vital_category`, `vital_value` | none | SBT eligibility, SOFA, dose weights |
| `labs` | `hospitalization_id`, `lab_result_dttm`, `lab_category`, `lab_value`, `lab_value_numeric` | none | SOFA |
| `medication_admin_continuous` | `hospitalization_id`, `admin_dttm`, `med_category`, `med_dose`, `med_dose_unit` | `mar_action_category` | SAT, vasopressor dose, SOFA |
| `patient_assessments` | `hospitalization_id`, `recorded_dttm`, `assessment_category` | `assessment_name`, `numerical_value`, `categorical_value`, `text_value` | SAT and SBT flowsheets, RASS, GCS |
| `hospital_diagnosis` | `hospitalization_id`, `diagnosis_code`, `diagnosis_code_format` | none | Charlson index |

Optional columns that matter most:

- SBT rules: `mode_category`, `pressure_support_set`, `peep_set`, `fio2_set`. Without `peep_set` or `fio2_set`, no day can be SBT-eligible.
- SAT rules: `mar_action_category`. It carries the charted stop of an infusion. A charted dose of 0 also counts as a stop.
- Cohort: `tracheostomy`. Without it, a tracheostomy is seen only when a trach collar is charted.
- Benchmarking (A6): `hospital_id`, at a site with more than one hospital.

### Category values

CLIF 3.0 names are in parentheses where they differ by more than case, spaces or underscores.

| Column | Values used |
|---|---|
| `location_category` | `icu`, `procedural`. Other values describe where a patient was intubated or went next. |
| `location_type` | ICU types: `medical_icu`, `surgical_icu`, `general_icu`, `neuro_icu`, `mixed_neuro_icu`, `neurosurgical_icu`, `cardiac_icu`, `mixed_cardiothoracic_icu`, `cardiothoracic_surgical_icu`. Any other value counts as "other". |
| `discharge_category` | The rules use `Expired`, `Hospice` and `Acute Care Hospital` (`acute_care_hosp`). The 28-day outcomes need a CLIF name in every row. Besides these three: `Home`, `Skilled Nursing Facility (SNF)` (`snf`), `Acute Inpatient Rehab Facility` (`acute_ip_rehab`), `Long Term Care Hospital (LTACH)` (`ltach`), `Group Home`, `Chemical Dependency`, `Against Medical Advice (AMA)` (`ama`), `Assisted Living`, `Psychiatric Hospital` (`mental_health_hosp`), `Shelter`, `Jail`, `Other`. A hospitalization with another value, or with none, gets no 28-day outcome. Step 05 prints such values. |
| `device_category` | `IMV`, `Trach Collar`, and `t_piece` in CLIF 3.0. `Other`, and a trach collar without a charted tracheostomy, are skipped: the device before goes on. The remaining devices show what followed extubation. |
| `mode_category` | Full support: `Assist Control-Volume Control` (`acvc`), `Pressure Control`, `Pressure-Regulated Volume Control` (`prvc`), `SIMV`, `Volume Support`, and `aprv`, which only CLIF 3.0 has. Trial: `Pressure Support/CPAP` (`ps_or_cpap`), and `Blow by`, which is read as a T-piece on a ventilator. `Other`: the support and the PEEP are not known. |
| `mode_name` | Only to find a T-piece: `t-piece`, `tpiece`, `t piece`, `t_piece` |
| `vital_category` | `spo2`, `map`, `weight_kg`, `height_cm` |
| `lab_category` | `creatinine`, `platelet_count`, `po2_arterial`, `bilirubin_total` (`bilirubin`) |
| `med_category`, sedatives | `propofol`, `lorazepam`, `midazolam`, `ketamine`, `dexmedetomidine` |
| `med_category`, opioids | `fentanyl`, `morphine`, `hydromorphone` |
| `med_category`, paralytics | `cisatracurium`, `vecuronium`, `rocuronium` |
| `med_category`, vasoactives | `norepinephrine`, `epinephrine`, `phenylephrine`, `angiotensin` (`angiotensin_ii`), `vasopressin`, `dopamine`, `dobutamine`, `milrinone`, `isoproterenol` |
| `mar_action_category` | `stop` |
| `assessment_category`, flowsheets | `sat_screen_pass_fail`, `sat_screen_performed`, `sat_delivery_pass_fail`, `sat_delivery_performed`, `sbt_screen_pass_fail`, `sbt_screen_performed`, `sbt_delivery_pass_fail`, `sbt_delivery_performed` |
| `assessment_category`, scores | `RASS`, `gcs_total` |
| `diagnosis_code_format` | `ICD10CM`. Common spellings such as `ICD-10-CM` and `icd10` also work. A site with ICD-9 codes only stops in step 01. |

A site without SAT or SBT flowsheets can still take part. It has no flowsheet to compare with, so Analysis 2 is skipped. That is expected and is not an error. The other analyses run.

The comparison with the flowsheet uses a hospital's year only when at least 10% of its hospitalizations have a SAT (or SBT) flowsheet field charted on a ventilator day. `<site>_flowsheet_documented_years.csv` in `diagnostics/` shows which years that leaves.

## Cohort identification

The unit is the hospitalization. A hospitalization must pass every rule below. It is counted at the first rule it fails, in this order. `consort_cohort_<site>.png` shows how many hospitalizations each rule removes.

1. Age 18 years or older at admission.
2. Admitted in 2018 to 2024 and discharged by the end of 2024.
3. An ICU stay with an end time. Procedural areas between ICU rows belong to the same stay.
4. No tracheostomy and no trach collar in the first 24 hours of the admission.
5. Invasive ventilation during an ICU stay.
6. A ventilation that lasted at least 15 minutes before another device or a tracheostomy. The study follows the first ICU ventilation only, from intubation to extubation, tracheostomy, death or discharge on the ventilator.
7. At least 6 hours in a row in one ICU stay during that ventilation.
8. No extubation outside the ICU. A patient who died, had a tracheostomy or was still ventilated elsewhere stays in.

### Main definitions

| Term | Rule |
|---|---|
| Ventilator day | The followed ventilation covers at least 5 hours of the night, 22:00 to 05:00, and is still on at 05:00. Outcomes of the day are counted from 05:00 to 05:00 the next morning. |
| Running infusion | A dose above 0 counts as running for 12 hours after its last entry. This limit is final, and 6 hours is the sensitivity S13. After that the entries have ended: the infusion no longer counts as running, and nobody charted when it stopped. That is never read as a stop for an SAT. |
| SAT-eligible | For 6 hours in a row in that night: ventilated, on a continuous sedative or opioid, and no paralytic. Dexmedetomidine alone does not make a day eligible. When the entries of a paralytic end without a charted stop, eligibility is "unknown". |
| SAT delivered, primary | After the 6 hours are complete, all sedatives and opioids are stopped and stay off for at least 30 minutes on the ventilator. The stop must be charted. Ketamine must be off too. Dexmedetomidine may keep running. |
| SAT delivered, modified | The same, but opioids may keep running. |
| SBT-eligible | For 6 hours in a row in that night: ventilated, no paralytic, FiO2 at most 0.5, PEEP at most 8 (APRV never passes), SpO2 at least 88% and vasopressor dose at most 0.2 mcg/kg/min of norepinephrine equivalents. Also at least 60 unbroken minutes of full support before the 6 hours are complete, and not already on low support at that moment. |
| SBT initiation, primary | After the 6 hours are complete, a switch to low support that lasts at least 2 minutes, right after at least 60 unbroken minutes of full support. Results for 5 and 30 minutes are reported beside it. |
| Full support | A controlled mode, volume support, APRV, pressure support above 8, or the pressure support mode with a PEEP above 8. |
| Low support | Pressure support at most 8 with PEEP at most 8, CPAP at most 8, or a T-piece, also when CLIF 2.1 records it as the mode Blow by on a ventilator. The pressure support/CPAP mode with no pressure support charted counts as CPAP, unless pressure support above 8 is charted next in the same stretch. |
| Vasopressor dose without /kg | Converted with a weight of the patient, of any date: the latest weight at or before the dose, else the first later weight of the same hospitalization, else a weight of another hospitalization. A patient without any weight gets the median weight of the cohort at the site, of the same sex where sex is charted. |
| Not known | FiO2, PEEP or SpO2 never charted, the mode Other (its support and PEEP cannot be read), a vasopressor at an unknown dose, or a paralytic whose entries ended without a charted stop: SBT eligibility is "unknown". An unknown day is a third group: it is left out of the eligible days, and is not reported as ineligible. |
| Awakening | Within 4 hours after the first primary SAT of a day: awake on the ventilator (RASS 0 or higher), extubated before waking up was charted, or not awake. |
| First extubation, the outcome of Analysis 3 | The first extubation in the study hospital within 28 days, unless death or a discharge to hospice follows within 48 hours. Death, a discharge to hospice on the ventilator, a tracheostomy and leaving the hospital on the ventilator are competing events. |
| Survival and ventilator-free days at 28 days | Counted from intubation. A discharge to hospice within 28 days counts as a death. |

Every threshold and list is in [`config/abtrise_params.yaml`](config/abtrise_params.yaml), with its reason in a `# Why:` comment above it. **Do not change this file at a site.** All sites must use the same values, and each run records them.

### Sensitivity definitions

Fourteen other definitions of the trials, S1 to S14, run beside the main ones. Each changes one thing. The run makes all of them: a site sets nothing. [Outcome definitions](docs/outcomes.md) gives the column of each and the analyses that use it.

| Label | What changes |
|---|---|
| S1 | SAT: sedatives off, opioids not considered (the modified SAT) |
| S2 | SBT of 5 minutes |
| S3 | SAT: dexmedetomidine must stop like every other sedative, and alone it makes a day eligible |
| S4 | SBT of 30 minutes |
| S5 | 5 hours of eligibility instead of 6, both trials |
| S6 | S1 on days with a sedative running in the night |
| S7 | SBT: a setting that was never charted passes |
| S8 | SAT: an extubation within 30 minutes after the stop counts as delivered. A rate only, no model |
| S9 | A paralytic without a charted stop counts as off 24 hours after its last entry, both trials |
| S10 | SBT: a trial needs a PEEP of at most 5, also on CPAP, or a T-piece. The eligible days are those of the main rule |
| S11 | SBT: the night needs a PEEP of at most 5 in place of 8. The trial is that of the main rule |
| S12 | The six eligible hours of the night are added up, both trials. The main rule needs them in a row |
| S13 | Every running dose, of every drug, is carried for 6 hours without a newer entry, both trials. The main rule carries it for 12 hours |
| S14 | SBT: a vasopressor limit of 0.1 mcg/kg/min of norepinephrine equivalents in place of 0.2 |

## Expected results

Two folders appear in the project folder. Git ignores both.

| Folder | Content | Share? |
|---|---|---|
| `output_phi/` | Row-level data: one row per patient, per day or per charted time. The working files of the steps, such as `wide_dataset.parquet` and `wide_dataset_carry_6h.parquet` of step 02, and File 1 and File 2 in `output_phi/analysis/`. Also the **full results** in `output_phi/results/`, with every table, figure and small count, for your own use, and those of earlier runs in `output_phi/earlier_results/` | **Never.** It must not leave your site |
| `output_to_share/` | Aggregate tables and model results, made by the last step from the full results. Counts of 1 to 10 are hidden | Yes, after [your check](#5-check-and-share-the-results) |

An empty cell in `output_to_share/` is a number that was hidden. `NA` is one that was never known. Pictures (except the four flow diagrams) and the text versions of Table 1 stay in `output_phi/results/`, because their numbers cannot be hidden.

In the file names, `<site>` is your `site_name`. Steps 01 to 05 write these files to `output_phi/results/`:

| Files | Step | Content |
|---|---|---|
| `consort_cohort_<site>`, `consort_vent_days_<site>` (`.json`, `.png`) | 01 | Flow diagrams of the cohort and of the ventilator days |
| `data_element_audit_<site>.csv` | 01 | Which columns and categories your site has |
| `flowsheet_charting_matrix_<site>.csv`, `sat_sbt_assessment_category_name_counts.csv` | 01 | What your SAT and SBT flowsheets hold |
| `dose_conversion_counts_<site>.csv`, `medication_units_<site>.csv` | 01 | Medication checks: units, and doses that could not be converted. In the first file, `n_rows_median_weight` and `n_hospitalizations_median_weight` count the doses and hospitalizations converted with the median weight of the site, because the patient has no weight |
| `diagnosis_code_formats_<site>.csv` | 01 | Diagnosis formats |
| `export_metadata_<site>.json` | 01 | Code version, definitions version, settings and run time |
| `dose_entry_gaps_<site>.csv` | 02 | How long running doses go without a newer entry |
| `consort_sat_days_<site>` (`.json`, `.png`) | 03 | Flow diagram of the SAT days |
| `sat_standard/`: `table1.csv`, `table1.json`, `sat_stats_<site>.csv`, `delivery_concordance_summary.csv` | 03 | Table 1 over ventilator days, rates per hospital and agreement with the flowsheet. The agreement file is written only when the site charts SAT delivery |
| `sat_standard/sat_eligibility_hours_<site>.csv` | 03 | Ventilator days that are SAT-eligible with the six hours in a row, with the six hours added up (S12), or with both, and the reason for which the main rule does not count a day |
| `consort_sbt_days_<site>` (`.json`, `.png`) | 04 | Flow diagram of the SBT days |
| `sbt_both_stabilities/`: `table1.csv`, `table1.json`, `sbt_stats_<site>.csv`, `delivery_concordance_summary.csv` | 04 | The same for the SBT |
| `sbt_both_stabilities/sbt_eligibility_hours_<site>.csv` | 04 | The same count as for the SAT, for the SBT |
| `sbt_both_stabilities/sbt_rule_counts_<site>.csv` | 04 | The days and hospitalizations that each rule for the modes and the PEEP moves |
| `sbt_both_stabilities/sbt_started_trials_<site>.csv` | 04 | Per hospital, the SBTs that started (2 minutes), by how they went on: held 30 minutes, ended with the ventilation before 30 minutes, or started, not sustained to 30 minutes. No trial is called "failed" |
| `a3_endings_<site>.csv` | 05 | How the first ventilation ended, for the main rule and for 7 days, with and without an SBT (Analysis 3) |
| `a3_death_records_<site>.csv` | 05 | The limits of the death records: whether the site sees deaths after a discharge |
| `a3_trials_followed_<site>.csv` | 05 | Trials of the rules, trials found only by the mode Blow by, and flowsheet trials: how many were followed within 48 hours by death or a discharge to hospice |
| `a3_reintubation_<site>.csv` | 05 | Reintubation after the first extubation, in three groups. A table, no model |
| `before_eligibility_<site>.csv` | 05 | What happened before a patient was first eligible for an SAT or SBT |
| `analysis_files_columns_<site>.csv` | 05 | Every column of File 1 and File 2, and how often it is empty |

Step 06, the R analysis, writes these folders. Every file name there starts with `<site>_`.

| Folder | Content |
|---|---|
| `diagnostics/` | Table 1, missing data, exclusions, delivery rates per hospital, model records (`model_specs`, `covariate_checks`, `model_vcov`), `session_info` and `<site>_flowsheet_documented_years.csv` |
| `A2_criterion/`, `A3_tte_outcomes/`, `A4_VFD_outcomes/`, `A5_mort_outcomes/`, `A6_benchmark_outcomes/` | `models/`, `tables/` and `figures/` of each analysis. `tables/` can be empty. `A2_criterion/` has no results at a site without flowsheets |

## Detailed instructions for running the project

The steps are the same on Linux, macOS and Windows. Where a command differs, both forms are given. You need:

- [Git](https://git-scm.com/downloads).
- [uv](https://docs.astral.sh/uv/getting-started/installation/). It installs Python 3.12 and all Python packages for you.
- [R](https://cran.r-project.org/) 4.2 or newer.
- Internet access for the first run.
- A computer that is approved for your patient data.

### 1. Get the code

Use a new folder, also when you ran an earlier version. Old results then cannot mix with new ones.

```
git clone https://github.com/Common-Longitudinal-ICU-data-Format/ABT-RISE.git
cd ABT-RISE
```

Do not use "Download ZIP". The run records the code version from Git. Without Git the code still runs, but `git_commit` in `export_metadata_<site>.json` is empty.

### 2. Configure your site

Copy the template.

macOS or Linux:

```bash
cp clif_config_template.json clif_config.json
```

Windows (PowerShell):

```powershell
Copy-Item clif_config_template.json clif_config.json
```

Edit `clif_config.json`. Git ignores this file.

| Setting | What to enter |
|---|---|
| `site_name` | Short name of your site, without spaces or slashes. It becomes part of the file names. |
| `data_directory` | Full path of the folder with your CLIF tables. On Windows, use forward slashes: `"C:/CLIF/tables"`. |
| `filetype` | `parquet` or `csv` |
| `timezone` | Time zone of your hospital, such as `US/Central`. The run stops without it. |
| `abtrise_input_dir` | Leave it as it is. R reads File 1 and File 2 there. |
| `sofa_batch_size` | Hospitalizations per SOFA batch. Leave it at `10000`, and use a lower number if step 02b runs out of memory. The results do not change. |

**Two data sets, such as your own and MIMIC.** Clone the repository once for each, in two folders. Each clone has its own `clif_config.json` and its own output folders, so nothing mixes. For MIMIC, `site_name` must be `mimic`: the code then expects its shifted years.

### 3. Set up the environment

**Python.** Install uv once:

```bash
# macOS or Linux
curl -LsSf https://astral.sh/uv/install.sh | sh
```

```powershell
# Windows
powershell -ExecutionPolicy ByPass -c "irm https://astral.sh/uv/install.ps1 | iex"
```

Open a new terminal in the project folder and run:

```
uv sync
```

`uv.lock` fixes the version of every Python package.

**R, with the exact package versions of the study (recommended).** `renv.lock` lists them. It was made with R 4.6.2. Run this once in the project folder. It fills the folder `r-library/`, which the R scripts then use. Your own R library does not change.

```
Rscript --vanilla code/restore_r_packages.R
```

**R, with your own packages.** Without `r-library/`, the first run installs only the packages that are missing, in their current versions. To install them yourself, for example before you go offline, run this in R:

```r
install.packages(c("here", "jsonlite", "arrow", "dplyr", "tidyr", "stringr",
                   "ggplot2", "patchwork", "readr", "lme4", "glmmTMB",
                   "survival", "tidycmprsk", "epiR", "blandr", "mice", "sandwich",
                   "broom", "broom.mixed", "purrr", "scales", "forcats", "flextable"))
```

On Linux, R may build packages from source. That needs compilers and takes longer. The package `epiR` needs `sf`, and `sf` needs the system libraries GDAL, GEOS, PROJ and udunits.

Check that the terminal finds R:

```
Rscript --version
```

If Windows does not find it, add R to the path of this PowerShell window, with your own version number:

```powershell
$env:Path += ";C:\Program Files\R\R-4.5.1\bin"
```

**Check the installation (optional).** Run the tests in the project folder. They use made-up patients only and read no site data. They need no `clif_config.json`.

macOS or Linux:

```bash
uv run pytest
R_LIBS="$PWD/r-library" Rscript --vanilla tests/test_outcomes.R
R_LIBS="$PWD/r-library" Rscript --vanilla tests/test_models.R
```

Windows (PowerShell):

```powershell
uv run pytest
$env:R_LIBS = "$PWD\r-library"
Rscript --vanilla tests/test_outcomes.R
Rscript --vanilla tests/test_models.R
```

`R_LIBS` makes the R tests use the packages in `r-library/`. Leave it out if you use your own packages.

### 4. Run

macOS or Linux:

```bash
./run_all.sh
```

Windows (PowerShell). The first line allows scripts in this window only:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\run_all.ps1
```

The script runs eight steps. After a step fails, it skips the steps that follow:

| Step | Script | What it does |
|---|---|---|
| 01 | `code/01_cohort.py` | Cohort, ventilation episodes, ventilator days, cleaned tables |
| 02 | `code/02_wide_dataset.py` | One table with all data, one row per charted time. A second table, `output_phi/wide_dataset_carry_6h.parquet`, is the same with every running dose carried for 6 hours, for the sensitivity S13 |
| 02b | `code/02b_sofa.py` | Worst SOFA score of each ICU day and of the first 24 hours after intubation |
| 03 | `code/03_sat.py` | SAT eligibility and delivery |
| 04 | `code/04_sbt_both.py` | SBT eligibility and delivery |
| 05 | `code/05_analysis_dataset.py` | File 1 (one row per ventilator day) and File 2 (one row per hospitalization) |
| 06 | `code/ABTRISE_run_all.R` | Analyses A2 to A6 |
| 07 | `code/07_share.py` | The folder to share, `output_to_share/`, from the full results. It hides small counts and prints in which files |

A complete run ends with `Passed: 8 / 8`. The console output is also saved as `run_log_<date>_<time>.log` in the project folder.

**Run time.** The R step fills gaps in covariates 20 times and fits most models 20 times. On macOS and Linux the script chooses how many of these fits run at the same time from the machine: its physical cores less one, and at most one for every 2 GB of memory. It prints the number after the gaps are filled, as `Copies fitted at the same time`. To set it yourself, for example on a shared server, set `ABTRISE_CORES` before the run: `ABTRISE_CORES=4 ./run_all.sh`. Windows always uses one, whatever `ABTRISE_CORES` says. A large site should plan for hours, and longer on Windows.

**macOS, Linux and Windows.** The code runs on all three. The automated tests run the Python code and the R tests on all three: the R tests use the package versions of `renv.lock` on Linux, and the current packages on macOS and Windows.

- Windows cannot start several R processes from one, so the models run on one core there.
- On a Mac, if the models stop responding inside RStudio, run `Sys.setenv(ABTRISE_CORES = "1")` before `source()`, or run `Rscript --vanilla code/ABTRISE_run_all.R` in the Terminal. Several R processes and a graphical session do not always go together.

**One step again.** Run the step that failed, then every step after it:

```
uv run python code/03_sat.py
uv run python code/04_sbt_both.py
uv run python code/05_analysis_dataset.py
Rscript --vanilla code/ABTRISE_run_all.R
uv run python code/07_share.py
```

**R in RStudio.** If the terminal cannot find `Rscript`, the script reports `Passed: 6 / 8`. Start a new R session in RStudio and run, with your own path:

```r
setwd("/path/to/ABT-RISE")
source("code/ABTRISE_run_all.R")
```

Then make the folder to share, in the terminal: `uv run python code/07_share.py`.

### 5. Check and share the results

> [!WARNING]
> **The last step hides counts of 1 to 10 in each table, and a second count where a total would give one back.** CLIF asks for at least 10 patients behind every shared number. Two tables together can still give a small count back. The study accepts this: the folder goes to the coordinating center only, which censors small counts before anything is published (D-98). The step does not know the rules of your site. Look through the folder before it leaves, and remove what your site does not allow.

1. Confirm that all eight steps passed. Without that there is no `output_to_share/`.
2. In `output_phi/results/`, look at `consort_cohort_<site>.png` and at Table 1 in `diagnostics/`. Do the numbers fit your ICUs?
3. Open `data_element_audit_<site>.csv`. Is something missing that your site does chart?
4. Look at the files that show how your data meet the rules:
   - `dose_entry_gaps_<site>.csv`: a large `share_over_12h` means that many running doses end without a charted stop
   - `diagnosis_code_formats_<site>.csv`: which diagnosis formats your site has
   - `analysis_files_columns_<site>.csv`: columns that are empty
   - the flow diagrams of the SAT and SBT days: how many days are "Not known"
5. In `output_to_share/`, check for data that could identify a patient:
   - a number that your site would not share, or one that two files together give away
   - names or comments among the charted values in `flowsheet_charting_matrix_<site>.csv`, and local flowsheet names in `sat_sbt_assessment_category_name_counts.csv`
   - hospital names in `hospital_id`, if your site does not share them
6. If your site's rules ask for more, tell the coordinating center before you change a file. A changed file no longer has the checksum of your run, and the coordinating center sets it aside.
7. Copy `output_to_share/`, name the copy `<site>_<date>`, and send the whole folder to the coordinating center by the route it gives you. Some file names do not hold the site name, so the folder name matters.

Never send `output_phi/`, also not its `results/` folder, `clif_config.json`, or any patient-level file. Keep the run log at your site: it prints counts too.

### 6. Only when the coordinating center asks: the second round

After all sites have run, the coordinating center may send you a small file, `global_coefficients.csv`. With it, all hospitals of the study are compared in the same way. It takes a few minutes and uses the files that your first run left in `output_phi/`. So **keep that folder until the study ends, and do not run step 01 again in between.**

```
Rscript --vanilla code/ABTRISE_second_round.R /path/to/global_coefficients.csv
uv run python code/08_share_second_round.py
```

Look through `output_to_share_second_round/` and send it. It holds one small table: for each hospital the eligible days, the trials and the expected rate, with counts of 1 to 10 hidden.

## When the version changes

The version of the definitions is `definitions_version` in [`config/abtrise_params.yaml`](config/abtrise_params.yaml). This code has `2027-01-01-rules-9`. The [changelog](CHANGELOG.md) says what each version holds. Your run writes its version to `export_metadata_<site>.json`.

When the coordinating center announces a new version:

1. Make a fresh clone in a new folder ([step 1](#1-get-the-code)). Copy your `clif_config.json` into it, and compare it with the new `clif_config_template.json` for new settings.
2. Run everything again from step 01, then R. `./run_all.sh` or `.\run_all.ps1` does this.
3. Share the new `output_to_share/` as a whole.

Never mix files of two versions:

- Do not copy files from an old `output_phi/` or `output_to_share/` into the new folder, and do not add old files to what you share.
- If you use the old folder again, step 01 empties `output_to_share/` and moves the old results to `output_phi/earlier_results/`.
- The code refuses working files of another version. A Python step stops with `Not made with definitions version ...` when a file it reads is of another version. R stops with `was not made with definitions version ...` and does not read such a File 1 or File 2.
- Results of two versions cannot be pooled.

## Reproducibility

- **Definitions.** Every threshold and list is in `config/abtrise_params.yaml`, under one version number. Each step, and R, stops when a file was made with another version.
- **Software.** `uv.lock` fixes the Python packages and `renv.lock` the R packages.
- **Record of a run.** `export_metadata_<site>.json` holds the Git commit, the version and a checksum of the settings. The `session_info` files in `diagnostics/` hold the R version and packages. Each fitted model is described in the `model_specs` files.
- **Random numbers.** The bootstrap and the imputation use fixed seeds.
- **Tests.** Every pull request runs the Python and R tests on made-up data. They show that the code follows the rules. They do not show that the rules find real trials: that is the question of the study.

For the paper, cite the Git commit that all sites ran.

## If something goes wrong

Find the message in the console or in the run log. Fix the cause, then run that step and every step after it ([One step again](#4-run)).

| Message or problem | What to do |
|---|---|
| `uv not found on PATH` | Install uv ([step 3](#3-set-up-the-environment)) and open a new terminal. |
| `uv sync failed, so no step was run` | uv could not install the Python packages. Check the internet access of the computer, then run again. |
| `clif_config.json not found` | Do [step 2](#2-configure-your-site). The file belongs in the project folder, not in `config/`. |
| `KeyError: 'timezone'` | The time zone is missing in `clif_config.json`. Add `"timezone"` with the time zone of your hospital, such as `"US/Central"`, as in `clif_config_template.json`. The same error with `'site_name'`, `'data_directory'` or `'filetype'` means that this setting is missing. |
| `required column(s) missing` | Add the named column to that CLIF table. The [table above](#required-clif-tables-and-fields) lists the required columns. |
| `have no time zone` | A time column of a CLIF table has no time zone, and its dates are shifted to 2037 or later. Write the times in UTC with a time zone, as CLIF asks. |
| `No diagnosis rows match CCI format` | `hospital_diagnosis` has no ICD-10-CM rows. Check `diagnosis_code_format`. If your site has ICD-9 codes only, ask the coordinating center. |
| `Not made with definitions version ...` in a Python step, or `was not made with definitions version ...` in R | The files are of another version than the code. Run everything again from step 01. See [When the version changes](#when-the-version-changes). |
| Step 02b runs out of memory | SOFA needs the most memory. Set `sofa_batch_size` in `clif_config.json` to a lower number, such as `2000`, and go on from step 02b. The results do not change. |
| `clifpy cannot score a batch in which no patient has a charted spo2` | Check `spo2` in `data_element_audit_<site>.csv`. If your site charts it, set a larger `sofa_batch_size`. |
| `No 28-day outcome, because of the discharge category` | Step 05 goes on, but these hospitalizations have no 28-day outcome. Map the listed values of `discharge_category` to CLIF names and run again from step 01. |
| `Could not install R package(s)` | Install the named packages by hand, then run step 06 again. On Linux, see the system libraries in [step 3](#3-set-up-the-environment). |
| `Required input file(s) not found`, or `abtrise_input_dir does not exist` | R did not find File 1 and File 2. Run steps 01 to 05 first, and leave `abtrise_input_dir` as in the template. |
| `SKIP: No flowsheet data detected at this site`, and `Analysis 2 not run` | Expected at a site without SAT and SBT flowsheets. It is not an error: step 06 still passes, Analysis 2 writes no results, and Analyses 3 to 6 run. Steps 03 and 04 print `agreement table not written` for the same reason. In Analysis 6, the comparison with the flowsheet is skipped when fewer than 3 hospitals have flowsheet data. |
| The R models use too much memory, or stop responding | Run fewer fits at the same time: `ABTRISE_CORES=1 ./run_all.sh`. |
| Step 06 reports a failed script | The other R scripts still ran. Fix the cause and run step 06 again. |
| `Invalid parameters` | `config/abtrise_params.yaml` was changed. Restore it with `git checkout config/abtrise_params.yaml`. |

For help, open a [GitHub issue](https://github.com/Common-Longitudinal-ICU-data-Format/ABT-RISE/issues) or ask the coordinating center. Give the step and the error text. Issues are public: remove patient data, file paths and counts first.

## Project structure

```
ABT-RISE/
├── README.md, CHANGELOG.md, CONTRIBUTING.md
├── clif_config_template.json     copy to clif_config.json
├── run_all.sh, run_all.ps1       run every step (macOS and Linux, Windows)
├── pyproject.toml, uv.lock       Python packages
├── renv.lock                     R packages
├── code/                         steps 01 to 05 (Python) and the R analysis
│   ├── helper/                   the rules, one file per topic
│   └── coordinating/             combines the folders of the sites. A draft, and no site runs it
├── config/abtrise_params.yaml    study settings, the same at every site
├── docs/                         changes, decisions, definitions
└── tests/                        tests on made-up data
```

## License

[Apache License 2.0](LICENSE), as in the CLIF project template. It covers the code and the documents, not the data of any site.
