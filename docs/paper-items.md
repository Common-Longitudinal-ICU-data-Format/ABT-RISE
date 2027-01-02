# The items of the paper

For the PI, the co-authors and the statistician. This page follows each table, figure and sensitivity analysis of the paper from the site to the page. It was checked in the code on 2027-01-01, not copied from the documents (D-101, D-102).

- **Run:** every site computes it.
- **Shared:** it leaves the site with small counts hidden (D-93).
- **Pooled:** `combine_sites.R` or `second_round.R` puts the sites together.
- **Printed:** `manuscript.R` puts it in the paper or the supplement.
- **Tested:** the file in `tests/` that checks it on made-up data. "Run only" means that no test checks its numbers; the whole pipeline on synthetic data runs it.

## 1. What the first draft of the paper asks for

| Item of the draft | Status | Where, or why not |
|---|---|---|
| Table 1, age, sex, race, ethnicity | Ready | Table 1. The percents are of the patients with a known value. eTable 2 counts those without one |
| Table 1, preferred language | Added (D-101) | Table 1. The sites shared it before, and only the supplement printed it |
| Table 1, body mass index | Added (D-101) | Table 1. From the last weight and height of the hospitalization, which CLIF has |
| Table 1, primary admission diagnosis | **Question 1** | CLIF has the codes. Nobody has chosen the groups |
| Table 1, RASS before the trial | Added (D-101) | Table 1, as the mean over the ventilator days of the median of the day before |
| Table 1, CAM before the trial | **Question 2** | CLIF has it. The pipeline does not read it |
| Table 1, propofol, benzodiazepine, ketamine, dexmedetomidine, opioid | Added (D-101) | Table 1, each as given on the day before at least one ventilator day |
| Table 1, teaching hospital | Ready, as the hospital type of CLIF | Table 1: academic or community |
| Table 1, bed size, rural, census region | **Question 3** | CLIF has none of them |
| Table 1 by performance of a trial | Ready; one number corrected (D-101) | eTables 3 and 4, among the patients who were eligible for the trial |
| Table 2, the signature and the flowsheet | Ready (D-100) | Table 2, eTables 5 and 6, eFigure 1 |
| Table 2, a second algorithm | Ready | eTable 7 has every definition beside the main one |
| Figure 1, assembly of the sample | Ready | Figure 1, eTable 1 |
| Figure 2, confusion matrix | In Table 2 | The four cells are in Table 2. eFigure 1 shows the agreement of each hospital |
| Figure 3, variation between hospitals | Ready | Figure 2, eTable 8 |
| Figure 4, factors that go with delivery | Ready | eFigure 2 |
| Table S1, the codes for the exclusions | **Question 4** | In `config/abtrise_params.yaml`. Not printed as a table |
| Table S2, the flowsheet fields of each site | **Question 4** | Shared in `A2_flowsheet_coverage.csv` and `flowsheet_documented_years.csv`. eTable 5 prints the second |
| Figure S1, CONSORT | Ready | It is Figure 1 |

### Rules of the draft that the decision log replaced

The draft is older than the log. The log holds, and none of these came back as code.

| Rule of the draft | What holds now |
|---|---|
| Four hours of eligibility, from 22:00 to 06:00 | Six hours in a row, from 22:00 to 05:00 (DEV-01, D-81). S5 asks for 5 hours, S12 adds the hours up |
| A dose cut by half counts as an SAT | Not used. Every sedative of the rule must stop |
| Partial SAT | S1, the modified SAT: opioids may run |
| An SAT needs a RASS after it | Not a rule of the trial. `SAT_awakening_summary.csv` describes what followed |
| Stricter limits for an SBT | S4 (30 minutes), S10 and S11 (PEEP of 5), S14 (vasopressor limit of 0.1) |
| An SBT only in a stable patient | Part of the main rule: the SBT screen asks for it |

## 2. The sensitivity analyses

This is the list for the section "Sensitivity Analyses" of the paper.

| Analysis | What changes | Run | Shared | Pooled | Printed | Tested |
|---|---|---|---|---|---|---|
| S1 to S7, S9 to S14 | The definition of a trial, one change at a time ([outcomes.md](outcomes.md)) | Yes | Yes | Yes | eTable 7 (agreement), eTable 8 (delivery), one eFigure for each outcome | `test_sat.py`, `test_sbt.py`, `test_analysis_files.py`, `test_coordinating.R` |
| S8 | An extubation soon after the stop counts as an SAT. A rate, no model (D-76) | Yes | Yes | Yes | eTable 8 | `test_sat.py` |
| 2S3 to 2S6 | Agreement with the flowsheet screen, or on the days with a delivery entry | Yes | Yes | Yes | Delivery entry: Table 2 and eTable 7. Screen: not printed, because it checks the data and is no result | `test_coordinating.R` |
| 2S22, 2S23 | Agreement in hospital-years with half of the patients charted (D-100) | Yes | Yes | Yes | eTable 7 | `test_outcomes.R` |
| 2S24, 2S25 | Agreement in patients ventilated for at least 24 hours | Yes | Yes | **New** (D-102) | eTable 7 | `test_manuscript.R` (the label) |
| Age, agreement | Agreement below 65 years, and from 65 years on | Yes | Yes | **New** (D-102) | eTable 7 | `test_coordinating.R` |
| Age, outcomes | The outcome models in patients younger than 65 years | Yes | Yes | **New** (D-102) | eTable 10 | `test_coordinating.R`, `test_manuscript.R` |
| No hospital term | The outcome models without the hospital | Yes | Yes | **New** (D-102) | eTable 10 | `test_coordinating.R`, `test_manuscript.R` |
| Four checks of the extubation outcome | Which extubation counts, and a transfer on the ventilator (D-74) | Yes | Yes | Yes | eTable 10 | `test_first_extubation.py`, `test_outcomes.R` |
| Other definitions of death | Deaths only, without hospice; any recorded death | Yes | Yes | Yes | eTable 10 | `test_analysis_files.py`, `test_manuscript.R` |
| Complete rows | No imputation | Yes | Yes | Yes | eTable 10 | `test_models.R` |
| Episode means | Covariates as means over the ventilation, not at time zero | Yes | Yes | Yes | eTable 10 | Run only |
| Known-effect test | Four views of the daily model (D-87) | Yes | Yes | Yes | eTable 9 | `test_outcomes.R`, `test_coordinating.R` |
| Landmark of 48 hours | Patients still on the ventilator at 48 hours (D-88) | Yes | Yes | Yes | eTable 9 | `test_outcomes.R`, `test_coordinating.R` |
| The pooling | A common effect, a Bayesian model, and all sites | No | No | Yes | eTable 11 | `test_coordinating.R` |
| Each site left out | The primary models without one site | No | No | Yes | eTable 12, from three sites on | `test_coordinating.R` |

## 3. What the sites share and the paper does not print

Each of these is run and shared. None is pooled. [output/README.md](../output/README.md) has the files.

| Result | Recommended |
|---|---|
| The mean difference in ventilator-free days, in days | **Question 5** |
| How the first ventilation ended; reintubation; how the started trials went on | **Question 6** |
| The pooled cumulative incidence of extubation | Leave out. The coordinating center's [README](../code/coordinating/README.md) says why |
| Final liberation from a landmark, and the states by day (section 4.7 of script 345) | Leave out: eTable 9 has the landmark models, and these two answer the same question |
| Delivery by ventilator day, and by age group | Leave out, or one eFigure when a reviewer asks |
| What followed an interruption of sedation | Leave out: the paper says that the signature does not tell if a trial was passed |
| Analysis 6: with the ICU type, on complete rows, and the median odds ratio of each site | Leave out. The second round compares the hospitals of all sites (D-97) |
| Agreement by ventilator day; days with several flowsheet entries; other sets of days | Leave out: checks of a site |
| The rates of the signature and the flowsheet by hospital, as a correlation | Leave out: eFigure 1 has the agreement of each hospital |
| Missing values in each analysis | eTable 2 has the patients without a value. The rest stays a check of a site |

## 4. Questions

The statistician owns the statistical choices. None of these is coded.

1. **Primary admission diagnosis.** Which groups? *Recommended:* leave it out of this version. CLIF has the billing codes of the stay, which are set after discharge, so the line would not show why a patient was admitted. If the PI wants the line: the ICD-10 chapter of the code marked as primary, described as the billing diagnosis.
2. **CAM before the trial.** *Recommended:* leave it out. It cannot be assessed in a patient who is deeply sedated, so the missing values would depend on the sedation that the SAT is about.
3. **Bed size, rural or urban, census region.** *Recommended:* ask each site for these three facts on one form, and print them as one small table of hospitals, never beside a hospital's rate. Together they can name a hospital.
4. **Tables S1 and S2.** *Recommended:* print the exclusion codes from `config/abtrise_params.yaml` at the end, when no code can change any more, and one line for each site with the flowsheet fields it has.
5. **The difference in ventilator-free days, in days.** *Recommended:* pool it for the main outcome and print it in eTable 9 or 10. Readers know the result of the ABC trial in days (Girard 2008, PMID 18191684). The statistician first decides about the standard error: a site with few hospitals gives one that is too small.
6. **The endings of the first ventilation.** *Recommended:* one small table in the supplement with the number of extubations and of each competing event. The Fine-Gray model cannot be read without them.
7. **A count of 1 to 10 patients without a value.** The supplement hides it now, as D-98 says. In Table 1 a reader can still find it, because the levels of a category add up to the patients with a value. *Recommended:* say in the log that D-98 is about patients with a characteristic, not about missing values. To hide these too would take the two largest levels out of Table 1.
8. **A quartile from wide ranges.** When a site has few patients, its ranges are wide, and the pooled quartile is a guess within the range. On the synthetic data (392 patients a site) the upper quartile of the RASS was printed as 0.0, and the true one was -1.4. *Recommended:* print both ends of the range, as for whole numbers, when they are more than one step of the grid apart. With large sites this will be rare.
9. **Which days count in "a trial was found".** Table 3 and eTables 3 and 4 use ventilator days 1 to 28. The exposure of the episode models is the share of the eligible days of the whole first ventilation. *Recommended:* the same 28 days for both, when the statistician agrees.

## 5. What other papers report

Each paper was read in PubMed on 2027-01-01. Only what its abstract or full text says is given.

| Item | What the papers report | Here |
|---|---|---|
| Table 1 | STROBE asks for the number with missing data for each variable (item 14b; explanation in Vandenbroucke 2007, PMID 17941715) | eTable 2, new |
| Delivery | The percent of patients or days with a trial, by period or by group, and mixed models for hospitals or physicians (Horvat 2025, PMID 40504884; Grissom 2026, PMID 43082011). A median odds ratio with its interval, for physicians (Barker 2025, PMID 40393063) | Figure 2, eTable 8 |
| Outcomes | Time to extubation with Cox and Fine-Gray models, death as the competing event (Klompas 2016, PMID 27428482). Delivery on each day, and as the share of the eligible elements (Pun 2019, PMID 30339549) | Table 3, eTables 9 and 10 |
| How the ventilation ended | Each ending with its number: weaned, died on the ventilator, transferred (Pham 2023, PMID 36693401); extubation, trial, tracheostomy, death before an attempt (Burns 2021, PMID 33755077) | Question 6 |
| A rule on the electronic record | The cells and κ. [reporting.md](reporting.md#how-other-papers-compare-a-rule-on-the-electronic-record-with-a-human-record) has the list | Table 2 |
| Sensitivity analyses | Report them with their reason, their results and what follows from them (Thabane 2013, PMID 23855337, for trials). Of 256 studies of routine data, 59% had one. Of the 131 with clear results, 54% had a result that differed from the main one, and few discussed it (Xu 2025, PMID 40598156) | Section 2 |
