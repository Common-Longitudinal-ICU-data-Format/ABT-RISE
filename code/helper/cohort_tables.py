"""Study rules applied after clifpy: failed dose conversions, flowsheet text, site reports.

Crosswalk: P11, P12, 3.3-3.5 and fixes C5, C9. Polars in, polars out.
"""
import hashlib
import importlib.metadata
import subprocess
from datetime import datetime

import polars as pl

from helper.localtime import local_date
from helper.params import PARAMS_PATH, ROOT, Params, all_medications

ID = "hospitalization_id"


# -- medications (P11, C9) ----------------------------------------------------
def null_failed_doses(converted: pl.DataFrame, p: Params) -> pl.DataFrame:
    if not p("medications.null_failed_nee_conversions"):
        return converted
    # clifpy keeps the original number when conversion fails, which is in the wrong unit.
    failed = pl.col("med_category").is_in(list(p("medications.nee_weights"))) & (pl.col("_convert_status") != "success")
    return converted.with_columns(
        pl.when(failed).then(None).otherwise("med_dose_converted").alias("med_dose_converted"))


STAND_IN = "site_median"   # _weight_source of a dose converted with a stand-in weight


def stand_in_weights(weights: pl.DataFrame, stays: pl.DataFrame, cohort_ids: list[str], p: Params) -> pl.DataFrame:
    """D-80. A weight for each cohort hospitalization of a patient who has no weight in any hospitalization.

    It is the median weight of the cohort at this site, of the same sex where sex is charted, taken from the first
    weight of each hospitalization. With it a vasopressor dose charted without /kg can be converted, so the SBT
    screen of that day is known. stays: every hospitalization of the cohort patients, with sex_category.
    """
    first = (weights.filter(pl.col("vital_value") > 0).sort("recorded_dttm")
             .group_by(ID).agg(pl.col("vital_value").first().alias("kg")))
    weighed = stays.join(first, on=ID)["patient_id"].implode()
    sex = pl.col("sex_category").str.to_lowercase()
    same_sex = pl.when(sex.is_in(["female", "male"])).then(pl.col("kg").median().over("sex_category"))
    median = pl.coalesce(same_sex, pl.col("kg").median())
    return (
        stays.filter(pl.col(ID).is_in(cohort_ids)).join(first, on=ID, how="left")
        .with_columns(median.alias("vital_value"))
        .filter(p("medications.impute_missing_weight") & ~pl.col("patient_id").is_in(weighed))
        .drop_nulls("vital_value")
        .select(ID, pl.col("admission_dttm").cast(weights.schema["recorded_dttm"]).alias("recorded_dttm"),
                pl.lit(p("vitals.weight_category")).alias("vital_category"), "vital_value")
    )


def name_stand_in_weights(converted: pl.DataFrame, stand_ins: pl.DataFrame) -> pl.DataFrame:
    """Say in _weight_source which doses were converted with a stand-in weight."""
    used = pl.col(ID).is_in(stand_ins[ID].implode()) & pl.col("weight_kg").is_not_null()
    return converted.with_columns(pl.when(used).then(pl.lit(STAND_IN)).otherwise("_weight_source").alias("_weight_source"))


def conversion_counts(meds: pl.DataFrame) -> pl.DataFrame:
    stand_in = pl.col("_weight_source") == STAND_IN
    return (
        meds.group_by("med_category", "med_dose_unit", "_convert_status")
        .agg(pl.len().alias("n_rows"), pl.col(ID).n_unique().alias("n_hospitalizations"),
             pl.col("med_dose_converted").null_count().alias("n_null_after_conversion"),
             stand_in.sum().alias("n_rows_median_weight"),
             pl.col(ID).filter(stand_in).n_unique().alias("n_hospitalizations_median_weight"))
        .sort("med_category", "med_dose_unit", "_convert_status", nulls_last=True)
    )


def medication_units(meds: pl.DataFrame, p: Params) -> pl.DataFrame:
    """One row per medication: every incoming unit, the target unit, and the result."""
    def joined(column):
        return pl.col(column).fill_null("(missing)").unique().sort().str.join("; ")

    found = meds.group_by("med_category").agg(
        joined("med_dose_unit").alias("incoming_units"),
        joined("med_dose_unit_converted").alias("converted_units"),
        pl.len().alias("n_rows"), pl.col(ID).n_unique().alias("n_hospitalizations"),
        (pl.col("_convert_status") != "success").sum().alias("n_rows_not_converted"),
    )
    target = pl.col("med_category").replace_strict(
        p("medications.preferred_units"), default="none (only given or not given is used)", return_dtype=pl.Utf8)
    return (
        pl.DataFrame({"med_category": all_medications(p)}).with_columns(target.alias("target_unit"))
        .join(found, on="med_category", how="left", maintain_order="left")
        .with_columns(pl.col("incoming_units", "converted_units").fill_null("not charted at site"),
                      pl.col("n_rows", "n_hospitalizations", "n_rows_not_converted").fill_null(0))
        .select("med_category", "incoming_units", "target_unit", "converted_units",
                "n_rows", "n_hospitalizations", "n_rows_not_converted")
    )


# -- flowsheets and scores (P12, C5) ------------------------------------------
def read_flowsheets(df: pl.DataFrame, p: Params, site: str) -> pl.DataFrame:
    """Fill numerical_value with 1 / 0 from the charted text; keep the text as it is."""
    text = pl.col("categorical_value").str.strip_chars()
    first_word = text.str.to_lowercase().str.extract(r"^([a-z]+)")
    flowsheet = pl.col("assessment_category").is_in(p("assessments.flowsheet_categories"))
    unusable = p("assessments.exclude_numeric_values").get(site.lower(), [])
    number_only = text.is_null() | text.str.contains(r"^-?[0-9.]+$")
    return (
        df.with_columns(pl.when(text != "").then(text).alias("categorical_value"))
        .filter(~(pl.col("assessment_category").is_in(unusable) & number_only))
        .with_columns(
            pl.when(flowsheet & first_word.is_in(p("assessments.affirmative_words"))).then(1.0)
            .when(flowsheet & first_word.is_in(p("assessments.negative_words"))).then(0.0)
            .alias("_mapped"))
        .with_columns(pl.coalesce("numerical_value", "_mapped").alias("numerical_value"))
        .drop("_mapped")
    )


def charting_matrix(raw: pl.DataFrame, p: Params, site: str) -> pl.DataFrame:
    """3.4: what each flowsheet field holds at the site (counts only).

    A value is listed when enough hospitalizations have it. The rows of the rarer ones are added up, because
    a value typed for one patient could identify that patient. text_value is counted, never listed.
    """
    enough = p("assessments.list_value_from_hospitalizations")
    value = pl.coalesce(
        pl.when(pl.col("categorical_value").str.strip_chars() != "").then(pl.col("categorical_value").str.strip_chars()),
        pl.col("numerical_value").cast(pl.Utf8))
    rows = raw.with_columns(value.alias("_value"))
    charted = rows.filter(pl.col("_value").is_not_null())
    out = []
    for field in p("assessments.flowsheet_categories"):
        sub = charted.filter(pl.col("assessment_category") == field)
        text_only = rows.filter((pl.col("assessment_category") == field) & pl.col("_value").is_null()
                                & (pl.col("text_value").str.strip_chars() != ""))
        values = sub.group_by("_value").agg(pl.len().alias("n"), pl.col(ID).n_unique().alias("patients"))
        common = values.filter(pl.col("patients") >= enough).sort("n", "_value", descending=[True, False])
        rare = values.filter(pl.col("patients") < enough)
        listed = [f"{value} ({n})" for value, n, _ in common.iter_rows()]
        if rare.height:
            listed.append(f"[values in fewer than {enough} hospitalizations] ({rare['n'].sum()})")
        out.append({
            "site": site, "assessment_category": field, "n_nonblank_rows": sub.height,
            "n_days": sub.select(ID, local_date(pl.col("recorded_dttm"))).n_unique() if sub.height else 0,
            "n_hospitalizations": sub[ID].n_unique(),
            "n_text_only_rows": text_only.height,
            "raw_values": "; ".join(listed),
        })
    return pl.DataFrame(out)


def flowsheet_names(charted: pl.DataFrame, p: Params) -> pl.DataFrame:
    """Which local flowsheet rows feed each SAT / SBT category."""
    return (
        charted.filter(pl.col("assessment_category").is_in(p("assessments.flowsheet_categories")))
        .group_by("assessment_name", "assessment_category").len("count")
        .sort("assessment_category", "assessment_name", nulls_last=True)
    )


# -- export metadata (3.3) ----------------------------------------------------
def export_metadata(cfg: dict, p: Params) -> dict:
    def git(*args):
        try:   # a site that downloaded the code as a zip file may have no git
            done = subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True)
        except OSError:
            return None
        return done.stdout.strip() if done.returncode == 0 else None

    return {
        "site": cfg["site_name"], "timezone": cfg["timezone"],
        "run_at": datetime.now().astimezone().isoformat(timespec="seconds"),
        "git_branch": git("rev-parse", "--abbrev-ref", "HEAD"),
        "git_commit": git("rev-parse", "HEAD"),
        "git_uncommitted_changes": bool(git("status", "--porcelain")),
        "clif_version": p("meta.clif_version"),
        "clifpy_version": importlib.metadata.version("clifpy"),
        "definitions_version": p("meta.definitions_version"),
        "parameters_sha256": hashlib.sha256(PARAMS_PATH.read_bytes()).hexdigest(),
        "parameters": p.values,
    }
