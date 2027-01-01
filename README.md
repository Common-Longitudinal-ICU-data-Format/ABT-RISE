# ABT-RISE

Awakening & Breathing Trial Rule-based ICU Signature from EHR. A federated study of the [CLIF consortium](https://clif-icu.com). Coordinating center: Rush University Medical Center.

> [!IMPORTANT]
> **Sites: wait for the message of the coordinating center before you run this version.** Then make a [fresh clone](#1-get-the-code) and start from step 01. Results of earlier versions cannot be pooled with this one. The [changelog](CHANGELOG.md) lists the versions.

Status: the code is tested on made-up and synthetic data. No model has been fitted on the data of a site yet.

## CLIF VERSION

2.1

The code also maps the CLIF 3.0 names of the categories it uses to the 2.1 names (`vocabulary` in [`config/abtrise_params.yaml`](config/abtrise_params.yaml)). Upper and lower case do not matter in the categories that the rules use.

## Objective

Validate a rule-based algorithm that finds spontaneous awakening trials (SAT) and spontaneous breathing trials (SBT) in routine ICU data. Each site runs the same code on its own data and shares only aggregate files.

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
| [Outcome definitions](docs/outcomes.md) | How survival, ventilator-free days and the sensitivity definitions are calculated |
| [Decisions for review](docs/decisions-for-review.md) | **Start here to review.** Each clinical decision with its evidence and the team meeting that agreed it, what the PI decided alone, and what each reviewer should check |
| [Decision log](docs/DECISION_LOG.md) | Every decision of the study, and every departure from the analysis plan, with its reason |
| [Variable crosswalk](docs/variable_crosswalk.csv) | Each variable of the analysis plan, its column and the line of code that makes it |
| [Changes in Python](docs/changes-python.md), [changes in R](docs/changes-r.md) | What changed in December 2026, and why |
| [Changelog](CHANGELOG.md) | The versions of the definitions, and which results can be pooled |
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
- SAT rules: `mar_action_category`. It carries the charted stop of an infusion.
- Benchmarking (A6): `hospital_id`, at a site with more than one hospital.

### Category values

CLIF 3.0 names are in parentheses where they differ by more than case, spaces or underscores.

| Column | Values used |
|---|---|
| `location_category` | `icu`, `procedural`. Other values describe where a patient was intubated or went next. |
| `location_type` | ICU types: `medical_icu`, `surgical_icu`, `general_icu`, `neuro_icu`, `mixed_neuro_icu`, `neurosurgical_icu`, `cardiac_icu`, `mixed_cardiothoracic_icu`, `cardiothoracic_surgical_icu`. Any other value counts as "other". |
| `discharge_category` | `Expired`, `Hospice` |
| `device_category` | `IMV`, `Trach Collar`, and `t_piece` in CLIF 3.0. `Other`, and a trach collar without a charted tracheostomy, are skipped: the device before goes on. The remaining devices show what followed extubation. |
| `mode_category` | `Assist Control-Volume Control` (`acvc`), `Pressure Control`, `Pressure-Regulated Volume Control` (`prvc`), `SIMV`, `Pressure Support/CPAP` (`ps_or_cpap`) |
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
| `diagnosis_code_format` | `ICD10CM`. Common spellings such as `ICD-10-CM` and `icd10` also work. |

A site without SAT or SBT flowsheets can still take part. It has no flowsheet to compare with in A2, and the other analyses run.

The comparison with the flowsheet uses a hospital's year only when at least 10% of its hospitalizations have a SAT (or SBT) flowsheet field charted on a ventilator day. `flowsheet_documented_years.csv` in `diagnostics/` shows which years that leaves.

## Cohort identification

The unit is the hospitalization. The rules apply in this order. `consort_cohort_<site>.png` shows how many hospitalizations each rule removes.

**Included**

1. Age 18 years or older at admission.
2. Admitted in 2018 to 2024 and discharged by the end of 2024.
3. An ICU stay with an end time. Procedural areas between ICU rows belong to the same stay.
4. Invasive ventilation during an ICU stay. The study follows the first ICU ventilation only, from intubation to extubation, tracheostomy, death or discharge on the ventilator.
5. At least 6 hours in a row in one ICU stay during that ventilation.

**Excluded**

1. Tracheostomy or trach collar in the first 24 hours of the admission.
2. No ventilation that lasted at least 15 minutes before another device or a tracheostomy.
3. Extubation outside the ICU. A patient who died, had a tracheostomy or was still ventilated elsewhere stays in.

### Main definitions

| Term | Rule |
|---|---|
| Ventilator day | The followed ventilation covers at least 5 hours of the night, 22:00 to 05:00, and is still on at 05:00. Outcomes of the day are counted from 05:00 to 05:00 the next morning. |
| SAT-eligible | For 6 hours in a row in that night: ventilated, on a continuous sedative or opioid, and no paralytic. When the entries of a paralytic end without a charted stop, eligibility is "unknown". |
| SAT delivered, primary | After the 6 hours are complete, all sedatives and opioids are stopped and stay off for at least 30 minutes on the ventilator. Ketamine must be off too. Dexmedetomidine may keep running. |
| SAT delivered, modified | The same, but opioids may keep running. |
| SBT-eligible | For 6 hours in a row in that night: ventilated, no paralytic, FiO2 at most 0.5, PEEP at most 8 (APRV never passes), SpO2 at least 88% and vasopressor dose at most 0.2 mcg/kg/min of norepinephrine equivalents. Also at least 60 unbroken minutes of full support before the 6 hours are complete, and not already on low support at that moment. |
| SBT initiation, primary | After the 6 hours are complete, a switch to low support that lasts at least 2 minutes, right after at least 60 unbroken minutes of full support. Results for 5 and 30 minutes are reported beside it. |
| Full support | A controlled mode, volume support, APRV, pressure support above 8, or the pressure support mode with a PEEP above 8. |
| Low support | Pressure support at most 8 with PEEP at most 8, CPAP at most 8, or a T-piece, also when CLIF 2.1 records it as the mode Blow by on a ventilator. The pressure support/CPAP mode with no pressure support charted counts as CPAP, unless pressure support above 8 is charted next in the same stretch. |
| Not known | FiO2, PEEP or SpO2 never charted, the mode Other (its support and PEEP cannot be read), a vasopressor at an unknown dose, or a paralytic whose entries ended without a charted stop: SBT eligibility is "unknown". An unknown day is a third group: it is left out of the eligible days, and is not reported as ineligible. |
| Awakening | Within 4 hours after the first primary SAT of a day: awake on the ventilator (RASS 0 or higher), extubated before waking up was charted, or not awake. |
| First extubation, the outcome of Analysis 3 | The first extubation in the study hospital within 28 days, unless death or a discharge to hospice follows within 48 hours. Death, a discharge to hospice on the ventilator, a tracheostomy and leaving the hospital on the ventilator are competing events. |
| Survival and ventilator-free days at 28 days | Counted from intubation. A discharge to hospice within 28 days counts as a death. |

Every threshold and list is in [`config/abtrise_params.yaml`](config/abtrise_params.yaml). **Do not change this file at a site.** All sites must use the same values, and each run records them.

## Expected results

Two folders appear in the project folder. Git ignores both.

| Folder | Content | Share? |
|---|---|---|
| `output_phi/` | Patient-level working files | **Never** |
| `output_to_share/` | Aggregate tables, figures and model results | Yes, after [your check](#5-check-and-share-the-results) |

In `output_to_share/`, `<site>` is your `site_name`:

| Files | Content |
|---|---|
| `consort_cohort_<site>`, `consort_vent_days_<site>`, `consort_sat_days_<site>`, `consort_sbt_days_<site>` (`.json`, `.png`) | Flow diagrams |
| `data_element_audit_<site>.csv` | Which columns and categories your site has |
| `flowsheet_charting_matrix_<site>.csv`, `sat_sbt_assessment_category_name_counts.csv` | What your SAT and SBT flowsheets hold |
| `dose_conversion_counts_<site>.csv`, `medication_units_<site>.csv`, `dose_entry_gaps_<site>.csv` | Medication checks |
| `diagnosis_code_formats_<site>.csv`, `analysis_files_columns_<site>.csv` | Diagnosis formats, and how complete each analysis column is |
| `before_eligibility_<site>.csv` | What happened before a patient was first eligible for an SAT or SBT |
| `sat_eligibility_hours_<site>.csv`, `sbt_eligibility_hours_<site>.csv` | Ventilator days that are eligible with the six hours in a row, with the six hours added up, or with both |
| `a3_endings_<site>.csv`, `a3_death_records_<site>.csv`, `a3_trials_followed_<site>.csv`, `a3_reintubation_<site>.csv` | How the first ventilation ended, the limits of the death records, what followed a trial, and reintubation after the first extubation (Analysis 3) |
| `export_metadata_<site>.json` | Code version, settings and run time |
| `sat_standard/`, `sbt_both_stabilities/` | Table 1, rates per hospital and agreement with the flowsheet. For the SBT also `sbt_rule_counts_<site>.csv`: the days that each rule for the modes and the PEEP moves |
| `diagnostics/` | R: Table 1, missing data, exclusions, model records, and `<site>_flowsheet_documented_years.csv` |
| `A2_criterion/`, `A3_tte_outcomes/`, `A4_VFD_outcomes/`, `A5_mort_outcomes/`, `A6_benchmark_outcomes/` | R: `models/`, `tables/` and `figures/` of each analysis. `tables/` can be empty. |

## Detailed instructions for running the project

You need:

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

Do not use "Download ZIP". The run records the code version from Git.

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
| `timezone` | Time zone of your hospital, such as `US/Central` |
| `output_directory`, `abtrise_input_dir`, `abtrise_output_dir` | Leave as they are. The Python steps always write to `output_phi/` and `output_to_share/`. |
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

The script runs seven steps and stops at the first one that fails:

| Step | Script | What it does |
|---|---|---|
| 01 | `code/01_cohort.py` | Cohort, ventilation episodes, ventilator days, cleaned tables |
| 02 | `code/02_wide_dataset.py` | One table with all data, one row per charted time |
| 02b | `code/02b_sofa.py` | Worst SOFA score of each ICU day and of the first 24 hours after intubation |
| 03 | `code/03_sat.py` | SAT eligibility and delivery |
| 04 | `code/04_sbt_both.py` | SBT eligibility and delivery |
| 05 | `code/05_analysis_dataset.py` | File 1 (one row per ventilator day) and File 2 (one row per hospitalization) |
| 06 | `code/ABTRISE_run_all.R` | Analyses A2 to A6 |

A complete run ends with `Passed: 7 / 7`. The console output is also saved as `run_log_<date>_<time>.log` in the project folder.

**Run time.** The R step fills gaps in covariates 20 times and fits most models 20 times. On macOS and Linux the script chooses how many of these fits run at the same time from the machine: its physical cores less one, and at most one for every 2 GB of memory. It prints the number at the start. To set it yourself, for example on a shared server, set `ABTRISE_CORES` before the run: `ABTRISE_CORES=4 ./run_all.sh`. Windows uses one. A large site should plan for hours, and longer on Windows.

**macOS, Linux and Windows.** The code runs on all three. The automated tests run the Python code on all three, and the R code on Linux.

- Windows cannot start several R processes from one, so the models run on one core there.
- On a Mac, if the models stop responding inside RStudio, set `ABTRISE_CORES=1` or run `Rscript --vanilla code/ABTRISE_run_all.R` in the Terminal. Several R processes and a graphical session do not always go together.
- No git is needed to run the code: a site that downloaded a zip file gets an empty commit in `export_metadata_<site>.json`.

**One step again.** Run the step that failed, then every step after it:

```
uv run python code/03_sat.py
uv run python code/04_sbt_both.py
uv run python code/05_analysis_dataset.py
Rscript --vanilla code/ABTRISE_run_all.R
```

**R in RStudio.** If the terminal cannot find `Rscript`, the script reports `Passed: 6 / 7`. Start a new R session in RStudio and run, with your own path:

```r
setwd("/path/to/ABT-RISE")
source("code/ABTRISE_run_all.R")
```

### 5. Check and share the results

> [!WARNING]
> **The code does not hide small counts.** CLIF asks for at least 10 patients behind every shared number. Some tables can hold smaller counts, for example in a small hospital or a rare category. Check every file before it leaves your site.

1. Confirm that all seven steps passed and that the R summary lists no failed script.
2. Look at `consort_cohort_<site>.png` and at Table 1 in `diagnostics/`. Do the numbers fit your ICUs?
3. Open `data_element_audit_<site>.csv`. Is something missing that your site does chart?
4. Check for data that could identify a patient:
   - counts below 10
   - names or comments in the text values of `flowsheet_charting_matrix_<site>.csv`
   - the lowest and highest values in `data_element_audit_<site>.csv`, which can come from one patient
   - hospital names in `hospital_id`, if your site does not share them
5. If something must be hidden, follow your site's rules and tell the coordinating center which files you changed.
6. Copy `output_to_share/`, name the copy `<site>_<date>`, and send the whole folder to the coordinating center by the route it gives you. Some file names do not hold the site name, so the folder name matters.

Never send `output_phi/`, `clif_config.json`, or any patient-level file. Keep the run log at your site.

## Reproducibility

- **Definitions.** Every threshold and list is in `config/abtrise_params.yaml`, under one version number. Each step, and R, stops when a file was made with another version.
- **Software.** `uv.lock` fixes the Python packages and `renv.lock` the R packages.
- **Record of a run.** `export_metadata_<site>.json` holds the Git commit, the version and a checksum of the settings. The `session_info` files in `diagnostics/` hold the R version and packages. Each fitted model is described in the `model_specs` files.
- **Random numbers.** The bootstrap and the imputation use fixed seeds.
- **Tests.** Every pull request runs the Python and R tests on made-up data. They show that the code follows the rules. They do not show that the rules find real trials: that is the question of the study.

For the paper, cite the Git commit that all sites ran.

## If something goes wrong

| Message or problem | What to do |
|---|---|
| `clif_config.json not found` | Do [step 2](#2-configure-your-site). The file belongs in the project folder, not in `config/`. |
| `required column(s) missing` | Add the named column to that CLIF table. |
| `have no time zone` | Write the times in UTC with a time zone, as CLIF asks. |
| Step 02b runs out of memory | Set `sofa_batch_size` in `clif_config.json` to a lower number, such as `2000`, and go on from step 02b. |
| `Could not install R package(s)` | Install the named packages by hand, then run step 06 again. |
| Step 06 reports a failed script | The other R scripts still ran. Fix the cause and run step 06 again. |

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
│   └── helper/                   the rules, one file per topic
├── config/abtrise_params.yaml    study settings, the same at every site
├── docs/                         changes, decisions, definitions
└── tests/                        tests on made-up data
```

## License

[Apache License 2.0](LICENSE), as in the CLIF project template. It covers the code and the documents, not the data of any site.
