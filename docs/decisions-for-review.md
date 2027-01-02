# Decisions for review: what the code does, why, and who decided

For the clinical collaborators, the data scientist and the statistician. This document lists every clinical decision in the code with its evidence, the recorded team meeting in which it was agreed, and its entry in the [decision log](DECISION_LOG.md). It describes the definitions version `2027-01-01-rules-11`.

**What we ask you to decide or confirm**

| You are | Please | Read |
|---|---|---|
| Everyone | Read what kind of study this is, what it claims and how the paper is reported | [reporting.md](reporting.md) |
| A clinical collaborator | Say which of the 21 PI decisions of 2027-01-01 you disagree with. No meeting has seen them in this form | Section 1.1 |
| A clinical collaborator | Confirm that mortality is reported as a secondary outcome, and that extubation and ventilator-free days are the main known effects (D-89) | Section 1.1, the last table |
| A clinical collaborator | Say whether you agree where the code differs from a recorded meeting or from the rules document | Section 1.2 |
| The PI | Say where the decisions dated 2026-12-15, 2026-12-18 and 2026-12-29 were made | Section 1.3 |
| Everyone | Note the seven points that are still open | Section 1.4 |
| The data scientist who reviews the Python code | Check the rules, the tests and the count tables | Section 3, then [changes-python.md](changes-python.md), part C |
| The statistician who reviews the R code | Check the models, and answer the open questions | Section 4, then [changes-r.md](changes-r.md), sections 1.0, 2.2, 2.6, 2.9, 2.10 and 5.1 |
| The statistician | Decide which outcome analysis is the main one: the models of the plan, or the two proposed additions, the known-effect test (D-87) and the episode models from the landmark (D-88) | Section 1.1, the last table, then [changes-r.md](changes-r.md), section 2.10 and item M1 |
| A site that runs the code | Run from step 01 and look at the count tables | Section 5, then the [README](../README.md) |

When you answer the PI, name each decision by its log ID, such as D-79. Section 2 has every clinical decision, for reference.

**How each decision is sourced**

- **Log** is the ID of the decision in the decision log. DEV- entries are deviations from the analysis plan. D- entries are all other decisions.
- **Replaces** is the rule that held before. The log entry of that rule says that it was replaced.
- **Evidence** is a published source, by its PubMed ID. "Judgment" means that no study sets the number. A source "by analogy" studied something close, not the rule itself.
- **Meeting** is a recorded team meeting whose notes show the decision. The notes and transcripts are with the PI. They hold counts from site data, so this public repository repeats the decisions only.
- **PI** means the principal investigator decided it outside a recorded meeting. These need the team's review most.
- **Analysis plan** means the two Excel files of plan v8. IDs such as P26 are its rows.
- **Rules document** means the team document "SAT/SBT definitions: final rules" of 2026-12-23.
- The same reasons are in the code: above each number in `config/abtrise_params.yaml`, and at the top of each rule file in `code/helper/`.

Recorded meetings used here: 2026-11-11, 2026-11-18, 2026-12-02, 2026-12-23 and 2026-12-30.

## 1. What to review first

### 1.1 PI decisions of 2027-01-01 that no meeting has discussed

The PI made these 21 decisions (D-69 to D-89) on 2027-01-01. The PI stated that neither the PI nor the team had seen a result of an Analysis 3 model from any site. They change the main rules for the SBT and the SAT, the vasopressor screen and the outcome of Analysis 3. D-78 restores a rule of the team, and D-81 confirms one. D-83 makes the infusion limit of 12 hours final. D-83 to D-86 change no main rule: they add two sensitivities and a count table, and fix the bounds of a later check. D-87 and D-88 are proposals: two additions to the outcome analysis, for the statistician's review on 2027-01-06. They replace no model of the plan. D-89 makes mortality a secondary outcome and names the reporting guidelines of the paper.

**The SBT rules**

| Log | Decision | Replaces | Evidence |
|---|---|---|---|
| D-69 | Full support also holds volume support, APRV, and the pressure support mode with a PEEP above 8. AVAPS is not full support | "A controlled mode, or pressure support above 8" (meetings of 2026-11-18 and 2026-12-02) | Modes of ventilation and of a trial: King 2026, PMID 42427835. Volume support and AVAPS: judgment |
| D-70 | The mode category Blow by on a ventilator is a T-piece | A T-piece only by device or mode name (D-34) | CLIF 2.1 records a T-piece this way. No paper |
| D-71 | APRV never passes the PEEP limit. In the mode category Other, eligibility is "not known" | The PEEP column was read in every mode | In APRV the low pressure is not a PEEP: Jain 2016, PMID 27207149 |

**The SAT rule**

| Log | Decision | Replaces | Evidence |
|---|---|---|---|
| D-78 | Dexmedetomidine may keep running during an SAT, and alone it does not make a day eligible. Ketamine must stop. The reverse is the sensitivity S3 | The PI decision of 2026-12-30 that it must stop (DEV-17). This restores the rule of the meeting of 2026-12-23 | Some protocols let it run (Boncyk 2024, doi:10.1136/bmjopen-2024-086946). The trials that showed a benefit stopped every sedative (Kress 2000, PMID 10816184; Girard 2008, PMID 18191684). No study compares the two: judgment |

**The vasopressor dose in the SBT screen**

| Log | Decision | Replaces | Evidence |
|---|---|---|---|
| D-79 | A dose charted without /kg is converted with a weight of the patient, in this order: the latest weight at or before the dose; the first later weight of the same hospitalization; the latest weight of an earlier hospitalization; the first weight of a later hospitalization. A weight of any age is used | Three steps, and no weight older than 365 days (D-46). Meeting of 2026-12-30: any weight of the stay | Judgment: the patient's own weight is closer than none. No study compares the orders |
| D-80 | A patient without a weight in any hospitalization gets the median weight of the site, of the same sex where sex is charted. The dose is converted, and the day is not lost. `dose_conversion_counts_<site>.csv` counts these doses | The dose was "not known" (DEV-19). It is the first of the two options of the meeting of 2026-12-30; the other was a minimum dose. The statistician's test of the two is still due | Judgment: no study has tested a rule for a missing weight at this dose limit. One value for a missing one hides its uncertainty (Austin 2021, PMID 33276049). Accepted for one yes/no screen; the count is reported. A further check is open (section 1.4) |
| D-84 | Sensitivity S14: a vasopressor limit of 0.1 for the SBT screen, in place of 0.2 mcg/kg/min of norepinephrine equivalents. SBT only: the SAT keeps its primary definition. It runs in Analyses 2 to 5 | Nothing: it is new. The main rule keeps 0.2 | The limit of 0.2 is the readiness criterion of WEAN SAFE (Pham 2023, PMID 36693401): it says who could be considered for weaning. In a cohort study, extubation on more than 0.1 mcg/kg/min was followed by more reintubation than extubation after vasopressors were stopped, and extubation on 0.1 or less was not (Zarrabian 2022, PMID 35107416): 0.1 is nearer to who is safe to extubate. The ABC trial (Girard 2008, PMID 18191684) is not a source for this limit: it allowed far less vasopressor |
| D-86 | Bounds for the later check of the median weight (D-80): 50 kg and 120 kg in place of the median weight, or the 5th and 95th percentile of weight by sex at the site. Predicted body weight from height is not used. Not coded | Nothing: it fixes the bounds of the check of D-80 before any count is seen | Judgment. Predicted body weight is a measure of lung size, not the weight a vasopressor dose is charted against |

**The six eligible hours of the night**

| Log | Decision | Replaces | Evidence |
|---|---|---|---|
| D-81 | Final: the six eligible hours of the night must be in a row, for SAT and SBT. A break restarts the clock | Nothing: it confirms rule 9 of the rules document. The notes of 2026-11-18 said added up (section 1.2) | No trial or guideline sets a night rule: they screen once in the morning (Ely 1996, PMID 8948561; Girard 2008, PMID 18191684). Judgment |
| D-82 | Sensitivity S12: the eligible hours of the night are added up, and six hours in all are enough, for SAT and SBT. It runs in Analyses 2 to 5. Two tables count the days that differ | Nothing: it is new | One stray value fails six hours in a row; hourly vital signs often hold one (Maslove 2016, PMID 27509387). Consecutive or total changes who meets a definition (Macedo 2010, PMID 20562094) |

**The infusion limit**

| Log | Decision | Replaces | Evidence |
|---|---|---|---|
| D-83 | Final: a running dose with no newer entry is carried for 12 hours. After the limit the dose is not known to run, and that moment is never read as a stop. Sensitivity S13: every running dose, of every drug, is carried for 6 hours, for SAT and SBT. It runs in Analyses 2 to 5. With 6 hours, a vasopressor whose dose has lapsed no longer counts as running, so some days pass the vasopressor screen sooner. A sedative that has lapsed no longer counts as running, so fewer days are SAT-eligible | Nothing: it confirms the 12 hours of DEV-18 and closes that open point. The meeting of 2026-12-23 proposed 6 hours, to be confirmed by a colleague; that answer never came (section 1.2) | Judgment: no study or charting standard sets either number. 12 hours covers a unit that charts an unchanged infusion once per shift. With 6 hours, a dose charted once before 22:00 lapses before 04:00, so that night cannot reach its 6 eligible hours, and eligibility would follow how often a unit charts. `dose_entry_gaps_<site>.csv` shows how often the running doses of each site go 6, 12 and 24 hours without a newer entry |

**Started trials, by how they went on**

| Log | Decision | Replaces | Evidence |
|---|---|---|---|
| D-85 | The main SBT definition needs 2 minutes: the trial started. The 30-minute definition (S4) means that the trial held. A table counts the started trials per hospital in three groups: held 30 minutes; ended with the ventilation before 30 minutes, for most by an extubation, so the trial was cut short and did not fail; and started, not sustained to 30 minutes, with the patient still on the ventilator. None is called "failed". No model | Nothing: it is new | Trials of 30 and of 120 minutes find the same patients (Esteban 1999, PMID 9927366), which supports 30 minutes for "held". A failure needs signs of distress, which the ventilator settings do not show. Only the last group can hold stopped or failed trials, and it also holds short changes of the settings that were never meant as a trial, such as suctioning or transport |

**The outcome of Analysis 3**

| Log | Decision | Replaces | Evidence |
|---|---|---|---|
| D-73 | Analysis 3 counts the first extubation unless death or a discharge to hospice follows within 48 hours | Three rules: 12 hours for a death (analysis plan, marked interim); hospice does not count in Analysis 3 (DEV-23); an extubation for comfort care counts (rules document) | Boles 2007, PMID 17470624; Torrini 2021, PMID 34782003. The 48 hours to hospice: judgment |
| D-73 | A discharge to hospice on the ventilator, a tracheostomy and leaving the hospital on the ventilator are competing events | These patients were censored | Andersen 2012, PMID 22253319; Austin 2016, PMID 26858290; Yehya 2019, PMID 31034248 |
| D-74 | Four checks of that outcome, each with one change: every extubation counts; death or hospice within 7 days; hospice never counts; a transfer on the ventilator ends the follow-up | Nothing: they are new. The first and the third keep the rules before D-73 visible | 7 days: Pham 2023, PMID 36693401 |
| D-75 | Counts of what each rule moves, and a table of reintubation after the first extubation. No model. Small counts are shown as they are | Nothing: they are new | Esteban 1999, PMID 9927366; Boles 2007, PMID 17470624 |
| D-77 | Step 05 decides once how the first ventilation ended, for the models, the counts and the reintubation table. An extubation that does not count is an event at the time of the extubation | R built the events from the death alone, and counted such an extubation at the time of the death | None needed: one definition. A discharge to hospice has no time of death |

**Sensitivity analyses**

| Log | Decision | Replaces | Evidence |
|---|---|---|---|
| D-72 | Two PEEP sensitivities: the trial at a PEEP of 5 or less (S10), and the night at 5 or less (S11) | One sensitivity with both at once (D-67; meeting of 2026-11-18) | Trials used a PEEP of 5 or less: Burns 2024, PMID 39382222 |
| D-76 | S8 (an extubation soon after the stop counts as an SAT) has a rate and no model | It ran in Analyses 4 and 5 (D-57) | An exposure must not contain later information: Hernán 2016, PMID 27237061 |

**What the outcome models are for, and how the paper is reported**

The paper validates the EHR signature and moves away from the human flowsheet as a gold standard. The outcome models are there to show that patients who get a trial that the signature detects have the better outcomes that the SAT and SBT trials showed. [reporting.md](reporting.md) has the reporting structure.

| Log | Decision | Replaces | Evidence |
|---|---|---|---|
| D-87 | Proposed, for the statistician's review: the known-effect test of the daily model. The discrete-time model of the plan is fitted for one trial at a time in four views: eligible days only (SBT and SAT); the SBT must hold 30 minutes; an SBT that the end of the ventilation cut short counts as no trial; and the trial of the day before (SBT and SAT). If the signature finds real trials, the association should hold in all views. If it is there on the same day and gone in the other views, the signature is finding the step-down before an extubation. It is still an association of one day's trial, not the effect of a trial | Nothing: it is new, and it replaces no model of the plan | The daily models of the plan compare a day with a trial with every other day, eligible or not, and the trial and the extubation can fall on the same day. A step-down made because the extubation was already planned then looks like a trial that works. An independent review of the models found this. It biases toward the expected result |
| D-88 | Proposed as the main episode analysis, for the statistician's review: the episode models from a landmark. The same five models (Analysis 3 Fine-Gray; Analysis 4, alive at 28 days and ventilator-free days; Analysis 5, ICU stay and death or hospice) are fitted on the patients still on the first ventilation 48 hours after intubation, with the trials counted up to that time only. Limits: fewer patients and events; nothing is said about what trials in the first 48 hours do for patients who left the ventilator before the landmark; ventilator-free days and ICU stay are still counted from intubation | Nothing: it replaces no model of the plan. The statistician decides on 2027-01-06 which analysis is the main one. The simpler landmark sensitivity of section 4.7 is unchanged (D-48) | The share of eligible days with a trial over the whole first ventilation is known only when the ventilation is over, and it is lower the longer the ventilation lasts. The exposure is computed from the follow-up it is meant to predict: immortal time (Hernán 2016, PMID 27237061; Dafni 2011, PMID 21586725). It biases toward the expected result |
| D-89 | Mortality is a secondary outcome: the death or hospice model of Analysis 5, and part 1 of Analysis 4 (alive at 28 days). The main known effects are extubation and ventilator-free days. No code changes: labels and text only | Nothing in the code: the models are unchanged. The analysis plan lists these models among its primary ones | Earlier extubation and more ventilator-free days are the most consistent known effects of SAT and SBT: paired SAT and SBT gave about 3 more days breathing without assistance in the ABC trial (Girard 2008, PMID 18191684). A shorter ICU stay is consistent. A mortality benefit was seen mainly in that one trial, at one year, so mortality is a weak target |
| D-89 | The paper follows STROBE with RECORD for the whole paper, and STARD 2015 for Analysis 2, the comparison with the flowsheet. The flowsheet is an imperfect reference standard, not a gold standard. The clustered-data items of TRIPOD-Cluster are used by analogy for reporting by hospital. TARGET is not used: the outcome analysis is not a target trial emulation | Nothing: it is new | STROBE: von Elm 2007, PMID 18064739. RECORD: Benchimol 2015, PMID 26440803. STARD 2015: Bossuyt 2015, PMID 26511519. TRIPOD-Cluster: Debray 2023, PMID 36750236. Validating algorithms in routinely collected data: Ehrenstein 2024, PMID 38754870 |

### 1.2 Where the code differs from a recorded meeting or from the rules document

Each of these is a later decision of the PI. Please say whether you agree. The rows with a log ID from D-69 on are also in section 1.1.

| Topic | The meeting | The code | Why, and the log |
|---|---|---|---|
| An infusion without a newer entry | 2026-12-23: proposed to count as running for 6 hours, to be confirmed by a colleague | 12 hours. 6 hours is the sensitivity S13 | No study sets the limit. 12 hours cover one entry per shift. PI, 2026-12-30, DEV-18. Final since 2027-01-01: the colleague's answer never came (D-83) |
| Full support before an SBT | 2026-11-18 and 2026-12-02: a controlled mode, or pressure support above 8 | Also volume support, APRV, and the pressure support mode with a PEEP above 8 | None of these are the settings of a trial. PI, 2027-01-01, D-69 |
| The weight for a vasopressor dose charted without /kg | 2026-12-30: any weight of the stay | Any weight of the patient, also of another hospitalization, and of any age | The patient's own weight is closer than none. PI, 2027-01-01, D-79 |
| A vasopressor dose of a patient without any weight | 2026-12-23: a dose that cannot be converted does not pass the SBT screen. 2026-12-30: two options to test, an imputed weight or a minimum dose | The median weight of the site and sex, which is the first option. The statistician has not tested the two yet | The day should not be lost. PI, 2027-01-01, D-80 |
| A vasopressor dose whose unit cannot be read | 2026-12-23: as above, it does not pass the SBT screen | The dose is "not known". The day is neither eligible nor ineligible, and is counted apart | An inconclusive result is its own group (Shinkins 2013, doi:10.1136/bmj.f2778). PI, 2026-12-30, DEV-19 |
| Minutes that make an SBT | 2026-11-18: two rows that span 30 minutes | 2 minutes is the primary, called "SBT initiation". 5 and 30 minutes are reported beside it. A table counts the started trials by how they went on (D-85) | Rules document, rule 5. A nurse charts that a trial was started. 30 minutes are as good as 120 (Esteban 1999, PMID 9927366) |
| The PEEP sensitivity | 2026-11-18: 8 for the primary analysis, and one sensitivity at 5 | Two sensitivities at 5: the trial alone (S10) and the night alone (S11) | A sensitivity should change one thing. PI, 2027-01-01, D-72 |
| Six hours of eligibility | 2026-11-18: the notes say six hours, added up. They are an automatic summary, and the transcript no longer exists. The earliest eligible time they give fits both readings | Six hours in a row. Six hours added up is the sensitivity S12 | Analysis plan ("6 h continuous"); rules document, rule 9; PI, 2027-01-01, D-81 and D-82 |
| Days on comfort care | 2026-12-02: a sensitivity without them, at sites that map the code status | They stay in. No sensitivity | The PI dropped it on 2026-12-23: these days cannot be identified reliably (D-62). Since 2027-01-01 the 48-hour rule of D-73 covers the outcome |
| An extubation followed by death or hospice, in Analysis 3 | Rules document: an extubation for comfort care counts as an extubation. Until 2027-01-01 a discharge to hospice did not count in Analysis 3 (DEV-23) | The extubation does not count when death or a discharge to hospice follows within 48 hours | The rule needs no knowledge of why the tube was removed. PI, 2027-01-01, D-73. Two checks keep the earlier rules (D-74) |

### 1.3 Log entries whose source is not a recorded meeting

The log names "the study team" or "the PI" on 2026-12-15, 2026-12-18 and 2026-12-29. No meeting was recorded on those dates. The PI should say where each was decided: a message, an email or a call.

| Log | Decision | What a recorded meeting does show |
|---|---|---|
| DEV-01 | The night is 22:00 to 05:00 | Agreed on 2026-12-02 |
| DEV-02 | Nights outside the ICU count | Nothing |
| DEV-03 | A ventilator day needs 5 ventilated hours of the night | Nothing |
| DEV-04, DEV-05 | Only the first ventilation in the ICU is followed | 2026-12-23: the first episode for Analyses 3 to 6 |
| DEV-06, DEV-11 | Six hours of that ventilation in one ICU stay. No minimum ICU stay | 2026-12-23: six hours on the ventilator and six hours in the ICU |
| DEV-10 | A blank pressure support in the pressure support mode is CPAP, unless a high one is charted next | 2026-12-02: CPAP without a charted pressure support counts for the trial, not for the support before it |
| DEV-13 | Full support is needed for one hour of the night, not for all six | 2026-12-23: one hour before 05:00 |
| DEV-14 | A vasopressor without a usable dose fails the SBT screen. No longer the rule: DEV-19, D-79 and D-80 replaced it | See section 1.2: on 2026-12-23, a dose that cannot be converted does not pass the SBT screen |
| DEV-16 | A return to the ventilator after a tracheostomy is a new episode | Nothing |

Three technical entries have the same dates as their source: D-26 (when a drug counts as off), D-45 (an end of the ventilation that was not charted) and D-46 (the first weight order, which D-79 and D-80 extend).

The PI also decided outside a meeting on 2026-12-30 and 2026-12-31. Section 2 marks these rows "PI": DEV-18 and DEV-19 (both also in section 1.2), DEV-27, D-49 and D-63.

### 1.4 Still open

| | Open point | Log or document |
|---|---|---|
| a | The source for the PEEP limit of 8 in the SBT screen. The code describes it as the study team's limit. An advisor reports that the ABC trial screened at a PEEP of 8 or less. The PI will confirm that sentence in the paper before the code cites it | Analysis plan, P28; section 2, SBT |
| b | Where the decisions dated 2026-12-15, 2026-12-18 and 2026-12-29 were made. No meeting was recorded on those dates | Section 1.3 |
| c | Outcome models with the flowsheet trial as the exposure. They are not coded yet. They are part of item M1, the first item for the meeting with the statistician on 2027-01-06. They would set the two kinds of trial side by side: the flowsheet is not the standard that the signature is judged against | [changes-r.md](changes-r.md), section 1.0, item M1 |
| d | The reference patient of Analysis 6. The PI agreed to its values, and the statistician reviews them | D-96; [changes-r.md](changes-r.md), item M12 |
| e | A check of the median weight: the same doses treated as "not known", and a low and a high weight in place of the median. The bounds are fixed: 50 kg and 120 kg, or the 5th and 95th percentile of weight by sex at the site. It will be added only if the counts at the sites are not small | D-80, D-86 |
| f | How each site charts a T-piece: as a device, as a mode name or as the mode category Blow by | D-34, D-70 |
| h | How the sites are pooled. A draft script exists, and every statistical choice in it waits for the statistician: the pooling model and its interval, when a prediction interval is reported, and which sites are left out of a pooled estimate | D-92; [changes-r.md](changes-r.md), item M11 |
| g | Which outcome analysis is the main one: the models of the plan, or the two proposed additions, the known-effect test of the daily model and the episode models from the landmark. Both are coded, and they replace no model of the plan. The statistician decides on 2027-01-06 | D-87, D-88; [changes-r.md](changes-r.md), section 2.10 |

## 2. Every clinical decision, with its evidence and its meeting

One decision per row. "Meeting" names the recorded meeting, or "PI" with the date for a decision outside one. For a decision of 2027-01-01, section 1.1 says what it replaced.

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
| Six eligible hours in a row, for SAT and SBT. A break restarts the clock | Judgment. No trial or guideline sets a night rule (Ely 1996, PMID 8948561; Girard 2008, PMID 18191684) | 2026-12-02 (six hours). In a row: rules document, rule 9, and PI, 2027-01-01. Differs from the notes of 2026-11-18: section 1.2 | D-81; YAML: `sat.eligibility_hours`, `sat.eligibility_in_a_row`, and the same two for `sbt` |
| No paralytic, for SAT and SBT | Pham 2023, PMID 36693401 | 2026-11-18 | Analysis plan, P26 and P29 |
| A paralytic without a charted stop makes the day "not known" | Judgment | PI, 2026-12-31 | DEV-27 |
| A value never charted makes the day "not known", not eligible | Shinkins 2013, doi:10.1136/bmj.f2778 | Rules document, rule 11 | DEV-25 |
| No exclusion for agitation, or after cardiac arrest | CLIF does not record them | 2026-11-18 | None |

### SAT

| Decision | Evidence | Meeting | Log |
|---|---|---|---|
| Eligible: on a continuous sedative or opioid in the night | Kress 2000, PMID 10816184 | 2026-12-02 | Analysis plan, P26 |
| Primary SAT: all sedatives and opioids off for 30 minutes. Modified: opioids may run | Girard 2008, PMID 18191684. 30 minutes: judgment | 2026-11-18, 2026-12-02 | Analysis plan, P27 |
| Ketamine is a sedative that must stop. Dexmedetomidine may keep running, and alone it does not make a day eligible | Ketamine: King 2026, PMID 42427835. Dexmedetomidine: judgment; some protocols let it run (Boncyk 2024, doi:10.1136/bmjopen-2024-086946) | 2026-12-23. PI, 2027-01-01, for dexmedetomidine | DEV-17 (ketamine), D-78 (dexmedetomidine); YAML: `sat.may_keep_running` |
| A dose is carried for 12 hours without a newer entry. Final | Judgment: no study or charting standard sets the number | PI, 2026-12-30, and final on 2027-01-01. Differs from 2026-12-23: section 1.2 | DEV-18, D-83; YAML: `medications.carry_hours`. The sensitivity S13 uses 6 hours |
| No RASS in the definition. Awake is a RASS of 0 or higher within 4 hours, as a description only | Sessler 2002, PMID 12421743; the 4 hours of the ABC trial (Alkhateeb, PMID 37981753) | 2026-11-18, 2026-12-02 | DEV-28 |

### SBT

| Decision | Evidence | Meeting | Log |
|---|---|---|---|
| Screen: FiO2 of 0.5 or less, SpO2 of 88% or more | ABC trial: Girard 2008, PMID 18191684 | Analysis plan | Analysis plan, P28 |
| Screen: PEEP of 8 or less | Judgment. An EHR phenotype used 7.5 (King 2026, PMID 42427835) | 2026-11-18 | Analysis plan, P28. The sensitivity S11 uses 5 (D-72). Its source is open: section 1.4, point a |
| Screen: APRV never passes the PEEP limit. In the mode category Other, eligibility is "not known" | In APRV the low pressure is not a PEEP: Jain 2016, PMID 27207149 | PI, 2027-01-01 | D-71; YAML: `sbt.modes_without_peep`, `sbt.unreadable_modes` |
| Screen: norepinephrine equivalents of 0.2 mcg/kg/min or less | Pham 2023, PMID 36693401. Conversion: Goradia 2021, PMID 33220576 | Analysis plan | Analysis plan, P28; YAML: `sbt.nee_max`. The sensitivity S14 uses 0.1 (D-84) |
| The weight for a vasopressor dose charted without /kg: the latest weight at or before the dose; else the first later weight of the same hospitalization; else the latest weight of an earlier hospitalization; else the first weight of a later one. A weight of any age is used | Judgment: the patient's own weight is closer than none | 2026-12-30 (any weight of the stay). PI, 2027-01-01. Differs from the meeting: section 1.2 | D-79, which extends D-46; YAML: `medications.weight_fallbacks` |
| A patient without any weight gets the median weight of the site, of the same sex where sex is charted. The dose is converted and counted | Judgment. One value for a missing one hides its uncertainty (Austin 2021, PMID 33276049) | 2026-12-30 (two options to test). PI, 2027-01-01. The statistician's test is still due | D-80; YAML: `medications.impute_missing_weight` |
| A vasopressor dose whose unit cannot be read makes the day "not known" | Shinkins 2013, doi:10.1136/bmj.f2778 | PI, 2026-12-30. Differs from 2026-12-23: section 1.2 | DEV-19 |
| A trial is pressure support of 8 or less with PEEP of 8 or less, CPAP, or a T-piece | Boles 2007, PMID 17470624; Subirà 2019, PMID 31184740 | 2026-11-18 | Analysis plan, P31 |
| The mode category Blow by on a ventilator is a T-piece | CLIF 2.1 records a T-piece this way. No paper | PI, 2027-01-01 | D-70; YAML: `sbt.t_piece_modes` |
| A trial is a step down from full support. A patient already on trial settings when the hours are reached has no trial that day | Judgment | 2026-11-11, 2026-12-23 | DEV-22 |
| Full support: a controlled mode, volume support, APRV, pressure support above 8, or the pressure support mode with a PEEP above 8. AVAPS is not full support | Modes: King 2026, PMID 42427835. Volume support and AVAPS: judgment | 2026-11-18 and 2026-12-02 (a controlled mode, or pressure support above 8). PI, 2027-01-01, for the rest: section 1.2 | D-69; YAML: `sbt.controlled_modes` |
| Full support must have run 60 minutes without a break before the step, and for 60 minutes of the night | By analogy: Fernandez 2017, PMID 28936675 | 2026-12-23 | DEV-13, DEV-20 |
| The trial lasts 2 minutes (primary), 5 or 30 | Esteban 1999, PMID 9927366. 2 and 5 minutes: judgment | Differs from 2026-11-18: section 1.2 | Rules document, rule 5; YAML: `sbt.delivery_min_primary`. D-85 counts the started trials by how they went on |

### Outcomes

| Decision | Evidence | Meeting | Log |
|---|---|---|---|
| VFD-28 counts from the last liberation, needs 48 hours off the ventilator, and is 0 after a death by day 28. A death after day 28 keeps the days | Yehya 2019, PMID 31034248; Schoenfeld 2002, PMID 12163791 | 2026-12-30 | DEV-15 |
| A discharge to hospice counts as a death for 28-day survival, VFD-28 and the mortality of Analysis 5 | Kozar 2014, PMID 24553529; Prescott 2025, PMID 40202753; Law 2026, PMID 41849433 | 2026-12-02 | DEV-23 |
| The death comes from two sources, the discharge and the death record | Curtis 2018, PMID 29756355 | PI, 2026-12-30 | D-49 |
| Analysis 3 counts the first extubation in the study hospital within 28 days, unless death or a discharge to hospice follows within 48 hours | Boles 2007, PMID 17470624; Torrini 2021, PMID 34782003. The 48 hours to hospice: judgment | PI, 2027-01-01. Differs from the rules document: section 1.2 | D-73; YAML: `first_extubation.cancel_hours` |
| In Analysis 3 an ending that makes the extubation impossible is a competing event, not censoring: death on the ventilator, a discharge to hospice on the ventilator, an extubation that does not count, a tracheostomy, leaving the hospital on the ventilator | Andersen 2012, PMID 22253319; Austin 2016, PMID 26858290; Yehya 2019, PMID 31034248 | PI, 2027-01-01 | D-73 |
| Step 05 decides once how the first ventilation ended. An extubation that does not count is an event at the time of the extubation | None needed | PI, 2027-01-01 | D-77 |
| Agreement with the flowsheet uses only hospital-years in which at least 10% of hospitalizations have the trial charted, and a delivery field among them. Sites without a flowsheet stay in the other analyses. A sensitivity asks for 50% | Verification bias: Begg 1983, PMID 6871349. 10%: judgment, no paper gives a limit | 2026-11-11. The delivery field and the 50%: not in a meeting | D-61, D-100 |
| What happened before a patient was first eligible is counted, and nobody is excluded for it | None needed | 2026-11-11 | D-68 |
| Mortality is a secondary outcome: the death or hospice model of Analysis 5, and alive at 28 days in Analysis 4. The main known effects are extubation and ventilator-free days | A mortality benefit was seen mainly in one trial, at one year (Girard 2008, PMID 18191684) | PI, 2027-01-01 | D-89 |

### Sensitivity analyses, checks and counts

There are 14 sensitivity definitions of the trials, S1 to S14. [outcomes.md](outcomes.md) has the column of each. S1 to S7 and S9 to S14 run in Analyses 2 to 5. S8 has a rate and no model.

| Decision | Evidence | Meeting | Log |
|---|---|---|---|
| S1: the modified SAT, in which opioids may run | Set by the analysis plan | Analysis plan | Analysis plan, P27 |
| S2: an SBT of 5 minutes | Set by the analysis plan | Analysis plan | YAML: `sbt.delivery_min_sensitivity` |
| S3: dexmedetomidine must stop like every other sedative, and alone it makes a day eligible | The trials that showed a benefit stopped every sedative (Kress 2000, PMID 10816184; Girard 2008, PMID 18191684) | PI, 2027-01-01. Until then S3 was the reverse, from the rules document | D-57, D-78 |
| S4: an SBT of 30 minutes | Esteban 1999, PMID 9927366 | Rules document | D-57 |
| S5: 5 hours of eligibility in place of 6, for both trials | None cited | Rules document | D-57; DEV-09, withdrawn |
| S6: the modified SAT on days with a sedative running in the night | None cited | Rules document | D-57 |
| S7: a setting that was never charted passes, as in the analysis plan | None cited | Rules document, rule 11 | D-57, DEV-25 |
| S8: an extubation within 30 minutes after the stop counts as an SAT. A rate only, no model | An exposure must not contain later information: Hernán 2016, PMID 27237061 | Rules document. PI, 2027-01-01, for "no model" | D-57, D-76 |
| S9: a paralytic without a charted stop counts as off 24 hours after its last entry | Judgment: no study gives a limit | PI, 2026-12-31 | D-63 |
| S10: a trial needs a PEEP of 5 or less, on the eligible days of the main rule | Trials used a PEEP of 5 or less: Burns 2024, PMID 39382222 | 2026-11-18 (one sensitivity at 5). PI, 2027-01-01 | D-72, which replaces D-67 |
| S11: the night needs a PEEP of 5 or less, with the trial of the main rule | As S10 | 2026-11-18 (one sensitivity at 5). PI, 2027-01-01 | D-72, which replaces D-67 |
| S12: the six eligible hours of the night are added up, for both trials. Two tables count the days that differ from the main rule | Maslove 2016, PMID 27509387; Macedo 2010, PMID 20562094 | PI, 2027-01-01 | D-82; count tables `sat_eligibility_hours_<site>.csv`, `sbt_eligibility_hours_<site>.csv` |
| S13: every running dose, of every drug, is carried for 6 hours in place of 12, for both trials | Judgment: no study or charting standard sets either number | 2026-12-23 (proposed 6 hours). PI, 2027-01-01 | D-83; YAML: `sensitivity.carry_hours`; count table `dose_entry_gaps_<site>.csv` |
| S14: a vasopressor limit of 0.1 in place of 0.2 for the SBT screen. The SAT keeps its primary definition | Zarrabian 2022, PMID 35107416 | PI, 2027-01-01 | D-84; YAML: `sensitivity.nee_max` |
| Four checks of the outcome of Analysis 3: every extubation counts; death or hospice within 7 days; hospice never counts; a transfer on the ventilator ends the follow-up | 7 days: Pham 2023, PMID 36693401 | PI, 2027-01-01 | D-74 |
| Counts of what each rule of 2027-01-01 moves, and a table of reintubation after the first extubation. No model | Esteban 1999, PMID 9927366; Boles 2007, PMID 17470624 | PI, 2027-01-01 | D-75 |
| Started trials are counted per hospital by how they went on: held 30 minutes; ended with the ventilation; or started, not sustained to 30 minutes. None is called "failed". No model | Esteban 1999, PMID 9927366. A failure needs signs of distress, which the ventilator settings do not show | PI, 2027-01-01 | D-85; count table `sbt_started_trials_<site>.csv` |
| The later check of the median weight, if the counts at the sites are not small, uses 50 kg and 120 kg, or the 5th and 95th percentile of weight by sex at the site. Not coded | Judgment | PI, 2027-01-01 | D-86, for D-80 |
| The 28-day outcomes and the mortality of Analysis 5 are also given with deaths only, without hospice | None cited | Rules document, rule 10 | DEV-23, D-57 |
| Proposed, for the statistician's review: the known-effect test of the daily model, in four views. It replaces no model of the plan | None cited: it answers an independent review of the models | PI, 2027-01-01 | D-87 |
| Proposed as the main episode analysis, for the statistician's review: the episode models from the landmark of 48 hours. It replaces no model of the plan | Hernán 2016, PMID 27237061; Dafni 2011, PMID 21586725 | PI, 2027-01-01 | D-88; YAML: `analysis_files.landmark_hours` |

## 3. For the data scientist: review of the Python code

**What changed on 2027-01-01.** [changes-python.md](changes-python.md), part C, has one entry for each change (C1 to C15), with the function and its test.

| Check | Where |
|---|---|
| The row rules for the SBT: full support, low support, T-piece, "not known" (D-69 to D-71) | `code/helper/sbt.py`: `full_support`, `low_support`, `on_t_piece_mode`, `respiratory_stable`, `support_unknown`. Tests: `tests/test_sbt.py` |
| The two PEEP sensitivities, and the counts of what each rule moves (D-72, D-75) | `sbt.py`: `sensitivities`, `stricter_trial`, `rule_flags` |
| Dexmedetomidine may keep running, and the sensitivity `dex_off` (D-78) | `code/helper/sat.py`: `drugs_of`, `sensitivities`. Setting: `sat.may_keep_running`. Tests: `tests/test_sat.py` |
| The weight for a vasopressor dose, and the median weight (D-79, D-80) | `code/helper/cohort_tables.py`: `stand_in_weights`, `name_stand_in_weights`, `conversion_counts`. Settings: `medications.weight_fallbacks`, `medications.impute_missing_weight`. Tests: `tests/test_cohort.py` |
| Six hours in a row, and the sensitivity `added_up`, S12 (D-81, D-82) | `code/helper/trials.py`: `held_in_night`, `night_eligibility`. `sat.py` and `sbt.py`: `sensitivities`. `code/helper/reports.py`: `eligibility_switches`. Settings: `sat.eligibility_in_a_row`, `sbt.eligibility_in_a_row`; the run stops when one is `false`. Tests: `tests/test_sat.py`, `tests/test_sbt.py`, `tests/test_analysis_files.py` |
| The infusion limit of 12 hours, and the sensitivity `carry_6h`, S13 (D-83) | `code/02_wide_dataset.py` writes a second table, `output/intermediate_phi/wide_dataset_carry_6h.parquet`, with the same functions and every running dose carried for 6 hours. Steps 03 and 04 read it. `sat.py` and `sbt.py`: `sensitivities` takes it as the argument `wide_6h`. Setting: `sensitivity.carry_hours`; the run stops when it is not 6. Tests: `tests/test_sat.py`, `tests/test_sbt.py`, `tests/test_analysis_files.py` |
| The sensitivity `nee_01`, S14: a vasopressor limit of 0.1 (D-84) | `sbt.py`: `sensitivities`. Setting: `sensitivity.nee_max`; the run stops when it is not 0.1. Tests: `tests/test_sbt.py`, `tests/test_analysis_files.py` |
| Started trials, counted by how they went on (D-85) | `sbt.py`: `ventilation_ended_in_trial`, which gives the day file its column `SBT_ended_with_ventilation`. `code/helper/reports.py`: `started_trials`. Step 04 writes `sbt_started_trials_<site>.csv`. Tests: `tests/test_sbt.py` |
| How the first ventilation ended, and its four checks (D-73, D-74, D-77) | `code/helper/first_extubation.py`. Tests: `tests/test_first_extubation.py` |
| The search for stretches of time no longer sorts: the wide table must be sorted by hospitalization and time | `trials.py`: `spells`. Steps 03 and 04 sort once after reading |
| New columns of File 2 for R | `A3_ending`, `A3_event`, `A3_time`, `A3_extubation_cancelled`, and the last three for each check. For S12: `SAT_prop_final_primary_added_up`, `SBT_prop_final_2min_added_up`. For S13: `SAT_prop_final_primary_carry_6h`, `SBT_prop_final_2min_carry_6h`. For S14: `SBT_prop_final_2min_nee_01` |
| New columns of File 1 for S12 | `SAT_eligible_added_up`, `SAT_elig_unknown_added_up`, `SAT_delivered_primary_added_up`, `SBT_eligible_added_up`, `SBT_elig_unknown_added_up`, `SBT_delivered_2min_added_up` |
| New columns of File 1 for S13 | `SAT_eligible_carry_6h`, `SAT_elig_unknown_carry_6h`, `SAT_delivered_primary_carry_6h`, `SBT_eligible_carry_6h`, `SBT_elig_unknown_carry_6h`, `SBT_delivered_2min_carry_6h` |
| New columns of File 1 for S14 | `SBT_eligible_nee_01`, `SBT_elig_unknown_nee_01`, `SBT_delivered_2min_nee_01` |
| New column of File 1 for the known-effect test (D-85, D-87) | `SBT_ended_with_ventilation` (0/1): a started SBT that the end of the first ventilation cut short. `code/helper/analysis_files.py`: `file1`. Test: `tests/test_analysis_files.py::test_file_1_says_which_trials_the_end_of_the_ventilation_cut_short` |

**Run the tests:** `uv run --locked pytest`, then the whole pipeline on synthetic data, as the README describes. CI runs the tests on Linux, macOS and Windows.

**Please confirm on site data, as counts only:**

1. `sbt_rule_counts_<site>.csv`: how many days the mode category Other makes "not known", and how many trials come only from Blow by.
2. `a3_endings_<site>.csv`: how many patients left on the ventilator with no tracheostomy charted. A large number means the site does not chart the tracheostomy.
3. Whether the site's mode names for a T-piece are in `sbt.t_piece_names` of the YAML.
4. `dose_conversion_counts_<site>.csv`: the two new columns `n_rows_median_weight` and `n_hospitalizations_median_weight`. They count the doses converted with the median weight, and their hospitalizations. When they are not small, the check of section 1.4, point e, is needed.
5. `sat_eligibility_hours_<site>.csv` and `sbt_eligibility_hours_<site>.csv`: ventilator days by `eligible_in_a_row`, `eligible_added_up` and `reason_in_a_row`. They show how many days the choice between the two rules moves.
6. `dose_entry_gaps_<site>.csv`: how often the running doses of the site go 6, 12 and 24 hours without a newer entry. It shows how much the choice between 12 hours and 6 hours (S13) can move.
7. `sbt_started_trials_<site>.csv`: per hospital, `n_started`, `n_held_30min`, `n_ended_with_ventilation` and `n_not_sustained`. The last group is "started, not sustained to 30 minutes". Do not call it "failed".

## 4. For the statistician: review of the R code

[changes-r.md](changes-r.md) is the full record. For this round:

| Read | For |
|---|---|
| Section 1.0 | The items for the meeting of 2027-01-06. The first is M1: what the outcome models are for, the two proposed additions that are coded (D-87, D-88), and the outcome models with the flowsheet trial, which are not coded. M9 and M10 are two new questions on Analysis 5 |
| Section 2.2 | The outcome of Analysis 3: what the three models now count |
| Section 2.6 | Analysis 2: the lines 2S7 to 2S21 for the other definitions of the trials. 2S17 and 2S18 are the SAT and the SBT with the hours added up (S12). 2S19 and 2S20 are the SAT and the SBT with every running dose carried for 6 hours (S13). 2S21 is the SBT with a vasopressor limit of 0.1 (S14) |
| Section 2.9 | The decisions of 2027-01-01, the four checks, the new files, and three questions for you |
| Section 2.10 | The two proposed additions: the known-effect test of the daily model (section 3.K of script 345, D-87) and the episode models from the landmark (section 5.L, D-88). You decide which analysis is the main one |
| Section 2.15 | The comparison of the hospitals of all sites in a second, short round, after the CLIF proning study (D-97). You review the model |
| Section 2.14 and item M12 | What changed before other sites run: small counts hidden, counts in ranges, one reference patient, the ICU stay from the landmark (D-93 to D-96) |
| Sections 2.11 and 2.12 | What the reporting guidelines asked for (D-90), and the five new files for the coordinating center (D-91). No model changes |
| Section 2.13 and item M11 | A draft of the coordinating center's script, in `code/coordinating/` (D-92). Every statistical choice in it is a draft default for you to confirm, change or replace |
| Section 2.18 and [paper-items.md](paper-items.md) | Every table, figure and sensitivity analysis of the paper, and the questions about them (D-101, D-102) |
| Section 5.1 | The 14 definitions S1 to S14. S3 is now "dexmedetomidine must stop". S8 has no model. S10 and S11 replace one PEEP sensitivity. S12, S13 and S14 are new |

**What changed in the R files**

- `code/helper/plan.R`: `episode_events()` and `day_events()` read the events that step 05 decides. The third level of `event_fg` is `competing`. `A3_CHECKS` names the four checks.
- `code/helper/plan.R`: `DAY_ALTERNATIVES` holds the 13 definitions with a model, S1 to S7 and S9 to S14. `S3_dex_off_SAT`, `S12_hours_added_up`, `S13_carry_6h` and `S14_nee_01_SBT` are new names. `UNKNOWN_DAYS` gives S12, S13 and S14 their own days with an eligibility that is not known.
- `code/ABTRISE_02_criterion_c.R`: the lines 2S15 to 2S21 of Analysis 2. 2S17 and 2S18 are S12 for the SAT and the SBT, 2S19 and 2S20 are S13 for the SAT and the SBT, and 2S21 is S14 for the SBT.
- `code/ABTRISE_345_outcomes_c.R`: section 3.C fits the three models for each check.
- `code/helper/plan.R`: `KNOWN_EFFECT_VIEWS` names the four views of the known-effect test, and `known_effect_days()` makes the daily rows of one view (D-87). `code/ABTRISE_345_outcomes_c.R`: section 3.K fits them and writes `A3_known_effect_tests.csv`.
- `code/helper/outcomes.R`: `at_landmark()` keeps the patients still on the first ventilation at the landmark, counts their trials up to it and starts the clock of Fine-Gray there. `LANDMARK_OPPORTUNITY` names the covariates `no_sat` and `no_sbt` (D-88). `code/ABTRISE_345_outcomes_c.R`: section 5.L fits the five episode models and writes `A345_landmark_coefs.csv`.
- `code/helper/models.R`: the number of processes follows from the machine's cores and memory.
- `code/helper/imputation.R`: the predictors use the new names (`ended_today`, `hazard_competing`).
- Each helper says why its methods were chosen, with PubMed IDs.

**Still due from you:** the test of the two options for a patient without any weight, an imputed weight or a minimum dose (D-80). New on 2027-01-01: your decision on which outcome analysis is the main one (D-87, D-88), and your answers to the two questions on Analysis 5 (items M9 and M10).

**Mortality is a secondary outcome (D-89).** The models are unchanged: only labels and text change. [reporting.md](reporting.md) names the reporting guidelines and what is not yet in the code or the plan.

**The coordinating center** must read `2027-01-01-rules-11` as the version, and `competing` in the cumulative incidence files. Two result files are new: `A3_known_effect_tests.csv` and `A345_landmark_coefs.csv`. Since D-90 every run writes `<site>_shared_files_manifest.csv`, the list of its shared files with the version and a checksum. Since D-91 five files hold what can be added up across sites: `diagnostics/table1_pooling.csv`, `A2_criterion/models/A2_confusion_by_hospital.csv`, `diagnostics/delivery_counts_by_hospital.csv`, `A4_vfd_counts.csv` and `A5_los_counts.csv`.

## 5. For a site that runs the code

- Use a fresh clone and run from step 01. Files of an earlier version are refused. The version is `2027-01-01-rules-11`.
- The first files to look at are named in the README, and in section 3 above.
- New count tables of 2027-01-01, all in `output/final_no_phi/`:
  - `dose_conversion_counts_<site>.csv` has two new columns, `n_rows_median_weight` and `n_hospitalizations_median_weight`: the doses converted with the median weight of the site (D-80).
  - `sat_standard/sat_eligibility_hours_<site>.csv` and `sbt_both_stabilities/sbt_eligibility_hours_<site>.csv`: ventilator days that are eligible with the six hours in a row, with the six hours added up, or with both (D-82).
  - `sbt_both_stabilities/sbt_rule_counts_<site>.csv`, `a3_endings_<site>.csv`, `a3_death_records_<site>.csv`, `a3_trials_followed_<site>.csv` and `a3_reintubation_<site>.csv` (D-75).
  - `sbt_both_stabilities/sbt_started_trials_<site>.csv`: per hospital, the trials that started, that held 30 minutes, that ended with the ventilation, and that were started, not sustained to 30 minutes (D-85).
- New files from the R scripts, also in `output/final_no_phi/` (D-90, D-91): `<site>_shared_files_manifest.csv`, `diagnostics/table1_pooling.csv`, `diagnostics/delivery_counts_by_hospital.csv`, `A2_criterion/models/A2_confusion_by_hospital.csv`, `A4_VFD_outcomes/models/A4_vfd_counts.csv` and `A5_mort_outcomes/models/A5_los_counts.csv`. The last five hold counts per hospital or per day: look for small counts in them first.
- Later the coordinating center may send a file `global_coefficients.csv` for a second, short round (D-97). It needs the files that your first run left in `output/intermediate_phi/`, so keep that folder until the study ends. The README says how to run it.
- Step 02 now writes a second table for the sensitivity S13, `output/intermediate_phi/wide_dataset_carry_6h.parquet` (D-83). It is row-level: never share it. `dose_entry_gaps_<site>.csv` shows how often your running doses go 6, 12 and 24 hours without a newer entry.
- Please tell the PI how your site charts a T-piece: as a device, as a mode name or as the mode category Blow by (section 1.4, point f).
- Share only `output/final_no_phi/`, after you looked through it. The last step hides counts of 1 to 10 in each table (D-93); two tables together can still give one back, and the coordinating center censors before it publishes (D-98). The full results stay in `output/intermediate_phi/results/`. Do not put results of a site in this repository, an issue or a pull request.
