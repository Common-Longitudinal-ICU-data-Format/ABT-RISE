"""Worst SOFA of a time window, from clifpy. The same settings for every SOFA of the study (P35, P36).

Step 02b calculates it once. Steps 03 and 05 read it with read_sofa().
"""
import math
from pathlib import Path

import polars as pl
from clifpy.utils.sofa_polars import compute_sofa_polars

from helper import versions
from helper.localtime import instant
from helper.params import Params

ID, DAY = "hospitalization_id", "hosp_id_icu_day"
DAYS_FILE, FIRST_FILE = "sofa_days.parquet", "sofa_first_hours.parquet"
BATCH_SIZE = 10_000   # hospitalizations. A site with little memory sets sofa_batch_size in clif_config.json


def day_windows(days: pl.DataFrame, timezone: str) -> pl.DataFrame:
    """Each ICU day from local midnight to the next."""
    midnight = pl.col("icu_day_date").cast(pl.Datetime("us"))
    return days.select(ID, DAY, instant(midnight, timezone).alias("start_dttm"),
                       instant(midnight + pl.duration(days=1), timezone).alias("end_dttm"))


def first_windows(cohort: pl.DataFrame, p: Params) -> pl.DataFrame:
    """The first hours after intubation (2.19). Elapsed time, so it is added to the instant and not to the local clock."""
    start = pl.col("intubation_time_instant")
    return cohort.select(ID, start.alias("start_dttm"),
                         (start + pl.duration(hours=p("analysis_files.first_hours"))).alias("end_dttm")).drop_nulls()


def worst_sofa(windows: pl.DataFrame, key: str, data_directory: str, timezone: str, batch_size: int = BATCH_SIZE) -> pl.DataFrame:
    """One row per key with sofa_total. windows has the key, hospitalization_id, start_dttm and end_dttm.

    clifpy holds all rows of its patients in memory, so a large site needs batches. They have about the same size.
    """
    if batch_size < 1:
        raise ValueError("sofa_batch_size in clif_config.json must be 1 or more")
    stays = windows.select(pl.col(ID).unique().sort()).with_row_index("_place")
    n_batches = max(1, math.ceil(stays.height / batch_size))
    scores = []
    for i in range(n_batches):
        batch = windows.join(stays.filter(pl.col("_place") % n_batches == i), on=ID, how="semi")
        scores.append(
            compute_sofa_polars(data_directory=data_directory, cohort_df=batch, filetype="parquet", id_name=key, extremal_type="worst",
                                fill_na_scores_with_zero=True, remove_outliers=True, timezone=timezone)
            .select(key, "sofa_total"))
        print(f"SOFA per {key}: batch {i + 1} of {n_batches} done", flush=True)
    return windows.select(key).join(pl.concat(scores), on=key, how="left")


def read_sofa(path: Path, wanted: pl.Series, p: Params) -> pl.DataFrame:
    """The scores that step 02b wrote. They must hold every wanted key, or step 01 ran again without step 02b."""
    versions.require_current(p, path)
    scores = pl.read_parquet(path)
    if not wanted.is_in(scores[wanted.name].implode()).all():
        raise ValueError(f"{path.name} is not of this cohort: run step 02b again")
    return scores
