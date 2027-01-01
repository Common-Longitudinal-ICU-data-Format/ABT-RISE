"""SBT rules: eligible day, delivery, CONSORT.

Crosswalk: P28, P29, P31, 1.9, 1.12, 1.13 and fix C7. Polars in, polars out.
The wide table carries device, mode and settings forward, so every row shows the support at that time.
"""
import polars as pl

from helper import consort
from helper.params import Params
from helper.sat import no_paralytic, on_imv, paralytics_off_after, running
from helper.trial_contract import follows_full_support
from helper.trials import DAY, ID, any_in_night, held_in_night, minutes, night_eligibility, spells

NOT_ELIGIBLE = {
    "unknown": "Not known: FiO2, PEEP or SpO2 never charted, a vasopressor dose without a usable unit, or a paralytic without a charted stop",
    "paralytic": "Paralytic during the night",
    "resp_unstable": "FiO2, PEEP and SpO2 not within the limits long enough",
    "hemo_unstable": "Vasopressor dose (NEE) not within the limit long enough",
    "no_controlled_mode": "Not long enough on a controlled mode or high pressure support before",
    "already_low_support": "Already on low support when the hours were reached",
    "too_short": "Each condition held long enough, but not all at the same time",
}
NOT_DELIVERED = {
    "no_switch": "No switch to low support after the patient became eligible",
    "not_from_high": "Low support, but not right after long enough on a controlled mode or high pressure support",
    "not_held": "Switched, but not long enough",
}
DELIVERY = {"SBT_delivery_2min_primary": "sbt.delivery_min_primary",
            "SBT_delivery_5min_secondary": "sbt.delivery_min_sensitivity",
            "SBT_delivery_30min": "sbt.delivery_min_long"}
TITLES = ("SBT initiation (primary)", "SBT, sensitivity of the plan", "SBT of the usual length")


# -- what the ventilator and the patient are doing on a row ------------------------
def respiratory_stable(p: Params) -> pl.Expr:
    """P28. One value outside its limit settles it: not stable. Otherwise a value that was never charted
    makes it not known (null), or passes with sbt.missing_values_pass."""
    within_limits = ((pl.col("fio2_set") <= p("sbt.fio2_max")) & (pl.col("peep_set") <= p("sbt.peep_max"))
                     & (pl.col("spo2") >= p("sbt.spo2_min")))
    return within_limits.fill_null(True) if p("sbt.missing_values_pass") else within_limits


def hemodynamic_stable(p: Params) -> pl.Expr:
    """P28. No vasopressor charted passes. A running dose that could not be converted makes it not known (null),
    unless the other vasopressors alone are over the limit."""
    over_limit = (pl.col("nee") > p("sbt.nee_max")).fill_null(False)
    return pl.when(over_limit).then(False).when(~pl.col("nee_unconverted").fill_null(False)).then(True)


def full_support(p: Params) -> pl.Expr:
    """C7: on IMV in a controlled mode, or with pressure support above the SBT level."""
    return on_imv(p) & (pl.col("mode_category").is_in(p("sbt.controlled_modes")).fill_null(False)
                        | (pl.col("pressure_support_set") > p("sbt.eligibility_ps_above")).fill_null(False))


def in_ps_cpap_mode(p: Params) -> pl.Expr:
    return on_imv(p) & (pl.col("mode_category") == p("sbt.ps_cpap_mode")).fill_null(False)


def read_blank_support(wide: pl.DataFrame, p: Params) -> pl.DataFrame:
    """Write pressure support 0 where the PS/CPAP mode runs without one at a PEEP within the CPAP limit (rule 4).

    The blank stays blank, a level of support that is not known, when the PEEP is above the limit, and when
    a pressure support above the limit is charted next in the same stretch: the patient was on high support.
    """
    if not p("sbt.blank_ps_is_cpap"):
        return wide
    ps = pl.col("pressure_support_set")
    rows = wide.sort(ID, "recorded_dttm").with_columns(in_ps_cpap_mode(p).alias("_ps_cpap"))
    rows = rows.with_columns(pl.col("_ps_cpap").rle_id().over(ID).alias("_stretch"))
    charted_next = ps.backward_fill().over(ID, "_stretch")
    not_high = (charted_next <= p("sbt.delivery_ps_max")).fill_null(True)
    is_cpap = pl.col("_ps_cpap") & ps.is_null() & (pl.col("peep_set") <= p("sbt.delivery_cpap_max")) & not_high
    return rows.with_columns(pl.when(is_cpap).then(0.0).otherwise(ps).alias("pressure_support_set")).drop("_ps_cpap", "_stretch")


def low_support(p: Params) -> pl.Expr:
    """P31: PS with PEEP, CPAP (pressure support 0) or T-piece. Without a known PS or PEEP it is not low support."""
    ps, peep, t_piece = pl.col("pressure_support_set"), pl.col("peep_set"), p("sbt.t_piece_names")
    peep_max = pl.when(ps == 0).then(p("sbt.delivery_cpap_max")).otherwise(p("sbt.delivery_peep_max"))
    supported = in_ps_cpap_mode(p) & (ps <= p("sbt.delivery_ps_max")) & (peep <= peep_max)
    t_piece_mode = on_imv(p) & pl.col("mode_name").is_in(t_piece)
    return supported.fill_null(False) | t_piece_mode.fill_null(False) | on_t_piece_device(p)


def on_t_piece_device(p: Params) -> pl.Expr:
    """A T-piece charted as the device: the patient is off the ventilator."""
    return pl.col("device_category").is_in(p("sbt.t_piece_names")).fill_null(False)


def blank_support(p: Params) -> pl.Expr:
    """In the PS/CPAP mode without a pressure support, after read_blank_support(): the level of support is not known."""
    return in_ps_cpap_mode(p) & pl.col("pressure_support_set").is_null()


def conditions(p: Params) -> dict[str, pl.Expr]:
    """What must hold for all of the hours, by the name of the flag that is set when it does not."""
    held = {"resp_unstable": respiratory_stable(p), "hemo_unstable": hemodynamic_stable(p)}
    return {**held, "no_controlled_mode": full_support(p)} if p("sbt.mode_whole_time") else held


def eligible_state(p: Params) -> pl.Expr:
    """1.9: every condition that must hold for all of the hours, on IMV and without a paralytic.

    Null when nothing fails but a value is not known.
    """
    return pl.all_horizontal(on_imv(p), no_paralytic(p), *conditions(p).values())


# -- day flags ---------------------------------------------------------------------
def started_from_full_support(wide: pl.DataFrame, days: pl.DataFrame, reached: pl.Expr, p: Params) -> pl.DataFrame:
    """Two checks per ventilator day at the time `reached`, at which the hours are complete.

    _full_support: full support had run sbt.eligibility_full_support_minutes without a break in that night.
    _already_low: the patient was on low support already. A switch exactly at that time is a delivery.
    _passed: a trial can start from then on. Days without that time have no row.
    """
    nights = days.filter("is_vent_day", reached.is_not_null()).select(ID, DAY, "night_start", reached.alias("_reached"))
    in_night = pl.min_horizontal("end", "_reached") - pl.max_horizontal("start", "night_start")
    full = nights.join(spells(wide, full_support(p)), on=ID).filter(
        in_night >= minutes(p("sbt.eligibility_full_support_minutes")))
    low = nights.join(spells(wide, low_support(p)), on=ID).filter(
        pl.col("start") < pl.col("_reached"), pl.col("end") > pl.col("_reached"))
    return nights.select(
        DAY, pl.col(DAY).is_in(full[DAY].implode()).alias("_full_support"),
        (pl.col(DAY).is_in(low[DAY].implode()) & p("sbt.exclude_already_low_support")).alias("_already_low"),
    ).with_columns((pl.col("_full_support") & ~pl.col("_already_low")).alias("_passed"))


def eligibility(wide: pl.DataFrame, days: pl.DataFrame, p: Params) -> pl.DataFrame:
    """P29, 3.2. Adds eligible_time, is_eligible, is_indeterminate, the failure flags and the first reason.

    1. Every condition holds for sbt.eligibility_hours in a row in the night.
    2. Full support ran long enough in the night before those hours are reached (DEV-13), and the
       patient is not on low support already at that moment. With sbt.mode_whole_time full support
       is one of the conditions of step 1 instead.

    An indeterminate day passes both steps if the values that are not known were good. The hours can then be
    complete earlier, so step 2 is checked at that time as well. A failure flag means that the condition, on its
    own, was not met, whatever the values that are not known were.
    has_paralytics means any paralytic in the night. Null off ventilator days.
    """
    hours, vent_day, wide = p("sbt.eligibility_hours"), pl.when("is_vent_day"), read_blank_support(wide, p)
    out = night_eligibility(wide, days, eligible_state(p), hours)
    out = out.with_columns(  # the Excel name (3.2): the conditions never held for the hours of the YAML
        vent_day.then(pl.coalesce("eligible_time", "possible_time").is_null()).alias("no_6h_window"),
        pl.lit(None, pl.Boolean).alias("already_low_support"))
    out = out.join(any_in_night(wide, days, has_paralytics=running(p, "paralytics")), on=DAY, how="left")
    for name, condition in conditions(p).items():
        alone = held_in_night(spells(wide, condition.fill_null(True)), days, hours)
        out = out.with_columns(vent_day.then(~pl.col(DAY).is_in(alone[DAY].implode())).alias(name))

    if not p("sbt.mode_whole_time"):
        known, possible = pl.col("eligible_time"), pl.col("possible_time")
        checks = started_from_full_support(wide, out, pl.coalesce(known, possible, "night_end"), p)
        if_good = started_from_full_support(wide, out, possible, p).select(DAY, pl.col("_passed").alias("_passed_if_good"))
        out = out.join(checks, on=DAY, how="left").join(if_good, on=DAY, how="left")
        eligible = pl.col("is_eligible") & pl.col("_passed").fill_null(False)
        out = out.with_columns(
            (~pl.col("_full_support")).alias("no_controlled_mode"), pl.col("_already_low").alias("already_low_support"),
            pl.when(eligible).then(known).alias("eligible_time"), eligible.alias("is_eligible"),
            (~eligible & pl.col("_passed_if_good").fill_null(False)).alias("is_indeterminate"),
        ).drop("_full_support", "_already_low", "_passed", "_passed_if_good")

    why = pl.when(~pl.col("is_vent_day")).then(pl.lit("not_vent_day")).when("is_eligible").then(None)
    why = why.when("is_indeterminate").then(pl.lit("unknown")).when("has_paralytics").then(pl.lit("paralytic"))
    for name in ("resp_unstable", "hemo_unstable", "no_controlled_mode", "already_low_support"):
        why = why.when(name).then(pl.lit(name))
    return out.drop("possible_time").with_columns(why.otherwise(pl.lit("too_short")).alias("eligibility_failure_reason"))


def delivery(wide: pl.DataFrame, days: pl.DataFrame, p: Params) -> pl.DataFrame:
    """1.12, 1.13: the first switch to low support that lasts. Flags are null on days that are not eligible.

    The switch must be charted at or after eligible_time, before midnight and not after the first
    ICU ventilation ends. Full support must have run for sbt.minimum_full_support_minutes without a break
    right up to it (C7). With sbt.skip_blank_ps_before_switch, rows whose support is not known just
    before the switch are skipped and the last known support counts (DEV-10).

    Time on the ventilator counts up to the end of the followed ventilation. A T-piece charted as the
    device ends that ventilation, and the trial goes on.
    """
    wide = read_blank_support(wide, p)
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


def sensitivities(wide: pl.DataFrame, icu_days: pl.DataFrame, p: Params) -> pl.DataFrame:
    """The same rules with one thing changed: File 1 columns, keyed by day (docs/outcomes.md).

    Each has its own days on which eligibility is not known: a day that is certain with 5 hours can be unknown with 6.
    """
    def rerun_rules(name, table=wide, **changes):
        changed = p.replace(**changes)
        days = delivery(table, eligibility(table, icu_days, changed), changed)
        return days.select(DAY, pl.col("is_eligible").alias(f"SBT_eligible_{name}"),
                           pl.col("is_indeterminate").alias(f"SBT_elig_unknown_{name}"),
                           pl.col("SBT_delivery_2min_primary").alias(f"SBT_delivered_2min_{name}"))

    shorter = rerun_rules("5h", sbt__eligibility_hours=p("sensitivity.eligibility_hours"))
    missing_ok = rerun_rules("missing_ok", sbt__missing_values_pass=True)
    paralytic_24h = rerun_rules("paralytic_24h", paralytics_off_after(wide, p("sensitivity.paralytic_off_hours"), p))
    peep = p("sensitivity.peep_max")   # one limit for the night, the trial and CPAP
    peep5 = rerun_rules("peep5", sbt__peep_max=peep, sbt__delivery_peep_max=peep, sbt__delivery_cpap_max=peep)
    return (shorter.join(missing_ok, on=DAY, validate="1:1").join(paralytic_24h, on=DAY, validate="1:1")
            .join(peep5, on=DAY, validate="1:1"))


def consort_nodes(days: pl.DataFrame, day_box, p: Params) -> list[dict]:
    """Ventilator days to eligible days to delivery; follows the steps of vent_day_nodes()."""
    vent, eligible = days.filter("is_vent_day"), days.filter("is_eligible")
    why = [consort.line(key, label, vent.filter(pl.col("eligibility_failure_reason") == key).height)
           for key, label in NOT_ELIGIBLE.items()]
    nodes = [
        consort.exclusion("not_eligible", vent.height - eligible.height, why),
        day_box("eligible", f"SBT-eligible days (conditions held {p('sbt.eligibility_hours')} h in a row)", eligible)]
    for (name, key), title in zip(DELIVERY.items(), TITLES, strict=True):
        nodes.append(consort.panel(
            name, f"{title}: switched to low support for at least {p(key)} min",
            consort.line("delivered", "Delivered", eligible.filter(pl.col(name) == 1).height, eligible.height),
            *(consort.line(reason, label, eligible.filter(pl.col(f"{name}_failure") == reason).height, eligible.height)
              for reason, label in NOT_DELIVERED.items())))
    return nodes
