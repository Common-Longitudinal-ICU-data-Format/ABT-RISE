"""Canonicalization of discrete CLIF vocabulary values."""
from datetime import UTC, datetime

import polars as pl
import pytest
from clifpy.schemas import load_schema
from clifpy.utils.crosswalk import load_crosswalk, normalize_category_value

from helper.elements import ROW_TIME, canonical_value, standardize, usable, without_nan
from helper.params import load_params

P = load_params()


def test_standardize_canonicalizes_category_format_and_mode_name():
    diagnoses = standardize(
        pl.DataFrame({
            "hospitalization_id": ["H1"],
            "diagnosis_code": ["E11.22"],
            "diagnosis_code_format": [" ICD10CM "],
        }),
        "hospital_diagnosis",
        P,
        [],
    )
    respiratory = standardize(
        pl.DataFrame({
            "hospitalization_id": ["H1"],
            "recorded_dttm": [datetime(2024, 1, 1, tzinfo=UTC)],
            "device_category": [" IMV "],
            "mode_name": [" T-PIECE "],
        }),
        "respiratory_support",
        P,
        [],
    )

    assert diagnoses["diagnosis_code"].to_list() == ["E11.22"]
    assert diagnoses["diagnosis_code_format"].to_list() == ["icd10cm"]
    assert respiratory["device_category"].to_list() == ["imv"]
    assert respiratory["mode_name"].to_list() == ["t-piece"]


@pytest.mark.parametrize("table, column", [
    ("hospitalization", "discharge_category"), ("adt", "location_category"),
    ("respiratory_support", "device_category"), ("respiratory_support", "mode_category"),
])
def test_every_name_of_clif_3_0_reads_as_its_name_in_2_1(table, column):
    """Against clifpy's own list of both versions, so that a site gets the same result with either."""
    names = next(c["permissible_values"] for c in load_schema(table, "2.1")["columns"] if c["name"] == column)
    renamed = load_crosswalk()["renames"].get(table, {}).get(column, {})
    for name in names:
        new = renamed.get(name, normalize_category_value(name))
        assert canonical_value(new, column, P) == canonical_value(name, column, P), (name, new)


def test_standardize_preserves_demographic_display_categories():
    patient = standardize(
        pl.DataFrame({
            "patient_id": ["P1"],
            "death_dttm": [None],
            "sex_category": ["Male"],
        }),
        "patient",
        P,
        [],
    )

    assert patient["sex_category"].to_list() == ["Male"]


def test_a_value_that_is_not_a_number_is_no_value():
    """In polars a NaN is larger than any number: it would read as a running dose, or as a patient who is awake."""
    assert without_nan(pl.DataFrame({"a": [float("nan"), 1.5], "b": ["x", "y"]})).rows() == [(None, "x"), (1.5, "y")]
    rows = pl.DataFrame({"hospitalization_id": ["H1", "H1"], "assessment_category": ["rass", "rass"], "numerical_value": [float("nan"), -2.0],
                         "recorded_dttm": [datetime(2024, 1, 1, tzinfo=UTC)] * 2})
    assert standardize(rows, "patient_assessments", P, [])["numerical_value"].to_list() == [None, -2.0]


@pytest.mark.parametrize("table", ROW_TIME)
def test_a_row_without_its_time_is_left_out_and_counted(table):
    """Some sites have such rows. They cannot be placed in a stay, and they stopped step 01 (b8b65f6, JHU_Hot_Fix)."""
    time = ROW_TIME[table]
    rows = pl.DataFrame({"hospitalization_id": ["H1", "H2"], time: [datetime(2024, 1, 1, tzinfo=UTC), None]})
    audit = []
    assert usable(rows, table)["hospitalization_id"].to_list() == ["H1"]
    assert standardize(rows, table, P, audit)["hospitalization_id"].to_list() == ["H1"]
    assert next(a for a in audit if a["element"] == time)["pct_of_rows"] == 50.0


def test_a_patient_without_a_death_time_stays():
    patients = pl.DataFrame({"patient_id": ["P1"], "death_dttm": [None]}, schema_overrides={"death_dttm": pl.Datetime("ns", "UTC")})
    assert usable(patients, "patient").height == standardize(patients, "patient", P, []).height == 1


def test_times_in_nanoseconds_become_microseconds():
    """JHU stores them so. All later steps calculate in microseconds (a213a1c, JHU_Hot_Fix)."""
    at = datetime(2024, 1, 1, 5, tzinfo=UTC)
    rows = pl.DataFrame({"patient_id": ["P1"], "death_dttm": [at]}, schema_overrides={"death_dttm": pl.Datetime("ns", "UTC")})
    assert standardize(rows, "patient", P, []).select("death_dttm").to_dict(as_series=False) == {"death_dttm": [at]}
    assert standardize(rows, "patient", P, []).schema["death_dttm"] == pl.Datetime("us", "UTC")
