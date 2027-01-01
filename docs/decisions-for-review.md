# Decisions for review: what the code does, why, and who decided

For the clinical collaborators, the data scientist and the statistician. It lists every clinical decision in the code with its evidence, the recorded team meeting in which it was agreed, and its entry in the [decision log](DECISION_LOG.md).

**Who reads what**

| You are | Read | Then |
|---|---|---|
| A clinical collaborator | Sections 1 and 2 here | Tell the PI which decisions you disagree with, by their log ID |
| The data scientist who reviews the Python code | Section 3 here | [changes-python.md](changes-python.md), part C, and the tests it names |
| The statistician who reviews the R code | Section 4 here | [changes-r.md](changes-r.md), sections 1.0, 2.2 and 2.9 |
| A site that runs the code | Section 5 here | [README](../README.md) |

**How each decision is sourced**

- **Evidence** is a published source, by its PubMed ID. "Judgment" means that no study sets the number. A source "by analogy" studied something close, not the rule itself.
- **Meeting** is a recorded team meeting whose notes show the decision. The notes and transcripts are with the PI. They hold counts from site data, so this public repository repeats the decisions only.
- **PI** means the principal investigator decided it outside a recorded meeting. These need the team's review most.
- The same reasons are in the code: above each number in `config/abtrise_params.yaml`, and at the top of each rule file in `code/helper/`.

Recorded meetings used here: 2026-11-11, 2026-11-18, 2026-12-02, 2026-12-23 and 2026-12-30.

## 1. What to review first

### 1.1 PI decisions of 2027-01-01 that no meeting has discussed

The PI made these on 2027-01-01 and stated that nobody had seen a result of Analysis 3. They change the main SBT rule and the outcome of Analysis 3.

| Log | Decision | Replaces | Evidence |
|---|---|---|---|
| D-69 | Full support also holds volume support, APRV, and pressure support with a PEEP above 8. AVAPS is not full support | "A controlled mode, or pressure support above 8" (meetings of 2026-11-18 and 2026-12-02) | Modes of ventilation and of a trial: King 2026, PMID 42427835. Volume support and AVAPS: judgment |
| D-70 | The mode category Blow by on a ventilator is a T-piece | A T-piece only by device or mode name | CLIF 2.1 records a T-piece this way. No paper |
| D-71 | APRV never passes the PEEP limit. In the mode category Other, eligibility is "not known" | The PEEP column was read in every mode | In APRV the low pressure is not a PEEP: Jain 2016, PMID 27207149 |
| D-72 | Two PEEP sensitivities: the trial at a PEEP of 5 or less (S10), and the night at 5 or less (S11) | One sensitivity with both at once (meeting of 2026-11-18) | Trials used a PEEP of 5 or less: Burns 2024, PMID 39382222 |
| D-73 | Analysis 3 counts the first extubation unless death or a discharge to hospice follows within 48 hours | Three rules: 12 hours for a death (analysis plan, marked interim); hospice does not count in Analysis 3 (DEV-23); an extubation for comfort care counts (rules document of 2026-12-23) | Boles 2007, PMID 17470624; Torrini 2021, PMID 34782003. The 48 hours to hospice: judgment |
| D-73 | A discharge to hospice on the ventilator, a tracheostomy and leaving the hospital on the ventilator are competing events | These patients were censored | Andersen 2012, PMID 22253319; Austin 2016, PMID 26858290; Yehya 2019, PMID 31034248 |
| D-74 | Four checks of that outcome: every extubation counts; 7 days; hospice never counts; transfers censored | None | 7 days: Pham 2023, PMID 36693401 |
| D-75 | Counts of what each rule moves, and a table of reintubation after the first extubation. No model | None | Esteban 1999, PMID 9927366; Boles 2007, PMID 17470624 |
| D-78 | Dexmedetomidine may keep running during an SAT, and alone it does not make a day eligible. The reverse is the sensitivity S3 | The PI decision of 2026-12-30 that it must stop (DEV-17). This restores the rule of the meeting of 2026-12-23 | Some protocols let it run (Boncyk 2024, doi:10.1136/bmjopen-2024-086946). No study compares the two: judgment |
| D-79 | The weight for a dose charted without /kg: any weight of the patient, of any date. The nearest earlier one of the stay first, then a later one of the stay, then an earlier hospitalization, then a later one | Three steps, and no weight older than 365 days (D-46). Meeting of 2026-12-30: any weight of the stay | Judgment: the patient's own weight is closer than none |
| D-80 | A patient without any weight gets the median weight of the site, of the same sex. The dose is converted, and the day is not lost. Confirmed by the PI on 2027-01-01 | The dose was "not known" (DEV-19). It is the first of the two options of the meeting of 2026-12-30; the statistician's test is still due. A check with these doses as not known follows if the counts are not small | One value for a missing one hides its uncertainty: Austin 2021, PMID 33276049. Accepted for a yes/no screen; the count is reported |
| D-81 | Final: the six eligible hours of the night must be in a row, for SAT and SBT | Nothing: it confirms rule 9 of the rules document. The notes of 2026-11-18 said added up (section 1.2) | No trial or guideline sets a night rule: they screen once in the morning (Ely 1996, PMID 8948561; Girard 2008, PMID 18191684). Judgment |
| D-82 | Sensitivity S12: the six hours added up, in Analyses 2 to 5, and a count of the days that differ | None | One stray value fails six hours in a row; hourly vital signs often hold one (Maslove 2016, PMID 27509387). Consecutive or total changes who meets a definition (Macedo 2010, PMID 20562094) |
| D-76 | S8 (an extubation soon after the stop counts as an SAT) has a rate and no model | It ran in Analyses 4 and 5 | An exposure must not contain later information: Hernán 2016, PMID 27237061 |

### 1.2 Where the code differs from what a recorded meeting said

Each of these is a later decision of the PI. Please say whether you agree.

| Topic | The meeting | The code | Why, and the log |
|---|---|---|---|
| An infusion without a newer entry | 2026-12-23: proposed to count as running for 6 hours, to be confirmed by a colleague | 12 hours | No study sets the limit. 12 hours cover one entry per shift. PI, 2026-12-30, DEV-18. Still waiting for that confirmation |
| A vasopressor dose that cannot be converted | 2026-12-23: it does not pass the SBT screen. 2026-12-30: two options to test, an imputed weight or a minimum dose | Two cases since 2027-01-01. **No weight:** another weight of the patient, of any date, else the median weight of the site and sex (D-79, D-80). **A unit that cannot be read:** the dose is "not known", the day is neither eligible nor ineligible, and is counted apart | An inconclusive result is its own group (Shinkins 2013, doi:10.1136/bmj.f2778). PI, 2026-12-30, DEV-19, and 2027-01-01 |
| Minutes that make an SBT | 2026-11-18: two rows that span 30 minutes | 2 minutes is the primary, called "SBT initiation". 5 and 30 minutes are reported beside it | Rules document of 2026-12-23, rule 5. A nurse charts that a trial was started. 30 minutes are as good as 120 (Esteban 1999, PMID 9927366) |
| Six hours of eligibility | 2026-11-18: the notes say six hours, added up. They are an automatic summary, and the transcript no longer exists. The earliest eligible time they give fits both readings | Six hours in a row. Six hours added up is the sensitivity S12 | Analysis plan ("6 h continuous"); rules document of 2026-12-23, rule 9; PI, 2027-01-01, D-81 and D-82 |
| Days on comfort care | 2026-12-02: a sensitivity without them, at sites that map the code status | They stay in. No sensitivity | The PI dropped it on 2026-12-23: these days cannot be identified reliably (D-62). Since 2027-01-01 the 48-hour rule of D-73 covers the outcome |

### 1.3 Log entries whose source is not a recorded meeting

The log names "the study team" or "the PI" on 2026-12-15, 2026-12-18 and 2026-12-29. No meeting was recorded on those dates. The PI should say where each was decided: a message, an email or a call.

| Log | Decision | What a recorded meeting does show |
|---|---|---|
| DEV-01 | The night is 22:00 to 05:00 | Agreed on 2026-12-02 |
| DEV-02, DEV-03 | Nights outside the ICU count. A ventilator day needs 5 ventilated hours of the night | Nothing |
| DEV-04, DEV-05 | Only the first ventilation in the ICU is followed | 2026-12-23: the first episode for Analyses 3 to 6 |
| DEV-06, DEV-11 | Six hours of that ventilation in one ICU stay. No minimum ICU stay | 2026-12-23: six hours on the ventilator and six hours in the ICU |
| DEV-10 | A blank pressure support in the pressure support mode is CPAP, unless a high one is charted next | 2026-12-02: CPAP without a charted pressure support counts for the trial, not for the support before it |
| DEV-13 | Full support is needed for one hour of the night, not for all six | 2026-12-23: one hour before 05:00 |
| DEV-14, DEV-16 | Vasopressor without a usable dose. A return to the ventilator after a tracheostomy is a new episode | Nothing |

## 2. Every clinical decision, with its evidence and its meeting

### Cohort and ventilation

| Decision | Evidence | Meeting | Log |
|---|---|---|---|
| An intubation needs 15 minutes on the ventilator, an extubation 30 minutes off it | Judgment | 2026-11-11 (30 minutes), 2026-12-23 (15 and 30) | YAML: `imv.intubation_stable_min`, `imv.extubation_stable_min` |
| The first ventilation must last 6 hours, with 6 hours in one ICU stay | Judgment. Trials asked for 24 hours (Burns 2024, PMID 39382222) | 2026-12-23 | DEV-06, DEV-11 |
| The extubation must be in an ICU. The intubation can be anywhere | Judgment | 2026-12-23 | DEV-11 |
| A tracheostomy or trach collar in the first 24 hours of the admission excludes the patient | A tracheostomy is continued ventilation (Yehya 2019, PMID 31034248). 24 hours: judgment | 2026-11-18 | DEV-24; YAML: `cohort.trach_exclusion_hours` |
| Only the first ventilation is followed. VFD-28 and the ICU stay cover the whole stay | Judgment | 2026-12-23 | DEV-04, DEV-05 |
| A ventilator day runs from 05:00 to 05:00, so an extubation at 03:00 belongs to the day before | King 2026, PMID 42427835 | 2026-12-23 | DEV-21 |

### The night and the screen

| Decision | Evidence | Meeting | Log |
|---|---|---|---|
| The night is 22:00 to 05:00, and a trial can start from 04:00 | The screen is done before morning rounds (King 2026, PMID 42427835; Burns 2019, PMID 31604480). The hours: judgment | 2026-11-11 and 2026-11-18 (to 06:00), 2026-12-02 (to 05:00) | DEV-01 |
| Six hours in a row, for SAT and SBT | Judgment | 2026-12-02 (six hours) | Rules document of 2026-12-23, rule 9; YAML: `sat.eligibility_hours`, `sbt.eligibility_hours` |
| No paralytic, for SAT and SBT | Pham 2023, PMID 36693401 | 2026-11-18 | Analysis plan, P26 and P29 |
| A paralytic without a charted stop makes the day "not known" | Judgment | PI, 2026-12-31 | DEV-27 |
| A value never charted makes the day "not known", not eligible | Shinkins 2013, doi:10.1136/bmj.f2778 | Rules document of 2026-12-23 | DEV-25 |
| No exclusion for agitation, or after cardiac arrest | CLIF does not record them | 2026-11-18 | None |

### SAT

| Decision | Evidence | Meeting | Log |
|---|---|---|---|
| Eligible: on a continuous sedative or opioid in the night | Kress 2000, PMID 10816184 | 2026-12-02 | Analysis plan, P26 |
| Primary SAT: all sedatives and opioids off for 30 minutes. Modified: opioids may run | Girard 2008, PMID 18191684. 30 minutes: judgment | 2026-11-18, 2026-12-02 | Analysis plan, P27 |
| Ketamine is a sedative that must stop. Dexmedetomidine may keep running, and alone it does not make a day eligible | Ketamine: King 2026, PMID 42427835. Dexmedetomidine: judgment; some protocols let it run (Boncyk 2024, doi:10.1136/bmjopen-2024-086946) | 2026-12-23 | DEV-17, D-78 |
| A dose is carried 12 hours without a newer entry | Judgment | Differs from 2026-12-23: section 1.2 | DEV-18 |
| No RASS in the definition. Awake is a RASS of 0 or higher within 4 hours, as a description only | Sessler 2002, PMID 12421743; the 4 hours of the ABC trial (Alkhateeb, PMID 37981753) | 2026-11-18, 2026-12-02 | DEV-28 |

### SBT

| Decision | Evidence | Meeting | Log |
|---|---|---|---|
| Screen: FiO2 of 0.5 or less, SpO2 of 88% or more | ABC trial: Girard 2008, PMID 18191684 | Analysis plan | Analysis plan, P28 |
| Screen: PEEP of 8 or less | Judgment. An EHR phenotype used 7.5 (King 2026, PMID 42427835) | 2026-11-18 | Analysis plan, P28; D-67 |
| Screen: norepinephrine equivalents of 0.2 mcg/kg/min or less | Pham 2023, PMID 36693401. Conversion: Goradia 2021, PMID 33220576 | Analysis plan | Analysis plan, P28 |
| A trial is pressure support of 8 or less with PEEP of 8 or less, CPAP, or a T-piece | Boles 2007, PMID 17470624; Subirà 2019, PMID 31184740 | 2026-11-18 | Analysis plan, P31 |
| A trial is a step down from full support. A patient already on trial settings when the hours are reached has no trial that day | Judgment | 2026-11-11, 2026-12-23 | DEV-22 |
| Full support must have run 60 minutes without a break before the step, and for 60 minutes of the night | By analogy: Fernandez 2017, PMID 28936675 | 2026-12-23 | DEV-13, DEV-20 |
| Full support, T-piece, APRV, mode Other | Section 1.1 | PI, 2027-01-01 | D-69 to D-71 |
| The trial lasts 2 minutes (primary), 5 or 30 | Esteban 1999, PMID 9927366. 2 and 5 minutes: judgment | Differs from 2026-11-18: section 1.2 | Rules document of 2026-12-23, rule 5; YAML: `sbt.delivery_min_primary` |

### Outcomes

| Decision | Evidence | Meeting | Log |
|---|---|---|---|
| VFD-28 counts from the last liberation, needs 48 hours off the ventilator, and is 0 after a death by day 28. A death after day 28 keeps the days | Yehya 2019, PMID 31034248; Schoenfeld 2002, PMID 12163791 | 2026-12-30 | DEV-15 |
| A discharge to hospice counts as a death for 28-day survival, VFD-28 and the mortality of Analysis 5 | Kozar 2014, PMID 24553529; Prescott 2025, PMID 40202753; Law 2026, PMID 41849433 | 2026-12-02 | DEV-23 |
| The death comes from two sources, the discharge and the death record | Curtis 2018, PMID 29756355 | PI, 2026-12-30 | D-49 |
| The outcome of Analysis 3 and its competing events | Section 1.1 | PI, 2027-01-01 | D-73 |
| Agreement with the flowsheet uses only hospital-years in which at least 10% of hospitalizations have the trial charted. Sites without a flowsheet stay in the other analyses | Verification bias: Begg 1983, PMID 6871349. 10%: judgment | 2026-11-11 | D-61 |
| What happened before a patient was first eligible is counted, and nobody is excluded for it | None needed | 2026-11-11 | D-68 |

### Sensitivity analyses

[outcomes.md](outcomes.md) lists S1 to S12 and the four checks of Analysis 3. Their sources: S1 and S2 the analysis plan; S3 to S8 the rules document of 2026-12-23; S9 the PI, 2026-12-31; S10 and S11 the meeting of 2026-11-18 and the PI, 2027-01-01; S12 the PI, 2027-01-01.

## 3. For the data scientist: review of the Python code

**What changed on 2027-01-01.** [changes-python.md](changes-python.md), part C, has one entry for each change (C1 to C8), with the function and its test.

| Check | Where |
|---|---|
| The row rules for the SBT: full support, low support, T-piece, "not known" | `code/helper/sbt.py`: `full_support`, `low_support`, `on_t_piece_mode`, `respiratory_stable`, `support_unknown`. Tests: `tests/test_sbt.py` |
| The two PEEP sensitivities, and the counts of what each rule moves | `sbt.py`: `sensitivities`, `stricter_trial`, `rule_flags` |
| How the first ventilation ended, and its four checks | `code/helper/first_extubation.py`. Tests: `tests/test_first_extubation.py` |
| The search for stretches of time no longer sorts: the wide table must be sorted by hospitalization and time | `code/helper/trials.py`: `spells`. Steps 03 and 04 sort once after reading |
| New columns of File 2 for R | `A3_ending`, `A3_event`, `A3_time`, `A3_extubation_cancelled`, and the last three for each check |

**Run the tests:** `uv run --locked pytest`, then the whole pipeline on synthetic data, as the README describes. CI runs the tests on Linux, macOS and Windows.

**Please confirm on site data, as counts only:**

1. `sbt_rule_counts_<site>.csv`: how many days the mode category Other makes "not known", and how many trials come only from Blow by.
2. `a3_endings_<site>.csv`: how many patients left on the ventilator with no tracheostomy charted. A large number means the site does not chart the tracheostomy.
3. Whether the site's mode names for a T-piece are in `sbt.t_piece_names` of the YAML.

## 4. For the statistician: review of the R code

[changes-r.md](changes-r.md) is the full record. For this round:

| Read | For |
|---|---|
| Section 1.0 | The first item for the next meeting: the outcome models with the flowsheet trial, which the aim of the paper needs. Not coded |
| Section 2.2 | The outcome of Analysis 3: what the three models now count |
| Section 2.9 | The decisions of 2027-01-01, the four checks, the new files, and three questions for you |
| Section 5.1 | S8 without a model, and S10, S11 and S12 |

**What changed in the R files**

- `code/helper/plan.R`: `episode_events()` and `day_events()` read the events that step 05 decides. The third level of `event_fg` is `competing`. `A3_CHECKS` names the four checks.
- `code/ABTRISE_345_outcomes_c.R`: section 3.C fits the three models for each check.
- `code/helper/models.R`: the number of processes follows from the machine's cores and memory.
- `code/helper/imputation.R`: the predictors use the new names (`ended_today`, `hazard_competing`).
- Each helper says why its methods were chosen, with PubMed IDs.

**The coordinating center** must read `2027-01-01-rules-7` as the version, and `competing` in the cumulative incidence files.

## 5. For a site that runs the code

- Use a fresh clone and run from step 01. Files of an earlier version are refused.
- The first files to look at are named in the README, and in section 3 above.
- Share counts only, and review small counts before sharing. Do not put results of a site in this repository, an issue or a pull request.
