"""SBT rules: eligible day, delivery, CONSORT.

Crosswalk: P28, P29, P31, 1.9, 1.12, 1.13 and fix C7. Polars in, polars out.
The wide table carries device, mode and settings forward, so every row shows the support at that time.
"""
import polars as pl

from helper import consort
from helper.params import Params
from helper.sat import on_imv, running
from helper.trial_contract import follows_full_support
from helper.trials import DAY, ID, any_in_night, held_in_night, minutes, night_eligibility, spells

NOT_ELIGIBLE = {
    "unknown": "Not known: a vasopressor dose could not be converted",
    "paralytic": "Paralytic during the night",
    "resp_unstable": "FiO2, PEEP and SpO2 not within the limits long enough",
    "hemo_unstable": "Vasopressor dose (NEE) not within the limit long enough",
    "no_controlled_mode": "No controlled mode or high pressure support when needed",
    "too_short": "Each condition held long enough, but not all at the same time",
}
NOT_DELIVERED = {
    "no_switch": "No switch to low support after the patient became eligible",
    "not_from_high": "Low support, but not right after long enough on a controlled mode or high pressure support",
    "not_held": "Switched, but not long enough",
}
DELIVERY = {"SBT_delivery_2min_primary": "sbt.delivery_min_primary",
            "SBT_delivery_5min_secondary": "sbt.delivery_min_sensitivity"}


# -- what the ventilator and the patient are doing on a row ------------------------
def respiratory_stable(p: Params) -> pl.Expr:
    """P28. A value that is not charted passes (analysis plan v8, to be stated in the methods)."""
    return ((pl.col("fio2_set") <= p("sbt.fio2_max")).fill_null(True)
            & (pl.col("peep_set") <= p("sbt.peep_max")).fill_null(True)
            & (pl.col("spo2") >= p("sbt.spo2_min")).fill_null(True))


def hemodynamic_stable(p: Params) -> pl.Expr:
    """P28. No vasopressor charted passes. A running dose that could not be converted makes it not known (null),
    unless the other vasopressors alone are over the limit."""
    over_limit = (pl.col("nee") > p("sbt.nee_max")).fill_null(False)
    return pl.when(over_limit).then(False).when(~pl.col("nee_unconverted").fill_null(False)).then(True)


def full_support(p: Params) -> pl.Expr:
    """C7: on IMV in a controlled mode, or with pressure support above the SBT level."""
    return on_imv(p) & (pl.col("mode_category").is_in(p("sbt.controlled_modes")).fill_null(False)
                        | (pl.col("pressure_support_set") > p("sbt.eligibility_ps_above")).fill_null(False))


def low_support(p: Params) -> pl.Expr:
    """P31: PS with PEEP, CPAP (pressure support charted as 0) or T-piece. Missing PS or PEEP fails."""
    ps, peep, t_piece = pl.col("pressure_support_set"), pl.col("peep_set"), p("sbt.t_piece_names")
    peep_max = pl.when(ps == 0).then(p("sbt.delivery_cpap_max")).otherwise(p("sbt.delivery_peep_max"))
    supported = (pl.col("mode_category") == p("sbt.ps_cpap_mode")) & (ps <= p("sbt.delivery_ps_max")) & (peep <= peep_max)
    return ((on_imv(p) & (supported.fill_null(False) | pl.col("mode_name").is_in(t_piece).fill_null(False)))
            | on_t_piece_device(p))


def on_t_piece_device(p: Params) -> pl.Expr:
    """A T-piece charted as the device: the patient is off the ventilator."""
    return pl.col("device_category").is_in(p("sbt.t_piece_names")).fill_null(False)


def blank_support(p: Params) -> pl.Expr:
    """On IMV in the PS/CPAP mode with no pressure support charted: the level of support is unknown."""
    return on_imv(p) & (pl.col("mode_category") == p("sbt.ps_cpap_mode")).fill_null(False) & pl.col("pressure_support_set").is_null()


def conditions(p: Params) -> dict[str, pl.Expr]:
    """What must hold for all of the hours, by the name of the flag that is set when it does not."""
    held = {"resp_unstable": respiratory_stable(p), "hemo_unstable": hemodynamic_stable(p)}
    return {**held, "no_controlled_mode": full_support(p)} if p("sbt.mode_whole_time") else held


def eligible_state(p: Params) -> pl.Expr:
    """1.9: every condition that must hold for all of the hours, on IMV and without a paralytic.

    Null when nothing fails but a value is not known.
    """
    return pl.all_horizontal(on_imv(p), ~running(p, "paralytics"), *conditions(p).values())


# -- day flags ---------------------------------------------------------------------
def eligibility(wide: pl.DataFrame, days: pl.DataFrame, p: Params) -> pl.DataFrame:
    """P29, 3.2. Adds eligible_time, is_eligible, is_indeterminate, the failure flags and the first reason.

    The controlled mode or high pressure support is needed only at some time of the night before
    the hours are reached (DEV-13), or would be reached on an indeterminate day, unless
    sbt.mode_whole_time is true. A failure flag means that the condition, on its own, was not met,
    whatever a dose that is not known was. has_paralytics means any paralytic in the night. Null off
    ventilator days.
    """
    hours = p("sbt.eligibility_hours")
    vent_day = pl.when("is_vent_day")
    out = night_eligibility(wide, days, eligible_state(p), hours)
    out = out.join(any_in_night(wide, days, has_paralytics=running(p, "paralytics")), on=DAY, how="left")
    for name, condition in conditions(p).items():
        alone = held_in_night(spells(wide, condition.fill_null(True)), days, hours)
        out = out.with_columns(vent_day.then(~pl.col(DAY).is_in(alone[DAY].implode())).alias(name))
    if not p("sbt.mode_whole_time"):
        until = pl.coalesce("eligible_time", "possible_time", "night_end")
        seen = (out.filter("is_vent_day").select(ID, DAY, "night_start", until.alias("_until"))
                .join(spells(wide, full_support(p)), on=ID)
                .filter(pl.col("start") < pl.col("_until"), pl.col("end") > pl.col("night_start")))
        supported = pl.col(DAY).is_in(seen[DAY].implode())
        out = out.with_columns(
            vent_day.then(~supported).alias("no_controlled_mode"),
            pl.when(supported).then("eligible_time").alias("eligible_time"),
            pl.col("is_eligible") & supported, pl.col("is_indeterminate") & supported)
    why = pl.when(~pl.col("is_vent_day")).then(pl.lit("not_vent_day")).when("is_eligible").then(None)
    why = why.when("is_indeterminate").then(pl.lit("unknown")).when("has_paralytics").then(pl.lit("paralytic"))
    for name in ("resp_unstable", "hemo_unstable", "no_controlled_mode"):
        why = why.when(name).then(pl.lit(name))
    return out.drop("possible_time").with_columns(
        (~pl.col("is_eligible")).alias("no_6h_window"),  # the Excel name (3.2); the hours are in the YAML
        why.otherwise(pl.lit("too_short")).alias("eligibility_failure_reason"))


def delivery(wide: pl.DataFrame, days: pl.DataFrame, p: Params) -> pl.DataFrame:
    """1.12, 1.13: the first switch to low support that lasts. Flags are null on days that are not eligible.

    The switch must be charted at or after eligible_time, before midnight and not after the first
    ICU ventilation ends. Full support must have run for sbt.minimum_full_support_minutes without a break
    right up to it (C7). With sbt.skip_blank_ps_before_switch, rows with blank support just before
    the switch are skipped and the last known support counts (DEV-10).

    Time on the ventilator counts up to the end of the followed ventilation. A T-piece charted as the
    device ends that ventilation, and the trial goes on.
    """
    blank = blank_support(p) if p("sbt.skip_blank_ps_before_switch") else pl.lit(False)
    before = follows_full_support(wide, full_support(p), blank, p("sbt.minimum_full_support_minutes"))
    midnight = (pl.col("icu_day_date") + pl.duration(days=1)).cast(pl.Datetime("us"))
    low = (
        days.filter("is_eligible").select(ID, DAY, "icu_day_date", "eligible_time", "episode_end")
        .join(spells(wide, low_support(p)).join(before, on=[ID, "start"]), on=ID)
        .filter(pl.col("start") >= pl.col("eligible_time"), pl.col("start") < midnight,
                (pl.col("start") <= pl.col("episode_end")).fill_null(True))
    )
    t_piece = spells(wide, on_t_piece_device(p)).select(ID, pl.col("start").alias("_t_piece"))
    goes_on = low.join(t_piece, on=ID).filter(pl.col("_t_piece").is_between("start", "end", closed="left"))
    low = low.join(goes_on.select(DAY, "start", _goes_on=True).unique(), on=[DAY, "start"], how="left").with_columns(
        pl.when("_goes_on").then("end").otherwise(pl.min_horizontal("end", "episode_end")).alias("end"))
    switch, out = low.filter("from_full_support"), days
    for name, key in DELIVERY.items():
        held = switch.filter(pl.col("end") - pl.col("start") >= minutes(p(key)))
        done = pl.col(f"{name}_time").is_not_null()
        out = out.join(held.group_by(DAY).agg(pl.col("start").min().alias(f"{name}_time")), on=DAY, how="left").with_columns(
            pl.when("is_eligible").then(done.cast(pl.Int8)).alias(name),
            pl.when(~pl.col("is_eligible") | done).then(None)
            .when(pl.col(DAY).is_in(switch[DAY].implode())).then(pl.lit("not_held"))
            .when(pl.col(DAY).is_in(low[DAY].implode())).then(pl.lit("not_from_high"))
            .otherwise(pl.lit("no_switch")).alias(f"{name}_failure"))
    return out


def consort_nodes(days: pl.DataFrame, day_box, p: Params) -> list[dict]:
    """Ventilator days to eligible days to delivery; follows the steps of vent_day_nodes()."""
    vent, eligible = days.filter("is_vent_day"), days.filter("is_eligible")
    why = [consort.line(key, label, vent.filter(pl.col("eligibility_failure_reason") == key).height)
           for key, label in NOT_ELIGIBLE.items()]
    nodes = [
        consort.exclusion("not_eligible", vent.height - eligible.height, why),
        day_box("eligible", f"SBT-eligible days (conditions held {p('sbt.eligibility_hours')} h in a row)", eligible)]
    for (name, key), title in zip(DELIVERY.items(), ("Primary SBT", "Sensitivity SBT")):
        nodes.append(consort.panel(
            name, f"{title}: switched to low support for at least {p(key)} min",
            consort.line("delivered", "Delivered", eligible.filter(pl.col(name) == 1).height, eligible.height),
            *(consort.line(reason, label, eligible.filter(pl.col(f"{name}_failure") == reason).height, eligible.height)
              for reason, label in NOT_DELIVERED.items())))
    return nodes
