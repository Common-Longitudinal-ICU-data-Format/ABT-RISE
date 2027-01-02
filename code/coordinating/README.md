# Coordinating center: combining the sites

A draft, for the statistician's review on 2027-01-06. The statistician owns every statistical choice here. Each choice is one named setting at the top of `combine_sites.R`, marked as a draft default, and the numbered list below states each one.

Each site runs the pipeline on its own data and shares one folder of aggregate files, `output/final_no_phi/`. The coordinating center puts the folders of all sites side by side and runs one script. The script checks the folders, pools what can be pooled, draws the figures, and writes down what it did.

**The script never receives patient data.** It reads counts, means and model estimates. It refuses a file with a column that looks like an identifier of a patient, a date or a time: a name that ends in `_id` (other than `hospital_id` and `site_id`), that holds `dttm`, `mrn`, `csn`, `zip` or `birth`, or that ends in `_date` or `_time`. It refuses a file of raw data by its extension (`parquet`, `rds`, `dta`, `sas7bdat` and the like). Each refused file is listed in `disposition.csv` and is never read.

**It does not check a site's small counts.** Each site hides its counts of 1 to 10 before it shares its folder ([README](../../README.md), "Check and share the results"). Two files together can still give a small count back, so a site's folder is never published (D-98). The outputs of this script hold counts per hospital: censor counts of 1 to 10, and numbers that give one back, before a table or a figure leaves the coordinating center.

Two rules hold everywhere in the code:

- **What cannot be verified is not used.** A file without a checksum in the site's manifest, a site without a definitions version, a site whose run was not complete, sums that cannot be checked: each is set aside and named.
- **One site never decides for the others.** Each site's file is read and checked on its own. A file that cannot be used is named with the reason, and the other sites are pooled.

## What it needs

- R with the packages of `renv.lock`: `dplyr`, `ggplot2`, `patchwork`, `lme4` and `jsonlite`.
- The package **`metafor`**. It is not in `renv.lock`, because the sites do not need it. Install it at the coordinating center: `install.packages("metafor")`. Without it no model estimate is pooled. The script then says so for each product. It does not use another method in its place.
- The package **`bayesmeta`**, for the Bayesian sensitivity analysis: `install.packages("bayesmeta")`. Without it the columns `bayes_` are empty and `methods_as_run.txt` says so.
- For the figures: nothing more. The script tries the devices of the computer and uses the first that writes a file: `cairo_pdf` with Arial or a font with the same widths (Helvetica, Liberation Sans, DejaVu Sans), else `pdf()` with Helvetica. `methods_as_run.txt` names the devices and the font.

## How to run it

Put the folder of each site into one input folder, one sub-folder per site. A sub-folder holds the shared files, or one folder `output/final_no_phi/` with them, or the same one folder deeper. The name of the sub-folder is free: the site's name is read from its manifest. A folder whose name starts with `.` or `__` is skipped. A sub-folder that is not the folder of a site is listed in `disposition.csv` as "not a shared folder".

Check out the version of the study first: the sites must have run the definitions version of this checkout.

```bash
Rscript code/coordinating/combine_sites.R <folder with one sub-folder per site> <output folder>
```

The output folder must be new or empty, so that no file of an earlier run stays beside the new ones, and it must lie outside the input folder. Keep it outside this repository: it holds results of the sites.

The script runs to the end when a product cannot be made. It prints what it skipped and why, and writes the same list into `methods_as_run.txt`. It ends with status 2 when a product stopped for an error, and with 0 when a product was only not sent by any site.

A run on two sites takes about one minute. Expect a few minutes with twelve: the Bayesian sensitivity takes about 3 seconds for each pooled estimate of twelve sites, and is spread over the cores of the computer (`CORES`).

The test uses made-up tables only:

```bash
Rscript --vanilla tests/test_coordinating.R
```

It needs `metafor`. With `bayesmeta` it also checks the Bayesian sensitivity; without it, it says at its end that those checks were left out. GitHub installs `metafor` for it and runs it with the other R tests.

## What it writes

| File | What it holds |
|---|---|
| `disposition.csv` | Every site by every expected file and every model: `status` and `reason` |
| `methods_as_run.txt` | The input folder, the commit of this checkout, one line per site (commit, time and checksum of its manifest), the methods and every setting of this run in plain words, the package versions, and what was made, skipped, refused and not verified |
| `site_checks.csv` | For each site: do the flow diagram and Table 1 count the same hospitalizations, and does no model have more. A report: nothing is set aside |
| `outcome_models_pooled.csv` | One row per model and SAT or SBT term: the sites that contribute, the pooled ratio with its limits, tau-squared, I-squared, Q, the prediction interval, the three sensitivity estimates (`common_`, `bayes_`, `all_sites_`), and the patients or days, hospitalizations and events of its sites |
| `outcome_models_by_site.csv` | The same estimates site by site, with the status of each, whether it was used, and its weight |
| `outcome_models_leave_one_out.csv` | Each primary model again without each of its sites in turn. No rows with fewer than three sites |
| `definitions_pooled.csv` | The same as the first for every definition of the trials (Main and S1 to S14) and every outcome |
| `known_effect_pooled.csv` | The same for the views of the known-effect test (D-87) |
| `discordant_validity_pooled.csv` | Four-group signature-vs-flowsheet construct validity models, paired single-source models, and pooled within-site signature-only vs flowsheet-only contrasts |
| `landmark_pooled.csv` | The same for the episode models from the landmark (D-88) |
| `flow_pooled.csv` | The four flow diagrams, added up line by line. Where a site hid a count, `n` is empty and `n_shown` is the sum of the other sites. When the steps differ between sites, the file is not made |
| `delivery_factors_pooled.csv` | The coefficients of Analysis 6: how the patient and the day before go with delivery of a trial |
| `table1_pooled.csv` | Pooled Table 1: the numbers, a text cell as JAMA prints it, "No. (%)" or "Mean (SD)", and the median with its quartiles. `median_n`, `median_n_sites` and `median_note` say whom the median describes: a site with fewer than 11 patients in a group is not in it |
| `agreement_pooled.csv` | Agreement of the signature with the flowsheet, one row per definition and metric. `n_hospitals_together` counts the hospitals of a site that share one row (choice 35) |
| `agreement_measures.csv` | Every measure of agreement from the summed days, with a jackknife interval: 16 for each definition |
| `agreement_by_hospital.csv` | Each percent agreement for every hospital, with its interval |
| `flowsheet_years_pooled.csv` | The hospitals, hospital-years, hospitalizations, eligible days and trials of the years that chart the trial, beside all years |
| `delivery_pooled.csv` | The share of eligible days with a trial, one row per trial and definition |
| `delivery_by_hospital.csv` | The same share for every hospital, with its interval |
| `vfd_los_pooled.csv` | Median and quartiles of ventilator-free days and ICU stay, by delivery group and for all groups |
| `figures/forest_<model>_<term>` | One association: a row for each site and the pooled row |
| `figures/forest_definitions_<analysis>_<outcome>` | All definitions of the trials for one outcome |
| `figures/delivery_by_hospital` | Delivery in each hospital, ordered, with the pooled share |

Every figure is a vector PDF and a PNG copy. A figure is listed as made only when both files exist.

### The statuses in `disposition.csv`

| Status | Meaning |
|---|---|
| `received` | A file: it is in the folder with the checksum of the site's manifest. A model: it has an estimate that is pooled. The reason may add a note, such as a dropped covariate or definitions that were not compared |
| `missing` | The file is not in the folder, or no file holds the model. A missing file is not a site without events |
| `not fitted` | The site could not fit the model. The reason is the one the site wrote in `warnings`. Such a model is never pooled and never counted as zero |
| `version differs`, `version not known` | The site ran another definitions version, or none can be found. Its results are set aside |
| `run not complete` | The site's manifest says that a step of its run failed. The site is set aside |
| `same content` | The expected files of two sites are the same, byte for byte: one site sent under two names. Both are set aside |
| `specification differs` | The site's model has another family, another outcome definition, or other covariates than most sites |
| `checksum differs` | The file is not the one that the site's run wrote. It is set aside |
| `not verified` | The manifest does not list the file, or the site sent no manifest that can be read. It is set aside |
| `accepted by checksum` | A changed or not verified file whose md5 is in `ACCEPTED_CHECKSUMS`. It is used |
| `refused` | The file has a column that identifies a patient or holds a date or a time, or it is a file of raw data. It is not read |
| `does not add up`, `cannot be checked` | The hospital rows of the site do not add up to its site row (Analysis 2), or they cannot be compared with it. The file is set aside |
| `not usable` | The file cannot be read, lacks a column, holds a cell that is not a number or an impossible count, or its estimates are not on the right scale. The reason names the column |
| `not a shared folder` | A sub-folder of the input that is not the folder of a site |

After a site's run, a file may be changed for a good reason. Review the file, then put its md5 into `ACCEPTED_CHECKSUMS`: the reason in `disposition.csv` gives it. Only a file with exactly that content is then used.

### Hidden counts

An empty cell is a count that the site hid: a count of 1 to 10, or a second count that would give the first one back. `NA` is a count that was never known. The script keeps the two apart and never takes either as zero:

- Agreement: the hospitals of a site with a hidden cell are kept as one row together (choice 35).
- Otherwise a hospital with a hidden count is in no sum and in no model of that definition. `n_hospitals_left_out` says how many there are.
- A hidden level of Table 1 has a range (choice 23), so the row of the whole study is not lost.
- Days of ventilation and of stay need no hidden count: the sites send ranges of days with at least 11 patients each (choice 39).

A site that deletes rows with small counts, instead of leaving the count empty, cannot be seen by this script. The site's own last step does not do that.

### The figures

The figures follow the style that JAMA asks for (`theme_jama()` in `figures.R`): one sans-serif font, 8 point text and 10 point axis titles at the final width of 3.5, 5 or 7 inches, open axes, no gridlines, colours that colour-blind readers can tell apart, a log axis with a line at 1 for a ratio, and no title inside the figure. JAMA puts the title in the legend below the figure, and the legend must also say:

- Forest plot of the sites: a filled square is a site in the pooled estimate, sized by its weight. An open square is a site with an estimate that is left out (`outcome_models_by_site.csv` says why). The diamond spans the confidence interval of the pooled estimate. The line below it is the prediction interval. An arrow marks an interval that goes on beyond the axis.
- Forest plot of the definitions: a filled square is a pooled estimate. An open square is the estimate of one site alone.
- Delivery: a dot with its interval for each hospital, ordered by the share. The solid line is the pooled share and the dashed lines are its confidence interval. Hospitals are numbered by rank and not named.

The labels follow `CONFIDENCE_LEVEL`. No "favors" labels are drawn under the axis: the outcome models test the signature and do not estimate the effect of a trial ([outcomes.md](../../docs/outcomes.md)).

## The methods, and the choices that are draft defaults

The statistician can say yes or no to each of the 41 lines. The name in capitals is the setting in `combine_sites.R`. The study will have 10 to 15 sites and more than 20 hospitals. Where other projects of the CLIF consortium made the same choice, the line says so.

### Model estimates of the sites

The script pools the log of each SAT and SBT ratio (odds ratio, hazard ratio, subdistribution hazard ratio, rate ratio) across the sites. This is a two-stage analysis: each site fits the model, and the coordinating center pools the site estimates. It loses some precision against one model of all patients (Burke 2017 [11]; Fabiane 2026 [12]).

1. **Main model: random effects**, as CLIF-culture-practices and CLIF-HROHCA have it.
2. `POOLING_METHOD <- "REML"`: the variance between the sites by restricted maximum likelihood (Langan 2019 [1]).
3. `INTERVAL_METHOD <- "adhoc"`: the Hartung-Knapp interval, with a standard error that is never smaller than the usual one (Röver 2015 [5]; Jackson 2017 [6]). Plain Hartung-Knapp (`"knha"`) can be too narrow when the estimates lie close together (Partlett 2017 [2]).
4. `MIN_SITES_FOR_PREDICTION <- 10` and `PREDICTION_INTERVAL <- "metafor"`: a prediction interval from 10 sites on. With fewer it is unreliable (Mátrai 2026 [7]; Partlett 2017 [2]). CLIF-culture-practices gives one from 3 sites on. metafor computes it with (sites - 1) degrees of freedom, which is its own rule for the Hartung-Knapp test; `"Riley"` gives (sites - 2), as Higgins 2009 [8] and Riley 2011 [9] have it.
5. Heterogeneity: tau-squared, I-squared with its Q-profile interval, and Q with its degrees of freedom and P value (Higgins 2002 [10]). With few sites Q has little power and I-squared is uncertain.
6. `CONFIDENCE_LEVEL <- 0.95`, for every interval and every figure label.
7. **Sensitivity A, common effect** (columns `common_`): the inverse-variance estimate, which takes one true value for all sites.
8. **Sensitivity B, Bayesian** (columns `bayes_`; `BAYES_TAU_PRIOR_SCALE <- 0.5`): a random-effects model with a half-normal prior with scale 0.5 on the standard deviation between the sites, on the log scale, and a flat prior on the mean (package bayesmeta [21]). `bayes_estimate` is the posterior median, the interval is the central credible interval, which stays the same interval when it is turned into a ratio, and `bayes_tau` is the posterior median of that standard deviation. It is computed, not simulated, so every run gives the same numbers. With fewer than 5 sites in a pooled estimate the interval of choice 3 is very wide, and the Bayesian row is then the one to read (Friede 2017 [22]; Röver 2015 [5]; Seide 2019 [4]; Weber 2021 [3]).
9. **Sensitivity C, one site left out** (`outcome_models_leave_one_out.csv`): each primary model without each of its sites in turn, from three sites on.
10. **Sensitivity D, all sites** (columns `all_sites_`): the same pooled estimate over all sites with the model family and the outcome definition of most sites, whatever their covariates. The main estimate keeps `REQUIRE_SAME_COVARIATES <- TRUE`, because odds ratios and hazard ratios adjusted for different covariates do not estimate the same quantity (Daniel 2021 [23]).
11. **One site with an estimate**: that site's estimate, marked `pooled = FALSE`, with its own 95% limits; at another level, with normal limits from its standard error. **No site**: an empty row. A model that a site could not fit is left out, and is never counted as zero.
12. **Which sites share a specification.** A site is pooled only when its model family, its outcome definition, and the covariates it asked for with their reference levels are those of more than half of the fitted sites. Without a majority nothing is the reference, and no site of that model is pooled. A site drops a 0/1 covariate when fewer than 10 of its patients are in the smaller group, or when it has one value only: adjusting for a covariate that (almost) nobody has changes nothing, so such a site estimates the same quantity and is pooled, and the reason in `disposition.csv` names the covariate. A covariate dropped for another reason is another specification. A site whose count model fell back to quasi-Poisson is not pooled with negative binomial sites. `methods_as_run.txt` says, model by model, how many fitted sites were left out.
13. `EXPECTED_DEFINITIONS_VERSION <- "this checkout"` and `POOL_OTHER_VERSIONS <- FALSE`: the sites must have run the definitions version of the checkout that holds this script (`config/abtrise_params.yaml`). A site with another version, with none, or with a run that was not complete is set aside. CLIF-HROHCA stops when the versions differ; here the other sites are still pooled. `NULL` expects the version of more than half of the sites and stops when there is none.
14. `ACCEPTED_CHECKSUMS <- character(0)`: a file is used only when its checksum is the one in the site's manifest. Two sites with the same expected files are both set aside.
15. `PRIMARY_MODELS` and `SECONDARY_MODELS`: the discrete-time and Fine-Gray models of Analysis 3, ventilator-free days among survivors and ICU stay are primary; the Cox model, alive at 28 days and mortality are secondary (D-89). The landmark models are pooled in their own file: whether they become the main episode analysis is the statistician's decision (D-88).
16. Which models are pooled at all (`MODEL_FILES`): the main models, the four other rules for the end of ventilation, the other definitions of death, complete rows and episode means. Only SAT and SBT terms are pooled, not covariates. The one exception is Analysis 6, where the covariates are the question: which patients get a trial. Its coefficients are pooled one by one, without the Bayesian sensitivity (D-99).
17. The label "Rate ratio" for the negative binomial models of ventilator-free days and ICU stay. For the zero-truncated model it is the ratio of the means before truncation.
18. No correction for the number of models and definitions.
19. A site's numbers must be on the right scale: `log_estimate` is the log of `estimate`, and the limits span at least 1.9 standard errors on each side. A row that fails is "not usable". There is no upper limit, because after Rubin's rules with few copies the factor can be large.
20. **Multiple imputation stays within the site**: Rubin's rules at the site, then the pooling here. The site's standard error is taken as known, which ignores the degrees of freedom of Rubin's rules; with 20 copies that is negligible. The literature search found no paper that studies this order.
21. Beside each estimate stand the patients or days, the hospitalizations and the events of its sites, added up from the sites' model files. A number that a site hid makes the sum empty, and `note` says where.

### Table 1

22. Counts add up. The denominator of a level holds every site that reports the variable, also a site without that level. The pooled mean is the mean of the site means, weighted by the number of patients with a value. The pooled SD combines the spread within the sites and the spread of the site means: `SD^2 = [ sum (n_i - 1) * SD_i^2 + sum n_i * (mean_i - mean)^2 ] / (N - 1)`. It is the SD that all patients in one table would give, and the test checks that. A site with patients and no mean makes the pooled mean unknown.
23. **A hidden level has a range.** What the hidden levels of one site hold together is known: the group, less the patients without a value, less the levels that are shown. With k hidden levels, each holds at least 1 and at most that remainder less the (k - 1) others. When the number without a value is hidden too, it lies between 1 and 10. The pooled row then gives `n_low` and `n_high`, `percent_low` and `percent_high`, a cell such as "412 to 428 (3.1 to 3.2)", and how many sites hid the level.
24. **Medians and quartiles come from ranges of values** (`table1_ranges.csv` of each site), never from the medians of the sites. For a whole number, such as a score, each quartile is computed twice, with every patient at the start of his range and at its end: the true quartile lies between the two (`_low`, `_high`) and is given when they agree. For a measured value the count of each range is also spread evenly over its width, which adds up sites with different ranges, and the quartile is read off that distribution, as CLIF-epi-of-sedation does for ranges that are the same at all sites.
25. `TABLE1_PERCENT_OF <- "known values"`: the percent of a category is of the patients with a known value. `"all"` is of all patients in the group.
26. `TABLE1_DIGITS <- 1`. Numbers are written without a thousands separator.

### Agreement and delivery

The flowsheet is an imperfect reference standard. The script reports positive, negative and overall percent agreement, the predictive values and kappa, and gives the four cells, so that a reader can judge the agreement from several sides (McHugh 2012 [15]; Chen 2009 [16]).

27. **Summed cells.** The cells of the hospitals are added up, and each metric and kappa comes from the sums (`from_summed_cells`; percent, and kappa from -1 to 1). `agreement_measures.csv` has these and more with a jackknife interval: each hospital is left out in turn, and the interval is the estimate +/- t(hospitals - 1) * standard error, from `MIN_HOSPITALS_FOR_MODEL` hospitals on. Leaving out whole clusters holds up with few clusters of unequal size (MacKinnon 2023 [25]). In 2,000 made-up studies for each setting, with 5 to 30 very unequal hospitals, it covered the true kappa, F1 score and positive agreement 91% to 94% of the time. Kappa stands beside the prevalence and the positive and negative agreement (Byrt 1993 [26]; Cicchetti 1990 [27]). Gwet's AC1 is not reported: it does not replace kappa (Vach 2023 [28]). The statistician confirms.
28. **Between hospitals: a binomial mixed model on the counts**, with a random intercept for each hospital of each site (Stijnen 2010 [13]), as 021_vasoactive-epi and CLIF_Proning_ICD10_Validation have it. It needs no correction for a hospital with a share of 0% or 100%. `share_pooled` is the share at a hospital with an average effect, which is not the share of all days. `MIN_HOSPITALS_FOR_MODEL <- 5`: with fewer hospitals the variance between them cannot be estimated, and the row gives the summed counts (choice 31).
29. **Main interval of that share** (`conf.low`, `conf.high`): on the logit scale, estimate +/- t(hospitals - 1) * Wald standard error * sqrt(hospitals / (hospitals - 1)). **Sensitivity**: the profile likelihood interval (`profile.low`, `profile.high`), which CLIF_Proning_ICD10_Validation uses. No paper was found that tests these intervals for a share with few hospitals, so the choice rests on a simulation of the study team on made-up hospitals, at a nominal 95%. Over 12 settings (5, 10 and 20 hospitals; shares of 0.35 and 0.85; a standard deviation between hospitals of 0.3 and 0.8; 600 runs each) the t interval covered the true share 93% to 97% of the time and the profile likelihood interval 89% to 95%. With 5 hospitals a parametric bootstrap covered 84%, so it is not used. With more than 20 hospitals the intervals are close: this matters mostly for Analysis 2, which fewer hospitals can run. The statistician confirms.
30. **How much the hospitals differ**: the variance between hospitals on the logit scale (`tau2`), the median odds ratio (Larsen 2005 [14]; Austin 2017 [24]) and the intraclass correlation on the latent scale (Merlo 2006, PMID 16537344). Their limits (`.low`, `.high`) come from the profile likelihood interval of the standard deviation between hospitals, carried through the formulas. A lower limit that the profile cannot find is 0, and 1 for the median odds ratio. In the same simulation that interval covered 88% to 94% with 5 hospitals, 92% to 94% with 10 and 94% to 95% with 20: with fewer than 10 hospitals these limits are somewhat too narrow.
31. **When the model is not fitted** (fewer hospitals than choice 28 asks for, every hospital the same, no variation found, no convergence): the summed counts with the interval of `COUNT_INTERVAL <- "Wilson"` (`"exact"` is Clopper-Pearson; Newcombe 1998 [17]). That interval takes the days as independent and is too narrow, and the row then describes all days, not a hospital with an average effect. The column `method` says which was used in each row, and why.
32. **The days of one patient are taken as independent** everywhere here: in the interval of the summed counts, in the interval of each hospital in the figure, and in the mixed model, where it raises tau-squared, the median odds ratio and the intraclass correlation slightly, more so in small hospitals. Only a site can resample its patients.
33. **Main: each agreement metric has its own model**, as CLIF_Proning_ICD10_Validation has it; it needs fewer hospitals. **Sensitivity**: positive and negative percent agreement in one model with two hospital effects and their correlation (Reitsma 2005 [18]; columns `bivariate_`), with Wald limits on the logit scale, when at least `MIN_HOSPITALS_FOR_BIVARIATE <- 10` hospitals have days of both kinds.
34. The hospital is the only level of the model. Hospitals are not nested in sites, and no covariate is in it.
35. **Hospitals with a hidden cell are kept.** A site hides a cell of 1 to 10 days, so without these hospitals the results would miss small hospitals and those with few trials. The row of the site less the hospitals that are shown gives their days. They enter as one row, and count as one hospital in the models and in the spread of the hospitals. When the row of the site has a hidden cell too, they are left out of every metric of that definition, and `n_hospitals_left_out` says how many.
36. The hospital rows of Analysis 2 are compared with the site row for the definitions without a hidden cell. A difference, hospital rows without a site row, a cell that was never known, or a check that fails sets the file aside.
37. `MIN_DAYS_FOR_RANGE <- 30`: the lowest and highest hospital, the median and the quartiles count hospitals with at least 30 days in the denominator. The model uses every hospital.
38. `DELIVERY_FIGURE_DEFINITION <- "Main"`. S8 has a rate and no model, and is pooled here like the other definitions.

### Ventilator-free days and ICU stay

39. Each site sends how many patients have a number of days in each range, and merges neighbouring days until a range holds at least 11 patients. The ranges of the sites are added up. Each quartile is computed twice, with every patient at the start of his range and at its end (R `quantile`, type 7): the true quartile lies between the two (`_low`, `_high`), and is given when they agree. A quartile in the open last range is given as ">" and the day before the range starts. The cell shows a range as "3 to 4 (2; >4)". The delivery groups do not overlap, so "All groups" is their sum.
40. A group of a site with fewer than 11 patients has no count: it is left out, and `note` names the site.

### Running it

41. `FIGURE_WIDTH <- 7` and `SHOW_WEIGHTS <- TRUE` for the figures; `EXPECTED_SITES <- NULL`, the sites of the study, so that a site without a folder gets a row in `disposition.csv`; `CORES`, which changes the time and not the results.

### What the script takes as given

- **The sites hold different hospitals and patients.** The script can only see when two sites sent the same files.
- **The pooled estimate is weighted by precision.** It is not the estimate for an average patient of the consortium.
- **The sites' own releases are safe.** See the statement at the top.

## The tables and figures of the paper

`manuscript.R` makes every table and figure of the paper from the pooled results, in the style of JAMA. It estimates nothing: each number comes from a file of `combine_sites.R` or `second_round.R`.

```bash
Rscript code/coordinating/manuscript.R <output folder of combine_sites.R> [<output folder of second_round.R hospitals>]
```

It makes two folders inside the first one. They need the packages `flextable` and `officer`, which are in `renv.lock`.

| Folder | What it holds |
|---|---|
| `manuscript_tables/` | `main_tables.docx`, `supplement_tables.docx`, each table as CSV, and `results_text.docx`: sentences for the Results section with their numbers |
| `manuscript_figures/` | Each figure as PDF and PNG, and `figure_legends.docx` |

| Item | Content |
|---|---|
| Table 1 | The patients: all, and those eligible for each trial |
| Table 2 | Agreement of the signature with the flowsheet |
| Table 3 | The outcomes of patients with and without a trial found |
| Figure 1 | Flow of hospitalizations and ventilator days |
| Figure 2 | Delivery in each hospital, adjusted for case mix when the second round is given |
| eTables 1 and 2 | Why a day is not eligible; every line of Table 1 |
| eTables 3 and 4 | Patients eligible for an SAT or an SBT, with and without a trial found |
| eTables 5 and 6 | The hospital-years that chart the trial, beside the others; every measure of agreement |
| eTables 7 and 8 | Agreement and delivery under each definition of the trials |
| eTables 9 and 10 | The known-effect test and the models from 48 hours; the checks of the outcome models |
| eTables 11 to 13 | Heterogeneity; each site left out in turn; quartiles of ventilator-free days and ICU stay |
| eFigure 1 | Agreement with the flowsheet in each hospital |
| eFigure 2 | The factors that go with delivery of a trial |
| The next eFigures | One outcome each, under every definition of the trials |
| The last eFigures | One primary outcome and trial each, site by site |

**Only these two folders may leave the coordinating center.** A count of 1 to 10 is printed as "<11", and a number that would give it back as "NR" (D-98). A hospital with such a count has no dot in the figure of agreement. Sites and hospitals are numbered. `site_numbers.csv`, which names the sites, stays with the pooled results. Look through both folders before you send them.

Figure 1 and eTable 1 count every ventilator day. All analyses, and so every other item, use ventilator days 1 to 28. The items say so. When the two numbers of eligible days differ by 1 to 10, the script prints `LOOK`: leave one of them out.

An item that cannot be made is named with the reason, and the script then ends with status 2. With two sites, eTable 12 cannot be made.

`results_text.docx` is a start for the authors. It states numbers only. The interpretation belongs in the Discussion.

`tests/test_manuscript.R` checks the numbers of the tables on made-up results.

## Not possible from the shared files

- **An interval for the agreement and the delivery that respects patients.** The sites resample whole hospitalizations. The coordinating center has one table per hospital, and the jackknife of choice 27 leaves out whole hospitals.
- **One model of all patients** (a one-stage analysis), and any model with a covariate that the sites did not fit.
- **Adjusted delivery between hospitals across sites.** The risk-adjusted rates of Analysis 6 come from each site's own model with its own reference patient, so they cannot be compared between sites. The mixed model here is unadjusted.
- **A joint test of several coefficients across sites.** `model_vcov_a345.csv` holds the covariances, and nothing here uses them yet.
- **The days of an ICU stay in the open last range**, so a quartile there is only known to lie above it. The mean stay is in Table 1, which the sites compute from every day.
- **A check that two sites do not share patients or hospitals.**

## The second round: the hospitals of all sites (D-97)

`second_round.R` has two steps, one before and one after a short run at each site. [changes-r.md](../../docs/changes-r.md), section 2.15, has the commands. The method is that of the CLIF proning study (Crit Care Med 2026, doi:10.1097/CCM.0000000000007148). The folders of the sites are checked as above. All sites must have used the same coefficient file: its checksum is in each site's table. The choices that are draft defaults: maximum likelihood in place of Stan with weakly informative priors, limits of the median odds ratio by profile likelihood, and hospitals not nested in sites. The coefficient file is a result of the study. Send it to the sites, and never put it in this repository.

## Not built yet

- **The pooled cumulative incidence of extubation.** The sites' curves step at their own days, start at zero, where the complementary log-log scale has no value, and would need one pooled model for each day with a standard error carried to that scale. That is not simple, so it is left out for now.
- The pooled age-under-65 models and the models without a hospital term.
- Analysis 6: the pooled hospital models and their figures.
- A negative control outcome: the statistician decides.

## Where the pooling code comes from

Other projects of the CLIF consortium pool aggregate results in the same way. This code follows their approach and names the file at each function. The functions are written for the files and the names of this study.

| Project and file | What is taken from it | License file |
|---|---|---|
| `CLIF-culture-practices`: `utils/pooling.R`, `code/11_pool_site_trends.R` | `rma.uni` with REML and the test `"adhoc"`; the refusal of identifier and date-time columns; manifest checksums; a new or empty output folder; the check that the inputs did not change during the run | MIT |
| `CLIF-HROHCA`: `code/post_processing/pool_aim2.R`, `reconcile_aim_cohorts.R` | The same pooling call; the check of the version of the sites; quartiles rebuilt from count tables; Table 1 counts added up; the check of the patient numbers of each site | Apache 2.0 |
| `021_vasoactive-epi`: `code_for_pooled_data/00_pool_load.R`, `01_pool_table1.R`, `03_pool_hospital_variation.R` | One folder per site; hospital rows that add up to the site row; Table 1 from sums; the binomial mixed model of the hospitals with the median odds ratio and the intraclass correlation | None in the repository |
| `CLIF_Proning_ICD10_Validation`: `code/result_aggregation/federated_sensitivity_metric_analysis.Rmd` | The binomial mixed model on the cells of a 2x2 table, one model per metric, with a profile likelihood interval | Apache 2.0 |
| `CLIF-epi-of-sedation`: `code/agg/_table1_helpers.py` | A quartile read off the added-up counts of ranges, with a straight line within a range | Apache 2.0 |

Not taken from them: random numbers in place of masked cells, weighted medians of site medians, fixed-effect pooling by hand, and matching a file by the start of its name.

## References

The DOI or PubMed ID of each was returned by a literature search, by PubMed, or by `citation()` in R. Every PubMed ID was checked in PubMed on 2027-01-01. The year is that of the journal volume.

1. Langan D, et al. A comparison of heterogeneity variance estimators in simulated random-effects meta-analyses. Res Synth Methods. 2019;10:83-98. doi:10.1002/jrsm.1316
2. Partlett C, Riley RD. Random effects meta-analysis: coverage performance of 95% confidence and prediction intervals following REML estimation. Stat Med. 2017;36:301-317. doi:10.1002/sim.7140
3. Weber F, et al. Interval estimation of the overall treatment effect in random-effects meta-analyses. Res Synth Methods. 2021;12:291-315. doi:10.1002/jrsm.1471
4. Seide SE, Röver C, Friede T. Likelihood-based random-effects meta-analysis with few studies. BMC Med Res Methodol. 2019;19:16. doi:10.1186/s12874-018-0618-3
5. Röver C, Knapp G, Friede T. BMC Med Res Methodol. 2015;15:99. PMID 26573817
6. Jackson D, et al. Stat Med. 2017;36:3923. PMID 28748567
7. Mátrai P, et al. Assessing the properties of the prediction interval in random-effects meta-analysis. Res Synth Methods. 2026;17:517-537. doi:10.1017/rsm.2025.10055
8. Higgins JPT, Thompson SG, Spiegelhalter DJ. A re-evaluation of random-effects meta-analysis. J R Stat Soc Ser A. 2009;172:137-159. doi:10.1111/j.1467-985x.2008.00552.x
9. Riley RD, Higgins JPT, Deeks JJ. BMJ. 2011;342:d549. PMID 21310794
10. Higgins JPT, Thompson SG. Stat Med. 2002;21:1539. PMID 12111919
11. Burke DL, Ensor J, Riley RD. Meta-analysis using individual participant data: one-stage and two-stage approaches, and why they may differ. Stat Med. 2017;36:855-875. doi:10.1002/sim.7141
12. Fabiane SM, et al. The need for fully-effective federated analytics of data sources for clinical trials. Int J Popul Data Sci. 2026;11:3201. doi:10.23889/ijpds.v11i1.3201
13. Stijnen T, et al. Stat Med. 2010;29:3046. PMID 20827667
14. Larsen K, Merlo J. Am J Epidemiol. 2005;161:81. PMID 15615918
15. McHugh ML. Interrater reliability: the kappa statistic. Biochem Med. 2012;22:276-282. doi:10.11613/bm.2012.031
16. Chen G, et al. Measuring agreement of administrative data with chart data using prevalence unadjusted and adjusted kappa. BMC Med Res Methodol. 2009;9:5. doi:10.1186/1471-2288-9-5
17. Newcombe RG. Stat Med. 1998;17:857. PMID 9595616
18. Reitsma JB, et al. J Clin Epidemiol. 2005;58:982. PMID 16168343
19. Viechtbauer W. Conducting meta-analyses in R with the metafor package. J Stat Softw. 2010;36(3):1-48. doi:10.18637/jss.v036.i03
20. Bates D, et al. Fitting linear mixed-effects models using lme4. J Stat Softw. 2015;67(1):1-48. doi:10.18637/jss.v067.i01
21. Röver C. Bayesian random-effects meta-analysis using the bayesmeta R package. J Stat Softw. 2020;93(6). doi:10.18637/jss.v093.i06
22. Friede T, et al. Res Synth Methods. 2017;8:79. doi:10.1002/jrsm.1217. PMID 27362487
23. Daniel R, et al. Biom J. 2021;63:528. doi:10.1002/bimj.201900297. PMID 33314251
24. Austin PC, Merlo J. Stat Med. 2017;36:3257. doi:10.1002/sim.7336. PMID 28543517. Cited for the median odds ratio only
25. MacKinnon JG, et al. Fast and reliable jackknife and bootstrap methods for cluster-robust inference. J Appl Econom. 2023. doi:10.1002/jae.2969. Found in a literature search; it is not in PubMed
26. Byrt T, et al. J Clin Epidemiol. 1993. doi:10.1016/0895-4356(93)90018-v. PMID 8501467
27. Cicchetti DV, Feinstein AR. J Clin Epidemiol. 1990. doi:10.1016/0895-4356(90)90159-m. PMID 2189948
28. Vach W, Gerke O. MethodsX. 2023. doi:10.1016/j.mex.2023.102212. PMID 37234937

Reference to be confirmed:

- The original papers of the Hartung-Knapp interval, of the Wilson score interval and of the Clopper-Pearson interval.
- The Q-profile interval of tau-squared and I-squared.
- Cohen's paper on kappa.
- The JAMA instructions for authors on figures, for the style of `theme_jama()`.
- A paper that tests intervals for a pooled share from a mixed model with few hospitals. The literature search found none (choice 29).
- A paper that studies multiple imputation within each site followed by pooling across sites. The literature search found none.
- A reporting guideline for the federated pooling of aggregate results. The literature search found none ([reporting.md](../../docs/reporting.md)).
