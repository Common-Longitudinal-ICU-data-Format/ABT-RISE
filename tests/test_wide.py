"""Wide table rules on small made-up patients. No site data is read."""
import sys
from datetime import datetime
from pathlib import Path

import polars as pl
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "code"))
from helper import wide as rules  # noqa: E402
from helper.params import all_medications, load_params  # noqa: E402
from helper.sat import no_paralytic  # noqa: E402

P = load_params()
UNCONVERTED = [n + rules.UNCONVERTED for n in P("medications.nee_weights")]
NOT_CONVERTED = 999.0


def t(hour, minute=0):
    return datetime(2020, 1, 1, hour, minute)


def med_table(*rows):
    """Rows of (time, medication, action, dose). The dose NOT_CONVERTED was charted, without a usable unit."""
    return pl.DataFrame(
        [("H1", *r) for r in rows], orient="row",
        schema={"hospitalization_id": pl.Utf8, "recorded_dttm": pl.Datetime("us"), "med_category": pl.Utf8,
                "mar_action_category": pl.Utf8, "med_dose_converted": pl.Float64}).with_columns(
        pl.col("med_dose_converted").alias("med_dose"),
        pl.when(pl.col("med_dose_converted") != NOT_CONVERTED).then("med_dose_converted").alias("med_dose_converted"))


def vent_table(*rows):
    """Rows of (time, device, mode, pressure support, PEEP), with the other carried columns empty."""
    frame = pl.DataFrame(
        [("H1", *r) for r in rows], orient="row",
        schema={"hospitalization_id": pl.Utf8, "recorded_dttm": pl.Datetime("us"), "device_category": pl.Utf8,
                "mode_category": pl.Utf8, "pressure_support_set": pl.Float64, "peep_set": pl.Float64})
    carried = (P("wide.forward_fill_columns") + P("wide.forward_fill_same_device")
               + P("wide.forward_fill_same_mode") + all_medications(P) + UNCONVERTED)
    return frame.with_columns(pl.lit(None, pl.Float64).alias(c) for c in carried if c not in frame.columns)


def running(*rows, p=P):
    """Doses carried forward and summed up, on an empty ventilator table."""
    wide = rules.doses(med_table(*rows), p)
    empty = vent_table().drop(all_medications(p) + UNCONVERTED)
    return rules.dose_summaries(rules.carry_forward(empty.join(wide, on=rules.KEY, how="full", coalesce=True), p), p)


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


def test_a_vasopressor_dose_without_a_usable_unit_is_flagged_until_the_next_dose():
    """DEV-14. A failed conversion is null in med_dose_converted; the charted dose is in med_dose."""
    out = running((t(1), "norepinephrine", "start", 0.1), (t(2), "norepinephrine", "start", NOT_CONVERTED),
                  (t(3), "propofol", "start", 20.0), (t(4), "norepinephrine", "start", 0.1),
                  (t(5), "norepinephrine", "start", NOT_CONVERTED), (t(6), "norepinephrine", "stop", None),
                  (t(7), "norepinephrine", "start", NOT_CONVERTED), (t(8), "norepinephrine", None, 0.0))
    assert out["nee_unconverted"].to_list() == [False, True, True, False, True, False, True, False]
    assert out["nee"][7] == 0.0


def test_a_dose_that_could_not_be_converted_replaces_the_earlier_dose():
    """Norepinephrine 0.3 is not known to run on once a newer dose is charted. Vasopressin still counts."""
    out = running((t(1), "norepinephrine", "start", 0.3), (t(2), "vasopressin", "start", 0.04),
                  (t(3), "norepinephrine", "start", NOT_CONVERTED))
    assert out["nee"].to_list() == pytest.approx([0.3, 0.4, 0.1])
    assert out["nee_unconverted"].to_list() == [False, False, True]


@pytest.mark.parametrize("new_dose, nee, unknown", [(0.1, 0.1, False), (NOT_CONVERTED, None, True)])
def test_a_vasopressor_bag_change_is_not_a_stop(new_dose, nee, unknown):
    """A stop and a start at 02:00. A new dose that could not be converted leaves the vasopressor not known."""
    out = running((t(1), "norepinephrine", "start", 0.3), (t(2), "norepinephrine", "stop", 0.0),
                  (t(2), "norepinephrine", "start", new_dose))
    assert (out["nee"][1], out["nee_unconverted"][1]) == (nee, unknown)
    assert out["norepinephrine"][1] == nee      # never the 0 of a charted stop


def test_a_mode_name_is_carried_like_the_other_ventilator_settings():
    """A T-piece charted by its mode name lasts through the vital sign a minute later, until the mode changes."""
    vent = vent_table((t(1), "imv", None, None, None), (t(1, 1), None, None, None, None),
                      (t(2), "imv", "pressure control", None, None), (t(3), "nasal cannula", None, None, None))
    out = rules.carry_forward(vent.with_columns(pl.Series("mode_name", ["t-piece", None, None, None])), P)
    assert out["mode_name"].to_list() == ["t-piece", "t-piece", None, None]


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


@pytest.mark.parametrize("intubation, outcome, kept", [
    (3, 4, [3, 4, 5]),        # ventilated inside the ICU stay: the ICU stay
    (2, 4, [2, 3, 4, 5]),     # intubated before the ICU
    (4, 6, [3, 4, 5, 6]),     # outcome after the ICU
    (1, 7, [1, 2, 3, 4, 5, 6, 7]),
])
def test_the_icu_stay_and_the_followed_ventilation_are_kept(intubation, outcome, kept):
    cohort = pl.DataFrame({"hospitalization_id": ["H1"], "first_icu_start": [t(3)], "first_icu_end": [t(5)],
                           "intubation_time": [t(intubation)], "imv_outcome_time": [t(outcome)]})
    rows = med_table(*((t(h), "propofol", "start", 1.0) for h in range(0, 9))).rename({"recorded_dttm": "admin_dttm"})
    assert rules.in_followed_time(rows, cohort, "admin_dttm")["recorded_dttm"].to_list() == [t(h) for h in kept]


SIX_HOURS = P.replace(medications__carry_hours=6)


def test_a_running_dose_is_carried_to_the_limit_then_it_lapses():
    """With a 6 h limit the lapse gets its own row at 07:00. From then on ketamine is taken as stopped."""
    out = running((t(1), "ketamine", "start", 10.), (t(9), "fentanyl", "start", 2.), p=SIX_HOURS)
    assert out["recorded_dttm"].to_list() == [t(1), t(7), t(9)]
    assert out["expiry_row"].to_list() == [False, True, False]
    assert out["ketamine"].to_list() == [10., None, None]


def test_the_limit_covers_charting_once_per_shift():
    """Fentanyl verified at 08:00 and again at 20:00 is known all day with the 12 h limit of the YAML."""
    assert P("medications.carry_hours") == 12
    out = running((t(8), "fentanyl", "start", 50.), (t(20), "fentanyl", "start", 50.), (t(23), "propofol", "start", 2.))
    assert out["recorded_dttm"].to_list() == [t(8), t(20), t(23)] and out["fentanyl"].to_list() == [50., 50., 50.]


def test_a_newer_entry_or_a_stop_keeps_the_dose_known():
    out = running((t(1), "propofol", "start", 10.), (t(6), "propofol", "start", 10.), (t(11), "propofol", "stop", 0.),
                  (t(20), "fentanyl", "start", 2.), p=SIX_HOURS)
    assert out["recorded_dttm"].to_list() == [t(1), t(6), t(11), t(20)]
    assert out["propofol"].to_list() == [10., 10., 0., 0.]


def test_a_lapsed_vasopressor_is_taken_as_stopped():
    out = running((t(1), "norepinephrine", "start", 0.1), (t(9), "propofol", "start", 2.), p=SIX_HOURS)
    assert out["nee"].to_list() == [0.1, None, None]
    assert not out["nee_unconverted"].any()


def test_a_dose_that_could_not_be_converted_is_not_known_only_up_to_the_limit():
    """The limit falls at 07:00, between two charted times, and gets its own row."""
    out = running((t(1), "norepinephrine", "start", NOT_CONVERTED), (t(5), "propofol", "start", 2.),
                  (t(9), "propofol", "start", 2.), p=SIX_HOURS)
    assert out["recorded_dttm"].to_list() == [t(1), t(5), t(7), t(9)]
    assert out["nee_unconverted"].to_list() == [True, True, False, False]


@pytest.mark.parametrize("later, expected", [
    ([], [False, None, None]),                                                       # lapsed at 13:00: not known
    ([(t(15), "rocuronium", "stop", 0.0)], [False, None, True, True]),               # until a stop is charted
    ([(t(15), "rocuronium", "start", 5.0)], [False, None, False, False]),            # or a dose
    ([(t(15), "vecuronium", "stop", 0.0)], [False, None, None, None]),               # another drug says nothing about it
])
def test_a_paralytic_without_a_charted_stop_is_not_known_after_twelve_hours(later, expected):
    """DEV-27."""
    out = running((t(1), "rocuronium", "start", 5.0), *later, (t(20), "propofol", "start", 10.0))
    assert out.select(no_paralytic(P)).to_series().to_list() == expected


def test_entry_gaps_show_how_many_running_doses_would_lapse():
    """Two propofol gaps, of 4 h and 14 h. The stop at 19:00 and the last entry have no gap."""
    doses = rules.doses(med_table((t(1), "propofol", "start", 10.), (t(5), "propofol", "start", 10.),
                                  (t(19), "propofol", "stop", 0.), (t(20), "propofol", "start", 5.)), P)
    gaps = rules.entry_gaps(doses, P).filter(pl.col("medication_group") == "sedatives").row(0, named=True)
    assert (gaps["n_gaps"], gaps["median_hours"], gaps["n_without_next"]) == (2, 9.0, 1)
    assert (gaps["share_over_6h"], gaps["share_over_12h"], gaps["share_over_24h"]) == (0.5, 0.5, 0.0)


def test_entry_gaps_include_doses_without_a_usable_unit():
    """A running dose that could not be converted also lapses, half a second after 6 hours too."""
    doses = rules.doses(med_table((t(1), "norepinephrine", "start", NOT_CONVERTED),
                                  (t(7).replace(microsecond=500_000), "norepinephrine", "stop", 0.)), P)
    gaps = rules.entry_gaps(doses, P).filter(pl.col("medication_group") == "nee_weights").row(0, named=True)
    assert (gaps["n_gaps"], gaps["share_over_6h"]) == (1, 1.0)


def test_nothing_is_added_after_the_last_charted_row():
    out = running((t(1), "propofol", "start", 10.), (t(3), "fentanyl", "start", 2.))
    assert out["recorded_dttm"].to_list() == [t(1), t(3)]
