"""SAT rules: eligible day, delivery, awakening, CONSORT.

Crosswalk: P26, P27, 1.8, 1.10, 1.11, 1.23-1.25 and fixes C6, C8. Polars in, polars out.
The wide table carries doses and device forward, so every row shows what is running then.

Drugs (DEV-17, D-78): the sedatives are propofol, lorazepam, midazolam, ketamine and dexmedetomidine. All but
dexmedetomidine must stop for an SAT: a patient on it can be woken, so it may keep running, and alone it does
not make a day eligible. The opioids are fentanyl, morphine and hydromorphone.

Why, in clinical terms (each number has its reason and source beside it in config/abtrise_params.yaml):
  - An SAT stops the sedative infusions until the patient wakes (Kress 2000, PMID 10816184). The ABC trial
    paired it with a breathing trial and stopped the analgesics used for sedation too (Girard 2008, PMID
    18191684): the primary SAT. The modified SAT lets the opioids run, as for a patient in pain.
  - A paralysed patient cannot wake up, so a night with a paralytic is not eligible (Pham 2023, PMID 36693401).
  - Awake is a RASS of 0 or higher (Sessler 2002, PMID 12421743), within 4 hours of the stop.
  - A stop must be charted. An infusion whose entries simply end is not known to have stopped (DEV-18).
"""
import polars as pl

from helper import consort
from helper.params import Params
from helper.trials import DAY, ID, any_in_night, minutes, night_eligibility, spells

NOT_ELIGIBLE = {
    "unknown": "Not known: the entries of a paralytic ended without a charted stop",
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


def drugs_of(p: Params, *groups: str) -> list[str]:
    """The drugs of these medication groups that an SAT is about.

    A sedative that may keep running (sat.may_keep_running: dexmedetomidine) is not one of them: it need not
    stop, and alone it does not make a day eligible (D-78).
    """
    may_run = p("sat.may_keep_running")
    return [drug for group in groups for drug in p(f"medications.{group}") if drug not in may_run]


def running(p: Params, *groups: str) -> pl.Expr:
    """Is a drug of these medication groups running? A dose above 0, charted or carried.

    Not running: every drug is stopped, was never charted, or lapsed (wide.carry_forward).
    """
    return pl.any_horizontal(pl.col(drugs_of(p, *groups)) > 0).fill_null(False)


def lapsed(drug: str) -> pl.Expr:
    """True while the last known dose of the drug was above 0 and its entries have ended, without a charted stop."""
    return pl.col(drug).is_null() & (pl.col(drug).forward_fill().over(ID) > 0).fill_null(False)


def no_paralytic(p: Params) -> pl.Expr:
    """True when no paralytic runs, false while one does, and null when that is not known (DEV-27).

    Not known: a paralytic has lapsed. That lasts until the next entry of the drug.
    """
    not_known = pl.any_horizontal(lapsed(drug) for drug in p("medications.paralytics"))
    return pl.when(running(p, "paralytics")).then(False).when(~not_known).then(True)


def paralytics_off_after(wide: pl.DataFrame, hours: float, p: Params) -> pl.DataFrame:
    """The wide table in which a paralytic counts as stopped `hours` after its last entry (sensitivity S9).

    A dose lapses medications.carry_hours after its last entry, so the rest of the hours is counted from
    the lapse. That moment gets its own row, a copy of the row before it, unless it falls after the last row.
    """
    time, drugs = pl.col("recorded_dttm"), p("medications.paralytics")
    rest = pl.duration(hours=hours - p("medications.carry_hours"))

    def off_from(drug):
        """On the rows of a lapse: the time from which the drug counts as stopped."""
        lapse_start = pl.when(lapsed(drug) & (pl.col(drug).shift(1).over(ID) > 0)).then(time).forward_fill().over(ID)
        return pl.when(lapsed(drug)).then(lapse_start + rest)

    wide = wide.sort(ID, "recorded_dttm")
    ends = pl.concat([wide.select(ID, off_from(drug).alias("recorded_dttm")) for drug in drugs]).drop_nulls().unique()
    last_row = wide.group_by(ID).agg(time.max().alias("_last"))
    new_times = (ends.join(last_row, on=ID).filter(time < pl.col("_last")).drop("_last")
                 .join(wide, on=[ID, "recorded_dttm"], how="anti"))
    copies = new_times.sort("recorded_dttm").join_asof(wide.sort("recorded_dttm"), on="recorded_dttm", by=ID, check_sortedness=False)
    wide = pl.concat([wide, copies.select(wide.columns)]).sort(ID, "recorded_dttm")
    return wide.with_columns(pl.when(time >= off_from(drug)).then(0.0).otherwise(drug).alias(drug) for drug in drugs)


def charted_stops(wide: pl.DataFrame, p: Params, *groups: str) -> pl.DataFrame:
    """The times at which a stop was charted and no drug of these groups runs: ID, `stop` and `ran_until`.

    The last dose known before must be above 0: the drug was running, or its entries had ended (a
    lapse) and the stop was charted late. Repeating a stop is not a new one. A dose of 0 always comes
    from a charted stop, because a lapsed dose is null (trial_contract.limit_carry).
    ran_until: until when the stopped drug was known to run. This is the stop itself, or an earlier lapse.
    """
    drugs = drugs_of(p, *groups)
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
    """1.8: on IMV, on a continuous sedative or opioid, not on a paralytic. Null when only the paralytic is not known."""
    return pl.all_horizontal(on_imv(p), running(p, *SEDATION), no_paralytic(p))


def eligibility(wide: pl.DataFrame, days: pl.DataFrame, p: Params) -> pl.DataFrame:
    """P26, 1.8. Adds eligible_time, is_eligible, is_indeterminate, the night flags and the first reason.

    An indeterminate day would be eligible if no paralytic had run after its entries ended.
    opioid_only: an eligible day on which no sedative ran in the night. Its opioid may be given
    for pain, so these days are also reported on their own. It describes the night only: a sedative
    that starts later and is then stopped can still make a modified SAT (D-26).
    """
    out = night_eligibility(wide, days, eligible_state(p), p("sat.eligibility_hours"), p("sat.eligibility_in_a_row"))
    night = any_in_night(wide, days, has_paralytics=running(p, "paralytics"),
                         _sedation=running(p, *SEDATION), sedative_ran=running(p, "sedatives"))
    why = (
        pl.when(~pl.col("is_vent_day")).then(pl.lit("not_vent_day"))
        .when("is_eligible").then(None)
        .when("is_indeterminate").then(pl.lit("unknown"))
        .when("has_paralytics").then(pl.lit("paralytic"))
        .when("no_sedation").then(pl.lit("no_sedation"))
        .otherwise(pl.lit("too_short"))
    )
    return (
        out.join(night, on=DAY, how="left")
        .with_columns((~pl.col("_sedation")).alias("no_sedation"),
                      (pl.col("is_eligible") & ~pl.col("sedative_ran")).alias("opioid_only"),
                      # the Excel name (3.1): the conditions never held for the hours of the YAML
                      pl.when("is_vent_day").then(~pl.col("is_eligible") & ~pl.col("is_indeterminate")).alias("no_6h_window"))
        .with_columns(why.alias("eligibility_failure_reason"))
        .drop("_sedation", "possible_time")
    )


def drugs_off(wide: pl.DataFrame, p: Params, *groups: str) -> pl.DataFrame:
    """Stretches without any drug of these groups: `off_start` to `restart`."""
    return spells(wide, ~running(p, *groups)).rename({"start": "off_start", "end": "restart"})


def end_of_search(days: pl.DataFrame) -> pl.DataFrame:
    """The eligible days with `_last`, the end of the time in which an SAT can start: midnight, or the
    end of the first ICU ventilation when that is earlier."""
    midnight = (pl.col("icu_day_date") + pl.duration(days=1)).cast(pl.Datetime("us"))
    return days.filter("is_eligible").select(
        ID, DAY, "icu_day_date", "night_start", "eligible_time", "episode_end",
        pl.min_horizontal(midnight, "episode_end").alias("_last"))


def in_search(time: str, p: Params) -> pl.Expr:
    """At or after eligible_time, on the day itself and before the end of the search."""
    after = pl.col(time) >= pl.col("eligible_time") if p("sat.delivery_after_threshold") else pl.lit(True)
    return after & (pl.col(time) < pl.col("_last")) & (pl.col(time).dt.date() >= pl.col("icu_day_date"))


def stops_of_the_day(wide: pl.DataFrame, days: pl.DataFrame, groups: tuple[str, ...], p: Params) -> pl.DataFrame:
    """The charted stops of all drugs of the groups on eligible days: `stop`, and `restart` when one ran again.

    The stopped drug must have run in that night or later: a 0 charted for a drug that lapsed before
    the night only tidies up the chart.
    """
    return (charted_stops(wide, p, *groups).join(drugs_off(wide, p, *groups), on=ID)
            .filter(pl.col("stop").is_between("off_start", "restart"))
            .join(end_of_search(days), on=ID)
            .filter(in_search("stop", p), pl.col("ran_until") > pl.col("night_start")))


def interruptions(wide: pl.DataFrame, days: pl.DataFrame, groups: tuple[str, ...], p: Params) -> pl.DataFrame:
    """Per eligible day: `stopped`, the `time` of the first stop that lasted, and `lapsed`.

    After the stop all drugs must stay off, on IMV, for sat.delivery_off_min.
    `lapsed`: all drugs went off in that time, but by a lapse. Nobody charted when, so this alone is
    not a stop. If the stop was charted later, the period counts from then.
    """
    eligible, stops = end_of_search(days), stops_of_the_day(wide, days, groups, p)
    quiet = spells(wide, ~running(p, *groups) & on_imv(p))
    begin = pl.max_horizontal("start", "stop")        # off from the stop on, or from the return to IMV after it
    held = (
        stops.join(quiet, on=ID)
        .filter(pl.col("end") > pl.col("stop"), pl.col("start") < pl.col("restart"), begin < pl.col("_last"))
        .filter(pl.min_horizontal("end", "episode_end") - begin >= minutes(p("sat.delivery_off_min")))
        .group_by(DAY).agg(begin.min().alias("time"))
    )
    went_off = eligible.join(drugs_off(wide, p, *groups), on=ID).filter(in_search("off_start", p))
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


def extubated_after_stop(wide: pl.DataFrame, days: pl.DataFrame, p: Params) -> pl.Expr:
    """True on a day on which all sedatives and opioids stopped, stayed off, and the patient was
    extubated within sensitivity.extubated_within_min after the stop."""
    out = pl.col("extubation_time")
    found = stops_of_the_day(wide, days, SEDATION, p).join(days.select(DAY, "extubation_time"), on=DAY).filter(
        out <= pl.col("stop") + minutes(p("sensitivity.extubated_within_min")), out <= pl.col("restart"))
    return pl.col(DAY).is_in(found[DAY].implode())


def sensitivities(wide: pl.DataFrame, days: pl.DataFrame, icu_days: pl.DataFrame, p: Params, wide_6h: pl.DataFrame) -> pl.DataFrame:
    """Other definitions of the SAT: File 1 columns, keyed by day (docs/outcomes.md).

    `days` holds the main definitions of `icu_days`. Five sensitivities apply the same rules with one
    thing changed, and two read the days that are eligible in the main definitions in another way.
    wide_6h is the table of step 02 in which a running dose is carried for sensitivity.carry_hours (D-83).
    """
    def rerun_rules(name, delivered, table=wide, **changes):
        changed = p.replace(**changes)
        rerun = delivery(table, eligibility(table, icu_days, changed), changed)
        return rerun.select(DAY, pl.col("is_eligible").alias(f"SAT_eligible_{name}"),
                            pl.col("is_indeterminate").alias(f"SAT_elig_unknown_{name}"),
                            pl.col("SAT_primary_delivery").alias(delivered))

    dex_off = rerun_rules("dex_off", "SAT_delivered_dex_off", sat__may_keep_running=[])   # every sedative must stop
    shorter = rerun_rules("5h", "SAT_delivered_primary_5h", sat__eligibility_hours=p("sensitivity.eligibility_hours"))
    paralytic_24h = rerun_rules("paralytic_24h", "SAT_delivered_primary_paralytic_24h",
                                paralytics_off_after(wide, p("sensitivity.paralytic_off_hours"), p))
    added_up = rerun_rules("added_up", "SAT_delivered_primary_added_up", sat__eligibility_in_a_row=False)   # D-82
    carry_6h = rerun_rules("carry_6h", "SAT_delivered_primary_carry_6h", wide_6h)                           # D-83
    eligible_with_sedative = pl.col("is_eligible") & pl.col("sedative_ran")
    delivered_or_extubated = (pl.col("SAT_primary_delivery") == 1) | extubated_after_stop(wide, days, p)
    same_days = days.select(
        DAY, eligible_with_sedative.alias("SAT_eligible_sedative"),
        (pl.col("is_indeterminate") & pl.col("sedative_ran")).alias("SAT_elig_unknown_sedative"),
        pl.when(eligible_with_sedative).then("SAT_modified_delivery").alias("SAT_delivered_modified_sedative"),
        pl.when("is_eligible").then(delivered_or_extubated.cast(pl.Int8)).alias("SAT_delivered_or_extubated"))
    out = dex_off
    for other in (shorter, paralytic_24h, added_up, carry_6h, same_days):
        out = out.join(other, on=DAY, validate="1:1")
    return out


def awakening(wide: pl.DataFrame, days: pl.DataFrame, assessments: pl.DataFrame, cohort: pl.DataFrame,
              p: Params) -> pl.DataFrame:
    """1.23-1.25, from the first primary interruption of the day (the anchor).

    RASS is taken as charted, never carried forward (C8). Follow-up ends at the outcome of the first
    ICU ventilation (step 01), because after an extubation the RASS no longer tells whether the
    interruption woke a ventilated patient. Events of the two times: 1 = reached, 2 = died on the
    ventilator first, 0 = any other outcome first. RASS_charted: the patient has at least one charted
    RASS until that end. Without one, "not awake" only means that nobody wrote it down.

    awakening_group describes the first awakening.window_hours (DEV-28): "awake" on the ventilator,
    "extubated first" when the extubation came before a charted awakening, or "not awake".
    awakening_4h is 1 for "awake" only.
    """
    anchored = (
        days.filter(pl.col("SAT_primary_delivery") == 1)
        .select(ID, DAY, pl.col("episode_end").alias("_end"), pl.col("SAT_primary_delivery_time").alias("_anchor"))
        .join(cohort.select(ID, (pl.col("imv_outcome") == "died on ventilator").alias("_died"),
                            (pl.col("imv_outcome") == "extubated").alias("_extubated")), on=ID, how="left")
    )
    rass = assessments.filter(pl.col("assessment_category") == "rass", pl.col("numerical_value").is_not_null())
    awake = rass.filter(pl.col("numerical_value") >= p("awakening.rass_min"))
    with_rass = anchored.join(rass, on=ID).filter(pl.col("recorded_dttm") <= pl.col("_end"))[ID].implode()
    restart = spells(wide, running(p, *SEDATION))

    def first_after(events, time, name):
        return (anchored.select(ID, DAY, "_anchor").join(events.select(ID, pl.col(time).alias(name)), on=ID)
                .filter(pl.col(name) > pl.col("_anchor")).group_by(DAY).agg(pl.col(name).min()))

    def hours(end):
        return (end - pl.col("_anchor")).dt.total_microseconds() / 3_600_000_000

    def in_window(time):
        return pl.col(time) <= pl.col("_anchor") + pl.duration(hours=p("awakening.window_hours"))

    group = (pl.when(in_window("_awake") & (pl.col("_awake") <= pl.col("_end"))).then(pl.lit("awake"))
             .when(in_window("_end") & pl.col("_extubated")).then(pl.lit("extubated first"))
             .otherwise(pl.lit("not awake")))
    out = (anchored.join(first_after(awake, "recorded_dttm", "_awake"), on=DAY, how="left")
           .join(first_after(restart, "start", "_restart"), on=DAY, how="left")
           .with_columns(group.alias("awakening_group"),
                         pl.col(ID).is_in(with_rass).cast(pl.Int8).alias("RASS_charted"))
           .with_columns((pl.col("awakening_group") == "awake").cast(pl.Int8).alias("awakening_4h")))
    for event, time, flag in (("_awake", "time_to_RASS0_h", "RASS0_event"), ("_restart", "time_to_reinit_h", "reinit_event")):
        reached = (pl.col(event) <= pl.col("_end")).fill_null(False)
        out = out.with_columns(
            hours(pl.when(reached).then(event).otherwise("_end")).alias(time),
            pl.when(reached).then(1).when("_died").then(2).otherwise(0).cast(pl.Int8).alias(flag))
    return out.select(DAY, "RASS_charted", "awakening_group", "awakening_4h", "time_to_RASS0_h", "RASS0_event", "time_to_reinit_h", "reinit_event")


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
