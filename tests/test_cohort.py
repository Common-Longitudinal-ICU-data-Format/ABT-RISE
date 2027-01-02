"""Cohort rules on small made-up patients. No site data is read."""
from datetime import UTC, datetime, timedelta
from zoneinfo import ZoneInfo

import clifpy
import polars as pl
import pytest

from helper import cohort as rules
from helper.elements import site_wall_clock
from helper.params import load_params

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


DISCHARGE = t(20)


def follow(resp, stays, p=P, discharge=DISCHARGE, died=None, category="Home"):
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


@pytest.mark.parametrize("category, death, counts", [
    ("Hospice", None, 1), ("Expired", None, 1), ("Home", None, 0), ("Home", t(20), 0),
    ("Still Admitted", None, None), (None, None, None),
])
def test_died_or_discharged_to_hospice(category, death, counts):
    """Rule 10, the outcome of Analysis 5. Unclosed or missing dispositions have unknown discharge vital status."""
    row = frame([{"hospitalization_id": "H1", "intubation_time": t(3, 2), "discharge_dttm": t(3, 18),
                  "discharge_category": category, "death_dttm": death}], "intubation_time", "discharge_dttm", "death_dttm")
    out = rules.death_columns(row, P)
    assert out["died_or_hospice"].to_list() == [counts]
    if counts is None:
        assert out["death_in_hosp"].to_list() == [None]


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


@pytest.mark.parametrize("stop, last", [(t(4, 5), "vent_day"), (t(4, 4), "extubated_in_night"), (t(4, 2), "extubated_in_night")])
def test_a_vent_day_is_still_ventilated_at_the_end_of_the_night(stop, last):
    """Rule 6: an extubation at 04:00 belongs to the day before."""
    resp = resp_table(hourly(t(1, 8), stop, "imv"), hourly(stop, t(5, 12), "nasal cannula"))
    _, days = day_table(resp, t(1, 8), t(5, 12))
    assert status(days) == ["not_ventilated", "vent_day", "vent_day", last, "not_ventilated"]


@pytest.mark.parametrize("stop, last", [(t(4, 3), "vent_day"), (t(4, 2), "extubated_in_night")])
def test_five_ventilated_hours_are_enough_without_rule_6(stop, last):
    resp = resp_table(hourly(t(1, 8), stop, "imv"), hourly(stop, t(5, 12), "nasal cannula"))
    _, days = day_table(resp, t(1, 8), t(5, 12), P.replace(night_window__outcome_until_night_end=False))
    assert status(days)[3] == last


def test_ventilator_settings_charted_after_the_death_make_no_ventilator_day():
    """Died on day 4 at 04:00, charted on the ventilator until 06:00: the last ventilator day is day 3, which holds the death."""
    _, days = day_table(resp_table(hourly(t(1, 8), t(4, 6), "imv")), t(1, 8), t(4, 6), discharge=t(4, 4), category="Expired")
    assert days.filter(pl.col("day_status") == "vent_day")["icu_day_date"].max() == t(3).date()


def test_a_tube_charted_out_after_the_death_is_no_extubation():
    resp = resp_table(hourly(t(1, 8), t(4, 6), "imv"), hourly(t(4, 6), t(4, 8), "nasal cannula"))
    vent, _ = day_table(resp, t(1, 8), t(4, 8), discharge=t(4, 4), category="Expired")
    assert vent.select("extubation_time", "device_after_extubation", "extubation_target").row(0) == (None, None, "none")


def test_nights_outside_the_icu_count():
    # Ventilated in the ward from day 1, in the ICU only from day 3 to day 4.
    resp = resp_table(hourly(t(1, 8), t(6, 12), "imv"), hourly(t(6, 12), t(7), "nasal cannula"))
    _, days = day_table(resp, t(3, 8), t(4, 12), P.replace(cohort__extubation_in_icu=False))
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
    members, nodes, _ = follow(imv((t(2, 2), t(3, 12))), [(t(2, 8), icu_out)], P.replace(cohort__extubation_in_icu=False))
    assert members.height == kept
    lines = {x["id"]: x["n"] for n in nodes for x in n["lines"]}
    assert lines["short_icu_imv"] == 1 - kept


@pytest.mark.parametrize("after, icu_out, kept", [
    ("nasal cannula", t(3, 13), 1), ("nasal cannula", t(3, 10), 0),   # extubated at 12:00, in the ICU or after it
    ("trach collar", t(3, 10), 1), (None, t(3, 10), 1),               # tracheostomy, or ventilated until the discharge
])
def test_an_extubation_must_be_in_the_icu(after, icu_out, kept):
    """R13: the PI in the meeting of 2026-12-23."""
    resp = resp_table(hourly(t(2, 2), t(3, 12), "imv"), hourly(t(3, 12), t(3, 15), after) if after else [])
    members, nodes, _ = follow(resp, [(t(2), icu_out)], discharge=t(3, 18))
    assert members.height == kept
    lines = {x["id"]: x["n"] for n in nodes for x in n["lines"]}
    assert (lines["extubated_outside_icu"], lines["short_icu_imv"]) == (1 - kept, 0)


@pytest.mark.parametrize("device, flag, read_as", [
    ("other", 0, None), ("trach collar", 0, None), ("trach collar", 1, "trach collar"), ("nasal cannula", 0, "nasal cannula")])
def test_a_device_that_says_nothing_is_skipped(device, flag, read_as):
    """V2. Another patient has a charted tracheostomy, so the site uses the flag."""
    resp = resp_table(hourly(t(2), t(2, 1), device, trach=flag), hourly(t(2), t(2, 1), "imv", trach=1, patient="H2"))
    resp = resp.with_columns(device_name=pl.lit("name at the site"))
    out = rules.known_devices(resp, P).filter(pl.col("hospitalization_id") == "H1")
    assert out["device_category"].to_list() == [read_as]
    assert out["device_name"].to_list() == ["name at the site" if read_as else None]


def test_a_trach_collar_counts_from_the_first_flag_and_at_a_site_without_the_flag():
    before_and_after = resp_table(hourly(t(2), t(2, 1), "trach collar"), hourly(t(2, 1), t(2, 2), "imv", trach=1),
                                  hourly(t(2, 2), t(2, 3), "trach collar")).with_columns(device_name=pl.lit(None, pl.Utf8))
    assert rules.known_devices(before_and_after, P)["device_category"].to_list() == [None, "imv", "trach collar"]
    no_flag = before_and_after.with_columns(tracheostomy=pl.lit(None, pl.Boolean))
    assert rules.known_devices(no_flag, P)["device_category"].to_list() == ["trach collar", "imv", "trach collar"]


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
    (None, dict(discharge=t(3, 18), died=t(3, 17), category="Expired"), "died on ventilator", t(3, 18)),   # one time of death everywhere
    (None, dict(discharge=t(3, 18), died=t(3), category="Expired"), "died on ventilator", t(3, 18)),       # recorded as a date
    (None, dict(discharge=t(3, 18)), "discharged on ventilator", t(3, 18)),
    (None, dict(discharge=t(3, 18), died=t(12), category="Expired"), "died on ventilator", t(3, 18)),   # recorded nine days late
    (None, dict(discharge=t(9)), "end not charted", t(3, 11)),
    (None, dict(discharge=t(3, 18), died=t(4, 8)), "died on ventilator", t(4, 8)),                 # 14 h after a live discharge
    (None, dict(discharge=t(3, 18), died=t(2, 5)), "discharged on ventilator", t(3, 18)),          # 37 h before it: cannot be right
    (None, dict(discharge=t(3, 4), category="Expired"), "died on ventilator", t(3, 4)),            # still charted after the death
    ("nasal cannula", dict(discharge=t(3, 10), category="Expired"), "died on ventilator", t(3, 10)),   # tube out after it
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
    ({"now": [], "before": [(-24 * 366, 40.0)], "after": [(900, 80.0)]}, "prior_hosp_latest", 0.2),   # of any age (D-79)
    ({"now": [], "before": [], "after": [(900, 80.0), (950, 160.0)]}, "later_hosp_earliest", 0.1),    # only a later stay (D-79)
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
                   {"hospitalization_id": "after", "patient_id": "P1", "admission_dttm": t(18) + timedelta(days=30)},
                   {"hospitalization_id": "someone else", "patient_id": "P2", "admission_dttm": t(1)}], "admission_dttm")
    out, _ = convert_dose_units_by_med_category(
        med_df=meds, vitals_df=frame(rows, "recorded_dttm"), preferred_units={"norepinephrine": "mcg/kg/min"},
        weight_fallbacks=tuple(P("medications.weight_fallbacks")), hospitalization_df=stays, override=True)
    row = out.row(0, named=True)
    assert row["_weight_source"] == source
    if source:
        assert row["_convert_status"] == "success" and row["med_dose_converted"] == pytest.approx(dose)
    else:
        assert row["_convert_status"] != "success"



@pytest.mark.parametrize("sex", [None, "Unknown"])
def test_without_a_charted_sex_the_stand_in_weight_is_the_median_of_the_whole_site(sex):
    """D-80. Found by review: patients without a sex were a group of their own, here with a median of 40 kg."""
    from helper.cohort_tables import stand_in_weights
    stays = frame([{"hospitalization_id": h, "patient_id": h, "sex_category": s, "admission_dttm": t(1)}
                   for h, s in [("A", sex), ("B", "Female"), ("C", "Male"), ("D", sex)]], "admission_dttm")
    weights = frame([{"hospitalization_id": h, "recorded_dttm": t(2), "vital_category": "weight_kg", "vital_value": kg}
                     for h, kg in [("A", 40.0), ("B", 80.0), ("C", 100.0)]], "recorded_dttm")
    assert stand_in_weights(weights, stays, list("ABCD"), P)["vital_value"].to_list() == [80.0]


def test_a_patient_without_any_weight_gets_the_median_weight_of_the_cohort():
    """D-80: of the same sex, from the first weight of each hospitalization. The dose is converted and the row says so."""
    from clifpy.utils.unit_converter import convert_dose_units_by_med_category

    from helper.cohort_tables import STAND_IN, conversion_counts, name_stand_in_weights, stand_in_weights
    people = [("W1", "Female", [60.0, 65.0]), ("W2", "Female", [70.0]), ("W3", "Female", [100.0]), ("M1", "Male", [90.0]),
              ("W0", "Female", []), ("M0", "Male", []), ("X0", None, []), ("old", "Male", []), ("elsewhere", "Male", [40.0])]
    stays = frame([{"hospitalization_id": h, "patient_id": "the same man" if h in ("old", "elsewhere") else h,
                    "admission_dttm": t(2), "sex_category": sex} for h, sex, _ in people], "admission_dttm")
    weights = frame([{"hospitalization_id": h, "recorded_dttm": t(3, hour), "vital_category": "weight_kg", "vital_value": kg}
                     for h, _, charted in people for hour, kg in enumerate(charted)], "recorded_dttm")
    cohort_ids = [h for h, _, _ in people if h != "elsewhere"]

    stand_ins = stand_in_weights(weights, stays, cohort_ids, P)
    assert dict(stand_ins.select("hospitalization_id", "vital_value").iter_rows()) == {"W0": 70.0, "M0": 90.0, "X0": 80.0}
    assert stand_in_weights(weights, stays, cohort_ids, P.replace(medications__impute_missing_weight=False)).is_empty()

    meds = frame([{"hospitalization_id": h, "admin_dttm": t(4), "med_category": "norepinephrine", "med_dose": 9.0,
                   "med_dose_unit": "mcg/min"} for h in ("M0", "M1")], "admin_dttm")
    converted, _ = convert_dose_units_by_med_category(
        med_df=meds, vitals_df=pl.concat([weights, stand_ins]), preferred_units={"norepinephrine": "mcg/kg/min"},
        weight_fallbacks=tuple(P("medications.weight_fallbacks")), hospitalization_df=stays, override=True)
    rows = {r["hospitalization_id"]: r for r in name_stand_in_weights(converted, stand_ins).iter_rows(named=True)}
    assert rows["M0"]["_weight_source"] == STAND_IN and rows["M0"]["med_dose_converted"] == pytest.approx(0.1)
    assert rows["M1"]["_weight_source"] == "asof"
    counts = conversion_counts(name_stand_in_weights(converted, stand_ins)).row(0, named=True)
    assert counts["n_rows"] == 2 and counts["n_rows_median_weight"] == 1 and counts["n_hospitalizations_median_weight"] == 1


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


def test_a_flowsheet_value_of_a_few_patients_is_not_listed():
    from helper.cohort_tables import charting_matrix
    values = ["Yes"] * 10 + ["called the family"]
    rows = pl.DataFrame({"hospitalization_id": [f"H{i}" for i in range(11)], "recorded_dttm": [t(3)] * 11,
                         "assessment_category": ["sat_delivery_performed"] * 11, "categorical_value": values,
                         "numerical_value": [None] * 11, "text_value": [None] * 11},
                        schema_overrides={"numerical_value": pl.Float64, "text_value": pl.Utf8})
    out = charting_matrix(rows, P, "site").row(by_predicate=pl.col("assessment_category") == "sat_delivery_performed", named=True)
    assert out["raw_values"] == "Yes (10); [values in fewer than 10 hospitalizations] (1)"


@pytest.mark.parametrize("intubated, status_of_day", [((22, 30), "vent_day"), ((0, 30), "intubated_in_night")])
def test_a_summer_night_is_the_same_on_shifted_dates(intubated, status_of_day):
    """MIMIC. Intubated on 14 July at 22:30 (or on the 15th at 00:30), extubated on the 15th at 06:00.

    Read one hour early, 00:30 would fall on the 14th and the night would hold 22:00 to 05:00 of winter time.
    """
    def table(year, **columns):
        frame = pl.DataFrame({name: values if isinstance(values, list) else [values] for name, values in columns.items()})
        times = [name for name, kind in frame.schema.items() if kind == pl.Datetime("us")]
        # Python's own rules make the instants, not the helper under test
        utc = [pl.Series(name, [x.replace(tzinfo=ZoneInfo(ZONE)).astimezone(UTC) for x in frame[name]]) for name in times]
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


# -- impossible values (V6) --------------------------------------------------------
def test_impossible_values_become_blank_and_the_limits_themselves_stay(tmp_path):
    """Step 01 calls clifpy for this. Blank means not known: NaN would compare as a very high value in the SBT rules."""
    assert set(P("cleaning.clifpy_outlier_tables")) == {"respiratory_support", "vitals"}
    charted = {"fio2_set": [0.21, 1.0, 0.2, 40.0], "peep_set": [0.0, 30.0, -1.0, 50.0], "pressure_support_set": [0.0, 50.0, 8.0, 80.0]}
    vital = {"vital_category": ["spo2", "spo2", "spo2", "map"], "vital_value": [50.0, 100.0, 140.0, 900.0]}
    rows = {"hospitalization_id": ["H1"] * 4, "recorded_dttm": [t(1, h) for h in range(4)]}
    kept = {}
    for table, values in ((clifpy.RespiratorySupport, charted), (clifpy.Vitals, vital)):
        loaded = table(data=pl.DataFrame({**rows, **values}), output_directory=str(tmp_path))
        clifpy.apply_outlier_handling(loaded)
        kept.update(loaded.data.select(*values).to_dict(as_series=False))
    assert kept["fio2_set"] == [0.21, 1.0, None, None] and kept["peep_set"] == [0.0, 30.0, None, None]
    assert kept["pressure_support_set"] == [0.0, 50.0, 8.0, None] and kept["vital_value"] == [50.0, 100.0, None, None]
