"""File 1 and File 2 rules on small made-up patients. No site data is read."""
import sys
from datetime import date, datetime, timedelta
from pathlib import Path

import polars as pl
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "code"))
from helper import analysis_files as rules  # noqa: E402
from helper.params import load_params  # noqa: E402

P = load_params()
INTUBATION = datetime(2020, 1, 1, 12)
PRIOR = ["propofol", "lorazepam", "midazolam", "fentanyl", "morphine", "hydromorphone", "bzd", "opioid", "nmb"]


def sat_day(hosp="H1", day=1, vent=True, eligible=True, primary=None, modified=None, outcome=0, **extra):
    row = {"hospitalization_id": hosp, "hosp_id_icu_day": f"{hosp}_{day}", "is_vent_day": vent,
           "vent_day": day if vent else None, "icu_day": day, "icu_day_date": date(2020, 1, day),
           "is_eligible": eligible if vent else None, "SAT_primary_delivery": primary, "SAT_modified_delivery": modified,
           "sat_ground_truth": 0, "sat_delivery_pass_fail_count": 0, "outcome": outcome,
           "sofa_prior": 3, "fio2_prior": 0.4, "peep_prior": 5.0, "nee_prior": None,
           **{f"sat_{f}_raw": None for f in rules.FIELDS}, **{f"{d}_prior": None for d in PRIOR},
           **{c: None for c in rules.AWAKENING}}
    return {**row, **extra}


def sbt_day(hosp="H1", day=1, eligible=True, done=None, at=None, **extra):
    return {"hosp_id_icu_day": f"{hosp}_{day}", "hospitalization_id": hosp, "is_eligible": eligible,
            "eligible_time": at, "SBT_delivery_2min_primary": done, "SBT_delivery_5min_secondary": done,
            "sbt_ground_truth": 0, "sbt_delivery_pass_fail_count": 0, **{f"sbt_{f}_raw": None for f in rules.FIELDS}, **extra}


def frame(rows):
    return pl.DataFrame(rows, infer_schema_length=None)


def cohort(*hosps, **extra):
    base = {"hospital_id": "A", "hospital_type": "academic", "location_type": "medical_icu", "intubation_time": INTUBATION,
            "index_episode_num": 1, "age_at_admission": 60, "sex_category": "Female", "cci_score": 2,
            "mv_count_in_whole_hospitalization": 1, "mv_count_in_index_icu_stay": 1, "first_icu_los_hours": 72.0,
            "death_flag": 0, "days_to_death": None, "extubation_flag": 1, "time_to_extubation": 3.4, "death_in_hosp": 0,
            "discharge_category": "home", "extubation_method": "device", "intubation_left_censored": 0,
            "extubation_target": "none", "extubation_confidence_tier": "A"}
    return frame([{**base, "hospitalization_id": h, **extra.get(h, {})} for h in hosps])


def build(sat_rows, sbt_rows, hosps=("H1",), first=None, ventilated=4, p=P, **extra):
    sat, co = frame(sat_rows), cohort(*hosps, **extra)
    sbt = frame(sbt_rows).with_columns(pl.col("eligible_time").cast(pl.Datetime("us")))
    f1 = rules.file1(sat, sbt, co)
    first = first if first is not None else pl.DataFrame(
        {"hospitalization_id": list(hosps), **{c: [None] * len(hosps) for c in
                                                ("SOFA_24h", "FiO2_24h", "PEEP_24h", "vaso_24h", "sedation_24h")}})
    days = pl.DataFrame({"hospitalization_id": list(hosps), "_ventilated_days": [ventilated] * len(hosps)}, schema_overrides={"_ventilated_days": pl.Int32})
    return f1, rules.file2(f1, co, sat, sbt, first, days, p)


# -- File 1 --------------------------------------------------------------------
def test_only_ventilator_days_and_zero_when_not_eligible():
    f1, _ = build([sat_day(day=1, eligible=False), sat_day(day=2, primary=1, modified=1), sat_day(day=3, vent=False)],
                  [sbt_day(day=1, eligible=False), sbt_day(day=2, done=0), sbt_day(day=3, eligible=False)])
    assert f1["vent_day"].to_list() == [1, 2]
    assert f1["SAT_delivered_primary"].to_list() == [0, 1] and f1["SBT_delivered_2min"].to_list() == [0, 0]
    assert f1["SAT_eligible"].to_list() == [0, 1] and f1["SBT_eligible"].to_list() == [0, 1]


@pytest.mark.parametrize("outcome, extubated", [(0, 0), (2, 1), (3, 0)])
def test_extubated_follows_the_day_outcome(outcome, extubated):
    """1.18: death (3) outranks extubation (2) on the same day."""
    f1, _ = build([sat_day(outcome=outcome)], [sbt_day()])
    assert f1["extubated"].item() == extubated


@pytest.mark.parametrize("given, sedation", [({}, 0), ({"nmb_prior": True}, 1), ({"opioid_prior": True}, 1),
                                             ({"propofol_prior": False}, 0)])
def test_sedation_prior_includes_paralytics(given, sedation):
    f1, _ = build([sat_day(**given)], [sbt_day()])
    assert f1["sedation_prior"].item() == sedation
    assert f1["nmb_prior_flag"].item() == int(given.get("nmb_prior", False))


def test_flowsheet_documented():
    f1, _ = build([sat_day(sat_screen_pass_fail_raw="pass")], [sbt_day()])
    assert (f1["flowsheet_SAT_documented"].item(), f1["flowsheet_SBT_documented"].item()) == ("yes", "missing")


def test_rolling_proportion_uses_only_earlier_days():
    """1.26: delivered / eligible over the days before; 0 before the first eligible day."""
    sat = [sat_day(day=1, primary=1, modified=1), sat_day(day=2, eligible=False), sat_day(day=3, primary=0, modified=0),
           sat_day(day=4, primary=1, modified=1)]
    f1, _ = build(sat, [sbt_day(day=d, eligible=False) for d in range(1, 5)])
    assert f1["SAT_prop_primary"].to_list() == [0.0, 1.0, 1.0, 0.5]
    assert f1["SBT_prop_2min"].to_list() == [0.0] * 4


# -- File 2 --------------------------------------------------------------------
def test_every_hospitalization_and_zero_when_never_eligible():
    sat = [sat_day("H1", 1, primary=1, modified=1), sat_day("H1", 2, primary=0, modified=1), sat_day("H2", 1, vent=False)]
    sbt = [sbt_day("H1", 1, eligible=False), sbt_day("H1", 2, eligible=False), sbt_day("H2", 1, eligible=False)]
    _, f2 = build(sat, sbt, hosps=("H1", "H2"))
    h1, h2 = f2.row(0, named=True), f2.row(1, named=True)
    assert (h1["SAT_prop_final_primary"], h1["SAT_prop_final_modified"], h1["SBT_prop_final_2min"]) == (0.5, 1.0, 0.0)
    assert (h1["n_vent_days"], h2["n_vent_days"], h2["SAT_prop_final_primary"], h2["SOFA_mean"]) == (2, 0, 0.0, None)


@pytest.mark.parametrize("extra, vfd", [
    ({}, 24),                                                     # 28 - 4 calendar days on the ventilator
    ({"death_flag": 1, "days_to_death": 10.0}, 0),
    ({"extubation_flag": 0, "time_to_extubation": None}, 0),
    ({"time_to_extubation": 28.5}, 0),
])
def test_ventilator_free_days(extra, vfd):
    _, f2 = build([sat_day()], [sbt_day()], H1=extra)
    assert f2["VFD_28"].item() == vfd


D = datetime


@pytest.mark.parametrize("episodes, last_imv, discharge, days", [
    ([(D(2020, 1, 1, 12), D(2020, 1, 4, 9))], D(2020, 1, 4, 8), D(2020, 1, 9), 4),       # 1 to 4 January
    ([(D(2020, 1, 1, 12), D(2020, 1, 1, 20))], D(2020, 1, 1, 19), D(2020, 1, 9), 1),     # same day
    ([(D(2020, 1, 1, 12), D(2020, 1, 4, 0, 5))], D(2020, 1, 4), D(2020, 1, 9), 4),       # five minutes after midnight count
    ([(D(2020, 1, 1, 12), D(2020, 1, 2, 9)), (D(2020, 1, 2, 20), D(2020, 1, 3, 9)),      # reintubated twice; 2 January counts once
      (D(2020, 1, 10, 9), D(2020, 1, 11, 9))], D(2020, 1, 11, 8), D(2020, 1, 20), 5),
    ([(D(2020, 1, 1, 12), D(2020, 1, 2, 9)), (D(2020, 1, 27, 9), D(2020, 2, 5))], D(2020, 2, 4), D(2020, 2, 9), 4),  # stops at day 28
    ([(D(2020, 1, 1, 12), D(2020, 1, 2, 9)), (D(2020, 3, 1), D(2020, 3, 5))], D(2020, 3, 4), D(2020, 3, 9), 2),      # after day 28
    ([(D(2019, 12, 28), D(2019, 12, 30)), (D(2020, 1, 1, 12), D(2020, 1, 2, 9))], D(2020, 1, 2, 8), D(2020, 1, 9), 2),  # before the followed one
    ([(D(2020, 1, 1, 12), D(2020, 1, 2, 9)), (D(2020, 1, 5), None)], D(2020, 1, 6, 9), D(2020, 1, 20), 4),          # end not charted
    ([(D(2020, 1, 1, 12), D(2020, 1, 2, 9)), (D(2020, 1, 5), None)], D(2020, 1, 6, 9), D(2020, 1, 6, 12), 26),      # left on the ventilator
])
def test_calendar_days_on_the_ventilator(episodes, last_imv, discharge, days):
    """DEV-15."""
    when = pl.Datetime("us")
    ep = pl.DataFrame([("H1", a, b) for a, b in episodes], orient="row",
                      schema={"hospitalization_id": pl.Utf8, "episode_start": when, "episode_end": when})
    last = pl.DataFrame({"hospitalization_id": ["H1"], "_last_imv": [last_imv]})
    who = pl.DataFrame({"hospitalization_id": ["H1"], "intubation_time": [INTUBATION], "discharge_dttm": [discharge]})
    assert rules.ventilated_days(ep, last, who, P)["_ventilated_days"].item() == days


def test_ventilator_free_days_horizon_from_the_yaml():
    _, f2 = build([sat_day()], [sbt_day()], p=P.replace(analysis_files__vfd_days=60))
    assert f2["VFD_28"].item() == 56


def test_hours_to_first_sbt_eligibility():
    sbt = [sbt_day(day=1, at=INTUBATION + timedelta(hours=15, minutes=30)), sbt_day(day=2, at=INTUBATION + timedelta(hours=40))]
    _, f2 = build([sat_day(day=1), sat_day(day=2)], sbt)
    assert f2["hours_to_first_SBT_elig"].item() == 15.5


def test_site_flowsheet_ignores_screening_fields():
    sat = [sat_day(sat_screen_pass_fail_raw="pass")]
    _, f2 = build(sat, [sbt_day(sbt_delivery_performed_raw="yes")])
    assert (f2["site_has_flowsheet_sat"].item(), f2["site_has_flowsheet_sbt"].item()) == (False, True)


def test_cohort_columns_renamed():
    _, f2 = build([sat_day()], [sbt_day()])
    row = f2.row(0, named=True)
    assert (row["age"], row["sex"], row["CCI"], row["ICU_LOS"], row["intubation_dttm"]) == (60, "Female", 2, 3.0, INTUBATION)


# -- first 24 hours -------------------------------------------------------------------------
def test_first_hours_window():
    """2.19: from intubation up to, but not including, 24 h later."""
    drugs = P("medications.sedatives") + P("medications.opioids") + ["max_paralytics"]

    def row(hours, fio2, nee=None, paralytic=None):
        return {"hospitalization_id": "H1", "recorded_dttm": INTUBATION + timedelta(hours=hours), "fio2_set": fio2,
                "peep_set": 5.0, "nee": nee, **{d: None for d in drugs}, "max_paralytics": paralytic}

    wide = frame([row(-1, 1.0, nee=0.3, paralytic=1.0), row(0, 0.4), row(10, 0.6), row(24, 1.0, nee=0.1)])
    out = rules.first_hours(wide, cohort("H1"), P).row(0, named=True)
    assert (out["FiO2_24h"], out["PEEP_24h"], out["vaso_24h"], out["sedation_24h"]) == (0.5, 5.0, 0, 0)
    wide = frame([row(0, 0.4), row(2, 0.4, nee=0.05, paralytic=0.1)])
    out = rules.first_hours(wide, cohort("H1"), P).row(0, named=True)
    assert (out["vaso_24h"], out["sedation_24h"]) == (1, 1)
