# Contributing

`main` holds the study version. All sites run it, so every change goes through a pull request.

## Rules

1. **Never commit patient data**, results of a site, or `clif_config.json`. This repository is public, and so are its issues.
2. **A change of a definition needs a decision of the study team.** Record it in the [decision log](docs/DECISION_LOG.md), change the value in `config/abtrise_params.yaml`, and set a new `definitions_version`. Add the version to the [changelog](CHANGELOG.md).
3. **Write a test for each changed rule**, on made-up patients.
4. Ask a member of the team to review the pull request.

## Make a change

```bash
git switch main
git pull
git switch -c a-short-name
```

Then run the checks. GitHub runs the same ones on every pull request.

```bash
uv run python code/helper/sync_docs.py   # refresh the line numbers in the documents
uv run pytest                            # Python tests
uvx ruff check .                         # Python style
Rscript --vanilla tests/test_outcomes.R  # R tests: definitions
Rscript --vanilla tests/test_models.R    # R tests: models
```

The R tests use the packages of your own library. To use those of the study, set `R_LIBS` to the folder `r-library` (see [setup](README.md#3-set-up-the-environment)).

## Where things are

| Change | Place |
|---|---|
| A threshold, a time window or a list of drugs | `config/abtrise_params.yaml` |
| A rule of the cohort, the SAT or the SBT | `code/helper/cohort.py`, `sat.py`, `sbt.py` |
| A rule that CLIF Compass shares | `code/helper/trial_contract.py`. Change it in both projects |
| The columns that R reads | `code/helper/analysis_files.py` |
| A model, its covariates or its imputation | `code/helper/models.R`, `plan.R`, `imputation.R` |
