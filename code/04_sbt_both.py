import marimo

__generated_with = "0.20.2"
app = marimo.App(width="full")


@app.cell
def _():
    # Step 04: which ventilator days are SBT-eligible, and on which of them an SBT was delivered.
    #   1. Ventilator day: from step 01 (cohort_days.parquet).
    #   2. Eligible: on IMV, no paralytic, stable breathing and circulation for sbt.eligibility_hours
    #      in a row inside the night window. The moment this is reached is eligible_time. Before it, a
    #      controlled mode or pressure support above sbt.eligibility_ps_above must have run for
    #      sbt.eligibility_full_support_minutes, and the patient must not be on low support already.
    #   3. Delivered: a switch from that support to low support at or after eligible_time, held for
    #      2 minutes (SBT initiation, primary), 5 minutes (sensitivity) and 30 minutes.
    #   4. The same with other settings, for the sensitivity analyses (docs/outcomes.md), and how many
    #      days each rule for the modes and the PEEP moves (sbt_rule_counts_<site>.csv).
    # Rules are in helper/sbt.py and helper/trials.py, numbers in config/abtrise_params.yaml.
    import json

    import polars as pl

    from helper import cohort as cohort_rules
    from helper import consort, reports, trials, versions
    from helper import sbt as rules
    from helper.params import ROOT, load_params, load_site_config

    P = load_params()
    SITE, PHI, SHARE = load_site_config()["site_name"], ROOT / "output_phi", ROOT / "output_to_share"
    (SHARE / "sbt_both_stabilities").mkdir(parents=True, exist_ok=True)
    return (
        P,
        PHI,
        SHARE,
        SITE,
        cohort_rules,
        consort,
        json,
        pl,
        reports,
        rules,
        trials,
        versions,
    )


@app.cell
def _(P, PHI, pl, versions):
    versions.require_current(P, PHI / "cohort.parquet", PHI / "wide_dataset.parquet", PHI / "wide_dataset_carry_6h.parquet",
                             PHI / "sat_standard" / "sat_day_level.parquet")
    cohort = pl.read_parquet(PHI / "cohort.parquet")
    icu_days = (
        pl.read_parquet(PHI / "cohort_days.parquet")
        .drop("first_icu_start", "first_icu_end")
        .join(cohort.select("hospitalization_id", "age_at_admission",
                            pl.col("imv_outcome_time").alias("episode_end")),
              on="hospitalization_id", how="left")
    )
    _columns = (["hospitalization_id", "recorded_dttm", "device_category", "mode_category", "mode_name",
                 "pressure_support_set", "peep_set", "fio2_set", "spo2", "nee", "nee_unconverted"]
                + P("medications.paralytics"))
    _order = ["hospitalization_id", "recorded_dttm"]   # the rules need this order
    wide = pl.read_parquet(PHI / "wide_dataset.parquet", columns=_columns).sort(_order)
    wide_6h = pl.read_parquet(PHI / "wide_dataset_carry_6h.parquet", columns=_columns).sort(_order)   # sensitivity carry_6h (D-83)
    assessments = pl.read_parquet(
        PHI / "assessments_cohort.parquet",
        columns=["hospitalization_id", "recorded_dttm", "assessment_category", "numerical_value", "categorical_value"])
    print(f"ICU days: {icu_days.height:,}; ventilator days: {icu_days['is_vent_day'].sum():,}")
    return assessments, cohort, icu_days, wide, wide_6h


@app.cell
def _(P, PHI, assessments, icu_days, pl, rules, trials, versions, wide, wide_6h):
    # Eligibility (P28, P29, 1.9), delivery (P31, 1.12, 1.13), flowsheet label (P32, 1.14, 1.16, 1.17)
    _eligible = rules.eligibility(wide, icu_days, P)
    _delivered = rules.delivery(wide, _eligible, P)
    # Outcome and prior-day columns (P34-P41) are the same for both trials: taken from step 03
    _from_sat = pl.read_parquet(PHI / "sat_standard" / "sat_day_level.parquet").select(
        "hosp_id_icu_day", "outcome", pl.col("^.*_prior$"))
    if set(_from_sat["hosp_id_icu_day"]) != set(icu_days["hosp_id_icu_day"]):
        raise ValueError("sat_day_level.parquet and cohort_days.parquet hold different days: run step 03 again")
    _days = _delivered.join(rules.sensitivities(wide, _eligible, icu_days, P, wide_6h), on="hosp_id_icu_day", how="left")
    # A started trial that the end of the ventilation cut short did not fail (D-85)
    _days = _days.with_columns(rules.ventilation_ended_in_trial(P).alias("SBT_ended_with_ventilation"))
    sbt_days = (
        # What each rule of 2027-01-01 does, one true / false column per rule (D-75)
        _days.join(rules.rule_flags(wide, _days, icu_days, P), on="hosp_id_icu_day", how="left")
        .join(trials.flowsheet_days(assessments, icu_days, "sbt", P), on="hosp_id_icu_day", how="left")
        .join(_from_sat, on="hosp_id_icu_day", how="left")
        .drop("episode_end").sort("hospitalization_id", "icu_day")
    )
    assert sbt_days["hosp_id_icu_day"].is_unique().all() and sbt_days.height == icu_days.height, "one row per ICU day"
    # C11: R reads the day-level file from output_phi/analysis
    for _folder in (PHI / "sbt_both_stabilities", PHI / "analysis" / "sbt_both_stabilities"):
        _folder.mkdir(parents=True, exist_ok=True)
        versions.write(sbt_days, _folder / "sbt_day_level.parquet", P)
    print(f"sbt_day_level.parquet: {sbt_days.height:,} rows x {sbt_days.width} columns")
    print(f"SBT-eligible days: {sbt_days['is_eligible'].sum():,}; not known: {sbt_days['is_indeterminate'].sum():,}")
    for _flag in (*rules.DELIVERY, "sbt_ground_truth"):
        print(f"{_flag}: {sbt_days.filter('is_eligible', pl.col(_flag) == 1).height:,} of the eligible days")
    return (sbt_days,)


@app.cell
def _(P, SHARE, SITE, cohort, cohort_rules, consort, json, pl, reports, rules, sbt_days):
    # Shared files: counts only
    _flags, _out = list(rules.DELIVERY), SHARE / "sbt_both_stabilities"
    _doc = consort.diagram(
        "sbt_days", "ABT-RISE SBT days", SITE,
        cohort_rules.vent_day_nodes(sbt_days) + rules.consort_nodes(sbt_days, cohort_rules.day_box, P),
        parameters={**P("night_window"), **P("sbt")}, definitions_version=P("meta.definitions_version"),
        notes=["A day is counted at its first failed rule, in the order listed.",
               f"Conditions between {P('night_window.start_hour'):02d}:00 and {P('night_window.end_hour'):02d}:00: invasive "
               f"ventilation, no paralytic, FiO2 up to {P('sbt.fio2_max')}, PEEP up to {P('sbt.peep_max')}, SpO2 at least "
               f"{P('sbt.spo2_min')}%, NEE up to {P('sbt.nee_max')} mcg/kg/min, and full support ({', '.join(P('sbt.controlled_modes'))}, "
               f"pressure support above {P('sbt.eligibility_ps_above')}, or the pressure support mode with a PEEP above that of a trial) "
               + ("for all of the hours." if P("sbt.mode_whole_time") else
                  f"for {P('sbt.eligibility_full_support_minutes')} min in a row of the night before the hours are reached."),
               f"Low support: pressure support up to {P('sbt.delivery_ps_max')} with PEEP up to {P('sbt.delivery_peep_max')}, "
               f"CPAP up to {P('sbt.delivery_cpap_max')}, or T-piece (also the mode {', '.join(P('sbt.t_piece_modes'))} on the ventilator). "
               f"APRV never passes the PEEP limit. In the mode {', '.join(P('sbt.unreadable_modes'))} support and PEEP are not known. "
               "In the pressure support/CPAP mode without a charted "
               "pressure support the patient is taken to be on "
               + ("CPAP." if P("sbt.blank_ps_is_cpap") else "a support that is not known.")],
    )
    print(f"CONSORT: {consort.save(_doc, SHARE)}")

    _vent = sbt_days.filter("is_vent_day")
    _table, _raw = reports.table1(_vent, cohort, {
        "Overall": pl.lit(True), "SBT Eligible": pl.col("is_eligible"),
        "SBT Ineligible": ~pl.col("is_eligible") & ~pl.col("is_indeterminate"), "SBT Eligibility unknown": pl.col("is_indeterminate")})
    _table.write_csv(_out / "table1.csv")
    with open(_out / "table1.json", "w", encoding="utf-8") as _f:
        json.dump({"site": SITE, "groups": _raw}, _f, indent=2)

    _rates = reports.hospital_rates(sbt_days, cohort, _flags + ["sbt_ground_truth"], SITE)
    _rates.write_csv(_out / f"sbt_stats_{SITE}.csv")
    with pl.Config(tbl_rows=60, tbl_cols=14, fmt_str_lengths=50):
        print(_table)
        print(_rates)

    _counts = rules.rule_counts(sbt_days, SITE)
    _counts.write_csv(_out / f"sbt_rule_counts_{SITE}.csv")
    # Days that are eligible with the hours added up and not with the hours in a row, and the reverse (D-82)
    _switches = reports.eligibility_switches(sbt_days, "SBT", SITE)
    _switches.write_csv(_out / f"sbt_eligibility_hours_{SITE}.csv")
    # Trials that started, by whether they held 30 minutes, ended with the ventilation, or were not sustained (D-85)
    _started = reports.started_trials(sbt_days, cohort, SITE)
    _started.write_csv(_out / f"sbt_started_trials_{SITE}.csv")
    with pl.Config(tbl_rows=20, fmt_str_lengths=120):
        print(_counts)

    _agreement = _out / "delivery_concordance_summary.csv"
    _charted = pl.any_horizontal(pl.col("sbt_delivery_pass_fail_raw", "sbt_delivery_performed_raw").is_not_null())
    if _vent.select(_charted.any()).item():
        _compared = reports.agreement(sbt_days, _flags, "sbt_ground_truth")
        _compared.write_csv(_agreement)
        with pl.Config(tbl_cols=14):
            print(_compared)
    else:
        _agreement.unlink(missing_ok=True)
        print("No SBT delivery flowsheet at this site: agreement table not written")
    return


if __name__ == "__main__":
    app.run()
