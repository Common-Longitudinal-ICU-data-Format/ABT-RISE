"""Shared result tables for the SAT and SBT steps: Table 1, delivery rates, flowsheet agreement.

Counts and summaries only, so the files can leave the site.
"""
import polars as pl

from helper.trials import ID

# label, column, kind; "day" rows use every ventilator day, the others one row per hospitalization
TABLE1 = [
    ("Age, years", "age_at_admission", "median"), ("Sex, female", "female", "yes"),
    ("Race", "race_category", "levels"), ("Ethnicity, Hispanic/Latino", "hispanic", "yes"),
    ("Preferred language, English", "english", "yes"), ("Weight, kg", "weight_kg", "median"),
    ("Height, cm", "height_cm", "median"), ("BMI, kg/m²", "bmi", "median"), ("CCI", "cci_score", "median"),
    ("Index ICU admission LOS, days", "icu_los", "median"),
    ("IMV duration, hours", "imv_duration_hours", "median"), ("In-hospital mortality", "death_in_hosp", "yes"),
    ("SOFA prior day", "sofa_prior", "day median"), ("GCS prior day", "gcs_prior", "day median"),
    ("RASS prior day", "rass_prior", "day median"), ("BZD exposure prior day", "bzd_prior", "day yes"),
    ("Propofol exposure prior day", "propofol_prior", "day yes"), ("Opioid infusion prior day", "opioid_prior", "day yes"),
    ("NMB prior day", "nmb_prior", "day yes"), ("NEE prior day", "nee_prior", "day mean"),
    ("FiO2 prior day", "fio2_prior", "day mean"), ("PEEP prior day", "peep_prior", "day mean"),
]


def level_name(column: str) -> pl.Expr:
    """One name for a category at every site. CLIF 3.0 writes black_or_african_american."""
    return pl.col(column).str.strip_chars().str.to_lowercase().str.replace_all("_", " ")


def _summary(values: pl.Series, kind: str) -> dict:
    present = values.drop_nulls()
    out = {"n_missing": values.null_count(), "N": values.len()}
    if kind == "levels":
        return {**out, "levels": dict(sorted(present.value_counts().iter_rows(), key=lambda r: (-r[1], str(r[0]))))}   # ties by name, so each run gives the same order
    if kind == "yes":
        return {**out, "n": int(present.cast(pl.Int64).sum())}
    if present.is_empty():
        return out
    if kind == "mean":
        return {**out, "mean": present.mean(), "sd": present.std()}
    return {**out, "median": present.median(), "q25": present.quantile(0.25), "q75": present.quantile(0.75)}


def _text(s: dict) -> str:
    if "n" in s:
        return f"{s['n']:,} ({100 * s['n'] / s['N']:.1f}%)" if s["N"] else "-"
    if "mean" in s:
        return f"{s['mean']:.2f} ({s['sd'] or 0:.2f})"
    return f"{s['median']:.1f} ({s['q25']:.1f}-{s['q75']:.1f})" if "median" in s else "-"


def table1(days: pl.DataFrame, cohort: pl.DataFrame, groups: dict[str, pl.Expr]) -> tuple[pl.DataFrame, dict]:
    """Table 1 over ventilator days: a printable table and the same numbers for pooling."""
    people = cohort.select(
        ID, "sex_category", level_name("race_category"), "weight_kg", "height_cm", "bmi", "cci_score", "imv_duration_hours", "death_in_hosp",
        (pl.col("sex_category").str.to_lowercase() == "female").alias("female"),
        pl.col("ethnicity_category").str.to_lowercase().str.starts_with("hispanic").alias("hispanic"),
        (pl.col("language_category").str.to_lowercase() == "english").alias("english"),
        (pl.col("first_icu_los_hours") / 24).alias("icu_los"))
    data, raw = days.join(people, on=ID, how="left"), {}
    for name, rows in groups.items():
        sub = data.filter(rows)
        once = sub.unique(ID, keep="first", maintain_order=True)
        raw[name] = {"N (vent-days)": {"n": sub.height}, "N (hospitalizations)": {"n": once.height}}
        for label, column, kind in TABLE1:
            raw[name][label] = _summary((sub if kind.startswith("day ") else once)[column], kind.removeprefix("day "))

    first, rows = next(iter(raw)), []
    for label in raw[first]:
        if "levels" in raw[first][label]:
            rows.append([label] + [""] * len(raw))
            for level in raw[first][label]["levels"]:
                rows.append([f"  {level}"] + [
                    _text({"n": g[label]["levels"].get(level, 0), "N": g[label]["N"]}) for g in raw.values()])
        elif label.startswith("N ("):
            rows.append([label] + [f"{g[label]['n']:,}" for g in raw.values()])
        else:
            rows.append([label] + [_text(g[label]) for g in raw.values()])
            if raw[first][label].get("n_missing"):
                rows.append([f"  {label}: missing"] + [
                    _text({"n": g[label]["n_missing"], "N": g[label]["N"]}) for g in raw.values()])
    return pl.DataFrame(rows, schema=["Characteristic", *raw], orient="row"), raw


def hospital_rates(days: pl.DataFrame, cohort: pl.DataFrame, flags: list[str], site: str) -> pl.DataFrame:
    """Per hospital: ventilator days, eligible days, and delivery among the eligible days."""
    eligible = pl.col("is_eligible")
    return (
        days.filter("is_vent_day").join(cohort.select(ID, "hospital_id"), on=ID, how="left")
        .group_by("hospital_id").agg(
            pl.len().alias("total_vent_days"), eligible.sum().alias("eligible_event_count"),
            *((eligible & (pl.col(f) == 1)).sum().alias(f"{f}_count") for f in flags))
        .with_columns((100 * pl.col(f"{f}_count") / pl.col("eligible_event_count")).round(2).fill_nan(None).alias(f"pct_{f}")
                      for f in flags)
        .with_columns(pl.concat_str(pl.lit(f"{site}_"), pl.col("hospital_id").fill_null("unknown")).alias("Site_Hospital"))
        .sort("Site_Hospital")
    )


def before_eligibility(days: pl.DataFrame, cohort: pl.DataFrame, trial: str) -> pl.DataFrame:
    """What happened to patients before they were first eligible for 'sat' or 'sbt': counts for the limitations.

    Nobody is excluded for it (team meeting of 2026-11-11). Eligibility needs the ventilator, so a patient whose
    followed ventilation ended first is never eligible. The trials are those charted in the flowsheet on a ventilator
    day, and their counts are empty at a site that charts none.
    """
    by_patient = days.filter("is_vent_day").group_by(ID).agg(
        pl.col("eligible_time").filter("is_eligible").min().alias("first_eligible"),
        pl.col("is_indeterminate").any().alias("unknown"),
        pl.col(f"{trial}_first_delivery_time").min().alias("first_charted"))
    patients = cohort.select(ID, "imv_outcome").join(by_patient, on=ID, how="left")
    never = patients.filter(pl.col("first_eligible").is_null())
    site_charts = by_patient["first_charted"].is_not_null().any()
    outcomes = never["imv_outcome"].value_counts(sort=True).sort("count", "imv_outcome", descending=[True, False])

    rows = [("in the cohort", patients.height), ("eligible on at least one day", patients.height - never.height),
            ("never eligible", never.height),
            *((f"never eligible: {outcome}", n) for outcome, n in outcomes.iter_rows()),
            ("never eligible, but eligibility not known on at least one day", never["unknown"].sum()),
            ("trial charted before the first eligible time",
             patients.filter(pl.col("first_charted") < pl.col("first_eligible")).height if site_charts else None),
            ("trial charted, never eligible", never["first_charted"].is_not_null().sum() if site_charts else None)]
    return pl.DataFrame(rows, schema={"event": pl.Utf8, "hospitalizations": pl.Int64}, orient="row").select(
        pl.lit(trial.upper()).alias("trial"), "event", "hospitalizations")


def started_trials(days: pl.DataFrame, cohort: pl.DataFrame, site: str) -> pl.DataFrame:
    """D-85. Per hospital: the SBTs that started (2 minutes), by how they went on. Counts only, for the shared folder.

    Held 30 minutes; cut short by the end of the ventilation, which is an extubation for most; or not sustained
    while the patient stayed on the ventilator. Only the last group can be a trial that was stopped or failed,
    and it also holds short changes of the settings that were never meant as a trial.
    """
    started = pl.col("is_eligible") & (pl.col("SBT_delivery_2min_primary") == 1)
    held = started & (pl.col("SBT_delivery_30min") == 1)
    ended = started & ~held & pl.col("SBT_ended_with_ventilation")
    return (
        days.filter("is_vent_day").join(cohort.select(ID, "hospital_id"), on=ID, how="left")
        .group_by(pl.col("hospital_id").fill_null("unknown")).agg(
            started.sum().alias("n_started"), held.sum().alias("n_held_30min"), ended.sum().alias("n_ended_with_ventilation"),
            (started & ~held & ~ended).sum().alias("n_not_sustained"))
        .select(pl.lit(site).alias("site"), pl.all()).sort("hospital_id")
    )


def eligibility_switches(days: pl.DataFrame, trial: str, site: str) -> pl.DataFrame:
    """D-82. Ventilator days by whether they are eligible with the hours in a row and with the hours added up.

    reason_in_a_row says why the day is not eligible in the main rule. On a day that switches, `too_short` means
    a break of the sedation or of the ventilation, and for the SBT `resp_unstable` or `hemo_unstable` names the
    condition that broke the hours. Counts only, for the shared folder.
    """
    groups = [pl.col("is_eligible").alias("eligible_in_a_row"), pl.col(f"{trial}_eligible_added_up").alias("eligible_added_up"),
              pl.col("eligibility_failure_reason").fill_null("eligible").alias("reason_in_a_row")]
    return (days.filter("is_vent_day").group_by(groups).agg(pl.len().alias("n_days"))
            .select(pl.lit(site).alias("site"), pl.lit(trial).alias("trial"), pl.all())
            .sort("eligible_in_a_row", "eligible_added_up", "reason_in_a_row", descending=[True, True, False]))


def agreement(days: pl.DataFrame, flags: list[str], reference: str) -> pl.DataFrame:
    """Each delivery flag against the flowsheet label on eligible days. The R step adds the confidence intervals."""
    rows, sub = [], days.filter("is_eligible")
    for flag in flags:
        found, charted = pl.col(flag) == 1, pl.col(reference) == 1
        tp, fp, fn, tn = sub.select(
            (found & charted).sum().alias("tp"), (found & ~charted).sum().alias("fp"),
            (~found & charted).sum().alias("fn"), (~found & ~charted).sum().alias("tn")).row(0)
        n = tp + fp + fn + tn
        by_chance = ((tp + fp) * (tp + fn) + (fn + tn) * (fp + tn)) / n**2 if n else 1

        def ratio(a, b):
            return round(a / b, 4) if b else None

        rows.append({"flag": flag, "TP": tp, "FP": fp, "FN": fn, "TN": tn, "Accuracy": ratio(tp + tn, n),
                     "Sensitivity": ratio(tp, tp + fn), "Specificity": ratio(tn, tn + fp), "PPV": ratio(tp, tp + fp),
                     "NPV": ratio(tn, tn + fn), "F1": ratio(2 * tp, 2 * tp + fp + fn),
                     "Cohen_Kappa": ratio((tp + tn) / n - by_chance, 1 - by_chance) if n else None})
    return pl.DataFrame(rows)
