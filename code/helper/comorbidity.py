"""Charlson Comorbidity Index helpers.

Why: the Charlson index sums chronic diseases that predict death (Charlson 1987, PMID 3558716). clifpy reads it
from ICD-10 codes (Quan 2005, PMID 16224307) with the updated weights (Quan 2011, PMID 21330339).
"""

import clifpy
import polars as pl

from helper.elements import canonical_value
from helper.params import Params


def calculate_cci(diagnoses: pl.DataFrame, p: Params) -> pl.DataFrame:
    """Score CCI from the configured diagnosis-code format.

    `standardize()` canonicalizes source formats before this function is called.
    Normalize here too so callers cannot silently lose records through casing or
    whitespace differences.
    """
    target_format = canonical_value(p("comorbidity.cci_code_format"), "diagnosis_code_format", p)
    normalized_format = pl.col("diagnosis_code_format").cast(pl.Utf8).str.strip_chars().str.to_lowercase()
    icd10 = diagnoses.filter(normalized_format == target_format)

    if diagnoses.height and not icd10.height:
        available = diagnoses.select(normalized_format.alias("diagnosis_code_format")).unique().to_series().drop_nulls().sort().to_list()
        raise ValueError(
            f"No diagnosis rows match CCI format '{target_format}'. "
            f"Available normalized formats: {available}"
        )

    rows = icd10.group_by("hospitalization_id").agg(pl.len().cast(pl.Int64).alias("n_icd10cm_rows"))
    if not icd10.height:
        return rows.with_columns(pl.lit(None, pl.Int64).alias("cci_score"))

    score = pl.DataFrame(clifpy.calculate_cci(icd10, hierarchy=p("comorbidity.cci_hierarchy")))
    return rows.join(score.select("hospitalization_id", pl.col("cci_score").cast(pl.Int64)), on="hospitalization_id")
