"""Table 1."""
import polars as pl

from helper.reports import _summary


def test_levels_with_equal_counts_come_in_the_order_of_their_names():
    """Otherwise two runs on the same data could write different files."""
    levels = _summary(pl.Series(["b", "c", "a", "c", None]), "levels")
    assert list(levels["levels"].items()) == [("c", 2), ("a", 1), ("b", 1)] and levels["n_missing"] == 1
