# Changelog

The version is `definitions_version` in [`config/abtrise_params.yaml`](config/abtrise_params.yaml). It changes when a definition changes. **Pool only results that were made with the same version.**

| Version | Last commit | What it holds |
|---|---|---|
| `2027-01-01-rules-9` | `main` | **The study version.** A new last step, 07, makes the folder to share: counts of 1 to 10 are hidden, and a run that did not finish gives no folder (D-93). `clif_config.json` no longer has output folders. The ICU stay of the landmark models counts from the landmark (D-94). Table 1 comes in ranges for pooled medians, with race, ethnicity and language, and an ICU stay above 30 days is one range (D-95). Analysis 6 has one reference patient for all sites (D-96). Scripts for a second, short round compare the hospitals of all sites (D-97): the first run does not wait for them. The output folders have the names of the CLIF project template, Table 1 has four more groups, and a script makes the tables and figures of the paper (D-99). No definition of a trial changed, and no model of the plan except the reference patient of Analysis 6 |
| `2027-01-01-rules-8` | `13b491d` | Used for tests only, never released. The infusion limit of 12 hours is final (D-83). Two new sensitivities: S13 carries every running dose for 6 hours, for both trials, and S14 has a vasopressor limit of 0.1 for the SBT screen (D-83, D-84). File 1 and File 2 have their columns, and step 02 writes a second row-level table for S13. A new table counts the started trials by how they went on: held 30 minutes, ended with the ventilation, or started, not sustained to 30 minutes (D-85). Two additions to the outcome analysis are proposed, the known-effect test and the landmark models, for the statistician's review (D-87, D-88): File 1 has one more column for them. The R output names the metrics of Analysis 2 as agreement, shows every definition side by side, and lists every shared file (D-90). Five new files hold what the coordinating center can add up across sites (D-91). A draft of the coordinating center's script is in `code/coordinating/` (D-92): no site runs it. No main definition changed |
| `2027-01-01-rules-7` | `472a291` | Used for tests only, never released. The six eligible hours of the night must be in a row: final (D-81). A new sensitivity, S12, adds them up, for both trials; File 1 and File 2 have its columns, and two tables count the days that differ (D-82). No main definition changed |
| `2027-01-01-rules-6` | `cbc8883` | Used for tests only, never released. A vasopressor dose charted without /kg is converted with any weight of the patient, of any date (D-79). A patient without any weight gets the median weight of the site and sex, so the SBT screen of that day is known (D-80). Everything else is as in the version below |
| `2027-01-01-rules-5` | `7e8f4c2` | Used for tests only, never released. Dexmedetomidine may keep running during an SAT, as the team agreed on 2026-12-23, and alone it does not make a day eligible (D-78). The sensitivity S3 is now the reverse: dexmedetomidine must stop too. Everything else is as in the version below |
| `2027-01-01-rules-4` | `a0512a4` | Used for tests only, never released. PI decisions of 2027-01-01, made before anyone had seen a result of Analysis 3 (D-69 to D-77). **SBT:** volume support, APRV and pressure support with a PEEP above 8 are full support; the mode Blow by on a ventilator is a T-piece; APRV never passes the PEEP limit; in the mode Other eligibility is not known. **Analysis 3:** an extubation followed by death or a discharge to hospice within 48 hours does not count; a discharge to hospice on the ventilator, a tracheostomy and leaving the hospital on the ventilator are competing events; four checks of this outcome. **Sensitivities:** S10 is now the stricter trial alone and S11 the stricter night; S8 has a rate and no model. New counts and a reintubation table in the shared folder. File 1, File 2 and the R results have other columns: rerun from step 01 |
| `2026-12-31-rules-3` | `f63c8ce` | Two more sensitivities. S9: a paralytic without a charted stop counts as off 24 hours after its last entry. S10: a PEEP limit of 5 in place of 8 for the SBT. File 1, File 2 and the R results have new columns and rows for it. No main definition changed |
| `2026-12-31-rules-2` | `db431c8` | Dexmedetomidine must stop for an SAT. Eligibility is unknown when a paralytic ends without a charted stop. Three groups for waking up. Files of another version are refused |
| `2026-12-31-rules` | `24a6605` | The team's rules document of 2026-12-23: 6 hours in a row for both trials, extubation in the ICU, hospice as death |
| `2026-12-31` | `6862ba3` | The R scripts follow analysis plan v8, with imputation and time-zero covariates |
| `2026-12-30` | `fefe083` | Ventilator-free days from the final liberation. An infusion without a newer entry lapses |
| `2026-12-08` | `0882f68` | The rework of the Python code for analysis plan v8 |
| none | `bea70ce` | The first pipeline, on `main` until 2026-12-31 |

The reasons are in [changes-python.md](docs/changes-python.md), [changes-r.md](docs/changes-r.md) and the [decision log](docs/DECISION_LOG.md).

## Repository, 2026-12-31

No definition changed. One number in the output was wrong and is corrected: `pearson_r` in the `A6_*_ccc_results.csv` files repeated the CCC. **Do not use this column of earlier runs.**

- `main` holds the study version. The earlier `main` and the study branch had separate histories. They are now joined, so every earlier commit and its author is kept.
- `renv.lock` fixes the versions of the R packages.
- Every pull request runs the Python and R tests.
- The license is Apache 2.0.
- **Large sites.** What JHU needed on its branch `JHU_Hot_Fix` is now in `main`, so every site runs the same code: SOFA has its own step, `02b_sofa.py`, and works in batches. Times in nanoseconds are read like all others. A charted row without a time is left out and no longer stops step 01. The bootstrap of Analysis 2 gives the same numbers in a fraction of the time.
- **SOFA at a site with lower-case names, as in CLIF 3.0, was too low** and is corrected. Sites with the names of CLIF 2.1 are not affected.
- **Patients discharged to a nursing facility, rehabilitation or a long-term hospital had no 28-day outcome at a site with CLIF 3.0.** This is corrected. Sites with the names of CLIF 2.1 are not affected.
- A new shared file, `before_eligibility_<site>.csv`, counts what happened before a patient was first eligible.
- `dose_entry_gaps.csv` now has the site in its name: `dose_entry_gaps_<site>.csv`.
