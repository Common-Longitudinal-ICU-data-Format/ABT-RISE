"""Cohort rules on small made-up patients. No site data is read."""
import sys
from datetime import datetime
from pathlib import Path

import polars as pl
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "code"))
from helper import cohort as rules  # noqa: E402
from helper.params import load_params  # noqa: E402

P = load_params()
ZONE = "US/Eastern"


def t(day, hour=0, minute=0):
    return datetime(2020, 1, day, hour, minute)


def frame(rows, *time_columns):
    return pl.DataFrame(rows, infer_schema_length=None).with_columns(
        pl.col(*time_columns).cast(pl.Datetime("us")).dt.replace_time_zone(ZONE))


def hourly(start, stop, device, trach=0, patient="H1"):
    """One respiratory row per hour, start included, stop excluded."""
    times = pl.datetime_range(start, stop, "1h", closed="left", eager=True)
    return [{"hospitalization_id": patient, "recorded_dttm": x, "device_category": device,
             "tracheostomy": trach, "lpm_set": None} for x in times]


def resp_table(*parts):
    return frame([r for part in parts for r in part], "recorded_dttm").with_columns(pl.col("lpm_set").cast(pl.Float64))


def day_table(resp, icu_start, icu_end, p=P):
    members = frame([{"hospitalization_id": "H1", "patient_id": "P1", "admission_dttm": icu_start,
                      "first_icu_start": icu_start, "first_icu_end": icu_end}],
                    "admission_dttm", "first_icu_start", "first_icu_end")
    index = rules.index_episodes(rules.imv_episodes(resp, p), members, p)
    vent = rules.first_episode(index, resp, members, p).drop("admission_dttm", strict=False)
    return vent, rules.icu_days(members.join(vent, on="hospitalization_id"), resp, p)


def status(days):
    return days.sort("icu_day")["day_status"].to_list()


def test_midnight_admission_starts_on_day_two():
    resp = resp_table(hourly(t(1, 0), t(4, 12), "imv"), hourly(t(4, 12), t(5, 12), "nasal cannula"))
    _, days = day_table(resp, t(1, 0), t(5, 12))
    assert status(days) == ["arrived_late", "vent_day", "vent_day", "vent_day", "not_ventilated"]
    assert days.sort("icu_day")["vent_day"].to_list() == [None, 1, 2, 3, None]


def test_night_must_be_fully_ventilated():
    # Intubated 23:00 on day 1, extubated 03:00 on day 4: only day 3 is a whole night.
    resp = resp_table(hourly(t(1, 8), t(1, 23), "nasal cannula"), hourly(t(1, 23), t(4, 3), "imv"),
                      hourly(t(4, 3), t(5, 12), "nasal cannula"))
    _, days = day_table(resp, t(1, 8), t(5, 12))
    assert status(days) == ["arrived_late", "intubated_in_night", "vent_day", "extubated_in_night", "not_ventilated"]


def test_reintubation_is_not_counted_so_days_have_no_gap():
    resp = resp_table(hourly(t(1, 8), t(3, 12), "imv"), hourly(t(3, 12), t(4, 12), "nasal cannula"),
                      hourly(t(4, 12), t(6, 12), "imv"))
    vent, days = day_table(resp, t(1, 8), t(6, 12))
    assert vent["index_episode_num"].item() == 1
    assert status(days) == ["arrived_late", "vent_day", "vent_day", "not_ventilated", "other_episode", "other_episode"]


def test_tracheostomy_ends_the_first_ventilation():
    resp = resp_table(hourly(t(1, 8), t(3, 12), "imv"), hourly(t(3, 12), t(5, 12), "imv", trach=1))
    vent, days = day_table(resp, t(1, 8), t(5, 12))
    assert vent["extubation_flag"].item() == 0 and vent["extubation_target"].item() == "trach collar"
    assert status(days) == ["arrived_late", "vent_day", "vent_day", "after_trach", "after_trach"]
    line = {x["id"]: x["n"] for x in rules.vent_day_nodes(days)[1]["lines"]}
    assert line["after_trach"] == 2


def test_short_break_is_not_an_extubation():
    blip = [{"hospitalization_id": "H1", "recorded_dttm": t(2, 10, 5), "device_category": "nasal cannula",
             "tracheostomy": 0, "lpm_set": None}, {"hospitalization_id": "H1", "recorded_dttm": t(2, 10, 20),
             "device_category": "imv", "tracheostomy": 0, "lpm_set": None}]
    resp = resp_table(hourly(t(1, 8), t(4, 12), "imv"), blip)
    assert rules.imv_episodes(resp, P).height == 1


def test_a_gap_in_vent_days_stops_the_run():
    days = pl.DataFrame({"hospitalization_id": ["H1"] * 3, "icu_day": [2, 3, 4], "is_vent_day": [True, False, True]})
    with pytest.raises(ValueError, match="gap"):
        rules.check_consecutive(days)


def pick(*stays, imv):
    """Index ICU stay for stays [(in, out)] and IMV periods [(start, stop)]."""
    hosp = frame([{"hospitalization_id": "H1", "patient_id": "P1", "age_at_admission": 60,
                   "admission_dttm": t(1), "discharge_dttm": t(20)}], "admission_dttm", "discharge_dttm")
    adt = []
    for start, stop in stays:
        adt += [{"hospitalization_id": "H1", "location_category": "icu", "in_dttm": start, "out_dttm": stop},
                {"hospitalization_id": "H1", "location_category": "ward", "in_dttm": stop, "out_dttm": stop}]
    resp = resp_table(*[hourly(a, b, "imv") for a, b in imv])
    return rules.select_cohort(hosp, frame(adt, "in_dttm", "out_dttm"), resp, P, "TEST")


def test_index_icu_can_be_a_later_stay_if_it_holds_the_first_ventilation():
    members, _ = pick((t(1), t(3)), (t(5), t(9)), imv=[(t(6), t(8))])
    assert members["icu_rank"].to_list() == [2]


def test_first_ventilation_in_an_earlier_short_stay_is_excluded_and_shown():
    members, nodes = pick((t(1), t(1, 20)), (t(5), t(9)), imv=[(t(1, 2), t(1, 10)), (t(6), t(8))])
    assert members.height == 0
    lines = {x["id"]: x["n"] for n in nodes for x in n["lines"]}
    assert lines["earlier_imv"] == 1


def test_rules_can_be_switched_in_the_yaml():
    resp = resp_table(hourly(t(1, 8), t(1, 23), "nasal cannula"), hourly(t(1, 23), t(3, 12), "imv"))
    _, days = day_table(resp, t(1, 8), t(3, 12), P.replace(night_window__require_full_night_imv=False))
    assert status(days) == ["arrived_late", "vent_day", "vent_day"]


def test_medication_units_lists_every_incoming_unit():
    from helper.cohort_tables import medication_units
    meds = pl.DataFrame({
        "hospitalization_id": ["H1", "H1", "H2"], "med_category": ["vasopressin", "vasopressin", "propofol"],
        "med_dose_unit": ["units/min", "units/hour", None], "med_dose_unit_converted": ["u/min", "u/min", None],
        "_convert_status": ["success", "success", "original unit is missing"]})
    rows = {r["med_category"]: r for r in medication_units(meds, P).iter_rows(named=True)}
    assert rows["vasopressin"]["incoming_units"] == "units/hour; units/min"
    assert rows["vasopressin"]["target_unit"] == "u/min"
    assert rows["propofol"]["incoming_units"] == "(missing)" and rows["propofol"]["n_rows_not_converted"] == 1
    assert rows["milrinone"]["incoming_units"] == "not charted at site"
