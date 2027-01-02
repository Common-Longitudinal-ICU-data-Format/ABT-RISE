"""Which CLIF data elements a site has, and one vocabulary for all sites.

Loading itself is done with the clifpy table classes in the notebooks. These helpers
answer two questions around that call: which of the wanted columns exist (clifpy stops
on a column that is not in the file), and what the loaded values should be called.
"""
from pathlib import Path

import polars as pl
import polars.selectors as cs

from helper.localtime import LAST_YEAR, wall_clock
from helper.params import Params

CATEGORY = {
    "vitals": ("vital_category", "vital_value"),
    "labs": ("lab_category", "lab_value_numeric"),
    "medication_admin_continuous": ("med_category", "med_dose"),
    "patient_assessments": ("assessment_category", "numerical_value"),
}
# The time that places a row in the stay.
ROW_TIME = {
    "adt": "in_dttm",
    "respiratory_support": "recorded_dttm",
    "vitals": "recorded_dttm",
    "labs": "lab_result_dttm",
    "medication_admin_continuous": "admin_dttm",
    "patient_assessments": "recorded_dttm",
}
# Discrete fields that are used as matching keys in pipeline rules. Do not
# normalize demographic/display categories (for example, sex_category): R
# reports preserve their site labels and do not use them as vocabulary keys.
STANDARD_COLUMNS = {
    "location_category", "device_category", "mode_category", "mode_name",
    "mar_action_category", "discharge_category", "diagnosis_code_format",
    *(category for category, _ in CATEGORY.values()),
}


def _scan(table: str, cfg: dict, **csv_options) -> pl.LazyFrame:
    path = Path(cfg["data_directory"]) / f"clif_{table}.{cfg['filetype']}"
    return pl.scan_parquet(path) if cfg["filetype"] == "parquet" else pl.scan_csv(path, **csv_options)


def canonical_value(value: str, column: str, p: Params) -> str:
    """Canonical spelling for a configured discrete value."""
    value = value.strip().lower()
    return p("vocabulary").get(column, {}).get(value, value)


def _standard(column: str, p: Params) -> pl.Expr:
    """Lower case, trim whitespace, and map vocabulary aliases."""
    return (pl.col(column).cast(pl.Utf8).str.strip_chars().str.to_lowercase()
            .replace(p("vocabulary").get(column, {})))


def columns_at_site(table: str, cfg: dict, p: Params) -> list[str]:
    """Columns from the YAML that the site file has. A missing required column is an error."""
    spec, present = p("clif_tables")[table], _scan(table, cfg).collect_schema().names()
    missing = [c for c in spec["required"] if c not in present]
    if missing:
        raise ValueError(f"clif_{table}: required column(s) missing: {missing}")
    columns = [c for c in spec["required"] + spec["optional"] if c in present]
    _refuse_shifted_times_without_a_zone(table, columns, cfg)
    return columns


def _refuse_shifted_times_without_a_zone(table: str, columns: list[str], cfg: dict) -> None:
    """clifpy reads such a time as local time by the polars rules, which are an hour off in a shifted summer (D-50)."""
    data = _scan(table, cfg, try_parse_dates=True)
    naive = [c for c in columns if isinstance(kind := data.collect_schema()[c], pl.Datetime) and kind.time_zone is None]
    if not naive:
        return
    latest = data.select(pl.col(naive).dt.year().max()).collect().row(0, named=True)
    shifted = [c for c, year in latest.items() if year is not None and year >= LAST_YEAR]
    if shifted:
        raise ValueError(f"clif_{table}: {shifted} reach {LAST_YEAR} or later and have no time zone. "
                         "Write them as UTC times with a time zone, as CLIF asks")


def names_at_site(table: str, wanted: list[str], cfg: dict, p: Params) -> list[str]:
    """Site spellings of the wanted categories (clifpy filters are case-sensitive)."""
    column = CATEGORY[table][0]
    raw = _scan(table, cfg).select(pl.col(column).cast(pl.Utf8)).unique().collect()
    wanted = [canonical_value(name, column, p) for name in wanted]
    found = raw.filter(_standard(column, p).is_in(wanted))[column].to_list()
    return found or ["none of the wanted categories"]  # keeps the filter valid, matches no row


def with_missing_columns(df: pl.DataFrame, table: str, p: Params) -> pl.DataFrame:
    """Add the columns of clif_tables that the site does not have, empty and with the right type."""
    def kind(column):
        if column == "tracheostomy":
            return pl.Boolean
        number = column.endswith(("_set", "_obs", "_value")) and column not in ("categorical_value", "text_value")
        return pl.Float64 if number else pl.Utf8

    spec = p("clif_tables")[table]
    return df.with_columns(pl.lit(None, kind(c)).alias(c) for c in spec["required"] + spec["optional"] if c not in df.columns)


def without_nan(df: pl.DataFrame) -> pl.DataFrame:
    """A value that is not a number (NaN) is no value. In polars it is larger than any number, so it would count."""
    return df.with_columns(cs.float().fill_nan(None))


def with_standard_names(df: pl.DataFrame, p: Params) -> pl.DataFrame:
    """One spelling for every site: lower case, no spaces around it, CLIF 2.1 names."""
    return df.with_columns(_standard(c, p).alias(c) for c in df.columns if c in STANDARD_COLUMNS)


def usable(df: pl.DataFrame, table: str) -> pl.DataFrame:
    """The rows and values that the rules and SOFA can use. A row without its time cannot be placed in the stay."""
    df = without_nan(df).with_columns(pl.col(pl.Datetime).dt.cast_time_unit("us"))
    return df.drop_nulls(ROW_TIME[table]) if table in ROW_TIME else df


def standardize(df: pl.DataFrame, table: str, p: Params, audit: list, wanted: list[str] = ()) -> pl.DataFrame:
    """Add missing optional columns as null, apply the vocabulary, and log availability."""
    spec = p("clif_tables")[table]
    absent = [c for c in spec["required"] + spec["optional"] if c not in df.columns]
    df = without_nan(with_standard_names(with_missing_columns(df, table, p), p))

    for c in spec["required"] + spec["optional"]:
        n = df.height - df[c].null_count()
        audit.append({
            "table": table, "element": c, "level": "column",
            "requirement": "required" if c in spec["required"] else "optional",
            "status": "column missing" if c in absent else "ok" if n else "all null",
            "n_rows": n, "pct_of_rows": round(100 * n / df.height, 1) if df.height else None,
        })
    df = usable(df, table)   # after the count, so the audit shows how many rows have no time
    if wanted:
        category, value = CATEGORY[table]
        found = {r[category]: r for r in df.group_by(category).agg(
            pl.len().alias("n_rows"), pl.col("hospitalization_id").n_unique().alias("n_hospitalizations"),
            pl.col(value).min().alias("min"), pl.col(value).median().alias("median"), pl.col(value).max().alias("max"),
        ).iter_rows(named=True)}
        for name in wanted:
            row = {k: v for k, v in found.get(name, {"n_rows": 0}).items() if k != category}
            audit.append({"table": table, "element": name, "level": "category", "requirement": "expected",
                          "status": "ok" if row["n_rows"] else "not charted at site", **row})
    return df


AUDIT_SCHEMA = {
    "table": pl.Utf8, "element": pl.Utf8, "level": pl.Utf8, "requirement": pl.Utf8, "status": pl.Utf8,
    "n_rows": pl.Int64, "pct_of_rows": pl.Float64, "n_hospitalizations": pl.Int64,
    "min": pl.Float64, "median": pl.Float64, "max": pl.Float64,
}


def site_wall_clock(df: pl.DataFrame) -> pl.DataFrame:
    """Drop the zone but keep site local time. Use only when writing a file."""
    return df.with_columns(wall_clock(pl.col(name)) for name, kind in df.schema.items()
                           if isinstance(kind, pl.Datetime) and kind.time_zone)
