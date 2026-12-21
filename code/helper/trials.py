"""Rules shared by the SAT and SBT steps: how long a condition held, day labels, prior day.

Crosswalk: P32, P34, P36-P41, 1.14-1.18. Polars in, polars out.
"""
import polars as pl

from helper.params import Params

ID, DAY = "hospitalization_id", "hosp_id_icu_day"
TIME = pl.col("recorded_dttm")


def minutes(value: float) -> pl.Expr:
    return pl.duration(seconds=int(value * 60))


def spells(wide: pl.DataFrame, condition: pl.Expr) -> pl.DataFrame:
    """Unbroken stretches (start, end) in which the condition holds.

    A charted state lasts until the next charted row, so a stretch ends at the first row
    where the condition fails. Nothing is assumed after the last row of a hospitalization.
    """
    return (
        wide.sort(ID, "recorded_dttm")
        .select(ID, "recorded_dttm", condition.fill_null(False).alias("_holds"),
                TIME.shift(-1).over(ID).fill_null(TIME).alias("_next"))
        .with_columns(pl.col("_holds").rle_id().over(ID).alias("_run"))
        .filter("_holds")
        .group_by(ID, "_run").agg(TIME.min().alias("start"), pl.col("_next").max().alias("end"))
        .drop("_run").sort(ID, "start")
    )


def held_in_night(held: pl.DataFrame, days: pl.DataFrame, hours: float) -> pl.DataFrame:
    """First time in the night at which the condition had held for `hours`, per ventilator day."""
    start, end = pl.max_horizontal("start", "night_start"), pl.min_horizontal("end", "night_end")
    return (
        days.filter("is_vent_day").select(ID, DAY, "night_start", "night_end").join(held, on=ID)
        .filter(end - start >= minutes(60 * hours))
        .group_by(DAY).agg((start.min() + minutes(60 * hours)).alias("eligible_time"))
    )


def any_in_night(wide: pl.DataFrame, days: pl.DataFrame, **conditions: pl.Expr) -> pl.DataFrame:
    """True when a condition holds at any time of the night, per ventilator day."""
    nights = days.filter("is_vent_day").select(ID, DAY, "night_start", "night_end")
    out = nights.select(DAY)
    for name, condition in conditions.items():
        hit = (nights.join(spells(wide, condition), on=ID)
               .filter((pl.col("start") <= pl.col("night_end")) & (pl.col("end") > pl.col("night_start"))))
        out = out.with_columns(pl.col(DAY).is_in(hit[DAY].implode()).alias(name))
    return out


def flowsheet_days(assessments: pl.DataFrame, days: pl.DataFrame, trial: str) -> pl.DataFrame:
    """1.14-1.17 for trial 'sat' or 'sbt': label, last charted text and number of entries, per ICU day.

    Label 1 = delivery pass/fail charted with any value, or delivery performed = yes. Screening
    fields never count. Nothing charted = 0. Step 01 has already mapped yes / no to 1 / 0.
    """
    fields = [f"{trial}_{x}" for x in ("screen_pass_fail", "screen_performed", "delivery_pass_fail", "delivery_performed")]
    pass_fail, performed = f"{trial}_delivery_pass_fail", f"{trial}_delivery_performed"
    field, text = pl.col("assessment_category"), pl.col("_text")
    charted = (
        assessments.filter(field.is_in(fields))
        .with_columns(pl.coalesce("categorical_value", pl.col("numerical_value").cast(pl.Utf8)).alias("_text"),
                      TIME.dt.date().alias("icu_day_date"))
        .filter(text.is_not_null())
        .sort(ID, "recorded_dttm")
        .group_by(ID, "icu_day_date", maintain_order=True).agg(
            *(text.filter(field == f).last().alias(f"{f}_raw") for f in fields),
            (field == pass_fail).sum().cast(pl.Int64).alias(f"{pass_fail}_count"),
            ((field == pass_fail) | ((field == performed) & (pl.col("numerical_value") == 1))).any()
            .cast(pl.Int8).alias(f"{trial}_ground_truth"))
    )
    return (
        days.select(ID, DAY, "icu_day_date").join(charted, on=[ID, "icu_day_date"], how="left")
        .with_columns(pl.col(f"{pass_fail}_count", f"{trial}_ground_truth").fill_null(0))
        .drop(ID, "icu_day_date")
    )


def prior_day(wide: pl.DataFrame, p: Params) -> pl.DataFrame:
    """P37-P41: medians and any dose > 0 on the calendar day before, keyed by the day itself."""
    sedatives, opioids = p("medications.sedatives"), p("medications.opioids")

    def given(drugs):
        return pl.any_horizontal(pl.col(drugs) > 0).fill_null(False).any()

    return wide.group_by(ID, (pl.col("icu_day") + 1).alias("icu_day")).agg(
        *(pl.col(column).median().alias(name) for name, column in {
            "fio2_prior": "fio2_set", "peep_prior": "peep_set", "nee_prior": "nee",
            "rass_prior": "rass", "gcs_prior": "gcs_total"}.items()),
        *(given([drug]).alias(f"{drug}_prior") for drug in sedatives + opioids),
        given([d for d in sedatives if d != "propofol"]).alias("bzd_prior"),
        given(opioids).alias("opioid_prior"),
        given(["max_paralytics"]).alias("nmb_prior"),
    )


def day_outcome(days: pl.DataFrame, cohort: pl.DataFrame, p: Params) -> pl.DataFrame:
    """P34, 1.18: 3 = date of death, else 2 = date of extubation, else 0."""
    expired = pl.col("discharge_category").str.to_lowercase() == p("death.expired_category")
    died = pl.coalesce("death_dttm", pl.when(expired).then("discharge_dttm"))
    day = pl.col("icu_day_date")
    return (
        days.select(ID, DAY, "icu_day_date")
        .join(cohort.select(ID, "death_dttm", "discharge_dttm", "discharge_category", "extubation_time"), on=ID)
        .select(DAY, pl.when(died.dt.date() == day).then(3)
                .when(pl.col("extubation_time").dt.date() == day).then(2).otherwise(0).alias("outcome"))
    )
