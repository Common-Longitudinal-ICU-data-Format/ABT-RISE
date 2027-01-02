# Contributing

`main` holds the study version. All sites run it, so every change goes through a pull request.

To run the study at a site, read the [README](README.md). This page is for people who change the code or the documents.

## Rules

1. **Never commit patient data**, results of a site, or `clif_config.json`. This repository is public, and so are its issues. Results include counts, rates and run times from the data of a site, also in a comment, a document, an issue or a pull request.
2. **A change of a definition needs a decision of the study team.** Record it in the [decision log](docs/DECISION_LOG.md) and change the value in `config/abtrise_params.yaml`. Then set the new version in all four places:
   - `meta.definitions_version` in `config/abtrise_params.yaml`
   - `SPEC_VERSION` in `code/ABTRISE_01_setup_c.R`. A test fails when the two differ
   - a new row in the [changelog](CHANGELOG.md)
   - the version in the [README](README.md), at the top and in "When the version changes"
3. **Write a test for each changed rule**, on made-up patients.
4. Ask a member of the team to review the pull request.

A new version means that every site runs again from step 01. Say so in the changelog row.

## Make a change

```bash
git switch main
git pull
git switch -c a-short-name
```

Then run the checks in the project folder. The commands are the same on Linux, macOS and Windows (PowerShell).

```bash
uv run python code/helper/sync_docs.py   # refresh the line numbers in the documents
uv run pytest                            # Python tests
uvx ruff@0.17.8 check .                  # Python style, with the version that GitHub uses
Rscript --vanilla tests/test_outcomes.R  # R tests: definitions
Rscript --vanilla tests/test_second_round.R  # R tests: the comparison of hospitals in two rounds
Rscript --vanilla tests/test_models.R    # R tests: models
```

The tests use made-up patients only. They read no site data and need no `clif_config.json`.

GitHub runs the tests and the style check on every pull request and on every push to `main`: the Python tests on Linux, macOS and Windows, the R tests on Linux with the package versions of `renv.lock`, and the R tests on macOS and Windows with the current packages. The Python tests fail when the line numbers of `sync_docs.py` are out of date.

The R tests use the packages of your own library. To use those of the study, set `R_LIBS` to the folder `r-library` (see [setup](README.md#3-set-up-the-environment)):

```bash
# macOS or Linux
R_LIBS="$PWD/r-library" Rscript --vanilla tests/test_outcomes.R
```

```powershell
# Windows
$env:R_LIBS = "$PWD\r-library"
Rscript --vanilla tests/test_outcomes.R
```

The tests do not run steps 01 to 05 or the four R analysis scripts. After a change of a rule or a model, also run the whole pipeline on synthetic CLIF data. Such a run has found errors that the tests had not.

## Where things are

| Change | Place |
|---|---|
| A threshold, a time window or a list of drugs | `config/abtrise_params.yaml`, with its reason in a `# Why:` comment |
| A required or optional CLIF column, or a CLIF 3.0 name | `clif_tables` and `vocabulary` in `config/abtrise_params.yaml`. Update the tables in the [README](README.md#required-clif-tables-and-fields) too |
| A rule of the cohort, the SAT or the SBT | `code/helper/cohort.py`, `sat.py`, `sbt.py` |
| A sensitivity definition (S1 to S14) | `sensitivities()` in `code/helper/sat.py` and `sbt.py`, `DAY_ALTERNATIVES` in `code/helper/plan.R`, and the table in [docs/outcomes.md](docs/outcomes.md) |
| The outcome of Analysis 3 and its checks | `code/helper/first_extubation.py`, `A3_CHECKS` in `code/helper/plan.R` |
| A rule that CLIF Compass shares | `code/helper/trial_contract.py`. Change it in both projects |
| The columns that R reads | `code/helper/analysis_files.py` |
| A count table for the shared folder | `code/helper/reports.py`, `cohort_tables.py`, `first_extubation.py`. Add the file to "Expected results" in the [README](README.md#expected-results) |
| A model, its covariates or its imputation | `code/helper/models.R`, `plan.R`, `imputation.R` |

## Documents to keep in step

| When you change | Also update |
|---|---|
| A rule or a definition | [docs/DECISION_LOG.md](docs/DECISION_LOG.md), [docs/decisions-for-review.md](docs/decisions-for-review.md), [docs/outcomes.md](docs/outcomes.md), and "Main definitions" in the [README](README.md#main-definitions) |
| Python code | [docs/changes-python.md](docs/changes-python.md) |
| R code | [docs/changes-r.md](docs/changes-r.md) |
| A command, a setting of `clif_config.json` or a shared file | The [README](README.md) |
