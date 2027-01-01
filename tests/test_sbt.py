"""SBT rules on small made-up patients. No site data is read."""
from datetime import date, datetime

import polars as pl
import pytest

from helper import cohort as cohort_rules
from helper import consort
from helper import sbt as rules
from helper.params import load_params

P = load_params()
WHEN = pl.Datetime("us")
COLUMNS = {"device_category": pl.Utf8, "mode_category": pl.Utf8, "mode_name": pl.Utf8, "pressure_support_set": pl.Float64,
           "peep_set": pl.Float64, "fio2_set": pl.Float64, "spo2": pl.Float64, "nee": pl.Float64, "nee_unconverted": pl.Boolean,
           **{d: pl.Float64 for d in P("medications.paralytics")}}

# What runs at a time. PS = pressure support with PEEP 5; a later key replaces an earlier one.
OK = {"device_category": "imv", "peep_set": 5.0, "fio2_set": 0.4, "spo2": 96.0, "nee": 0.05}
AC = {**OK, "mode_category": "assist control-volume control"}
PS_MODE = {**OK, "mode_category": "pressure support/cpap"}
PS5, PS8, PS9 = ({**PS_MODE, "pressure_support_set": x} for x in (5.0, 8.0, 9.0))
OTHER = {**OK, "mode_category": "other"}                # on the ventilator, with a support and a PEEP that are not known (D-71)
NEITHER = {**OK, "mode_category": "avaps"}              # on the ventilator, on neither full nor low support
APRV = {**OK, "mode_category": "aprv", "peep_set": 0.0}   # full support; the PEEP column holds the low pressure
BLOW_BY = {**OK, "mode_category": "blow by"}            # a T-piece on the ventilator, as CLIF 2.1 records it (D-70)
BLANK_NOT_KNOWN = P.replace(sbt__blank_ps_is_cpap=False)   # a blank pressure support stays blank, as in the Excel
NASAL = {"device_category": "nasal cannula"}


def t(text):
    """'1 22:00' is 22:00 on 1 January; the day under test is 2 January."""
    day, clock = text.split()
    return datetime(2020, 1, int(day), *map(int, clock.split(":")))


def tables(*rows, episode_end=None, vent_day=True):
    """The wide table and the day table of one patient. Rows are (time, what runs from then on)."""
    wide = pl.DataFrame([{"hospitalization_id": "H1", "recorded_dttm": t(when), **state} for when, state in rows],
                        schema={"hospitalization_id": pl.Utf8, "recorded_dttm": WHEN, **COLUMNS})
    days = pl.DataFrame(
        {"hospitalization_id": ["H1"], "hosp_id_icu_day": ["H1_day_2"], "icu_day_date": [date(2020, 1, 2)], "is_vent_day": [vent_day],
         "night_start": [t("1 22:00")], "night_end": [t("2 05:00")], "episode_end": [t(episode_end) if episode_end else None]},
        schema_overrides={"episode_end": WHEN})
    return wide, days


def result(*rows, p=P, **day):
    """The finished day for one patient."""
    wide, days = tables(*rows, **day)
    return rules.delivery(wide, rules.eligibility(wide, days, p), p).row(0, named=True)


def sensitivity(wide, days, wide_6h=None):
    """The sensitivity columns of one patient. wide_6h: the table with doses carried for 6 hours; left out, the same table."""
    return rules.sensitivities(wide, rules.eligibility(wide, days, P), days, P, wide if wide_6h is None else wide_6h)


def night(state):
    return [("1 21:00", state), ("2 05:30", state)]


def flags(out):
    return out["SBT_delivery_2min_primary"], out["SBT_delivery_5min_secondary"]


# -- eligibility ---------------------------------------------------------------
@pytest.mark.parametrize("mode", sorted(set(P("sbt.controlled_modes")) - set(P("sbt.modes_without_peep"))))
def test_every_controlled_mode_is_eligible(mode):
    out = result(*night({**OK, "mode_category": mode}))
    assert out["is_eligible"] and out["eligible_time"] == t("2 04:00") and out["eligibility_failure_reason"] is None


@pytest.mark.parametrize("state, reason", [
    (PS9, None),
    (PS8, "no_controlled_mode"),                                   # needs more than 8
    (PS_MODE, "no_controlled_mode"),                               # pressure support not charted: CPAP
    (NEITHER, "no_controlled_mode"),                               # AVAPS is not full support (D-69)
    (OK, "no_controlled_mode"),                                    # mode not charted
    (OTHER, "unknown"),                                            # support and PEEP are not known (D-71)
    ({**OTHER, "peep_set": 12.0}, "unknown"),                      # whatever is charted as the PEEP
    ({**OTHER, "fio2_set": 0.8}, "resp_unstable"),                 # a value that fails settles it
    (APRV, "resp_unstable"),                                       # a mode without a PEEP never passes the limit (D-71)
    ({**PS5, "peep_set": 10.0}, "resp_unstable"),
    ({**AC, "fio2_set": 0.5, "peep_set": 8.0, "spo2": 88.0, "nee": 0.2}, None),
    ({**AC, "fio2_set": 0.51}, "resp_unstable"),
    ({**AC, "peep_set": 8.1}, "resp_unstable"),
    ({**AC, "spo2": 87.0}, "resp_unstable"),
    ({**AC, "nee": 0.21}, "hemo_unstable"),
    ({**AC, "nee": None}, None),                                   # no vasopressor charted passes
    ({**AC, "nee_unconverted": True}, "unknown"),                  # a dose that is not known cannot show stability
    ({**AC, "nee": 0.21, "nee_unconverted": True}, "hemo_unstable"),   # the known doses alone are over the limit
    ({**AC, "fio2_set": None}, "unknown"), ({**AC, "peep_set": None}, "unknown"), ({**AC, "spo2": None}, "unknown"),   # rule 11
    ({**AC, "fio2_set": None, "spo2": 80.0}, "resp_unstable"),     # a value that fails settles it
    ({**AC, "nee_unconverted": True, "peep_set": 8.1}, "resp_unstable"),   # a value that fails settles it
    ({**AC, "rocuronium": 5.0}, "paralytic"),
    ({**AC, "rocuronium": 5.0, "peep_set": 12.0}, "paralytic"),    # first reason in the listed order
    ({**AC, "rocuronium": 0.0}, None),                             # a charted stop
])
def test_limits(state, reason):
    out = result(*night(state))
    assert (out["is_eligible"], out["eligibility_failure_reason"]) == (reason is None, reason)
    assert out["is_indeterminate"] == (reason == "unknown")


def test_a_paralytic_whose_entries_ended_makes_the_day_unknown():
    """DEV-27. Also in the sensitivity in which a setting that was never charted passes."""
    lapsed = [("1 20:00", {**AC, "rocuronium": 5.0}), ("1 21:00", AC), ("2 05:30", AC)]
    for p in (P, P.replace(sbt__missing_values_pass=True)):
        out = result(*lapsed, p=p)
        assert (out["is_eligible"], out["is_indeterminate"], out["eligibility_failure_reason"]) == (False, True, "unknown")
    unstable = [(when, {**state, "peep_set": 12.0}) for when, state in lapsed]
    assert result(*unstable)["eligibility_failure_reason"] == "resp_unstable"


def test_a_value_never_charted_passes_only_in_the_sensitivity():
    """Rule 11, and the rule of the analysis plan v8."""
    blank = {**AC, "fio2_set": None, "peep_set": None, "spo2": None}
    assert not result(*night(blank))["is_eligible"]
    assert result(*night(blank), p=P.replace(sbt__missing_values_pass=True))["is_eligible"]


@pytest.mark.parametrize("start, eligible", [("1 23:00", True), ("1 23:01", False)])
def test_exactly_six_hours_is_enough(start, eligible):
    assert result(("1 21:00", {**AC, "peep_set": 12.0}), (start, AC), ("2 08:00", AC))["is_eligible"] is eligible


@pytest.mark.parametrize("state, reason", [
    ({**AC, "spo2": 80.0}, "resp_unstable"), ({**AC, "nee": 0.5}, "hemo_unstable")])
def test_a_break_restarts_the_clock(state, reason):
    out = result(("1 21:00", AC), ("2 01:00", state), ("2 01:10", AC), ("2 05:30", AC))
    assert (out["is_eligible"], out["eligibility_failure_reason"]) == (False, reason)


def test_changing_between_controlled_and_high_pressure_support_is_not_a_break():
    assert result(("1 21:00", AC), ("2 01:00", PS9), ("2 05:30", PS9))["is_eligible"]


@pytest.mark.parametrize("rows, eligible", [
    ([("1 21:00", AC), ("1 23:00", NEITHER)], True),                 # exactly 60 minutes of the night
    ([("1 21:00", AC), ("1 22:59", NEITHER)], False),                # the hour before the night does not count
    ([("1 21:00", NEITHER), ("2 03:00", AC), ("2 04:00", NEITHER)], True),   # right up to the 6-hour mark (04:00)
    ([("1 21:00", NEITHER), ("2 03:01", AC)], False),                # the time after the mark does not count
    ([("1 21:00", NEITHER), ("1 23:00", AC), ("1 23:40", NEITHER), ("2 01:00", PS9), ("2 01:40", NEITHER)], False),   # 40 + 40 minutes
    ([("1 21:00", NEITHER), ("1 23:00", AC), ("1 23:40", PS9), ("2 00:20", NEITHER)], True),    # one stretch of 80 minutes
    ([("1 21:00", {**AC, "peep_set": 12.0}), ("1 23:00", NEITHER)], True),   # before the 6 hours started
])
def test_full_support_is_needed_for_an_hour_before_the_mark(rows, eligible):
    """DEV-13 and the study team, 2026-12-23. On AVAPS the patient is on neither full nor low support."""
    rows = [*rows, ("2 06:00", rows[-1][1])]
    out = result(*rows)
    assert (out["is_eligible"], out["no_controlled_mode"]) == (eligible, not eligible)
    assert out["eligibility_failure_reason"] == (None if eligible else "no_controlled_mode")
    assert not result(*rows, p=P.replace(sbt__mode_whole_time=True))["is_eligible"]


@pytest.mark.parametrize("rows, reason", [
    ([("1 21:00", AC), ("1 23:30", PS5)], "already_low_support"),  # the example of the rules document
    ([("1 21:00", AC), ("2 03:59", PS5)], "already_low_support"),
    ([("1 21:00", AC), ("2 04:00", PS5)], None),                   # the switch at the mark is a delivery
    ([("1 21:00", AC), ("2 02:00", PS5), ("2 03:30", AC)], None),  # back on full support before the mark
])
def test_a_patient_already_on_low_support_at_the_mark_is_not_eligible(rows, reason):
    """Rule 3: the trial had started before."""
    rows = [*rows, ("2 09:00", rows[-1][1])]
    out = result(*rows)
    assert (out["is_eligible"], out["eligibility_failure_reason"]) == (reason is None, reason)
    assert out["already_low_support"] == (reason is not None) and not out["no_6h_window"]
    assert result(*rows, p=P.replace(sbt__exclude_already_low_support=False))["is_eligible"]


@pytest.mark.parametrize("support, reason", [("2 03:00", "unknown"), ("2 03:15", "no_controlled_mode")])
def test_an_unknown_dose_does_not_move_the_mark(support, reason):
    """Full support only from 03:15 fails the day whatever the dose was: the hours would be reached at 04:00."""
    unknown = {"nee_unconverted": True}
    out = result(("1 21:00", {**PS5, **unknown}), (support, {**AC, **unknown}), ("2 06:00", {**AC, **unknown}))
    assert (out["is_indeterminate"], out["eligibility_failure_reason"]) == (reason == "unknown", reason)


def test_each_condition_long_enough_but_not_together():
    """PEEP is fine from 22:30, NEE until 04:15: more than 5.5 h each, but only 5 h 45 min together."""
    out = result(("1 21:00", {**AC, "peep_set": 10.0}), ("1 22:30", AC), ("2 04:15", {**AC, "nee": 0.5}), ("2 06:00", AC))
    assert out["eligibility_failure_reason"] == "too_short"
    assert not out["resp_unstable"] and not out["hemo_unstable"] and out["no_6h_window"]


def test_days_that_are_not_ventilator_days():
    out = result(*night(AC), vent_day=False)
    assert (out["is_eligible"], out["eligibility_failure_reason"]) == (False, "not_vent_day")
    assert flags(out) == (None, None) and out["resp_unstable"] is None and out["no_6h_window"] is None


# -- delivery ------------------------------------------------------------------
@pytest.mark.parametrize("low, delivered, why", [
    (PS5, 1, None), (PS8, 1, None),
    ({**PS5, "peep_set": 8.0}, 1, None), ({**PS5, "peep_set": 8.1}, 0, "no_switch"), ({**PS5, "peep_set": None}, 0, "no_switch"),
    ({**PS_MODE, "pressure_support_set": 0.0}, 1, None),           # CPAP 5
    (PS_MODE, 1, None),                                            # no pressure support charted: CPAP (rule 4)
    ({**PS_MODE, "peep_set": 8.1}, 0, "no_switch"), ({**PS_MODE, "peep_set": None}, 0, "no_switch"),
    ({**AC, "pressure_support_set": 5.0}, 0, "no_switch"),         # still a controlled mode
    ({**OK, "mode_name": "t-piece"}, 1, None),
    (BLOW_BY, 1, None),                                            # a T-piece on the ventilator in CLIF 2.1 (D-70)
    ({**BLOW_BY, "pressure_support_set": 12.0, "peep_set": 10.0}, 1, None),   # whatever was charted before it
    ({"device_category": "blow by"}, 0, "no_switch"),              # blow-by oxygen off the ventilator is no T-piece
    ({"device_category": "t-piece"}, 1, None),
    (OTHER, 0, "no_switch"), (APRV, 0, "no_switch"),
    (NASAL, 0, "no_switch"),                                       # extubated without a trial
])
def test_what_counts_as_low_support(low, delivered, why):
    out = result(*night(AC), ("2 09:00", low), ("2 10:00", low))
    assert (out["SBT_delivery_2min_primary"], out["SBT_delivery_2min_primary_failure"]) == (delivered, why)
    assert out["SBT_delivery_2min_primary_time"] == (t("2 09:00") if delivered else None)


@pytest.mark.parametrize("back, expected", [("2 09:01", (0, 0)), ("2 09:02", (1, 0)), ("2 09:04", (1, 0)), ("2 09:05", (1, 1))])
def test_two_and_five_minutes(back, expected):
    out = result(*night(AC), ("2 09:00", PS5), (back, AC))
    assert flags(out) == expected
    assert out["SBT_delivery_5min_secondary_failure"] == (None if expected[1] else "not_held")


@pytest.mark.parametrize("back, delivered", [("2 09:29", 0), ("2 09:30", 1)])
def test_thirty_minutes_is_reported_beside_the_two_minutes(back, delivered):
    """Rule 5: a trial of 3 minutes is an SBT initiation, and no SBT of the usual length."""
    out = result(*night(AC), ("2 09:00", PS5), (back, AC))
    assert (out["SBT_delivery_2min_primary"], out["SBT_delivery_30min"]) == (1, delivered)


T_PIECE = {"device_category": "t-piece"}


@pytest.mark.parametrize("switch, state, expected", [
    ("2 13:58", PS5, (1, 0)), ("2 13:59", PS5, (0, 0)), ("2 14:00", PS5, (0, 0)),
    ("2 14:00", T_PIECE, (1, 1)),                     # a T-piece ends the ventilation, and the trial goes on
])
def test_time_on_the_ventilator_counts_up_to_the_end_of_the_followed_ventilation(switch, state, expected):
    """The last ventilator record is at 14:00. Later vital signs only carry its settings on."""
    out = result(*night(AC), (switch, state), ("2 14:10", state), ("2 15:00", state), episode_end="2 14:00")
    assert flags(out) == expected


def test_a_trial_that_moves_from_pressure_support_to_a_t_piece_goes_on():
    out = result(*night(AC), ("2 13:59", PS5), ("2 14:00", T_PIECE), ("2 14:30", T_PIECE), episode_end="2 14:00")
    assert flags(out) == (1, 1)


@pytest.mark.parametrize("full_from, delivered", [("2 08:00", 0), ("2 07:30", 1)])
def test_blank_rows_add_no_time_to_the_full_support(full_from, delivered):
    """40 or 70 minutes of a controlled mode, then 30 minutes of blank support, then the switch."""
    out = result(*night(AC), ("2 07:00", NEITHER), (full_from, AC), ("2 08:40", PS_MODE), ("2 09:10", PS5), ("2 10:00", PS5), p=BLANK_NOT_KNOWN)
    assert (out["SBT_delivery_2min_primary_time"] == t("2 09:10")) == bool(delivered)


def test_later_switch_counts_when_the_first_was_too_short():
    out = result(*night(AC), ("2 08:00", PS5), ("2 08:03", AC), ("2 10:00", PS5), ("2 11:00", PS5))
    assert out["SBT_delivery_2min_primary_time"] == t("2 08:00") and out["SBT_delivery_5min_secondary_time"] == t("2 10:00")


@pytest.mark.parametrize("before, delivered", [
    (PS9, 1), (PS_MODE, 1), ({**PS5, "peep_set": 10.0}, 1), (APRV, 1), ({**OK, "mode_category": "volume support"}, 1),
    (NEITHER, 0), (OTHER, 0), ({**OTHER, "pressure_support_set": 12.0}, 0)])
def test_the_row_before_must_be_full_support(before, delivered):
    """C7 and D-69: low pressure support with a PEEP above that of a trial is full support, so a step from PEEP 10 to 5
    is a trial. A support that is not known is not. A blank pressure support is CPAP and starts the trial (rule 4)."""
    out = result(*night(AC), ("2 08:30", before), ("2 09:00", PS5), ("2 10:00", PS5))
    assert out["SBT_delivery_2min_primary"] == delivered
    assert out["SBT_delivery_2min_primary_failure"] == (None if delivered else "not_from_high")


@pytest.mark.parametrize("before, delivered", [(AC, 1), (PS9, 1), ({**PS5, "peep_set": 10.0}, 1), (NEITHER, 0), (OTHER, 0)])
def test_blank_pressure_support_rows_are_skipped(before, delivered):
    """DEV-10, without rule 4: what counts is the last support charted before the blank rows."""
    out = result(*night(AC), ("2 08:00", before), ("2 08:20", PS_MODE), ("2 08:40", PS_MODE), ("2 09:00", PS5), ("2 10:00", PS5), p=BLANK_NOT_KNOWN)
    assert out["SBT_delivery_2min_primary"] == delivered
    assert out["SBT_delivery_2min_primary_time"] == (t("2 09:00") if delivered else None)


def test_blank_pressure_support_at_a_high_peep_is_skipped_too():
    """Rule 4 needs a PEEP within the CPAP limit. Above it the support is not known, and DEV-10 applies."""
    out = result(*night(AC), ("2 08:20", {**PS_MODE, "peep_set": 10.0}), ("2 09:00", PS5), ("2 10:00", PS5))
    assert out["SBT_delivery_2min_primary_time"] == t("2 09:00")


def test_blank_pressure_support_fails_with_the_excel_rule():
    p = BLANK_NOT_KNOWN.replace(sbt__skip_blank_ps_before_switch=False)
    out = result(*night(AC), ("2 08:30", PS_MODE), ("2 09:00", PS5), ("2 10:00", PS5), p=p)
    assert out["SBT_delivery_2min_primary_failure"] == "not_from_high"


@pytest.mark.parametrize("after, delivered", [
    (PS5, 1), (AC, 1),                                             # charted low next, or never charted before the next mode
    (PS9, 0), ({**PS_MODE, "pressure_support_set": 12.0}, 0),      # the patient was on high support all along
])
def test_blank_pressure_support_is_cpap_unless_a_high_one_is_charted_next(after, delivered):
    """Rule 4."""
    rows = [*night(AC), ("2 09:00", PS_MODE), ("2 11:00", after), ("2 12:00", after)]
    out = result(*rows)
    assert out["SBT_delivery_2min_primary"] == delivered
    assert out["SBT_delivery_2min_primary_time"] == (t("2 09:00") if delivered else None)
    excel = result(*rows, p=BLANK_NOT_KNOWN)
    assert excel["SBT_delivery_2min_primary_time"] == (t("2 11:00") if after is PS5 else None)


def test_switch_at_the_moment_of_eligibility_counts():
    out = result(("1 21:00", AC), ("2 04:00", PS5), ("2 05:00", PS5))
    assert out["is_eligible"] and out["SBT_delivery_2min_primary_time"] == t("2 04:00")


def test_switch_before_midnight_may_finish_after_midnight():
    assert flags(result(*night(AC), ("2 23:58", PS5), ("3 00:30", AC))) == (1, 1)


def test_switch_on_the_next_calendar_day_belongs_to_that_day():
    assert result(*night(AC), ("3 00:00", PS5), ("3 02:00", PS5))["SBT_delivery_2min_primary_failure"] == "no_switch"


def test_switch_after_the_first_ventilation_ended_does_not_count():
    rows = [*night(AC), ("2 08:00", NASAL), ("2 12:00", AC), ("2 14:00", PS5), ("2 16:00", PS5)]
    assert result(*rows)["SBT_delivery_2min_primary"] == 1
    assert result(*rows, episode_end="2 08:00")["SBT_delivery_2min_primary"] == 0


def test_t_piece_that_ends_the_episode_still_counts():
    """A T-piece charted as a device closes the IMV episode at the same moment."""
    out = result(*night(AC), ("2 09:00", {"device_category": "t-piece"}), ("2 10:00", NASAL), episode_end="2 09:00")
    assert flags(out) == (1, 1)


def test_a_day_is_unknown_when_only_the_missing_value_decides_that_the_trial_began_too_early():
    """SpO2 is first charted at 23:00. Known: the hours are complete at 05:00, after the switch at 04:15. If SpO2 was good
    before 23:00 they were complete at 04:00, and the switch is a delivery (DEV-19, DEV-25)."""
    rows = [("1 21:00", {**AC, "spo2": None}), ("1 23:00", AC), ("2 04:15", PS5), ("2 09:00", AC)]
    out = result(*rows)
    assert (out["is_eligible"], out["is_indeterminate"], out["eligibility_failure_reason"]) == (False, True, "unknown")
    assert (out["eligible_time"], out["SBT_delivery_2min_primary"]) == (None, None)
    known = result(*[(when, {**state, "spo2": 80.0} if state["spo2"] is None else state) for when, state in rows])
    assert (known["is_indeterminate"], known["eligibility_failure_reason"]) == (False, "already_low_support")


# -- switches in the YAML, CONSORT --------------------------------------------------
def test_hours_come_from_the_yaml():
    rows = [("1 21:00", AC), ("2 03:30", {**AC, "peep_set": 12.0}), ("2 06:00", PS5)]
    assert result(*rows, p=P.replace(sbt__eligibility_hours=5))["is_eligible"] and not result(*rows)["is_eligible"]


def test_the_sensitivity_definitions():
    """5.5 hours in the night, without a charted SpO2, then a switch at 09:00."""
    def columns(state):
        wide, days = tables(("1 21:00", state), ("2 03:30", {**state, "peep_set": 12.0}), ("2 06:00", state), ("2 09:00", {**PS5, "spo2": state["spo2"]}),
                            ("2 10:00", PS5))
        return sensitivity(wide, days).row(0, named=True)
    known, blank = columns(AC), columns({**AC, "spo2": None})
    assert (blank["SBT_elig_unknown_5h"], blank["SBT_elig_unknown_missing_ok"]) == (True, False)
    assert not known["SBT_elig_unknown_5h"]
    assert (known["SBT_eligible_5h"], known["SBT_delivered_2min_5h"]) == (True, 1)
    assert (known["SBT_eligible_missing_ok"], known["SBT_delivered_2min_missing_ok"]) == (False, None)   # still 6 hours
    assert (blank["SBT_eligible_5h"], blank["SBT_delivered_2min_5h"]) == (False, None)                   # one change at a time


def test_a_vasopressor_limit_of_one_tenth():
    """D-84: 0.15 mcg/kg/min passes the main screen (0.2) and not the sensitivity (0.1)."""
    state = {**AC, "nee": 0.15}
    wide, days = tables(("1 21:00", state), ("2 09:00", {**PS5, "nee": 0.15}), ("2 10:00", {**PS5, "nee": 0.15}))
    main = rules.delivery(wide, rules.eligibility(wide, days, P), P).row(0, named=True)
    assert (main["is_eligible"], main["SBT_delivery_2min_primary"]) == (True, 1)
    out = sensitivity(wide, days).row(0, named=True)
    assert (out["SBT_eligible_nee_01"], out["SBT_elig_unknown_nee_01"], out["SBT_delivered_2min_nee_01"]) == (False, False, None)
    low = sensitivity(*tables(("1 21:00", AC), ("2 09:00", PS5), ("2 10:00", PS5))).row(0, named=True)   # 0.05
    assert (low["SBT_eligible_nee_01"], low["SBT_delivered_2min_nee_01"]) == (True, 1)


def test_the_table_with_doses_carried_for_six_hours_has_its_own_columns():
    """D-83: the rules run again on the other table. Here it holds a PEEP of 12 all night, so that the two differ."""
    rows = [("1 21:00", AC), ("2 09:00", PS5), ("2 10:00", PS5)]
    wide, days = tables(*rows)
    other, _ = tables(("1 21:00", {**AC, "peep_set": 12.0}), *rows[1:])
    out = sensitivity(wide, days, other).row(0, named=True)
    assert (out["SBT_eligible_carry_6h"], out["SBT_elig_unknown_carry_6h"], out["SBT_delivered_2min_carry_6h"]) == (False, False, None)
    assert (out["SBT_eligible_5h"], out["SBT_delivered_2min_5h"]) == (True, 1)
    same = sensitivity(wide, days).row(0, named=True)
    assert (same["SBT_eligible_carry_6h"], same["SBT_delivered_2min_carry_6h"]) == (True, 1)


@pytest.mark.parametrize("extubated, ended", [("2 09:20", True), ("2 09:30", False), (None, False)])
def test_a_trial_cut_short_by_the_end_of_the_ventilation_did_not_fail(extubated, ended):
    """D-85: the trial starts at 09:00. An extubation before 09:30 ends it before the 30 minutes."""
    wide, days = tables(("1 21:00", AC), ("2 09:00", PS5), ("2 09:20", PS5), episode_end=extubated)
    day = rules.delivery(wide, rules.eligibility(wide, days, P), P).with_columns(
        rules.ventilation_ended_in_trial(P).alias("ended")).row(0, named=True)
    assert (day["SBT_delivery_2min_primary"], day["ended"]) == (1, ended)


def test_started_trials_are_counted_by_how_they_went_on():
    """D-85: held 30 minutes, cut short by the end of the ventilation, or not sustained on the ventilator."""
    from helper import reports
    days = pl.DataFrame({
        "hospitalization_id": ["H1", "H1", "H1", "H2", "H2"], "is_vent_day": [True] * 5, "is_eligible": [True, True, True, True, False],
        "SBT_delivery_2min_primary": [1, 1, 1, 0, None], "SBT_delivery_30min": [1, 0, 0, 0, None],
        "SBT_ended_with_ventilation": [False, True, False, False, False]})
    cohort = pl.DataFrame({"hospitalization_id": ["H1", "H2"], "hospital_id": ["A", "B"]})
    rows = {r["hospital_id"]: r for r in reports.started_trials(days, cohort, "here").iter_rows(named=True)}
    assert (rows["A"]["n_started"], rows["A"]["n_held_30min"], rows["A"]["n_ended_with_ventilation"], rows["A"]["n_not_sustained"]) == (3, 1, 1, 1)
    assert (rows["B"]["n_started"], rows["B"]["n_not_sustained"]) == (0, 0)


def test_the_hours_of_the_night_can_be_added_up():
    """D-82: half an hour of a PEEP of 12 at 01:00 breaks six hours in a row (D-81), and not six hours added up."""
    rows = [("1 21:00", AC), ("2 01:00", {**AC, "peep_set": 12.0}), ("2 01:30", AC), ("2 09:00", PS5), ("2 10:00", PS5)]
    main = result(*rows)
    assert (main["is_eligible"], main["eligibility_failure_reason"]) == (False, "resp_unstable")
    added = result(*rows, p=P.replace(sbt__eligibility_in_a_row=False))
    assert (added["is_eligible"], added["eligible_time"], added["SBT_delivery_2min_primary"]) == (True, t("2 04:30"), 1)
    assert not added["resp_unstable"]
    out = sensitivity(*tables(*rows)).row(0, named=True)
    assert (out["SBT_eligible_added_up"], out["SBT_elig_unknown_added_up"], out["SBT_delivered_2min_added_up"]) == (True, False, 1)
    longer = [rows[0], rows[1], ("2 02:01", AC), *rows[3:]]   # 61 minutes: 5 h 59 min are left
    assert not result(*longer, p=P.replace(sbt__eligibility_in_a_row=False))["is_eligible"]


@pytest.mark.parametrize("lapse, eligible", [("1 11:00", True), ("1 11:01", False)])
def test_a_paralytic_counts_as_off_24_hours_after_its_last_entry_in_the_sensitivity(lapse, eligible):
    """It lapses 12 hours after the last entry. Off from 23:00 on leaves exactly 6 hours of the night."""
    wide, days = tables(("1 09:00", {**AC, "rocuronium": 5.0}), (lapse, AC), ("2 09:00", PS5), ("2 10:00", PS5))
    out = sensitivity(wide, days).row(0, named=True)
    assert (out["SBT_eligible_paralytic_24h"], out["SBT_elig_unknown_paralytic_24h"]) == (eligible, not eligible)
    assert out["SBT_delivered_2min_paralytic_24h"] == (1 if eligible else None)
    assert (out["SBT_eligible_5h"], out["SBT_elig_unknown_5h"]) == (False, True)


@pytest.mark.parametrize("at_night, at_switch, primary, night_peep5, trial_peep5", [
    (5.0, 5.0, (True, 1), (True, 1), 1),
    (5.0, 8.0, (True, 1), (True, 1), 0),                  # a trial at a PEEP of 8: the day stays, without a trial (D-72)
    (8.0, 5.0, (True, 1), (False, None), 1),              # PEEP 8 in the night: no eligible day with a limit of 5 for the night
])
@pytest.mark.parametrize("support", [5.0, 0.0], ids=["pressure support", "CPAP"])
def test_a_peep_limit_of_5_for_the_night_or_for_the_trial(at_night, at_switch, primary, night_peep5, trial_peep5, support):
    """D-72: each sensitivity changes one thing."""
    trial = {**PS_MODE, "pressure_support_set": support, "peep_set": at_switch}
    rows = [*night({**AC, "peep_set": at_night}), ("2 09:00", trial), ("2 10:00", trial)]
    main, out = result(*rows), sensitivity(*tables(*rows)).row(0, named=True)
    assert (main["is_eligible"], main["SBT_delivery_2min_primary"]) == primary
    assert (out["SBT_eligible_night_peep5"], out["SBT_delivered_2min_night_peep5"]) == night_peep5
    assert out["SBT_delivered_2min_trial_peep5"] == trial_peep5
    assert not out["SBT_elig_unknown_night_peep5"]


def test_a_step_from_peep_8_to_5_on_low_pressure_support_is_a_trial_with_the_limit_of_5():
    """D-72. With the main rule the trial began at 08:00. With a limit of 5 for the trial it begins at 09:30."""
    rows = [*night({**AC, "peep_set": 8.0}), ("2 08:00", {**PS5, "peep_set": 8.0}), ("2 09:30", PS5), ("2 10:00", PS5)]
    wide, days = tables(*rows)
    assert result(*rows)["SBT_delivery_2min_primary_time"] == t("2 08:00")
    assert sensitivity(wide, days).row(0, named=True)["SBT_delivered_2min_trial_peep5"] == 1
    strict = rules.delivery(wide, rules.eligibility(wide, days, P), rules.stricter_trial(P)).row(0, named=True)
    assert strict["SBT_delivery_2min_primary_time"] == t("2 09:30")


def test_a_night_on_low_support_at_peep_8_adds_no_day_to_the_limit_of_5():
    """D-72: the sensitivity for the trial keeps the eligible days of the main rule."""
    rows = [("1 21:00", {**PS5, "peep_set": 8.0}), ("2 09:00", PS5), ("2 10:00", PS5)]
    wide, days = tables(*rows)
    assert result(*rows)["eligibility_failure_reason"] == "no_controlled_mode"
    assert sensitivity(wide, days).row(0, named=True)["SBT_delivered_2min_trial_peep5"] is None


def test_a_peep_never_charted_is_unknown_with_the_limit_of_5_too():
    wide, days = tables(*night({**AC, "peep_set": None}), ("2 09:00", PS5), ("2 10:00", PS5))
    out = sensitivity(wide, days).row(0, named=True)
    assert (out["SBT_eligible_night_peep5"], out["SBT_elig_unknown_night_peep5"]) == (False, True)


# -- modes that are not read as they are charted (D-70, D-71) ------------------------
@pytest.mark.parametrize("rows, eligible, unknown, reason", [
    ([("1 21:00", OTHER)], False, True, "unknown"),                               # all night
    ([("1 21:00", AC), ("2 01:00", OTHER), ("2 02:00", AC)], False, True, "unknown"),   # one hour of the night
    ([("1 21:00", OTHER), ("1 22:30", AC)], True, False, None),                   # before the 6 hours began
    ([("1 21:00", OTHER), ("2 03:30", AC)], False, True, "unknown"),              # full support only if Other was full support
    ([("1 21:00", NEITHER), ("2 03:30", OTHER)], False, False, "no_controlled_mode"),   # too short whatever Other was
    ([("1 21:00", {**OTHER, "spo2": 80.0})], False, False, "resp_unstable"),
])
def test_a_day_that_fails_only_for_the_mode_other_is_not_known(rows, eligible, unknown, reason):
    out = result(*rows, ("2 06:00", rows[-1][1]))
    assert (out["is_eligible"], out["is_indeterminate"], out["eligibility_failure_reason"]) == (eligible, unknown, reason)
    assert out["unreadable_mode"] and not result(*night(AC))["unreadable_mode"]


def test_the_mode_other_stays_unknown_when_a_value_never_charted_passes():
    assert result(*night(OTHER), p=P.replace(sbt__missing_values_pass=True))["eligibility_failure_reason"] == "unknown"


def test_the_mode_other_is_unknown_when_full_support_is_needed_all_night():
    assert result(*night(OTHER), p=P.replace(sbt__mode_whole_time=True))["eligibility_failure_reason"] == "unknown"


def test_aprv_is_full_support_and_never_passes_the_peep_limit():
    """D-69, D-71. An hour of APRV before the 6 hours gives the full support, and the day is eligible."""
    assert result(*night(APRV))["eligibility_failure_reason"] == "resp_unstable"
    out = result(("1 21:00", APRV), ("1 23:00", NEITHER), ("2 06:00", NEITHER))
    assert out["is_eligible"] and out["mode_without_peep"]
    assert not result(*night(APRV), p=P.replace(sbt__missing_values_pass=True))["is_eligible"]


@pytest.mark.parametrize("rows, reason", [
    ([("1 21:00", AC), ("1 23:30", BLOW_BY)], "already_low_support"),      # the trial had started before
    ([("1 21:00", BLOW_BY)], "no_controlled_mode"),                        # a T-piece is never full support
    ([("1 21:00", {**BLOW_BY, "pressure_support_set": 12.0})], "no_controlled_mode"),
])
def test_blow_by_on_the_ventilator_is_a_t_piece_in_the_night_too(rows, reason):
    assert result(*rows, ("2 09:00", rows[-1][1]))["eligibility_failure_reason"] == reason


def test_blow_by_is_not_read_without_its_setting():
    rows = [*night(AC), ("2 09:00", BLOW_BY), ("2 10:00", BLOW_BY)]
    assert result(*rows, p=rules.without_blow_by(P))["SBT_delivery_2min_primary"] == 0


# -- what each rule does, as counts (D-75) ----------------------------------------------
def flags_of(*rows):
    wide, days = tables(*rows)
    done = rules.delivery(wide, rules.eligibility(wide, days, P), P).join(sensitivity(wide, days), on="hosp_id_icu_day")
    counts = rules.rule_counts(done.join(rules.rule_flags(wide, done, days, P), on="hosp_id_icu_day"), "S")
    assert counts["rule"].to_list() == list(rules.RULE_COUNTS) and set(counts["n_days"]) <= {0, 1}
    return set(counts.filter(pl.col("n_days") == 1)["rule"])


@pytest.mark.parametrize("rows, expected", [
    ([*night(AC), ("2 09:00", PS5), ("2 10:00", PS5)], set()),
    (night({**AC, "peep_set": 10.0}), {"peep_alone"}),
    (night({**AC, "peep_set": 10.0, "fio2_set": 0.8}), set()),                     # the FiO2 fails as well
    (night({**AC, "peep_set": None}), set()),                                       # not known is not a failure
    (night(APRV), {"mode_without_peep"}),                                           # fails in every mode of reading
    (night(OTHER), {"unknown_unreadable_mode"}),
    ([*night({**AC, "spo2": None}), ("2 09:00", PS5)], set()),                      # unknown, but not for the mode
    ([*night(AC), ("2 09:00", {**PS5, "peep_set": 8.0}), ("2 10:00", AC)], {"trial_only_above_peep5"}),
    ([*night(AC), ("2 09:00", {**PS5, "peep_set": 8.0}), ("2 10:30", PS5), ("2 11:00", PS5)], set()),   # a step to 5 follows
    ([("1 21:00", AC), ("1 23:30", {**PS5, "peep_set": 8.0}), ("2 09:00", PS5)], {"already_low_above_peep5"}),
    ([("1 21:00", AC), ("1 23:30", PS5), ("2 09:00", PS5)], set()),
    ([*night(AC), ("2 09:00", BLOW_BY), ("2 10:00", BLOW_BY)], {"trial_only_by_blow_by"}),
    ([*night(AC), ("2 09:00", {**BLOW_BY, "mode_name": "t-piece"}), ("2 10:00", AC)], set()),   # the name says it too
])
def test_the_counts_of_what_each_rule_does(rows, expected):
    assert flags_of(*rows) == expected
    assert set(rules.RULE_COUNTS) >= expected


def test_consort_adds_up():
    made = [result(*night(AC), ("2 09:00", PS5), ("2 10:00", AC)), result(*night(AC)), result(*night(PS5)),
            result(*night({**AC, "nee": 1.0})), result(*night(AC), vent_day=False)]
    days = pl.DataFrame(made, infer_schema_length=None).with_columns(
        patient_id=pl.lit("P1"), day_status=pl.when("is_vent_day").then(pl.lit("vent_day")).otherwise(pl.lit("no_imv")))
    nodes = rules.consort_nodes(days, cohort_rules.day_box, P)
    doc = consort.diagram("sbt_days", "t", "S", [cohort_rules.day_box("vent_days", "v", days.filter("is_vent_day")), *nodes], {}, "v")
    by_id = {n["id"]: [x["n"] for x in n["lines"]] for n in doc["nodes"]}
    assert by_id["not_eligible"] == [2, 0, 0, 0, 1, 1, 0, 0]
    assert by_id["eligible"][0] == 2 and by_id["SBT_delivery_2min_primary"] == [1, 1, 0, 0]


@pytest.mark.parametrize("back_on_full, expected", [("2 08:01", 0), ("2 08:00", 1)])
def test_full_support_must_run_an_hour_without_a_break_before_the_switch(back_on_full, expected):
    """Study team, 2026-12-23. From 06:00 the support is neither full nor low; the switch is at 09:00."""
    out = result(*night(AC), ("2 06:00", NEITHER), (back_on_full, AC),
                 ("2 09:00", PS5), ("2 09:05", PS5))
    assert flags(out) == (expected, expected)
    assert out["SBT_delivery_2min_primary_failure"] == (None if expected else "not_from_high")
