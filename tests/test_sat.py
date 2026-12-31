"""SAT rules on small made-up patients. No site data is read."""
import sys
from datetime import date, datetime
from pathlib import Path

import polars as pl
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "code"))
from helper import reports, trial_contract, trials  # noqa: E402
from helper import sat as rules  # noqa: E402
from helper.params import load_params  # noqa: E402

P = load_params()
DRUGS = P("medications.sedatives") + P("medications.opioids") + P("medications.paralytics")
UNKNOWN = ["sedatives_unknown", "opioids_unknown", "paralytics_unknown"]   # a dose of the group lapsed
WHEN = pl.Datetime("us")


def t(text):
    """'1 22:00' is 22:00 on 1 January; the day under test is 2 January."""
    day, clock = text.split()
    return datetime(2020, 1, int(day), *map(int, clock.split(":")))


def wide_table(*rows):
    """Rows of (time, device, {drug: dose}); doses are what runs at that time. A lapsed group is {flag: True}."""
    return pl.DataFrame(
        [{"hospitalization_id": "H1", "recorded_dttm": t(when), "device_category": device,
          **{d: doses.get(d) for d in DRUGS}, **{u: doses.get(u, False) for u in UNKNOWN}}
         for when, device, doses in rows],
        schema={"hospitalization_id": pl.Utf8, "recorded_dttm": WHEN, "device_category": pl.Utf8,
                **{d: pl.Float64 for d in DRUGS}, **{u: pl.Boolean for u in UNKNOWN}})


def day_table(episode_end=None):
    return pl.DataFrame(
        {"hospitalization_id": ["H1"], "hosp_id_icu_day": ["H1_day_2"], "icu_day_date": [date(2020, 1, 2)], "is_vent_day": [True],
         "night_start": [t("1 22:00")], "night_end": [t("2 05:00")], "episode_end": [t(episode_end) if episode_end else None]},
        schema_overrides={"episode_end": WHEN})


def result(*rows, episode_end=None, p=P):
    """The finished day for one patient."""
    wide = wide_table(*rows)
    return rules.delivery(wide, rules.eligibility(wide, day_table(episode_end), p), p).row(0, named=True)


PROP, FENT, OFF = {"propofol": 20.0}, {"fentanyl": 50.0}, {"propofol": 0.0, "fentanyl": 0.0}
LAPSED = {"sedatives_unknown": True}   # the propofol dose lapsed: no newer entry, no charted stop
NIGHT = [("1 21:00", "imv", PROP), ("2 05:30", "imv", PROP)]


# -- eligibility ---------------------------------------------------------------
def test_eligible_after_five_hours_counted_from_the_window_start():
    out = result(*NIGHT)
    assert out["is_eligible"] and out["eligible_time"] == t("2 03:00")


@pytest.mark.parametrize("start, eligible", [("2 00:00", True), ("2 00:01", False)])
def test_exactly_five_hours_is_enough(start, eligible):
    assert result(("1 21:00", "imv", {}), (start, "imv", PROP), ("2 08:00", "imv", PROP))["is_eligible"] is eligible


@pytest.mark.parametrize("break_row", [
    ("2 01:00", "imv", OFF), ("2 01:00", "nippv", PROP), ("2 01:00", "imv", {**PROP, "rocuronium": 5.0})])
def test_a_break_restarts_the_clock(break_row):
    """Sedation off, off the ventilator, or a paralytic: 3 h before and under 4 h after is not enough."""
    assert not result(NIGHT[0], break_row, ("2 01:10", "imv", PROP), NIGHT[1])["is_eligible"]


def test_changing_from_a_sedative_to_an_opioid_is_not_a_break():
    assert result(NIGHT[0], ("2 01:00", "imv", {"propofol": 0.0, "fentanyl": 50.0}), ("2 05:30", "imv", FENT))["is_eligible"]


def test_nothing_is_assumed_after_the_last_charted_row():
    assert not result(("1 21:00", "imv", PROP), ("2 01:00", "imv", PROP))["is_eligible"]


def test_days_that_are_not_ventilator_days_are_never_eligible():
    days = day_table().with_columns(pl.lit(False).alias("is_vent_day"))
    out = rules.eligibility(wide_table(*NIGHT), days, P).row(0, named=True)
    assert (out["is_eligible"], out["eligibility_failure_reason"]) == (False, "not_vent_day")


def test_a_lapsed_dose_makes_the_night_indeterminate_not_eligible():
    out = result(NIGHT[0], ("2 01:00", "imv", LAPSED), NIGHT[1])
    assert (out["is_eligible"], out["is_indeterminate"], out["eligibility_failure_reason"]) == (False, True, "unknown")
    assert out["SAT_primary_delivery"] is None


def test_a_charted_stop_is_known_so_the_night_is_not_indeterminate():
    out = result(NIGHT[0], ("2 01:00", "imv", OFF), NIGHT[1])
    assert (out["is_indeterminate"], out["eligibility_failure_reason"]) == (False, "too_short")


def test_opioid_only_days_are_eligible_and_flagged():
    assert result(("1 21:00", "imv", FENT), ("2 05:30", "imv", FENT))["opioid_only"]
    assert not result(*NIGHT)["opioid_only"]


# -- delivery ------------------------------------------------------------------
def test_a_lapsed_dose_is_never_a_stop():
    out = result(*NIGHT, ("2 09:00", "imv", LAPSED), ("2 12:00", "imv", LAPSED))
    assert (out["SAT_primary_delivery"], out["SAT_primary_delivery_failure"]) == (0, "unknown")


def test_ketamine_must_stop_too():
    """Study team, 2026-12-23. Dexmedetomidine may keep running, so it is not a column of any rule."""
    with_ketamine = {"propofol": 20.0, "ketamine": 1.0}
    out = result(("1 21:00", "imv", with_ketamine), ("2 05:30", "imv", with_ketamine),
                 ("2 09:00", "imv", {"propofol": 0.0, "ketamine": 1.0}), ("2 12:00", "imv", {"propofol": 0.0, "ketamine": 1.0}))
    assert (out["SAT_primary_delivery"], out["SAT_modified_delivery"]) == (0, 0)
    assert "dexmedetomidine" not in DRUGS


@pytest.mark.parametrize("restart, delivered, why", [("2 09:30", 1, None), ("2 09:29", 0, "not_held")])
def test_thirty_minutes_off(restart, delivered, why):
    out = result(*NIGHT, ("2 09:00", "imv", OFF), (restart, "imv", PROP))
    assert (out["SAT_primary_delivery"], out["SAT_primary_delivery_failure"]) == (delivered, why)
    assert out["SAT_primary_delivery_time"] == (t("2 09:00") if delivered else None)


def test_never_stopped():
    out = result(*NIGHT, ("2 20:00", "imv", PROP))
    assert out["SAT_primary_delivery"] == 0 and out["SAT_primary_delivery_failure"] == "no_stop"


def test_second_stop_counts_when_the_first_was_too_short():
    out = result(*NIGHT, ("2 08:00", "imv", OFF), ("2 08:10", "imv", PROP), ("2 10:00", "imv", OFF), ("2 11:00", "imv", OFF))
    assert out["SAT_primary_delivery_time"] == t("2 10:00")


def test_extubated_before_thirty_minutes():
    out = result(*NIGHT, ("2 09:00", "imv", OFF), ("2 09:20", "nasal cannula", OFF), ("2 12:00", "nasal cannula", OFF), episode_end="2 09:20")
    assert out["SAT_primary_delivery"] == 0


def test_stop_after_the_first_ventilation_ended_does_not_count():
    rows = [*NIGHT, ("2 08:00", "nasal cannula", PROP), ("2 12:00", "imv", PROP), ("2 14:00", "imv", OFF), ("2 16:00", "imv", OFF)]
    assert result(*rows)["SAT_primary_delivery"] == 1
    assert result(*rows, episode_end="2 08:00")["SAT_primary_delivery"] == 0


def test_stop_after_the_last_ventilator_record_does_not_count():
    """Death, discharge or an end that is not charted: the device stays IMV in the wide table."""
    rows = [*NIGHT, ("2 14:00", "imv", OFF), ("2 16:00", "imv", OFF)]
    assert result(*rows, episode_end="2 16:00")["SAT_primary_delivery"] == 1
    assert result(*rows, episode_end="2 14:20")["SAT_primary_delivery"] == 0
    assert result(*rows, episode_end="2 13:00")["SAT_primary_delivery"] == 0


def test_stop_before_midnight_may_finish_after_midnight():
    assert result(*NIGHT, ("2 23:50", "imv", OFF), ("3 00:30", "imv", PROP))["SAT_primary_delivery"] == 1


def test_stop_on_the_next_calendar_day_belongs_to_that_day():
    assert result(*NIGHT, ("3 00:00", "imv", OFF), ("3 02:00", "imv", OFF))["SAT_primary_delivery_failure"] == "no_stop"


def test_stop_at_the_moment_of_eligibility_counts():
    out = result(("1 21:00", "imv", PROP), ("2 03:00", "imv", OFF), ("2 05:00", "imv", OFF))
    assert out["is_eligible"] and out["SAT_primary_delivery_time"] == t("2 03:00")


def test_no_delivery_flag_on_a_day_that_is_not_eligible():
    out = result(("1 21:00", "imv", {}), ("2 08:00", "imv", {}))
    assert out["SAT_primary_delivery"] is None and out["SAT_primary_delivery_failure"] is None


# -- modified definition ---------------------------------------------------------
def test_modified_ignores_a_running_opioid():
    both = {"propofol": 20.0, "fentanyl": 50.0}
    out = result(("1 21:00", "imv", both), ("2 09:00", "imv", {"propofol": 0.0, "fentanyl": 50.0}), ("2 10:00", "imv", both))
    assert (out["SAT_primary_delivery"], out["SAT_modified_delivery"]) == (0, 1)


def test_opioid_only_day_has_no_sedative_to_stop():
    out = result(("1 21:00", "imv", FENT), ("2 12:00", "imv", FENT))
    assert (out["SAT_primary_delivery"], out["SAT_modified_delivery"]) == (0, 0)


def test_modified_includes_every_primary_day():
    out = result(("1 21:00", "imv", FENT), ("2 09:00", "imv", OFF), ("2 12:00", "imv", OFF))
    assert (out["SAT_primary_delivery"], out["SAT_modified_delivery"]) == (1, 1)


# -- awakening -------------------------------------------------------------------
def wake(rass, *, episode_end="2 20:00", outcome="extubated", rows=()):
    """Sedation stops at 09:00; rass is a list of (time, score)."""
    wide = wide_table(*NIGHT, ("2 09:00", "imv", OFF), *(rows or [("2 20:00", "imv", OFF)]))
    days = day_table(episode_end).with_columns(
        pl.lit(1).alias("SAT_primary_delivery"), pl.lit(t("2 09:00"), WHEN).alias("SAT_primary_delivery_time"))
    scores = pl.DataFrame([("H1", t(a), "rass", float(b)) for a, b in rass], orient="row", schema={
        "hospitalization_id": pl.Utf8, "recorded_dttm": WHEN, "assessment_category": pl.Utf8, "numerical_value": pl.Float64})
    cohort = pl.DataFrame({"hospitalization_id": ["H1"], "imv_outcome": [outcome]})
    return rules.awakening(wide, days, scores, cohort, P).row(0, named=True)


def test_awake_within_four_hours():
    out = wake([("2 08:00", 0), ("2 09:00", 0), ("2 10:00", -2), ("2 13:00", 0)])
    assert (out["awakening_4h"], out["RASS0_event"], out["time_to_RASS0_h"]) == (1, 1, 4.0)


def test_awake_later_than_four_hours():
    out = wake([("2 13:30", 1)])
    assert (out["awakening_4h"], out["RASS0_event"], out["time_to_RASS0_h"]) == (0, 1, 4.5)


def test_follow_up_ends_at_extubation():
    out = wake([("2 15:00", 0)], episode_end="2 14:00")
    assert (out["RASS0_event"], out["time_to_RASS0_h"]) == (0, 5.0)


@pytest.mark.parametrize("outcome, event", [
    ("died on ventilator", 2), ("extubated", 0), ("tracheostomy", 0), ("discharged on ventilator", 0), ("end not charted", 0)])
def test_only_death_on_the_ventilator_is_a_competing_event(outcome, event):
    out = wake([("3 10:00", 0)], episode_end="3 09:00", outcome=outcome)
    assert (out["RASS0_event"], out["time_to_RASS0_h"]) == (event, 24.0)


def test_time_to_restart():
    out = wake([], rows=[("2 11:00", "imv", FENT), ("2 20:00", "imv", FENT)])
    assert (out["reinit_event"], out["time_to_reinit_h"]) == (1, 2.0)


# -- day labels --------------------------------------------------------------------
def charted(*entries):
    """Entries of (field, text, number) on the day under test."""
    return pl.DataFrame([("H1", t("2 10:00"), *e) for e in entries], orient="row", schema={
        "hospitalization_id": pl.Utf8, "recorded_dttm": WHEN, "assessment_category": pl.Utf8,
        "categorical_value": pl.Utf8, "numerical_value": pl.Float64})


@pytest.mark.parametrize("field, text, number, status, label, count", [
    ("sat_delivery_pass_fail", "Fail", 0.0, "positive", 1, 1),          # a charted fail means a trial happened
    ("sat_delivery_pass_fail", "Other", None, "invalid", None, 1),
    ("sat_delivery_performed", "Yes", 1.0, "positive", 1, 0),
    ("sat_delivery_performed", "1", None, "positive", 1, 0),            # the digit charted as text only
    ("sat_delivery_performed", "No - unstable", 0.0, "negative", 0, 0),
    ("sat_screen_pass_fail", "Pass", 1.0, "unknown", None, 0),          # screening never counts
    ("sat_delivery_pass_fail", None, None, "unknown", None, 0),
])
def test_flowsheet_reference(field, text, number, status, label, count):
    out = trial_contract.reference_days(charted((field, text, number)), day_table(), "sat").row(0, named=True)
    assert (out["sat_reference_status"], out["sat_ground_truth"], out["sat_delivery_pass_fail_count"]) == (status, label, count)
    assert out[f"{field}_raw"] == text


def test_a_yes_and_a_no_on_the_same_day_is_a_conflict():
    entries = charted(("sat_delivery_performed", "No", 0.0), ("sat_delivery_pass_fail", "Pass", 1.0))
    out = trial_contract.reference_days(entries, day_table(), "sat").row(0, named=True)
    assert (out["sat_reference_status"], out["sat_ground_truth"]) == ("conflict", None)


def test_a_hospital_year_is_covered_from_ten_percent_of_its_ventilated_hospitalizations():
    def covered(readable):
        days = pl.DataFrame({
            "hospitalization_id": [f"H{i}" for i in range(10)], "hospital_id": ["A"] * 10, "is_vent_day": [True] * 10,
            "icu_day_date": [date(2020, 1, 2)] * 10, "sat_ground_truth": [0] * readable + [None] * (10 - readable)},
            schema_overrides={"sat_ground_truth": pl.Int8})
        return trial_contract.with_coverage(days, "sat", P("assessments.coverage_threshold"))["sat_covered"].all()

    assert covered(1) and not covered(0)


def test_death_outranks_extubation_on_the_same_day():
    def outcome(**changes):
        row = {"hospitalization_id": "H1", "death_dttm": None, "discharge_dttm": t("2 20:00"), "discharge_category": "Home",
               "extubation_time": t("2 10:00"), **changes}
        cohort = pl.DataFrame([row], schema_overrides={"death_dttm": WHEN, "extubation_time": WHEN})
        return trials.day_outcome(day_table(), cohort, P)["outcome"].item()

    assert outcome() == 2
    assert outcome(death_dttm=t("2 18:00")) == 3
    assert outcome(discharge_category="Expired") == 3
    assert outcome(extubation_time=None) == 0


def test_prior_day_is_the_calendar_day_before():
    wide = wide_table(("1 08:00", "imv", PROP), ("1 09:00", "imv", OFF), ("2 08:00", "imv", FENT)).with_columns(
        pl.Series("icu_day", [1, 1, 2], pl.Int32), pl.Series("peep_set", [5.0, 7.0, 12.0]),
        *(pl.lit(None, pl.Float64).alias(c) for c in ("fio2_set", "nee", "rass", "gcs_total", "max_paralytics")),
        expiry_row=pl.lit(False), nee_unconverted=pl.lit(False))
    out = trials.prior_day(wide, P).filter(pl.col("icu_day") == 2).row(0, named=True)
    assert (out["peep_prior"], out["propofol_prior"], out["fentanyl_prior"], out["bzd_prior"]) == (6.0, True, False, False)


def test_agreement_table():
    """Days without a readable record (null) or in a hospital-year that is not covered are left out."""
    days = pl.DataFrame({"is_eligible": [True] * 7 + [False], "flag": [1, 1, 0, 0, 1, 1, 1, None],
                         "x_ground_truth": [1, 0, 1, 0, 1, None, 1, 1], "x_covered": [True] * 6 + [False, True]})
    out = reports.agreement(days, ["flag"], "x").row(0, named=True)
    assert (out["TP"], out["FP"], out["FN"], out["TN"]) == (2, 1, 1, 1)
    assert out["Cohen_Kappa"] == pytest.approx(1 / 6, abs=1e-4)
