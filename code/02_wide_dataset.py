import marimo

__generated_with = "0.20.2"
app = marimo.App(width="full")


@app.cell
def _():
    # Step 02: one table with every data element side by side, one row per charted time.
    # It covers the index ICU stay and the followed ventilation, also outside the ICU.
    # It only joins and carries values forward. Ventilator days come from step 01;
    # eligibility and delivery are decided in steps 03 and 04.
    # Rules are in helper/wide.py, lists and switches in config/abtrise_params.yaml.
    import polars as pl

    from helper import versions
    from helper import wide as rules
    from helper.elements import site_wall_clock
    from helper.params import ROOT, load_params, load_site_config

    P, SITE = load_params(), load_site_config()["site_name"]
    PHI = ROOT / "output_phi"
    versions.require_current(P, PHI / "cohort.parquet")
    cohort = pl.read_parquet(
        PHI / "cohort.parquet",
        columns=["hospitalization_id", "first_icu_start", "first_icu_end", "intubation_time", "imv_outcome_time"])
    print(f"Cohort: {cohort.height:,} hospitalizations")
    return P, PHI, ROOT, SITE, cohort, pl, rules, site_wall_clock, versions


@app.cell
def _(P, PHI, cohort, pl, rules, site_wall_clock):
    # Ventilator (P21), already filled by the clifpy waterfall in step 01
    _columns = ["hospitalization_id", "recorded_dttm"] + P("wide.resp_text_columns") + P("wide.resp_numeric_columns")
    _resp = site_wall_clock(pl.read_parquet(PHI / "resp_waterfall_cohort.parquet", columns=_columns))
    resp = rules.ventilator(rules.in_followed_time(_resp, cohort), P)
    print(f"Ventilator: {resp.height:,} times")
    return (resp,)


@app.cell
def _(P, PHI, cohort, pl, rules):
    # SpO2 and MAP (P20), SOFA labs
    _vitals = pl.read_parquet(PHI / "vitals_cohort.parquet")
    vitals = rules.measurements(
        rules.in_followed_time(_vitals.filter(pl.col("vital_category").is_in(P("vitals.wide_categories"))), cohort),
        "vital_category", "vital_value", P("vitals.wide_categories"))
    _labs = pl.read_parquet(
        PHI / "labs_cohort.parquet",
        columns=["hospitalization_id", "lab_result_dttm", "lab_category", "lab_value_numeric"])
    labs = rules.measurements(
        rules.in_followed_time(_labs, cohort, "lab_result_dttm"),
        "lab_category", "lab_value_numeric", P("labs.wide_categories"))
    print(f"Vitals: {vitals.height:,} times; labs: {labs.height:,} times")
    return labs, vitals


@app.cell
def _(P, PHI, ROOT, SITE, cohort, pl, rules):
    # Continuous medications (P13-P15)
    _meds = pl.read_parquet(
        PHI / "meds_cohort.parquet",
        columns=["hospitalization_id", "admin_dttm", "med_category", "mar_action_category", "med_dose", "med_dose_converted"])
    meds = rules.doses(rules.in_followed_time(_meds, cohort, "admin_dttm"), P)
    print(f"Medications: {meds.height:,} times")
    # Shared file, counts only: how long running doses go without a newer entry (DEV-18)
    _gaps = rules.entry_gaps(meds, P)
    (ROOT / "output_to_share").mkdir(exist_ok=True)
    _gaps.write_csv(ROOT / "output_to_share" / f"dose_entry_gaps_{SITE}.csv")
    print(_gaps)
    return (meds,)


@app.cell
def _(P, PHI, cohort, pl, rules):
    # RASS and GCS (P23), SAT / SBT flowsheets as 1 / 0 and as charted text (P22)
    _rows = rules.in_followed_time(
        pl.read_parquet(
            PHI / "assessments_cohort.parquet",
            columns=["hospitalization_id", "recorded_dttm", "assessment_category", "numerical_value", "categorical_value"]),
        cohort)
    _is_score = pl.col("assessment_category").is_in(P("assessments.score_categories"))
    scores = rules.measurements(
        _rows.filter(_is_score), "assessment_category", "numerical_value", P("assessments.score_categories"))
    flowsheets = rules.flowsheets(_rows, P)
    print(f"Scores: {scores.height:,} times; flowsheets: {flowsheets.height:,} times")
    return flowsheets, scores


@app.cell
def _(P, PHI, cohort, flowsheets, labs, meds, pl, resp, rules, scores, versions, vitals):
    # Join on the charted time, then carry forward, then sum up the doses (P16-P19)
    _sources = [resp, vitals, labs, meds, scores, flowsheets]
    _wide = pl.concat([s.select(rules.KEY) for s in _sources]).unique()
    for _source in _sources:
        _wide = _wide.join(_source, on=rules.KEY, how="left")
    # Calendar day and ventilator day from step 01 (P24, P33)
    _days = pl.read_parquet(
        PHI / "cohort_days.parquet",
        columns=["hospitalization_id", "icu_day_date", "icu_day", "hosp_id_icu_day", "day_status", "is_vent_day", "vent_day"])

    def _finished(p):
        """The table with its doses carried forward and summed up, and the day of each row."""
        table = (
            rules.dose_summaries(rules.carry_forward(_wide, p), p)
            .with_columns(pl.col("recorded_dttm").dt.date().alias("icu_day_date"))
            .join(_days, on=["hospitalization_id", "icu_day_date"], how="left")
            .join(cohort, on="hospitalization_id", how="left")
            .with_columns(pl.col("icu_day_date").cast(pl.Datetime("us")))  # steps 03 and 04 add hours to it
            .sort(rules.KEY)
        )
        assert not table.select(rules.KEY).is_duplicated().any(), "one row per hospitalization and time"
        assert table["hosp_id_icu_day"].null_count() == 0, "every row must fall on a day of step 01"
        return table

    wide = _finished(P)
    versions.write(wide, PHI / "wide_dataset.parquet", P)
    # The same table with a running dose carried for 6 hours, for the sensitivity carry_6h (D-83)
    versions.write(_finished(P.replace(medications__carry_hours=P("sensitivity.carry_hours"))),
                   PHI / "wide_dataset_carry_6h.parquet", P)

    print(f"wide_dataset.parquet: {wide.height:,} rows x {wide.width} columns")
    print(f"Ventilator days with data: {wide.filter('is_vent_day')['hosp_id_icu_day'].n_unique():,}")
    print("Rows with a value, % (0.0 = not available at this site):")
    for _name, _missing in wide.null_count().row(0, named=True).items():
        print(f"  {_name:30s} {100 * (1 - _missing / wide.height):5.1f}")
    return


if __name__ == "__main__":
    app.run()
