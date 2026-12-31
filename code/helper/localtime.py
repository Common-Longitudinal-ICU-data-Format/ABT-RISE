"""Site local time, also for sites whose dates are shifted far into the future (MIMIC).

polars has no daylight saving time from 2100 on (seen in 1.38.1, the locked version, and in 1.44.2), so it
shows summer times there one hour early. The instants themselves are right. Only turning an instant into
local time, or local time into an instant, goes wrong. The two functions here do that with Python's zoneinfo rules, which hold in every year.
Columns that end before 2037 take the plain polars path.
"""
from datetime import datetime, timedelta, timezone
from functools import lru_cache
from zoneinfo import ZoneInfo

import polars as pl

LAST_YEAR = 2037   # from here on, use zoneinfo: some time zone tables end this year, that of polars in 2099
RULE_YEARS = 1900, 2400   # clock changes are looked up for these years; a placeholder such as 9999 lies outside
WHEN = pl.Datetime("us")


@lru_cache
def clock_changes(zone: str, first: int, last: int) -> list[tuple[datetime, timedelta, timedelta]]:
    """Every clock change of the zone in these years: its UTC time, the offset before and the offset after."""
    def offset(utc):
        return utc.replace(tzinfo=timezone.utc).astimezone(ZoneInfo(zone)).utcoffset()

    changes, day = [], datetime(first, 1, 1)
    while day.year <= last:
        after = day + timedelta(days=1)
        if offset(day) != offset(after):
            minute = next(day + timedelta(minutes=m) for m in range(1, 1441) if offset(day + timedelta(minutes=m)) != offset(day))
            changes.append((minute, offset(day), offset(after)))
        day = after
    return changes


def _offsets(times: pl.Series, starts: list[datetime], offsets: list[timedelta | None]) -> pl.Series:
    """The offset that holds at each time: that of the latest start at or before it."""
    table = pl.DataFrame({"start": starts, "offset": offsets}, schema={"start": WHEN, "offset": pl.Duration("us")})
    rows = pl.DataFrame({"time": times.cast(WHEN)}).with_row_index().sort("time", nulls_last=True)
    return rows.join_asof(table, left_on="time", right_on="start").sort("index")["offset"]


def _shifted_years(times: pl.Series) -> tuple[int, int] | None:
    """The years to cover, or None when polars gets every one of these times right."""
    if times.null_count() == len(times) or times.dt.year().max() < LAST_YEAR:
        return None
    first, last = RULE_YEARS
    return max(times.dt.year().min() - 1, first), min(times.dt.year().max() + 1, last)


def to_wall_clock(times: pl.Series) -> pl.Series:
    """Site local time, without a zone, of a column that has the site's zone."""
    years = _shifted_years(times)
    if years is None:
        return times.dt.replace_time_zone(None).cast(WHEN)
    utc = times.dt.convert_time_zone("UTC").dt.replace_time_zone(None).cast(WHEN)
    changes = clock_changes(times.dtype.time_zone, *years)
    if not changes:
        return times.dt.replace_time_zone(None).cast(WHEN)
    starts = [datetime(1, 1, 1), *(at for at, _, _ in changes)]
    offsets = [changes[0][1], *(after for _, _, after in changes)]
    return (utc + _offsets(utc, starts, offsets)).alias(times.name)


def to_instant(times: pl.Series, zone: str) -> pl.Series:
    """The instants of local times without a zone. An hour the clock skips is null, a repeated hour is its first pass."""
    times = times.cast(WHEN)
    years = _shifted_years(times)
    changes = clock_changes(zone, *years) if years else []
    if not changes:
        return times.dt.replace_time_zone(zone, ambiguous="earliest", non_existent="null")
    starts, offsets = [datetime(1, 1, 1)], [changes[0][1]]
    for at, before, after in changes:
        if after > before:                       # spring: local times between the two offsets do not exist
            starts += [at + before, at + after]
            offsets += [None, after]
        else:                                    # autumn: the first pass lasts until the change
            starts.append(at + before)
            offsets.append(after)
    utc = times - _offsets(times, starts, offsets)
    return utc.dt.replace_time_zone("UTC").dt.convert_time_zone(zone).alias(times.name)


def wall_clock(time: pl.Expr) -> pl.Expr:
    """to_wall_clock() inside a polars expression."""
    return time.map_batches(to_wall_clock, return_dtype=WHEN)


def local_date(time: pl.Expr) -> pl.Expr:
    """The site's calendar date of an instant."""
    return wall_clock(time).dt.date()


def instant(time: pl.Expr, zone: str) -> pl.Expr:
    """to_instant() inside a polars expression."""
    return time.map_batches(lambda s: to_instant(s, zone), return_dtype=pl.Datetime("us", zone))
