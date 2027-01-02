"""Cohort rules (crosswalk P1-P9, P30, P42, P43 and the File 2 columns built from them).

Polars only. Every function takes data frames plus the parameters and returns data
frames, so each rule can be tested without site data. Times are zone-aware.

Why, in clinical terms (each number has its reason and source beside it in config/abtrise_params.yaml):
  - The study follows the first ventilation in the ICU, from intubation to its end. A tracheostomy ends it and
    is not an extubation: the patient is still ventilated (Yehya 2019, PMID 31034248).
  - A death has two sources, the discharge category and the death record, which can disagree. EHR records
    miss deaths after discharge (Curtis 2018, PMID 29756355), so the two are combined (linked_death, D-49).
  - A discharge to hospice counts with the deaths in the mortality outcomes (Kozar 2014, PMID 24553529;
    Prescott 2025, PMID 40202753).
"""
import polars as pl

from helper import consort
from helper.localtime import instant, local_date
from helper.params import Params

ID = "hospitalization_id"


def hours(expr: pl.Expr) -> pl.Expr:
    """Duration in hours, unrounded (C2; total_hours() would drop the fraction)."""
    return expr.dt.total_microseconds() / 3_600_000_000


# -- ICU stays (P2) -----------------------------------------------------------
def icu_blocks(adt: pl.DataFrame, p: Params) -> pl.DataFrame:
    """Merge consecutive ICU / procedural rows; keep blocks that contain an ICU row."""
    in_block = pl.col("location_category").is_in(p("cohort.icu_block_locations")).fill_null(False)
    return (
        adt.sort(ID, "in_dttm", "out_dttm", nulls_last=True)
        .with_columns(in_block.alias("_in_block"))
        .with_columns(pl.col("_in_block").rle_id().over(ID).alias("_block"))
        .filter("_in_block")
        .group_by(ID, "_block")
        .agg(
            pl.col("in_dttm").min().alias("icu_in_dttm"),
            pl.col("out_dttm").max().alias("icu_out_dttm"),
            (pl.col("location_category") == p("cohort.icu_location")).any().alias("_has_icu"),
        )
        .filter("_has_icu")
        .drop("_block", "_has_icu")
        .sort(ID, "icu_in_dttm")
    )


# -- cohort membership (P1, P3) -----------------------------------------------
def select_cohort(hosp, adt, resp, p: Params, site: str):
    """Apply the inclusion rules in order.

    Returns (cohort hospitalizations with the index ICU stay, CONSORT nodes).
    """
    def count(df, label="Hospitalizations"):
        return [consort.line("hospitalizations", label, df.height),
                consort.line("patients", "Patients", df["patient_id"].n_unique())]

    def drop(df, rules):
        """Apply rules in turn; a hospitalization counts at its first failed rule."""
        reasons, start = [], df.height
        for key, label, keep in rules:
            if isinstance(keep, pl.Expr):
                kept = df.filter(keep)
            else:
                kept = df.join(keep.select(ID).unique(), on=ID, how="semi")
            reasons.append(consort.line(key, label, df.height - kept.height))
            df = kept
        return df, start - df.height, reasons

    min_age = p("cohort.min_age_years")
    first, last = p("cohort.study_start_year"), p("cohort.study_end_year")
    icu_h, trach_h = p("cohort.min_icu_stay_hours"), p("cohort.trach_exclusion_hours")
    exempt = site.lower() in p("cohort.date_filter_exempt_sites")
    in_period = pl.lit(True) if exempt else (
        pl.col("admission_dttm").dt.year().is_between(first, last)
        & (pl.col("discharge_dttm").dt.year() <= last))
    nodes = [consort.box("all", *count(hosp))]

    df, n, why = drop(hosp, [
        ("age", f"Younger than {min_age} y", pl.col("age_at_admission") >= min_age),
        ("period", f"Outside {first}–{last}", in_period),
    ])
    nodes += [consort.exclusion("not_in_study_population", n, why),
              consort.box("study_population", *count(df, "Adult hospitalizations in the study period"))]

    blocks = icu_blocks(adt, p).with_columns(
        pl.col("icu_in_dttm").rank("ordinal").over(ID).cast(pl.UInt32).alias("icu_rank"))
    ended = blocks.filter(pl.col("icu_out_dttm").is_not_null())
    long_stays = ended.filter(hours(pl.col("icu_out_dttm") - pl.col("icu_in_dttm")) >= icu_h)
    df, n, why = drop(df, [
        ("no_icu", "No ICU stay", blocks),
        ("no_icu_end", "No ICU stay with an end time", ended),
        *([("short_icu", f"No ICU stay of at least {icu_h} h", long_stays)] if icu_h else []),
    ])
    nodes += [consort.exclusion("no_qualifying_icu", n, why),
              consort.box("qualifying_icu", *count(df, "Hospitalizations with an ICU stay" + (f" ≥{icu_h} h" if icu_h else "")))]

    early = (
        resp.join(df.select(ID, "admission_dttm"), on=ID)
        .filter(pl.col("recorded_dttm").is_between(
            pl.col("admission_dttm"), pl.col("admission_dttm") + pl.duration(hours=trach_h)))
    )
    trach = early.filter(pl.col("tracheostomy").cast(pl.Boolean))
    collar = early.filter(pl.col("device_category") == p("imv.trach_collar_device"))
    # Every ICU stay with IMV charted. The index stay is the one that holds the first
    # ICU ventilation; a later stay would only hold a second one.
    all_imv_stays = (
        resp.filter(pl.col("device_category") == p("imv.imv_device")).select(ID, "recorded_dttm")
        .join(ended, on=ID)
        .filter(pl.col("recorded_dttm").is_between(pl.col("icu_in_dttm"), pl.col("icu_out_dttm")))
        .unique([ID, "icu_rank"])
        .sort(ID, "icu_in_dttm")
    )
    imv_stays = all_imv_stays.join(long_stays.select(ID, "icu_rank"), on=[ID, "icu_rank"], how="semi", maintain_order="left")
    first_stays = all_imv_stays.unique(ID, keep="first", maintain_order=True)
    index_stays = imv_stays
    if p("cohort.index_icu_has_first_imv"):
        index_stays = imv_stays.join(first_stays.select(ID, "icu_rank"), on=[ID, "icu_rank"], how="semi", maintain_order="left")
    df, n, why = drop(df, [
        ("tracheostomy", f"Tracheostomy in the first {trach_h} h of admission", df.join(trach, on=ID, how="anti")),
        ("trach_collar", f"Trach collar in the first {trach_h} h of admission", df.join(collar, on=ID, how="anti")),
        ("no_imv", "No invasive ventilation in an ICU stay" + (f" ≥{icu_h} h" if icu_h else ""), imv_stays),
        *([("earlier_imv", f"First ICU ventilation was in an earlier ICU stay <{icu_h} h", index_stays)] if icu_h else []),
    ])
    index_icu = index_stays.unique(ID, keep="first", maintain_order=True).select(
        ID, "icu_rank", pl.col("icu_in_dttm").alias("first_icu_start"), pl.col("icu_out_dttm").alias("first_icu_end"))
    df = df.join(index_icu, on=ID, how="left").sort(ID)
    nodes += [consort.exclusion("trach_or_no_imv", n, why),
              consort.box("icu_ventilated", *count(df, "Hospitalizations ventilated in the ICU"))]
    return df, nodes


# -- ventilation episodes (P5, P6, P8, P30) -----------------------------------
def known_devices(resp: pl.DataFrame, p: Params) -> pl.DataFrame:
    """Blank the devices that do not say what the patient breathes on, so the device before goes on (V2).

    These are imv.skipped_devices, and a trach collar while no tracheostomy was charted up to then: some
    sites chart T-piece trials this way. A site that never charts the tracheostomy flag keeps its trach collars.
    """
    device, time = pl.col("device_category"), pl.col("recorded_dttm")
    flagged = pl.col("tracheostomy").cast(pl.Boolean).fill_null(False)
    skip = device.is_in(p("imv.skipped_devices"))
    if p("imv.trach_collar_needs_flag") and resp.select(flagged.any()).item():
        first_flag = pl.when(flagged).then(time).min().over(ID)
        skip = skip | ((device == p("imv.trach_collar_device")) & ~(first_flag <= time).fill_null(False))
    return resp.with_columns(
        pl.when(~skip.fill_null(False)).then(name).alias(name) for name in ("device_category", "device_name"))


def _device_rows(resp: pl.DataFrame, p: Params) -> pl.DataFrame:
    """Rows that carry a device (or trach) with the forward checks of P30."""
    open_min, close_min = p("imv.intubation_stable_min"), p("imv.extubation_stable_min")
    device, time = pl.col("device_category"), pl.col("recorded_dttm")
    trach = (
        (device == p("imv.trach_collar_device")).fill_null(False)
        | pl.col("tracheostomy").cast(pl.Boolean).fill_null(False)
    )
    return (
        resp.filter(time.is_not_null())
        .sort(ID, "recorded_dttm", maintain_order=True)
        .with_columns(
            (device == p("imv.imv_device")).fill_null(False).alias("_imv"),
            (device != p("imv.imv_device")).fill_null(False).alias("_off"),
            (trach if p("imv.trach_is_transition") else pl.lit(False)).alias("_trach"),
        )
        .filter(device.is_not_null() | pl.col("_trach"))
        .with_columns(
            pl.when("_off").then(time).shift(-1).backward_fill().over(ID).alias("_next_off"),
            pl.when("_imv").then(time).shift(-1).backward_fill().over(ID).alias("_next_imv"),
            pl.when("_off").then(device).shift(1).forward_fill().over(ID).alias("_device_before"),
            pl.when("_trach").then(time).min().over(ID).alias("trach_time"),
            (pl.col("_trach").cum_sum().over(ID) > 0).alias("_after_trach"),
        )
        .with_columns(
            (pl.col("_imv") & (pl.col("_next_off") > time + pl.duration(minutes=open_min)).fill_null(True)).alias("_opens"),
            (pl.col("_off") & (pl.col("_next_imv") > time + pl.duration(minutes=close_min)).fill_null(True)).alias("_closes"),
        )
    )


def imv_episodes(resp: pl.DataFrame, p: Params) -> pl.DataFrame:
    """One row per confirmed ventilation episode.

    An episode opens at the first IMV row with no other device in the next
    intubation_stable_min, and closes at the first non-IMV row with no IMV in the
    next extubation_stable_min. Tracheostomy or trach collar ends the tracking.
    """
    events = (
        _device_rows(resp, p)
        .filter(~pl.col("_after_trach") & (pl.col("_opens") | pl.col("_closes")))
        # A run of the same event counts once; a close before any open is ignored.
        .filter(pl.col("_opens") != pl.col("_opens").shift(1).over(ID).fill_null(False))
        .with_columns(
            pl.col("recorded_dttm").shift(-1).over(ID).alias("episode_end"),
            pl.col("device_category").shift(-1).over(ID).alias("device_after"),
        )
        .filter("_opens")
    )
    ended = pl.col("episode_end").is_not_null()
    return events.select(
        ID,
        pl.int_range(1, pl.len() + 1).over(ID).cast(pl.Int64).alias("imv_episode_num"),
        pl.col("recorded_dttm").alias("episode_start"),
        "episode_end",
        pl.when(ended).then(pl.lit("extubation"))
        .when(pl.col("trach_time").is_not_null()).then(pl.lit("trach transition"))
        .otherwise(pl.lit("still on IMV at last record")).alias("end_reason"),
        pl.col("_device_before").alias("device_before"),
        "device_after",
        pl.when(~ended).then("trach_time").alias("trach_transition_time"),
    )


def all_episodes(resp: pl.DataFrame, p: Params) -> pl.DataFrame:
    """Every ventilation episode of the stay, also those after a tracheostomy (2.7b, 2.7c, 2.12)."""
    return imv_episodes(resp, p.replace(imv__trach_is_transition=False))


def count_episodes(resp: pl.DataFrame, p: Params, name: str) -> pl.DataFrame:
    """Episodes per hospitalization (2.7b, 2.7c). Going back on the ventilator after a tracheostomy counts."""
    return all_episodes(resp, p).group_by(ID).agg(pl.len().cast(pl.Int64).alias(name))


def index_episodes(episodes: pl.DataFrame, cohort: pl.DataFrame, p: Params) -> pl.DataFrame:
    """The ventilation episode the analysis follows, at most one per hospitalization.

    First episode in progress at any time during the index ICU stay. A patient who
    arrives in the ICU already ventilated keeps the true start of that episode.
    """
    if not p("imv.first_episode_in_index_icu"):
        return episodes.filter(pl.col("imv_episode_num") == 1)
    stop = pl.coalesce("episode_end", "trach_transition_time")
    return (
        episodes.join(cohort.select(ID, "first_icu_start", "first_icu_end"), on=ID)
        .filter((pl.col("episode_start") <= pl.col("first_icu_end"))
                & (stop > pl.col("first_icu_start")).fill_null(True))
        .sort(ID, "episode_start")
        .unique(ID, keep="first", maintain_order=True)
        .drop("first_icu_start", "first_icu_end")
    )


def follow_ventilation(candidates, index_episode, resp, adt, p: Params):
    """Follow the first ICU ventilation from intubation to its outcome; keep it when enough of it is in the ICU.

    Outcome: extubated (device change), tracheostomy, died on the ventilator, or left the
    hospital on the ventilator. When the last ventilator record is more than imv.outcome_max_gap_hours
    before death or discharge, the outcome is "end not charted" and the time is that record.
    The death is the linked one (D-49), as in File 2 and in the outcome of the day. Nothing charted after it
    counts, so the last ventilator day holds the death.

    Kept when the patient was in one ICU stay for cohort.min_icu_hours_ventilated without a break between
    intubation and outcome. That stay becomes the index ICU stay. An extubation must be in an ICU
    (cohort.extubation_in_icu). The intubation and every other outcome can be anywhere.
    Returns (cohort, CONSORT nodes).
    """
    need = p("cohort.min_icu_hours_ventilated")
    imv = resp.filter(pl.col("device_category") == p("imv.imv_device")).group_by(ID).agg(pl.col("recorded_dttm").max().alias("_last_imv"))
    death = pl.when(in_hospital_death(p, "episode_start")).then(linked_death(p, "episode_start"))
    start, stop = pl.col("episode_start"), pl.col("imv_outcome_time")
    ep = (
        candidates.drop("icu_rank", "first_icu_start", "first_icu_end")
        .join(index_episode.select(ID, "episode_start", "episode_end", "trach_transition_time"), on=ID)
        .join(imv, on=ID, how="left")
        .with_columns(death.alias("_death"), pl.coalesce("episode_end", "trach_transition_time").alias("_off"))
        .with_columns(pl.coalesce("_death", pl.max_horizontal("_last_imv", "discharge_dttm")).alias("_left"))
        .with_columns((hours(pl.col("_left") - pl.col("_last_imv")) > p("imv.outcome_max_gap_hours")).alias("_lost"),
                      (pl.col("_death") <= pl.col("_off")).fill_null(False).alias("_dead_before_off"))
        .with_columns(
            pl.when("_dead_before_off").then(pl.lit("died on ventilator"))
            .when(pl.col("episode_end").is_not_null()).then(pl.lit("extubated"))
            .when(pl.col("trach_transition_time").is_not_null()).then(pl.lit("tracheostomy"))
            .when("_lost").then(pl.lit("end not charted"))
            .when(pl.col("_death").is_not_null()).then(pl.lit("died on ventilator"))
            .otherwise(pl.lit("discharged on ventilator")).alias("imv_outcome"),
            pl.when("_dead_before_off").then("_death")
            .otherwise(pl.coalesce("_off", pl.when("_lost").then("_last_imv").otherwise("_left"))).alias("imv_outcome_time"))
    )
    stays = (
        icu_blocks(adt, p).filter(pl.col("icu_out_dttm").is_not_null())
        .with_columns(pl.col("icu_in_dttm").rank("ordinal").over(ID).cast(pl.UInt32).alias("icu_rank"))
        .join(ep.select(ID, "episode_start", "imv_outcome_time"), on=ID)
        .with_columns(hours(pl.min_horizontal(stop, "icu_out_dttm") - pl.max_horizontal(start, "icu_in_dttm")).alias("_h"))
        .filter(pl.col("_h") >= 0).sort(ID, "icu_in_dttm")
    )
    total = stays.group_by(ID).agg(
        pl.col("_h").sum().alias("_icu_total"),
        (stop.is_between(pl.col("icu_in_dttm"), pl.col("icu_out_dttm"))).any().cast(pl.Int8).alias("imv_outcome_in_icu"))
    index = stays.filter(pl.col("_h") >= need).unique(ID, keep="first", maintain_order=True).select(
        ID, "icu_rank", pl.col("icu_in_dttm").alias("first_icu_start"), pl.col("icu_out_dttm").alias("first_icu_end"),
        pl.col("_h").alias("icu_hours_ventilated"))
    place = (
        adt.join(ep.select(ID, "episode_start"), on=ID)
        .filter((pl.col("in_dttm") <= start) & (pl.col("out_dttm") > start).fill_null(True))
        .sort(ID, "in_dttm").unique(ID, keep="last", maintain_order=True)
        .select(ID, pl.col("location_category").alias("intubation_location"))
    )
    enough = (
        ep.join(index, on=ID).join(total, on=ID).join(place, on=ID, how="left")
        .with_columns(hours(stop - start).alias("imv_to_outcome_hours"))
        .with_columns((pl.col("imv_to_outcome_hours") - pl.col("_icu_total")).clip(0).alias("imv_hours_outside_icu"))
        .drop("episode_start", "episode_end", "trach_transition_time", "_last_imv", "_death", "_off", "_dead_before_off",
              "_left", "_lost", "_icu_total").sort(ID)
    )
    outside = (pl.col("imv_outcome") == "extubated") & (pl.col("imv_outcome_in_icu") == 0)
    kept = enough.filter(~outside) if p("cohort.extubation_in_icu") else enough
    why = [consort.line("no_episode", f"No ventilation that lasted {p('imv.intubation_stable_min')} min before another device or tracheostomy",
                        candidates.height - ep.height),
           consort.line("short_icu_imv", f"Fewer than {need} continuous ICU hours between intubation and outcome", ep.height - enough.height),
           *([consort.line("extubated_outside_icu", "Extubated outside the ICU", enough.height - kept.height)]
             if p("cohort.extubation_in_icu") else [])]
    return kept, [
        consort.exclusion("not_followed", candidates.height - kept.height, why),
        consort.box("cohort", consort.line("hospitalizations", "Hospitalizations in the cohort", kept.height),
                    consort.line("patients", "Patients", kept["patient_id"].n_unique()))]


def first_episode(index_episode, resp, cohort, p: Params) -> pl.DataFrame:
    """Intubation and extubation columns, one row per cohort hospitalization.

    A tube charted out after the death is no extubation (follow_ventilation).
    """
    died = pl.col("imv_outcome") == "died on ventilator"
    ep = cohort.select(ID, "admission_dttm", "first_icu_start", "imv_outcome").join(index_episode, on=ID, how="left")
    ep = ep.with_columns(pl.when(~died).then(name).alias(name) for name in ("episode_end", "device_after", "trach_transition_time"))

    # Low flow charted on an IMV row: used only to grade the extubation time (2.22).
    co_charted = ((pl.col("device_category") == p("imv.imv_device")) & (pl.col("lpm_set") > 0)).fill_null(False)
    guard = pl.duration(minutes=p("extubation_qc.cocharting_guard_min"))
    co = (
        resp.sort(ID, "recorded_dttm", maintain_order=True)
        .with_columns(co_charted.alias("_co"))
        .filter(pl.col("_co") & ~pl.col("_co").shift(1).over(ID).fill_null(False))
        .join(ep.select(ID, "episode_start", "episode_end"), on=ID)
        .filter((pl.col("recorded_dttm") >= pl.col("episode_start") + guard)
                & (pl.col("recorded_dttm") <= pl.col("episode_end")))
        .group_by(ID).agg(pl.col("recorded_dttm").min().alias("cocharting_time"))
    )
    start, end = pl.col("episode_start"), pl.col("episode_end")
    gap = hours(end - pl.col("cocharting_time"))
    return ep.join(co, on=ID, how="left").select(
        ID,
        pl.col("imv_episode_num").alias("index_episode_num"),
        start.alias("intubation_time"),
        (start < pl.col("first_icu_start")).cast(pl.Int8).alias("intubated_before_icu"),
        pl.col("device_before").alias("device_before_intubation"),
        pl.when(start.is_not_null()).then(pl.col("device_before").is_null().cast(pl.Int8)).alias("intubation_left_censored"),
        hours(start - pl.col("admission_dttm")).alias("hours_admission_to_intubation"),
        end.alias("extubation_time"),
        pl.col("device_after").alias("device_after_extubation"),
        pl.when(end.is_not_null()).then(pl.lit("close of IMV episode")).alias("extubation_method"),
        pl.when(end.is_not_null())
        .then(pl.col("device_after").replace_strict(p("extubation_qc.target_classes"), default="other", return_dtype=pl.Utf8))
        .when(pl.col("trach_transition_time").is_not_null()).then(pl.lit("trach collar"))
        .otherwise(pl.lit("none")).alias("extubation_target"),
        pl.when(end.is_null()).then(pl.lit("D"))
        .when(gap.is_null()).then(pl.lit("no co-charting"))
        .when(gap <= p("extubation_qc.tier_agreement_hours")).then(pl.lit("A"))
        .otherwise(pl.lit("B")).alias("extubation_confidence_tier"),
        "cocharting_time",
        "trach_transition_time",
        pl.when(end.is_not_null()).then(None)
        .when(start.is_null()).then(pl.lit("no confirmed IMV episode"))
        .otherwise("end_reason").alias("no_extubation_reason"),
        hours(end - start).alias("imv_duration_hours"),
        (hours(end - start) / 24).alias("time_to_extubation"),
        end.is_not_null().cast(pl.Int8).alias("extubation_flag"),
    )


# -- ICU days and the night window (P24, P25, P33) ------------------------------
DAY_STATUS = {
    "not_ventilated": "Not on invasive ventilation during the night",
    "intubated_in_night": "Intubated during the night, too few ventilated hours",
    "extubated_in_night": "Extubated, died or discharged before the end of the night",
    "after_trach": "First ventilation ended by tracheostomy or trach collar (that night or earlier)",
    "other_episode": "Ventilated, but not in the first ICU ventilation (reintubated)",
}


def icu_days(cohort: pl.DataFrame, resp: pl.DataFrame, p: Params) -> pl.DataFrame:
    """One row per calendar day of the index ICU stay and of the followed ventilation, with its night.

    The night runs from start_hour on the evening before to end_hour on the day. A day is a
    vent day when the followed ventilation covers at least min_imv_hours of that night, in
    the ICU or not, and is still on at end_hour (night_window.outcome_until_night_end). icu_day 1 is the day of ICU arrival; earlier days are 0, -1, ... One
    ventilation has one start and one end, so vent days are consecutive; a gap raises an error.
    """
    zone = cohort.schema["first_icu_start"].time_zone

    def clock(day, hour):
        return instant(day.cast(pl.Datetime("us")) + pl.duration(hours=hour), zone)

    day = pl.col("icu_day_date")
    days = (
        cohort.select(ID, "patient_id", "first_icu_start", "first_icu_end", "intubation_time", "extubation_time", "trach_transition_time",
                      pl.col("imv_outcome_time").alias("_stop"),
                      pl.date_ranges(local_date(pl.min_horizontal("first_icu_start", "intubation_time")),
                                     local_date(pl.max_horizontal("first_icu_end", "imv_outcome_time"))).alias("icu_day_date"))
        .explode("icu_day_date")
        .with_columns(
            ((day - local_date(pl.col("first_icu_start"))).dt.total_days() + 1).cast(pl.Int32).alias("icu_day"),
            clock(day - pl.duration(days=1), p("night_window.start_hour")).alias("night_start"),
            clock(day, p("night_window.end_hour")).alias("night_end"),
        )
        .with_columns(pl.concat_str(ID, pl.lit("_day_"), pl.col("icu_day").cast(pl.Utf8)).alias("hosp_id_icu_day"))
    )
    imv = resp.filter(pl.col("device_category") == p("imv.imv_device")).select(ID, "recorded_dttm")
    time = pl.col("recorded_dttm")
    in_episode = (time >= pl.col("intubation_time")) & (time <= pl.col("_stop"))
    nights = night_rows(imv, days).join(days.select("hosp_id_icu_day", "intubation_time", "_stop"), on="hosp_id_icu_day")
    charted = nights.group_by("hosp_id_icu_day").agg(
        (pl.len() > 0).alias("imv_in_night"),
        in_episode.fill_null(False).any().alias("index_imv_in_night"))
    short = hours(pl.min_horizontal("_stop", "night_end") - pl.max_horizontal("intubation_time", "night_start")) < p("night_window.min_imv_hours")
    if p("night_window.outcome_until_night_end"):
        short = short | (pl.col("_stop") < pl.col("night_end"))
    days = (
        days.join(charted, on="hosp_id_icu_day", how="left")
        .with_columns(pl.col("imv_in_night", "index_imv_in_night").fill_null(False))
        .with_columns(
            pl.when(~pl.col("imv_in_night")).then(pl.lit("not_ventilated"))
            .when(~pl.col("index_imv_in_night") & (pl.col("trach_transition_time") <= pl.col("night_end"))).then(pl.lit("after_trach"))
            .when(~pl.col("index_imv_in_night")).then(pl.lit("other_episode"))
            .when(short & (pl.col("trach_transition_time") < pl.col("night_end"))).then(pl.lit("after_trach"))
            .when(short & (pl.col("_stop") < pl.col("night_end"))).then(pl.lit("extubated_in_night"))
            .when(short).then(pl.lit("intubated_in_night"))
            .otherwise(pl.lit("vent_day")).alias("day_status"))
        .with_columns((pl.col("day_status") == "vent_day").alias("is_vent_day"))
        .with_columns(pl.when("is_vent_day").then(pl.col("is_vent_day").cum_sum().over(ID, order_by="icu_day"))
                      .cast(pl.Int64).alias("vent_day"))
        .drop("_stop", "intubation_time", "extubation_time", "trach_transition_time", "index_imv_in_night")
        .sort(ID, "icu_day")
    )
    check_consecutive(days)
    return days


def check_consecutive(days: pl.DataFrame) -> None:
    """Vent days of a hospitalization must follow each other without a gap."""
    gaps = days.filter("is_vent_day").group_by(ID).agg(
        (pl.col("icu_day").max() - pl.col("icu_day").min() + 1 - pl.len()).alias("missing")).filter(pl.col("missing") != 0)
    if gaps.height:
        raise ValueError(f"{gaps.height} hospitalizations have a gap between ventilator days")


def night_rows(rows: pl.DataFrame, days: pl.DataFrame) -> pl.DataFrame:
    """Rows charted in a night window, labelled with the day that night belongs to.

    22:30 on Monday belongs to Tuesday.
    """
    nights = days.select(ID, "hosp_id_icu_day", "icu_day_date", "night_start", "night_end")
    time = pl.col("recorded_dttm")
    rows = rows.drop("hosp_id_icu_day", "icu_day_date", strict=False)
    same_day = rows.with_columns(local_date(time).alias("icu_day_date"))
    next_day = same_day.with_columns(pl.col("icu_day_date").dt.offset_by("1d"))
    return (
        pl.concat([same_day, next_day]).join(nights, on=[ID, "icu_day_date"])
        .filter(time.is_between(pl.col("night_start"), pl.col("night_end")))
        .drop("night_start", "night_end")
    )


def vent_day_nodes(days: pl.DataFrame) -> list[dict]:
    """CONSORT steps from ICU days to vent days; shared by the daily diagrams."""
    vent = days.filter("is_vent_day")
    why = [consort.line(key, label, days.filter(pl.col("day_status") == key).height) for key, label in DAY_STATUS.items()]
    return [
        day_box("icu_days", "Calendar days in the ICU stay or on the first ventilation", days),
        consort.exclusion("not_vent_day", days.height - vent.height, why),
        day_box("vent_days", "Ventilator days (first ICU ventilation episode)", vent),
    ]


def day_box(key: str, label: str, days: pl.DataFrame) -> dict:
    return consort.box(
        key, consort.line("days", label, days.height),
        consort.line("hospitalizations", "Hospitalizations", days[ID].n_unique()),
        consort.line("patients", "Patients", days["patient_id"].n_unique()))


# -- death (P43, 2.9, 2.10, 2.14) ---------------------------------------------
def local_death_time(patient: pl.DataFrame, timezone: str) -> pl.DataFrame:
    """Sites that store death as a date have no zone to convert: take local midnight."""
    if isinstance(patient.schema["death_dttm"], pl.Datetime) and patient.schema["death_dttm"].time_zone:
        return patient
    return patient.with_columns(instant(pl.col("death_dttm").cast(pl.Datetime("us")), timezone))


CLOSED = {
    "home", "skilled nursing facility (snf)", "expired", "acute inpatient rehab facility",
    "hospice", "long term care hospital (ltach)", "acute care hospital", "group home",
    "chemical dependency", "against medical advice (ama)", "assisted living", "other",
    "psychiatric hospital", "shelter", "jail",
}


def is_closed() -> pl.Expr:
    """True when discharge_category records a closed CLIF 2.1 stay."""
    return pl.col("discharge_category").cast(pl.String).str.to_lowercase().is_in(CLOSED).fill_null(False)


def discharged_to(category: str) -> pl.Expr:
    """The discharge category is this one, in any case. A category that is not charted is not."""
    return (pl.col("discharge_category").cast(pl.Utf8).str.to_lowercase() == category).fill_null(False)


def in_hospital_death(p: Params, intubation: str) -> pl.Expr:
    """Discharged as expired, or a death recorded within in_hospital_window_hours of discharge.

    After a live discharge, a death recorded longer before it, or before the intubation, cannot be
    right and is ignored, as in the outcomes (D-49).
    """
    expired = discharged_to(p("death.expired_category"))
    window = pl.duration(hours=p("death.in_hospital_window_hours"))
    death, left = pl.col("death_dttm"), pl.col("discharge_dttm")
    near_discharge = death.is_between(left - window, left + window) & (death >= pl.col(intubation))
    return expired | near_discharge.fill_null(False)


def death_before_discharge(p: Params, intubation: str) -> pl.Expr:
    """A death recorded before the intubation, or earlier than the in-hospital window before the discharge."""
    window = pl.duration(hours=p("death.in_hospital_window_hours"))
    return (pl.col("death_dttm") < pl.col("discharge_dttm") - window) | (pl.col("death_dttm") < pl.col(intubation))


def linked_death(p: Params, intubation: str) -> pl.Expr:
    """The time of death from two sources that can disagree: the discharge category and the death record (D-49).

    Death records are incomplete and discordant between sources, so the two are combined:
      - An expired discharge is the death. The patient died in hospital, at the discharge time.
      - After a live discharge the recorded death counts, unless it lies before that discharge by more
        than the in-hospital window, or before the intubation. Such a record cannot be right.
    """
    expired = discharged_to(p("death.expired_category"))
    return pl.when(expired).then("discharge_dttm").when(~death_before_discharge(p, intubation)).then("death_dttm")


def death_columns(cohort: pl.DataFrame, p: Params) -> pl.DataFrame:
    """Needs death_dttm, discharge_dttm, discharge_category and intubation_time.

    died_or_hospice: died in hospital or discharged to hospice, at any time of the stay (rule 10).
    Unclosed or missing discharge dispositions leave in-hospital vital status unknown (null), matching 28-day outcomes.
    """
    closed = is_closed()
    expired, hospice = discharged_to(p("death.expired_category")), discharged_to(p("death.hospice_category"))
    died = pl.col("death_dttm")
    in_hosp = in_hospital_death(p, "intubation_time")
    return cohort.with_columns(
        pl.when(closed).then((in_hosp | hospice).cast(pl.Int8)).alias("died_or_hospice"),
        (expired | died.is_not_null()).cast(pl.Int8).alias("death_flag"),
        pl.when(closed).then(in_hosp.cast(pl.Int8)).alias("death_in_hosp"),
        (hours(died - pl.col("intubation_time")) / 24).alias("days_to_death"),
    )


# -- body size and locations --------------------------------------------------
def body_size(vitals: pl.DataFrame, p: Params) -> pl.DataFrame:
    """Latest weight and height per hospitalization, and BMI."""
    def latest(category, name):
        return (
            vitals.filter((pl.col("vital_category") == category) & pl.col("vital_value").is_not_null())
            .sort("recorded_dttm", "vital_value")
            .group_by(ID).agg(pl.col("vital_value").last().alias(name))
        )

    return (
        latest(p("vitals.weight_category"), "weight_kg")
        .join(latest(p("vitals.height_category"), "height_cm"), on=ID, how="full", coalesce=True)
        .with_columns((pl.col("weight_kg") / (pl.col("height_cm") / 100) ** 2).alias("bmi"))
    )


def icu_details(adt: pl.DataFrame, cohort: pl.DataFrame, p: Params) -> pl.DataFrame:
    """Hospital and unit of the index ICU stay, and the first location after it."""
    rows = (
        adt.join(cohort.select(ID, "first_icu_start", "first_icu_end"), on=ID)
        .sort(ID, "in_dttm", "out_dttm", nulls_last=True)
    )
    unit = (
        rows.filter((pl.col("location_category") == p("cohort.icu_location"))
                    & pl.col("in_dttm").is_between(pl.col("first_icu_start"), pl.col("first_icu_end")))
        .unique(ID, keep="first", maintain_order=True)
        .select(ID, "hospital_id", "hospital_type", "location_type")
    )
    after = (
        rows.filter(pl.col("in_dttm") >= pl.col("first_icu_end"))
        .unique(ID, keep="first", maintain_order=True)
        .select(ID, pl.col("location_category").alias("post_icu_location"))
    )
    return unit.join(after, on=ID, how="full", coalesce=True)


# -- CONSORT outcome panels ---------------------------------------------------
def outcome_panels(cohort: pl.DataFrame) -> list[dict]:
    outcome, place = pl.col("imv_outcome"), pl.col("intubation_location")

    def tally(key, label, condition):
        return consort.line(key, label, cohort.filter(condition).height, cohort.height)

    return [
        consort.panel(
            "first_imv_episode", "Outcome of the first ICU ventilation",
            tally("extubated", "Extubated (device change)", outcome == "extubated"),
            tally("trach", "Tracheostomy or trach collar", outcome == "tracheostomy"),
            tally("died_on_imv", "Died on the ventilator", outcome == "died on ventilator"),
            tally("discharged_on_imv", "Discharged on the ventilator", outcome == "discharged on ventilator"),
            tally("not_charted", "End not charted", outcome == "end not charted")),
        consort.panel(
            "intubation_place", "Where first ventilated",
            tally("icu", "ICU", place == "icu"), tally("ed", "Emergency department", place == "ed"),
            tally("procedural", "Procedural area", place == "procedural"),
            tally("elsewhere", "Ward or elsewhere", ~place.is_in(["icu", "ed", "procedural"])),
            tally("unknown", "No location charted", place.is_null()),
            tally("outside_1h", "Ventilated more than 1 h outside the ICU", pl.col("imv_hours_outside_icu") > 1)),
        consort.panel(
            "hospital_outcome", "Hospital outcome",
            tally("died", "Died in hospital", pl.col("death_in_hosp") == 1),
            tally("hospice", "Discharged to hospice", (pl.col("death_in_hosp") == 0) & (pl.col("died_or_hospice") == 1)),
            tally("alive", "Discharged alive, not to hospice", pl.col("died_or_hospice") == 0)),
    ]
