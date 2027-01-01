import marimo

__generated_with = "0.20.2"
app = marimo.App(width="full")


@app.cell
def _():
    # Step 03: which ventilator days are SAT-eligible, and on which of them an SAT was delivered.
    #   1. Ventilator day: from step 01 (cohort_days.parquet).
    #   2. Eligible: on IMV, on a sedative or opioid, no paralytic, for sat.eligibility_hours in a
    #      row inside the night window. The moment this is reached is eligible_time. Not known when
    #      the entries of a paralytic ended without a charted stop.
    #   3. Delivered: the drugs stop at or after eligible_time and stay off for sat.delivery_off_min on IMV.
    #   4. The same with other settings, for the sensitivity analyses (docs/outcomes.md).
    # Rules are in helper/sat.py and helper/trials.py, numbers in config/abtrise_params.yaml.
    import json

    import polars as pl

    from helper import consort, reports, trials, versions
    from helper import cohort as cohort_rules
    from helper import sat as rules
    from helper.localtime import instant
    from helper.params import ROOT, load_params, load_site_config
    from helper.sofa import BATCH_SIZE, worst_sofa

    P, cfg = load_params(), load_site_config()
    SITE, PHI, SHARE = cfg["site_name"], ROOT / "output_phi", ROOT / "output_to_share"
    (SHARE / "sat_standard").mkdir(parents=True, exist_ok=True)
    return (
        BATCH_SIZE,
        P,
        PHI,
        SHARE,
        SITE,
        cfg,
        cohort_rules,
        consort,
        instant,
        json,
        pl,
        reports,
        rules,
        trials,
        versions,
        worst_sofa,
    )


@app.cell
def _(P, PHI, pl, versions):
    versions.require_current(P, PHI / "cohort.parquet", PHI / "wide_dataset.parquet")
    cohort = pl.read_parquet(PHI / "cohort.parquet")
    icu_days = (
        pl.read_parquet(PHI / "cohort_days.parquet")
        .drop("first_icu_start", "first_icu_end")
        .join(cohort.select("hospitalization_id", "age_at_admission",
                            pl.col("imv_outcome_time").alias("episode_end"), "extubation_time"),
              on="hospitalization_id", how="left")
    )
    wide = pl.read_parquet(
        PHI / "wide_dataset.parquet",
        columns=["hospitalization_id", "recorded_dttm", "icu_day", "device_category", "max_paralytics", "nee", "rass",
                 "gcs_total", "fio2_set", "peep_set", "nee_unconverted", "expiry_row"]
        + P("medications.sedatives") + P("medications.opioids") + P("medications.paralytics"))
    assessments = pl.read_parquet(
        PHI / "assessments_cohort.parquet",
        columns=["hospitalization_id", "recorded_dttm", "assessment_category", "numerical_value", "categorical_value"])
    print(f"ICU days: {icu_days.height:,}; ventilator days: {icu_days['is_vent_day'].sum():,}")
    return assessments, cohort, icu_days, wide


@app.cell
def _(P, icu_days, rules, wide):
    # Eligibility (P26, 1.8)
    eligible = rules.eligibility(wide, icu_days, P)
    print(f"SAT-eligible days: {eligible['is_eligible'].sum():,}; on opioids only: {eligible['opioid_only'].sum():,}; "
          f"not known: {eligible['is_indeterminate'].sum():,}")
    return (eligible,)


@app.cell
def _(P, assessments, cohort, eligible, icu_days, pl, rules, trials, wide):
    # Delivery (P27, 1.10, 1.11), awakening (1.23-1.25), flowsheet label (P32, 1.14-1.17), outcome (P34)
    _delivered = rules.delivery(wide, eligible, P)
    _parts = [
        rules.sensitivities(wide, _delivered, icu_days, P),
        rules.awakening(wide, _delivered, assessments, cohort, P),
        trials.flowsheet_days(assessments, eligible, "sat", P),
        trials.day_outcome(eligible, cohort, P),
    ]
    sat = _delivered
    for _part in _parts:
        sat = sat.join(_part, on="hosp_id_icu_day", how="left")
    for _flag in ("SAT_primary_delivery", "SAT_modified_delivery", "sat_ground_truth"):
        print(f"{_flag}: {sat.filter('is_eligible', pl.col(_flag) == 1).height:,} of the eligible days")
    return (sat,)


@app.cell
def _(BATCH_SIZE, P, PHI, cfg, instant, pl, sat, trials, versions, wide, worst_sofa):
    # Prior calendar day (P35-P41): SOFA from clifpy, the rest from the wide table
    _midnight = pl.col("icu_day_date").cast(pl.Datetime("us"))
    _tz = cfg["timezone"]
    _sofa = worst_sofa(
        sat.select("hospitalization_id", "hosp_id_icu_day", instant(_midnight, _tz).alias("start_dttm"),
                   instant(_midnight + pl.duration(days=1), _tz).alias("end_dttm")),
        "hosp_id_icu_day", str(PHI / "clif_cohort"), _tz, cfg.get("sofa_batch_size", BATCH_SIZE),
    )
    _sofa_prior = (
        sat.select("hospitalization_id", "hosp_id_icu_day", "icu_day")
        .join(_sofa.select("hosp_id_icu_day", pl.col("sofa_total").alias("sofa_prior")), on="hosp_id_icu_day")
        .select("hospitalization_id", pl.col("icu_day") + 1, "sofa_prior")
    )
    _key = ["hospitalization_id", "icu_day"]
    sat_days = (
        sat.join(_sofa_prior, on=_key, how="left").join(trials.prior_day(wide, P), on=_key, how="left")
        .drop("episode_end", "extubation_time").sort(_key)
    )
    assert sat_days["hosp_id_icu_day"].is_unique().all() and sat_days.height == sat.height, "one row per ICU day"
    # C11: R reads the day-level file from output_phi/analysis
    for _folder in (PHI / "sat_standard", PHI / "analysis" / "sat_standard"):
        _folder.mkdir(parents=True, exist_ok=True)
        versions.write(sat_days, _folder / "sat_day_level.parquet", P)
    print(f"sat_day_level.parquet: {sat_days.height:,} rows x {sat_days.width} columns")
    return (sat_days,)


@app.cell
def _(P, SHARE, SITE, cohort, cohort_rules, consort, json, pl, reports, rules, sat_days):
    # Shared files: counts only
    _flags = ["SAT_primary_delivery", "SAT_modified_delivery"]
    _doc = consort.diagram(
        "sat_days", "ABT-RISE SAT days", SITE,
        cohort_rules.vent_day_nodes(sat_days) + rules.consort_nodes(sat_days, cohort_rules.day_box, P),
        parameters={**P("night_window"), **P("sat")}, definitions_version=P("meta.definitions_version"),
        notes=["A day is counted at its first failed rule, in the order listed.",
               f"Conditions: invasive ventilation, continuous sedative or opioid, no paralytic, between "
               f"{P('night_window.start_hour'):02d}:00 and {P('night_window.end_hour'):02d}:00."],
    )
    print(f"CONSORT: {consort.save(_doc, SHARE)}")

    _vent = sat_days.filter("is_vent_day")
    _table, _raw = reports.table1(_vent, cohort, {
        "Overall": pl.lit(True), "SAT Eligible": pl.col("is_eligible"),
        "SAT Ineligible": ~pl.col("is_eligible") & ~pl.col("is_indeterminate"), "SAT Eligibility unknown": pl.col("is_indeterminate")})
    _table.write_csv(SHARE / "sat_standard" / "table1.csv")
    with open(SHARE / "sat_standard" / "table1.json", "w", encoding="utf-8") as _f:
        json.dump({"site": SITE, "groups": _raw}, _f, indent=2)

    _rates = reports.hospital_rates(sat_days, cohort, _flags + ["sat_ground_truth"], SITE)
    _rates.write_csv(SHARE / "sat_standard" / f"sat_stats_{SITE}.csv")
    with pl.Config(tbl_rows=60, tbl_cols=12, fmt_str_lengths=50):
        print(_table)
        print(_rates)

    _agreement = SHARE / "sat_standard" / "delivery_concordance_summary.csv"
    _charted = pl.any_horizontal(pl.col("sat_delivery_pass_fail_raw", "sat_delivery_performed_raw").is_not_null())
    if _vent.select(_charted.any()).item():
        reports.agreement(sat_days, _flags, "sat_ground_truth").write_csv(_agreement)
    else:
        _agreement.unlink(missing_ok=True)
        print("No SAT delivery flowsheet at this site: agreement table not written")
    return


if __name__ == "__main__":
    app.run()
