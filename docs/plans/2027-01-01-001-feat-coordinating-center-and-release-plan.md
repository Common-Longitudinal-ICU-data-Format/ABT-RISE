---
title: "feat: Coordinating-center code and the last steps before the sites run"
type: feat
status: active
date: 2027-01-01
---

# feat: Coordinating-center code and the last steps before the sites run

## Summary

The site pipeline is complete. This plan finishes what is still needed before a site runs for the study: a coordinating-center script that combines the shared files of the sites into the tables and figures of the paper, the documents that describe it, and a tested hand-off for the first runs on real data.

---

## Problem Frame

Each site runs the same code and shares only aggregate files. Until now nothing in the repository combined them. An audit of the shared files found what the coordinating center could not combine, and the site code now writes those files (decision D-91). What remains is the code that reads one folder per site, checks it, pools it, and draws the results in one style, and the documents that let the co-authors and the statistician review it.

The statistical analysis plan v8 of the study statistician stays the reference for every model. This plan adds no model and changes no definition. Every statistical choice in the coordinating-center code is a named setting that the statistician confirms or changes.

---

## Requirements Trace

- R1. The coordinating center can combine the sites from the shared files alone, without patient-level data and without going back to a site.
- R2. Every site and every expected file or model appears in a disposition table: received, missing, not fitted, or of another version. A missing or failed model is never pooled and never counted as zero.
- R3. Pooled estimates follow the practice of recent CLIF consortium projects and the methods literature: random effects, restricted maximum likelihood, a modified Knapp-Hartung interval, and a prediction interval where enough sites contribute; a binomial mixed model for rates and for agreement across hospitals.
- R4. Tables and figures follow the JAMA Network style and are drawn centrally from data, not copied from site pictures.
- R5. The documents say what was in the analysis plan and what was added later, with the date and the decision.
- R6. The first runs on real data are made by the PI on the approved machine. The code, a brief for that run, and the checks to report are ready before it.
- R7. Nothing of a site's results, and no patient data, enters the repository.

---

## Scope Boundaries

- No change to a clinical definition, a sensitivity definition or a model of the analysis plan.
- No run on patient data by the author of this plan. The PI makes those runs.
- No merge of a pull request without the PI's yes.
- No rule for small counts. The coordinating-center code does not hide or impute counts; the rule is a decision for the PI and the statistician.

### Deferred to Follow-Up Work

- A negative control outcome: the statistician chooses it on 2027-01-06. A candidate is the severity of the day before the trial.
- Between-hospital variation with one reference patient for the whole consortium, in place of each site's own: it changes script 06 of the statistician.
- After pull request 9 merges: point pull request 10 at `main`, bring the branch `methodology-v8-cohort` up to `main`, and draft the matching entries for the CLIF Compass decision record in that repository.
- Messages to the team about the changes: drafts only, after the documents are final.

---

## Context & Research

### Relevant Code and Patterns

- `code/helper/models.R`: `fit_model()` and its coefficient layout (`model`, `term`, `estimate`, `log_estimate`, `std.error`, `n`, `n_hospitals`, `single_hosp`, `warnings`).
- `code/helper/site_summaries.R`, `code/helper/agreement.R`, `code/helper/outcomes.R`: the files written for pooling (D-91).
- `code/ABTRISE_run_all.R`: the manifest of shared files (D-90).
- `code/helper/consort.py`: `pool()` already adds up the flow diagrams of the sites.
- `tests/test_outcomes.R`, `tests/test_site_summaries.R`: the style of the R tests (plain `stopifnot`, made-up rows).

### External References

- Pooling code of four CLIF consortium projects, used as the starting pattern with attribution: CLIF-culture-practices (`utils/pooling.R`), CLIF-HROHCA (`code/post_processing/pool_aim2.R`), 021_vasoactive-epi (`code_for_pooled_data/`), CLIF_Proning_ICD10_Validation (`code/result_aggregation/`).
- Methods for few sites: restricted maximum likelihood (Langan and others, doi:10.1002/jrsm.1316), interval methods (Veroniki and others, doi:10.1002/jrsm.1319), prediction intervals (Partlett and Riley, doi:10.1002/sim.7140), one-stage and two-stage analyses (Burke and others, doi:10.1002/sim.7141).
- Reporting: `docs/reporting.md` (STROBE with RECORD; STARD 2015 for Analysis 2).

---

## Key Technical Decisions

- The coordinating-center code lives in `code/coordinating/` and needs the R package `metafor`, which the sites do not need. It is not added to `renv.lock`.
- Pooling defaults are settings at the top of one script, each marked as a draft default for the statistician: model, variance estimator, interval method, minimum number of sites for a prediction interval, and which models are primary.
- Rates and agreement across hospitals are pooled with a binomial mixed model on the counts, with a fallback to the summed counts when it cannot be fitted. The output says which was used.
- The key of a definition across files is its name in the table of all definitions, not its number in Analysis 2, which differs.
- The flow diagrams are added up with the existing Python helper, not redone in R.

---

## Open Questions

### Resolved During Planning

- Can the coordinating center build a pooled Table 1, agreement by hospital, delivery for every definition and pooled distributions? Yes, since D-91.
- Which interval method? The modified Knapp-Hartung interval, as in the two most recent consortium projects; the common-effect estimate is shown beside it.

### Deferred to Implementation

- Whether the binomial mixed model converges for every definition on the example folders: the fallback covers the cases where it does not.
- Which site files make a combining script fragile in practice (for example columns that change when a model fails): found by running it.

### Deferred to the statistician (2027-01-06)

- The pooling model and its settings, and the minimum number of sites for a prediction interval.
- The negative control outcome.
- The rule for counts under 10 in shared files.
- Whether the known-effect test and the landmark models become the main outcome analysis.

---

## Output Structure

    code/coordinating/
      combine_sites.R     the script a person runs
      pooling.R           reading, checking and pooling: small pure functions
      figures.R           one theme and the figure functions
      README.md           what it needs, how to run it, what each output is
    tests/test_coordinating.R

---

## Implementation Units

- U1. **Coordinating-center code, first draft**

**Goal:** One command reads a folder with one sub-folder per site and writes the disposition, the pooled tables and the figures.

**Requirements:** R1, R2, R3, R4

**Dependencies:** None. The site files of D-91 exist.

**Files:**
- Create: `code/coordinating/combine_sites.R`, `code/coordinating/pooling.R`, `code/coordinating/figures.R`, `code/coordinating/README.md`
- Test: `tests/test_coordinating.R`

**Approach:**
- Start from the consortium's pooling scripts, with a comment at each adapted function that names its source.
- Guards before pooling: the manifest and checksum of each file, one definitions version for all sites, no identifier or date-time column in any shared file, hospital rows that add up to the site row.
- A site that is one hospital contributes without a hospital term; the output says so.

**Patterns to follow:**
- `code/helper/site_summaries.R` for small named functions with a plain-words comment.

**Test scenarios:**
- Happy path: two sites with equal standard errors give the inverse-variance mean; a two-site case worked by hand.
- Edge case: one site is passed through and marked "not pooled".
- Error path: a site with a missing estimate is left out of the pool and appears in the disposition; a file with an identifier column is refused.
- Happy path: the pooled mean and standard deviation of Table 1 equal those of the stacked made-up values.
- Happy path: the cells of agreement add up; the count tables give the right median and quartiles.
- Edge case: a hospital at 0% or 100%; one hospital only, where the mixed model falls back to the summed counts.

**Verification:**
- The script runs to its end on two copies of the synthetic site folder, with every product made and nothing skipped for a missing file.

- U2. **Review of the coordinating-center code**

**Goal:** An independent read of U1 for correctness of the pooling, robustness to the files of a site, and plain style.

**Requirements:** R2, R3

**Dependencies:** U1

**Files:**
- Modify: `code/coordinating/pooling.R`, `code/coordinating/combine_sites.R` (findings only)
- Test: `tests/test_coordinating.R`

**Approach:**
- Review against the package documentation for every function argument, and against the consortium examples.
- Each finding gets a test before its fix.

**Test scenarios:**
- One scenario per confirmed finding.

**Verification:**
- No open finding that changes a pooled number.

- U3. **What was planned and what was added**

**Goal:** One table that says, for each analysis and each definition, whether the analysis plan held it or it was added later, with the date and the decision.

**Requirements:** R5

**Dependencies:** None

**Files:**
- Modify: `docs/reporting.md`

**Approach:**
- Rows: Analyses 2 to 6, the sensitivity definitions S1 to S14, the outcome checks, the known-effect test, the landmark models, the models beyond the plan. The decision log has every date.

**Test expectation:** none -- documentation only.

**Verification:**
- Every row names a decision of `docs/DECISION_LOG.md` or the analysis plan.

- U4. **Documents for D-91 and the coordinating-center code**

**Goal:** The co-authors, the statistician, the data scientist and a site analyst can each read what changed and what they are asked to decide.

**Requirements:** R5, R7

**Dependencies:** U1, U3

**Files:**
- Modify: `docs/DECISION_LOG.md`, `docs/decisions-for-review.md`, `docs/changes-r.md`, `docs/changes-python.md`, `docs/outcomes.md`, `docs/reporting.md`, `docs/variable_crosswalk.csv`, `README.md`, `CHANGELOG.md`

**Approach:**
- D-91: the five files a site now shares. D-92: the coordinating-center code as a draft, with its settings listed for the statistician.
- The statistician's agenda for 2027-01-06 gains the pooling settings.

**Test expectation:** none -- documentation only; `tests/test_docs.py` must still pass.

**Verification:**
- No document names a person, a site result or a run on real data.

- U5. **End-to-end check and continuous integration**

**Goal:** Every test file runs in continuous integration, and the whole chain runs on the synthetic release: Python steps, R scripts with Analysis 2, then the coordinating-center script on the result.

**Requirements:** R1, R6

**Dependencies:** U1, U2

**Files:**
- Modify: `.github/workflows/tests.yml`

**Approach:**
- The coordinating-center test runs where `metafor` is installed; the workflow installs it for that job only.

**Test expectation:** none -- this unit adds no behavior; it runs the tests of the other units.

**Verification:**
- All checks pass on Linux, macOS and Windows.

- U6. **Hand-off for the runs on real data**

**Goal:** The PI can start the run on the approved machine with one brief, and gets back aggregates only.

**Requirements:** R6, R7

**Dependencies:** U4, U5

**Files:**
- None in the repository. The brief is given to the PI.

**Approach:**
- The brief names the commit, what to run, what to report (counts written as "<11" when between 1 and 10, no estimates of the outcome models), and that the coordinating-center script is run on that one site's folder to check that it reads real files.

**Test expectation:** none -- no code.

**Verification:**
- The run report lists every step as passed or gives the error text, and no patient value.

---

## System-Wide Impact

- **Sites:** no change to what a site runs. The coordinating-center code is not part of a site run.
- **Statistician:** a new draft to review, with its settings, before 2027-01-06.
- **Definitions version:** unchanged, `2027-01-01-rules-8`.
- **Unchanged invariants:** every model of the analysis plan and every existing output of a site.

---

## Risks & Dependencies

| Risk | Mitigation |
|---|---|
| A pooled number is wrong because a site file has another layout than expected | The script reads each kind of file through one function that checks its columns, and the disposition table shows what was read |
| The mixed model does not converge with few hospitals | A fallback to the summed counts, recorded in the output |
| The draft is read as a final method | Every setting is marked as a draft default, and `methods_as_run.txt` states what was used |
| A site's small counts are shown in a pooled table | The README states that the script does not check them; the rule is an open decision |

---

## Sources & References

- Related code: `code/helper/site_summaries.R`, `code/helper/models.R`, `code/ABTRISE_run_all.R`
- Related documents: `docs/reporting.md`, `docs/DECISION_LOG.md` (D-87 to D-91)
- Related pull requests: 9 and 10
