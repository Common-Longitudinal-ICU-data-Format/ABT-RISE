import marimo

__generated_with = "0.20.2"
app = marimo.App(width="medium")


@app.cell
def _():
    # Step 01: build the cohort.
    # clifpy loads, fills the ventilator table, converts doses and scores Charlson.
    # Study rules are in cohort.py and cohort_tables.py.
    # Every threshold and list is in config/abtrise_params.yaml.
    import json

    import clifpy
    import polars as pl
    from clifpy.utils.unit_converter import convert_dose_units_by_med_category

    from helper import cohort as rules
    from helper import cohort_tables as tables
    from helper import consort, disclosure, sofa, versions
    from helper.comorbidity import calculate_cci
    from helper.elements import (
        AUDIT_SCHEMA,
        columns_at_site,
        names_at_site,
        site_wall_clock,
        standardize,
    )
    from helper.params import PHI, RESULTS, SHARE, all_medications, load_params, load_site_config

    P = load_params()
    cfg = load_site_config()
    SITE = cfg["site_name"]
    CLIF_COHORT = PHI / "clif_cohort"  # cohort rows, needed columns only; read by clifpy SOFA
    disclosure.start_run(PHI, SHARE)  # empty folders; the results of the run before are kept in output/intermediate_phi/
    CLIF_COHORT.mkdir(parents=True, exist_ok=True)
    sofa.discard(PHI)  # the scores of an earlier cohort
    # Arguments shared by every clifpy from_file() call
    SOURCE = {
        "data_directory": cfg["data_directory"], "filetype": cfg["filetype"], "timezone": cfg["timezone"],
        "output_directory": str(PHI / "clifpy"), "clif_version": P("meta.clif_version"),
    }
    audit = []
    return (
        AUDIT_SCHEMA,
        CLIF_COHORT,
        P,
        PHI,
        RESULTS,
        SITE,
        SOURCE,
        all_medications,
        audit,
        cfg,
        calculate_cci,
        clifpy,
        columns_at_site,
        consort,
        convert_dose_units_by_med_category,
        json,
        names_at_site,
        pl,
        rules,
        site_wall_clock,
        sofa,
        standardize,
        tables,
        versions,
    )


@app.cell
def _(P, SITE, SOURCE, audit, cfg, clifpy, columns_at_site, pl, rules, standardize):
    # Who is in the study, and the index ICU stay (P1-P3)
    _hosp = clifpy.Hospitalization.from_file(columns=columns_at_site("hospitalization", cfg, P), **SOURCE)
    _adt = clifpy.Adt.from_file(columns=columns_at_site("adt", cfg, P), **SOURCE)
    _resp = clifpy.RespiratorySupport.from_file(columns=columns_at_site("respiratory_support", cfg, P), **SOURCE)
    adt = standardize(_adt.data, "adt", P, audit)
    resp_all = standardize(_resp.data, "respiratory_support", P, audit)
    _stays = standardize(_hosp.data, "hospitalization", P, audit)
    _candidates, _nodes = rules.select_cohort(_stays, adt, resp_all, P, SITE)
    _patient = clifpy.Patient.from_file(columns=columns_at_site("patient", cfg, P), **SOURCE)
    _patients = standardize(_patient.data, "patient", P, audit)
    _candidates = _candidates.join(rules.local_death_time(_patients, cfg["timezone"]), on="patient_id", how="left")

    # The first ICU ventilation, followed from intubation to its outcome (P5-P8, P30)
    _table = clifpy.RespiratorySupport.from_file(
        columns=columns_at_site("respiratory_support", cfg, P),
        filters={"hospitalization_id": _candidates["hospitalization_id"].to_list()}, **SOURCE)
    resp_source = _table.data
    _table.data = rules.known_devices(resp_all, P).filter(pl.col("hospitalization_id").is_in(_candidates["hospitalization_id"].to_list()))
    if "respiratory_support" in P("cleaning.clifpy_outlier_tables"):
        clifpy.apply_outlier_handling(_table)
    resp = _table.waterfall(bfill=P("imv.waterfall_bfill"), verbose=False).data
    episodes = rules.imv_episodes(resp, P)
    index_episode = rules.index_episodes(episodes, _candidates, P)
    members, _more = rules.follow_ventilation(_candidates, index_episode, resp, adt, P)
    consort_nodes = _nodes + _more
    cohort_ids = members["hospitalization_id"].to_list()
    resp, episodes, index_episode, resp_source = (
        x.filter(pl.col("hospitalization_id").is_in(cohort_ids)) for x in (resp, episodes, index_episode, resp_source))
    # Every hospitalization of these patients: another one can give the weight for a dose (P9, D-79)
    patient_stays = (_stays.filter(pl.col("patient_id").is_in(members["patient_id"].unique().implode()))
                     .select("hospitalization_id", "patient_id", "admission_dttm")
                     .join(_patients.select("patient_id", "sex_category").unique("patient_id"), on="patient_id", how="left"))
    print(f"Cohort: {members.height:,} hospitalizations")
    return adt, cohort_ids, consort_nodes, episodes, index_episode, members, patient_stays, resp, resp_all, resp_source


@app.cell
def _(CLIF_COHORT, P, PHI, episodes, index_episode, members, pl, resp, resp_source, rules, site_wall_clock, sofa):
    # Ventilation episodes, intubation and extubation (P5-P8, P30)
    sofa.source_rows(resp_source, "respiratory_support", P).write_parquet(CLIF_COHORT / "clif_respiratory_support.parquet")
    resp.write_parquet(PHI / "resp_waterfall_cohort.parquet")
    site_wall_clock(
        episodes.join(index_episode.select("hospitalization_id", "imv_episode_num", pl.lit(True).alias("is_index_episode")),
                      on=["hospitalization_id", "imv_episode_num"], how="left")
        .with_columns(pl.col("is_index_episode").fill_null(False))
    ).write_parquet(PHI / "imv_episodes.parquet")
    _in_index_icu = (
        resp.join(members.select("hospitalization_id", "first_icu_start", "first_icu_end"), on="hospitalization_id")
        .filter(pl.col("recorded_dttm").is_between(pl.col("first_icu_start"), pl.col("first_icu_end")))
    )
    ventilation = (
        rules.first_episode(index_episode, resp, members, P)
        .join(rules.count_episodes(resp, P, "mv_count_in_whole_hospitalization"), on="hospitalization_id", how="left")
        .join(rules.count_episodes(_in_index_icu, P, "mv_count_in_index_icu_stay"), on="hospitalization_id", how="left")
        .with_columns(pl.col("mv_count_in_whole_hospitalization", "mv_count_in_index_icu_stay").fill_null(1))
    )
    print(f"IMV episodes: {episodes.height:,}; index episodes closed by extubation: {ventilation['extubation_flag'].sum():,}")
    # One row per ICU day, with its night window and vent-day status (P24, P33)
    days = rules.icu_days(members.join(ventilation, on="hospitalization_id"), resp, P)
    site_wall_clock(days).write_parquet(PHI / "cohort_days.parquet")
    print(f"ICU days: {days.height:,}; vent days: {days['is_vent_day'].sum():,}")
    return days, ventilation


@app.cell
def _(CLIF_COHORT, P, PHI, SOURCE, audit, cfg, clifpy, cohort_ids, columns_at_site, names_at_site, rules, site_wall_clock, sofa, standardize):
    # Vitals (P9, IN6)
    _wanted = P("vitals.wide_categories") + [P("vitals.weight_category"), P("vitals.height_category")]
    _table = clifpy.Vitals.from_file(
        columns=columns_at_site("vitals", cfg, P),
        filters={"hospitalization_id": cohort_ids, "vital_category": names_at_site("vitals", _wanted, cfg, P)}, **SOURCE)
    sofa.source_rows(_table.data, "vitals", P).write_parquet(CLIF_COHORT / "clif_vitals.parquet")
    if "vitals" in P("cleaning.clifpy_outlier_tables"):
        clifpy.apply_outlier_handling(_table)
    vitals = standardize(_table.data, "vitals", P, audit, _wanted)
    site_wall_clock(vitals).write_parquet(PHI / "vitals_cohort.parquet")
    body = rules.body_size(vitals, P)
    print(f"Vitals: {vitals.height:,} rows")
    return body, vitals


@app.cell
def _(CLIF_COHORT, P, PHI, SOURCE, audit, cfg, clifpy, cohort_ids, columns_at_site, names_at_site, site_wall_clock, sofa, standardize):
    # SOFA labs (IN9)
    _wanted = P("labs.wide_categories")
    _table = clifpy.Labs.from_file(
        columns=columns_at_site("labs", cfg, P),
        filters={"hospitalization_id": cohort_ids, "lab_category": names_at_site("labs", _wanted, cfg, P)}, **SOURCE)
    sofa.source_rows(_table.data, "labs", P).write_parquet(CLIF_COHORT / "clif_labs.parquet")
    if "labs" in P("cleaning.clifpy_outlier_tables"):
        clifpy.apply_outlier_handling(_table)
    _labs = standardize(_table.data, "labs", P, audit, _wanted)
    site_wall_clock(_labs).write_parquet(PHI / "labs_cohort.parquet")
    print(f"Labs: {_labs.height:,} rows")
    return


@app.cell
def _(
    CLIF_COHORT,
    P,
    PHI,
    RESULTS,
    SITE,
    SOURCE,
    all_medications,
    audit,
    cfg,
    clifpy,
    cohort_ids,
    columns_at_site,
    convert_dose_units_by_med_category,
    names_at_site,
    patient_stays,
    pl,
    site_wall_clock,
    sofa,
    standardize,
    tables,
    vitals,
):
    # Continuous medications in common units (P10, P11, C9)
    _wanted = all_medications(P)
    _table = clifpy.MedicationAdminContinuous.from_file(
        columns=columns_at_site("medication_admin_continuous", cfg, P),
        filters={"hospitalization_id": cohort_ids,
                 "med_category": names_at_site("medication_admin_continuous", _wanted, cfg, P)}, **SOURCE)
    sofa.source_rows(_table.data, "medication_admin_continuous", P).write_parquet(CLIF_COHORT / "clif_medication_admin_continuous.parquet")
    if "medication_admin_continuous" in P("cleaning.clifpy_outlier_tables"):
        clifpy.apply_outlier_handling(_table)
    # Weights (P9): this hospitalization, and the other hospitalizations of the same patients
    _weight = P("vitals.weight_category")
    _other = clifpy.Vitals.from_file(
        columns=columns_at_site("vitals", cfg, P),
        filters={"hospitalization_id": sorted(set(patient_stays["hospitalization_id"]) - set(cohort_ids)) or ["none"],
                 "vital_category": names_at_site("vitals", [_weight], cfg, P)}, **SOURCE)
    if "vitals" in P("cleaning.clifpy_outlier_tables"):
        clifpy.apply_outlier_handling(_other)
    _weights = pl.concat([vitals, standardize(_other.data, "vitals", P, [])], how="diagonal_relaxed").filter(
        pl.col("vital_category") == _weight)
    _stand_ins = tables.stand_in_weights(_weights, patient_stays, cohort_ids, P)   # no weight anywhere (D-80)
    _converted, _ = convert_dose_units_by_med_category(
        med_df=standardize(_table.data, "medication_admin_continuous", P, audit, _wanted),
        vitals_df=pl.concat([_weights, _stand_ins], how="diagonal_relaxed"),
        preferred_units=P("medications.preferred_units"),
        weight_fallbacks=tuple(P("medications.weight_fallbacks")),
        hospitalization_df=patient_stays,
        override=True,
    )
    _meds = tables.null_failed_doses(tables.name_stand_in_weights(_converted, _stand_ins), P)
    site_wall_clock(_meds).write_parquet(PHI / "meds_cohort.parquet")
    _counts = tables.conversion_counts(_meds)
    _counts.write_csv(RESULTS / "data_checks" / f"dose_conversion_counts_{SITE}.csv")
    tables.medication_units(_meds, P).write_csv(RESULTS / "data_checks" / f"medication_units_{SITE}.csv")
    print("Weight used for the dose conversion:", dict(_meds["_weight_source"].fill_null("no weight found").value_counts().iter_rows()))
    print(f"Medications: {_meds.height:,} rows; not converted: {_meds.filter(pl.col('_convert_status') != 'success').height:,}")
    return


@app.cell
def _(
    CLIF_COHORT,
    P,
    PHI,
    RESULTS,
    SITE,
    SOURCE,
    audit,
    cfg,
    clifpy,
    cohort_ids,
    columns_at_site,
    names_at_site,
    site_wall_clock,
    sofa,
    standardize,
    tables,
):
    # SAT / SBT flowsheets, RASS and GCS (P12, C5)
    _wanted = P("assessments.flowsheet_categories") + P("assessments.score_categories")
    _table = clifpy.PatientAssessments.from_file(
        columns=columns_at_site("patient_assessments", cfg, P),
        filters={"hospitalization_id": cohort_ids,
                 "assessment_category": names_at_site("patient_assessments", _wanted, cfg, P)}, **SOURCE)
    _charted = standardize(_table.data, "patient_assessments", P, audit, _wanted)
    sofa.source_rows(_table.data, "patient_assessments", P).write_parquet(CLIF_COHORT / "clif_patient_assessments.parquet")
    tables.charting_matrix(_charted, P, SITE).write_csv(RESULTS / "data_checks" / f"flowsheet_charting_matrix_{SITE}.csv")
    tables.flowsheet_names(_charted, P).write_csv(RESULTS / "data_checks" / "sat_sbt_assessment_category_name_counts.csv")
    _assessments = tables.read_flowsheets(_charted, P, SITE)
    site_wall_clock(_assessments).write_parquet(PHI / "assessments_cohort.parquet")
    print(f"Assessments: {_assessments.height:,} rows")
    return


@app.cell
def _(P, RESULTS, SITE, SOURCE, audit, calculate_cci, cfg, clifpy, cohort_ids, columns_at_site, pl, standardize):
    # Charlson index from ICD-10 rows (P42, C10)
    _table = clifpy.HospitalDiagnosis.from_file(
        columns=columns_at_site("hospital_diagnosis", cfg, P), filters={"hospitalization_id": cohort_ids}, **SOURCE)
    _dx = standardize(_table.data, "hospital_diagnosis", P, audit)
    (
        _dx.group_by("diagnosis_code_format")
        .agg(pl.len().alias("n_rows"), pl.col("hospitalization_id").n_unique().alias("n_hospitalizations"))
        .sort("n_rows", "diagnosis_code_format", descending=[True, False])
        .write_csv(RESULTS / "data_checks" / f"diagnosis_code_formats_{SITE}.csv")
    )
    charlson = calculate_cci(_dx, P)
    return (charlson,)


@app.cell
def _(
    P,
    PHI,
    adt,
    body,
    charlson,
    members,
    pl,
    resp_all,
    rules,
    site_wall_clock,
    ventilation,
    versions,
):
    # One row per cohort hospitalization
    _n_resp = (
        resp_all.join(members.select("hospitalization_id", "first_icu_start", "first_icu_end"), on="hospitalization_id")
        .filter(pl.col("recorded_dttm").is_between(pl.col("first_icu_start"), pl.col("first_icu_end")))
        .group_by("hospitalization_id").agg(pl.len().alias("n_resp_records_first_icu"))
    )
    cohort = (
        members
        .join(_n_resp, on="hospitalization_id", how="left")
        .join(ventilation, on="hospitalization_id", how="left")
        .join(body, on="hospitalization_id", how="left")
        .join(rules.icu_details(adt, members, P), on="hospitalization_id", how="left")
        .join(charlson, on="hospitalization_id", how="left")
        .with_columns(
            rules.hours(pl.col("discharge_dttm") - pl.col("admission_dttm")).alias("hospital_los_hours"),
            rules.hours(pl.col("first_icu_end") - pl.col("first_icu_start")).alias("first_icu_los_hours"),
            pl.coalesce("post_icu_location", "discharge_category").alias("post_icu_location"),
            pl.col("n_icd10cm_rows").fill_null(0),
        )
        .pipe(rules.death_columns, P)
        .sort("hospitalization_id")
    )
    assert cohort["hospitalization_id"].is_unique().all(), "cohort must have one row per hospitalization"
    # Keep absolute instants for elapsed endpoints across daylight-saving changes.
    # The study day and medication files still use the local wall clock.
    _times = ["admission_dttm", "intubation_time", "imv_outcome_time", "discharge_dttm", "death_dttm"]
    _with_instants = site_wall_clock(cohort).hstack(cohort.select(pl.col(_times).name.suffix("_instant")))
    versions.write(_with_instants, PHI / "cohort.parquet", P)
    print(f"cohort.parquet: {cohort.height:,} rows x {cohort.width} columns")
    print(
        f"CCI scored: {cohort['cci_score'].len() - cohort['cci_score'].null_count():,}; "
        f"missing (no qualifying diagnosis rows): {cohort['cci_score'].null_count():,}"
    )
    return (cohort,)


@app.cell
def _(AUDIT_SCHEMA, P, RESULTS, SITE, audit, cfg, cohort, consort, consort_nodes, days, json, pl, rules, tables):
    # Shared files: counts only
    _notes = ["A hospitalization is counted at its first failed rule, in the order listed."]
    if SITE.lower() in P("cohort.date_filter_exempt_sites"):
        _notes.append(f"{SITE}: admission dates are shifted, so the study-period rule was not applied.")
    _doc = consort.diagram(
        "cohort", "ABT-RISE cohort", SITE, consort_nodes + rules.outcome_panels(cohort),
        parameters={**P("cohort"), **P("imv"), **P("death")},
        definitions_version=P("meta.definitions_version"), notes=_notes,
    )
    print(f"CONSORT: {consort.save(_doc, RESULTS / 'flow_diagrams')}")
    _night = f"{P('night_window.start_hour'):02d}:00–{P('night_window.end_hour'):02d}:00"
    _days_doc = consort.diagram(
        "vent_days", "ABT-RISE ventilator days", SITE, rules.vent_day_nodes(days),
        parameters={**P("night_window"), **P("imv")}, definitions_version=P("meta.definitions_version"),
        notes=[f"Night window: {_night}, starting on the evening before the day.", _notes[0].replace("hospitalization", "day")],
    )
    print(f"CONSORT: {consort.save(_days_doc, RESULTS / 'flow_diagrams')}")

    _audit = pl.DataFrame(audit, schema=AUDIT_SCHEMA)
    _audit.write_csv(RESULTS / "data_checks" / f"data_element_audit_{SITE}.csv")
    print("Data elements not available at this site:")
    for _row in _audit.filter(pl.col("status") != "ok").iter_rows(named=True):
        print(f"  {_row['table']}.{_row['element']}: {_row['status']}")
    with open(RESULTS / f"export_metadata_{SITE}.json", "w", encoding="utf-8") as _f:
        json.dump(tables.export_metadata(cfg, P), _f, indent=2)
    return


if __name__ == "__main__":
    app.run()
