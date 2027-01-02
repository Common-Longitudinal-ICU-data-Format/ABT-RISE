# Coordinating center: combining the sites

A first draft, for the statistician's review on 2027-01-06. The statistician owns every statistical choice here. Each choice is one named setting at the top of `combine_sites.R`, marked as a draft default.

Each site runs the pipeline on its own data and shares one folder of aggregate files, `output_to_share/`. The coordinating center puts the folders of all sites side by side and runs one script. The script checks the folders, pools what can be pooled, draws the figures, and writes down what it did.

**The script never receives patient data.** It reads counts, means and model estimates. It refuses a file with a column that identifies a patient or holds a date and time (`patient_id`, `hospitalization_id`, `encounter_id`, `encounter_block`, `person_id`, `mrn`, and any name that ends in `_dttm`), and lists that file in `disposition.csv`. **It does not check a site's small counts.** That review is the site's, before it shares its folder ([README](../../README.md), "Send the results"). The outputs of this script hold counts per hospital, so review them in the same way before they leave the coordinating center.

## What it needs

- R with the packages of `renv.lock`: `dplyr`, `ggplot2`, `patchwork` and `lme4`.
- The package **`metafor`**. It is not in `renv.lock`, because the sites do not need it. Install it at the coordinating center: `install.packages("metafor")`. Without it no model estimate is pooled. The script then skips those products and says so. It does not use another method in its place.
- For the figures: R with Cairo (`capabilities("cairo")`), and Arial or a font with the same widths (Helvetica, Liberation Sans or DejaVu Sans). `methods_as_run.txt` names the font that was used.

## How to run it

Put the folder of each site into one input folder, one sub-folder per site. A sub-folder holds the shared files, or one folder `output_to_share/` with them. The name of the sub-folder is free: the site's name is read from its manifest.

```bash
Rscript code/coordinating/combine_sites.R <folder with one sub-folder per site> <output folder>
```

The output folder must be new or empty, so that no file of an earlier run stays beside the new ones. Keep it outside this repository: it holds results of the sites.

The script runs to the end when a product cannot be made. It prints what it skipped and why, and writes the same list into `methods_as_run.txt`.

The test uses made-up tables only:

```bash
Rscript --vanilla tests/test_coordinating.R
```

It needs `metafor`. GitHub does not run it, because `renv.lock` does not hold that package.

## What it writes

| File | What it holds |
|---|---|
| `disposition.csv` | Every site by every expected file and every model: `status` and `reason` |
| `methods_as_run.txt` | The methods and settings that this run used, in plain words; the package versions; what was made, skipped and refused |
| `outcome_models_pooled.csv` | One row per model and SAT or SBT term: the sites that contribute, the pooled ratio with its limits, tau-squared, I-squared, Q, the prediction interval, and the common-effect estimate |
| `outcome_models_by_site.csv` | The same estimates site by site, with the status of each, whether it was used, and its weight |
| `definitions_pooled.csv` | The same for every definition of the trials (Main and S1 to S14) and every outcome |
| `known_effect_pooled.csv` | The same for the views of the known-effect test (D-87) |
| `landmark_pooled.csv` | The same for the episode models from the landmark (D-88) |
| `table1_pooled.csv` | Pooled Table 1: the numbers, and a text cell as JAMA prints it, "No. (%)" or "Mean (SD)" |
| `agreement_pooled.csv` | Agreement of the signature with the flowsheet, one row per definition and metric |
| `delivery_pooled.csv` | The share of eligible days with a trial, one row per trial and definition |
| `delivery_by_hospital.csv` | The same share for every hospital, with its interval |
| `vfd_los_pooled.csv` | Median and quartiles of ventilator-free days and ICU stay, by delivery group and for all groups |
| `figures/forest_<model>_<term>` | One association: a row for each site and the pooled row |
| `figures/forest_definitions_<outcome>` | All definitions of the trials for one outcome |
| `figures/delivery_by_hospital` | Delivery in each hospital, ordered, with the pooled share |

Every figure is a vector PDF and a PNG copy.

### The statuses in `disposition.csv`

| Status | Meaning |
|---|---|
| `received` | The file is in the folder with the checksum of the site's manifest, or the model has an estimate that is pooled |
| `missing` | The file is not in the folder, or no file holds the model. A missing file is not a site without events |
| `not fitted` | The site could not fit the model. The reason is the one the site wrote in `warnings`. Such a model is never pooled and never counted as zero |
| `version differs` | The site ran another definitions version. Its results answer another question and are set aside |
| `specification differs` | The site's model has another family, or other covariates or reference levels than most sites (`model_specs_a345.csv`) |
| `checksum differs` | The file is not the one that the site's run wrote. It is set aside |
| `refused` | The file has a column that identifies a patient or holds a date and time. It is not read |
| `does not add up` | The hospital rows of the site do not add up to its site row (Analysis 2). The file is set aside |
| `not usable` | The standard error is not a positive number, or `log_estimate` is not the log of `estimate` |

A site that hides a small count changes the file, so its checksum differs. Review the file, then set `USE_CHANGED_FILES` to `TRUE`. A count that is empty stays unknown in every sum: it is not taken as zero.

### The figures

The figures follow the style that JAMA asks for (`theme_jama()` in `figures.R`): one sans-serif font, 8 point text and 10 point axis titles at the final width of 3.5, 5 or 7 inches, open axes, no gridlines, colours that colour-blind readers can tell apart, a log axis with a line at 1 for a ratio, and no title inside the figure. JAMA puts the title in the legend below the figure, and the legend must also say:

- Forest plot of the sites: a filled square is a site in the pooled estimate, sized by its weight. An open square is a site with an estimate that is left out (`outcome_models_by_site.csv` says why). The diamond spans the 95% CI of the pooled estimate. The line below it is the prediction interval. An arrow marks an interval that goes on beyond the axis.
- Forest plot of the definitions: a filled square is a pooled estimate. An open square is the estimate of one site alone.
- Delivery: a dot with its 95% interval for each hospital, ordered by the share. The solid line is the pooled share and the dashed lines are its 95% CI. Hospitals are numbered by rank and not named.

No "favors" labels are drawn under the axis: the outcome models test the signature and do not estimate the effect of a trial ([outcomes.md](../../docs/outcomes.md)).

## The methods, and the choices that are draft defaults

The statistician can say yes or no to each line. The name in capitals is the setting in `combine_sites.R`.

### Model estimates of the sites

The script pools the log of each SAT and SBT ratio (odds ratio, hazard ratio, subdistribution hazard ratio, rate ratio) across the sites. This is a two-stage analysis: each site fits the model, with multiple imputation pooled by Rubin's rules within the site, and the coordinating center pools the site estimates.

1. **Random effects**, with the common-effect estimate beside it as a sensitivity (columns `common_*`). A two-stage analysis loses some precision against one model of all patients (Burke 2017 [11]; Fabiane 2026 [12]).
2. `POOLING_METHOD <- "REML"`: the variance between the sites by restricted maximum likelihood (Langan 2019 [1]).
3. `INTERVAL_METHOD <- "adhoc"`: the Hartung-Knapp interval, with a standard error that is never smaller than the usual one (Röver 2015 [5]; Jackson 2017 [6]). Plain Hartung-Knapp (`"knha"`) can be too narrow when the estimates lie close together (Partlett 2017 [2]). With 2 to 4 sites this interval is very wide. A Bayesian model with a weakly informative prior on the variance between sites is the alternative in the literature (Weber 2021 [3]; Seide 2019 [4]). It is not built.
4. `MIN_SITES_FOR_PREDICTION <- 3` and `PREDICTION_INTERVAL <- "metafor"`: a prediction interval from 3 sites on, with (sites - 1) degrees of freedom (Higgins 2009 [8]; `"Riley"` gives (sites - 2), Riley 2011 [9]). The literature disagrees on the minimum: from 3 or 4 sites up to 10, and below 10 the interval is unreliable (Mátrai 2026 [7]; Partlett 2017 [2]). The statistician decides whether to report it.
5. Heterogeneity: tau-squared, I-squared with its Q-profile interval, and Q with its degrees of freedom and P value (Higgins 2002 [10]). With few sites Q has little power and I-squared is uncertain.
6. `CONFIDENCE_LEVEL <- 0.95`.
7. **One site with an estimate**: that site's estimate and limits, marked `pooled = FALSE`. **No site**: an empty row. A model that a site could not fit is left out, and is never counted as zero.
8. `REQUIRE_SAME_COVARIATES <- TRUE`: a site is pooled only when its model has the covariates and reference levels that most sites have ([outcomes.md](../../docs/outcomes.md)). A site drops a covariate it cannot estimate, so this can leave sites out. `FALSE` pools them and names them in `note`. The model family must always be the same: a site whose count model fell back to quasi-Poisson is not pooled with negative binomial sites. A site without `model_specs_a345.csv` cannot be compared and is left out.
9. `POOL_OTHER_VERSIONS <- FALSE`: a site with another definitions version is set aside. The expected version is the one most sites have, or `EXPECTED_DEFINITIONS_VERSION`.
10. `PRIMARY_MODELS` and `SECONDARY_MODELS`: the discrete-time and Fine-Gray models of Analysis 3, ventilator-free days among survivors and ICU stay are primary; the Cox model, alive at 28 days and mortality are secondary (D-89). The landmark models are pooled in their own file: whether they become the main episode analysis is the statistician's decision (D-88).
11. Which models are pooled at all (`MODEL_FILES`): the main models, the four other rules for the end of ventilation, the other definitions of death, complete rows and episode means. Only SAT and SBT terms are pooled, not covariates.
12. The label "Rate ratio" for the negative binomial models of ventilator-free days and ICU stay.
13. No correction for the number of models and definitions.

### Table 1

14. Counts add up. The pooled mean is the mean of the site means, weighted by the number of patients with a value. The pooled SD combines the spread within the sites and the spread of the site means: `SD^2 = [ sum (n_i - 1) * SD_i^2 + sum n_i * (mean_i - mean)^2 ] / (N - 1)`. It is the SD that all patients in one table would give, and the test checks that.
15. Medians and quartiles of the sites are not pooled. A weighted median of medians is not used.
16. `TABLE1_PERCENT_OF <- "known values"`: the percent of a category is of the patients with a known value. `"all"` is of all patients in the group.
17. `TABLE1_DIGITS <- 1`. Numbers are written without a thousands separator.

### Agreement and delivery

The flowsheet is an imperfect reference standard. The script reports positive, negative and overall percent agreement, the predictive values and kappa, and gives the four cells, so that a reader can judge the agreement from several sides (McHugh 2012 [15]; Chen 2009 [16]).

18. **Summed cells.** The cells of all hospitals are added up, and each metric and kappa comes from the sums (`from_summed_cells`; percent, and kappa from -1 to 1). No interval is given for them: the days of one patient are not independent, and only a site can resample its patients.
19. **Between hospitals: a binomial mixed model on the counts**, with a random intercept for each hospital of each site (Stijnen 2010 [13]). It needs no correction for a hospital with a share of 0% or 100%. `share_pooled` is the share at a hospital with an average effect, which is not the share of all days. Its interval is a profile likelihood interval. `tau2` is the variance between hospitals on the logit scale. The median odds ratio and the intraclass correlation on the latent scale describe how much the hospitals differ (Larsen 2005 [14]; Merlo 2006, PMID 16537344).
20. **When the model cannot be fitted** (one hospital, every hospital the same, no variation found, no convergence): the summed counts with the interval of `COUNT_INTERVAL <- "Wilson"` (`"exact"` is Clopper-Pearson; Newcombe 1998 [17]). The column `method` says which was used in each row, and why.
21. Each agreement metric has its own model. Positive and negative percent agreement are not pooled in one bivariate model (Reitsma 2005 [18]).
22. The hospital is the only level of the model. Hospitals are not nested in sites, and no covariate is in it.
23. `MIN_DAYS_FOR_RANGE <- 30`: the lowest and highest hospital count hospitals with at least 30 days in the denominator. The model uses every hospital.
24. The interval of each hospital in the figure uses `COUNT_INTERVAL` and treats the days as independent, so it is too narrow.
25. `DELIVERY_FIGURE_DEFINITION <- "Main"`. S8 has a rate and no model, and is pooled here like the other definitions.

### Ventilator-free days and ICU stay

26. The count tables are added up, and the median and the quartiles are those of all patients (R `quantile`, type 7). The delivery groups do not overlap, so "All groups" is their sum.
27. `ICU_STAY_CAP <- 60`: the sites write 61 for a stay of more than 60 days. A quartile above 60 is given as `>60`.

### What the script takes as given

- **The sites hold different hospitals and patients.** The script cannot check an overlap.
- **The pooled estimate is weighted by precision.** It is not the estimate for an average patient of the consortium.
- **The sites' own releases are safe.** See the statement at the top.

## The flow diagrams

The flow diagrams are added up in Python, not here. `code/helper/consort.py` has `pool()`, which adds the site files of one diagram and stops when their steps, parameters or definitions versions differ. Run it once for each of the four diagrams:

```bash
uv run python code/helper/consort.py <site A>/consort_cohort_<A>.json <site B>/consort_cohort_<B>.json --out <output folder>/flow
uv run python code/helper/consort.py <site A>/consort_vent_days_<A>.json <site B>/consort_vent_days_<B>.json --out <output folder>/flow
uv run python code/helper/consort.py <site A>/consort_sat_days_<A>.json <site B>/consort_sat_days_<B>.json --out <output folder>/flow
uv run python code/helper/consort.py <site A>/consort_sbt_days_<A>.json <site B>/consort_sbt_days_<B>.json --out <output folder>/flow
```

Each writes `consort_<diagram>_<sites>.json` and `.png`.

## Not possible from the shared files

- **An interval for the summed-cell agreement that respects patients.** The sites resample whole hospitalizations. The coordinating center has one table per hospital.
- **Pooled medians and quartiles of Table 1.** Only ventilator-free days and ICU stay have count tables.
- **One model of all patients** (a one-stage analysis), and any model with a covariate that the sites did not fit.
- **Adjusted delivery between hospitals across sites.** The risk-adjusted rates of Analysis 6 come from each site's own model with its own reference patient, so they cannot be compared between sites. The mixed model here is unadjusted.
- **A joint test of several coefficients across sites.** `model_vcov_a345.csv` holds the covariances, and nothing here uses them yet.
- **The ICU stay above 60 days**, and so a mean stay.
- **A check that two sites do not share patients or hospitals.**

## Not built yet

- Leaving one site out in turn, and other influence checks.
- A Bayesian interval for 2 to 4 sites.
- The pooled age-under-65 models and the models without a hospital term.
- Analysis 6: the pooled hospital models and their figures.

## Where the pooling code comes from

Other projects of the CLIF consortium pool aggregate results in the same way. This code follows their approach and names the file at each function. No line was copied: the functions are written for the files and the names of this study.

| Project and file | What is taken from it | License file |
|---|---|---|
| `CLIF-culture-practices`: `utils/pooling.R`, `code/11_pool_site_trends.R` | `rma.uni` with REML and the test `"adhoc"`; a prediction interval from 3 sites; the refusal of identifier and date-time columns; manifest checksums; a new or empty output folder; the check that the inputs did not change during the run | MIT |
| `CLIF-HROHCA`: `code/post_processing/pool_aim2.R` | The same pooling call; the check of the version of the sites; quartiles rebuilt from count tables; Table 1 counts added up | Apache 2.0 |
| `021_vasoactive-epi`: `code_for_pooled_data/00_pool_load.R`, `01_pool_table1.R`, `03_pool_hospital_variation.R` | One folder per site; hospital rows that add up to the site row; Table 1 from sums; the binomial mixed model of the hospitals with the median odds ratio and the intraclass correlation | None in the repository |
| `CLIF_Proning_ICD10_Validation`: `code/result_aggregation/federated_sensitivity_metric_analysis.Rmd` | The binomial mixed model on the cells of a 2x2 table, with a profile likelihood interval | Apache 2.0 |

Not taken from them: random numbers in place of masked cells, weighted medians of site medians, fixed-effect pooling by hand, and matching a file by the start of its name.

## References

The DOI or PubMed ID of each was returned by a literature search or by `citation()` in R. Every PubMed ID was checked in PubMed on 2027-01-01. The year is that of the journal volume.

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

Reference to be confirmed:

- The original papers of the Hartung-Knapp interval, of the Wilson score interval and of the Clopper-Pearson interval.
- The Q-profile interval of tau-squared and I-squared.
- Cohen's paper on kappa.
- The JAMA instructions for authors on figures, for the style of `theme_jama()`.
- A paper that studies multiple imputation within each site followed by pooling across sites. The literature search found none.
- A reporting guideline for the federated pooling of aggregate results. The literature search found none ([reporting.md](../../docs/reporting.md)).
