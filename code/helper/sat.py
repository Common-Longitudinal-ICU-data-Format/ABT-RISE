"""SAT rules: eligible day, delivery, awakening, CONSORT.

Crosswalk: P26, P27, 1.8, 1.10, 1.11, 1.23-1.25 and fixes C6, C8. Polars in, polars out.
The wide table carries doses and device forward, so every row shows what is running then.

Drugs (DEV-17): the sedatives are propofol, lorazepam, midazolam, ketamine and dexmedetomidine. All of
them must stop for an SAT. The opioids are fentanyl, morphine and hydromorphone.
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
    "no_stop": "Never all off after the patient became eligible",
    "not_held": "Stopped, but not long enough on the ventilator",
    "lapsed": "All off, but no stop was charted: the entries ended, so the time is not known",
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


def charted_stops(wide: pl.DataFrame, p: Params, *groups: str) -> pl.DataFrame:
    """The times at which a stop was charted and no drug of these groups runs: ID, `stop` and `ran_until`.

    The last dose known before must be above 0: the drug was running, or its entries had ended (a
    lapse) and the stop was charted late. Repeating a stop is not a new one. A dose of 0 always comes
    from a charted stop, because a lapsed dose is null (trial_contract.limit_carry).
    ran_until: until when the stopped drug was known to run. This is the stop itself, or an earlier lapse.
    """
    drugs = [drug for group in groups for drug in p(f"medications.{group}")]
    time = pl.col("recorded_dttm")

    def ran_until(drug):
        dose = pl.col(drug)
        stopped = (dose == 0) & (dose.forward_fill().shift(1).over(ID) > 0)
        went_off = pl.when(dose.shift(1) > 0).then(time).forward_fill().over(ID)
        return pl.when(stopped).then(went_off)

    return (wide.sort(ID, "recorded_dttm")
            .select(ID, time.alias("stop"), pl.max_horizontal(ran_until(drug) for drug in drugs).alias("ran_until"),
                    running(p, *groups).alias("_running"))
            .filter(pl.col("ran_until").is_not_null(), ~pl.col("_running")).drop("_running"))


def eligible_state(p: Params) -> pl.Expr:
    """1.8: on IMV, on a continuous sedative or opioid, not on a paralytic."""
    return on_imv(p) & running(p, *SEDATION) & ~running(p, "paralytics")


def eligibility(wide: pl.DataFrame, days: pl.DataFrame, p: Params) -> pl.DataFrame:
    """P26, 1.8. Adds eligible_time, is_eligible, the night flags and the first reason.

    opioid_only: an eligible day on which no sedative ran in the night. Its opioid may be given
    for pain, so these days are also reported on their own. It describes the night only: a sedative
    that starts later and is then stopped can still make a modified SAT (D-26).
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

    A stop is a time at which a stop was charted and no drug of the groups runs any more. It must
    fall at or after eligible_time, before midnight and before the first ICU ventilation ends. The
    stopped drug must have run in that night or later: a 0 charted for a drug that lapsed before the
    night only tidies up the chart. All drugs must then stay off, on IMV, for delivery_off_min.
    `lapsed`: all drugs went off in that time, but by a lapse. Nobody charted when, so this alone is
    not a stop. If the stop was charted later, the period counts from then.
    """
    off = spells(wide, ~running(p, *groups)).rename({"start": "off_start", "end": "restart"})
    quiet = spells(wide, ~running(p, *groups) & on_imv(p))
    last = pl.min_horizontal((pl.col("icu_day_date") + pl.duration(days=1)).cast(pl.Datetime("us")), "episode_end")
    eligible = days.filter("is_eligible").select(
        ID, DAY, "icu_day_date", "night_start", "eligible_time", "episode_end")

    def in_time(time):
        after = pl.col(time) >= pl.col("eligible_time") if p("sat.delivery_after_threshold") else pl.lit(True)
        return after & (pl.col(time) < last) & (pl.col(time).dt.date() >= pl.col("icu_day_date"))

    stops = (charted_stops(wide, p, *groups).join(off, on=ID)
             .filter(pl.col("stop").is_between("off_start", "restart"))
             .join(eligible, on=ID).filter(in_time("stop"), pl.col("ran_until") > pl.col("night_start")))
    begin = pl.max_horizontal("start", "stop")        # off from the stop on, or from the return to IMV after it
    held = (
        stops.join(quiet, on=ID)
        .filter(pl.col("end") > pl.col("stop"), pl.col("start") < pl.col("restart"), begin < last)
        .filter(pl.min_horizontal("end", "episode_end") - begin >= minutes(p("sat.delivery_off_min")))
        .group_by(DAY).agg(begin.min().alias("time"))
    )
    went_off = eligible.join(off, on=ID).filter(in_time("off_start"))
    return eligible.select(DAY).join(held, on=DAY, how="left").with_columns(
        pl.col(DAY).is_in(stops[DAY].implode()).alias("stopped"),
        pl.col(DAY).is_in(went_off[DAY].implode()).alias("lapsed"))


def delivery(wide: pl.DataFrame, days: pl.DataFrame, p: Params) -> pl.DataFrame:
    """1.10, 1.11. Primary = sedatives and opioids off. Modified = sedatives off, and includes every primary day.

    Without a sedative there is none to stop, so the modified definition is then met only through
    the primary one. Flags are null on days that are not eligible.
    """
    primary = interruptions(wide, days, SEDATION, p)
    modified = interruptions(wide, days, ("sedatives",), p)
    # Modified includes primary: the earlier time, and a stop under either definition.
    modified = modified.join(primary, on=DAY, suffix="_primary").select(
        DAY, pl.min_horizontal("time", "time_primary").alias("time"),
        (pl.col("stopped") | pl.col("stopped_primary")).alias("stopped"),
        (pl.col("lapsed") | pl.col("lapsed_primary")).alias("lapsed"))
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
