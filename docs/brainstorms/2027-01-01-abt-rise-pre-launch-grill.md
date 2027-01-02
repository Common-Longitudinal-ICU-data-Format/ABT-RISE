---
type: grill-record
date: 2027-01-01
project: ABT-RISE pre-launch validation, statistical architecture, and disclosure freeze
status: shared-understanding-confirmed
---

# Grill record: ABT-RISE pre-launch methodology, disclosure, and release plan

## Summary
ABT-RISE validates an EHR signature for spontaneous awakening trials (SAT) and spontaneous breathing trials (SBT) across 10–15 federated CLIF health systems without upfront chart review, targeting **AJRCCM** (backup: **JAMA Network Open** or **Critical Care Medicine**). Initial submission claims convergent validity with flowsheets (Table 2, restricted to hospital-years with ≥50% overall charting and ≥10% eligible hospitalizations with a delivery field) and bias-hardened construct validity (eligible-day daily A3, corrected 48h landmark episode models, and M1 4-group discordant daily models), plus second-round federated hospital benchmarking. Primary SBT stays 2-minute initiation (matching `clif-compass`), with locked ABT-RISE clinical rules synced to Compass v10 alongside G3 review.

## Decisions

| # | Branch | Question | Recommended | Chosen | Why it matters |
|---|---|---|---|---|---|
| 1 | Goal / Validation | Include a targeted dual-reviewer chart review (~150–200 days) or defer? | Add targeted chart review alongside CLIF run | Defer chart review unless reviewers demand it at revision | Initial submission cannot claim superiority over flowsheets on discordant days; Part B + M1 carry the burden of proving signature-only days behave like real trials |
| 2 | Proposed analysis | Required bar for Part B construct validity before freezing site code? | Bias-hardened primary (D-87/D-88), fix M10, code M1 4-group discordant | Code all needed methodological gaps and verify with primary literature + 3-model Council | Prevents site re-runs and closes immortal-time, reverse-causation, and early-death exclusion flaws before launching 10–15 sites |
| 3 | Data / Table 2 | Flowsheet-subset inclusion rule for Table 2 and M1? | ≥50% overall charting + ≥10% eligible hospitalizations with delivery field primary; ≥10% + ≥10% sensitivity | Chosen as recommended | Closes the "screen-only + 1 stray delivery row" bug in `flowsheet.R` and prevents low-charting hospitals from polluting PPV and M1's `signature-only` arm |
| 4 | Disclosure / PR 11 | Small-cell (1–10) disclosure in `eFigure 1` (S3) and Table 2 summed-counts fallback? | Suppress binomial CIs (dots/point estimates only) in affected panels/rows | Chosen as recommended | Prevents integer count back-solving from binomial CI width while keeping `eFigure 1` readable at 20+ hospitals |
| 5 | Clinical rules | Primary SBT duration: 2-minute initiation vs 30-minute sustained? | Keep 2-minute initiation primary (matching Compass) with D-85 3-way breakdown, S4 30-min, and D-87 prominent | Chosen as recommended | Preserves process-delivery adherence (including aborted SBTs) without healthy-patient passage bias while quantifying brief blips transparently |
| 6 | Target journal | Primary and backup target journals? | Primary: AJRCCM; Backup: JAMA Network Open / Critical Care Medicine | Chosen as recommended | Fits 3,500-word / 5-display-item layout and positions ABT-RISE against King/Kahn 2026 (PMID 42427835) on federated CLIF scale and benchmarking |
| 7 | Clinical edge cases & Compass | Keep T-piece-in-`Other` exception (D-71) and sync locked ABT-RISE rules to Compass v10? | Keep exception and sync D-69–D-71 & D-78 into Compass v10 alongside G3 | Chosen as recommended | Keeps explicit `mode_name` T-piece records and aligns paper definitions with `clif-compass` |
| 8 | Release sequencing | Sequence PR 11, PR 13 (Council pre-freeze fixes), Ashley's Jan 6 email, and Mac Studio runs? | Finish/merge PR 11, build Council pre-freeze PR, draft Ashley email | Finish/merge PR 11 with A3+A4+CC fixes, build Council pre-freeze PR, run sol-loop, draft Ashley email | Lands verified disclosure and coordinating-center fixes first, then closes all verified site-code bugs before multi-site launch |

## Council Round 1 verdict (2027-01-01)
Three independent flagship reviewers (`Claude Opus 5.6` 6.5/10, `GPT-6.2 Sol` 5/10, `Gemini Neon` 6.0/10) unanimously advised holding the site freeze until verified bugs are fixed:
- **PR 11 scope (coordinating + flowsheet gate + disclosure):** A3 flowsheet gate (`flowsheet.R`, `ABTRISE_02_criterion_c.R`), A4 point-only small-cell disclosure (`manuscript.R`, `paper_tables.R`), `pooling.R` ICU-type `reference_levels` bug breaking `HARMLESS_DROPS`, `second_round_model.R` common-intercept slope bias (10–24% shrinkage) + `compare_hospitals()` guards, and `paper_tables.R` Table 3 separate SAT/SBT denominators.
- **Pre-freeze site PR scope:** M1 4-level daily A3 model (`neither`/`sig_only`/`fs_only`/`both`) + single-source paired models (contrasts pooled from exported covariance, no bootstrap), M9/M10 A5 `ICU_LOS > 0` and decoupled mortality population, Q26 impossible covariates blanked to `NA` instead of deleting rows, D-87 4-level non-contaminating SBT + `lag(vent_day) == vent_day - 1` + Q2 `SAT_eligible`/`SBT_eligible` indicators + corrected `day_before` docs (Opus simulation: true OR 4.0 -> 0.72 via depletion of susceptibles), 48h landmark complete-day alignment (`analysis_files.py`), A3 day-28 elapsed boundary check, A6 broken `patient_clustering()` ANOVA ICC + `observed_days` raw denominator + Round 2 `n_patients`/`deff_patient` & all-NA/empty guards, `single_hospital <- (n_hospitals < 2)`, `models.R` VIF `tryCatch` + `glmmTMB` scaling/fallback + `mice` `MaxNWts = 5000`, Table 1 VFD-28 `"whole"` range grid.
- **Unanimously dropped (anti-scope-creep):** negative control outcome (hypoglycemia/ICU labs confounded by recovery trajectory; remove from `docs/reporting.md`), 24h landmark, MSM/IPTW, Firth penalization, ordinal (`clmm`) / covariate-adjusted multistate VFD, 4-group A4/A5 models, and Hui-Walter latent class models.

## Open risks (ranked)

| Rank | Risk | Branch | Likely reviewer objection | Mitigation or next step |
|---|---|---|---|---|
| 1 | No upfront chart review | Goal / Data | Cannot adjudicate whether `signature-only` days are unrecorded trials or artifacts (unlike King/Kahn 2026) | M1 4-group discordant daily construct validity + D-85 3-way SBT breakdown; keep 1–2 sites' local IRB ready if demanded at revision |
| 2 | Remaining Jan 6 statistician calls | Proposed analysis | A4 Part 2 survivors-only selection bias (Yehya & Harhay 2019); Round 1 A6 repeated-day clustering | Present Ashley with 2 focused decisions (A4 Part 2 `betabinomial` vs supplementary `nbinom2`; Round 1 A6 patient RE vs Round 2 `deff_patient`); headline A3 competing-risk extubation |
| 3 | Unsourced Dec 2026 decision dates | Governance | `decisions-for-review.md` §1.3 lists decisions without recorded meeting dates | PI to annotate source (email/call/message) before manuscript submission |

## Reviewer attack list
- **"King/Kahn 2026 already published an EHR SAT/SBT phenotype with 200-day chart review — what does ABT-RISE add?"** Federated scale across 10–15 US health systems on open standardized CLIF tables, M1 discordant construct validity, and consortium hospital benchmarking.
- **"Whole-episode proportions and same-day SBTs bias toward positive outcomes."** Demote Plan v8 whole-episode regressions to supplement; headline eligible-day daily A3 (with 4-level non-cut-short & 30-min SBT) and complete-day 48h landmark episode models.
- **"10% flowsheet charting pollutes PPV with unrecorded days."** Primary flowsheet subset requires ≥50% overall charting AND ≥10% of eligible hospitalizations with a delivery field (≥10% + ≥10% as sensitivity).

## Evidence consulted
- PMID 42427835 / PMC13345512 (King & Kahn 2026, full text, 2027-01-01): 7 decoupled SAT/SBT phenotypes, 200-day chart review.
- PMID 31034248 / PMC6812447 (Yehya & Harhay 2019, AJRCCM, full text, 2027-01-01): VFD-28 competing-risk extubation + component reporting; survivor-only bias warning.
- PMID 40859182 / PMC12379550 (Lo 2025, full text, 2027-01-01): two-part beta-binomial model for clustered VFD-28.
- PMID 40537834 / PMC12180158 (Renard Triché 2025, full text, 2027-01-01): hurdle Poisson/NB count submodel Type I error miscalibration.
- PMID 36907882 / PMC10008713 (Verghis 2023, full text, 2027-01-01): bimodal VFD across 4 ARDS trials.
- PMID 35984990 / PMC9627261 (Duchesneau 2022, full text, 2027-01-01): immortal-time bias comparison.
- PMID 42171428 / PMC13232784 (Barker / CLIF Proning 2026, full text, 2027-01-01): 37-hospital federated benchmarking with MOR 95% CrI.
- PMID 27428482 (Klompas 2016, abstract, 2027-01-01): daily SAT/SBT time-varying Cox + Fine-Gray.
- PMID 16168343 (Reitsma 2005, abstract) & PMID 10513757 (Walter 1999, abstract, 2027-01-01): bivariate meta-analysis and imperfect-reference models.
- PMID 43127653 / PMC13825851 (Wang 2026, full text, 2027-01-01): ICU negative control outcome (`glucose < 70` in PPI vs famotidine TTE).
- PMID 18191684 (Girard 2008, abstract, 2027-01-01): ABC trial paired SAT/SBT (+3.1 VFD).
- PMID 40126408 (Matos 2025) & PMID 38358858 (Costa 2024): AJRCCM multicenter EHR ICU precedent.

## Unverified facts
- Exact PEEP ≤ 8 sentence in Girard 2008 (PMID 18191684) full text (only abstract retrieved via PubMed; check PDF before citing as source for PEEP ≤ 8 screen).

## Next step
Execute PR 11 (A3 + A4 + coordinating-center fixes) through `sol-loop` and merge, then execute the pre-freeze site methodology PR through `lfg` + `sol-loop` and draft Ashley's Jan 6 review email.
