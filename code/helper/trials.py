"""Rules shared by the SAT and SBT steps: how long a condition held, day labels, prior day.

Crosswalk: P32, P34, P36-P41, 1.14-1.18. Polars in, polars out.

Why, in clinical terms:
  - Eligibility is judged in the night, before the morning round at which a trial is decided (King 2026,
    PMID 42427835). "For hours in a row" means the patient was ready all that time, not for a moment.
  - The flowsheet says that a nurse charted a trial. A failed trial was done, so "fail" counts as delivered.
  - A ventilator day runs from 05:00 to 05:00, so an extubation at 03:00 belongs to the day before (rule 6).
"""
import polars as pl

from helper.cohort import linked_death
from helper.params import Params

ID, DAY = "hospitalization_id", "hosp_id_icu_day"
TIME = pl.col("recorded_dttm")


def minutes(value: float) -> pl.Expr:
    return pl.duration(seconds=int(value * 60))


def spells(wide: pl.DataFrame, condition: pl.Expr) -> pl.DataFrame:
    """Unbroken stretches (start, end) in which the condition holds, in the order of the rows.

    `wide` must be sorted by hospitalization and time, as step 02 writes it: steps 03 and 04 call this
    about a hundred times, so nothing is sorted here. A charted state lasts until the next charted row,
    so a stretch ends at the first row where the condition fails. Nothing is assumed after the last row
    of a hospitalization.
    """
    holds, patient = pl.col("_holds"), pl.col(ID)
    after_same_patient = (holds.shift(1) & (patient == patient.shift(1))).fill_null(False)
    before_same_patient = (holds.shift(-1) & (patient == patient.shift(-1))).fill_null(False)
    rows = wide.select(ID, TIME, condition.fill_null(False).alias("_holds")).with_columns(
        (holds & ~after_same_patient).alias("_first"), (holds & ~before_same_patient).alias("_last"),
        pl.when(patient == patient.shift(-1)).then(TIME.shift(-1)).otherwise(TIME).alias("_next"))
    return pl.concat([rows.filter("_first").select(ID, TIME.alias("start")),
                      rows.filter("_last").select(pl.col("_next").alias("end"))], how="horizontal")


def held_in_night(held: pl.DataFrame, days: pl.DataFrame, hours: float, in_a_row: bool = True) -> pl.DataFrame:
    """First time in the night at which the condition had held for `hours`, per ventilator day.

    in_a_row (D-81): in one stretch, so a break restarts the clock. Otherwise the stretches of the night
    are added up (D-82, the sensitivity added_up), and the time is that at which their sum reaches the hours.
    """
    start, end, needed = pl.max_horizontal("start", "night_start"), pl.min_horizontal("end", "night_end"), minutes(60 * hours)
    in_night = days.filter("is_vent_day").select(ID, DAY, "night_start", "night_end").join(held, on=ID)
    if in_a_row:
        return in_night.filter(end - start >= needed).group_by(DAY).agg((start.min() + needed).alias("eligible_time"))
    pieces = in_night.select(DAY, start.alias("start"), end.alias("end")).filter(pl.col("end") > pl.col("start")).sort(DAY, "start")
    total = (pl.col("end") - pl.col("start")).cum_sum().over(DAY)
    return (pieces.with_columns(total.alias("_total")).filter(pl.col("_total") >= needed)
            .group_by(DAY, maintain_order=True).agg((pl.col("end") - (pl.col("_total") - needed)).first().alias("eligible_time")))


def night_eligibility(wide: pl.DataFrame, days: pl.DataFrame, state: pl.Expr, hours: float, in_a_row: bool = True) -> pl.DataFrame:
    """Adds eligible_time, is_eligible and is_indeterminate from a row state that is true, false or null (not known).

    Eligible: the state is known to hold for `hours` inside the night, in a row or added up, first at eligible_time.
    Indeterminate: not eligible, but it would be if every row that is not known held.
    Its hours would first be reached at possible_time.
    Otherwise the day is not eligible, whatever the missing values were.
    """
    known = held_in_night(spells(wide, state.fill_null(False)), days, hours, in_a_row)
    possible = held_in_night(spells(wide, state.fill_null(True)), days, hours, in_a_row).rename({"eligible_time": "possible_time"})
    eligible = pl.col("eligible_time").is_not_null()
    return days.join(known, on=DAY, how="left").join(possible, on=DAY, how="left").with_columns(
        eligible.alias("is_eligible"),
        (~eligible & pl.col("possible_time").is_not_null()).alias("is_indeterminate"))


def any_in_night(wide: pl.DataFrame, days: pl.DataFrame, **conditions: pl.Expr) -> pl.DataFrame:
    """True when a condition holds at any time of the night, per ventilator day. The night ends just before night_end."""
    nights = days.filter("is_vent_day").select(ID, DAY, "night_start", "night_end")
    out = nights.select(DAY)
    for name, condition in conditions.items():
        hit = (nights.join(spells(wide, condition), on=ID)
               .filter((pl.col("start") < pl.col("night_end")) & (pl.col("end") > pl.col("night_start"))))
        out = out.with_columns(pl.col(DAY).is_in(hit[DAY].implode()).alias(name))
    return out


def flowsheet_days(assessments: pl.DataFrame, days: pl.DataFrame, trial: str, p: Params) -> pl.DataFrame:
    """1.14-1.17 for trial 'sat' or 'sbt': label, last charted text and number of entries, per ICU day.

    Three columns beyond the Excel, because the last text of a day hides the earlier ones:
    screen_done = a screen result or screen performed = yes at any time of the day,
    delivery_count = the number of different times at which a delivery was charted, and
    first_delivery_time = the first of them.

    Label 1 = a result charted in delivery pass/fail, or delivery performed = yes. A failed trial was
    done, so "fail" counts. A text that starts with "no" or "not" says that none was done (rule V8).
    Screening fields never count. Nothing charted = 0. Step 01 has already mapped yes / no to 1 / 0.
    """
    fields = [f"{trial}_{x}" for x in ("screen_pass_fail", "screen_performed", "delivery_pass_fail", "delivery_performed")]
    pass_fail, performed = f"{trial}_delivery_pass_fail", f"{trial}_delivery_performed"
    field, text = pl.col("assessment_category"), pl.col("_text")
    screen_pass_fail, screen_performed = f"{trial}_screen_pass_fail", f"{trial}_screen_performed"
    yes = (pl.col("numerical_value") == 1).fill_null(False)
    first_word = text.str.strip_chars().str.to_lowercase().str.extract(r"^([a-z]+)")
    not_done = first_word.is_in(p("assessments.not_delivered_words")).fill_null(False)
    delivery = ((field == pass_fail) & ~not_done) | ((field == performed) & yes)
    screen = (field == screen_pass_fail) | ((field == screen_performed) & yes)
    charted = (
        assessments.filter(field.is_in(fields))
        .with_columns(pl.coalesce("categorical_value", pl.col("numerical_value").cast(pl.Utf8)).alias("_text"),
                      TIME.dt.date().alias("icu_day_date"))
        .filter(text.is_not_null())
        .sort(ID, "recorded_dttm")
        .group_by(ID, "icu_day_date", maintain_order=True).agg(
            *(text.filter(field == f).last().alias(f"{f}_raw") for f in fields),
            (field == pass_fail).sum().cast(pl.Int64).alias(f"{pass_fail}_count"),
            pl.col("recorded_dttm").filter(delivery).n_unique().cast(pl.Int64).alias(f"{trial}_delivery_count"),
            pl.col("recorded_dttm").filter(delivery).min().alias(f"{trial}_first_delivery_time"),
            delivery.any().cast(pl.Int8).alias(f"{trial}_ground_truth"),
            screen.any().cast(pl.Int8).alias(f"{trial}_screen_done"))
    )
    return (
        days.select(ID, DAY, "icu_day_date").join(charted, on=[ID, "icu_day_date"], how="left")
        .with_columns(pl.col(f"{pass_fail}_count", f"{trial}_delivery_count", f"{trial}_ground_truth",
                             f"{trial}_screen_done").fill_null(0))
        .drop(ID, "icu_day_date")
    )


def prior_day(wide: pl.DataFrame, p: Params) -> pl.DataFrame:
    """P37-P41: medians and any dose > 0 on the calendar day before, keyed by the day itself.

    Rows added for a lapsed dose (expiry_row) are not charted, so they are left out.
    nee_prior is the median, 0 when a vasopressor ran for less than half of the rows. nee_prior_mean and
    nee_prior_max describe the same day in two other ways.
    nee_unknown_prior: the vasopressor dose was not known at some time of that day, so
    these three do not show all of it.
    vaso_prior: a vasopressor was running at any charted row of that day, the same rule as for the
    sedatives.
    """
    sedatives, opioids = p("medications.sedatives"), p("medications.opioids")

    def given(drugs):
        return pl.any_horizontal(pl.col(drugs) > 0).fill_null(False).any()

    charted = wide.filter(~pl.col("expiry_row"))
    return charted.group_by(ID, (pl.col("icu_day") + 1).alias("icu_day")).agg(
        *(pl.col(column).median().alias(name) for name, column in {
            "fio2_prior": "fio2_set", "peep_prior": "peep_set", "nee_prior": "nee",
            "rass_prior": "rass", "gcs_prior": "gcs_total"}.items()),
        pl.col("nee").mean().alias("nee_prior_mean"), pl.col("nee").max().alias("nee_prior_max"),
        pl.col("nee_unconverted").any().alias("nee_unknown_prior"),
        ((pl.col("nee") > 0).fill_null(False) | pl.col("nee_unconverted")).any().alias("vaso_prior"),
        *(given([drug]).alias(f"{drug}_prior") for drug in sedatives + opioids),
        given(p("medications.benzodiazepines")).alias("bzd_prior"),
        given(opioids).alias("opioid_prior"),
        given(["max_paralytics"]).alias("nmb_prior"),
    )


def day_outcome(days: pl.DataFrame, cohort: pl.DataFrame, p: Params) -> pl.DataFrame:
    """P34, 1.18: 3 = the day of death, else 2 = the day of extubation, else 0. Both also as true / false.

    With night_window.outcome_until_night_end a day runs from the end of its night to the end of the
    next night. An extubation at 03:00 then belongs to the day before, on which the patient was still
    ventilated (rule 6). The death is the linked one of the outcomes in File 2 (cohort.linked_death).
    extubation_day is also true when the patient died later that day: Analysis 3 looks at the 48 hours
    after the extubation, not at the day (helper/first_extubation.py).
    """
    day_starts = p("night_window.end_hour") if p("night_window.outcome_until_night_end") else 0

    def on_this_day(time: pl.Expr) -> pl.Expr:
        return ((time - pl.duration(hours=day_starts)).dt.date() == pl.col("icu_day_date")).fill_null(False)

    died, extubated = on_this_day(linked_death(p, "intubation_time")), on_this_day(pl.col("extubation_time"))
    return (
        days.select(ID, DAY, "icu_day_date")
        .join(cohort.select(ID, "intubation_time", "extubation_time", "death_dttm", "discharge_dttm", "discharge_category"), on=ID)
        .select(DAY, pl.when(died).then(3).when(extubated).then(2).otherwise(0).alias("outcome"),
                extubated.alias("extubation_day"), died.alias("died_today"))
    )
