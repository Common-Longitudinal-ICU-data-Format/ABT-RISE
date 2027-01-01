"""Canonicalization of discrete CLIF vocabulary values."""
import sys
from pathlib import Path

import polars as pl

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "code"))
from helper.elements import standardize, without_nan  # noqa: E402
from helper.params import load_params  # noqa: E402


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
            "recorded_dttm": [None],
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
    rows = pl.DataFrame({"hospitalization_id": ["H1", "H1"], "assessment_category": ["rass", "rass"], "numerical_value": [float("nan"), -2.0]})
    assert standardize(rows, "patient_assessments", P, [])["numerical_value"].to_list() == [None, -2.0]
