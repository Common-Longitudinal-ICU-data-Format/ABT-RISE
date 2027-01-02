"""File 1 (one row per ventilator day) and File 2 (one row per hospitalization) for the R scripts.

Crosswalk: 1.1-1.26 and 2.1-2.22. Polars in, polars out. Column names follow the Excel; R reads them by name, so the order is not fixed.

Why, in clinical terms:
  - Ventilator-free days count from the last liberation, need 48 hours off the ventilator, and are 0 after a
    death by day 28 (Yehya 2019, PMID 31034248; Schoenfeld 2002, PMID 12163791).
  - A discharge to hospice within 28 days counts as a death on that date (Prescott 2025, PMID 40202753).
  - Trials are also counted up to a landmark, so that no trial after the start of follow-up can count
    (immortal time: Hernan 2016, PMID 27237061).
"""
from typing import NamedTuple

import polars as pl

from helper.cohort import death_before_discharge, linked_death
from helper.localtime import instant
from helper.params import Params
from helper.reports import level_name
from helper.sbt import DELIVERY as sbt_minutes
from helper.trials import DAY, ID, minutes


class Definition(NamedTuple):
    """One definition of a trial. `name` ends the File 1 and File 2 columns: SAT_delivered_<name>, SAT_prop_final_<name>."""
    trial: str      # SAT or SBT
    name: str
    day_flag: str   # its delivery flag in the day file of step 03 or 04
    eligible: str   # the File 1 flag of its eligible days

    @property
    def delivered(self) -> str:
        return f"{self.trial}_delivered_{self.name}"

    @property
    def proportion(self) -> str:
        return f"{self.trial}_prop_final_{self.name}"


# The four definitions of the plan. They also have the proportion before each day (1.26) and the two time windows.
PLAN = [
    Definition("SAT", "primary", "SAT_primary_delivery", "SAT_eligible"),
    Definition("SAT", "modified", "SAT_modified_delivery", "SAT_eligible"),
    Definition("SBT", "2min", "SBT_delivery_2min_primary", "SBT_eligible"),
    Definition("SBT", "5min", "SBT_delivery_5min_secondary", "SBT_eligible"),
]
# Sensitivity definitions (docs/outcomes.md). The day files hold all but the first under their File 1 names.
SENSITIVITY = [
    Definition("SBT", "30min", "SBT_delivery_30min", "SBT_eligible"),
    Definition("SAT", "dex_off", "SAT_delivered_dex_off", "SAT_eligible_dex_off"),
    Definition("SAT", "primary_5h", "SAT_delivered_primary_5h", "SAT_eligible_5h"),
    Definition("SAT", "primary_paralytic_24h", "SAT_delivered_primary_paralytic_24h", "SAT_eligible_paralytic_24h"),
    Definition("SAT", "primary_added_up", "SAT_delivered_primary_added_up", "SAT_eligible_added_up"),
    Definition("SAT", "primary_carry_6h", "SAT_delivered_primary_carry_6h", "SAT_eligible_carry_6h"),
    Definition("SAT", "modified_sedative", "SAT_delivered_modified_sedative", "SAT_eligible_sedative"),
    Definition("SAT", "or_extubated", "SAT_delivered_or_extubated", "SAT_eligible"),
    Definition("SBT", "2min_5h", "SBT_delivered_2min_5h", "SBT_eligible_5h"),
    Definition("SBT", "2min_missing_ok", "SBT_delivered_2min_missing_ok", "SBT_eligible_missing_ok"),
    Definition("SBT", "2min_paralytic_24h", "SBT_delivered_2min_paralytic_24h", "SBT_eligible_paralytic_24h"),
    Definition("SBT", "2min_trial_peep5", "SBT_delivered_2min_trial_peep5", "SBT_eligible"),   # the eligible days of the main rule (D-72)
    Definition("SBT", "2min_night_peep5", "SBT_delivered_2min_night_peep5", "SBT_eligible_night_peep5"),
    Definition("SBT", "2min_added_up", "SBT_delivered_2min_added_up", "SBT_eligible_added_up"),
    Definition("SBT", "2min_carry_6h", "SBT_delivered_2min_carry_6h", "SBT_eligible_carry_6h"),
    Definition("SBT", "2min_nee_01", "SBT_delivered_2min_nee_01", "SBT_eligible_nee_01"),
]
DEFINITIONS = PLAN + SENSITIVITY
OTHER_ELIGIBLE = sorted({d.eligible for d in SENSITIVITY} - {d.eligible for d in PLAN})
OTHER_UNKNOWN = ["SAT_elig_unknown_dex_off", "SAT_elig_unknown_5h", "SAT_elig_unknown_paralytic_24h", "SAT_elig_unknown_added_up",
                 "SAT_elig_unknown_carry_6h", "SAT_elig_unknown_sedative", "SBT_elig_unknown_5h", "SBT_elig_unknown_missing_ok",
                 "SBT_elig_unknown_paralytic_24h", "SBT_elig_unknown_night_peep5", "SBT_elig_unknown_added_up",
                 "SBT_elig_unknown_carry_6h", "SBT_elig_unknown_nee_01"]
AGENTS = ["propofol", "fentanyl", "hydromorphone", "morphine", "lorazepam", "midazolam", "nmb", "ketamine", "dexmedetomidine"]
FIELDS = ["screen_pass_fail", "screen_performed", "delivery_pass_fail", "delivery_performed"]
PRIOR = {"SOFA_prior": "sofa_prior", "FiO2_prior": "fio2_prior", "PEEP_prior": "peep_prior", "NEE_prior": "nee_prior",
         "NEE_prior_mean": "nee_prior_mean", "NEE_prior_max": "nee_prior_max"}
MEANS = {"SOFA_mean": "SOFA_prior", "FiO2_mean": "FiO2_prior", "PEEP_mean": "PEEP_prior", "NEE_mean": "NEE_prior",
         "NEE_unknown_mean": "NEE_unknown_prior", "vaso_mean": "vaso_prior", "RASS_mean": "RASS_prior",
         "sedation_mean": "sedation_prior", **{f"{a}_mean": f"{a}_prior_flag" for a in AGENTS}}
AWAKENING = ["RASS_charted", "awakening_group", "awakening_4h", "time_to_RASS0_h", "RASS0_event", "time_to_reinit_h", "reinit_event"]
HOSPITAL = ["hospital_id", "hospital_type", "location_type"]


def _given(*columns: str) -> pl.Expr:
    """0/1: any of the prior-day flags is true. No data on the day before = 0."""
    return pl.any_horizontal(pl.col(columns).fill_null(False)).cast(pl.Int8)


def file1(sat: pl.DataFrame, sbt: pl.DataFrame, cohort: pl.DataFrame, p: Params) -> pl.DataFrame:
    """1.1-1.26 from the step 03 and 04 day files: ventilator days only.

    Delivery flags are 0 on days that are not eligible (the day files hold null there). A day on which
    eligibility is not known is not eligible, and SAT_elig_unknown or SBT_elig_unknown marks it (rule 11, DEV-27).
    The sensitivities with other eligible days have their own mark.
    The awakening columns stay null on days without a primary SAT (1.23-1.25).
    """
    trial = ("sat", "sbt")
    from_sbt = [d.day_flag for d in DEFINITIONS if d.trial == "SBT"] + [c for c in OTHER_ELIGIBLE + OTHER_UNKNOWN if c.startswith("SBT")]
    days = (
        sat.filter("is_vent_day")
        .join(sbt.select(DAY, pl.col("is_eligible").alias("_sbt_eligible"), pl.col("is_indeterminate").alias("_sbt_unknown"),
                         *from_sbt, "SBT_ended_with_ventilation", pl.col("^sbt_.*$")), on=DAY, how="left")
        .join(cohort.select(ID, *HOSPITAL, pl.col("intubation_time").dt.date().alias("vent_start_date"),
                            pl.col("index_episode_num").alias("imv_episode_num")), on=ID, how="left")
    )
    raw = [f"{t}_{f}_raw" for t in trial for f in FIELDS]
    out = days.select(
        *HOSPITAL, ID, "vent_start_date", "vent_day", "icu_day", "icu_day_date", "imv_episode_num",
        pl.col("is_eligible").cast(pl.Int8).alias("SAT_eligible"),
        pl.col("_sbt_eligible").cast(pl.Int8).alias("SBT_eligible"),
        pl.col("is_indeterminate").cast(pl.Int8).alias("SAT_elig_unknown"),
        pl.col("_sbt_unknown").cast(pl.Int8).alias("SBT_elig_unknown"),
        *(pl.col(name).cast(pl.Int8) for name in OTHER_ELIGIBLE + OTHER_UNKNOWN),
        *(pl.col(d.day_flag).fill_null(0).cast(pl.Int8).alias(d.delivered) for d in DEFINITIONS),
        # A started SBT that the end of the ventilation cut short: the known-effect test counts it as no trial (D-85, D-87)
        pl.col("SBT_ended_with_ventilation").fill_null(False).cast(pl.Int8),
        *(pl.col(f"{t}_ground_truth").fill_null(0).cast(pl.Int8).alias(f"flowsheet_{t.upper()}") for t in trial),
        *raw,
        *(pl.col(f"{t}_delivery_pass_fail_count").fill_null(0).alias(f"{t}_delivery_pass_fail_count") for t in trial),
        # Beyond the Excel: a day's screen and its number of charted deliveries, not only its last text.
        *(pl.col(f"{t}_{x}").fill_null(0).alias(f"{t}_{x}") for t in trial for x in ("delivery_count", "screen_done")),
        *(pl.when(pl.any_horizontal(pl.col([f"{t}_{f}_raw" for f in FIELDS]).is_not_null()))
          .then(pl.lit("yes")).otherwise(pl.lit("missing")).alias(f"flowsheet_{t.upper()}_documented") for t in trial),
        (pl.col("outcome") == 2).fill_null(False).cast(pl.Int8).alias("extubated"),
        # 1.18 gives a death on the same day priority. These two do not: Analysis 3 looks at the 48 hours after the extubation.
        pl.col("extubation_day", "died_today").fill_null(False).cast(pl.Int8),
        *(pl.col(source).alias(name) for name, source in PRIOR.items()),
        # For the description of the patients only (D-101). A value off the scale is a charting error.
        pl.when(pl.col("rass_prior").is_between(-5, 4)).then("rass_prior").alias("RASS_prior"),
        # A vasopressor ran at a dose that is not known: NEE_prior does not show it.
        pl.col("nee_unknown_prior").fill_null(False).cast(pl.Int8).alias("NEE_unknown_prior"),
        # A vasopressor at any charted row of the day before.
        _given("vaso_prior").alias("vaso_prior"),
        _given(*(f"{drug}_prior" for drug in p("medications.sedatives")), "opioid_prior", "nmb_prior").alias("sedation_prior"),
        *(_given(f"{a}_prior").alias(f"{a}_prior_flag") for a in AGENTS),
        *AWAKENING,
    ).sort(ID, "vent_day")
    return out.with_columns(
        # 1.26: delivered / eligible over the earlier ventilator days; 0 when none were eligible
        (pl.col(d.delivered).cum_sum().shift(1) / pl.col(d.eligible).cum_sum().shift(1)).over(ID)
        .fill_nan(0.0).fill_null(0.0).alias(f"{d.trial}_prop_{d.name}")
        for d in PLAN
    )


def first_hours(wide: pl.DataFrame, cohort: pl.DataFrame, p: Params) -> pl.DataFrame:
    """2.19 without SOFA: the first hours after intubation, summarised like the prior-day columns.

    FiO2 and PEEP medians, vaso = NEE above 0 or a vasopressor at a dose that is not known, sedation =
    any sedative, opioid or paralytic (as 1.20d).
    Only rows of the wide table count; it starts at the intubation or before.
    """
    hours = p("analysis_files.first_hours")
    drugs = p("medications.sedatives") + p("medications.opioids") + ["max_paralytics"]
    start = pl.col("intubation_time")
    return (
        wide.join(cohort.select(ID, "intubation_time").drop_nulls(), on=ID)
        .filter(pl.col("recorded_dttm") >= start, pl.col("recorded_dttm") < start + pl.duration(hours=hours))
        .group_by(ID).agg(
            pl.col("fio2_set").median().alias("FiO2_24h"),
            pl.col("peep_set").median().alias("PEEP_24h"),
            ((pl.col("nee") > 0).fill_null(False) | pl.col("nee_unconverted")).any().cast(pl.Int8).alias("vaso_24h"),
            pl.any_horizontal(pl.col(drugs) > 0).fill_null(False).any().cast(pl.Int8).alias("sedation_24h"),
        )
    )


# CLIF discharge_category, same closed dispositions as Compass V10-11. The names of CLIF 2.1: `vocabulary` maps those of 3.0.
CLOSED = {
    "home", "skilled nursing facility (snf)", "expired", "acute inpatient rehab facility",
    "hospice", "long term care hospital (ltach)", "acute care hospital", "group home",
    "chemical dependency", "against medical advice (ama)", "assisted living", "other",
    "psychiatric hospital", "shelter", "jail",
}


def without_an_outcome(cohort: pl.DataFrame) -> dict[str, int]:
    """Hospitalizations whose discharge category does not close the stay, so they get no 28-day outcome, by category."""
    category = pl.col("discharge_category")
    open_stays = cohort.filter(~category.str.to_lowercase().is_in(CLOSED).fill_null(False))
    return dict(open_stays.select(category.fill_null("missing")).to_series().value_counts(sort=True).iter_rows())


def _days(duration: pl.Expr) -> pl.Expr:
    return duration.dt.total_microseconds() / 86_400_000_000


def _rounded_days(duration: pl.Expr) -> pl.Expr:
    # Match Compass Python rounding even at half-centiday ties such as 2.225.
    return duration.dt.total_microseconds().map_elements(
        lambda us: round(us / 86_400_000_000, 2), return_dtype=pl.Float64)


def outcomes(episodes: pl.DataFrame, cohort: pl.DataFrame, p: Params) -> tuple[pl.DataFrame, pl.DataFrame]:
    """The 28-day outcomes: by the discharge category alone, and with the linked time of death (*_linked).

    For survival and VFD a discharge to hospice counts as a death on the discharge date (rule 10), unless
    death.hospice_counts_as_death is false. The times to an event count deaths only: days_to_death_linked,
    liberation_event and the states, which end at a live discharge. Analysis 3 has its own rule (helper/first_extubation.py).
    Use all confirmed IMV episodes including tracheostomies. Only observed transitions enter the states.
    """
    start, left = pl.col("intubation_time"), pl.col("discharge_dttm")
    category = pl.col("discharge_category").cast(pl.String).str.to_lowercase()
    expired = category == p("death.expired_category")
    counts_as_death = expired | (category == p("death.hospice_category")) if p("death.hospice_counts_as_death") else expired
    cutoff = start + pl.duration(days=p("analysis_files.vfd_days"))
    minimum = pl.duration(hours=p("analysis_files.minimum_free_hours"))
    valid = (category.is_in(CLOSED) & (start >= pl.col("admission_dttm")) & (start < left)).fill_null(False)
    clock = cohort.select(
        ID, start, left, pl.col("imv_outcome_time"), pl.min_horizontal(cutoff, left).alias("_stop"),
        pl.col("death_dttm").cast(cohort.schema["intubation_time"]), "discharge_category", expired.alias("_expired"),
        counts_as_death.alias("_closed_by_death"), valid.alias("_valid"), (counts_as_death & (left <= cutoff)).alias("_died"),
        (expired & (left <= cutoff)).alias("_deceased"),
    )
    end, begin, stop = pl.col("episode_end"), pl.col("episode_start"), pl.col("_stop")
    runs = (episodes.select(ID, begin, end).join(clock, on=ID)
            .filter("_valid", begin <= stop, end.is_null() | (end > start))
            .sort(ID, "episode_start"))
    last = runs.group_by(ID).agg(
        end.max().alias("_final"),
        (end.is_null() | (end > left)).any().alias("_unresolved"),
        (begin <= start).any().alias("_index"),
        (end.is_null() & (begin < stop)).any().alias("_open"),
    )
    valid = pl.col("_valid") & pl.col("_index").fill_null(False)
    died, deceased, death = pl.col("_died"), pl.col("_deceased"), pl.col("death_dttm")
    free = cutoff - pl.col("_final")
    liberated = ~deceased & ~pl.col("_unresolved") & (free >= minimum)
    success = liberated & ~died
    # death_time_conflict marks every disagreement of the two sources of the death beyond the window, for the site to count.
    window = pl.duration(hours=p("death.in_hospital_window_hours"))
    after_the_discharge = pl.col("_expired") & (death > left + window)
    conflict = (death_before_discharge(p, "intubation_time") | after_the_discharge).fill_null(False)
    linked = linked_death(p, "intubation_time")
    first_death = pl.min_horizontal(linked, pl.when("_closed_by_death").then(left))   # the death, or the discharge to hospice
    summary = (clock.join(last, on=ID, how="left")
               .select(
                   ID, (_days(pl.col("imv_outcome_time") - start) * 24).alias("index_imv_hours"),
                   pl.when(valid).then(died.cast(pl.Int8)).alias("death_28d"),
                   pl.when(valid).then(pl.when(success).then(_rounded_days(free)).otherwise(0.0)).alias("VFD_28"),
                   # Not rounded: the count model takes the complete days of this one.
                   pl.when(valid).then(pl.when(success).then(_days(free)).otherwise(0.0)).alias("_exact_days"),
                   (~valid | (~pl.col("_closed_by_death") & (left < cutoff)) | pl.col("_open").fill_null(False))
                   .alias("vfd_incomplete"),
                   conflict.alias("death_time_conflict"),
                   pl.when(valid).then((first_death <= cutoff).fill_null(False).cast(pl.Int8))
                   .alias("death_28d_linked"),
                   pl.when(valid).then(_days(linked - start)).alias("days_to_death_linked"),
                   pl.when(valid).then(pl.when(deceased).then(pl.lit("died")).when(liberated).then(pl.lit("extubated"))
                                       .otherwise(pl.lit("censored"))).alias("liberation_event"),
                   pl.when(valid).then(_days(pl.when(liberated).then("_final").otherwise(stop) - start)).alias("liberation_time"),
               )
               .with_columns(pl.when(pl.col("death_28d_linked").is_not_null())
                             .then(pl.when(pl.col("death_28d_linked") == 1).then(0.0).otherwise("_exact_days"))
                             .alias("VFD_28_linked"))
               .drop("_exact_days"))

    # Counting-process intervals (start, stop]. Death takes priority over a coincident switch.
    runs = runs.with_columns(begin.shift(-1).over(ID).alias("_next"))
    intervals = []
    for state, a, b, target in (("imv", pl.max_horizontal(start, begin), end, "off"),
                                ("off", end, pl.col("_next"), "imv")):
        until = pl.min_horizontal(stop, b)
        intervals.append(runs.filter(a < until).select(
            ID, _days(a - start).alias("start"), _days(until - start).alias("stop"), pl.lit(state).alias("state"),
            pl.when((until == stop) & deceased).then(pl.lit("dead"))
            .when(b <= stop).then(pl.lit(target)).otherwise(pl.lit("censored")).alias("event")))
    states = pl.concat(intervals).join(last.filter("_index").select(ID), on=ID).sort(ID, "start")
    return summary, states


DEATHS_ONLY = ["death_28d", "VFD_28", "death_28d_linked", "VFD_28_linked"]


def deaths_only(episodes: pl.DataFrame, cohort: pl.DataFrame, p: Params) -> pl.DataFrame:
    """The 28-day outcomes when a discharge to hospice is a live discharge: a sensitivity."""
    summary, _ = outcomes(episodes, cohort, p.replace(death__hospice_counts_as_death=False))
    return summary.select(ID, pl.col(DEATHS_ONLY).name.suffix("_deaths_only"))


def window_exposures(days: pl.DataFrame, cohort: pl.DataFrame, trial: str, p: Params) -> pl.DataFrame:
    """Freeze each exposure at confirmation, including the duration required for the signal."""
    start = pl.col("intubation_time")
    source = "intubation_time_instant" if "intubation_time_instant" in cohort.columns else "intubation_time"
    zone = cohort.schema[source].time_zone

    # The day files are in local wall time. Eligibility and delivery fall after 03:00, never in an hour the clock repeats.
    definitions = [d for d in PLAN if d.trial == trial]
    signals = ["eligible_time", *(f"{d.day_flag}_time" for d in definitions)]
    days = days.with_columns(instant(pl.col(name).cast(pl.Datetime("us")), zone) for name in signals)
    at = pl.col("eligible_time")
    cols = []
    # Two windows after intubation: up to the landmark, and the whole VFD period.
    for label, hours in (("landmark", p("analysis_files.landmark_hours")), ("28d", 24 * p("analysis_files.vfd_days"))):
        cutoff = start + pl.duration(hours=hours)
        eligible = (at <= cutoff) & (at >= start)
        cols.append(eligible.sum().alias(f"{trial}_eligible_{label}"))
        for d in definitions:
            hold = p("sat.delivery_off_min") if trial == "SAT" else p(sbt_minutes[d.day_flag])
            confirmed = pl.col(f"{d.day_flag}_time") + minutes(hold)
            cols.append(pl.when(eligible.sum() > 0).then(
                (eligible & (confirmed <= cutoff)).sum() / eligible.sum()
            ).otherwise(0.0).alias(f"{d.proportion}_{label}"))
    return (days.join(cohort.select(ID, pl.col(source).alias("intubation_time")), on=ID)
            .group_by(ID).agg(*cols))


def file2(f1: pl.DataFrame, cohort: pl.DataFrame, sat: pl.DataFrame, sbt: pl.DataFrame,
          first: pl.DataFrame, outcome: pl.DataFrame, p: Params) -> pl.DataFrame:
    """2.1-2.22: every hospitalization of the cohort, also those without a ventilator day (R drops them).

    `outcome` holds the 28-day outcomes and the A3_ columns of Analysis 3.
    """
    trial_windows = window_exposures(sat, cohort, "SAT", p).join(
        window_exposures(sbt, cohort, "SBT", p), on=ID, how="full", coalesce=True)
    windows = [name for name in trial_windows.columns if name != ID]
    proportions = [d.proportion for d in DEFINITIONS]
    per_hosp = f1.group_by(ID).agg(
        *(pl.when(pl.col(d.eligible).sum() > 0)
          .then(pl.col(d.delivered).sum() / pl.col(d.eligible).sum()).otherwise(0.0).alias(d.proportion)
          for d in DEFINITIONS),
        *(pl.col(source).mean().alias(name) for name, source in MEANS.items()),
        pl.len().alias("n_vent_days"),
    )
    first_sbt = sbt.filter("is_eligible").group_by(ID).agg(pl.col("eligible_time").min().alias("_first_sbt"))
    flowsheet = {
        f"site_has_flowsheet_{t}": days.select(pl.any_horizontal(
            pl.col(f"{t}_delivery_pass_fail_raw", f"{t}_delivery_performed_raw").is_not_null()).any()).item()
        for t, days in (("sat", sat), ("sbt", sbt))}
    hours_since_intubation = (pl.col("_first_sbt") - pl.col("intubation_time")).dt.total_seconds() / 3600
    return (
        cohort.join(per_hosp, on=ID, how="left").join(first_sbt, on=ID, how="left").join(first, on=ID, how="left").join(outcome, on=ID, how="left", validate="1:1")
        .join(trial_windows, on=ID, how="left")
        .with_columns(pl.col(*proportions, *windows).fill_null(0), pl.col("n_vent_days").fill_null(0).cast(pl.Int64))
        .select(
            ID, *HOSPITAL,
            pl.col("age_at_admission").floor().alias("age"), pl.col("sex_category").alias("sex"), pl.col("cci_score").alias("CCI"),
            # For the description of the patients only (D-95). One name for each category, in CLIF 2.1 and 3.0
            level_name("race_category").alias("race"), level_name("ethnicity_category").alias("ethnicity"),
            pl.when(level_name("language_category").is_in(["unknown", "unknown or nan"])).then(None)
            .when(level_name("language_category") == "english").then(pl.lit("english"))
            .when(pl.col("language_category").is_not_null()).then(pl.lit("other")).alias("language"),
            "bmi",                                                                                # also description only (D-101)
            *proportions, *MEANS, *windows, "n_vent_days", "mv_count_in_whole_hospitalization", "mv_count_in_index_icu_stay",
            (pl.col("first_icu_los_hours") / 24).alias("ICU_LOS"),
            # From the landmark to the end of the first ICU stay, in days (D-94). Negative: the patient left it before.
            (((pl.col("first_icu_end") - pl.col("intubation_time")).dt.total_seconds() / 3600
              - p("analysis_files.landmark_hours")) / 24).alias("ICU_LOS_after_landmark"),
            "death_flag", "days_to_death", "extubation_flag", "time_to_extubation",
            "VFD_28", "death_28d", "vfd_incomplete", "liberation_event", "liberation_time",
            pl.lit(p("analysis_files.landmark_hours")).alias("landmark_hours"),
            "death_time_conflict", "death_28d_linked", "days_to_death_linked", "VFD_28_linked", "discharge_dttm", "index_imv_hours",
            *(pl.lit(v).alias(k) for k, v in flowsheet.items()),
            pl.col("^.*_deaths_only$"), "death_in_hosp", "died_or_hospice", "discharge_category",
            # Analysis 3: how the first ventilation ended, by the main rule and by each check (helper/first_extubation.py)
            "imv_outcome", pl.col("^A3_.*$"),
            pl.col("intubation_time").alias("intubation_dttm"), "extubation_method",
            hours_since_intubation.alias("hours_to_first_SBT_elig"),
            "SOFA_24h", "FiO2_24h", "PEEP_24h", "vaso_24h", "sedation_24h",
            "intubation_left_censored", "extubation_target", "extubation_confidence_tier",
        )
        .sort(ID)
    )


def column_summary(files: dict[str, pl.DataFrame]) -> pl.DataFrame:
    """Counts only, for the shared folder: every column, its type and how often it is empty."""
    return pl.DataFrame([
        {"file": name, "column": column, "dtype": str(frame.schema[column]), "rows": frame.height,
         "n_missing": frame[column].null_count()}
        for name, frame in files.items() for column in frame.columns])
