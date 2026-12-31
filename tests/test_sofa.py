"""Batches of SOFA. Made-up hospitalizations; clifpy is replaced by a stand-in."""
import sys
from pathlib import Path

import polars as pl

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "code"))
from helper import sofa  # noqa: E402


def test_batches_are_even_and_give_the_result_of_one_run(monkeypatch):
    sizes = []

    def stand_in(cohort_df, id_name, **settings):
        sizes.append(cohort_df["hospitalization_id"].n_unique())
        assert settings["timezone"] == "US/Central" and settings["fill_na_scores_with_zero"]
        return cohort_df.select(id_name, pl.col("hospitalization_id").cast(pl.Int64).alias("sofa_total"), pl.lit(1).alias("other"))

    monkeypatch.setattr(sofa, "compute_sofa_polars", stand_in)
    days = pl.DataFrame({"hospitalization_id": [str(i // 2) for i in range(22)], "day": [f"d{i}" for i in range(22)]})   # 11 stays, 2 days each

    whole = sofa.worst_sofa(days, "day", "folder", "US/Central", batch_size=100)
    batched = sofa.worst_sofa(days, "day", "folder", "US/Central", batch_size=5)

    # A last batch of one patient could lack a drug or a lab that clifpy needs as a column.
    assert sizes[0] == 11 and sorted(sizes[1:]) == [3, 4, 4]
    assert batched.columns == ["day", "sofa_total"]
    assert batched.sort("day").equals(whole.sort("day"))
