"""Analysis 3: how the first ventilation ended, and what followed the first extubation.

PI decisions of 2027-01-01 (D-73 to D-75). Polars in, polars out. Every time is in days from the intubation.

The outcome is the first extubation in the study hospital within 28 days that is not followed by death or by a
discharge to hospice within 48 hours. Anything that makes it impossible is a competing event.

Why, in clinical terms:
  - 48 hours. The consensus on weaning calls an extubation a success when the patient needs no ventilator for
    48 hours, and a death within 48 hours a failure (Boles 2007, PMID 17470624). Of 67 studies, 30 used 48 hours
    and 5 used 7 days (Torrini 2021, PMID 34782003). WEAN SAFE used 7 days (Pham 2023, PMID 36693401): the check `7d`.
  - Hospice counts with the deaths. A tube removed for comfort is no liberation, and CLIF does not record why a tube
    was removed. After a comfort extubation half of the patients die within an hour, some only after days (Cooke
    2010, PMID 20363840; Huynh 2013, PMID 24083651), and some leave for hospice. Counting hospice with the deaths
    follows the mortality outcomes (Kozar 2014, PMID 24553529; Prescott 2025, PMID 40202753). No study gives the
    time from a comfort extubation to the discharge to hospice: for that part the 48 hours are a judgment.
  - Competing events, not censoring. Censoring says the patient could still be extubated later. A patient with a
    tracheostomy never is, and one who leaves on the ventilator for a long-term care hospital has a tracheostomy,
    charted or not (Andersen 2012, PMID 22253319; Austin 2016, PMID 26858290; tracheostomy as continued
    ventilation: Yehya 2019, PMID 31034248).
  - No recorded death means alive. EHR death records miss deaths after discharge (Curtis 2018, PMID 29756355), so
    the site's count of such patients is shared.
"""
import polars as pl

from helper.analysis_files import CLOSED, _days
from helper.cohort import discharged_to, linked_death
from helper.params import Params
from helper.trials import ID

START, OUT, LEFT = pl.col("intubation_time"), pl.col("imv_outcome_time"), pl.col("discharge_dttm")
EXTUBATED, ON_VENTILATOR = pl.col("imv_outcome") == "extubated", pl.col("imv_outcome") == "discharged on ventilator"
# Endings that compete with the extubation under every rule. Hospice and a transfer depend on the rule.
ALWAYS_COMPETING = ["extubation, then death", "extubation, then hospice", "died on ventilator", "tracheostomy", "tracheostomy not charted"]
GROUPS = ("sbt", "trial settings", "neither")   # the rows of the reintubation table


def checks(p: Params) -> dict[str, Params]:
    """The settings of each check: the main rule with one thing changed (D-74). The name ends the File 2 columns."""
    def change(**setting) -> Params:
        return p.replace(**{f"first_extubation__{key}": value for key, value in setting.items()})

    return {"every_extubation": change(cancel_hours=None),             # whatever follows it (rules document of 2026-12-23)
            "7d": change(cancel_hours=p("first_extubation.cancel_hours_long")),
            "hospice_never": change(hospice_counts=False),             # the rule before D-73
            "transfers_censored": change(transfer_competes=False)}


def stay_is_closed() -> pl.Expr:
    """The discharge category says how the stay ended, so what followed the ventilation is known."""
    category = pl.col("discharge_category").cast(pl.String).str.to_lowercase()
    return (category.is_in(CLOSED) & (START < LEFT)).fill_null(False)


def _within_window(time: pl.Expr, p: Params) -> pl.Expr:
    """`time` lies within the window after the extubation. Never, when every extubation counts."""
    hours = p("first_extubation.cancel_hours")
    return pl.lit(False) if hours is None else (time <= OUT + pl.duration(hours=hours)).fill_null(False)


def followed_by_death(p: Params) -> pl.Expr:
    """The first extubation, and the linked death within the window (D-49)."""
    return EXTUBATED & _within_window(linked_death(p, "intubation_time"), p)


def followed_by_hospice(p: Params) -> pl.Expr:
    """The first extubation, and a discharge to hospice within the window."""
    counts = pl.lit(p("first_extubation.hospice_counts"))
    return EXTUBATED & counts & discharged_to(p("death.hospice_category")) & _within_window(LEFT, p)


def ending(p: Params) -> pl.Expr:
    """How the first ventilation ended, in the order in which the rules apply.

    extubated                  the event
    extubation, then death     the linked death within the window: the extubation does not count
    extubation, then hospice   a discharge to hospice within the window: the same
    died on ventilator, tracheostomy, end not charted (D-45)   as step 01 found them
    hospice on ventilator      discharged to hospice with the tube in place
    transferred on ventilator  left for another acute hospital with the tube in place
    tracheostomy not charted   left on the ventilator for any other place
    on ventilator at day 28    whatever happened later
    null                       the stay is not closed and no extubation within 28 days is seen: not known
    """
    after_day_28 = (OUT > START + pl.duration(days=p("first_extubation.follow_up_days"))).fill_null(True)
    return (
        pl.when(~stay_is_closed() & (~EXTUBATED | after_day_28)).then(pl.lit(None, pl.String))
        .when(after_day_28).then(pl.lit("on ventilator at day 28"))
        .when(followed_by_death(p)).then(pl.lit("extubation, then death"))
        .when(followed_by_hospice(p)).then(pl.lit("extubation, then hospice"))
        .when(EXTUBATED).then(pl.lit("extubated"))
        .when(ON_VENTILATOR & discharged_to(p("death.hospice_category"))).then(pl.lit("hospice on ventilator"))
        .when(ON_VENTILATOR & discharged_to(p("first_extubation.transfer_category"))).then(pl.lit("transferred on ventilator"))
        .when(ON_VENTILATOR).then(pl.lit("tracheostomy not charted"))
        .otherwise("imv_outcome")
    )


def event(p: Params) -> pl.Expr:
    """extubated, competing or censored, from the column `ending`."""
    competing = [*ALWAYS_COMPETING,
                 *(["hospice on ventilator"] if p("first_extubation.hospice_counts") else []),
                 *(["transferred on ventilator"] if p("first_extubation.transfer_competes") else [])]
    found = pl.col("ending")
    return (pl.when(found == "extubated").then(pl.lit("extubated"))
            .when(found.is_in(competing)).then(pl.lit("competing"))
            .when(found.is_not_null()).then(pl.lit("censored")))


def time(p: Params) -> pl.Expr:
    """Days from the intubation to the ending, from the column `ending`. The follow-up stops at day 28."""
    found = pl.col("ending")
    return (pl.when(found == "on ventilator at day 28").then(float(p("first_extubation.follow_up_days")))
            .when(found.is_not_null()).then(_days(OUT - START)))


def endings(cohort: pl.DataFrame, p: Params) -> pl.DataFrame:
    """One row per hospitalization: ending, event (extubated, competing or censored), time and extubation_cancelled.

    Needs intubation_time, imv_outcome, imv_outcome_time, discharge_dttm, discharge_category and death_dttm.
    A patient who leaves the hospital alive and has no recorded death is alive.
    extubation_cancelled: the first extubation does not count, also when it lies after day 28. The daily models
    count ventilator days, so they can reach such an extubation.
    """
    cancelled = followed_by_death(p) | followed_by_hospice(p)
    named = cohort.select(ID, START, OUT, ending(p).alias("ending"), cancelled.alias("extubation_cancelled"))
    return named.select(ID, "ending", event(p).alias("event"), time(p).alias("time"), "extubation_cancelled")


def file2_columns(cohort: pl.DataFrame, p: Params) -> pl.DataFrame:
    """A3_ending, A3_event, A3_time and A3_extubation_cancelled of the main rule, and the last three of each check."""
    out = endings(cohort, p).select(ID, pl.exclude(ID).name.prefix("A3_"))
    for name, changed in checks(p).items():
        other = endings(cohort, changed).select(ID, pl.exclude(ID, "ending").name.map(lambda column, name=name: f"A3_{column}_{name}"))
        out = out.join(other, on=ID, validate="1:1")
    return out


# -- counts for the shared folder (D-75) -------------------------------------------------
def ending_counts(cohort: pl.DataFrame, sbt_days: pl.DataFrame, p: Params) -> pl.DataFrame:
    """Hospitalizations by rule and ending, and how many of them had an SBT on any day.

    The lines of the main rule and of the 7-day rule show whom each rule moves, deaths and hospice apart.
    """
    with_sbt = pl.col(ID).is_in(sbt_days.filter(pl.col("SBT_delivery_2min_primary") == 1)[ID].unique().implode())
    rules = {"main": p, "7d": checks(p)["7d"]}
    counted = [endings(cohort, rule).group_by(pl.col("ending").fill_null("not known"))
               .agg(n_hospitalizations=pl.len(), n_with_sbt=with_sbt.sum())
               .select(pl.lit(name).alias("rule"), pl.all()).sort("ending") for name, rule in rules.items()]
    return pl.concat(counted).with_columns((pl.col("n_hospitalizations") - pl.col("n_with_sbt")).alias("n_without_sbt"))


def discharged_alive(cohort: pl.DataFrame, p: Params) -> pl.DataFrame:
    """The limits of the death records, as two counts.

    home_without_death_record: a first extubation that counts, then a live discharge within the longer window
    and no recorded death. Such a patient is alive in every rule.
    deaths_after_discharge: recorded deaths after a live discharge. 0 means the site sees no death outside the hospital.
    """
    death, long = linked_death(p, "intubation_time"), pl.duration(hours=p("first_extubation.cancel_hours_long"))
    rows = cohort.join(endings(cohort, p).select(ID, "ending"), on=ID)
    sent_home = rows.filter(pl.col("ending") == "extubated", LEFT <= OUT + long, death.is_null())
    died_later = rows.filter(~discharged_to(p("death.expired_category")), death > LEFT)
    return pl.DataFrame({"measure": ["home_without_death_record", "deaths_after_discharge"],
                         "n_hospitalizations": [sent_home.height, died_later.height]})


def before_extubation(cohort: pl.DataFrame, sbt_days: pl.DataFrame, p: Params) -> pl.DataFrame:
    """The group of each first extubation, by what the day file shows in the hours before it.

    sbt: an SBT was counted. trial settings: no new SBT, but the patient was already on trial settings when the
    hours of the night were reached. neither: CLIF cannot tell a planned extubation from a self-extubation here.
    """
    hours = pl.duration(hours=p("first_extubation.before_extubation_hours"))

    def shortly_before(at: str) -> pl.Expr:
        return pl.col(at).is_between(OUT - hours, OUT).fill_null(False)

    first = cohort.filter(EXTUBATED).select(ID, OUT)
    seen = sbt_days.join(first, on=ID).group_by(ID).agg(
        ((pl.col("SBT_delivery_2min_primary") == 1) & shortly_before("SBT_delivery_2min_primary_time")).any().alias("_sbt"),
        (pl.col("already_low_support").fill_null(False) & shortly_before("night_end")).any().alias("_low"))
    group = pl.when("_sbt").then(pl.lit("sbt")).when("_low").then(pl.lit("trial settings")).otherwise(pl.lit("neither"))
    return first.select(ID).join(seen, on=ID, how="left").select(ID, group.alias("group"))


def reintubation_table(cohort: pl.DataFrame, groups: pl.DataFrame, episodes: pl.DataFrame, p: Params) -> pl.DataFrame:
    """Every first extubation, by group: reintubated, died or sent to hospice without it, or neither.

    Extubation failure is a reintubation or a death within 48 hours (Boles 2007, PMID 17470624; Esteban 1999,
    PMID 9927366), or within 7 days (Pham 2023, PMID 36693401). The three 48-hour columns add up to the
    extubations. A patient who left the hospital before a window ended and was not seen again counts as not
    reintubated, and is counted. No model: the group "neither" mixes planned and unplanned extubations.
    `groups` comes from before_extubation(). `episodes` are all ventilation episodes of the stay
    (cohort.all_episodes), in the same clock as `cohort`.
    """
    short, long = (pl.duration(hours=hours) for hours in p("first_extubation.reintubation_hours"))
    first = cohort.filter(EXTUBATED)
    again = (episodes.join(first.select(ID, OUT), on=ID).filter(pl.col("episode_start") >= OUT)
             .group_by(ID).agg(pl.col("episode_start").min().alias("_again")))
    rows = (first.join(again, on=ID, how="left").join(groups, on=ID)
            .join(endings(cohort, p).select(ID, "extubation_cancelled"), on=ID))
    back_short, back_long = ((pl.col("_again") <= OUT + window).fill_null(False) for window in (short, long))
    lost = pl.col("extubation_cancelled") & ~back_short
    alive = ~pl.col("extubation_cancelled")
    table = rows.group_by("group").agg(
        n_extubations=pl.len(), n_reintubated_48h=back_short.sum(), n_died_or_hospice_48h=lost.sum(),
        n_neither_48h=(~back_short & ~lost).sum(), n_reintubated_7d=back_long.sum(),
        n_discharged_48h=(alive & ~back_short & (LEFT <= OUT + short)).sum(),
        n_discharged_7d=(alive & ~back_long & (LEFT <= OUT + long)).sum())
    return pl.DataFrame({"group": GROUPS}).join(table, on="group", how="left").fill_null(0)


def trials_followed(cohort: pl.DataFrame, sbt_days: pl.DataFrame, p: Params) -> pl.DataFrame:
    """Trials of each kind, and how many were followed within the window by death or hospice, or by a first
    extubation that does not count (D-70, D-75).

    A comfort extubation can start on trial settings. The rules may read that as an SBT; a nurse would not chart one.
    """
    window = pl.duration(hours=p("first_extubation.cancel_hours"))
    lost = pl.min_horizontal(linked_death(p, "intubation_time"), pl.when(discharged_to(p("death.hospice_category"))).then(LEFT))
    facts = cohort.select(ID, lost.alias("_lost"), OUT).join(endings(cohort, p).select(ID, "extubation_cancelled"), on=ID)
    days = sbt_days.filter("is_vent_day").join(facts, on=ID)
    found = pl.col("SBT_delivery_2min_primary") == 1
    kinds = {"algorithm": (found, "SBT_delivery_2min_primary_time"),
             "algorithm, found only by Blow by": (found & pl.col("rule_trial_only_by_blow_by"), "SBT_delivery_2min_primary_time"),
             "flowsheet": (pl.col("sbt_ground_truth") == 1, "sbt_first_delivery_time")}
    rows = []
    for kind, (is_trial, time_column) in kinds.items():
        at = pl.col(time_column)
        trials = days.filter(is_trial, at.is_not_null())
        rows.append({"trial": kind, "n_trials": trials.height,
                     "n_death_or_hospice_48h": trials.filter(pl.col("_lost").is_between(at, at + window)).height,
                     "n_cancelled_extubation_48h": trials.filter("extubation_cancelled", OUT.is_between(at, at + window)).height})
    return pl.DataFrame(rows)
