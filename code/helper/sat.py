"""SAT rules: eligible day, delivery, awakening, CONSORT.

Crosswalk: P26, P27, 1.8, 1.10, 1.11, 1.23-1.25 and fixes C6, C8. Polars in, polars out.
The wide table carries doses and device forward, so every row shows what is running then.

Drugs (study team, 2026-12-23 and 2026-12-30): the sedatives are propofol, lorazepam, midazolam
and ketamine. Dexmedetomidine may keep running during an SAT, so it is in no rule here.
"""
import polars as pl

from helper import consort
from helper.params import Params
from helper.trials import DAY, ID, any_in_night, held_in_night, minutes, spells

NOT_ELIGIBLE = {
    "paralytic": "Paralytic during the night",
    "no_sedation": "No continuous sedative or opioid during the night",
    "too_short": "Conditions did not hold long enough without a break",
}
NOT_DELIVERED = {
    "no_stop": "Never stopped after the patient became eligible",
    "not_held": "Stopped, but not long enough on the ventilator",
    "lapsed": "No charted stop: the entries ended, so the time of the stop is not known",
}
SEDATION = ("sedatives", "opioids")


def on_imv(p: Params) -> pl.Expr:
    return (pl.col("device_category") == p("imv.imv_device")).fill_null(False)


def running(p: Params, *groups: str) -> pl.Expr:
    """Is a drug of these medication groups running? A dose above 0, charted or carried.

    Not running: every drug is stopped, was never charted, or lapsed (wide.carry_forward).
    """
    drugs = [drug for group in groups for drug in p(f"medications.{group}")]
    return pl.any_horizontal(pl.col(drugs) > 0).fill_null(False)


def lapse(*groups: str) -> pl.Expr:
    """True on the row where a dose of these groups lapses: the infusion ended without a charted stop."""
    return pl.any_horizontal(f"{group}_lapse" for group in groups)


def eligible_state(p: Params) -> pl.Expr:
    """1.8: on IMV, on a continuous sedative or opioid, not on a paralytic."""
    return on_imv(p) & running(p, *SEDATION) & ~running(p, "paralytics")


def eligibility(wide: pl.DataFrame, days: pl.DataFrame, p: Params) -> pl.DataFrame:
    """P26, 1.8. Adds eligible_time, is_eligible, the night flags and the first reason.

    opioid_only: an eligible day on which no sedative ran in the night. Its opioid may be given
    for pain, so these days are also reported on their own.
    """
    held = held_in_night(spells(wide, eligible_state(p)), days, p("sat.eligibility_hours"))
    night = any_in_night(wide, days, has_paralytics=running(p, "paralytics"),
                         _sedation=running(p, *SEDATION), _sedative=running(p, "sedatives"))
    why = (
        pl.when(~pl.col("is_vent_day")).then(pl.lit("not_vent_day"))
        .when("is_eligible").then(None)
        .when("has_paralytics").then(pl.lit("paralytic"))
        .when("no_sedation").then(pl.lit("no_sedation"))
        .otherwise(pl.lit("too_short"))
    )
    return (
        days.join(held, on=DAY, how="left").join(night, on=DAY, how="left")
        .with_columns(pl.col("eligible_time").is_not_null().alias("is_eligible"),
                      (~pl.col("_sedation")).alias("no_sedation"))
        .with_columns((pl.col("is_eligible") & ~pl.col("_sedative")).alias("opioid_only"),
                      (~pl.col("is_eligible")).alias("no_6h_window"),  # the Excel name (3.1); the hours are in the YAML
                      why.alias("eligibility_failure_reason"))
        .drop("_sedation", "_sedative")
    )


def interruptions(wide: pl.DataFrame, days: pl.DataFrame, groups: tuple[str, ...], p: Params) -> pl.DataFrame:
    """Per eligible day: `stopped`, the `time` of the first stop that lasted, and `lapsed`.

    The stop itself must be charted at or after eligible_time, before midnight and before the
    first ICU ventilation ends. All drugs must then stay off, on IMV, for delivery_off_min.
    A period that begins with a lapse is not a stop: nobody charted when the infusion ended.
    `lapsed`: a dose lapsed in that time, so a stop may have happened without a charted time.
    """
    off_rows = ~running(p, *groups)
    off = spells(wide, off_rows).rename({"start": "stop", "end": "restart"})
    quiet = spells(wide, off_rows & on_imv(p))
    lapses = wide.filter(lapse(*groups)).select(ID, pl.col("recorded_dttm").alias("lapse_time"))
    last = pl.min_horizontal((pl.col("icu_day_date") + pl.duration(days=1)).cast(pl.Datetime("us")), "episode_end")
    eligible = days.filter("is_eligible").select(ID, DAY, "icu_day_date", "eligible_time", "episode_end")

    charted = off.join(lapses, left_on=[ID, "stop"], right_on=[ID, "lapse_time"], how="anti")
    stops = eligible.join(charted, on=ID)
    if p("sat.delivery_after_threshold"):
        stops = stops.filter(pl.col("stop") >= pl.col("eligible_time"))
    stops = stops.filter((pl.col("stop") < last) & (pl.col("stop").dt.date() >= pl.col("icu_day_date")))
    held = (
        stops.join(quiet, on=ID)
        .filter(pl.col("start").is_between("stop", "restart", closed="left") & (pl.col("start") < last))
        .filter(pl.min_horizontal("end", "episode_end") - pl.col("start") >= minutes(p("sat.delivery_off_min")))
        .group_by(DAY).agg(pl.col("start").min().alias("time"))
    )
    in_time = eligible.join(lapses, on=ID).filter(pl.col("lapse_time") >= pl.col("eligible_time"), pl.col("lapse_time") < last)
    return eligible.select(DAY).join(held, on=DAY, how="left").with_columns(
        pl.col(DAY).is_in(stops[DAY].implode()).alias("stopped"),
        pl.col(DAY).is_in(in_time[DAY].implode()).alias("lapsed"))


def delivery(wide: pl.DataFrame, days: pl.DataFrame, p: Params) -> pl.DataFrame:
    """1.10, 1.11. Primary = sedatives and opioids off. Modified = sedatives off, and includes every primary day.

    On a day with opioids only there is no sedative to stop, so the modified definition is met
    only through the primary one. Flags are null on days that are not eligible.
    """
    primary = interruptions(wide, days, SEDATION, p)
    modified = interruptions(wide, days, ("sedatives",), p)
    # Modified includes primary: the earlier time, and a stop under either definition.
    modified = modified.join(primary, on=DAY, suffix="_primary").select(
        DAY, pl.min_horizontal("time", "time_primary").alias("time"),
        (pl.col("stopped") | pl.col("stopped_primary")).alias("stopped"), "lapsed")
    out = days
    for name, found in (("primary", primary), ("modified", modified)):
        done = pl.col("time").is_not_null()
        why = (pl.when(done).then(None).when("stopped").then(pl.lit("not_held"))
               .when("lapsed").then(pl.lit("lapsed")).otherwise(pl.lit("no_stop")))
        out = out.join(found.select(
            DAY, done.cast(pl.Int8).alias(f"SAT_{name}_delivery"), why.alias(f"SAT_{name}_delivery_failure"),
            pl.col("time").alias(f"SAT_{name}_delivery_time")), on=DAY, how="left")
    return out


def awakening(wide: pl.DataFrame, days: pl.DataFrame, assessments: pl.DataFrame, cohort: pl.DataFrame,
              p: Params) -> pl.DataFrame:
    """1.23-1.25, from the first primary interruption of the day (the anchor).

    RASS is taken as charted, never carried forward (C8). Follow-up ends at the outcome of
    the first ICU ventilation (step 01). Events: 1 = reached, 2 = died on the ventilator
    first, 0 = any other outcome first.
    """
    anchored = (
        days.filter(pl.col("SAT_primary_delivery") == 1)
        .select(ID, DAY, pl.col("episode_end").alias("_end"), pl.col("SAT_primary_delivery_time").alias("_anchor"))
        .join(cohort.select(ID, (pl.col("imv_outcome") == "died on ventilator").alias("_died")), on=ID, how="left")
    )
    awake = assessments.filter((pl.col("assessment_category") == "rass") & (pl.col("numerical_value") >= p("awakening.rass_min")))
    restart = spells(wide, running(p, *SEDATION))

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
