"""SBT rules: eligible day, delivery, CONSORT.

Crosswalk: P28, P29, P31, 1.9, 1.12, 1.13 and fix C7. Polars in, polars out.
The wide table carries device, mode and settings forward, so every row shows the support at that time.

Why, in clinical terms (each number has its reason and source beside it in config/abtrise_params.yaml):
  - Ready for a trial: enough oxygen on little support and little or no vasopressor, all night. The oxygen
    limits are those of the ABC trial (Girard 2008, PMID 18191684), the vasopressor limit that of WEAN SAFE
    (Pham 2023, PMID 36693401).
  - A trial is a T-piece or low pressure support (Boles 2007, PMID 17470624; Subira 2019, PMID 31184740).
    Thirty minutes are as good as two hours (Esteban 1999, PMID 9927366). Two minutes mark that a trial was begun.
  - A trial starts from full support. Low pressure support with a high PEEP is not trial settings, so a step
    down from it is a trial (D-69). In APRV the charted low pressure is not a PEEP (Jain 2016, PMID 27207149).
  - CLIF 2.1 charts a T-piece on a ventilator as the mode Blow by (D-70), and in the mode Other nothing can be
    read: the day is then "not known", never "not eligible" (D-71). An inconclusive result is its own group
    (Shinkins 2013, doi:10.1136/bmj.f2778).
"""
import polars as pl

from helper import consort
from helper.params import Params
from helper.sat import no_paralytic, on_imv, paralytics_off_after, running
from helper.trial_contract import follows_full_support
from helper.trials import DAY, ID, any_in_night, held_in_night, minutes, night_eligibility, spells

NOT_ELIGIBLE = {
    "unknown": "Not known: FiO2, PEEP or SpO2 never charted, a mode that does not say what the ventilator does, "
               "a vasopressor dose without a usable unit, or a paralytic without a charted stop",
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
def in_mode(p: Params, key: str) -> pl.Expr:
    """On IMV in one of the modes that the YAML lists under `key`."""
    return on_imv(p) & pl.col("mode_category").is_in(p(key)).fill_null(False)


def support_unknown(p: Params) -> pl.Expr:
    """On IMV in a mode that does not say what the ventilator does (Other): support and PEEP are not known (D-71)."""
    return in_mode(p, "sbt.unreadable_modes")


def respiratory_stable(p: Params) -> pl.Expr:
    """P28. One value outside its limit settles it: not stable. Otherwise a value that was never charted
    makes it not known (null), or passes with sbt.missing_values_pass.

    The PEEP column holds another pressure in a mode without a PEEP (APRV), so such a row never passes.
    In a mode that does not say what the ventilator does the PEEP is not known, whatever is charted (D-71).
    """
    def charted(within_limit: pl.Expr) -> pl.Expr:
        return within_limit.fill_null(True) if p("sbt.missing_values_pass") else within_limit

    oxygen = charted((pl.col("fio2_set") <= p("sbt.fio2_max")) & (pl.col("spo2") >= p("sbt.spo2_min")))
    peep = (pl.when(in_mode(p, "sbt.modes_without_peep")).then(False)
            .when(support_unknown(p)).then(pl.lit(None, pl.Boolean))
            .otherwise(charted(pl.col("peep_set") <= p("sbt.peep_max"))))
    return oxygen & peep


def hemodynamic_stable(p: Params) -> pl.Expr:
    """P28. No vasopressor charted passes. A running dose that could not be converted makes it not known (null),
    unless the other vasopressors alone are over the limit."""
    over_limit = (pl.col("nee") > p("sbt.nee_max")).fill_null(False)
    return pl.when(over_limit).then(False).when(~pl.col("nee_unconverted").fill_null(False)).then(True)


def trial_peep_max(p: Params) -> pl.Expr:
    """The highest PEEP of a trial: its own limit for CPAP (pressure support 0)."""
    return pl.when(pl.col("pressure_support_set") == 0).then(p("sbt.delivery_cpap_max")).otherwise(p("sbt.delivery_peep_max"))


def full_support(p: Params) -> pl.Expr:
    """C7 and D-69: on IMV in one of the full-support modes, with pressure support above the SBT level, or in the
    pressure support mode with a PEEP above that of a trial.

    Never on a T-piece. Null in a mode that does not say what the ventilator does: the support is not known.
    """
    high_ps = (pl.col("pressure_support_set") > p("sbt.eligibility_ps_above")).fill_null(False)
    high_peep = in_ps_cpap_mode(p) & (pl.col("peep_set") > trial_peep_max(p)).fill_null(False)
    full = (in_mode(p, "sbt.controlled_modes") | on_imv(p) & (high_ps | high_peep)) & ~on_t_piece_mode(p)
    return pl.when(~support_unknown(p)).then(full)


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
    ps, peep = pl.col("pressure_support_set"), pl.col("peep_set")
    supported = in_ps_cpap_mode(p) & (ps <= p("sbt.delivery_ps_max")) & (peep <= trial_peep_max(p))
    return supported.fill_null(False) | on_t_piece_mode(p) | on_t_piece_device(p)


def on_t_piece_mode(p: Params) -> pl.Expr:
    """A T-piece charted as the mode of a ventilator: by its name, or as the mode category Blow by, which is how
    CLIF 2.1 records it (D-70)."""
    named = pl.col("mode_name").is_in(p("sbt.t_piece_names")).fill_null(False)
    category = pl.col("mode_category").is_in(p("sbt.t_piece_modes") + p("sbt.t_piece_names")).fill_null(False)
    return on_imv(p) & (named | category)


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
def started_from_full_support(wide: pl.DataFrame, days: pl.DataFrame, reached: pl.Expr, full: pl.Expr, p: Params) -> pl.DataFrame:
    """Two checks per ventilator day at the time `reached`, at which the hours are complete.

    _full_support: `full` had held sbt.eligibility_full_support_minutes without a break in that night.
    _already_low: the patient was on low support already. A switch exactly at that time is a delivery.
    _passed: a trial can start from then on. Days without that time have no row.
    """
    nights = days.filter("is_vent_day", reached.is_not_null()).select(ID, DAY, "night_start", reached.alias("_reached"))
    in_night = pl.min_horizontal("end", "_reached") - pl.max_horizontal("start", "night_start")
    full = nights.join(spells(wide, full), on=ID).filter(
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
    complete earlier, so step 2 is checked at that time as well, and a support that is not known counts as full
    support there. A failure flag means that the condition, on its own, was not met, whatever the values that
    are not known were.
    has_paralytics means any paralytic in the night, mode_without_peep and unreadable_mode such a mode in the
    night (D-71). Null off ventilator days.
    """
    hours, vent_day, wide = p("sbt.eligibility_hours"), pl.when("is_vent_day"), read_blank_support(wide, p)
    in_a_row = p("sbt.eligibility_in_a_row")
    out = night_eligibility(wide, days, eligible_state(p), hours, in_a_row)
    out = out.with_columns(  # the Excel name (3.2): the conditions never held for the hours of the YAML
        vent_day.then(pl.coalesce("eligible_time", "possible_time").is_null()).alias("no_6h_window"),
        pl.lit(None, pl.Boolean).alias("already_low_support"))
    out = out.join(any_in_night(wide, days, has_paralytics=running(p, "paralytics"),
                                mode_without_peep=in_mode(p, "sbt.modes_without_peep"),
                                unreadable_mode=support_unknown(p)), on=DAY, how="left")
    for name, condition in conditions(p).items():
        alone = held_in_night(spells(wide, condition.fill_null(True)), days, hours, in_a_row)
        out = out.with_columns(vent_day.then(~pl.col(DAY).is_in(alone[DAY].implode())).alias(name))

    if not p("sbt.mode_whole_time"):
        known, possible = pl.col("eligible_time"), pl.col("possible_time")
        checks = started_from_full_support(wide, out, pl.coalesce(known, possible, "night_end"), full_support(p), p)
        if_good = started_from_full_support(wide, out, possible, full_support(p).fill_null(True), p).select(
            DAY, pl.col("_passed").alias("_passed_if_good"))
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


def ventilation_ended_in_trial(p: Params) -> pl.Expr:
    """D-85. True when the first ventilation ended before a started trial reached sbt.delivery_min_long.

    Such a trial was cut short by the extubation, or by another end of that ventilation. It did not fail.
    """
    held_at = pl.col("SBT_delivery_2min_primary_time") + minutes(p("sbt.delivery_min_long"))
    return (pl.col("episode_end") < held_at).fill_null(False)


def sensitivities(wide: pl.DataFrame, eligible: pl.DataFrame, icu_days: pl.DataFrame, p: Params, wide_6h: pl.DataFrame) -> pl.DataFrame:
    """The same rules with one thing changed: File 1 columns, keyed by day (docs/outcomes.md).

    Each has its own days on which eligibility is not known: a day that is certain with 5 hours can be unknown with 6.
    trial_peep5 changes the trial alone, so it keeps the eligible days of the main rule (D-72): `eligible`,
    the result of eligibility() with the main rule.
    wide_6h is the table of step 02 in which a running dose is carried for sensitivity.carry_hours (D-83).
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
    night_peep5 = rerun_rules("night_peep5", sbt__peep_max=p("sensitivity.peep_max"))
    added_up = rerun_rules("added_up", sbt__eligibility_in_a_row=False)   # D-82
    carry_6h = rerun_rules("carry_6h", wide_6h)                           # D-83
    nee_01 = rerun_rules("nee_01", sbt__nee_max=p("sensitivity.nee_max"))   # D-84
    trial_peep5 = delivery(wide, eligible, stricter_trial(p)).select(
        DAY, pl.col("SBT_delivery_2min_primary").alias("SBT_delivered_2min_trial_peep5"))
    return (shorter.join(missing_ok, on=DAY, validate="1:1").join(paralytic_24h, on=DAY, validate="1:1")
            .join(night_peep5, on=DAY, validate="1:1").join(added_up, on=DAY, validate="1:1")
            .join(carry_6h, on=DAY, validate="1:1").join(nee_01, on=DAY, validate="1:1")
            .join(trial_peep5, on=DAY, validate="1:1"))


def stricter_trial(p: Params) -> Params:
    """A trial needs the PEEP of the sensitivity, also on CPAP, or a T-piece."""
    peep = p("sensitivity.peep_max")
    return p.replace(sbt__delivery_peep_max=peep, sbt__delivery_cpap_max=peep)


def without_blow_by(p: Params) -> Params:
    """The rules before D-70: the mode category Blow by is not read as a T-piece."""
    return p.replace(sbt__t_piece_modes=[])


RULE_COUNTS = {
    "peep_alone": "Not eligible for the PEEP limit alone: eligible without it",
    "mode_without_peep": "A mode without a PEEP (APRV) in the night",
    "unknown_unreadable_mode": "Eligibility not known, with a mode that does not say what the ventilator does (Other) in the night",
    "trial_only_above_peep5": "Eligible days whose trial ran at a PEEP above that of the sensitivity only",
    "already_low_above_peep5": "Already on low support when the hours were reached, at a PEEP above that of the sensitivity",
    "trial_only_by_blow_by": "Eligible days whose trial is found only by the mode category Blow by",
}


def rule_flags(wide: pl.DataFrame, days: pl.DataFrame, icu_days: pl.DataFrame, p: Params) -> pl.DataFrame:
    """One true / false column per line of RULE_COUNTS, named rule_<line> and keyed by day. `days` is the day file:
    delivery() with the main rule, joined with sensitivities().

    Each compares the main rule with the same rule after one change, so it shows what that change does.
    """
    trial = pl.col("SBT_delivery_2min_primary")
    eligible = days.drop(pl.col("^SBT_delivery_.*$"))
    no_limit = eligibility(wide, icu_days, p.replace(sbt__peep_max=float("inf"))).select(DAY, pl.col("is_eligible").alias("_no_limit"))
    strict = stricter_trial(p)
    low_at_5 = eligibility(wide, icu_days, strict).select(DAY, pl.col("already_low_support").alias("_low_at_5"))
    no_blow_by = delivery(wide, eligible, without_blow_by(p)).select(DAY, trial.alias("_no_blow_by"))
    joined = days
    for other in (no_limit, low_at_5, no_blow_by):
        joined = joined.join(other, on=DAY, how="left", validate="1:1")
    vent, found = pl.col("is_vent_day"), trial == 1
    flags = {
        "peep_alone": vent & ~pl.col("is_eligible") & ~pl.col("is_indeterminate") & pl.col("_no_limit"),
        "mode_without_peep": vent & pl.col("mode_without_peep"),
        "unknown_unreadable_mode": pl.col("is_indeterminate") & pl.col("unreadable_mode"),
        "trial_only_above_peep5": found & (pl.col("SBT_delivered_2min_trial_peep5") == 0),
        "already_low_above_peep5": pl.col("already_low_support") & ~pl.col("_low_at_5"),
        "trial_only_by_blow_by": found & (pl.col("_no_blow_by") == 0),
    }
    assert list(flags) == list(RULE_COUNTS)
    return joined.select(DAY, *(flag.fill_null(False).alias(f"rule_{name}") for name, flag in flags.items()))


def rule_counts(days: pl.DataFrame, site: str) -> pl.DataFrame:
    """Days and hospitalizations on each line of RULE_COUNTS: counts only, for the shared folder."""
    return pl.DataFrame([
        {"site": site, "rule": name, "what": label, "n_days": days.filter(f"rule_{name}").height,
         "n_hospitalizations": days.filter(f"rule_{name}")[ID].n_unique()}
        for name, label in RULE_COUNTS.items()])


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
