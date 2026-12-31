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
PRIOR = ["propofol", "lorazepam", "midazolam", "ketamine", "dexmedetomidine", "fentanyl", "morphine", "hydromorphone", "bzd", "opioid", "nmb"]


def sat_day(hosp="H1", day=1, vent=True, eligible=True, primary=None, modified=None, outcome=0, **extra):
    row = {"hospitalization_id": hosp, "hosp_id_icu_day": f"{hosp}_{day}", "is_vent_day": vent,
           "vent_day": day if vent else None, "icu_day": day, "icu_day_date": date(2020, 1, day),
           "eligible_time": INTUBATION + timedelta(days=day-1) if eligible and vent else None,
           "SAT_primary_delivery_time": INTUBATION if primary else None,
           "SAT_modified_delivery_time": INTUBATION if modified else None,
           "is_eligible": eligible if vent else None, "SAT_primary_delivery": primary, "SAT_modified_delivery": modified,
           "sat_ground_truth": 0, "sat_delivery_pass_fail_count": 0, "sat_delivery_count": 0, "sat_screen_done": 0,
           "outcome": outcome, "extubation_day": outcome == 2,
           "sofa_prior": 3, "fio2_prior": 0.4, "peep_prior": 5.0, "nee_prior": None, "nee_unknown_prior": False, "vaso_prior": False,
           **{f"sat_{f}_raw": None for f in rules.FIELDS}, **{f"{d}_prior": None for d in PRIOR},
           **{c: None for c in rules.AWAKENING}}
    return {**row, **extra}


def sbt_day(hosp="H1", day=1, eligible=True, done=None, at=None, **extra):
    return {"hosp_id_icu_day": f"{hosp}_{day}", "hospitalization_id": hosp, "is_eligible": eligible,
            "eligible_time": at, "SBT_delivery_2min_primary_time": at if done else None,
            "SBT_delivery_5min_secondary_time": at if done else None, "SBT_delivery_2min_primary": done, "SBT_delivery_5min_secondary": done,
            "sbt_ground_truth": 0, "sbt_delivery_pass_fail_count": 0, "sbt_delivery_count": 0, "sbt_screen_done": 0, **{f"sbt_{f}_raw": None for f in rules.FIELDS}, **extra}


def frame(rows):
    return pl.DataFrame(rows, infer_schema_length=None)


def cohort(*hosps, **extra):
    base = {"hospital_id": "A", "hospital_type": "academic", "location_type": "medical_icu", "intubation_time": INTUBATION,
            "imv_outcome_time": INTUBATION + timedelta(days=3.4), "index_episode_num": 1, "age_at_admission": 60, "sex_category": "Female", "cci_score": 2,
            "mv_count_in_whole_hospitalization": 1, "mv_count_in_index_icu_stay": 1, "first_icu_los_hours": 72.0,
            "death_flag": 0, "days_to_death": None, "extubation_flag": 1, "time_to_extubation": 3.4, "death_in_hosp": 0,
            "discharge_category": "Home", "admission_dttm": INTUBATION, "death_dttm": None,
            "discharge_dttm": INTUBATION + timedelta(days=32), "extubation_method": "device", "intubation_left_censored": 0,
            "extubation_target": "none", "extubation_confidence_tier": "A"}
    return frame([{**base, "hospitalization_id": h, **extra.get(h, {})} for h in hosps])


def build(sat_rows, sbt_rows, hosps=("H1",), first=None, p=P, **extra):
    sat, co = frame(sat_rows), cohort(*hosps, **extra)
    sbt = frame(sbt_rows).with_columns(pl.col("eligible_time").cast(pl.Datetime("us")))
    f1 = rules.file1(sat, sbt, co, p)
    first = first if first is not None else pl.DataFrame(
        {"hospitalization_id": list(hosps), **{c: [None] * len(hosps) for c in
                                                ("SOFA_24h", "FiO2_24h", "PEEP_24h", "vaso_24h", "sedation_24h")}})
    episodes = co.select("hospitalization_id", pl.col("intubation_time").alias("episode_start"),
                         (pl.col("intubation_time") + pl.duration(hours=81, minutes=36)).alias("episode_end"))
    days, _ = rules.outcomes(episodes, co, p)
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


def test_day_flags_beyond_the_excel():
    """Extubated at 06:00 and dead at 21:00: 1.18 is 0, the extubation day is 1. Other flags pass through."""
    f1, f2 = build([sat_day(outcome=3, extubation_day=True, vaso_prior=True, sat_screen_done=1, sat_delivery_count=2)], [sbt_day()])
    row = f1.row(0, named=True)
    assert (row["extubated"], row["extubation_day"], row["vaso_prior"]) == (0, 1, 1)
    assert (row["sat_screen_done"], row["sat_delivery_count"], row["sbt_delivery_count"]) == (1, 2, 0)
    assert f2["vaso_mean"].item() == 1.0


@pytest.mark.parametrize("given, sedation", [({}, 0), ({"nmb_prior": True}, 1), ({"opioid_prior": True}, 1),
                                             ({"ketamine_prior": True}, 1), ({"dexmedetomidine_prior": True}, 1),
                                             ({"propofol_prior": False}, 0)])
def test_sedation_prior_counts_every_sedative_and_the_paralytics(given, sedation):
    f1, _ = build([sat_day(**given)], [sbt_day()])
    assert f1["sedation_prior"].item() == sedation
    assert f1["nmb_prior_flag"].item() == int(given.get("nmb_prior", False))


def test_sedation_prior_follows_the_sedative_list():
    """DEV-17 has a switch back: dexmedetomidine may run during an SAT, and step 03 then writes no column for it."""
    allowed = P.replace(medications__sedatives=["propofol", "lorazepam", "midazolam", "ketamine"],
                        medications__allowed_during_sat=["dexmedetomidine"])
    day = sat_day(ketamine_prior=True)
    del day["dexmedetomidine_prior"]
    f1, _ = build([day], [sbt_day()], p=allowed)
    assert f1["sedation_prior"].item() == 1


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


def test_file2_survival_and_opportunity():
    _, f2 = build([sat_day(eligible=False)], [sbt_day(at=INTUBATION)], H1={"death_flag": 1, "days_to_death": 30.0})
    assert f2["VFD_28"].item() == 24.6
    assert f2["SAT_eligible_28d"].item() == 0
    assert f2["SBT_eligible_28d"].item() == 1
    assert f2["death_28d"].item() == 0


def at(hours):
    return INTUBATION + timedelta(hours=hours) if hours is not None else None


def score(runs, discharge=720, category="Home", death=None):
    ep = pl.DataFrame([("H1", at(a), at(b)) for a, b in runs], orient="row",
                      schema={"hospitalization_id": pl.String, "episode_start": pl.Datetime, "episode_end": pl.Datetime})
    who = cohort("H1", H1=dict(discharge_dttm=at(discharge), discharge_category=category, death_dttm=at(death)))
    out, states = rules.outcomes(ep, who, P)
    return out.row(0, named=True), states


@pytest.mark.parametrize("runs, expected", [
    ([(0, 120)], 23), ([(0, 120), (240, 360)], 13), ([(0, 24), (624, 744)], 0),
    ([(0, 624)], 2), ([(0, 624 + 1/60)], 0), ([(0, 648)], 0),
    ([(0, 60), (672, None)], 0), ([(0, 60), (672.1, None)], 25.5),
    ([(0, 60), (90, None)], 0), ([(0, None)], 0), ([(0, 12)], 27.5),
])
def test_final_liberation(runs, expected):
    row, _ = score(runs)
    assert row["VFD_28"] == expected
    assert row["liberation_event"] == ("extubated" if expected else "censored")
    assert row["liberation_time"] == pytest.approx(28 - expected)


@pytest.mark.parametrize("hours, expected", [(129.6, 0), (672, 0), (672.01, 23), (720, 23)])
def test_expired_disposition_even_without_linked_time(hours, expected):
    row, states = score([(0, 120)], hours, "Expired")
    assert (row["VFD_28"], row["death_28d"]) == (expected, int(hours <= 672))
    assert row["liberation_event"] == ("died" if hours <= 672 else "extubated")
    assert row["liberation_time"] == pytest.approx(hours/24 if hours <= 672 else 5)
    assert states["event"].to_list() == ["off", "dead" if hours <= 672 else "censored"]


def test_discharge_followup_and_linkage():
    row, _ = score([(0, 120)], 121, "Hospice", 155)
    assert row["vfd_incomplete"] and row["VFD_28"] == 23
    assert row["VFD_28_linked"] == 0 and row["death_28d_linked"] == 1
    assert score([(0, 120)], 119)[0]["VFD_28"] == 0
    assert score([(0, 120)], 121, None)[0]["VFD_28"] is None
    assert score([(0, 120)], 121, "Home", 720)[0]["VFD_28_linked"] == 23


@pytest.mark.parametrize("category, death, died, conflict", [
    ("Home", 121 + 12, 1, False),        # recorded death soon after a live discharge
    ("Home", 121 - 12, 1, False),        # a few hours before it: inside the 24 h window, a clock difference
    ("Home", -5, 0, True),               # recorded before intubation: the record is wrong, the discharge stands
    ("Home", 60, 0, True),               # days before a live discharge: the same
    ("Expired", 121 + 6, 1, False),      # a few hours after the expired discharge: the time-zone error of C3
    ("Expired", 121 + 300, 1, True),     # far from the expired discharge: died in hospital, at the discharge
    ("Expired", None, 1, False),
    ("Home", None, 0, False),
])
def test_two_death_sources_are_combined_and_nobody_is_dropped(category, death, died, conflict):
    """Discharged 121 h after intubation, extubated at 120 h."""
    row = score([(0, 120)], 121, category, death)[0]
    assert (row["death_28d_linked"], row["death_time_conflict"]) == (died, conflict)
    assert row["VFD_28_linked"] is not None


def test_the_day_of_the_linked_death():
    """Discharged 120 h after intubation. The day is that of the death which counts, also after day 28."""
    def day(category, death):
        return score([(0, 96)], 120, category, death)[0]["days_to_death_linked"]
    assert day("Expired", 60) == 5 and day("Expired", None) == 5     # the expired discharge is the death
    assert day("Home", 144) == 6 and day("Home", 720) == 30
    assert day("Home", 60) is None and day("Home", None) is None     # a wrong record, and no record


@pytest.mark.parametrize("death, died", [(-1, 0), (1, 1)])
def test_a_recorded_death_before_the_intubation_is_a_wrong_record(death, died):
    """Discharged alive 20 h after intubation, so the 24 h window alone would accept the first one."""
    row = score([(0, 12)], 20, "Home", death)[0]
    assert (row["death_28d_linked"], row["death_time_conflict"]) == (died, not died)
    row = score([(0, 12)], 20, "Expired", death)[0]         # the expired discharge is the death either way
    assert (row["death_28d_linked"], row["death_time_conflict"]) == (1, not died)


def test_the_linked_days_keep_their_exact_value():
    """2 days, 23 hours and 59 minutes free: the count model must read 2 complete days, not 3."""
    row = score([(0, 600 + 1/60)])[0]
    assert row["VFD_28"] == 3.0
    assert row["VFD_28_linked"] == pytest.approx(3 - 1/1440) and int(row["VFD_28_linked"]) == 2


def test_recurrent_states_and_late_competitor():
    row, states = score([(0, 120), (240, 650)], 700, "Expired")
    assert (row["liberation_event"], row["liberation_time"]) == ("censored", 28)
    assert states["event"].to_list() == ["off", "imv", "off", "censored"]
    assert states["start"].to_list() == pytest.approx([0, 5, 10, 650/24])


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

    def row(hours, fio2, nee=None, paralytic=None, unknown=False):
        return {"hospitalization_id": "H1", "recorded_dttm": INTUBATION + timedelta(hours=hours), "fio2_set": fio2,
                "peep_set": 5.0, "nee": nee, "nee_unconverted": unknown, **{d: None for d in drugs}, "max_paralytics": paralytic}

    wide = frame([row(-1, 1.0, nee=0.3, paralytic=1.0), row(0, 0.4), row(10, 0.6), row(24, 1.0, nee=0.1)])
    out = rules.first_hours(wide, cohort("H1"), P).row(0, named=True)
    assert (out["FiO2_24h"], out["PEEP_24h"], out["vaso_24h"], out["sedation_24h"]) == (0.5, 5.0, 0, 0)
    wide = frame([row(0, 0.4), row(2, 0.4, nee=0.05, paralytic=0.1)])
    out = rules.first_hours(wide, cohort("H1"), P).row(0, named=True)
    assert (out["vaso_24h"], out["sedation_24h"]) == (1, 1)
    # A vasopressor at a dose that is not known is still a vasopressor.
    out = rules.first_hours(frame([row(0, 0.4, unknown=True)]), cohort("H1"), P).row(0, named=True)
    assert out["vaso_24h"] == 1


def test_confirmation_must_precede_landmark():
    """The switch is 3 minutes before the landmark: held 2 minutes by then, but not yet 5."""
    landmark = P("analysis_files.landmark_hours")
    sbt = frame([sbt_day(at=at(landmark) - timedelta(minutes=3), done=1), sbt_day(day=2, at=at(680), done=1)])
    row = rules.window_exposures(sbt, cohort("H1"), "SBT", P).row(0, named=True)
    assert row["SBT_eligible_28d"] == 1
    assert row["SBT_prop_final_2min_landmark"] == 1
    assert row["SBT_prop_final_5min_landmark"] == 0
    assert row["SBT_prop_final_5min_28d"] == 1


def test_the_landmark_holds_in_the_summer_of_a_shifted_year():
    """The same 3 minutes in July 2150, where polars alone has no daylight saving time and would be an hour late."""
    landmark = timedelta(hours=P("analysis_files.landmark_hours"))
    intubation = pl.Series([datetime(2150, 7, 10, 16)], dtype=pl.Datetime("us", "UTC"))     # noon in New York
    who = cohort("H1").with_columns(intubation.dt.convert_time_zone("America/New_York").alias("intubation_time_instant"))
    switch = datetime(2150, 7, 10, 12) + landmark - timedelta(minutes=3)
    row = rules.window_exposures(frame([sbt_day(at=switch, done=1)]), who, "SBT", P).row(0, named=True)
    assert (row["SBT_prop_final_2min_landmark"], row["SBT_prop_final_5min_landmark"]) == (1, 0)


def test_elapsed_daylight_saving_and_compass_rounding():
    from zoneinfo import ZoneInfo

    # Spring forward during the final interval. 48 wall hours is only 47 elapsed.
    zone = ZoneInfo("America/Chicago")
    begin = datetime(2025, 2, 10, 12, tzinfo=zone)
    end = datetime(2025, 3, 8, 13, tzinfo=zone)
    who = cohort("H1").with_columns(intubation_time=pl.lit(begin), admission_dttm=pl.lit(begin), imv_outcome_time=pl.lit(end),
                                     discharge_dttm=pl.lit(begin + timedelta(days=31)))
    ep = pl.DataFrame({"hospitalization_id": ["H1"], "episode_start": [begin], "episode_end": [end]})
    assert rules.outcomes(ep, who, P)[0]["VFD_28"].item() == 0
    assert rules.outcomes(ep.with_columns(episode_end=pl.lit(end - timedelta(hours=1))), who, P)[0]["VFD_28"].item() == 2
    assert score([(0, 618.6)])[0]["VFD_28"] == 2.23


def test_window_contract_cannot_silently_drift():
    from helper.params import validate
    with pytest.raises(ValueError, match="48-hour minimum"):
        validate(P.replace(analysis_files__vfd_days=60))
    with pytest.raises(ValueError, match="48-hour minimum"):
        validate(P.replace(analysis_files__minimum_free_hours=24))
