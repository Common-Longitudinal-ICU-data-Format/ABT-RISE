"""SAT rules: eligible day, delivery, awakening, CONSORT.

Crosswalk: P26, P27, 1.8, 1.10, 1.11, 1.23-1.25 and fixes C6, C8. Polars in, polars out.
The wide table carries doses and device forward, so every row shows what is running then.
"""
import polars as pl

from helper import consort
from helper.params import Params
from helper.trials import DAY, ID, TIME, minutes, spells

NOT_ELIGIBLE = {
    "paralytic": "Paralytic during the night",
    "no_sedation": "No continuous sedative or opioid during the night",
    "too_short": "Conditions did not hold long enough without a break",
}
NOT_DELIVERED = {
    "no_stop": "Never stopped after the patient became eligible",
    "not_held": "Stopped, but not long enough on the ventilator",
}


def on_imv(p: Params) -> pl.Expr:
    return (pl.col("device_category") == p("imv.imv_device")).fill_null(False)


def running(drugs: list[str]) -> pl.Expr:
    """Any of the drugs has a dose above 0. Zero and never charted both mean off."""
    return pl.any_horizontal(pl.col(drugs) > 0).fill_null(False)


def sedation_on(p: Params) -> pl.Expr:
    return running(p("medications.sedatives") + p("medications.opioids"))


def paralytic_on(p: Params) -> pl.Expr:
    return running(p("medications.paralytics"))


def eligible_state(p: Params) -> pl.Expr:
    """1.8: on IMV, on a continuous sedative or opioid, not on a paralytic."""
    return on_imv(p) & sedation_on(p) & ~paralytic_on(p)


def interruptions(wide: pl.DataFrame, days: pl.DataFrame, drugs: list[str], p: Params) -> pl.DataFrame:
    """Per eligible day: did the drugs stop after the threshold, and the first stop that lasted.

    The stop itself must be charted at or after eligible_time, before midnight and before the
    first ICU ventilation ends. All drugs must then stay off, on IMV, for delivery_off_min.
    """
    off = spells(wide, ~running(drugs)).rename({"start": "stop", "end": "restart"})
    quiet = spells(wide, ~running(drugs) & on_imv(p))
    last = pl.min_horizontal((pl.col("icu_day_date") + pl.duration(days=1)).cast(pl.Datetime("us")), "episode_end")
    stops = days.filter("is_eligible").select(ID, DAY, "icu_day_date", "eligible_time", "episode_end").join(off, on=ID)
    if p("sat.delivery_after_threshold"):
        stops = stops.filter(pl.col("stop") >= pl.col("eligible_time"))
    stops = stops.filter((pl.col("stop") < last) & (pl.col("stop").dt.date() >= pl.col("icu_day_date")))
    held = (
        stops.join(quiet, on=ID)
        .filter(pl.col("start").is_between("stop", "restart", closed="left") & (pl.col("start") < last))
        .filter(pl.min_horizontal("end", "episode_end") - pl.col("start") >= minutes(p("sat.delivery_off_min")))
        .group_by(DAY).agg(pl.col("start").min().alias("time"))
    )
    return stops.select(DAY).unique().join(held, on=DAY, how="left")


def delivery(wide: pl.DataFrame, days: pl.DataFrame, p: Params) -> pl.DataFrame:
    """1.10, 1.11. Modified = sedatives only, and includes every primary day.

    On a day with opioids only there is no sedative to stop, so the modified definition is met
    only through the primary one. Flags are null on days that are not eligible.
    """
    sedatives = p("medications.sedatives")
    all_six = interruptions(wide, days, sedatives + p("medications.opioids"), p).rename({"time": "primary"})
    non_opioid = interruptions(wide, days, sedatives, p).rename({"time": "modified"})
    out = (
        days.join(all_six.with_columns(stop_primary=True), on=DAY, how="left")
        .join(non_opioid.with_columns(stop_modified=True), on=DAY, how="left")
        .with_columns(pl.min_horizontal("primary", "modified").alias("modified"),
                      pl.any_horizontal(pl.col("stop_primary", "stop_modified").fill_null(False)).alias("stop_modified"))
    )
    for name in ("primary", "modified"):
        done = pl.col(name).is_not_null()
        out = out.with_columns(
            pl.when("is_eligible").then(done.cast(pl.Int8)).alias(f"SAT_{name}_delivery"),
            pl.when(pl.col("is_eligible") & ~done)
            .then(pl.when(pl.col(f"stop_{name}").fill_null(False)).then(pl.lit("not_held")).otherwise(pl.lit("no_stop")))
            .alias(f"SAT_{name}_delivery_failure"),
            pl.col(name).alias(f"SAT_{name}_delivery_time"))
    return out.drop("primary", "modified", "stop_primary", "stop_modified")


def awakening(wide: pl.DataFrame, days: pl.DataFrame, assessments: pl.DataFrame, cohort: pl.DataFrame,
              p: Params) -> pl.DataFrame:
    """1.23-1.25, from the first primary interruption of the day (the anchor).

    RASS is taken as charted, never carried forward (C8). Events: 1 = reached, 0 = follow-up
    ended at extubation, tracheostomy or the last IMV record, 2 = died first. Death counts
    only in hospital and when the first ventilation has no charted end.
    """
    last_imv = wide.filter(on_imv(p)).group_by(ID).agg(TIME.max().alias("_last_imv"))
    death = cohort.select(ID, (pl.col("death_in_hosp") == 1).alias("_died"),
                          pl.coalesce("death_dttm", "discharge_dttm").alias("_death"))
    anchored = (
        days.filter(pl.col("SAT_primary_delivery") == 1)
        .select(ID, DAY, "episode_end", pl.col("SAT_primary_delivery_time").alias("_anchor"))
        .join(last_imv, on=ID, how="left").join(death, on=ID, how="left")
        .with_columns(
            (pl.col("episode_end").is_null() & pl.col("_died")).alias("_died"),
            # many sites store death as a date, so it can appear to precede the last record
            pl.coalesce("episode_end", pl.when("_died").then(pl.max_horizontal("_death", "_last_imv")), "_last_imv").alias("_end"))
    )
    awake = assessments.filter((pl.col("assessment_category") == "rass") & (pl.col("numerical_value") >= p("awakening.rass_min")))
    restart = spells(wide, sedation_on(p))

    def first_after(events, time, name):
        return (anchored.select(ID, DAY, "_anchor").join(events.select(ID, pl.col(time).alias(name)), on=ID)
                .filter(pl.col(name) > pl.col("_anchor")).group_by(DAY).agg(pl.col(name).min()))

    def hours(end):
        return (end - pl.col("_anchor")).dt.total_seconds() / 3600

    out = (anchored.join(first_after(awake, "recorded_dttm", "_awake"), on=DAY, how="left")
           .join(first_after(restart, "start", "_restart"), on=DAY, how="left")
           .with_columns((hours(pl.col("_awake")) <= p("awakening.window_hours")).fill_null(False)
                         .cast(pl.Int8).alias("awakening_4h")))
    for event, time, flag in (("_awake", "time_to_RASS0_h", "RASS0_event"), ("_restart", "time_to_reinit_h", "reinit_event")):
        reached = (pl.col(event) <= pl.col("_end")).fill_null(False)
        out = out.with_columns(
            hours(pl.when(reached).then(event).otherwise("_end")).alias(time),
            pl.when(reached).then(1).when("_died").then(2).otherwise(0).cast(pl.Int8).alias(flag))
    return out.select(DAY, "awakening_4h", "time_to_RASS0_h", "RASS0_event", "time_to_reinit_h", "reinit_event")


def consort_nodes(days: pl.DataFrame, day_box, p: Params) -> list[dict]:
    """Ventilator days to eligible days to delivery; follows the steps of vent_day_nodes()."""
    vent, eligible = days.filter("is_vent_day"), days.filter("is_eligible")
    why = [consort.line(key, label, vent.filter(pl.col("eligibility_failure_reason") == key).height)
           for key, label in NOT_ELIGIBLE.items()]
    nodes = [
        consort.exclusion("not_eligible", vent.height - eligible.height, why),
        day_box("eligible", f"SAT-eligible days (conditions held {p('sat.eligibility_hours')} h in a row)", eligible)]
    for name, heading in (("primary", "Primary SAT: all sedatives and opioids off"),
                          ("modified", "Modified SAT: sedatives off, opioids not considered (includes every primary day)")):
        failed = pl.col(f"SAT_{name}_delivery_failure")
        nodes.append(consort.panel(
            f"{name}_delivery", f"{heading}, at least {p('sat.delivery_off_min')} min",
            consort.line("delivered", "Delivered", eligible.filter(pl.col(f"SAT_{name}_delivery") == 1).height, eligible.height),
            *(consort.line(key, label, eligible.filter(failed == key).height, eligible.height)
              for key, label in NOT_DELIVERED.items())))
    return nodes
