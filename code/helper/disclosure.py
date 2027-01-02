"""The folder that leaves the site: output/final_no_phi/, built from the full results in output/intermediate_phi/results/ (D-93).

CLIF asks for at least 10 patients behind every shared number (CLIF-Project-Template, README and output/README.md).
The rules here, in the order in which they are applied to a table:

1. A count of 1 to 10 is hidden. An exact 0 is shown.
2. A count is hidden too when what is left of its total is 1 to 10.
3. When one hidden count could be worked out from a total, the next smallest count is hidden as well. This is repeated
   until no total has exactly one hidden part. It protects against a subtraction within one table. It does not protect
   against a comparison of several tables. The PI accepts that, and the coordinating center censors before it publishes (D-98).
4. Percents, means and medians of a hidden count are hidden with it.
5. Tables of ranges (ventilator-free days, ICU stay, Table 1) hide nothing: neighbouring ranges are merged until each has
   11 patients, so their totals stay complete.

An empty cell is hidden, and NA was never known. Only the files in SHARED leave the site: a new file stays until someone
adds it with its rule. Pictures and the text versions of Table 1 stay, because their numbers cannot be hidden.

Rules 1 and 4 follow suppress_small_cells() and suppress_small_rows() of CLIF-ICU-Strain (utils/common.py, Apache 2.0).
The idea of rules 2 and 3 is that of CLIF_OHCA_Temp_Variation (utils/disclosure.py). What a hidden count does to
a pooled number is shown by the coordinating center, which gives a range for it.
"""
import csv
import hashlib
import json
import re
import shutil
from dataclasses import dataclass
from datetime import datetime
from fnmatch import fnmatch
from pathlib import Path

from helper import consort

LARGEST_HIDDEN = 10
COUNT = re.compile(r"^(n|count|rows|hospitalizations|total_vent_days|eligible_event_count|TP|TN|FP|FN)$|^n[_.]|_count$")
NOT_PATIENTS = {"n_hospitals", "n_hospitals_used", "n_copies", "n_copies_fitted", "n_years", "n_years_used", "n_years_screen_only", "n_agents",
                "n_boot_valid"}
MADE_FROM_A_COUNT = re.compile(r"^(pct|rate|raw_rate|mean|median|sd|smd|q1|q3|q25|q75|p95|p99|share|kappa)($|_)|_(mean|pct|pct_male|rate|ratio)$|^SBT_2min_to")
IDENTIFIER = re.compile(r"(?<!hospital)_id$|_dttm|^mrn$|birth", re.IGNORECASE)
NOT_AN_IDENTIFIER = {"site_id"}


@dataclass(frozen=True)
class Rule:
    """What links the counts of a table. Columns that a table does not have are ignored."""
    parts: tuple = ()               # (part, total): the rest of the total is a count as well
    sums: tuple = ()                # columns of one row that add up, the total last
    over: tuple | None = None       # (keys, columns): the rows with the same keys add up to a total shown elsewhere
    nested: tuple | None = None     # (slice_keys, item_key, gate_col, (inner, outer), columns): outer is a superset of inner
    paired: tuple = ()              # (match_col, inner_re, outer_repl, key_cols, columns): matched inner/outer total rows
    shares: tuple = ()              # (percent, total): the percent gives a count back
    ranges: tuple | None = None     # keys of a table of ranges: from, to, n
    drop: tuple = ()                # columns that stay at the site
    min_patients: str | None = None # dropped patient-count column that still hides the row's counts when 1 to 10


# ---- one table ------------------------------------------------------------------------------------------------------
def number(text: str) -> int | None:
    """A whole number, or None for a text, a decimal number or an empty cell."""
    return int(float(text)) if re.fullmatch(r"\d+(\.0+)?", text or "") else None


def small(n: int | None) -> bool:
    return n is not None and 1 <= n <= LARGEST_HIDDEN


def is_count(name: str) -> bool:
    return bool(COUNT.search(name)) and name not in NOT_PATIENTS


def protect_sums(values: dict, hidden: set, sums: list[list]) -> set:
    """Hide a second cell wherever a sum has exactly one hidden cell, until no sum has. The total comes last in a sum."""
    hidden, changed = set(hidden), True
    while changed:
        changed = False
        for cells in sums:
            unknown = [cell for cell in cells if cell in hidden or values.get(cell) is None]
            shown = [cell for cell in cells if cell not in unknown and values[cell] > 0]
            if len(unknown) == 1 and unknown[0] in hidden and shown:
                *parts, total = cells
                candidates = [cell for cell in shown if cell != total] or shown
                hidden.add(min(candidates, key=values.get))
                changed = True
    return hidden


def nested_pairs(table: list[dict], nested: tuple) -> list[tuple[dict, tuple]]:
    """Group matching (inner, outer) row indices by slice and item for a nested-gate rule."""
    slice_keys, item_key, gate_col, (inner_val, outer_val), columns = nested
    slices: dict = {}
    for i, row in enumerate(table):
        gate = row.get(gate_col)
        if gate not in (inner_val, outer_val):
            continue
        s_key = tuple(row.get(k) for k in slice_keys)
        item = row.get(item_key)
        entry = slices.setdefault(s_key, {}).setdefault(item, [None, None])
        entry[0 if gate == inner_val else 1] = i
    return [(items, columns) for items in slices.values()
            if any(p[0] is not None for p in items.values()) and any(p[1] is not None for p in items.values())]


def _hide_nested_diffs(diffs: dict, items: dict, col: str, hidden: set) -> None:
    """Hide outer cells for `col` when total or per-item nested differences expose a count of 1 to 10."""
    diff_total = sum(diffs.values())
    if small(diff_total):
        for _, i_out in items.values():
            if i_out is not None:
                hidden.add((i_out, col))
    elif diff_total > LARGEST_HIDDEN:
        hidden_diffs = {item for item, d in diffs.items() if small(d)}
        while hidden_diffs and (len(hidden_diffs) == 1 or small(sum(diffs[k] for k in hidden_diffs))):
            candidates = [k for k, d in diffs.items() if k not in hidden_diffs and d > 0]
            if not candidates:
                break
            hidden_diffs.add(min(candidates, key=lambda k: diffs[k]))
        for item in hidden_diffs:
            i_out = items[item][1]
            if i_out is not None:
                hidden.add((i_out, col))


def protect_nested(table: list[dict], values: dict, hidden: set, nested: tuple, parts: tuple = ()) -> set:
    """Hide outer-gate cells when outer minus inner (for counts or part/total remainders) exposes 1 to 10."""
    hidden = set(hidden)
    for items, columns in nested_pairs(table, nested):
        for col in columns:
            diffs = {}
            for item, (i_in, i_out) in items.items():
                v_in = 0 if i_in is None else values.get((i_in, col))
                v_out = 0 if i_out is None else values.get((i_out, col))
                if v_in is None or v_out is None or v_out < v_in:
                    diffs = None
                    break
                diffs[item] = v_out - v_in
            if diffs is not None:
                _hide_nested_diffs(diffs, items, col, hidden)
        for part, total in parts:
            if part not in columns or total not in columns:
                continue
            diffs = {}
            for item, (i_in, i_out) in items.items():
                p_in = 0 if i_in is None else values.get((i_in, part))
                t_in = 0 if i_in is None else values.get((i_in, total))
                p_out = 0 if i_out is None else values.get((i_out, part))
                t_out = 0 if i_out is None else values.get((i_out, total))
                if None in (p_in, t_in, p_out, t_out) or (t_out - p_out) < (t_in - p_in):
                    diffs = None
                    break
                diffs[item] = (t_out - p_out) - (t_in - p_in)
            if diffs is not None:
                _hide_nested_diffs(diffs, items, part, hidden)
    return hidden


def mirror_nested(table: list[dict], values: dict, hidden: set, nested: tuple) -> set:
    """Keep an outer cell with zero difference from restoring a hidden inner cell."""
    hidden = set(hidden)
    for items, columns in nested_pairs(table, nested):
        for col in columns:
            for i_in, i_out in items.values():
                if i_in is not None and i_out is not None and (i_in, col) in hidden:
                    if values.get((i_in, col)) == values.get((i_out, col)):
                        hidden.add((i_out, col))
    return hidden


def paired_rows(table: list[dict], spec: tuple) -> list[tuple[int, int, tuple]]:
    """Find (inner_idx, outer_idx, columns) row pairs matched by regex rewrite on match_col plus key_cols."""
    match_col, inner_re, outer_repl, key_cols, columns = spec
    pat = re.compile(inner_re)
    index = {(row.get(match_col), tuple(row.get(k) for k in key_cols)): i for i, row in enumerate(table)}
    pairs = []
    for i_in, row in enumerate(table):
        text = row.get(match_col) or ""
        if pat.fullmatch(text):
            outer_val = pat.sub(outer_repl, text)
            i_out = index.get((outer_val, tuple(row.get(k) for k in key_cols)))
            if i_out is not None and i_out != i_in:
                pairs.append((i_in, i_out, columns))
    return pairs


def protect_paired(table: list[dict], values: dict, hidden: set, paired: tuple, parts: tuple = ()) -> set:
    """Hide outer totals when outer minus inner (for counts or part/total remainders) exposes 1 to 10."""
    hidden = set(hidden)
    for spec in paired:
        for i_in, i_out, columns in paired_rows(table, spec):
            for col in columns:
                v_in, v_out = values.get((i_in, col)), values.get((i_out, col))
                if v_in is not None and v_out is not None and small(v_out - v_in):
                    hidden.add((i_out, col))
            for part, total in parts:
                if part not in columns or total not in columns:
                    continue
                p_in, t_in = values.get((i_in, part)), values.get((i_in, total))
                p_out, t_out = values.get((i_out, part)), values.get((i_out, total))
                if None not in (p_in, t_in, p_out, t_out) and small((t_out - p_out) - (t_in - p_in)):
                    hidden.add((i_out, part))
    return hidden


def mirror_paired(table: list[dict], values: dict, hidden: set, paired: tuple) -> set:
    """Keep an outer total with zero difference from restoring a hidden inner total."""
    hidden = set(hidden)
    for spec in paired:
        for i_in, i_out, columns in paired_rows(table, spec):
            for col in columns:
                if (i_in, col) in hidden and values.get((i_in, col)) == values.get((i_out, col)):
                    hidden.add((i_out, col))
    return hidden


def protect(table: list[dict], rule: Rule) -> list[dict]:
    """The rows as they may leave the site. Every value is text, as in the file."""
    too_few = {i for i, row in enumerate(table) if rule.min_patients and small(number(row.get(rule.min_patients) or ""))}
    table = [{name: text for name, text in row.items() if name not in rule.drop} for row in table]
    if not table:
        return table
    if rule.ranges is not None:
        return merge_ranges(table, rule.ranges)
    names = list(table[0])
    counts = [name for name in names if is_count(name)]
    values = {(i, name): number(row[name]) for i, row in enumerate(table) for name in counts}
    hidden = {cell for cell, n in values.items() if small(n)} | {(i, name) for i in too_few for name in counts}
    for part, total in rule.parts:
        for i in range(len(table)):
            n, whole = values.get((i, part)), values.get((i, total))
            if n is not None and whole is not None and small(whole - n):
                hidden.add((i, part))
    if rule.nested:
        hidden = protect_nested(table, values, hidden, rule.nested, rule.parts)
    if rule.paired:
        hidden = protect_paired(table, values, hidden, rule.paired, rule.parts)

    sums = [[(i, name) for name in columns] for columns in rule.sums if set(columns) <= set(names) for i in range(len(table))]
    if rule.over:
        keys, columns = rule.over
        groups = {}
        for i, row in enumerate(table):
            groups.setdefault(tuple(row.get(key) for key in keys), []).append(i)
        for name in columns:
            for members in groups.values():
                elsewhere = ("total", name, members[0])              # the total of these rows, in another table
                values[elsewhere] = sum(values.get((i, name)) or 0 for i in members)
                sums.append([(i, name) for i in members] + [elsewhere])
    hidden = {cell for cell in protect_sums(values, hidden, sums) if cell[0] != "total"}
    mirrored = hidden
    if rule.nested:
        mirrored = mirror_nested(table, values, mirrored, rule.nested)
    if rule.paired:
        mirrored = mirror_paired(table, values, mirrored, rule.paired)
    if mirrored != hidden:
        hidden = {cell for cell in protect_sums(values, mirrored, sums) if cell[0] != "total"}

    for i, name in hidden:
        table[i][name] = ""
    for i in {i for i, _ in hidden}:
        for name in names:
            if MADE_FROM_A_COUNT.search(name):
                table[i][name] = ""
    for share, total in rule.shares:
        for i, row in enumerate(table):
            whole = values.get((i, total))
            if whole and re.fullmatch(r"\d+(\.\d+)?", row.get(share) or ""):
                n = round(float(row[share]) * whole / 100)
                if small(n) or small(whole - n):
                    row[share] = ""
    return table


def one_range(members: list[dict]) -> dict:
    """Neighbouring ranges as one. most_from and most_to say where nearly all of its patients are: at most `outside` are not.

    Without this, a large range that takes in its small neighbours would lose its place, such as the patients without a
    drug that almost nobody gets. `outside` is 0, 10 or 20, and never the count itself.
    """
    n, largest = sum(row["n"] for row in members), max(members, key=lambda row: row["n"])
    rest = n - largest["n"]
    if largest["n"] <= LARGEST_HIDDEN:
        largest, rest = {"from": members[0]["from"], "to": members[-1]["to"]}, 0
    outside = 0 if rest == 0 else LARGEST_HIDDEN if rest <= LARGEST_HIDDEN else 2 * LARGEST_HIDDEN
    return dict(members[0], to=members[-1]["to"], n="" if small(n) else str(n), most_from=largest["from"], most_to=largest["to"], outside=str(outside))


def merge_ranges(table: list[dict], keys: tuple) -> list[dict]:
    """Neighbouring ranges added up until each has more than 10 patients. What is left over joins the last range."""
    groups = {}
    for row in table:
        groups.setdefault(tuple(row[key] for key in keys), []).append(row)
    out = []
    for rows in groups.values():
        merged, waiting = [], []
        for row in rows:
            waiting.append(dict(row, n=number(row["n"]) or 0))
            if sum(one["n"] for one in waiting) > LARGEST_HIDDEN:
                merged.append(waiting)
                waiting = []
        if merged:
            merged[-1] += waiting
        out += [one_range(members) for members in merged or [waiting]]
    return out


def protect_diagram(doc: dict) -> dict:
    """A flow diagram whose small steps are hidden. n is then null, in the JSON and in the drawing."""
    doc = json.loads(json.dumps(doc))
    values, sums, above, excluded = {}, [], None, []
    for i, node in enumerate(doc["nodes"]):
        cells = [(i, j) for j in range(len(node["lines"]))]
        values |= {(i, j): line["n"] for j, line in enumerate(node["lines"])}
        if node["kind"] == "exclusion":
            sums.append([*cells[1:], cells[0]])                      # the reasons add up to the excluded
            excluded.append(cells[0])
        elif node["kind"] == "box":
            if above is not None:
                sums.append([cells[0], *excluded, above])            # what is left and the excluded add up to the box above
            above, excluded = cells[0], []
    hidden = {cell for cell, n in values.items() if small(n)}
    hidden = protect_sums(values, hidden, sums)
    secret = {values[cell] for cell in hidden}
    for i, node in enumerate(doc["nodes"]):
        for j, line in enumerate(node["lines"]):
            if (i, j) in hidden:
                line["n"] = None
            if line.get("denominator") in secret or small(line.get("denominator")):
                line["denominator"] = None                          # a percent is of one of the boxes
    return doc


# ---- what leaves the site ---------------------------------------------------------------------------------------------
# Every file that is shared, without the name of the site, and what links its counts.
CELLS = ("TP", "TN", "FP", "FN", "n_pairs")
SBT_TRIALS = ("n_SBT_2min", "n_SBT_5min", "n_SBT_30min", "n_SBT_2min_trial_peep5")
DELIVERED = (("n_delivered", "n_eligible_days"), ("n_delivered", "n_eligible"), ("n_eligible_days", "n_vent_days"))
RATES_BY_DAY = (("rate_SAT_primary", "n_SAT_eligible"), ("rate_SAT_modified", "n_SAT_eligible"),
                ("rate_SBT_2min", "n_SBT_eligible"), ("rate_SBT_5min", "n_SBT_eligible"))
SHARED = {
    # Analysis 2
    "A2_criterion/models/A2_confusion_by_hospital.csv": Rule(sums=(CELLS,), over=(("trial", "sensitivity_label"), CELLS)),
    "A2_criterion/models/A2_*confusion_matrix.csv": Rule(sums=(CELLS,)),
    "A2_criterion/models/A2_denominator_comparison.csv": Rule(sums=(("TP", "TN", "FP", "FN", "n_days"),)),
    "A2_criterion/models/A2_flowsheet_coverage.csv": Rule(
        parts=(("n_any_field", "n_eligible_days"), ("n_delivery_charted", "n_eligible_days")),
        over=(("trial",), ("n_eligible_days", "n_any_field", "n_delivery_charted"))),
    "A2_criterion/models/A2_multiplicity_assessment.csv": Rule(parts=(("n_days_several_deliveries", "n_flowsheet_positive_days"),)),
    "A2_criterion/models/A2_*metrics.csv": Rule(),
    "A2_criterion/models/A2_cohort_gate_sensitivity_*.csv": Rule(),
    "A2_criterion/figures/A2_*boot_dist.csv": Rule(),
    "A2_criterion/figures/A2_D4_kappa_by_ventday*_data.csv": Rule(shares=(("pct_fs_pos", "n_pairs"), ("pct_alg_pos", "n_pairs"))),
    # Analyses 3 to 6: coefficients, variances and curves
    "A3_tte_outcomes/models/A3_discordant_validity_coefs.csv": Rule(
        paired=(("gate", r"^primary$", "10pct", ("trial", "model_role", "term"), ("n",)),)),
    "A3_tte_outcomes/models/A3_discordant_cell_counts.csv": Rule(
        parts=(("n_events", "n_days"), ("n_events", "n_hospitalizations"), ("n_hospitalizations", "n_days")),
        over=(("trial", "gate"), ("n_days", "n_events", "n_hospitalizations")),
        nested=(("trial",), "discordant_group", "gate", ("primary", "10pct"), ("n_days", "n_events", "n_hospitalizations"))),
    "A[3456]_*/models/*_coefs.csv": Rule(),
    "A3_tte_outcomes/models/A3_known_effect_tests.csv": Rule(),
    "A3_tte_outcomes/models/A3_dt_primary_re_variance.csv": Rule(),
    "A3_tte_outcomes/models/A3_sensitivity_liberation_landmark*.csv": Rule(),
    "A3_tte_outcomes/models/*A3_fg_cumulative_incidence.csv": Rule(drop=("n.event",)),
    "A3_tte_outcomes/models/A3_days_left_out.csv": Rule(
        parts=(("n_SAT_unknown", "n_days"), ("n_SBT_unknown", "n_days"), ("n_days_left_out", "n_days")),
        over=((), ("n_days", "n_SAT_unknown", "n_SBT_unknown", "n_days_left_out"))),
    "A3_tte_outcomes/models/A3_endings.csv": Rule(over=((), ("n_hospitalizations",))),
    "A4_VFD_outcomes/models/A4_mortality_ascertainment.csv": Rule(over=((), ("n",))),
    "A4_VFD_outcomes/models/A4_multistate_probabilities.csv": Rule(),
    "A4_VFD_outcomes/models/A4_sensitivity_mean_difference.csv": Rule(),
    "A4_VFD_outcomes/models/A4_vfd28_descriptive.csv": Rule(shares=(("pct_vfd0", "n"), ("pct_vfd28", "n"), ("pct_died_or_hospice", "n"))),
    "A4_VFD_outcomes/models/A4_vfd_counts.csv": Rule(ranges=("group",)),
    "A5_mort_outcomes/models/A5_los_counts.csv": Rule(ranges=("group",)),
    "A5_mort_outcomes/models/A5_icu_los_overdispersion.csv": Rule(parts=(("n_los_ceiled", "n_obs"),)),
    "A6_benchmark_outcomes/models/*A6_*blups*.csv": Rule(parts=DELIVERED, over=(("trial",), ("n_eligible", "n_delivered"))),
    "A6_benchmark_outcomes/models/*A6_hospital_aggregate_summary.csv": Rule(
        parts=DELIVERED, over=(("trial", "age_group"), ("n_eligible_days", "n_delivered", "n_hospitalizations")),
        shares=tuple((name, "n_eligible_days") for name in ("sex_pct_male", "sedation_prior_pct", "NEE_prior_pct"))),
    "A6_expected_by_hospital.csv": Rule(
        parts=DELIVERED,
        over=(("trial",), ("n_eligible_days", "n_delivered")),
        drop=("n_patients", "deff_cluster"),
        min_patients="n_patients"),     # second round (D-97); patient counts and deff_cluster stay local
    "A6_benchmark_outcomes/models/A6_*re_variance_mor.csv": Rule(),
    "A6_benchmark_outcomes/models/A6_*ccc_results.csv": Rule(),
    "A6_benchmark_outcomes/models/A6_icc_patient_diagnostic.csv": Rule(),
    "A6_benchmark_outcomes/models/A6_reference_profile.csv": Rule(),
    # Diagnostics
    "diagnostics/model_specs_a*.csv": Rule(
        parts=(("n_events", "n_rows"), ("n_events", "n_hospitalizations"), ("n_hospitalizations", "n_rows")),
        paired=(("model", r"^(A3_discordant_.+)_primary_(.+)$", r"\1_10pct_\2", (),
                 ("n_rows", "n_rows_certain", "n_hospitalizations", "n_events")),)),
    "diagnostics/model_vcov_a*.csv": Rule(),
    "diagnostics/covariate_checks_a*.csv": Rule(),
    "diagnostics/sensitivity_definitions_all.csv": Rule(),
    "diagnostics/fig_adj_comparison_data.csv": Rule(),
    "diagnostics/table1_pooling.csv": Rule(over=(("variable", "group"), ("n",))),
    "diagnostics/table1_ranges.csv": Rule(ranges=("variable", "group")),
    "diagnostics/delivery_counts_by_hospital.csv": Rule(
        parts=DELIVERED, over=(("trial", "definition"), ("n_vent_days", "n_eligible_days", "n_delivered"))),
    "diagnostics/delivery_rates_by_hospital.csv": Rule(
        parts=(("n_SAT_primary", "n_SAT_eligible"), ("n_SAT_modified", "n_SAT_eligible"), ("n_SAT_or_extubated", "n_SAT_eligible"),
               ("n_SBT_2min_night_peep5", "n_SBT_eligible_night_peep5"), ("n_SAT_eligible", "n_vent_days"), ("n_SBT_eligible", "n_vent_days"),
               *((name, "n_SBT_eligible") for name in SBT_TRIALS)),
        over=((), ("n_vent_days", "n_SAT_eligible", "n_SAT_primary", "n_SAT_modified", "n_SAT_or_extubated", "n_SAT_elig_unknown",
                   "n_SBT_eligible", "n_SBT_eligible_night_peep5", "n_SBT_2min_night_peep5", "n_SBT_elig_unknown", *SBT_TRIALS))),
    "diagnostics/*delivery_rates_fig.csv": Rule(shares=RATES_BY_DAY),
    "diagnostics/SA_delivery_rates_by_age_group.csv": Rule(parts=DELIVERED),
    "diagnostics/SAT_awakening_summary.csv": Rule(
        sums=(("n_awake_4h", "n_extubated_first", "n_not_awake", "n_interruptions"),),
        parts=(("n_awake_4h", "n_interruptions"), ("n_extubated_first", "n_interruptions"), ("n_not_awake", "n_interruptions")),
        over=(("sat_definition",), ("n_interruptions", "n_awake_4h", "n_extubated_first", "n_not_awake"))),
    "diagnostics/SAT_interruption_times.csv": Rule(parts=(("n_reached", "n_interruptions"),)),
    "diagnostics/icu_type_coding.csv": Rule(over=((), ("n_hospitalizations",))),
    "diagnostics/flowsheet_documented_years.csv": Rule(
        parts=(("n_hospitalizations_used", "n_hospitalizations"), ("n_eligible_days_used", "n_eligible_days"), ("n_delivered_used", "n_delivered"),
               ("n_delivered", "n_eligible_days"), ("n_delivered_used", "n_eligible_days_used")),
        over=(("trial",), ("n_hospitalizations", "n_hospitalizations_used", "n_eligible_days", "n_eligible_days_used", "n_delivered", "n_delivered_used"))),
    "diagnostics/baseline_covariates_summary.csv": Rule(),
    "diagnostics/covariate_quality_flags.csv": Rule(),
    "diagnostics/death_window_28d.csv": Rule(),
    "diagnostics/impossible_values.csv": Rule(drop=("obs_min", "obs_max")),     # one patient's value
    "diagnostics/missingness_analysis_level_summary.csv": Rule(sums=(("n_complete", "n_excluded", "n_total"),)),
    "diagnostics/missingness_*.csv": Rule(),
    "diagnostics/sedation_*.csv": Rule(parts=(("n_days", "n_total_days"),)),
    "diagnostics/zero_*_profile.csv": Rule(shares=tuple((name, "n") for name in ("pct_extubated", "pct_death", "pct_vfd28"))),
    # Counts of the Python steps
    "outcome_counts/a3_death_records.csv": Rule(),
    "outcome_counts/a3_endings.csv": Rule(sums=(("n_with_sbt", "n_without_sbt", "n_hospitalizations"),),
                           over=(("rule",), ("n_hospitalizations", "n_with_sbt", "n_without_sbt"))),
    "outcome_counts/a3_reintubation.csv": Rule(sums=(("n_reintubated_48h", "n_died_or_hospice_48h", "n_neither_48h", "n_extubations"),),
                                parts=(("n_reintubated_7d", "n_extubations"), ("n_discharged_48h", "n_extubations"), ("n_discharged_7d", "n_extubations"))),
    "outcome_counts/a3_trials_followed.csv": Rule(parts=(("n_death_or_hospice_48h", "n_trials"), ("n_cancelled_extubation_48h", "n_trials"))),
    "outcome_counts/before_eligibility.csv": Rule(),
    "data_checks/analysis_files_columns.csv": Rule(),
    "data_checks/data_element_audit.csv": Rule(drop=("min", "max")),                         # one patient's value
    "data_checks/diagnosis_code_formats.csv": Rule(),
    "data_checks/dose_conversion_counts.csv": Rule(),
    "data_checks/dose_entry_gaps.csv": Rule(),
    "data_checks/flowsheet_charting_matrix.csv": Rule(),
    "data_checks/medication_units.csv": Rule(),
    "data_checks/sat_sbt_assessment_category_name_counts.csv": Rule(),
    "s?t_*/s?t_eligibility_hours.csv": Rule(over=((), ("n_days",))),
    "s?t_*/s?t_stats.csv": Rule(
        parts=(("eligible_event_count", "total_vent_days"),
               *((name, "eligible_event_count") for name in (
                   "SAT_primary_delivery_count", "SAT_modified_delivery_count", "sat_ground_truth_count", "SBT_delivery_2min_primary_count",
                   "SBT_delivery_5min_secondary_count", "SBT_delivery_30min_count", "sbt_ground_truth_count"))),
        over=((), ("total_vent_days", "eligible_event_count", "SAT_primary_delivery_count", "SAT_modified_delivery_count", "sat_ground_truth_count",
                   "SBT_delivery_2min_primary_count", "SBT_delivery_5min_secondary_count", "SBT_delivery_30min_count", "sbt_ground_truth_count"))),
    "s?t_*/delivery_concordance_summary.csv": Rule(),
    "sbt_both_stabilities/sbt_rule_counts.csv": Rule(),
    "sbt_both_stabilities/sbt_started_trials.csv": Rule(
        sums=(("n_held_30min", "n_ended_with_ventilation", "n_not_sustained", "n_started"),),
        over=((), ("n_started", "n_held_30min", "n_ended_with_ventilation", "n_not_sustained"))),
}
AS_THEY_ARE = ("export_metadata.json", "diagnostics/session_info_*.txt")        # no counts


def without_site(name: str, site: str) -> str:
    """The name of a file without the name of the site, which R puts first and Python last."""
    folder, _, file = name.rpartition("/")
    stem, dot, extension = file.rpartition(".")
    stem = stem.removeprefix(f"{site}_").removesuffix(f"_{site}")
    return f"{folder}/{stem}{dot}{extension}" if folder else f"{stem}{dot}{extension}"


def rule_for(name: str) -> Rule | None:
    """The first rule whose pattern fits. None for a file that stays at the site."""
    return next((rule for pattern, rule in SHARED.items() if fnmatch(name, pattern)), None)


def read_table(path: Path) -> list[dict]:
    with open(path, encoding="utf-8-sig", newline="") as handle:
        return list(csv.DictReader(handle))


def write_table(table: list[dict], header: list[str], path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, header, lineterminator="\n")
        writer.writeheader()
        writer.writerows(table)


def check_table(name: str, table: list[dict]) -> None:
    """The last look at a table before it leaves: no identifier, and no small count."""
    for column in table[0] if table else ():
        if IDENTIFIER.search(column) and column not in NOT_AN_IDENTIFIER:
            raise ValueError(f"{name} has the column {column}, which can identify a patient")
        if is_count(column) and any(small(number(row[column])) for row in table):
            raise ValueError(f"{name}: {column} still holds a count of 1 to {LARGEST_HIDDEN}")


def require_complete_run(results: Path) -> None:
    """ABTRISE_run_all.R writes run_status.json last. Without it, or with a failed script, there is nothing to share."""
    path = results / "run_status.json"
    status = json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}
    failed = [name for name, outcome in status.items() if outcome != "success"]
    if failed or not status:
        raise ValueError(f"The run is not complete, so there is nothing to share. {'Failed: ' + ', '.join(failed) if failed else 'Run the R scripts first'}")


def start_run(phi: Path, share: Path) -> None:
    """Empty folders for a new run. The results of the run before go to output/intermediate_phi/earlier_results/."""
    results = phi / "results"
    if any(path.is_file() for path in results.rglob("*")):
        (phi / "earlier_results").mkdir(exist_ok=True)
        shutil.move(results, phi / "earlier_results" / datetime.now().strftime("%Y-%m-%d_%H%M%S"))
    shutil.rmtree(share, ignore_errors=True)
    for folder in ("data_checks", "outcome_counts"):
        (results / folder).mkdir(parents=True, exist_ok=True)


def build_share(results: Path, share: Path, site: str) -> dict:
    """Write output/final_no_phi/ anew. Returns what was hidden in each file and which files stayed. Any error leaves no folder."""
    shutil.rmtree(share, ignore_errors=True)
    require_complete_run(results)
    try:
        return _build_share(results, share, site)
    except Exception:
        shutil.rmtree(share, ignore_errors=True)
        raise


def _build_share(results: Path, share: Path, site: str) -> dict:
    hidden, stayed = {}, []
    for path in sorted(path for path in results.rglob("*") if path.is_file()):
        name = path.relative_to(results).as_posix()
        general = without_site(name, site)
        rule = rule_for(general) if path.suffix == ".csv" else None
        if rule is not None:
            table = read_table(path)
            protected = protect(table, rule)
            check_table(name, protected)
            with open(path, encoding="utf-8-sig", newline="") as handle:
                header = [column for column in next(csv.reader(handle), []) if column not in rule.drop]
            header += [column for column in (protected[0] if protected else ()) if column not in header]
            write_table(protected, header, share / name)
            hidden[name] = sum(row[c] == "" != full[c] for row, full in zip(protected, table, strict=False) for c in row) if rule.ranges is None else 0
        elif fnmatch(general, "flow_diagrams/consort_*.json"):
            consort.save(protect_diagram(json.loads(path.read_text(encoding="utf-8"))), share / "flow_diagrams")      # draws the picture again
        elif any(fnmatch(general, pattern) for pattern in AS_THEY_ARE):
            (share / name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(path, share / name)
        elif not fnmatch(general, "flow_diagrams/consort_*.png") and name != "run_status.json":
            stayed.append(name)
    write_manifest(results, share, site)
    return {"hidden": {name: n for name, n in hidden.items() if n}, "stayed": stayed}


def write_manifest(results: Path, share: Path, site: str) -> None:
    """The list of the shared files, with which definitions and code they were made, and the checksum of each (D-90)."""
    metadata = json.loads((results / f"export_metadata_{site}.json").read_text(encoding="utf-8"))
    files = sorted(path for path in share.rglob("*") if path.is_file())
    table = [{
        "site": site, "definitions_version": metadata["definitions_version"], "code_commit": metadata["git_commit"] or "NA",
        "uncommitted_changes": str(bool(metadata["git_uncommitted_changes"])).lower(), "run_status": "complete",
        "written": datetime.now().strftime("%Y-%m-%d %H:%M:%S"), "file": path.relative_to(share).as_posix(),
        "bytes": path.stat().st_size, "md5": hashlib.md5(path.read_bytes()).hexdigest()} for path in files]
    write_table(table, list(table[0]), share / f"{site}_shared_files_manifest.csv")
