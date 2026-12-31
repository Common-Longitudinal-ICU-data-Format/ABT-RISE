import marimo

__generated_with = "0.20.2"
app = marimo.App(width="full")


@app.cell
def _():
    # Step 04: which ventilator days are SBT-eligible, and on which of them an SBT was delivered.
    #   1. Ventilator day: from step 01 (cohort_days.parquet).
    #   2. Eligible: on IMV, no paralytic, stable breathing and circulation, and on a controlled mode
    #      or pressure support above sbt.eligibility_ps_above, for sbt.eligibility_hours in a row
    #      inside the night window. The moment this is reached is eligible_time.
    #   3. Delivered: a switch from that support to low support after eligible_time, held for
    #      sbt.delivery_min_primary (primary) or sbt.delivery_min_sensitivity minutes.
    # Rules are in helper/sbt.py and helper/trials.py, numbers in config/abtrise_params.yaml.
    import json

    import polars as pl

    from helper import cohort as cohort_rules
    from helper import consort, reports
    from helper import sbt as rules
    from helper import trial_contract as reference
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
        reference,
        reports,
        rules,
    )


@app.cell
def _(P, PHI, pl):
    cohort = pl.read_parquet(PHI / "cohort.parquet")
    icu_days = (
        pl.read_parquet(PHI / "cohort_days.parquet")
        .drop("first_icu_start", "first_icu_end")
        .join(cohort.select("hospitalization_id", "age_at_admission",
                            pl.col("imv_outcome_time").alias("episode_end")),
              on="hospitalization_id", how="left")
    )
    wide = pl.read_parquet(
        PHI / "wide_dataset.parquet",
        columns=["hospitalization_id", "recorded_dttm", "device_category", "mode_category", "mode_name",
                 "pressure_support_set", "peep_set", "fio2_set", "spo2", "nee", "nee_unconverted", "paralytics_unknown"]
        + P("medications.paralytics"))
    assessments = pl.read_parquet(
        PHI / "assessments_cohort.parquet",
        columns=["hospitalization_id", "recorded_dttm", "assessment_category", "numerical_value", "categorical_value"])
    print(f"ICU days: {icu_days.height:,}; ventilator days: {icu_days['is_vent_day'].sum():,}")
    return assessments, cohort, icu_days, wide


@app.cell
def _(P, PHI, assessments, cohort, icu_days, pl, reference, rules, wide):
    # Eligibility (P28, P29, 1.9), delivery (P31, 1.12, 1.13), flowsheet reference (P32, 1.14, 1.16, 1.17)
    _delivered = rules.delivery(wide, rules.eligibility(wide, icu_days, P), P)
    # Outcome and prior-day columns (P34-P41) are the same for both trials: taken from step 03
    _from_sat = pl.read_parquet(PHI / "sat_standard" / "sat_day_level.parquet").select(
        "hosp_id_icu_day", "outcome", pl.col("^.*_prior$"))
    if set(_from_sat["hosp_id_icu_day"]) != set(icu_days["hosp_id_icu_day"]):
        raise ValueError("sat_day_level.parquet and cohort_days.parquet hold different days: run step 03 again")
    _days = (
        _delivered.join(reference.reference_days(assessments, icu_days, "sbt"), on="hosp_id_icu_day", how="left")
        .join(_from_sat, on="hosp_id_icu_day", how="left")
        .join(cohort.select("hospitalization_id", "hospital_id"), on="hospitalization_id", how="left")
    )
    # Compared with the flowsheet only where the hospital charts it often enough that year
    sbt_days = (
        reference.with_coverage(_days, "sbt", P("assessments.coverage_threshold"))
        .drop("episode_end", "hospital_id").sort("hospitalization_id", "icu_day")
    )
    assert sbt_days["hosp_id_icu_day"].is_unique().all() and sbt_days.height == icu_days.height, "one row per ICU day"
    # C11: R reads the day-level file from output_phi/analysis
    for _folder in (PHI / "sbt_both_stabilities", PHI / "analysis" / "sbt_both_stabilities"):
        _folder.mkdir(parents=True, exist_ok=True)
        sbt_days.write_parquet(_folder / "sbt_day_level.parquet")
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
               f"ventilation, no paralytic, charted FiO2 up to {P('sbt.fio2_max')}, PEEP up to {P('sbt.peep_max')}, SpO2 at least "
               f"{P('sbt.spo2_min')}%, NEE up to {P('sbt.nee_max')} mcg/kg/min, and a controlled mode or pressure support "
               f"above {P('sbt.eligibility_ps_above')} "
               + ("for all of the hours." if P("sbt.mode_whole_time") else "at any time of the night before the hours are reached."),
               f"Low support: pressure support up to {P('sbt.delivery_ps_max')} with PEEP up to {P('sbt.delivery_peep_max')}, "
               f"CPAP up to {P('sbt.delivery_cpap_max')}, or T-piece."],
    )
    print(f"CONSORT: {consort.save(_doc, SHARE)}")

    _vent = sbt_days.filter("is_vent_day")
    _table, _raw = reports.table1(_vent, cohort, {
        "Overall": pl.lit(True), "SBT Eligible": pl.col("is_eligible"), "SBT Ineligible": ~pl.col("is_eligible")})
    _table.write_csv(_out / "table1.csv")
    with open(_out / "table1.json", "w", encoding="utf-8") as _f:
        json.dump({"site": SITE, "groups": _raw}, _f, indent=2)

    _rates = reports.hospital_rates(sbt_days, cohort, _flags + ["sbt_ground_truth"], SITE)
    _rates.write_csv(_out / f"sbt_stats_{SITE}.csv")
    with pl.Config(tbl_rows=60, tbl_cols=14, fmt_str_lengths=50):
        print(_table)
        print(_rates)

    _agreement = _out / "delivery_concordance_summary.csv"
    if _vent["sbt_covered"].any():
        _compared = reports.agreement(sbt_days, _flags, "sbt")
        _compared.write_csv(_agreement)
        with pl.Config(tbl_cols=14):
            print(_compared)
    else:
        _agreement.unlink(missing_ok=True)
        print("No hospital-year with enough SBT delivery flowsheets: agreement table not written")
    return


if __name__ == "__main__":
    app.run()
