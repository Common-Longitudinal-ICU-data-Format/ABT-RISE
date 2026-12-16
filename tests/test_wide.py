"""Wide table rules on small made-up patients. No site data is read."""
import sys
from datetime import datetime
from pathlib import Path

import polars as pl
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "code"))
from helper import wide as rules  # noqa: E402
from helper.params import all_medications, load_params  # noqa: E402

P = load_params()


def t(hour, minute=0):
    return datetime(2020, 1, 1, hour, minute)


def med_table(*rows):
    """Rows of (time, medication, action, dose)."""
    return pl.DataFrame(
        [("H1", *r) for r in rows], orient="row",
        schema={"hospitalization_id": pl.Utf8, "recorded_dttm": pl.Datetime("us"), "med_category": pl.Utf8,
                "mar_action_category": pl.Utf8, "med_dose_converted": pl.Float64})


def vent_table(*rows):
    """Rows of (time, device, mode, pressure support, PEEP), with the other carried columns empty."""
    frame = pl.DataFrame(
        [("H1", *r) for r in rows], orient="row",
        schema={"hospitalization_id": pl.Utf8, "recorded_dttm": pl.Datetime("us"), "device_category": pl.Utf8,
                "mode_category": pl.Utf8, "pressure_support_set": pl.Float64, "peep_set": pl.Float64})
    carried = (P("wide.forward_fill_columns") + P("wide.forward_fill_same_device")
               + P("wide.forward_fill_same_mode") + all_medications(P))
    return frame.with_columns(pl.lit(None, pl.Float64).alias(c) for c in carried if c not in frame.columns)


def running(*rows):
    """Doses carried forward and summed up, on an empty ventilator table."""
    wide = rules.doses(med_table(*rows), P)
    empty = vent_table().drop(all_medications(P))
    return rules.dose_summaries(rules.carry_forward(empty.join(wide, on=rules.KEY, how="full", coalesce=True), P), P)


def test_bag_change_keeps_the_running_dose():
    out = rules.doses(med_table((t(1), "propofol", "stop", 0.0), (t(1), "propofol", "start", 20.0)), P)
    assert out["propofol"].to_list() == [20.0]


@pytest.mark.parametrize("charted", [0.0, None, 20.0])
def test_a_stop_is_dose_zero_whatever_is_charted(charted):
    assert rules.doses(med_table((t(1), "propofol", "stop", charted)), P)["propofol"].to_list() == [0.0]


def test_bag_change_without_an_action_column():
    out = rules.doses(med_table((t(1), "propofol", None, 0.0), (t(1), "propofol", None, 20.0)), P)
    assert out["propofol"].to_list() == [20.0]


def test_paralytic_still_runs_when_another_drug_is_charted():
    out = running((t(1), "cisatracurium", "start", 3.0), (t(2), "propofol", "start", 20.0),
                  (t(3), "cisatracurium", "stop", 0.0))
    assert out["max_paralytics"].to_list() == [3.0, 3.0, 0.0]


def test_sedation_ends_when_the_last_agent_stops():
    out = running((t(1), "fentanyl", "start", 50.0), (t(2), "propofol", "start", 20.0),
                  (t(3), "propofol", "stop", 0.0), (t(4), "fentanyl", "stop", 0.0))
    assert out["min_sedation_dose_2"].to_list() == [50.0, 20.0, 50.0, None]


def test_nee_adds_every_running_vasopressor():
    out = running((t(1), "propofol", "start", 20.0), (t(2), "norepinephrine", "start", 0.1),
                  (t(3), "vasopressin", "start", 0.04), (t(4), "angiotensin", "start", 20.0))
    assert out["nee"][0] is None  # no vasopressor charted yet
    assert out["nee"].to_list()[1:] == pytest.approx([0.1, 0.2, 0.4])  # 20 ng/kg/min x 0.01 = 0.2


def test_settings_do_not_cross_a_device_or_mode_change():
    out = rules.carry_forward(vent_table(
        (t(1), "imv", "pressure support/cpap", 12.0, 5.0), (t(2), None, None, None, None),
        (t(3), "imv", "pressure control", None, None), (t(4), "imv", "pressure support/cpap", None, None),
        (t(5), "nasal cannula", None, None, None)), P)
    assert out["device_category"].to_list() == ["imv"] * 4 + ["nasal cannula"]
    assert out["pressure_support_set"].to_list() == [12.0, 12.0, None, None, None]
    assert out["peep_set"].to_list() == [5.0, 5.0, 5.0, 5.0, None]


def test_nothing_is_carried_to_another_patient():
    table = vent_table((t(1), "imv", "pressure control", None, 8.0), (t(2), None, None, None, None))
    table = table.with_columns(pl.Series("hospitalization_id", ["H1", "H2"]))
    out = rules.carry_forward(table, P)
    assert out["device_category"].to_list() == ["imv", None] and out["peep_set"].to_list() == [8.0, None]


def test_flowsheets_keep_text_and_missing_names_become_null():
    rows = pl.DataFrame({
        "hospitalization_id": ["H1"] * 3, "recorded_dttm": [t(1), t(1), t(2)],
        "assessment_category": ["sat_delivery_performed", "sat_delivery_performed", "sbt_delivery_pass_fail"],
        "numerical_value": [0.0, 1.0, None], "categorical_value": ["no - hemodynamics", "yes", "Other (see comment)"]})
    out = rules.flowsheets(rows, P).sort("recorded_dttm")
    assert out["sat_delivery_performed"].to_list() == [1.0, None]
    assert out["sat_delivery_performed_raw"].to_list() == ["yes", None]
    assert out["sbt_delivery_pass_fail_raw"].to_list() == [None, "Other (see comment)"]
    assert out["sbt_screen_performed"].null_count() == 2


def test_only_the_index_icu_stay_is_kept():
    cohort = pl.DataFrame({"hospitalization_id": ["H1"], "first_icu_start": [t(2)], "first_icu_end": [t(4)]})
    rows = med_table(*((t(h), "propofol", "start", 1.0) for h in range(1, 6))).rename({"recorded_dttm": "admin_dttm"})
    assert rules.in_index_icu(rows, cohort, "admin_dttm")["recorded_dttm"].to_list() == [t(2), t(3), t(4)]
