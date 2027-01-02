"""SAT rules on small made-up patients. No site data is read."""
from datetime import date, datetime, timedelta

import polars as pl
import pytest

from helper import reports, trials
from helper import sat as rules
from helper.params import load_params

P = load_params()
DRUGS = P("medications.sedatives") + P("medications.opioids") + P("medications.paralytics")
WHEN = pl.Datetime("us")


def t(text):
    """'1 22:00' is 22:00 on 1 January; the day under test is 2 January."""
    day, clock = text.split()
    return datetime(2020, 1, int(day), *map(int, clock.split(":")))


def wide_table(*rows):
    """Rows of (time, device, {drug: dose}); doses are what runs at that time. A drug left out has lapsed or never ran."""
    return pl.DataFrame(
        [{"hospitalization_id": "H1", "recorded_dttm": t(when), "device_category": device,
          **{d: doses.get(d) for d in DRUGS}}
         for when, device, doses in rows],
        schema={"hospitalization_id": pl.Utf8, "recorded_dttm": WHEN, "device_category": pl.Utf8,
                **{d: pl.Float64 for d in DRUGS}})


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
LAPSED = {}   # the propofol entries ended: from this row on it is taken as stopped
NIGHT = [("1 21:00", "imv", PROP), ("2 05:30", "imv", PROP)]


# -- eligibility ---------------------------------------------------------------
def test_eligible_after_six_hours_counted_from_the_window_start():
    out = result(*NIGHT)
    assert out["is_eligible"] and out["eligible_time"] == t("2 04:00")


@pytest.mark.parametrize("start, eligible", [("1 23:00", True), ("1 23:01", False)])
def test_exactly_six_hours_is_enough(start, eligible):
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
    assert (out["is_eligible"], out["eligibility_failure_reason"], out["no_6h_window"]) == (False, "not_vent_day", None)


def test_a_lapsed_dose_no_longer_counts_as_running():
    """The propofol entries end at 01:00 and resume at 05:30: under 6 hours of sedation in the night."""
    out = result(NIGHT[0], ("2 01:00", "imv", LAPSED), NIGHT[1])
    assert (out["is_eligible"], out["eligibility_failure_reason"]) == (False, "too_short")
    assert out["SAT_primary_delivery"] is None


ROCURONIUM = {"rocuronium": 5.0}


@pytest.mark.parametrize("rows, reason, unknown", [
    ([("1 20:00", ROCURONIUM), ("1 22:00", LAPSED)], "unknown", True),      # the entries ended: still running?
    ([("1 20:00", ROCURONIUM), ("1 23:30", LAPSED)], "paralytic", False),   # it ran for too much of the night
    ([("1 20:00", ROCURONIUM), ("1 22:00", {"rocuronium": 0.0})], None, False),   # a charted stop
    ([("1 20:00", ROCURONIUM), ("1 21:00", LAPSED), ("1 22:00", {"rocuronium": 0.0})], None, False),   # the stop was charted late
    ([("1 20:00", ROCURONIUM), ("1 21:00", LAPSED), ("1 22:00", {"rocuronium": 0.0, "vecuronium": 1.0})], "paralytic", False),
    ([("1 20:00", LAPSED)], None, False),                                   # never on a paralytic
])
def test_a_paralytic_whose_entries_ended_makes_the_day_unknown(rows, reason, unknown):
    """DEV-27. Without a charted stop nobody can say that the patient was no longer paralysed."""
    out = result(*((when, "imv", {**PROP, **paralytic}) for when, paralytic in rows), ("2 05:30", "imv", {**PROP, **rows[-1][1]}))
    assert (out["is_eligible"], out["is_indeterminate"], out["eligibility_failure_reason"]) == (reason is None, unknown, reason)
    assert out["eligible_time"] == (t("2 04:00") if reason is None else None) and "possible_time" not in out


def test_an_unknown_paralytic_does_not_hide_what_is_known():
    """Without a sedative or an opioid the day is not eligible, whatever the paralytic did."""
    out = result(("1 20:00", "imv", ROCURONIUM), ("1 21:00", "imv", LAPSED), ("2 05:30", "imv", LAPSED))
    assert (out["is_indeterminate"], out["eligibility_failure_reason"]) == (False, "no_sedation")


def test_opioid_only_days_are_eligible_and_flagged():
    assert result(("1 21:00", "imv", FENT), ("2 05:30", "imv", FENT))["opioid_only"]
    assert not result(*NIGHT)["opioid_only"]


# -- delivery ------------------------------------------------------------------
def test_a_lapse_is_never_a_stop():
    """Nobody charted when the infusion ended, so three hours without it are still not an SAT."""
    out = result(*NIGHT, ("2 09:00", "imv", LAPSED), ("2 12:00", "imv", LAPSED))
    assert (out["SAT_primary_delivery"], out["SAT_primary_delivery_failure"]) == (0, "lapsed")


@pytest.mark.parametrize("end, delivered, why", [("2 11:29", 0, "not_held"), ("2 11:30", 1, None)])
def test_a_stop_charted_after_the_lapse_counts_from_that_stop(end, delivered, why):
    """The entries ended at 09:00, and the stop was charted at 11:00. The 30 minutes start at the stop."""
    out = result(*NIGHT, ("2 09:00", "imv", LAPSED), ("2 11:00", "imv", {"propofol": 0.0}), (end, "imv", PROP))
    assert (out["SAT_primary_delivery"], out["SAT_primary_delivery_failure"]) == (delivered, why)
    assert out["SAT_primary_delivery_time"] == (t("2 11:00") if delivered else None)


@pytest.mark.parametrize("lapse, delivered", [("1 21:59", 0), ("1 22:00", 0), ("1 22:01", 1)])
def test_a_late_stop_counts_only_for_a_drug_that_still_ran_in_that_night(lapse, delivered):
    """Fentanyl runs on. A 0 charted at 09:00 for propofol that lapsed before the night only tidies up the chart."""
    out = result(("1 20:00", "imv", {**PROP, **FENT}), (lapse, "imv", FENT), ("2 09:00", "imv", {**FENT, "propofol": 0.0}),
                 ("2 12:00", "imv", {**FENT, "propofol": 0.0}))
    assert (out["opioid_only"], out["SAT_modified_delivery"]) == (not delivered, delivered)


def test_a_stop_of_an_earlier_drug_does_not_explain_a_lapse():
    """Propofol lapsed the evening before, fentanyl lapses at 08:00. The 0 of propofol at 09:00 is no stop of fentanyl."""
    out = result(("1 20:00", "imv", {**PROP, **FENT}), ("1 21:00", "imv", FENT), ("2 08:00", "imv", LAPSED),
                 ("2 09:00", "imv", {"propofol": 0.0}), ("2 12:00", "imv", {"propofol": 0.0}))
    assert (out["SAT_primary_delivery"], out["SAT_primary_delivery_failure"]) == (0, "lapsed")


@pytest.mark.parametrize("before", [[], [("2 08:00", "imv", LAPSED)]])
def test_a_stop_on_the_last_charted_row_is_a_stop_that_was_not_held(before):
    out = result(*NIGHT, *before, ("2 09:00", "imv", OFF))
    assert (out["SAT_primary_delivery"], out["SAT_primary_delivery_failure"]) == (0, "not_held")


@pytest.mark.parametrize("start, eligible_flags", [("2 04:59", (True, False)), ("2 05:00", (False, True))])
def test_a_drug_started_when_the_night_ends_did_not_run_in_it(start, eligible_flags):
    out = result(("1 21:00", "imv", FENT), (start, "imv", {**PROP, "rocuronium": 5.0}), ("2 06:00", "imv", PROP))
    assert out["is_eligible"] and (out["has_paralytics"], out["opioid_only"]) == eligible_flags


def test_a_first_entry_of_zero_is_not_a_stop():
    """Fentanyl was never running, so its 0 at 10:00 says nothing about the propofol that lapsed at 09:00."""
    out = result(*NIGHT, ("2 09:00", "imv", LAPSED), ("2 10:00", "imv", {"fentanyl": 0.0}), ("2 12:00", "imv", {"fentanyl": 0.0}))
    assert (out["SAT_primary_delivery"], out["SAT_primary_delivery_failure"]) == (0, "lapsed")


def test_a_drug_that_lapses_beside_a_running_one_is_no_interruption():
    """Propofol lapses at 09:00 and fentanyl runs on: the sedatives lapsed, the sedation as a whole never ended."""
    out = result(("1 21:00", "imv", {**PROP, **FENT}), ("2 09:00", "imv", FENT), ("2 12:00", "imv", FENT))
    assert (out["SAT_primary_delivery_failure"], out["SAT_modified_delivery_failure"]) == ("no_stop", "lapsed")


def test_an_opioid_only_day_gives_both_definitions_the_same_reason():
    """There is no sedative to stop, so the modified definition can be met only through the primary one."""
    out = result(("1 21:00", "imv", FENT), ("2 09:00", "imv", LAPSED), ("2 12:00", "imv", LAPSED))
    assert (out["SAT_primary_delivery_failure"], out["SAT_modified_delivery_failure"]) == ("lapsed", "lapsed")


def test_opioid_only_describes_the_night_and_a_sedative_stopped_later_still_counts():
    """D-26. Propofol starts at 06:00 and stops at 07:00 while fentanyl runs on: a modified SAT."""
    both = {**PROP, **FENT}
    out = result(("1 21:00", "imv", FENT), ("2 05:30", "imv", FENT), ("2 06:00", "imv", both),
                 ("2 07:00", "imv", {"propofol": 0.0, **FENT}), ("2 12:00", "imv", {"propofol": 0.0, **FENT}))
    assert out["opioid_only"] and (out["SAT_primary_delivery"], out["SAT_modified_delivery"]) == (0, 1)


def test_a_charted_stop_counts_although_another_drug_lapsed_earlier():
    """Fentanyl lapses at 08:00 while propofol runs on. The propofol stop at 09:00 is charted."""
    both = {"propofol": 20.0, "fentanyl": 50.0}
    out = result(("1 21:00", "imv", both), ("2 05:30", "imv", both), ("2 08:00", "imv", PROP),
                 ("2 09:00", "imv", {"propofol": 0.0}), ("2 12:00", "imv", {"propofol": 0.0}))
    assert (out["SAT_primary_delivery"], out["SAT_primary_delivery_time"]) == (1, t("2 09:00"))


def propofol_stops_while(other_drug):
    both, other_only = {"propofol": 20.0, other_drug: 1.0}, {"propofol": 0.0, other_drug: 1.0}
    return [("1 21:00", "imv", both), ("2 05:30", "imv", both), ("2 09:00", "imv", other_only), ("2 12:00", "imv", other_only)]


@pytest.mark.parametrize("still_running", ["ketamine", "midazolam", "lorazepam"])
def test_every_other_sedative_must_stop(still_running):
    """DEV-17: ketamine is a sedative like the others."""
    out = result(*propofol_stops_while(still_running))
    assert (out["SAT_primary_delivery"], out["SAT_modified_delivery"]) == (0, 0)


def test_dexmedetomidine_may_keep_running_during_an_sat():
    """D-78, team meeting of 2026-12-23: a patient on it can be woken."""
    out = result(*propofol_stops_while("dexmedetomidine"))
    assert (out["is_eligible"], out["SAT_primary_delivery"], out["SAT_modified_delivery"]) == (True, 1, 1)


DEX, DEX_OFF = {"dexmedetomidine": 0.7}, {"dexmedetomidine": 0.0}


def test_dexmedetomidine_alone_does_not_make_a_day_eligible():
    """D-78: nothing that an SAT would stop is running."""
    out = result(("1 21:00", "imv", DEX), ("2 09:00", "imv", DEX_OFF), ("2 12:00", "imv", DEX_OFF))
    assert (out["is_eligible"], out["SAT_primary_delivery"], out["SAT_modified_delivery"]) == (False, None, None)


# -- sensitivity definitions -------------------------------------------------------
def other_definitions(*rows, extubated=None, episode_end=None, carried_6h=None):
    """carried_6h: the rows of the table in which a dose is carried for 6 hours. Left out, it is the same table."""
    wide = wide_table(*rows)
    days = day_table(episode_end or extubated).with_columns(pl.lit(t(extubated) if extubated else None, WHEN).alias("extubation_time"))
    wide_6h = wide_table(*carried_6h) if carried_6h else wide
    return rules.sensitivities(wide, rules.delivery(wide, rules.eligibility(wide, days, P), P), days, P, wide_6h).row(0, named=True)


def test_a_dose_carried_for_six_hours_only():
    """D-83: propofol is charted at 21:00 and next at 05:30. Carried for 6 hours it lapses at 03:00, after 5 hours of the night."""
    out = other_definitions(*NIGHT, carried_6h=[NIGHT[0], ("2 03:00", "imv", LAPSED), ("2 05:30", "imv", PROP)])
    assert (out["SAT_eligible_carry_6h"], out["SAT_elig_unknown_carry_6h"], out["SAT_delivered_primary_carry_6h"]) == (False, False, None)
    same = other_definitions(*NIGHT)
    assert (same["SAT_eligible_carry_6h"], same["SAT_delivered_primary_carry_6h"]) == (True, 0)


def test_dexmedetomidine_must_stop_in_the_sensitivity():
    """There it is a sedative like the others: it must stop, and alone it makes a day eligible."""
    out = other_definitions(*propofol_stops_while("dexmedetomidine"))
    assert (out["SAT_eligible_dex_off"], out["SAT_delivered_dex_off"]) == (True, 0)
    out = other_definitions(*propofol_stops_while("ketamine"))
    assert (out["SAT_eligible_dex_off"], out["SAT_delivered_dex_off"]) == (True, 0)
    out = other_definitions(("1 21:00", "imv", DEX), ("2 09:00", "imv", DEX_OFF), ("2 12:00", "imv", DEX_OFF))
    assert (out["SAT_eligible_dex_off"], out["SAT_delivered_dex_off"]) == (True, 1)


def test_each_sensitivity_has_its_own_unknown_days():
    """Rocuronium lapses at 21:30. Propofol runs from 23:30: 5.5 hours of the night, so the day is unknown with
    5 hours and not eligible with 6. Dexmedetomidine ran before: where it counts as a sedative, the 6 hours are there."""
    out = other_definitions(("1 20:00", "imv", {**DEX, **ROCURONIUM}), ("1 21:30", "imv", DEX), ("1 23:30", "imv", PROP), ("2 05:30", "imv", PROP))
    assert (out["SAT_elig_unknown_5h"], out["SAT_elig_unknown_dex_off"], out["SAT_elig_unknown_paralytic_24h"]) == (True, True, False)


def test_five_hours_instead_of_six():
    out = other_definitions(("1 23:30", "imv", PROP), ("2 05:30", "imv", PROP), ("2 09:00", "imv", OFF), ("2 12:00", "imv", OFF))
    assert (out["SAT_eligible_5h"], out["SAT_delivered_primary_5h"]) == (True, 1)


@pytest.mark.parametrize("breaks, eligible, reached", [
    ([("2 01:00", "2 01:10")], True, "2 04:10"),                       # 10 minutes off: 6 h 50 min of the night
    ([("2 00:00", "2 01:00")], True, "2 05:00"),                       # one hour off: exactly 6 hours
    ([("2 00:00", "2 00:40"), ("2 03:00", "2 03:21")], False, None),   # 61 minutes off, in two pieces
])
def test_the_hours_of_the_night_can_be_added_up(breaks, eligible, reached):
    """D-82: a break no longer restarts the clock. With the hours in a row (D-81) none of these days is eligible."""
    rows = [NIGHT[0], *(row for off, on in breaks for row in ((off, "imv", OFF), (on, "imv", PROP))), NIGHT[1]]
    assert not result(*rows)["is_eligible"]
    out = result(*rows, p=P.replace(sat__eligibility_in_a_row=False))
    assert (out["is_eligible"], out["eligible_time"]) == (eligible, t(reached) if reached else None)


def test_the_sensitivity_with_the_hours_added_up():
    out = other_definitions(NIGHT[0], ("2 01:00", "imv", OFF), ("2 01:10", "imv", PROP), NIGHT[1], ("2 09:00", "imv", OFF), ("2 12:00", "imv", OFF))
    assert (out["SAT_eligible_added_up"], out["SAT_elig_unknown_added_up"], out["SAT_delivered_primary_added_up"]) == (True, False, 1)
    assert (out["SAT_eligible_5h"], out["SAT_delivered_primary_5h"]) == (False, None)   # 5 hours in a row are not there either


def test_days_that_switch_between_the_two_rules_are_counted():
    """D-82: ventilator days by both rules, with the reason of the main rule."""
    days = pl.DataFrame({"is_vent_day": [True, True, True, True, False], "is_eligible": [True, False, False, False, None],
                         "SAT_eligible_added_up": [True, True, True, False, None],
                         "eligibility_failure_reason": [None, "too_short", "too_short", "no_sedation", "not_vent_day"]})
    out = reports.eligibility_switches(days, "SAT", "here")
    found = {(r["eligible_in_a_row"], r["eligible_added_up"], r["reason_in_a_row"]): r["n_days"] for r in out.iter_rows(named=True)}
    assert found == {(True, True, "eligible"): 1, (False, True, "too_short"): 2, (False, False, "no_sedation"): 1}
    assert (out["site"].unique().to_list(), out["trial"].unique().to_list()) == (["here"], ["SAT"])


@pytest.mark.parametrize("lapse, eligible, unknown", [
    ("1 10:00", True, False),    # last entry at 22:00 the evening before: off from 22:00 on, for all 7 hours of the night
    ("1 11:00", True, False),    # off from 23:00 on: exactly 6 hours
    ("1 11:01", False, True),    # one minute less
])
def test_a_paralytic_counts_as_off_24_hours_after_its_last_entry_in_the_sensitivity(lapse, eligible, unknown):
    """It lapses 12 hours after the last entry, so 12 more hours follow. Nothing is charted when the 24 hours end."""
    out = other_definitions(("1 09:00", "imv", {**PROP, **ROCURONIUM}), (lapse, "imv", PROP), ("2 05:30", "imv", PROP),
                            ("2 09:00", "imv", OFF), ("2 12:00", "imv", OFF))
    assert (out["SAT_eligible_paralytic_24h"], out["SAT_elig_unknown_paralytic_24h"]) == (eligible, unknown)
    assert out["SAT_delivered_primary_paralytic_24h"] == (1 if eligible else None)
    assert (out["SAT_eligible_5h"], out["SAT_elig_unknown_5h"]) == (False, True)   # no limit in the other definitions


def test_a_paralytic_that_is_given_again_runs_again_in_the_sensitivity():
    out = other_definitions(("1 01:00", "imv", {**PROP, **ROCURONIUM}), ("1 02:00", "imv", PROP), ("1 23:30", "imv", {**PROP, **ROCURONIUM}),
                            ("2 05:30", "imv", {**PROP, **ROCURONIUM}))
    assert (out["SAT_eligible_paralytic_24h"], out["SAT_elig_unknown_paralytic_24h"]) == (False, False)


def test_the_modified_sat_on_days_with_a_sedative():
    """An opioid-only day has no sedative to stop, so it is not in this denominator."""
    off = ("2 09:00", "imv", OFF), ("2 12:00", "imv", OFF)
    sedative, opioid = other_definitions(*NIGHT, *off), other_definitions(("1 21:00", "imv", FENT), *off)
    assert (sedative["SAT_eligible_sedative"], sedative["SAT_delivered_modified_sedative"]) == (True, 1)
    assert (opioid["SAT_eligible_sedative"], opioid["SAT_delivered_modified_sedative"]) == (False, None)


@pytest.mark.parametrize("drug, not_known", [(PROP, True), (FENT, False)])
def test_a_day_without_a_sedative_is_known_not_to_count_in_the_sedative_sensitivity(drug, not_known):
    """A paralytic lapsed before the night, so the primary SAT day is not known."""
    rows = ("1 20:00", "imv", {**drug, "rocuronium": 5.0}), ("1 21:00", "imv", drug), ("2 05:30", "imv", drug)
    assert result(*rows)["is_indeterminate"]
    assert other_definitions(*rows)["SAT_elig_unknown_sedative"] is not_known


@pytest.mark.parametrize("rows, extubated, delivered", [
    ([("2 09:00", "imv", OFF), ("2 09:20", "nasal cannula", OFF)], "2 09:20", 1),   # too early for the 30 minutes on IMV
    ([("2 09:00", "imv", OFF), ("2 09:10", "imv", PROP), ("2 09:20", "nasal cannula", PROP)], "2 09:20", 0),   # restarted before
    ([("2 09:00", "imv", LAPSED), ("2 09:20", "nasal cannula", LAPSED)], "2 09:20", 0),   # no stop charted
    ([("2 09:20", "nasal cannula", OFF)], "2 09:20", 0),            # stopped by the extubation, not before it
    ([("2 09:00", "imv", OFF)], None, 1),                           # an ordinary SAT
])
def test_extubated_soon_after_the_stop(rows, extubated, delivered):
    out = other_definitions(*NIGHT, *rows, ("2 12:00", "nasal cannula" if extubated else "imv", rows[-1][2]), extubated=extubated)
    assert out["SAT_delivered_or_extubated"] == delivered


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
    out = result(("1 21:00", "imv", PROP), ("2 04:00", "imv", OFF), ("2 05:00", "imv", OFF))
    assert out["is_eligible"] and out["SAT_primary_delivery_time"] == t("2 04:00")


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
    """Sedation stops at 09:00; rass is a list of (time, score), the time as text or a datetime."""
    wide = wide_table(*NIGHT, ("2 09:00", "imv", OFF), *(rows or [("2 20:00", "imv", OFF)]))
    days = day_table(episode_end).with_columns(
        pl.lit(1).alias("SAT_primary_delivery"), pl.lit(t("2 09:00"), WHEN).alias("SAT_primary_delivery_time"))
    scores = pl.DataFrame([("H1", t(a) if isinstance(a, str) else a, "rass", float(b)) for a, b in rass], orient="row", schema={
        "hospitalization_id": pl.Utf8, "recorded_dttm": WHEN, "assessment_category": pl.Utf8, "numerical_value": pl.Float64})
    cohort = pl.DataFrame({"hospitalization_id": ["H1"], "imv_outcome": [outcome]})
    return rules.awakening(wide, days, scores, cohort, P).row(0, named=True)


def test_awake_within_four_hours():
    out = wake([("2 08:00", 0), ("2 09:00", 0), ("2 10:00", -2), ("2 13:00", 0)])
    assert (out["awakening_4h"], out["RASS0_event"], out["time_to_RASS0_h"]) == (1, 1, 4.0)
    assert out["awakening_group"] == "awake"


def test_awake_later_than_four_hours():
    out = wake([("2 13:30", 1)])
    assert (out["awakening_4h"], out["RASS0_event"], out["time_to_RASS0_h"]) == (0, 1, 4.5)
    assert out["awakening_group"] == "not awake"


@pytest.mark.parametrize("rass, end, outcome, group", [
    ([("2 10:00", 0)], "2 11:00", "extubated", "awake"),
    ([("2 11:00", 0)], "2 11:00", "extubated", "awake"),                 # charted at the extubation itself
    ([("2 11:30", 0)], "2 11:00", "extubated", "extubated first"),       # the chart cannot show that the patient woke up before
    ([("2 10:00", -2)], "2 13:00", "extubated", "extubated first"),
    ([("2 13:00:01", 0)], "2 20:00", "extubated", "not awake"),          # a second too late
    ([("2 10:00", -2)], "2 13:01", "extubated", "not awake"),            # still ventilated after 4 hours
    ([("2 11:30", 0)], "2 11:00", "tracheostomy", "not awake"),          # only an extubation is its own group
    ([], "2 11:00", "died on ventilator", "not awake"),
])
def test_three_groups_four_hours_after_the_stop(rass, end, outcome, group):
    """DEV-28. Awake on the ventilator, extubated before waking up was charted, or not awake."""
    out = wake(rass, episode_end=end, outcome=outcome)
    assert (out["awakening_group"], out["awakening_4h"]) == (group, int(group == "awake"))


def test_half_a_second_after_four_hours_is_later_than_four_hours():
    """The time and the group say the same, also in the report that counts the patients awake by 4 hours."""
    late = wake([(t("2 13:00") + timedelta(milliseconds=500), 0)])
    assert late["awakening_group"] == "not awake" and late["time_to_RASS0_h"] > 4


def test_follow_up_ends_at_extubation():
    out = wake([("2 15:00", 0)], episode_end="2 14:00")
    assert (out["RASS0_event"], out["time_to_RASS0_h"]) == (0, 5.0)


@pytest.mark.parametrize("outcome, event", [
    ("died on ventilator", 2), ("extubated", 0), ("tracheostomy", 0), ("discharged on ventilator", 0), ("end not charted", 0)])
def test_only_death_on_the_ventilator_is_a_competing_event(outcome, event):
    out = wake([("3 10:00", 0)], episode_end="3 09:00", outcome=outcome)
    assert (out["RASS0_event"], out["time_to_RASS0_h"]) == (event, 24.0)


def test_a_patient_without_any_charted_rass_is_marked():
    """A RASS after the extubation says nothing about the interruption, so it does not count."""
    after = wake([("2 11:30", 0)], episode_end="2 11:00")
    assert (wake([("2 08:00", -3)])["RASS_charted"], wake([])["RASS_charted"], after["RASS_charted"]) == (1, 0, 0)


def test_time_to_restart():
    out = wake([], rows=[("2 11:00", "imv", FENT), ("2 20:00", "imv", FENT)])
    assert (out["reinit_event"], out["time_to_reinit_h"]) == (1, 2.0)


# -- day labels --------------------------------------------------------------------
@pytest.mark.parametrize("field, text, number, label, count", [
    ("sat_delivery_pass_fail", "Fail", 0.0, 1, 1),        # a charted fail means a trial happened
    ("sat_delivery_pass_fail", "Other", None, 1, 1),
    ("sat_delivery_pass_fail", "No", 0.0, 0, 1),          # none was done (rule V8)
    ("sat_delivery_pass_fail", " Not done - agitated", None, 0, 1),
    ("sat_delivery_pass_fail", "Notified MD, pass", None, 1, 1),   # the whole first word counts
    ("sat_delivery_performed", "Yes", 1.0, 1, 0),
    ("sat_delivery_performed", "No - unstable", 0.0, 0, 0),
    ("sat_screen_pass_fail", "Pass", 1.0, 0, 0),          # screening never counts
    ("sat_delivery_pass_fail", None, None, 0, 0),
])
def test_flowsheet_label(field, text, number, label, count):
    charted = pl.DataFrame([("H1", t("2 10:00"), field, number, text)], orient="row", schema={
        "hospitalization_id": pl.Utf8, "recorded_dttm": WHEN, "assessment_category": pl.Utf8,
        "numerical_value": pl.Float64, "categorical_value": pl.Utf8})
    out = trials.flowsheet_days(charted, day_table(), "sat", P).row(0, named=True)
    assert (out["sat_ground_truth"], out["sat_delivery_pass_fail_count"], out[f"{field}_raw"]) == (label, count, text)


def test_flowsheet_entries_of_one_day_are_not_reduced_to_the_last():
    """A screen done at 08:00 and not at 12:00 was done. Two deliveries charted as performed are two."""
    entries = [("2 08:00", "sat_screen_performed", 1.0), ("2 12:00", "sat_screen_performed", 0.0),
               ("2 09:00", "sat_delivery_performed", 1.0), ("2 09:00", "sat_delivery_pass_fail", 0.0),
               ("2 15:00", "sat_delivery_performed", 1.0), ("2 18:00", "sat_delivery_performed", 0.0)]
    charted = pl.DataFrame([("H1", t(when), field, number, None) for when, field, number in entries], orient="row", schema={
        "hospitalization_id": pl.Utf8, "recorded_dttm": WHEN, "assessment_category": pl.Utf8,
        "numerical_value": pl.Float64, "categorical_value": pl.Utf8})
    out = trials.flowsheet_days(charted, day_table(), "sat", P).row(0, named=True)
    assert (out["sat_screen_done"], out["sat_delivery_count"], out["sat_delivery_pass_fail_count"]) == (1, 2, 1)
    assert out["sat_first_delivery_time"] == t("2 09:00")
    nothing = trials.flowsheet_days(charted.clear(), day_table(), "sat", P).row(0, named=True)
    assert (nothing["sat_screen_done"], nothing["sat_delivery_count"], nothing["sat_first_delivery_time"]) == (0, 0, None)


def day_outcome(p=P, **changes):
    """The outcome of 2 January. Intubated on 1 January, discharged alive on 9 January."""
    row = {"hospitalization_id": "H1", "intubation_time": t("1 12:00"), "extubation_time": None, "death_dttm": None,
           "discharge_dttm": t("9 12:00"), "discharge_category": "Home", **changes}
    times = {name: WHEN for name in ("intubation_time", "extubation_time", "death_dttm", "discharge_dttm")}
    out = trials.day_outcome(day_table(), pl.DataFrame([row], schema_overrides=times), p).row(0, named=True)
    return out["outcome"], out["extubation_day"], out["died_today"]


@pytest.mark.parametrize("time, belongs", [("2 04:59", False), ("2 05:00", True), ("3 03:00", True), ("3 04:59", True), ("3 05:00", False)])
def test_a_day_runs_until_the_end_of_the_next_night(time, belongs):
    """Rule 6: an extubation or death at 03:00 on 3 January belongs to 2 January."""
    assert day_outcome(extubation_time=t(time)) == (2 * belongs, belongs, False)
    assert day_outcome(discharge_dttm=t(time), discharge_category="Expired") == (3 * belongs, False, belongs)
    calendar = P.replace(night_window__outcome_until_night_end=False)
    assert day_outcome(calendar, extubation_time=t(time))[1] == time.startswith("2")


def test_death_outranks_extubation_on_the_same_day():
    """The extubation day does not depend on the death."""
    assert day_outcome(extubation_time=t("2 06:00"), discharge_dttm=t("2 21:00"), discharge_category="Expired") == (3, True, True)
    assert day_outcome(extubation_time=t("2 06:00"), discharge_dttm=t("2 20:00"), death_dttm=t("2 21:00")) == (3, True, True)


def test_the_day_of_death_is_the_linked_death_of_file_2():
    """An expired discharge is the death (D-49). A record that lies days before a live discharge is wrong."""
    assert day_outcome(discharge_dttm=t("4 10:00"), discharge_category="Expired", death_dttm=t("2 10:00")) == (0, False, False)
    assert day_outcome(death_dttm=t("2 10:00")) == (0, False, False)
    assert day_outcome(discharge_category="Hospice", discharge_dttm=t("2 10:00")) == (0, False, False)   # deaths only


def test_prior_day_is_the_calendar_day_before():
    wide = wide_table(("1 08:00", "imv", PROP), ("1 09:00", "imv", OFF), ("2 08:00", "imv", FENT)).with_columns(
        pl.Series("icu_day", [1, 1, 2], pl.Int32), pl.Series("peep_set", [5.0, 7.0, 12.0]),
        *(pl.lit(None, pl.Float64).alias(c) for c in ("fio2_set", "nee", "rass", "gcs_total", "max_paralytics")),
        expiry_row=pl.lit(False), nee_unconverted=pl.lit(False))
    out = trials.prior_day(wide, P).filter(pl.col("icu_day") == 2).row(0, named=True)
    assert (out["peep_prior"], out["propofol_prior"], out["fentanyl_prior"], out["bzd_prior"]) == (6.0, True, False, False)


def test_a_short_vasopressor_course_counts():
    """The median NEE of the day is 0, but a vasopressor ran."""
    wide = wide_table(("1 08:00", "imv", OFF), ("1 09:00", "imv", OFF), ("1 10:00", "imv", OFF)).with_columns(
        pl.Series("icu_day", [1, 1, 1], pl.Int32), pl.Series("nee", [0.2, 0.0, 0.0]),
        *(pl.lit(None, pl.Float64).alias(c) for c in ("fio2_set", "peep_set", "rass", "gcs_total", "max_paralytics")),
        expiry_row=pl.lit(False), nee_unconverted=pl.lit(False))
    out = trials.prior_day(wide, P).row(0, named=True)
    assert (out["nee_prior"], out["nee_prior_max"], out["vaso_prior"]) == (0.0, 0.2, True)
    assert out["nee_prior_mean"] == pytest.approx(0.2 / 3)


def test_agreement_table():
    days = pl.DataFrame({"is_eligible": [True] * 5 + [False], "flag": [1, 1, 0, 0, 1, None], "label": [1, 0, 1, 0, 1, 1]})
    out = reports.agreement(days, ["flag"], "label").row(0, named=True)
    assert (out["TP"], out["FP"], out["FN"], out["TN"]) == (2, 1, 1, 1)
    assert out["Cohen_Kappa"] == pytest.approx(1 / 6, abs=1e-4)
