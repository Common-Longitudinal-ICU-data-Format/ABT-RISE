"""Worst SOFA of a time window, from clifpy. The same settings for every SOFA of the study (P35, P36)."""
import math

import polars as pl
from clifpy.utils.sofa_polars import compute_sofa_polars

ID = "hospitalization_id"
BATCH_SIZE = 10_000   # hospitalizations. A site with little memory sets sofa_batch_size in clif_config.json


def worst_sofa(windows: pl.DataFrame, key: str, data_directory: str, timezone: str, batch_size: int = BATCH_SIZE) -> pl.DataFrame:
    """One row per key with sofa_total. windows has the key, hospitalization_id, start_dttm and end_dttm.

    clifpy holds all rows of its patients in memory, so a large site needs batches. They have about the same size.
    """
    stays = windows.select(pl.col(ID).unique().sort()).with_row_index("_place")
    n_batches = max(1, math.ceil(stays.height / batch_size))
    batches = [windows.join(stays.filter(pl.col("_place") % n_batches == i), on=ID, how="semi") for i in range(n_batches)]
    return pl.concat([
        compute_sofa_polars(data_directory=data_directory, cohort_df=batch, filetype="parquet", id_name=key, extremal_type="worst",
                            fill_na_scores_with_zero=True, remove_outliers=True, timezone=timezone)
        .select(key, "sofa_total")
        for batch in batches])
