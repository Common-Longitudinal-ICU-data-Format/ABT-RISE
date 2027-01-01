"""CCI selection and scoring behavior."""
import sys
from pathlib import Path

import polars as pl
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "code"))
from helper.comorbidity import calculate_cci  # noqa: E402
from helper.elements import standardize  # noqa: E402
from helper.params import load_params  # noqa: E402


P = load_params()


def test_calculate_cci_normalizes_diagnosis_format_before_scoring():
    diagnoses = pl.DataFrame({
        "hospitalization_id": ["H1", "H1", "H2"],
        "diagnosis_code": ["E11.22", "I25.10", "B20"],
        "diagnosis_code_format": [" icd10cm ", "ICD10CM", "IcD10cM"],
    })

    result = calculate_cci(diagnoses, P).sort("hospitalization_id")

    assert result["hospitalization_id"].to_list() == ["H1", "H2"]
    assert result["n_icd10cm_rows"].to_list() == [2, 1]
    assert result["cci_score"].to_list() == [1, 4]


def test_calculate_cci_fails_when_diagnoses_exist_but_format_is_unsupported():
    diagnoses = pl.DataFrame({
        "hospitalization_id": ["H1"],
        "diagnosis_code": ["250.00"],
        "diagnosis_code_format": ["ICD9CM"],
    })

    with pytest.raises(ValueError, match="No diagnosis rows match CCI format"):
        calculate_cci(diagnoses, P)


@pytest.mark.parametrize("label", ["ICD-10-CM", "icd10", " ICD10CM "])
def test_every_spelling_of_icd_10_is_read(label):
    """Rules document of 2026-12-23, V7."""
    rows = pl.DataFrame({"hospitalization_id": ["H1"], "diagnosis_code": ["E11.22"], "diagnosis_code_format": [label]})
    assert calculate_cci(standardize(rows, "hospital_diagnosis", P, []), P)["cci_score"].to_list() == [1]
