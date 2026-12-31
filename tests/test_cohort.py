"""Cohort rules on small made-up patients. No site data is read."""
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path
from zoneinfo import ZoneInfo

import polars as pl
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "code"))
from helper import cohort as rules  # noqa: E402
from helper.elements import site_wall_clock  # noqa: E402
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


def follow(resp, stays, p=P, discharge=t(20), died=None, category="Home"):
    """Cohort rows, CONSORT nodes and index episode for one patient with ICU stays [(in, out)]."""
    adt = []
    for start, stop in stays:
        adt += [{"hospitalization_id": "H1", "location_category": "icu", "in_dttm": start, "out_dttm": stop},
                {"hospitalization_id": "H1", "location_category": "ward", "in_dttm": stop, "out_dttm": discharge}]
    adt = frame(adt, "in_dttm", "out_dttm")
    hosp = frame([{"hospitalization_id": "H1", "patient_id": "P1", "age_at_admission": 60, "admission_dttm": t(1),
                   "discharge_dttm": discharge, "discharge_category": category, "death_dttm": died}],
                 "admission_dttm", "discharge_dttm", "death_dttm")
    candidates, _ = rules.select_cohort(hosp, adt, resp, p, "TEST")
    index = rules.index_episodes(rules.imv_episodes(resp, p), candidates, p)
    members, nodes = rules.follow_ventilation(candidates, index, resp, adt, p)
    return members, nodes, index


@pytest.mark.parametrize("category, death, died", [
    ("Home", t(3, 20), 1), ("Home", t(3, 4), 1),      # within 24 h of the discharge, after or before it
    ("Home", t(4, 20), 0), ("Home", t(2, 10), 0),     # later than that, or days before a live discharge
    ("Home", t(3, 1), 0),                             # within 24 h, but before the intubation
    ("Expired", t(2, 10), 1), ("Expired", None, 1), ("Home", None, 0),
])
def test_in_hospital_death(category, death, died):
    """Intubated on day 3 at 02:00, discharged at 18:00."""
    row = frame([{"hospitalization_id": "H1", "intubation_time": t(3, 2), "discharge_dttm": t(3, 18),
                  "discharge_category": category, "death_dttm": death}], "intubation_time", "discharge_dttm", "death_dttm")
    assert rules.death_columns(row, P)["death_in_hosp"].to_list() == [died]


def day_table(resp, icu_start, icu_end, p=P, **stay):
    members, _, index = follow(resp, [(icu_start, icu_end)], p, **stay)
    vent = rules.first_episode(index, resp, members, p).drop("admission_dttm", strict=False)
    return vent, rules.icu_days(members.join(vent, on="hospitalization_id"), resp, p)


def status(days):
    return days.sort("icu_day")["day_status"].to_list()


def test_midnight_intubation_makes_a_vent_day_with_five_hours():
    resp = resp_table(hourly(t(1, 0), t(4, 12), "imv"), hourly(t(4, 12), t(5, 12), "nasal cannula"))
    _, days = day_table(resp, t(1, 0), t(5, 12))
    assert status(days) == ["vent_day", "vent_day", "vent_day", "vent_day", "not_ventilated"]


@pytest.mark.parametrize("start, first", [(t(2, 0), "vent_day"), (t(2, 1), "intubated_in_night")])
def test_five_ventilated_hours_after_intubation(start, first):
    resp = resp_table(hourly(t(1, 8), start, "nasal cannula"), hourly(start, t(3, 12), "imv"))
    _, days = day_table(resp, t(1, 8), t(5, 12), discharge=t(5, 12))
    assert status(days)[1] == first


@pytest.mark.parametrize("stop, last", [(t(4, 3), "vent_day"), (t(4, 2), "extubated_in_night")])
def test_five_ventilated_hours_before_extubation(stop, last):
    resp = resp_table(hourly(t(1, 8), stop, "imv"), hourly(stop, t(5, 12), "nasal cannula"))
    _, days = day_table(resp, t(1, 8), t(5, 12))
    assert status(days) == ["not_ventilated", "vent_day", "vent_day", last, "not_ventilated"]


def test_nights_outside_the_icu_count():
    # Ventilated in the ward from day 1, in the ICU only from day 3 to day 4.
    resp = resp_table(hourly(t(1, 8), t(6, 12), "imv"), hourly(t(6, 12), t(7), "nasal cannula"))
    _, days = day_table(resp, t(3, 8), t(4, 12))
    assert days.sort("icu_day")["icu_day"].to_list() == [-1, 0, 1, 2, 3, 4]
    assert status(days) == ["not_ventilated"] + ["vent_day"] * 5


def test_reintubation_is_not_counted_so_days_have_no_gap():
    resp = resp_table(hourly(t(1, 8), t(3, 12), "imv"), hourly(t(3, 12), t(4, 12), "nasal cannula"),
                      hourly(t(4, 12), t(6, 12), "imv"))
    vent, days = day_table(resp, t(1, 8), t(6, 12))
    assert vent["index_episode_num"].item() == 1
    assert status(days) == ["not_ventilated", "vent_day", "vent_day", "not_ventilated", "other_episode", "other_episode"]


def test_tracheostomy_ends_the_first_ventilation():
    resp = resp_table(hourly(t(1, 8), t(3, 12), "imv"), hourly(t(3, 12), t(5, 12), "imv", trach=1))
    vent, days = day_table(resp, t(1, 8), t(5, 12))
    assert vent["extubation_flag"].item() == 0 and vent["extubation_target"].item() == "trach collar"
    assert status(days) == ["not_ventilated", "vent_day", "vent_day", "after_trach", "after_trach"]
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


def imv(*periods):
    """IMV periods [(start, stop)], each followed by one nasal cannula row an hour long."""
    return resp_table(*[part for a, b in periods for part in (hourly(a, b, "imv"), hourly(b, b.replace(minute=59), "nasal cannula"))])


@pytest.mark.parametrize("icu_out, kept", [(t(2, 14), 1), (t(2, 13), 0)])
def test_six_continuous_icu_hours_between_intubation_and_outcome(icu_out, kept):
    members, nodes, _ = follow(imv((t(2, 2), t(3, 12))), [(t(2, 8), icu_out)])
    assert members.height == kept
    lines = {x["id"]: x["n"] for n in nodes for x in n["lines"]}
    assert lines["short_icu_imv"] == 1 - kept


def test_two_short_icu_stays_do_not_add_up():
    members, _, _ = follow(imv((t(2, 2), t(3, 12))), [(t(2, 8), t(2, 12)), (t(2, 20), t(3))])
    assert members.height == 0


def test_index_icu_is_the_first_stay_with_six_hours_of_the_ventilation():
    members, _, _ = follow(imv((t(2, 2), t(4, 12))), [(t(2, 8), t(2, 12)), (t(3), t(5))])
    assert members["icu_rank"].to_list() == [2]
    assert members["icu_hours_ventilated"].item() == 36 and members["imv_hours_outside_icu"].item() == 58 - 40
    assert members["intubation_location"].item() is None and members["imv_outcome_in_icu"].item() == 1


def test_a_second_ventilation_does_not_replace_a_short_first_one():
    members, _, _ = follow(imv((t(1, 2), t(1, 5)), (t(6), t(8))), [(t(1), t(1, 20)), (t(5), t(9))])
    assert members.height == 0


@pytest.mark.parametrize("after, stay, outcome, when", [
    ("nasal cannula", {}, "extubated", t(3, 12)),
    ("trach collar", {}, "tracheostomy", t(3, 12)),
    (None, dict(discharge=t(3, 18), died=t(3, 17), category="Expired"), "died on ventilator", t(3, 17)),
    (None, dict(discharge=t(3, 18), died=t(3), category="Expired"), "died on ventilator", t(3, 11)),
    (None, dict(discharge=t(3, 18)), "discharged on ventilator", t(3, 18)),
    (None, dict(discharge=t(9)), "end not charted", t(3, 11)),
    (None, dict(discharge=t(3, 18), died=t(4, 8)), "died on ventilator", t(4, 8)),                 # 14 h after a live discharge
    (None, dict(discharge=t(3, 18), died=t(2, 5)), "discharged on ventilator", t(3, 18)),          # 37 h before it: cannot be right
])
def test_outcome_of_the_ventilation(after, stay, outcome, when):
    parts = [hourly(t(2, 2), t(3, 12), "imv")] + ([hourly(t(3, 12), t(3, 15), after)] if after else [])
    members, _, _ = follow(resp_table(*parts), [(t(2), t(3, 18))], **stay)
    assert members["imv_outcome"].item() == outcome
    assert members["imv_outcome_time"].item().replace(tzinfo=None) == when


@pytest.mark.parametrize("after, count", [
    ([], 1),
    ([hourly(t(5), t(8), "trach collar", trach=1)], 1),                                              # off the ventilator
    ([hourly(t(5), t(8), "imv", trach=1)], 1),                                                       # same ventilation goes on
    ([hourly(t(5), t(6), "trach collar", trach=1), hourly(t(6), t(8), "imv", trach=1)], 2),          # back on the ventilator
    ([hourly(t(5), t(6), "nasal cannula"), hourly(t(6), t(8), "imv")], 2),                           # reintubated
])
def test_going_back_on_the_ventilator_counts_also_after_a_tracheostomy(after, count):
    resp = resp_table(hourly(t(2), t(5), "imv"), *after)
    assert rules.count_episodes(resp, P, "n")["n"].item() == count


@pytest.mark.parametrize("weights, source, dose", [
    ({"now": [(-30, 50.0), (-2, 80.0), (3, 90.0)], "before": [(-900, 40.0)]}, "asof", 0.1),           # latest before the dose
    ({"now": [(3, 100.0), (9, 50.0)], "before": [(-900, 40.0)]}, "same_hosp_earliest", 0.08),         # charted after the dose
    ({"now": [], "before": [(-2000, 50.0), (-900, 40.0)]}, "prior_hosp_latest", 0.2),                 # earlier stay, latest one
    ({"now": [], "before": [(-24 * 366, 40.0)]}, None, None),                                         # more than a year old
    ({"now": [], "before": []}, None, None),
])
def test_weight_for_the_dose_conversion(weights, source, dose):
    """P9: 8 mcg/min of norepinephrine; the settings in the YAML, used by clifpy."""
    from clifpy.utils.unit_converter import convert_dose_units_by_med_category
    given = t(20)
    rows = [{"hospitalization_id": stay, "recorded_dttm": given + timedelta(hours=h), "vital_category": "weight_kg", "vital_value": kg}
            for stay, charted in weights.items() for h, kg in charted]
    rows.append({"hospitalization_id": "someone else", "recorded_dttm": given, "vital_category": "weight_kg", "vital_value": 200.0})
    meds = frame([{"hospitalization_id": "now", "admin_dttm": given, "med_category": "norepinephrine", "med_dose": 8.0,
                   "med_dose_unit": "mcg/min"}], "admin_dttm")
    stays = frame([{"hospitalization_id": "now", "patient_id": "P1", "admission_dttm": t(18)},
                   {"hospitalization_id": "before", "patient_id": "P1", "admission_dttm": t(1) - timedelta(days=400)},
                   {"hospitalization_id": "someone else", "patient_id": "P2", "admission_dttm": t(1)}], "admission_dttm")
    out, _ = convert_dose_units_by_med_category(
        med_df=meds, vitals_df=frame(rows, "recorded_dttm"), preferred_units={"norepinephrine": "mcg/kg/min"},
        weight_fallbacks=tuple(P("medications.weight_fallbacks")), hospitalization_df=stays,
        weight_max_staleness_days=P("medications.weight_max_age_days"), override=True)
    row = out.row(0, named=True)
    assert row["_weight_source"] == source
    if source:
        assert row["_convert_status"] == "success" and row["med_dose_converted"] == pytest.approx(dose)
    else:
        assert row["_convert_status"] != "success"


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


@pytest.mark.parametrize("intubated, status_of_day", [((22, 30), "vent_day"), ((0, 30), "intubated_in_night")])
def test_a_summer_night_is_the_same_on_shifted_dates(intubated, status_of_day):
    """MIMIC. Intubated on 14 July at 22:30 (or on the 15th at 00:30), extubated on the 15th at 06:00.

    Read one hour early, 00:30 would fall on the 14th and the night would hold 22:00 to 05:00 of winter time.
    """
    def table(year, **columns):
        frame = pl.DataFrame({name: values if isinstance(values, list) else [values] for name, values in columns.items()})
        times = [name for name, kind in frame.schema.items() if kind == pl.Datetime("us")]
        # Python's own rules make the instants, not the helper under test
        utc = [pl.Series(name, [x.replace(tzinfo=ZoneInfo(ZONE)).astimezone(timezone.utc) for x in frame[name]]) for name in times]
        return frame.with_columns(x.cast(pl.Datetime("us", "UTC")).dt.convert_time_zone(ZONE) for x in utc)

    seen = []
    for year in (2025, 2150):
        start = datetime(year, 7, 14 if intubated[0] == 22 else 15, *intubated)
        stop = datetime(year, 7, 15, 6)
        cohort = table(year, hospitalization_id="H1", patient_id="P1", first_icu_start=start, first_icu_end=stop,
                       intubation_time=start, extubation_time=stop, imv_outcome_time=stop)
        cohort = cohort.with_columns(trach_transition_time=pl.lit(None, pl.Datetime("us", ZONE)))
        charted = pl.datetime_range(start, stop, "30m", closed="left", eager=True).to_list()
        resp = table(year, hospitalization_id=["H1"] * len(charted), recorded_dttm=charted, device_category=["imv"] * len(charted))
        days = rules.icu_days(cohort, resp, P)
        assert days.filter(pl.col("icu_day_date").dt.day() == 15)["day_status"].to_list() == [status_of_day]
        local = site_wall_clock(days)
        assert [(x.hour, x.minute) for x in local["night_start"]] == [(22, 0)] * days.height
        seen.append(days.select("icu_day", "day_status", "vent_day", pl.col("icu_day_date").dt.strftime("%m-%d")))
    assert seen[0].equals(seen[1])
