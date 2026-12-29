"""File 1 (one row per ventilator day) and File 2 (one row per hospitalization) for the R scripts.

Crosswalk: 1.1-1.26 and 2.1-2.22. Polars in, polars out. Column names follow the Excel; R reads them by name, so the order is not fixed.
"""
import polars as pl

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
         "sedation_mean": "sedation_prior", **{f"{a}_mean": f"{a}_prior_flag" for a in AGENTS}}
AWAKENING = ["awakening_4h", "time_to_RASS0_h", "RASS0_event", "time_to_reinit_h", "reinit_event"]
HOSPITAL = ["hospital_id", "hospital_type", "location_type"]


def _given(*columns: str) -> pl.Expr:
    """0/1: any of the prior-day flags is true. No data on the day before = 0."""
    return pl.any_horizontal(pl.col(columns).fill_null(False)).cast(pl.Int8)


def file1(sat: pl.DataFrame, sbt: pl.DataFrame, cohort: pl.DataFrame) -> pl.DataFrame:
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
        *(pl.when(pl.any_horizontal(pl.col([f"{t}_{f}_raw" for f in FIELDS]).is_not_null()))
          .then(pl.lit("yes")).otherwise(pl.lit("missing")).alias(f"flowsheet_{t.upper()}_documented") for t in trial),
        (pl.col("outcome") == 2).fill_null(False).cast(pl.Int8).alias("extubated"),
        *(pl.col(source).alias(name) for name, source in PRIOR.items()),
        _given("propofol_prior", "bzd_prior", "opioid_prior", "nmb_prior").alias("sedation_prior"),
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

    FiO2 and PEEP medians, vaso = NEE above 0, sedation = any sedative, opioid or paralytic (as 1.20d).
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
            (pl.col("nee") > 0).fill_null(False).any().cast(pl.Int8).alias("vaso_24h"),
            pl.any_horizontal(pl.col(drugs) > 0).fill_null(False).any().cast(pl.Int8).alias("sedation_24h"),
        )
    )


def ventilated_days(episodes: pl.DataFrame, last_imv: pl.DataFrame, cohort: pl.DataFrame, p: Params) -> pl.DataFrame:
    """2.12: calendar days with ventilation among the first vfd_days, day 1 = the day of intubation.

    Counts the followed ventilation and every later one, also after a tracheostomy. A ventilation
    without a charted end lasts until the last ventilator record, or through the last day when the
    patient left the hospital on the ventilator (as imv.outcome_max_gap_hours).
    """
    first = pl.col("intubation_time").dt.date()
    last = first + pl.duration(days=p("analysis_files.vfd_days") - 1)
    left = pl.col("discharge_dttm") - pl.col("_last_imv") <= pl.duration(hours=p("imv.outcome_max_gap_hours"))
    stop = pl.coalesce(pl.col("episode_end").dt.date(), pl.when(left).then(last), pl.col("_last_imv").dt.date())
    return (
        episodes.join(cohort.select(ID, "intubation_time", "discharge_dttm"), on=ID).join(last_imv, on=ID, how="left")
        .filter(pl.col("episode_end").is_null() | (pl.col("episode_end") > pl.col("intubation_time")))
        .select(ID, pl.max_horizontal(pl.col("episode_start").dt.date(), first).alias("_a"), pl.min_horizontal(stop, last).alias("_b"))
        .filter(pl.col("_a") <= pl.col("_b"))
        .select(ID, pl.date_ranges("_a", "_b").alias("_day")).explode("_day")
        .group_by(ID).agg(pl.col("_day").n_unique().cast(pl.Int32).alias("_ventilated_days"))
    )


def file2(f1: pl.DataFrame, cohort: pl.DataFrame, sat: pl.DataFrame, sbt: pl.DataFrame,
          first: pl.DataFrame, ventilated: pl.DataFrame, p: Params) -> pl.DataFrame:
    """2.1-2.22: every hospitalization of the cohort, also those without a ventilator day (R drops them)."""
    vfd = p("analysis_files.vfd_days")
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
    extubated_by = (pl.col("extubation_flag") == 1) & (pl.col("time_to_extubation") <= vfd)
    hours_since_intubation = (pl.col("_first_sbt") - pl.col("intubation_time")).dt.total_seconds() / 3600
    return (
        cohort.join(per_hosp, on=ID, how="left").join(first_sbt, on=ID, how="left").join(first, on=ID, how="left").join(ventilated, on=ID, how="left")
        .with_columns(pl.col(*FINAL).fill_null(0.0), pl.col("n_vent_days").fill_null(0).cast(pl.Int64))
        .select(
            ID, *HOSPITAL,
            pl.col("age_at_admission").alias("age"), pl.col("sex_category").alias("sex"), pl.col("cci_score").alias("CCI"),
            *FINAL, *MEANS, "n_vent_days", "mv_count_in_whole_hospitalization", "mv_count_in_index_icu_stay",
            (pl.col("first_icu_los_hours") / 24).alias("ICU_LOS"),
            "death_flag", "days_to_death", "extubation_flag", "time_to_extubation",
            pl.when((pl.col("death_flag") == 0) & extubated_by).then(vfd - pl.col("_ventilated_days"))
            .otherwise(0).cast(pl.Int32).alias("VFD_28"),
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
