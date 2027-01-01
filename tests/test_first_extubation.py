"""Analysis 3 on small made-up patients: how the first ventilation ended, and what followed. No site data is read."""
from datetime import datetime, timedelta

import polars as pl
import pytest

from helper import first_extubation as rules
from helper.params import load_params

P = load_params()
START = datetime(2020, 1, 1, 8)
WHEN = pl.Datetime("us")
EVERY, WEEK, HOSPICE_NEVER, TRANSFERS_CENSORED = rules.checks(P).values()


def at(days=0.0, hours=0.0):
    return START + timedelta(days=days, hours=hours)


def patient(outcome="extubated", end=5.0, death=None, left=40.0, category="Home", hosp="H1"):
    """Times in days from the intubation. `death` is the recorded death."""
    return {"hospitalization_id": hosp, "intubation_time": START, "imv_outcome": outcome, "imv_outcome_time": at(end),
            "death_dttm": None if death is None else at(death), "discharge_dttm": at(left), "discharge_category": category}


def cohort(*patients):
    return pl.DataFrame(list(patients), schema_overrides={"death_dttm": WHEN, "discharge_category": pl.String})


def ended(p=P, **facts):
    row = rules.endings(cohort(patient(**facts)), p).row(0, named=True)
    return row["ending"], row["event"], row["time"]


# -- the main rule (D-73) ------------------------------------------------------------
@pytest.mark.parametrize("facts, ending, event, time", [
    ({}, "extubated", "extubated", 5.0),
    ({"death": 6.9, "left": 6.9, "category": "Expired"}, "extubation, then death", "competing", 5.0),
    ({"death": 7.0, "left": 7.0, "category": "Expired"}, "extubation, then death", "competing", 5.0),   # exactly 48 hours
    ({"death": 6.0}, "extubated", "extubated", 5.0),            # a death recorded long before a live discharge cannot be right (D-49)
    ({"death": 7.01, "left": 7.01, "category": "Expired"}, "extubated", "extubated", 5.0),
    ({"left": 6.2, "category": "Hospice"}, "extubation, then hospice", "competing", 5.0),   # the example of the decision: 29 hours
    ({"left": 7.0, "category": "hospice"}, "extubation, then hospice", "competing", 5.0),
    ({"left": 7.5, "category": "Hospice"}, "extubated", "extubated", 5.0),
    ({"left": 6.0, "category": "Home"}, "extubated", "extubated", 5.0),                # sent home, no death record: alive
    ({"left": 6.0, "category": "Home", "death": 6.5}, "extubation, then death", "competing", 5.0),   # a death after the discharge
    ({"outcome": "died on ventilator", "end": 9.2, "death": 9.2, "left": 9.2, "category": "Expired"}, "died on ventilator", "competing", 9.2),
    ({"outcome": "tracheostomy", "end": 12.0}, "tracheostomy", "competing", 12.0),
    ({"outcome": "discharged on ventilator", "end": 15.0, "left": 15.0, "category": "Hospice"}, "hospice on ventilator", "competing", 15.0),
    ({"outcome": "discharged on ventilator", "end": 15.0, "left": 15.0, "category": "Long Term Care Hospital (LTACH)"},
     "tracheostomy not charted", "competing", 15.0),
    ({"outcome": "discharged on ventilator", "end": 15.0, "left": 15.0, "category": "Skilled Nursing Facility (SNF)"},
     "tracheostomy not charted", "competing", 15.0),
    ({"outcome": "discharged on ventilator", "end": 15.0, "left": 15.0, "category": "Home"}, "tracheostomy not charted", "competing", 15.0),
    ({"outcome": "discharged on ventilator", "end": 15.0, "left": 15.0, "category": "Acute Care Hospital"},
     "transferred on ventilator", "competing", 15.0),
    ({"outcome": "end not charted", "end": 10.0, "left": 14.0, "category": "Hospice"}, "end not charted", "censored", 10.0),   # D-45
])
def test_how_the_first_ventilation_ended(facts, ending, event, time):
    assert ended(**facts) == (ending, event, pytest.approx(time))


@pytest.mark.parametrize("facts", [
    {"end": 28.5},                                                                    # extubated after day 28
    {"end": 28.5, "death": 29.0, "left": 29.0, "category": "Expired"},
    {"outcome": "died on ventilator", "end": 30.0, "death": 30.0, "left": 30.0, "category": "Expired"},
    {"outcome": "tracheostomy", "end": 29.0},
])
def test_what_happens_after_day_28_ends_the_follow_up_at_day_28(facts):
    assert ended(**facts) == ("on ventilator at day 28", "censored", 28.0)


def test_an_extubation_on_day_27_looks_beyond_day_28():
    assert ended(end=27.5, death=29.0, left=29.0, category="Expired") == ("extubation, then death", "competing", pytest.approx(27.5))


@pytest.mark.parametrize("category", [None, "Still Admitted", "a local name"])
def test_without_a_discharge_category_that_closes_the_stay_only_an_extubation_is_known(category):
    assert ended(category=category) == ("extubated", "extubated", pytest.approx(5.0))
    assert ended(outcome="discharged on ventilator", end=15.0, left=15.0, category=category) == (None, None, None)
    assert ended(end=28.5, category=category) == (None, None, None)


# -- the checks: each changes one thing (D-74) ------------------------------------------
DIES_AT_20H = {"death": 5.0 + 20 / 24, "left": 5.0 + 20 / 24, "category": "Expired"}
DIES_ON_DAY_4 = {"death": 9.0, "left": 9.0, "category": "Expired"}
HOSPICE_AT_29H = {"left": 5.0 + 29 / 24, "category": "Hospice"}
HOSPICE_WITH_TUBE = {"outcome": "discharged on ventilator", "end": 15.0, "left": 15.0, "category": "Hospice"}
TRANSFER = {"outcome": "discharged on ventilator", "end": 15.0, "left": 15.0, "category": "Acute Care Hospital"}


@pytest.mark.parametrize("facts, main, every, week, hospice_never, transfers_censored", [
    (DIES_AT_20H, "competing", "extubated", "competing", "competing", "competing"),
    (DIES_ON_DAY_4, "extubated", "extubated", "competing", "extubated", "extubated"),
    (HOSPICE_AT_29H, "competing", "extubated", "competing", "extubated", "competing"),
    (HOSPICE_WITH_TUBE, "competing", "competing", "competing", "censored", "competing"),
    (TRANSFER, "competing", "competing", "competing", "competing", "censored"),
    ({"outcome": "tracheostomy", "end": 12.0}, "competing", "competing", "competing", "competing", "competing"),
])
def test_each_check_changes_one_thing(facts, main, every, week, hospice_never, transfers_censored):
    events = [ended(p, **facts)[1] for p in (P, EVERY, WEEK, HOSPICE_NEVER, TRANSFERS_CENSORED)]
    assert events == [main, every, week, hospice_never, transfers_censored]


def test_a_check_keeps_the_time_of_the_main_rule():
    assert ended(HOSPICE_NEVER, **HOSPICE_WITH_TUBE) == ("hospice on ventilator", "censored", pytest.approx(15.0))
    assert ended(TRANSFERS_CENSORED, **TRANSFER) == ("transferred on ventilator", "censored", pytest.approx(15.0))


def test_the_names_of_the_checks():
    assert list(rules.checks(P)) == ["every_extubation", "7d", "hospice_never", "transfers_censored"]   # R reads columns by these names


def test_the_columns_of_file_2():
    out = rules.file2_columns(cohort(patient(**HOSPICE_AT_29H)), P).row(0, named=True)
    assert (out["A3_ending"], out["A3_event"], out["A3_time"], out["A3_extubation_cancelled"]) == (
        "extubation, then hospice", "competing", pytest.approx(5.0), True)
    assert (out["A3_event_every_extubation"], out["A3_extubation_cancelled_every_extubation"]) == ("extubated", False)
    assert (out["A3_event_7d"], out["A3_event_hospice_never"], out["A3_event_transfers_censored"]) == ("competing", "extubated", "competing")
    assert set(out) == {"hospitalization_id", "A3_ending", *(f"A3_{stem}{name}" for stem in ("event", "time", "extubation_cancelled")
                                                               for name in ("", "_every_extubation", "_7d", "_hospice_never", "_transfers_censored"))}


def test_an_extubation_after_day_28_can_still_be_cancelled_for_its_day():
    """The daily model counts ventilator days, so it can reach this extubation."""
    late = rules.endings(cohort(patient(end=28.5, death=29.0, left=29.0, category="Expired")), P).row(0, named=True)
    assert late["extubation_cancelled"] and late["event"] == "censored"


# -- counts (D-75) ------------------------------------------------------------------------
def sbt_day(hosp="H1", day=2, trial_at=None, night_end=None, already_low=False, flowsheet_at=None, by_blow_by=False):
    return {"hospitalization_id": hosp, "hosp_id_icu_day": f"{hosp}_{day}", "is_vent_day": True,
            "SBT_delivery_2min_primary": None if trial_at is None else 1, "SBT_delivery_2min_primary_time": trial_at,
            "night_end": night_end, "already_low_support": already_low, "rule_trial_only_by_blow_by": by_blow_by,
            "sbt_ground_truth": int(flowsheet_at is not None), "sbt_first_delivery_time": flowsheet_at}


def days(*rows):
    return pl.DataFrame(list(rows), schema_overrides={
        "SBT_delivery_2min_primary": pl.Int8, "SBT_delivery_2min_primary_time": WHEN, "night_end": WHEN, "sbt_first_delivery_time": WHEN})


def test_the_endings_are_counted_by_rule_and_by_sbt():
    people = cohort(patient(hosp="H1"), patient(hosp="H2", **DIES_ON_DAY_4), patient(hosp="H3", **HOSPICE_AT_29H),
                    patient(hosp="H4", outcome="discharged on ventilator", end=15.0, left=15.0, category=None))
    counts = rules.ending_counts(people, days(sbt_day("H1", trial_at=at(4)), sbt_day("H2"), sbt_day("H3", trial_at=at(4)), sbt_day("H4")), P)
    found = {(r["rule"], r["ending"]): (r["n_hospitalizations"], r["n_with_sbt"], r["n_without_sbt"]) for r in counts.iter_rows(named=True)}
    assert found == {("main", "extubated"): (2, 1, 1), ("main", "extubation, then hospice"): (1, 1, 0), ("main", "not known"): (1, 0, 1),
                     ("7d", "extubated"): (1, 1, 0), ("7d", "extubation, then death"): (1, 0, 1),
                     ("7d", "extubation, then hospice"): (1, 1, 0), ("7d", "not known"): (1, 0, 1)}


def test_patients_sent_home_without_a_death_record_are_counted():
    people = cohort(patient(hosp="H1", left=8.0), patient(hosp="H2", left=20.0), patient(hosp="H3", left=8.0, death=30.0),
                    patient(hosp="H4", **DIES_AT_20H))
    counts = dict(rules.discharged_alive(people, P).iter_rows())
    assert counts == {"home_without_death_record": 1, "deaths_after_discharge": 1}


@pytest.mark.parametrize("day, group", [
    (sbt_day(trial_at=at(4.5)), "sbt"),
    (sbt_day(trial_at=at(4.0)), "sbt"),                                    # exactly 24 hours before
    (sbt_day(trial_at=at(3.9)), "neither"),
    (sbt_day(night_end=at(4.8), already_low=True), "trial settings"),
    (sbt_day(night_end=at(3.8), already_low=True), "neither"),
    (sbt_day(trial_at=at(4.5), night_end=at(4.8), already_low=True), "sbt"),
    (sbt_day(trial_at=at(5.1)), "neither"),                               # after the extubation
])
def test_the_group_of_an_extubation(day, group):
    assert rules.before_extubation(cohort(patient()), days(day), P).row(0, named=True) == {"hospitalization_id": "H1", "group": group}


def test_the_reintubation_table_adds_up():
    people = cohort(
        patient(hosp="H1"),                                                # back on the ventilator after 30 hours
        patient(hosp="H2"),                                                # back after 5 days
        patient(hosp="H3", **DIES_AT_20H),                                 # died without a reintubation
        patient(hosp="H4", **DIES_AT_20H),                                 # reintubated after 10 hours, then died
        patient(hosp="H5", left=6.0),                                      # sent home the next day
        patient(hosp="H6", outcome="tracheostomy", end=12.0))              # no extubation
    episodes = pl.DataFrame({"hospitalization_id": ["H1", "H1", "H2", "H2", "H4", "H4"],
                             "episode_start": [START, at(5, 30), START, at(10), START, at(5, 10)]})
    groups = rules.before_extubation(people, days(*(sbt_day(h, trial_at=at(4.5)) for h in ("H1", "H3")),
                                                    *(sbt_day(h) for h in ("H2", "H4", "H5", "H6"))), P)
    table = {row["group"]: row for row in rules.reintubation_table(people, groups, episodes, P).iter_rows(named=True)}
    assert list(table) == ["sbt", "trial settings", "neither"]
    assert table["sbt"] == {"group": "sbt", "n_extubations": 2, "n_reintubated_48h": 1, "n_died_or_hospice_48h": 1, "n_neither_48h": 0,
                            "n_reintubated_7d": 1, "n_discharged_48h": 0, "n_discharged_7d": 0}
    assert table["neither"] == {"group": "neither", "n_extubations": 3, "n_reintubated_48h": 1, "n_died_or_hospice_48h": 0, "n_neither_48h": 2,
                                "n_reintubated_7d": 2, "n_discharged_48h": 1, "n_discharged_7d": 1}
    assert table["trial settings"]["n_extubations"] == 0
    for row in table.values():
        assert row["n_reintubated_48h"] + row["n_died_or_hospice_48h"] + row["n_neither_48h"] == row["n_extubations"]


def test_trials_followed_by_death_or_by_an_extubation_that_does_not_count():
    people = cohort(patient(hosp="H1", **DIES_AT_20H), patient(hosp="H2"), patient(hosp="H3", **HOSPICE_AT_29H))
    rows = days(sbt_day("H1", trial_at=at(4.9), flowsheet_at=at(2.0), by_blow_by=True),   # the flowsheet trial is 3 days before
                sbt_day("H2", trial_at=at(4.9), flowsheet_at=at(4.9)),
                sbt_day("H3", trial_at=at(3.5), flowsheet_at=at(4.9)),                     # hospice 2.7 days after the algorithm's trial
                sbt_day("H3", day=3))
    found = {row["trial"]: tuple(row.values())[1:] for row in rules.trials_followed(people, rows, P).iter_rows(named=True)}
    assert found == {"algorithm": (3, 1, 2), "algorithm, found only by Blow by": (1, 1, 1), "flowsheet": (3, 1, 1)}
