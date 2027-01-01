"""Table 1, and the events before a patient was first eligible."""
from datetime import datetime

import polars as pl

from helper.reports import _summary, before_eligibility, level_name


def test_levels_with_equal_counts_come_in_the_order_of_their_names():
    """Otherwise two runs on the same data could write different files."""
    levels = _summary(pl.Series(["b", "c", "a", "c", None]), "levels")
    assert list(levels["levels"].items()) == [("c", 2), ("a", 1), ("b", 1)] and levels["n_missing"] == 1


def test_a_level_has_one_name_at_every_site():
    """CLIF 2.1 and 3.0 write a race differently. The sites' tables are pooled by this name."""
    races = pl.DataFrame({"race": ["Black or African American", "black_or_african_american", " White ", None]})
    assert races.select(level_name("race"))["race"].to_list() == ["black or african american"] * 2 + ["white", None]


def test_events_before_the_first_eligible_time():
    """One patient each. A to C were eligible on day 2 at 04:00. Nobody is excluded, only counted."""
    eligible_at, early, late = datetime(2020, 1, 2, 4), datetime(2020, 1, 2, 3), datetime(2020, 1, 2, 9)
    first_charted = {"A": early, "B": late, "C": None, "D": late, "E": None, "F": None}
    outcome = {"A": "extubated", "B": "died on ventilator", "C": "extubated", "D": "extubated",
               "E": "died on ventilator", "F": "tracheostomy", "G": "extubated"}         # G has no ventilator day
    days = pl.DataFrame([{"hospitalization_id": h, "is_vent_day": True, "is_eligible": h in "ABC", "is_indeterminate": h == "F",
                          "eligible_time": eligible_at if h in "ABC" else None, "sbt_first_delivery_time": at}
                         for h, at in first_charted.items()], infer_schema_length=None)
    cohort = pl.DataFrame({"hospitalization_id": list(outcome), "imv_outcome": list(outcome.values())})

    def counts(table):
        return dict(table.select("event", "hospitalizations").iter_rows())
    assert counts(before_eligibility(days, cohort, "sbt")) == {
        "in the cohort": 7, "eligible on at least one day": 3, "never eligible": 4,
        "never eligible: extubated": 2, "never eligible: died on ventilator": 1, "never eligible: tracheostomy": 1,
        "never eligible, but eligibility not known on at least one day": 1,
        "trial charted before the first eligible time": 1, "trial charted, never eligible": 1}
    no_flowsheet = days.with_columns(pl.lit(None, pl.Datetime("us")).alias("sbt_first_delivery_time"))
    assert counts(before_eligibility(no_flowsheet, cohort, "sbt"))["trial charted before the first eligible time"] is None
