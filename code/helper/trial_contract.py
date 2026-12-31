"""Rules that ABT-RISE and CLIF Compass apply in the same way. This file is identical in both repositories.

Each function takes prepared polars tables and returns a table. It reads no patient data, path or site setting.
"""
import polars as pl

ID, DAY, TIME = "hospitalization_id", "hosp_id_icu_day", "recorded_dttm"


# An entry without a usable dose: it was not given, or could not be converted. The dose before it no longer holds.
NO_DOSE = -1.0


def limit_carry(wide: pl.DataFrame, drugs: list[str], hours: float) -> pl.DataFrame:
    """Carry each charted dose forward, a running dose for at most `hours`.

    `wide` has one row per charted time and one column per drug. What an entry says, and what is
    carried from it until the next entry of the drug:
      - above 0: the dose runs. Without a newer entry it lapses after `hours`, and is null from then on.
      - 0: a charted stop.
      - NO_DOSE: null. Whatever ran before is over, and nobody charted a stop.
      - null: no entry of this drug at this time.
    So a dose of 0 always comes from a charted stop, and null never does.

    Each lapse gets a row at its exact time, marked expiry_row, unless it falls after the last
    charted row: nothing is assumed after that row.
    """
    time, limit = pl.col(TIME), pl.duration(hours=hours)

    def lapse_times(drug):
        """When a running dose of the drug reaches the limit without a newer entry."""
        entries = wide.filter(pl.col(drug).is_not_null()).sort(ID, TIME)
        renewed = (time.shift(-1).over(ID) <= time + limit).fill_null(False)
        return entries.filter(pl.col(drug) > 0, ~renewed).select(ID, (time + limit).alias(TIME))

    def carried(drug):
        last_dose = pl.col(drug).forward_fill().over(ID)
        last_entry = pl.when(pl.col(drug).is_not_null()).then(time).forward_fill().over(ID)
        holds = (last_dose == 0) | ((last_dose > 0) & (time - last_entry < limit))
        return pl.when(holds).then(last_dose).alias(drug)

    last_row = wide.group_by(ID).agg(time.max().alias("_last"))
    new_rows = (
        pl.concat([lapse_times(drug) for drug in drugs]).unique()
        .join(last_row, on=ID).filter(time < pl.col("_last")).drop("_last")
        .join(wide, on=[ID, TIME], how="anti")
        .with_columns(time.cast(wide.schema[TIME]), expiry_row=pl.lit(True))
    )
    wide = pl.concat([wide.with_columns(expiry_row=pl.lit(False)), new_rows], how="diagonal").sort(ID, TIME)
    return wide.with_columns(carried(drug) for drug in drugs)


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
