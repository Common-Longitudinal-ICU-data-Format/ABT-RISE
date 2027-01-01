"""Rules for the wide table: one row per charted time, every data element side by side.

Crosswalk: P13-P23 and fixes C4, C5. Polars in, polars out. No eligibility here.
"""
import polars as pl

from helper.params import Params, all_medications
from helper.trial_contract import NO_DOSE, limit_carry

ID = "hospitalization_id"
KEY = [ID, "recorded_dttm"]
UNCONVERTED = "_unconverted"


def in_followed_time(rows: pl.DataFrame, cohort: pl.DataFrame, time: str = "recorded_dttm") -> pl.DataFrame:
    """Rows charted during the index ICU stay or the followed ventilation, with the time column named recorded_dttm.

    The two always overlap, so this is one period without a gap: from the earlier start to
    the later end. It covers the same days as cohort_days.parquet.
    """
    period = cohort.select(
        ID, pl.min_horizontal("first_icu_start", "intubation_time").alias("_from"),
        pl.max_horizontal("first_icu_end", "imv_outcome_time").alias("_to"))
    return (
        rows.rename({time: "recorded_dttm"}).join(period, on=ID)
        .filter(pl.col("recorded_dttm").is_between("_from", "_to")).drop("_from", "_to")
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
    """P13-P15. One dose column per medication, in the terms of trial_contract.limit_carry.

    A stop, or a charted dose of 0, is dose 0. A bag or rate change is charted as a stop and a start at the same
    time; the running dose is kept, not the average with the 0 of the stop.

    For the NEE agents a charted dose above 0 that has no usable unit is NO_DOSE, and <name>_unconverted
    is 1 until the next entry of the drug. That also holds beside the stop of a bag change: the drug runs on.
    """
    charted, converted = pl.col("med_dose"), pl.col("med_dose_converted")
    stopped = ((pl.col("mar_action_category") == p("medications.stop_action")) | (charted == 0)).fill_null(False)
    pressor = pl.col("med_category").is_in(list(p("medications.nee_weights")))
    failed = (pressor & ~stopped & (charted > 0) & converted.is_null()).fill_null(False)
    meds = meds.with_columns(
        failed.alias("_failed"), pl.when(stopped).then(0.0).when(failed).then(NO_DOSE).otherwise(converted).alias("_dose"))

    def dose(n):
        d = pl.col("_dose").filter(pl.col("med_category") == n)
        return pl.coalesce(d.filter(d > 0).mean(), d.filter(d == NO_DOSE).first(), d.max()).alias(n)

    def unconverted(n):
        """1: only a dose without a usable unit runs. 0: a usable dose or only a stop. Null: not charted."""
        mine = pl.col("med_category") == n
        usable = (pl.col("_dose").filter(mine) > 0).any()
        entry = pl.col("_dose").filter(mine).is_not_null().any()
        return pl.when(entry).then((pl.col("_failed").filter(mine).any() & ~usable).cast(pl.Float64)).alias(n + UNCONVERTED)

    return meds.group_by(KEY).agg(
        *(dose(n) for n in all_medications(p)), *(unconverted(n) for n in p("medications.nee_weights")))


GROUPS = ("medications.sedatives", "medications.opioids", "medications.paralytics", "medications.nee_weights")


def entry_gaps(doses: pl.DataFrame, p: Params) -> pl.DataFrame:
    """How long a running dose goes without a newer entry, per medication group. Counts and shares only.

    A gap runs from an entry with a dose above 0, converted or not, to the next entry of the same drug. The table
    shows whether medications.carry_hours suits the charting of this site (DEV-18): the share of
    gaps longer than 6, 12 and 24 hours is the share of running doses that would lapse.
    n_without_next counts the running doses that were the last entry of their drug: no stop was charted.
    """
    time = pl.col("recorded_dttm")
    hours_to_next = (time.shift(-1).over(ID) - time).dt.total_microseconds() / 3_600_000_000
    rows = []
    for group in GROUPS:
        gaps = pl.concat([
            doses.filter(pl.col(drug).is_not_null()).sort(KEY)
            .select(pl.col(drug).alias("dose"), hours_to_next.alias("hours")).filter(pl.col("dose") != 0)
            for drug in p(group)])["hours"]
        without_next, gaps = gaps.null_count(), gaps.drop_nulls()
        rows.append({
            "medication_group": group.removeprefix("medications."), "n_without_next": without_next, "n_gaps": gaps.len(),
            "median_hours": gaps.median(), "p95_hours": gaps.quantile(0.95), "p99_hours": gaps.quantile(0.99),
            **{f"share_over_{limit}h": (gaps > limit).mean() for limit in (6, 12, 24)}})
    return pl.DataFrame(rows).with_columns(pl.col(pl.Float64).round(3))


def carry_forward(wide: pl.DataFrame, p: Params) -> pl.DataFrame:
    """Keep the last charted value until the next one, within a hospitalization.

    A running dose, and the flag of a dose that could not be converted, is carried for at most
    medications.carry_hours. After that the infusion is taken as stopped, at a time nobody charted
    (limit_carry: the dose is null, and expiry_row marks the rows added for it). Ventilator settings are dropped when the device changes,
    and pressure support also when the mode changes: a setting of the previous device or mode
    no longer applies.
    """
    unconverted = [n + UNCONVERTED for n in p("medications.nee_weights")]
    return (
        limit_carry(wide, all_medications(p) + unconverted, p("medications.carry_hours"))
        .with_columns(pl.col(p("wide.forward_fill_columns")).forward_fill().over(ID))
        .with_columns(pl.col("device_category").rle_id().over(ID).alias("_device_run"))
        .with_columns(pl.col(p("wide.forward_fill_same_device")).forward_fill().over(ID, "_device_run"))
        .with_columns(pl.struct("_device_run", "mode_category").rle_id().over(ID).alias("_mode_run"))
        .with_columns(pl.col(p("wide.forward_fill_same_mode")).forward_fill().over(ID, "_mode_run"))
        .drop("_device_run", "_mode_run")
    )


def dose_summaries(wide: pl.DataFrame, p: Params) -> pl.DataFrame:
    """P16-P19, C4. Call after carry_forward(), so every running infusion is seen on every row.

    nee_unconverted: a vasopressor runs at a dose that could not be converted, so nee holds only
    the other vasopressors and the true value is higher. Like a dose, that lasts for at most
    medications.carry_hours.
    """
    sedatives, sedation = p("medications.sedatives"), p("medications.sedatives") + p("medications.opioids")
    weights = p("medications.nee_weights")
    return wide.with_columns(
        pl.min_horizontal(pl.when(pl.col(c) > 0).then(c) for c in sedation).alias("min_sedation_dose_2"),
        pl.min_horizontal(sedation).alias("min_sedation_dose"),
        pl.min_horizontal(sedatives).fill_null(0).alias("min_sedation_dose_non_ops"),
        pl.max_horizontal(p("medications.paralytics")).fill_null(0).alias("max_paralytics"),
        pl.when(pl.any_horizontal(pl.col(c).is_not_null() for c in weights))
        .then(pl.sum_horizontal(pl.col(c).fill_null(0) * w for c, w in weights.items())).alias("nee"),
        pl.any_horizontal((pl.col(c + UNCONVERTED) > 0).fill_null(False) for c in weights).alias("nee_unconverted"),
    ).drop(c + UNCONVERTED for c in weights)
