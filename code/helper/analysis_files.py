"""File 1 (one row per ventilator day) and File 2 (one row per hospitalization) for the R scripts.

Crosswalk: 1.1-1.26 and 2.1-2.22. Polars in, polars out. Column names follow the Excel; R reads them by name, so the order is not fixed.
"""
import polars as pl

from helper.localtime import instant
from helper.params import Params
from helper.trials import DAY, ID

DELIVERY = {"SAT_delivered_primary": "SAT_primary_delivery", "SAT_delivered_modified": "SAT_modified_delivery",
            "SBT_delivered_2min": "SBT_delivery_2min_primary", "SBT_delivered_5min": "SBT_delivery_5min_secondary"}
ELIGIBLE = {"SAT_delivered_primary": "SAT_eligible", "SAT_delivered_modified": "SAT_eligible",
            "SBT_delivered_2min": "SBT_eligible", "SBT_delivered_5min": "SBT_eligible"}
ROLLING = dict(zip(("SAT_prop_primary", "SAT_prop_modified", "SBT_prop_2min", "SBT_prop_5min"), DELIVERY))
FINAL = dict(zip(("SAT_prop_final_primary", "SAT_prop_final_modified", "SBT_prop_final_2min", "SBT_prop_final_5min"),
                 DELIVERY))
AGENTS = ["propofol", "fentanyl", "hydromorphone", "morphine", "lorazepam", "midazolam", "nmb"]
FIELDS = ["screen_pass_fail", "screen_performed", "delivery_pass_fail", "delivery_performed"]
PRIOR = {"SOFA_prior": "sofa_prior", "FiO2_prior": "fio2_prior", "PEEP_prior": "peep_prior", "NEE_prior": "nee_prior"}
MEANS = {"SOFA_mean": "SOFA_prior", "FiO2_mean": "FiO2_prior", "PEEP_mean": "PEEP_prior", "NEE_mean": "NEE_prior",
         "NEE_unknown_mean": "NEE_unknown_prior", "vaso_mean": "vaso_prior",
         "sedation_mean": "sedation_prior", **{f"{a}_mean": f"{a}_prior_flag" for a in AGENTS}}
AWAKENING = ["awakening_4h", "time_to_RASS0_h", "RASS0_event", "time_to_reinit_h", "reinit_event"]
HOSPITAL = ["hospital_id", "hospital_type", "location_type"]


def _given(*columns: str) -> pl.Expr:
    """0/1: any of the prior-day flags is true. No data on the day before = 0."""
    return pl.any_horizontal(pl.col(columns).fill_null(False)).cast(pl.Int8)


def file1(sat: pl.DataFrame, sbt: pl.DataFrame, cohort: pl.DataFrame, p: Params) -> pl.DataFrame:
    """1.1-1.26 from the step 03 and 04 day files: ventilator days only.

    Delivery flags are 0 on days that are not eligible (the day files hold null there).
    The awakening columns stay null on days without a primary SAT (1.23-1.25).
    """
    trial = {"sat": sat, "sbt": sbt}
    days = (
        sat.filter("is_vent_day")
        .join(sbt.select(DAY, pl.col("is_eligible").alias("_sbt_eligible"), DELIVERY["SBT_delivered_2min"],
                         DELIVERY["SBT_delivered_5min"], pl.col("^sbt_.*$")), on=DAY, how="left")
        .join(cohort.select(ID, *HOSPITAL, pl.col("intubation_time").dt.date().alias("vent_start_date"),
                            pl.col("index_episode_num").alias("imv_episode_num")), on=ID, how="left")
    )
    raw = [f"{t}_{f}_raw" for t in trial for f in FIELDS]
    out = days.select(
        *HOSPITAL, ID, "vent_start_date", "vent_day", "icu_day", "icu_day_date", "imv_episode_num",
        pl.col("is_eligible").cast(pl.Int8).alias("SAT_eligible"),
        pl.col("_sbt_eligible").cast(pl.Int8).alias("SBT_eligible"),
        *(pl.col(source).fill_null(0).cast(pl.Int8).alias(name) for name, source in DELIVERY.items()),
        *(pl.col(f"{t}_ground_truth").fill_null(0).cast(pl.Int8).alias(f"flowsheet_{t.upper()}") for t in trial),
        *raw,
        *(pl.col(f"{t}_delivery_pass_fail_count").fill_null(0).alias(f"{t}_delivery_pass_fail_count") for t in trial),
        # Beyond the Excel: a day's screen and its number of charted deliveries, not only its last text.
        *(pl.col(f"{t}_{x}").fill_null(0).alias(f"{t}_{x}") for t in trial for x in ("delivery_count", "screen_done")),
        *(pl.when(pl.any_horizontal(pl.col([f"{t}_{f}_raw" for f in FIELDS]).is_not_null()))
          .then(pl.lit("yes")).otherwise(pl.lit("missing")).alias(f"flowsheet_{t.upper()}_documented") for t in trial),
        (pl.col("outcome") == 2).fill_null(False).cast(pl.Int8).alias("extubated"),
        # 1.18 gives a death on the same date priority. This one does not: the 12-hour rule in R decides.
        pl.col("extubation_day").fill_null(False).cast(pl.Int8).alias("extubation_day"),
        *(pl.col(source).alias(name) for name, source in PRIOR.items()),
        # A vasopressor ran at a dose that is not known: NEE_prior does not show it.
        pl.col("nee_unknown_prior").fill_null(False).cast(pl.Int8).alias("NEE_unknown_prior"),
        # A vasopressor at any charted row of the day before. NEE_prior is a median, 0 after a short course.
        _given("vaso_prior").alias("vaso_prior"),
        _given(*(f"{drug}_prior" for drug in p("medications.sedatives")), "opioid_prior", "nmb_prior").alias("sedation_prior"),
        *(_given(f"{a}_prior").alias(f"{a}_prior_flag") for a in AGENTS),
        *AWAKENING,
    ).sort(ID, "vent_day")
    return out.with_columns(
        # 1.26: delivered / eligible over the earlier ventilator days; 0 when none were eligible
        (pl.col(done).cum_sum().shift(1) / pl.col(ELIGIBLE[done]).cum_sum().shift(1)).over(ID)
        .fill_nan(0.0).fill_null(0.0).alias(name)
        for name, done in ROLLING.items()
    )


def first_hours(wide: pl.DataFrame, cohort: pl.DataFrame, p: Params) -> pl.DataFrame:
    """2.19 without SOFA: the first hours after intubation, summarised like the prior-day columns.

    FiO2 and PEEP medians, vaso = NEE above 0 or a vasopressor at a dose that is not known, sedation =
    any sedative, opioid or paralytic (as 1.20d).
    Only rows of the wide table count; it starts at the intubation or before.
    """
    hours = p("analysis_files.first_hours")
    drugs = p("medications.sedatives") + p("medications.opioids") + ["max_paralytics"]
    start = pl.col("intubation_time")
    return (
        wide.join(cohort.select(ID, "intubation_time").drop_nulls(), on=ID)
        .filter(pl.col("recorded_dttm") >= start, pl.col("recorded_dttm") < start + pl.duration(hours=hours))
        .group_by(ID).agg(
            pl.col("fio2_set").median().alias("FiO2_24h"),
            pl.col("peep_set").median().alias("PEEP_24h"),
            ((pl.col("nee") > 0).fill_null(False) | pl.col("nee_unconverted")).any().cast(pl.Int8).alias("vaso_24h"),
            pl.any_horizontal(pl.col(drugs) > 0).fill_null(False).any().cast(pl.Int8).alias("sedation_24h"),
        )
    )


# CLIF discharge_category, same closed dispositions as Compass V10-11.
CLOSED = {
    "home", "skilled nursing facility (snf)", "expired", "acute inpatient rehab facility",
    "hospice", "long term care hospital (ltach)", "acute care hospital", "group home",
    "chemical dependency", "against medical advice (ama)", "assisted living", "other",
    "psychiatric hospital", "shelter", "jail",
}


def _days(duration: pl.Expr) -> pl.Expr:
    return duration.dt.total_microseconds() / 86_400_000_000


def _rounded_days(duration: pl.Expr) -> pl.Expr:
    # Match Compass Python rounding even at half-centiday ties such as 2.225.
    return duration.dt.total_microseconds().map_elements(
        lambda us: round(us / 86_400_000_000, 2), return_dtype=pl.Float64)


def outcomes(episodes: pl.DataFrame, cohort: pl.DataFrame, p: Params) -> tuple[pl.DataFrame, pl.DataFrame]:
    """One common disposition-based endpoint and a separate linked-death sensitivity.

    Use all confirmed IMV episodes including tracheostomies. Only observed transitions
    enter the multistate analysis, which censors at live discharge.
    """
    start, left = pl.col("intubation_time"), pl.col("discharge_dttm")
    category = pl.col("discharge_category").cast(pl.String).str.to_lowercase()
    expired = category == p("death.expired_category")
    cutoff = start + pl.duration(days=p("analysis_files.vfd_days"))
    minimum = pl.duration(hours=p("analysis_files.minimum_free_hours"))
    valid = (category.is_in(CLOSED) & (start >= pl.col("admission_dttm")) & (start < left)).fill_null(False)
    clock = cohort.select(
        ID, start, left, pl.col("imv_outcome_time"), pl.min_horizontal(cutoff, left).alias("_stop"),
        pl.col("death_dttm").cast(cohort.schema["intubation_time"]), expired.alias("_expired"), valid.alias("_valid"),
        (expired & (left <= cutoff)).alias("_died"),
    )
    end, begin, stop = pl.col("episode_end"), pl.col("episode_start"), pl.col("_stop")
    runs = (episodes.select(ID, begin, end).join(clock, on=ID)
            .filter("_valid", begin <= stop, end.is_null() | (end > start))
            .sort(ID, "episode_start"))
    last = runs.group_by(ID).agg(
        end.max().alias("_final"),
        (end.is_null() | (end > left)).any().alias("_unresolved"),
        (begin <= start).any().alias("_index"),
        (end.is_null() & (begin < stop)).any().alias("_open"),
    )
    valid = pl.col("_valid") & pl.col("_index").fill_null(False)
    died, death = pl.col("_died"), pl.col("death_dttm")
    free = cutoff - pl.col("_final")
    success = ~died & ~pl.col("_unresolved") & (free >= minimum)
    # The linked time of death, from two sources that can disagree: the discharge disposition and
    # the recorded death time. Death records are incomplete and discordant between sources, so
    # the two are combined and nobody is dropped for a disagreement:
    #   - An expired discharge is the death. The patient died in hospital, at the discharge time.
    #   - After a live discharge a recorded death counts, unless it lies before that discharge by
    #     more than the in-hospital window, or before the intubation. Such a record cannot be right,
    #     so it is ignored.
    # death_time_conflict marks every disagreement beyond the window, for the site to count.
    window = pl.duration(hours=p("death.in_hospital_window_hours"))
    in_hospital = pl.col("_expired")
    impossible = ~in_hospital & ((death < left - window) | (death < start))
    contradicts_the_discharge = in_hospital & ((death < left - window) | (death > left + window) | (death < start))
    conflict = (impossible | contradicts_the_discharge).fill_null(False)
    linked = pl.when(in_hospital).then(left).when(~impossible).then(death)
    summary = (clock.join(last, on=ID, how="left")
               .select(
                   ID, (_days(pl.col("imv_outcome_time") - start) * 24).alias("index_imv_hours"),
                   pl.when(valid).then(died.cast(pl.Int8)).alias("death_28d"),
                   pl.when(valid).then(pl.when(success).then(_rounded_days(free)).otherwise(0.0)).alias("VFD_28"),
                   # Not rounded: the count model takes the complete days of this one.
                   pl.when(valid).then(pl.when(success).then(_days(free)).otherwise(0.0)).alias("_exact_days"),
                   (~valid | (~pl.col("_expired") & (left < cutoff)) | pl.col("_open").fill_null(False))
                   .alias("vfd_incomplete"),
                   conflict.alias("death_time_conflict"),
                   pl.when(valid).then((linked <= cutoff).fill_null(False).cast(pl.Int8))
                   .alias("death_28d_linked"),
                   pl.when(valid).then(_days(linked - start)).alias("days_to_death_linked"),
                   pl.when(valid).then(pl.when(died).then(pl.lit("died")).when(success).then(pl.lit("extubated"))
                                       .otherwise(pl.lit("censored"))).alias("liberation_event"),
                   pl.when(valid).then(_days(pl.when(success).then("_final").otherwise(stop) - start)).alias("liberation_time"),
               )
               .with_columns(pl.when(pl.col("death_28d_linked").is_not_null())
                             .then(pl.when(pl.col("death_28d_linked") == 1).then(0.0).otherwise("_exact_days"))
                             .alias("VFD_28_linked"))
               .drop("_exact_days"))

    # Counting-process intervals (start, stop]. Death takes priority over a coincident switch.
    runs = runs.with_columns(begin.shift(-1).over(ID).alias("_next"))
    intervals = []
    for state, a, b, target in (("imv", pl.max_horizontal(start, begin), end, "off"),
                                ("off", end, pl.col("_next"), "imv")):
        until = pl.min_horizontal(stop, b)
        intervals.append(runs.filter(a < until).select(
            ID, _days(a - start).alias("start"), _days(until - start).alias("stop"), pl.lit(state).alias("state"),
            pl.when((until == stop) & died).then(pl.lit("dead"))
            .when(b <= stop).then(pl.lit(target)).otherwise(pl.lit("censored")).alias("event")))
    states = pl.concat(intervals).join(last.filter("_index").select(ID), on=ID).sort(ID, "start")
    return summary, states


def window_exposures(days: pl.DataFrame, cohort: pl.DataFrame, trial: str, p: Params) -> pl.DataFrame:
    """Freeze each exposure at confirmation, including the duration required for the signal."""
    from helper.sbt import DELIVERY as sbt_minutes
    from helper.trials import minutes

    start = pl.col("intubation_time")
    source = "intubation_time_instant" if "intubation_time_instant" in cohort.columns else "intubation_time"
    zone = cohort.schema[source].time_zone

    # The day files are in local wall time. Eligibility and delivery fall after 03:00, never in an hour the clock repeats.
    signals = ["eligible_time", *(DELIVERY[done] + "_time" for name, done in FINAL.items() if name.startswith(trial))]
    days = days.with_columns(instant(pl.col(name).cast(pl.Datetime("us")), zone) for name in signals)
    at = pl.col("eligible_time")
    cols = []
    # Two windows after intubation: up to the landmark, and the whole VFD period.
    for label, hours in (("landmark", p("analysis_files.landmark_hours")), ("28d", 24 * p("analysis_files.vfd_days"))):
        cutoff = start + pl.duration(hours=hours)
        eligible = (at <= cutoff) & (at >= start)
        cols.append(eligible.sum().alias(f"{trial}_eligible_{label}"))
        for name, done in FINAL.items():
            if not name.startswith(trial):
                continue
            flag = DELIVERY[done]
            hold = p("sat.delivery_off_min") if trial == "SAT" else p(sbt_minutes[flag])
            confirmed = pl.col(flag + "_time") + minutes(hold)
            cols.append(pl.when(eligible.sum() > 0).then(
                (eligible & (confirmed <= cutoff)).sum() / eligible.sum()
            ).otherwise(0.0).alias(name + "_" + label))
    return (days.join(cohort.select(ID, pl.col(source).alias("intubation_time")), on=ID)
            .group_by(ID).agg(*cols))


def file2(f1: pl.DataFrame, cohort: pl.DataFrame, sat: pl.DataFrame, sbt: pl.DataFrame,
          first: pl.DataFrame, outcome: pl.DataFrame, p: Params) -> pl.DataFrame:
    """2.1-2.22: every hospitalization of the cohort, also those without a ventilator day (R drops them)."""
    trial_windows = window_exposures(sat, cohort, "SAT", p).join(
        window_exposures(sbt, cohort, "SBT", p), on=ID, how="full", coalesce=True)
    windows = [name for name in trial_windows.columns if name != ID]
    per_hosp = f1.group_by(ID).agg(
        *(pl.when(pl.col(ELIGIBLE[done]).sum() > 0)
          .then(pl.col(done).sum() / pl.col(ELIGIBLE[done]).sum()).otherwise(0.0).alias(name)
          for name, done in FINAL.items()),
        *(pl.col(source).mean().alias(name) for name, source in MEANS.items()),
        pl.len().alias("n_vent_days"),
    )
    first_sbt = sbt.filter("is_eligible").group_by(ID).agg(pl.col("eligible_time").min().alias("_first_sbt"))
    flowsheet = {
        f"site_has_flowsheet_{t}": days.select(pl.any_horizontal(
            pl.col(f"{t}_delivery_pass_fail_raw", f"{t}_delivery_performed_raw").is_not_null()).any()).item()
        for t, days in (("sat", sat), ("sbt", sbt))}
    hours_since_intubation = (pl.col("_first_sbt") - pl.col("intubation_time")).dt.total_seconds() / 3600
    return (
        cohort.join(per_hosp, on=ID, how="left").join(first_sbt, on=ID, how="left").join(first, on=ID, how="left").join(outcome, on=ID, how="left", validate="1:1")
        .join(trial_windows, on=ID, how="left")
        .with_columns(pl.col(*FINAL, *windows).fill_null(0), pl.col("n_vent_days").fill_null(0).cast(pl.Int64))
        .select(
            ID, *HOSPITAL,
            pl.col("age_at_admission").alias("age"), pl.col("sex_category").alias("sex"), pl.col("cci_score").alias("CCI"),
            *FINAL, *MEANS, *windows, "n_vent_days", "mv_count_in_whole_hospitalization", "mv_count_in_index_icu_stay",
            (pl.col("first_icu_los_hours") / 24).alias("ICU_LOS"),
            "death_flag", "days_to_death", "extubation_flag", "time_to_extubation",
            "VFD_28", "death_28d", "vfd_incomplete", "liberation_event", "liberation_time",
            pl.lit(p("analysis_files.landmark_hours")).alias("landmark_hours"),
            "death_time_conflict", "death_28d_linked", "days_to_death_linked", "VFD_28_linked", "discharge_dttm", "index_imv_hours",
            *(pl.lit(v).alias(k) for k, v in flowsheet.items()),
            "death_in_hosp", "discharge_category",
            pl.col("intubation_time").alias("intubation_dttm"), "extubation_method",
            hours_since_intubation.alias("hours_to_first_SBT_elig"),
            "SOFA_24h", "FiO2_24h", "PEEP_24h", "vaso_24h", "sedation_24h",
            "intubation_left_censored", "extubation_target", "extubation_confidence_tier",
        )
        .sort(ID)
    )


def column_summary(files: dict[str, pl.DataFrame]) -> pl.DataFrame:
    """Counts only, for the shared folder: every column, its type and how often it is empty."""
    return pl.DataFrame([
        {"file": name, "column": column, "dtype": str(frame.schema[column]), "rows": frame.height,
         "n_missing": frame[column].null_count()}
        for name, frame in files.items() for column in frame.columns])
