"""Local time at sites whose dates are shifted past 2100, where polars has no daylight saving time. Made-up times."""
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path
from zoneinfo import ZoneInfo

import polars as pl
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "code"))
from helper import elements, localtime  # noqa: E402
from helper.params import load_params  # noqa: E402

NAME = "America/New_York"
ZONE = ZoneInfo(NAME)


def aware(utc_times):
    """The times as clifpy returns them: the right instant, in a column with the site's zone."""
    return pl.Series(utc_times, dtype=pl.Datetime("us", "UTC")).dt.convert_time_zone(NAME)


def every_three_hours(year):
    return [datetime(year, 1, 1, tzinfo=timezone.utc) + timedelta(hours=h) for h in range(0, 366 * 24, 3)]


@pytest.mark.parametrize("year", [2024, 2037, 2038, 2099, 2100, 2150, 2200])
def test_wall_clock_follows_the_rules_of_the_zone_in_every_year(year):
    times = every_three_hours(year)
    expected = [t.astimezone(ZONE).replace(tzinfo=None) for t in times]
    assert localtime.to_wall_clock(aware(times)).to_list() == expected


@pytest.mark.parametrize("year", [2024, 2150])
def test_an_instant_survives_the_way_to_local_time_and_back(year):
    """Outside the hour that the clock repeats in autumn."""
    times = [t for t in every_three_hours(year) if t.astimezone(ZONE).hour != 1]
    back = localtime.to_instant(localtime.to_wall_clock(aware(times)), NAME)
    assert back.dtype == pl.Datetime("us", NAME)
    assert back.dt.convert_time_zone("UTC").to_list() == aware(times).dt.convert_time_zone("UTC").to_list()


@pytest.mark.parametrize("year, spring, autumn", [(2024, (3, 10), (11, 3)), (2150, (3, 8), (11, 1))])
def test_the_skipped_hour_is_null_and_the_repeated_hour_is_its_first_pass(year, spring, autumn):
    wall = pl.Series([datetime(year, *spring, 2, 30), datetime(year, *autumn, 1, 30)])
    skipped, repeated = localtime.to_instant(wall, NAME).dt.convert_time_zone("UTC").to_list()
    assert skipped is None
    assert repeated == datetime(year, *autumn, 5, 30, tzinfo=ZoneInfo("UTC"))    # 01:30 in summer time


def test_missing_times_stay_missing():
    assert localtime.to_wall_clock(aware([None, datetime(2150, 7, 1, tzinfo=timezone.utc)])).null_count() == 1
    assert localtime.to_wall_clock(aware([None])).to_list() == [None]
    assert localtime.to_instant(pl.Series([None, datetime(2150, 7, 1)]), NAME).null_count() == 1


@pytest.mark.parametrize("unit", ["ms", "us", "ns"])
@pytest.mark.parametrize("year", [2024, 2150])
def test_every_time_unit_is_accepted(unit, year):
    times = aware([datetime(year, 7, 1, 12, tzinfo=timezone.utc)]).dt.cast_time_unit(unit)
    out = pl.DataFrame({"time": times}).select(localtime.wall_clock(pl.col("time")))
    assert out["time"].to_list() == [datetime(year, 7, 1, 8)]


def test_a_placeholder_date_does_not_stop_the_run():
    """Some sources write 9999-12-31 for an open end. The other times keep their right local time."""
    out = localtime.to_wall_clock(aware([datetime(2150, 7, 1, 12, tzinfo=timezone.utc), datetime(9999, 12, 31, tzinfo=timezone.utc)]))
    assert out[0] == datetime(2150, 7, 1, 8) and out[1].year == 9999


@pytest.mark.parametrize("year, zone, accepted", [(2150, "UTC", True), (2150, None, False), (2024, None, True)])
def test_shifted_source_times_need_a_zone(tmp_path, year, zone, accepted):
    """clifpy reads a time without a zone as local time, with the polars rules: an hour off in a shifted summer."""
    time = pl.Series([datetime(year, 7, 1, 12)], dtype=pl.Datetime("us")).dt.replace_time_zone(zone)
    pl.DataFrame({"hospitalization_id": ["H1"], "recorded_dttm": time, "assessment_category": ["rass"]}).write_parquet(
        tmp_path / "clif_patient_assessments.parquet")
    site = {"data_directory": tmp_path, "filetype": "parquet"}
    if accepted:
        assert "recorded_dttm" in elements.columns_at_site("patient_assessments", site, load_params())
    else:
        with pytest.raises(ValueError, match="recorded_dttm.*time zone"):
            elements.columns_at_site("patient_assessments", site, load_params())


@pytest.mark.parametrize("time, accepted", [("2150-07-01 12:00:00", False), ("2150-07-01T12:00:00Z", True),
                                            ("2024-07-01 12:00:00", True)])
def test_the_zone_is_checked_in_csv_files_too(tmp_path, time, accepted):
    (tmp_path / "clif_patient_assessments.csv").write_text(
        f"hospitalization_id,recorded_dttm,assessment_category\nH1,{time},rass\n")
    site = {"data_directory": tmp_path, "filetype": "csv"}
    if accepted:
        assert "recorded_dttm" in elements.columns_at_site("patient_assessments", site, load_params())
    else:
        with pytest.raises(ValueError, match="recorded_dttm.*time zone"):
            elements.columns_at_site("patient_assessments", site, load_params())
