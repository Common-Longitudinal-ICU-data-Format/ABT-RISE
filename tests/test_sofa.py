"""SOFA of made-up hospitalizations: the batches with a stand-in for clifpy, the score with clifpy itself."""
from datetime import UTC, datetime, timedelta

import polars as pl
import pytest

from helper import sofa, versions
from helper.params import load_params

P = load_params()


def test_batches_are_even_and_give_the_result_of_one_run(monkeypatch):
    sizes = []

    def stand_in(cohort_df, id_name, **settings):
        sizes.append(cohort_df["hospitalization_id"].n_unique())
        assert settings["timezone"] == "US/Central" and settings["fill_na_scores_with_zero"]
        return cohort_df.select(id_name, pl.col("hospitalization_id").cast(pl.Int64).alias("sofa_total"), pl.lit(1).alias("other"))

    monkeypatch.setattr(sofa, "compute_sofa_polars", stand_in)
    days = pl.DataFrame({"hospitalization_id": [str(i // 2) for i in range(22)], "day": [f"d{i}" for i in range(22)]})   # 11 stays, 2 days each

    whole = sofa.worst_sofa(days, "day", "folder", "US/Central", batch_size=100)
    batched = sofa.worst_sofa(days, "day", "folder", "US/Central", batch_size=5)

    # A last batch of one patient could lack a drug or a lab that clifpy needs as a column.
    assert sizes[0] == 11 and sorted(sizes[1:]) == [3, 4, 4]
    assert batched.columns == ["day", "sofa_total"]
    assert batched.sort("day").equals(whole.sort("day"))


def test_sofa_of_another_cohort_is_refused(tmp_path):
    days = pl.DataFrame({"hosp_id_icu_day": ["a", "b"], "sofa_total": [3, None]})   # a score can be missing, a day cannot
    versions.write(days, tmp_path / sofa.DAYS_FILE, P)
    versions.write(days, tmp_path / sofa.FIRST_FILE, P)
    path = tmp_path / sofa.DAYS_FILE
    assert sofa.read_sofa(path, pl.Series("hosp_id_icu_day", ["b", "a"]), P).height == 2
    for wanted in (["b", "c"], ["a"], ["a", "b", "c"]):
        with pytest.raises(ValueError, match="run step 02b again"):
            sofa.read_sofa(path, pl.Series("hosp_id_icu_day", wanted), P)

    # Step 01 removes the scores, so those of an earlier run can never meet a new cohort with the same days.
    sofa.discard(tmp_path)
    sofa.discard(tmp_path)
    assert not list(tmp_path.iterdir())
    with pytest.raises(FileNotFoundError, match="run step 02b"):
        sofa.read_sofa(path, pl.Series("hosp_id_icu_day", ["a", "b"]), P)


# -- the real clifpy score ------------------------------------------------------
START = datetime(2024, 1, 2, 6, tzinfo=UTC)


def write_site(folder, stay="a", device="IMV", lab=str, after=timedelta(hours=2), vital="spo2", without=()):
    """One ventilated stay: P/F 160 (3 points), platelets 90 (2), bilirubin 1.5 (1), creatinine 2.5 (2), GCS 8 (3)."""
    def rows(time, **columns):
        n = len(next(v for v in columns.values() if isinstance(v, list)))
        frame = pl.DataFrame({"hospitalization_id": [stay] * n, time: [START + after] * n, **columns})
        return frame.with_columns(pl.col(time).dt.cast_time_unit("ns"))

    tables = {
        "respiratory_support": rows("recorded_dttm", device_category=[device], mode_category=["SIMV"], fio2_set=[0.5],
                                    lpm_set=[None], tidal_volume_set=[400.0], resp_rate_set=[16.0]).drop(without),
        "vitals": rows("recorded_dttm", vital_category=[vital, "weight_kg"], vital_value=[95.0, 80.0]),
        "labs": rows("lab_result_dttm", lab_category=[lab(c) for c in ("po2_arterial", "platelet_count", "bilirubin_total", "creatinine")],
                     lab_value=["80", "90", "1.5", "2.5"], lab_value_numeric=[80.0, 90.0, 1.5, 2.5]),
        "patient_assessments": rows("recorded_dttm", assessment_category=["gcs_total"], numerical_value=[8.0]),
        "medication_admin_continuous": rows("admin_dttm", med_category=["propofol"], med_dose=[20.0], med_dose_unit=["mcg/kg/min"]),
    }
    for name, frame in tables.items():
        path = folder / f"clif_{name}.parquet"
        frame = sofa.source_rows(frame, name, P)
        pl.concat([pl.read_parquet(path), frame], how="diagonal_relaxed").write_parquet(path) if path.exists() else frame.write_parquet(path)


def score(folder, stays=("a",), **settings):
    windows = pl.DataFrame({"hospitalization_id": list(stays), "start_dttm": START, "end_dttm": START + timedelta(hours=24)})
    windows = windows.with_columns(pl.col("start_dttm", "end_dttm").dt.convert_time_zone("US/Central"))
    return dict(sofa.worst_sofa(windows, "hospitalization_id", str(folder), "US/Central", **settings).iter_rows())


@pytest.mark.parametrize("site", [
    {},
    {"device": "imv", "lab": str.upper},
    {"device": " Imv "},
    {"without": ["lpm_set", "mode_category", "tidal_volume_set", "resp_rate_set"]},
], ids=["names of CLIF 2.1", "other case", "spaces", "no optional columns"])
def test_the_score_does_not_depend_on_how_a_site_writes_its_data(tmp_path, site):
    """clifpy looks for the exact names, such as IMV. With imv the points for the lungs were lost."""
    write_site(tmp_path, **site)
    assert score(tmp_path) == {"a": 11}


def test_sofa_reads_times_in_microseconds_like_every_other_step(tmp_path):
    """A lab 100 ns after the window is inside it once the time is read in microseconds."""
    write_site(tmp_path)
    kinds = {c: k.time_unit for f in tmp_path.iterdir() for c, k in pl.read_parquet_schema(f).items() if isinstance(k, pl.Datetime)}
    assert set(kinds.values()) == {"us"}


def test_a_batch_without_oxygen_saturation_says_what_to_do(tmp_path):
    write_site(tmp_path)
    write_site(tmp_path, stay="b", vital="map")
    assert score(tmp_path, ("a", "b"), batch_size=2)["a"] == 11
    with pytest.raises(ValueError, match="larger sofa_batch_size"):
        score(tmp_path, ("a", "b"), batch_size=1)
    with pytest.raises(ValueError, match="sofa_batch_size"):
        score(tmp_path, batch_size=0)
