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


def night_eligibility(wide: pl.DataFrame, days: pl.DataFrame, state: pl.Expr, hours: float) -> pl.DataFrame:
    """Adds eligible_time, is_eligible and is_indeterminate from a row state that is true, false or null (not known).

    Eligible: the state is known to hold for `hours` in a row inside the night, first at eligible_time.
    Indeterminate: not eligible, but it would be if every row that is not known held.
    Its hours would first be reached at possible_time.
    Otherwise the day is not eligible, whatever the missing values were.
    """
    known = held_in_night(spells(wide, state.fill_null(False)), days, hours)
    possible = held_in_night(spells(wide, state.fill_null(True)), days, hours).rename({"eligible_time": "possible_time"})
    eligible = pl.col("eligible_time").is_not_null()
    return days.join(known, on=DAY, how="left").join(possible, on=DAY, how="left").with_columns(
        eligible.alias("is_eligible"),
        (~eligible & pl.col("possible_time").is_not_null()).alias("is_indeterminate"))


def any_in_night(wide: pl.DataFrame, days: pl.DataFrame, **conditions: pl.Expr) -> pl.DataFrame:
    """True when a condition holds at any time of the night, per ventilator day. The night ends just before night_end."""
    nights = days.filter("is_vent_day").select(ID, DAY, "night_start", "night_end")
    out = nights.select(DAY)
    for name, condition in conditions.items():
        hit = (nights.join(spells(wide, condition), on=ID)
               .filter((pl.col("start") < pl.col("night_end")) & (pl.col("end") > pl.col("night_start"))))
        out = out.with_columns(pl.col(DAY).is_in(hit[DAY].implode()).alias(name))
    return out


def flowsheet_days(assessments: pl.DataFrame, days: pl.DataFrame, trial: str) -> pl.DataFrame:
    """1.14-1.17 for trial 'sat' or 'sbt': label, last charted text and number of entries, per ICU day.

    Two columns beyond the Excel, because the last text of a day hides the earlier ones:
    screen_done = a screen result or screen performed = yes at any time of the day, and
    delivery_count = the number of different times at which a delivery was charted.

    Label 1 = delivery pass/fail charted with any value, or delivery performed = yes. Screening
    fields never count. Nothing charted = 0. Step 01 has already mapped yes / no to 1 / 0.
    """
    fields = [f"{trial}_{x}" for x in ("screen_pass_fail", "screen_performed", "delivery_pass_fail", "delivery_performed")]
    pass_fail, performed = f"{trial}_delivery_pass_fail", f"{trial}_delivery_performed"
    field, text = pl.col("assessment_category"), pl.col("_text")
    screen_pass_fail, screen_performed = f"{trial}_screen_pass_fail", f"{trial}_screen_performed"
    yes = (pl.col("numerical_value") == 1).fill_null(False)
    delivery = (field == pass_fail) | ((field == performed) & yes)
    screen = (field == screen_pass_fail) | ((field == screen_performed) & yes)
    charted = (
        assessments.filter(field.is_in(fields))
        .with_columns(pl.coalesce("categorical_value", pl.col("numerical_value").cast(pl.Utf8)).alias("_text"),
                      TIME.dt.date().alias("icu_day_date"))
        .filter(text.is_not_null())
        .sort(ID, "recorded_dttm")
        .group_by(ID, "icu_day_date", maintain_order=True).agg(
            *(text.filter(field == f).last().alias(f"{f}_raw") for f in fields),
            (field == pass_fail).sum().cast(pl.Int64).alias(f"{pass_fail}_count"),
            pl.col("recorded_dttm").filter(delivery).n_unique().cast(pl.Int64).alias(f"{trial}_delivery_count"),
            delivery.any().cast(pl.Int8).alias(f"{trial}_ground_truth"),
            screen.any().cast(pl.Int8).alias(f"{trial}_screen_done"))
    )
    return (
        days.select(ID, DAY, "icu_day_date").join(charted, on=[ID, "icu_day_date"], how="left")
        .with_columns(pl.col(f"{pass_fail}_count", f"{trial}_delivery_count", f"{trial}_ground_truth",
                             f"{trial}_screen_done").fill_null(0))
        .drop(ID, "icu_day_date")
    )


def prior_day(wide: pl.DataFrame, p: Params) -> pl.DataFrame:
    """P37-P41: medians and any dose > 0 on the calendar day before, keyed by the day itself.

    Rows added for a lapsed dose (expiry_row) are not charted, so they are left out.
    nee_unknown_prior: the vasopressor dose was not known at some time of that day, so
    nee_prior does not show all of it.
    vaso_prior: a vasopressor was running at any charted row of that day, the same rule as for the
    sedatives. The median is 0 when it ran for less than half of the rows.
    """
    sedatives, opioids = p("medications.sedatives"), p("medications.opioids")

    def given(drugs):
        return pl.any_horizontal(pl.col(drugs) > 0).fill_null(False).any()

    charted = wide.filter(~pl.col("expiry_row"))
    return charted.group_by(ID, (pl.col("icu_day") + 1).alias("icu_day")).agg(
        *(pl.col(column).median().alias(name) for name, column in {
            "fio2_prior": "fio2_set", "peep_prior": "peep_set", "nee_prior": "nee",
            "rass_prior": "rass", "gcs_prior": "gcs_total"}.items()),
        pl.col("nee_unconverted").any().alias("nee_unknown_prior"),
        ((pl.col("nee") > 0).fill_null(False) | pl.col("nee_unconverted")).any().alias("vaso_prior"),
        *(given([drug]).alias(f"{drug}_prior") for drug in sedatives + opioids),
        given(p("medications.benzodiazepines")).alias("bzd_prior"),
        given(opioids).alias("opioid_prior"),
        given(["max_paralytics"]).alias("nmb_prior"),
    )


def day_outcome(days: pl.DataFrame, cohort: pl.DataFrame, p: Params) -> pl.DataFrame:
    """P34, 1.18: 3 = date of death, else 2 = date of extubation, else 0.

    extubation_day: the date of extubation, also when the patient died later that day. Analysis 3
    needs it, because its rule for a terminal extubation counts 12 hours, not the calendar day.
    """
    expired = pl.col("discharge_category").str.to_lowercase() == p("death.expired_category")
    died = pl.coalesce("death_dttm", pl.when(expired).then("discharge_dttm"))
    day = pl.col("icu_day_date")
    extubation_day = (pl.col("extubation_time").dt.date() == day).fill_null(False)
    return (
        days.select(ID, DAY, "icu_day_date")
        .join(cohort.select(ID, "death_dttm", "discharge_dttm", "discharge_category", "extubation_time"), on=ID)
        .select(DAY, pl.when(died.dt.date() == day).then(3)
                .when(extubation_day).then(2).otherwise(0).alias("outcome"), extubation_day.alias("extubation_day"))
    )
