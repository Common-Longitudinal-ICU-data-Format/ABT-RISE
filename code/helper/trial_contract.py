"""Rules that ABT-RISE and CLIF Compass apply in the same way. This file is identical in both repositories.

Each function takes prepared polars tables and returns a table. It reads no patient data, path or site setting.
"""
import polars as pl

ID, DAY, TIME = "hospitalization_id", "hosp_id_icu_day", "recorded_dttm"
DELIVERY_FIELDS = ("screen_pass_fail", "screen_performed", "delivery_pass_fail", "delivery_performed")


def limit_carry(wide: pl.DataFrame, drugs: list[str], groups: dict[str, list[str]], hours: float) -> pl.DataFrame:
    """Carry each charted dose forward, a running dose for at most `hours`.

    `wide` has one row per charted time and one column per drug, null where the drug has no entry.
    A stop (dose 0) lasts until the next entry. A running dose without a newer entry is not known
    after `hours`: the dose becomes null, and the flag of its group is true, until the next entry.
    It is never read as a stop. `groups` names the flag columns to add and the drugs of each.
    Each lapse gets a row at its exact time, marked expiry_row, unless it falls after the last
    charted row: nothing is assumed after that row.
    """
    time, limit = pl.col(TIME), pl.duration(hours=hours)

    def lapse_times(drug):
        """When a running dose of the drug reaches the limit without a newer entry."""
        entries = wide.filter(pl.col(drug).is_not_null()).sort(ID, TIME)
        renewed = (time.shift(-1).over(ID) <= time + limit).fill_null(False)
        return entries.filter(pl.col(drug) > 0, ~renewed).select(ID, (time + limit).alias(TIME))

    def lapsed(drug):
        last_entry = pl.when(pl.col(drug).is_not_null()).then(time).forward_fill().over(ID)
        running = pl.col(drug).forward_fill().over(ID) > 0
        return (running & (time - last_entry >= limit)).fill_null(False)

    last_row = wide.group_by(ID).agg(time.max().alias("_last"))
    new_rows = (
        pl.concat([lapse_times(drug) for drug in drugs]).unique()
        .join(last_row, on=ID).filter(time < pl.col("_last")).drop("_last")
        .join(wide, on=[ID, TIME], how="anti")
        .with_columns(time.cast(wide.schema[TIME]), expiry_row=pl.lit(True))
    )
    wide = pl.concat([wide.with_columns(expiry_row=pl.lit(False)), new_rows], how="diagonal").sort(ID, TIME)
    return wide.with_columns(
        *(pl.when(~lapsed(drug)).then(pl.col(drug).forward_fill().over(ID)).alias(drug) for drug in drugs),
        *(pl.any_horizontal(lapsed(drug) for drug in members).alias(flag) for flag, members in groups.items()))


def follows_full_support(wide: pl.DataFrame, full: pl.Expr, blank: pl.Expr, minutes: float) -> pl.DataFrame:
    """Per charted row: had full support run without a break for `minutes`, right up to this row?

    `full` and `blank` are true or false on a row. A blank row has no charted level of support.
    Looking back from a switch, blank rows are skipped. They still end the stretch of full
    support and add no time to it.
    """
    time = pl.col(TIME)
    rows = wide.sort(ID, TIME).select(
        ID, TIME, full.fill_null(False).alias("full"), blank.fill_null(False).alias("blank"),
        time.shift(-1).over(ID).alias("row_end"))
    # A stretch is a run of rows that are all full support, or all not.
    rows = rows.with_columns(pl.col("full").rle_id().over(ID).alias("stretch"))
    rows = rows.with_columns((pl.col("row_end") - time.min().over(ID, "stretch")).alias("held"))
    rows = rows.with_columns((pl.col("full") & (pl.col("held") >= pl.duration(minutes=minutes))).alias("long_enough"))
    before = pl.when(~pl.col("blank")).then("long_enough").forward_fill().shift(1).over(ID)
    return rows.select(ID, time.alias("start"), before.fill_null(False).alias("from_full_support"))


def reference_days(assessments: pl.DataFrame, days: pl.DataFrame, trial: str) -> pl.DataFrame:
    """The flowsheet reference for trial 'sat' or 'sbt', per ICU day.

    <trial>_reference_status is one of:
      positive  delivery performed = 1, or a delivery result of pass or fail (a failed trial was still tried)
      negative  delivery performed = 0
      conflict  both of the above on the same day
      invalid   a delivery entry that is none of these values
      unknown   no delivery entry. Screening entries never count.
    <trial>_ground_truth is 1 for positive, 0 for negative and null for the rest: a day without a
    readable record is not a day without a trial.
    """
    fields = [f"{trial}_{name}" for name in DELIVERY_FIELDS]
    result, performed = f"{trial}_delivery_pass_fail", f"{trial}_delivery_performed"
    field = pl.col("assessment_category")
    text = pl.col("categorical_value").cast(pl.String).str.strip_chars().str.to_lowercase()
    # Step 01 maps yes / no to 1 / 0 in numerical_value. Some sites chart the digit as text only.
    number = pl.coalesce("numerical_value", pl.when(text.is_in(["0", "1"])).then(text).cast(pl.Float64))
    charted_text = pl.coalesce(pl.when(text != "").then("categorical_value"), pl.col("numerical_value").cast(pl.String))

    yes = ((field == performed) & (number == 1)) | ((field == result) & text.is_in(["pass", "fail"]))
    no = (field == performed) & (number == 0)
    unreadable = field.is_in([result, performed]) & ~(yes | no).fill_null(False)

    by_day = (
        assessments.filter(field.is_in(fields))
        .with_columns(charted_text.alias("_text"), pl.col(TIME).dt.date().alias("icu_day_date"))
        .filter(pl.col("_text").is_not_null())
        .sort(ID, TIME)
        .group_by(ID, "icu_day_date").agg(
            *(pl.col("_text").filter(field == f).last().alias(f"{f}_raw") for f in fields),
            (field == result).sum().cast(pl.Int64).alias(f"{result}_count"),
            yes.any().alias("_yes"), no.any().alias("_no"), unreadable.any().alias("_unreadable"))
    )
    status = (
        pl.when(pl.col("_yes") & pl.col("_no")).then(pl.lit("conflict"))
        .when("_unreadable").then(pl.lit("invalid"))
        .when("_yes").then(pl.lit("positive"))
        .when("_no").then(pl.lit("negative"))
        .otherwise(pl.lit("unknown"))
    )
    truth = pl.when(status == "positive").then(1).when(status == "negative").then(0).cast(pl.Int8)
    return (
        days.select(ID, DAY, "icu_day_date").join(by_day, on=[ID, "icu_day_date"], how="left")
        .with_columns(pl.col(f"{result}_count").fill_null(0),
                      status.alias(f"{trial}_reference_status"), truth.alias(f"{trial}_ground_truth"))
        .drop(ID, "icu_day_date", "_yes", "_no", "_unreadable")
    )


def with_coverage(days: pl.DataFrame, trial: str, threshold: float) -> pl.DataFrame:
    """Add <trial>_covered: does this hospital chart the trial often enough, in the year of the day, to be compared?

    Covered = at least `threshold` of the hospital's ventilated hospitalizations in that calendar
    year have a positive or negative reference day. `days` needs hospital_id.
    """
    year = pl.col("icu_day_date").dt.year().alias("_year")
    readable = pl.col(f"{trial}_ground_truth").is_not_null()
    share = (
        days.filter("is_vent_day").group_by("hospital_id", year)
        .agg((pl.col(ID).filter(readable).n_unique() / pl.col(ID).n_unique()).alias("_share"))
    )
    return (
        days.with_columns(year).join(share, on=["hospital_id", "_year"], how="left")
        .with_columns((pl.col("_share") >= threshold).fill_null(False).alias(f"{trial}_covered"))
        .drop("_year", "_share")
    )
