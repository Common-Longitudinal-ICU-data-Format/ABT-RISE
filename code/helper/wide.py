"""Rules for the wide table: one row per charted time, every data element side by side.

Crosswalk: P13-P23 and fixes C4, C5. Polars in, polars out. No eligibility here.
"""
import polars as pl

from helper.params import Params, all_medications

ID = "hospitalization_id"
KEY = [ID, "recorded_dttm"]


def in_index_icu(rows: pl.DataFrame, cohort: pl.DataFrame, time: str = "recorded_dttm") -> pl.DataFrame:
    """Rows charted during the index ICU stay, with the time column named recorded_dttm."""
    return (
        rows.rename({time: "recorded_dttm"})
        .join(cohort.select(ID, "first_icu_start", "first_icu_end"), on=ID)
        .filter(pl.col("recorded_dttm").is_between("first_icu_start", "first_icu_end"))
        .drop("first_icu_start", "first_icu_end")
    )


def ventilator(resp: pl.DataFrame, p: Params) -> pl.DataFrame:
    """P21. Rows sharing a time: last text value, mean of the numbers."""
    return resp.group_by(KEY, maintain_order=True).agg(
        pl.col(p("wide.resp_text_columns")).last(), pl.col(p("wide.resp_numeric_columns")).mean())


def measurements(rows: pl.DataFrame, category: str, value: str, names: list[str]) -> pl.DataFrame:
    """P20, P23. One column per name, mean per time. A name the site does not chart is null."""
    return rows.group_by(KEY).agg(pl.col(value).filter(pl.col(category) == n).mean().alias(n) for n in names)


def flowsheets(rows: pl.DataFrame, p: Params) -> pl.DataFrame:
    """P22, C5. Each field as 1 / 0 and as the charted text (_raw). A yes wins over a no at the same time."""
    names = p("assessments.flowsheet_categories")
    rows = rows.filter(pl.col("assessment_category").is_in(names)).with_columns(
        pl.coalesce("categorical_value", pl.col("numerical_value").cast(pl.Utf8)).alias("_text"))

    def field(column, n):
        return pl.col(column).filter(pl.col("assessment_category") == n)

    return rows.group_by(KEY, maintain_order=True).agg(
        *(field("numerical_value", n).max().alias(n) for n in names),
        *(field("_text", n).drop_nulls().last().alias(f"{n}_raw") for n in names))


def doses(meds: pl.DataFrame, p: Params) -> pl.DataFrame:
    """P13-P15. One dose column per medication.

    A stop is dose 0. A bag or rate change is charted as a stop and a start at the same
    time; the running dose is kept, not the average with the 0 of the stop.
    """
    stopped = pl.col("mar_action_category") == p("medications.stop_action")
    meds = meds.with_columns(pl.when(stopped).then(0.0).otherwise("med_dose_converted").alias("_dose"))

    def dose(n):
        d = pl.col("_dose").filter(pl.col("med_category") == n)
        return pl.coalesce(d.filter(d > 0).mean(), d.max()).alias(n)

    return meds.group_by(KEY).agg(dose(n) for n in all_medications(p))


def carry_forward(wide: pl.DataFrame, p: Params) -> pl.DataFrame:
    """Keep the last charted value until the next one, within a hospitalization.

    Ventilator settings are dropped when the device changes, and pressure support also
    when the mode changes: a setting of the previous device or mode no longer applies.
    """
    always = p("wide.forward_fill_columns")
    if p("wide.forward_fill_medications"):
        always = always + all_medications(p)
    return (
        wide.sort(KEY)
        .with_columns(pl.col(always).forward_fill().over(ID))
        .with_columns(pl.col("device_category").rle_id().over(ID).alias("_device_run"))
        .with_columns(pl.col(p("wide.forward_fill_same_device")).forward_fill().over(ID, "_device_run"))
        .with_columns(pl.struct("_device_run", "mode_category").rle_id().over(ID).alias("_mode_run"))
        .with_columns(pl.col(p("wide.forward_fill_same_mode")).forward_fill().over(ID, "_mode_run"))
        .drop("_device_run", "_mode_run")
    )


def dose_summaries(wide: pl.DataFrame, p: Params) -> pl.DataFrame:
    """P16-P19, C4. Call after carry_forward(), so every running infusion is seen on every row."""
    sedatives, sedation = p("medications.sedatives"), p("medications.sedatives") + p("medications.opioids")
    weights = p("medications.nee_weights")
    return wide.with_columns(
        pl.min_horizontal(pl.when(pl.col(c) > 0).then(c) for c in sedation).alias("min_sedation_dose_2"),
        pl.min_horizontal(sedation).alias("min_sedation_dose"),
        pl.min_horizontal(sedatives).fill_null(0).alias("min_sedation_dose_non_ops"),
        pl.max_horizontal(p("medications.paralytics")).fill_null(0).alias("max_paralytics"),
        pl.when(pl.any_horizontal(pl.col(c).is_not_null() for c in weights))
        .then(pl.sum_horizontal(pl.col(c).fill_null(0) * w for c, w in weights.items())).alias("nee"),
    )
