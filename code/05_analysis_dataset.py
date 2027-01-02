import marimo

__generated_with = "0.20.2"
app = marimo.App(width="full")


@app.cell
def _():
    # Step 05: two analysis files and local recurrent IMV transition intervals.
    #   File 1 (1.1-1.26): one row per ventilator day, from the step 03 and 04 day files.
    #   File 2 (2.1-2.22): one row per hospitalization of the cohort, from File 1 and the cohort.
    # Rules are in helper/analysis_files.py, numbers in config/abtrise_params.yaml.
    import polars as pl

    from helper import analysis_files as rules
    from helper import cohort as cohort_rules
    from helper import first_extubation, reports, sofa, versions
    from helper.params import PHI, RESULTS, load_params, load_site_config

    P, cfg = load_params(), load_site_config()
    SITE = cfg["site_name"]
    (PHI / "analysis").mkdir(parents=True, exist_ok=True)
    return (
        P,
        PHI,
        RESULTS,
        SITE,
        cfg,
        cohort_rules,
        first_extubation,
        pl,
        reports,
        rules,
        sofa,
        versions,
    )


@app.cell
def _(P, PHI, pl, versions):
    _sat, _sbt = PHI / "sat_standard" / "sat_day_level.parquet", PHI / "sbt_both_stabilities" / "sbt_day_level.parquet"
    versions.require_current(P, PHI / "cohort.parquet", PHI / "wide_dataset.parquet", _sat, _sbt)
    cohort, sat_days, sbt_days = pl.read_parquet(PHI / "cohort.parquet"), pl.read_parquet(_sat), pl.read_parquet(_sbt)
    if set(sat_days["hosp_id_icu_day"]) != set(sbt_days["hosp_id_icu_day"]):
        raise ValueError("sat_day_level.parquet and sbt_day_level.parquet hold different days: run steps 03 and 04 again")
    wide = pl.read_parquet(
        PHI / "wide_dataset.parquet",
        columns=["hospitalization_id", "recorded_dttm", "fio2_set", "peep_set", "nee", "nee_unconverted", "max_paralytics", "expiry_row"]
        + P("medications.sedatives") + P("medications.opioids")).filter(~pl.col("expiry_row"))
    print(f"Cohort: {cohort.height:,} hospitalizations; ventilator days: {sat_days['is_vent_day'].sum():,}")
    return cohort, sat_days, sbt_days, wide


@app.cell
def _(P, PHI, cohort, pl, rules, sofa, wide):
    # First hours after intubation (2.19). SOFA from step 02b.
    _start = cohort.select("hospitalization_id", "intubation_time_instant").drop_nulls()
    _sofa = sofa.read_sofa(PHI / sofa.FIRST_FILE, _start["hospitalization_id"], P)
    first = (
        _start.select("hospitalization_id")
        .join(_sofa.select("hospitalization_id", pl.col("sofa_total").alias("SOFA_24h")), on="hospitalization_id", how="left")
        .join(rules.first_hours(wide, cohort, P), on="hospitalization_id", how="left")
    )
    return (first,)


@app.cell
def _(P, PHI, RESULTS, SITE, cohort, cohort_rules, first_extubation, pl, rules, sbt_days):
    # Final liberation and recurrent IMV transitions through day 28 (2.12).
    if "intubation_time_instant" not in cohort.columns:
        raise ValueError("Rebuild from step 01 to retain time zones for elapsed VFD-28")
    _clock = cohort.select("hospitalization_id", "discharge_category", "imv_outcome",
                           pl.col("^.*_instant$").name.map(lambda x: x.removesuffix("_instant")))
    _resp = pl.read_parquet(
        PHI / "resp_waterfall_cohort.parquet",
        columns=["hospitalization_id", "recorded_dttm", "device_category", "tracheostomy"])
    _episodes = cohort_rules.all_episodes(_resp, P)
    outcome, _states = rules.outcomes(_episodes, _clock, P)
    outcome = outcome.join(rules.deaths_only(_episodes, _clock, P), on="hospitalization_id", validate="1:1")
    _states.write_parquet(PHI / "analysis" / "imv_states.parquet")

    # Analysis 3: how the first ventilation ended, by the main rule and by each check (D-73, D-74)
    outcome = outcome.join(first_extubation.file2_columns(_clock, P), on="hospitalization_id", validate="1:1")
    # Shared, counts only (D-75): the endings, the limits of the death records, what followed the first
    # extubation, and what followed a trial. The day file is in local time, so its windows use the local cohort.
    _groups = first_extubation.before_extubation(cohort, sbt_days, P)
    _tables = {
        "a3_endings": first_extubation.ending_counts(_clock, sbt_days, P),
        "a3_death_records": first_extubation.discharged_alive(_clock, P),
        "a3_reintubation": first_extubation.reintubation_table(_clock, _groups, _episodes, P),
        "a3_trials_followed": first_extubation.trials_followed(cohort, sbt_days, P)}
    for _name, _table in _tables.items():
        _table.select(pl.lit(SITE).alias("site"), pl.all()).write_csv(RESULTS / "outcome_counts" / f"{_name}_{SITE}.csv")
        with pl.Config(tbl_rows=40, fmt_str_lengths=60):
            print(_name, _table)
    if _open := rules.without_an_outcome(cohort):
        print(f"No 28-day outcome, because of the discharge category: {_open}. Map every category that is not a CLIF name.")
    return (outcome,)


@app.cell
def _(P, PHI, cohort, first, outcome, pl, rules, sat_days, sbt_days, versions):
    file1 = rules.file1(sat_days, sbt_days, cohort, P)
    file2 = rules.file2(file1, cohort, sat_days, sbt_days, first, outcome, P)
    assert file1.select(pl.struct("hospitalization_id", "vent_day").is_unique().all()).item(), "one row per ventilator day"
    assert file2["hospitalization_id"].is_unique().all() and file2.height == cohort.height, "one row per hospitalization"
    assert file1.height == sat_days["is_vent_day"].sum(), "every ventilator day is in File 1"
    versions.write(file1, PHI / "analysis" / "file1_person_period.parquet", P)
    versions.write(file2, PHI / "analysis" / "file2_hospitalization_level.parquet", P)
    print(f"File 1: {file1.height:,} rows x {file1.width} columns, {file1['hospitalization_id'].n_unique():,} hospitalizations")
    print(f"File 2: {file2.height:,} rows x {file2.width} columns, {(file2['n_vent_days'] > 0).sum():,} with ventilator days")
    return file1, file2


@app.cell
def _(RESULTS, SITE, cohort, pl, reports, sat_days, sbt_days):
    # Shared, counts only: trials, extubations and deaths before a patient was first eligible (D-68)
    _before = pl.concat([reports.before_eligibility(sat_days, cohort, "sat"), reports.before_eligibility(sbt_days, cohort, "sbt")])
    _before.write_csv(RESULTS / "outcome_counts" / f"before_eligibility_{SITE}.csv")
    with pl.Config(tbl_rows=40, fmt_str_lengths=80):
        print(_before)
    return


@app.cell
def _(RESULTS, SITE, file1, file2, pl, rules):
    # Shared: counts only. Every column, its type and how often it is empty.
    _summary = rules.column_summary({"file1": file1, "file2": file2})
    _summary.write_csv(RESULTS / "data_checks" / f"analysis_files_columns_{SITE}.csv")
    with pl.Config(tbl_rows=120, fmt_str_lengths=40):
        print(_summary.filter(pl.col("n_missing") > 0))
    return


if __name__ == "__main__":
    app.run()
