"""File 1 and File 2 rules on small made-up patients. No site data is read."""
from datetime import date, datetime, timedelta

import polars as pl
import pytest
from clifpy.schemas import load_schema

from helper import analysis_files as rules
from helper import first_extubation
from helper.elements import canonical_value
from helper.params import load_params

P = load_params()
INTUBATION = datetime(2020, 1, 1, 12)
PRIOR = ["propofol", "lorazepam", "midazolam", "ketamine", "dexmedetomidine", "fentanyl", "morphine", "hydromorphone", "bzd", "opioid", "nmb"]


def other_definitions(trial):
    """The sensitivity columns of a day file: eligible in none of them."""
    flags = [d.day_flag for d in rules.SENSITIVITY if d.trial == trial]
    marks = [name for name in rules.OTHER_ELIGIBLE + rules.OTHER_UNKNOWN if name.startswith(trial)]
    return {**dict.fromkeys(flags), **dict.fromkeys(marks, False)}


def test_file_1_says_which_trials_the_end_of_the_ventilation_cut_short():
    """D-87: R counts such a trial as no trial in one view of the known-effect test."""
    f1, _ = build([sat_day(day=1), sat_day(day=2)], [sbt_day(day=1, done=1), sbt_day(day=2, done=1, SBT_ended_with_ventilation=True)])
    assert f1["SBT_ended_with_ventilation"].to_list() == [0, 1]


def test_the_six_hour_carry_and_the_lower_vasopressor_limit_have_their_columns():
    """D-83 and D-84: S13 for both trials, S14 for the SBT."""
    f1, f2 = build([sat_day(SAT_eligible_carry_6h=True, SAT_delivered_primary_carry_6h=1)],
                   [sbt_day(SBT_eligible_carry_6h=True, SBT_delivered_2min_carry_6h=0, SBT_eligible_nee_01=True, SBT_delivered_2min_nee_01=1)])
    assert (f1["SAT_elig_unknown_carry_6h"].item(), f1["SBT_elig_unknown_carry_6h"].item(), f1["SBT_elig_unknown_nee_01"].item()) == (0, 0, 0)
    row = f2.row(0, named=True)
    assert (row["SAT_prop_final_primary_carry_6h"], row["SBT_prop_final_2min_carry_6h"], row["SBT_prop_final_2min_nee_01"]) == (1, 0, 1)


def test_the_hours_added_up_have_their_columns_in_both_files():
    """D-82: S12, for both trials."""
    sat = [sat_day(eligible=False, SAT_eligible_added_up=True, SAT_delivered_primary_added_up=1)]
    sbt = [sbt_day(eligible=False, SBT_eligible_added_up=True, SBT_delivered_2min_added_up=0, SBT_elig_unknown_added_up=False)]
    f1, f2 = build(sat, sbt)
    assert (f1["SAT_eligible_added_up"].item(), f1["SBT_eligible_added_up"].item(), f1["SBT_elig_unknown_added_up"].item()) == (1, 1, 0)
    row = f2.row(0, named=True)
    assert (row["SAT_prop_final_primary_added_up"], row["SBT_prop_final_2min_added_up"]) == (1, 0)


def sat_day(hosp="H1", day=1, vent=True, eligible=True, primary=None, modified=None, outcome=0, **extra):
    row = {"hospitalization_id": hosp, "hosp_id_icu_day": f"{hosp}_{day}", "is_vent_day": vent,
           "vent_day": day if vent else None, "icu_day": day, "icu_day_date": date(2020, 1, day),
           "eligible_time": INTUBATION + timedelta(days=day-1) if eligible and vent else None,
           "SAT_primary_delivery_time": INTUBATION if primary else None,
           "SAT_modified_delivery_time": INTUBATION if modified else None,
           "is_eligible": eligible if vent else None, "is_indeterminate": False, "SAT_primary_delivery": primary, "SAT_modified_delivery": modified,
           "sat_ground_truth": 0, "sat_delivery_pass_fail_count": 0, "sat_delivery_count": 0, "sat_screen_done": 0,
           "outcome": outcome, "extubation_day": outcome == 2, "died_today": outcome == 3,
           "nee_prior_mean": None, "nee_prior_max": None, **other_definitions("SAT"),
           "sofa_prior": 3, "fio2_prior": 0.4, "peep_prior": 5.0, "nee_prior": None, "nee_unknown_prior": False, "vaso_prior": False,
           **{f"sat_{f}_raw": None for f in rules.FIELDS}, **{f"{d}_prior": None for d in PRIOR},
           **{c: None for c in rules.AWAKENING}}
    return {**row, **extra}


def sbt_day(hosp="H1", day=1, eligible=True, done=None, at=None, **extra):
    return {"hosp_id_icu_day": f"{hosp}_{day}", "hospitalization_id": hosp, "is_eligible": eligible, "is_indeterminate": False,
            **other_definitions("SBT"),
            "eligible_time": at, "SBT_delivery_2min_primary_time": at if done else None,
            "SBT_delivery_5min_secondary_time": at if done else None, "SBT_delivery_2min_primary": done, "SBT_delivery_5min_secondary": done,
            "SBT_ended_with_ventilation": False, "sbt_ground_truth": 0, "sbt_delivery_pass_fail_count": 0, "sbt_delivery_count": 0, "sbt_screen_done": 0, **{f"sbt_{f}_raw": None for f in rules.FIELDS}, **extra}


def frame(rows):
    return pl.DataFrame(rows, infer_schema_length=None)


def cohort(*hosps, **extra):
    base = {"hospital_id": "A", "hospital_type": "academic", "location_type": "medical_icu", "intubation_time": INTUBATION,
            "imv_outcome": "extubated", "imv_outcome_time": INTUBATION + timedelta(days=3.4), "index_episode_num": 1, "age_at_admission": 60, "sex_category": "Female", "cci_score": 2,
            "race_category": "Black or African American", "ethnicity_category": "Non-Hispanic", "language_category": "English",
            "first_icu_end": INTUBATION + timedelta(days=3),
            "mv_count_in_whole_hospitalization": 1, "mv_count_in_index_icu_stay": 1, "first_icu_los_hours": 72.0,
            "death_flag": 0, "days_to_death": None, "extubation_flag": 1, "time_to_extubation": 3.4, "death_in_hosp": 0, "died_or_hospice": 0,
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
    days = (rules.outcomes(episodes, co, p)[0].join(rules.deaths_only(episodes, co, p), on="hospitalization_id")
            .join(first_extubation.file2_columns(co, p), on="hospitalization_id"))
    return f1, rules.file2(f1, co, sat, sbt, first, days, p)


# -- File 1 --------------------------------------------------------------------
def test_only_ventilator_days_and_zero_when_not_eligible():
    f1, _ = build([sat_day(day=1, eligible=False), sat_day(day=2, primary=1, modified=1), sat_day(day=3, vent=False)],
                  [sbt_day(day=1, eligible=False), sbt_day(day=2, done=0), sbt_day(day=3, eligible=False)],
                  H1={"patient_id": "P1"})
    assert f1["vent_day"].to_list() == [1, 2]
    assert f1["patient_id"].to_list() == ["P1", "P1"]
    assert f1["SAT_delivered_primary"].to_list() == [0, 1] and f1["SBT_delivered_2min"].to_list() == [0, 0]
    assert f1["SAT_eligible"].to_list() == [0, 1] and f1["SBT_eligible"].to_list() == [0, 1]


@pytest.mark.parametrize("outcome, extubated", [(0, 0), (2, 1), (3, 0)])
def test_extubated_follows_the_day_outcome(outcome, extubated):
    """1.18: death (3) outranks extubation (2) on the same day."""
    f1, _ = build([sat_day(outcome=outcome)], [sbt_day()])
    assert f1["extubated"].item() == extubated


def test_day_flags_beyond_the_excel():
    """Extubated at 06:00 and dead at 21:00: 1.18 is 0, the extubation day is 1. Other flags pass through."""
    f1, f2 = build([sat_day(outcome=3, extubation_day=True, vaso_prior=True, sat_screen_done=1, sat_delivery_count=2,
                            nee_prior_mean=0.1, nee_prior_max=0.3)], [sbt_day()])
    row = f1.row(0, named=True)
    assert (row["extubated"], row["extubation_day"], row["died_today"], row["vaso_prior"]) == (0, 1, 1, 1)
    assert (row["NEE_prior_mean"], row["NEE_prior_max"]) == (0.1, 0.3)
    assert (row["sat_screen_done"], row["sat_delivery_count"], row["sbt_delivery_count"]) == (1, 2, 0)
    assert f2["vaso_mean"].item() == 1.0


@pytest.mark.parametrize("given, sedation", [({}, 0), ({"nmb_prior": True}, 1), ({"opioid_prior": True}, 1),
                                             ({"ketamine_prior": True}, 1), ({"dexmedetomidine_prior": True}, 1),
                                             ({"propofol_prior": False}, 0)])
def test_sedation_prior_counts_every_sedative_and_the_paralytics(given, sedation):
    f1, _ = build([sat_day(**given)], [sbt_day()])
    assert f1["sedation_prior"].item() == sedation
    assert f1["nmb_prior_flag"].item() == int(given.get("nmb_prior", False))


def test_a_day_with_unknown_sbt_eligibility_is_not_eligible_and_is_marked():
    """Rule 11."""
    f1, _ = build([sat_day()], [sbt_day(eligible=False, is_indeterminate=True, SBT_elig_unknown_5h=True)])
    assert (f1["SBT_elig_unknown_5h"].item(), f1["SBT_elig_unknown_missing_ok"].item()) == (1, 0)
    assert (f1["SBT_eligible"].item(), f1["SBT_elig_unknown"].item(), f1["SBT_delivered_2min"].item()) == (0, 1, 0)


def test_a_day_with_unknown_sat_eligibility_is_marked_in_the_same_way():
    """DEV-27."""
    f1, _ = build([sat_day(eligible=False, is_indeterminate=True, SAT_elig_unknown_dex_off=True)], [sbt_day()])
    assert (f1["SAT_eligible"].item(), f1["SAT_elig_unknown"].item(), f1["SAT_delivered_primary"].item()) == (0, 1, 0)
    assert (f1["SAT_elig_unknown_dex_off"].item(), f1["SAT_elig_unknown_5h"].item(), f1["SBT_elig_unknown"].item()) == (1, 0, 0)


def test_each_sensitivity_definition_has_its_own_days():
    """Two days: eligible in the main definition on the second only, and in the 5-hour definition on both."""
    sat = [sat_day(day=1, eligible=False, SAT_eligible_5h=True, SAT_delivered_primary_5h=1),
           sat_day(day=2, primary=0, SAT_eligible_5h=True, SAT_delivered_primary_5h=0, SAT_delivered_or_extubated=1)]
    f1, f2 = build(sat, [sbt_day(day=1, done=1, SBT_delivery_30min=0), sbt_day(day=2, done=1, SBT_delivery_30min=1)])
    assert f1["SAT_eligible_5h"].to_list() == [1, 1] and f1["SAT_delivered_primary_5h"].to_list() == [1, 0]
    row = f2.row(0, named=True)
    assert (row["SAT_prop_final_primary"], row["SAT_prop_final_primary_5h"], row["SAT_prop_final_or_extubated"]) == (0, 0.5, 1)
    assert (row["SBT_prop_final_2min"], row["SBT_prop_final_30min"], row["SAT_prop_final_dex_off"]) == (1, 0.5, 0)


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
def test_age_is_in_completed_years():
    """CLIF asks for a whole number. A site that charts 65.9 has a patient of 65, and R counts ages in whole years (D-95)."""
    _, f2 = build([sat_day()], [sbt_day()], H1={"age_at_admission": 65.9})
    assert f2["age"].to_list() == [65]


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


@pytest.mark.parametrize("version", ["2.1", "3.0"])
def test_every_known_discharge_closes_the_stay(version):
    """A category that is not known here would leave the patient without a 28-day outcome."""
    names = next(c["permissible_values"] for c in load_schema("hospitalization", version)["columns"] if c["name"] == "discharge_category")
    known = {canonical_value(name, "discharge_category", P) for name in names}
    assert known - rules.CLOSED == {"still admitted", "missing"}


def test_a_discharge_category_that_is_not_known_is_reported():
    stays = pl.DataFrame({"discharge_category": ["home", "Expired", "nursing home", "nursing home", None]})
    assert rules.without_an_outcome(stays) == {"nursing home": 2, "missing": 1}


def at(hours):
    return INTUBATION + timedelta(hours=hours) if hours is not None else None


def score(runs, discharge=720, category="Home", death=None, p=P):
    ep = pl.DataFrame([("H1", at(a), at(b)) for a, b in runs], orient="row",
                      schema={"hospitalization_id": pl.String, "episode_start": pl.Datetime, "episode_end": pl.Datetime})
    who = cohort("H1", H1=dict(discharge_dttm=at(discharge), discharge_category=category, death_dttm=at(death)))
    out, states = rules.outcomes(ep, who, p)
    return out.join(rules.deaths_only(ep, who, p), on="hospitalization_id").row(0, named=True), states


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
    row, _ = score([(0, 120)], 121, "Skilled Nursing Facility (SNF)", 155)
    assert row["vfd_incomplete"] and row["VFD_28"] == 23
    assert row["VFD_28_linked"] == 0 and row["death_28d_linked"] == 1
    assert score([(0, 120)], 119)[0]["VFD_28"] == 0
    assert score([(0, 120)], 121, None)[0]["VFD_28"] is None
    assert score([(0, 120)], 121, "Home", 720)[0]["VFD_28_linked"] == 23


def test_a_discharge_to_hospice_within_28_days_counts_as_a_death():
    """Rule 10. Extubated on day 5, to hospice on day 6, died at the hospice on day 10."""
    row, states = score([(0, 120)], 144, "Hospice", 240)
    assert (row["death_28d"], row["VFD_28"], row["death_28d_linked"], row["VFD_28_linked"]) == (1, 0, 1, 0)
    # The times to an event count deaths only, as Analysis 3 does: a discharge to hospice is a live discharge.
    assert (row["liberation_event"], states["event"].to_list()[-1], row["vfd_incomplete"]) == ("extubated", "censored", False)
    assert row["days_to_death_linked"] == 10
    # Deaths only: by the discharge category he is alive, and the linked death on day 10 still counts.
    assert (row["death_28d_deaths_only"], row["VFD_28_deaths_only"]) == (0, 23)
    assert (row["death_28d_linked_deaths_only"], row["VFD_28_linked_deaths_only"]) == (1, 0)
    never_recorded = score([(0, 120)], 144, "Hospice")[0]
    assert (never_recorded["death_28d_linked"], never_recorded["death_28d_linked_deaths_only"]) == (1, 0)
    assert never_recorded["days_to_death_linked"] is None


@pytest.mark.parametrize("day, category, death", [(40, "Hospice", None), (40, "Expired", None), (30, "Home", 400)])
def test_a_death_or_a_hospice_after_day_28_leaves_the_patient_alive_at_28_days(day, category, death):
    row = score([(0, 120)], 24 * day, category, 24 * death if death else None)[0]
    assert (row["death_28d_linked"], row["VFD_28_linked"]) == (0, 23)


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
    drugs = [*P("medications.sedatives"), *P("medications.opioids"), "max_paralytics"]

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


def test_landmark_requires_complete_day_and_confirmation_before_cutoff():
    """Morning-2 days whose trial window extends past the 48h landmark stay out of the landmark denominator;
    complete days still require confirmation at or before the landmark cutoff."""
    # Intubated Jan 1 12:00 -> landmark Jan 3 12:00.
    # Day 1 (Jan 2 04:00, ends Jan 3 00:00 <= cutoff): complete, counts in landmark.
    # Day 2 (Jan 3 04:00, ends Jan 4 00:00 > cutoff): incomplete morning-2 day, excluded from landmark but in 28d.
    sbt = frame([
        sbt_day(day=1, at=datetime(2020, 1, 2, 4), done=1,
                SBT_delivery_2min_primary_time=datetime(2020, 1, 2, 10),
                SBT_delivery_5min_secondary_time=datetime(2020, 1, 2, 10)),
        sbt_day(day=2, at=datetime(2020, 1, 3, 4), done=0),
        sbt_day(day=3, at=at(680), done=1),
    ])
    row = rules.window_exposures(sbt, cohort("H1"), "SBT", P).row(0, named=True)
    assert row["SBT_eligible_landmark"] == 1
    assert row["SBT_eligible_28d"] == 2
    assert row["SBT_prop_final_2min_landmark"] == 1.0

    # Intubated Jan 1 00:00 -> landmark Jan 3 00:00. Day 1 ends exactly at cutoff; a switch 3 min before
    # midnight confirms 2 min before cutoff but 5 min after cutoff.
    midnight_cohort = cohort("H1").with_columns(intubation_time=pl.lit(datetime(2020, 1, 1, 0)))
    near_end = frame([sbt_day(
        day=1, at=datetime(2020, 1, 2, 4), done=1,
        SBT_delivery_2min_primary_time=datetime(2020, 1, 2, 23, 57),
        SBT_delivery_5min_secondary_time=datetime(2020, 1, 2, 23, 57),
    )])
    row2 = rules.window_exposures(near_end, midnight_cohort, "SBT", P).row(0, named=True)
    assert row2["SBT_eligible_landmark"] == 1
    assert row2["SBT_prop_final_2min_landmark"] == 1
    assert row2["SBT_prop_final_5min_landmark"] == 0
    assert row2["SBT_prop_final_5min_28d"] == 1


def test_the_landmark_holds_in_the_summer_of_a_shifted_year():
    """The same 3 minutes in July 2150, where polars alone has no daylight saving time and would be an hour late."""
    intubation = pl.Series([datetime(2150, 7, 10, 4)], dtype=pl.Datetime("us", "UTC"))     # midnight in New York (EDT, UTC-4)
    who = cohort("H1").with_columns(intubation.dt.convert_time_zone("America/New_York").alias("intubation_time_instant"))
    row_data = sbt_day(
        day=1, at=datetime(2150, 7, 11, 4), done=1,
        SBT_delivery_2min_primary_time=datetime(2150, 7, 11, 23, 57),
        SBT_delivery_5min_secondary_time=datetime(2150, 7, 11, 23, 57),
    )
    row = rules.window_exposures(frame([row_data]), who, "SBT", P).row(0, named=True)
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


def test_only_a_sedative_may_keep_running_in_the_sensitivity():
    from helper.params import validate
    with pytest.raises(ValueError, match="may_keep_running"):
        validate(P.replace(sat__may_keep_running=["fentanyl"]))


def test_the_icu_stay_after_the_landmark_starts_48_hours_after_the_intubation():
    # H2 left the first ICU one hour after the landmark, H3 before it
    _, f2 = build([sat_day("H1"), sat_day("H2"), sat_day("H3")], [sbt_day("H1"), sbt_day("H2"), sbt_day("H3")], hosps=("H1", "H2", "H3"),
                  H2={"first_icu_end": INTUBATION + timedelta(hours=49)}, H3={"first_icu_end": INTUBATION + timedelta(hours=40)})
    assert f2["ICU_LOS_after_landmark"].to_list() == pytest.approx([1.0, 1 / 24, -8 / 24])


def test_race_ethnicity_and_language_have_one_name_in_clif_2_and_3():
    _, f2 = build([sat_day("H1"), sat_day("H2")], [sbt_day("H1"), sbt_day("H2")], hosps=("H1", "H2"),
                  H2={"race_category": "black_or_african_american", "ethnicity_category": None, "language_category": "spanish"})
    assert f2["race"].to_list() == ["black or african american"] * 2
    assert f2["ethnicity"].to_list() == ["non-hispanic", None]
    assert f2["language"].to_list() == ["english", "other"]
