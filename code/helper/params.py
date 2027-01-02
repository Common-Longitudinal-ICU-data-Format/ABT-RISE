"""Load config/abtrise_params.yaml (analysis parameters) and clif_config.json (site).

Parameters are read with a dotted key, e.g. P("section.key"). Always
pass a literal string: code/helper/sync_docs.py finds these calls to write the
"used at" comments in the YAML file.
"""
import copy
import json
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[2]
# The two output folders have the names of the CLIF project template (D-99).
# PHI holds the row-level data. Every step writes its tables and figures to RESULTS in it: they hold small counts and stay
# at the site. Step 07 makes SHARE from them, the only folder that leaves the site (helper/disclosure.py, D-93).
PHI = ROOT / "output" / "intermediate_phi"
RESULTS = PHI / "results"
SHARE = ROOT / "output" / "final_no_phi"

# Every step loads this file first. A Windows console is not UTF-8, and the tables that the steps print are:
# without this a step run by hand stops there with a UnicodeEncodeError. run_all.ps1 sets the same for a whole run.
for _stream in (sys.stdout, sys.stderr):
    if hasattr(_stream, "reconfigure"):
        _stream.reconfigure(encoding="utf-8", errors="replace")
PARAMS_PATH = ROOT / "config" / "abtrise_params.yaml"
CONFIG_PATH = ROOT / "clif_config.json"


class _UniqueKeyLoader(yaml.SafeLoader):
    """SafeLoader that rejects a key written twice (YAML would keep the last one)."""


def _mapping(loader, node, deep=False):
    keys = [loader.construct_object(k, deep=deep) for k, _ in node.value]
    dupes = {k for k in keys if keys.count(k) > 1}
    if dupes:
        raise ValueError(f"Duplicate key(s) in YAML, line {node.start_mark.line + 1}: {sorted(dupes)}")
    return yaml.SafeLoader.construct_mapping(loader, node, deep)


_UniqueKeyLoader.add_constructor(yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, _mapping)


class Params:
    def __init__(self, values: dict):
        self.values = values

    def __call__(self, key: str):
        node = self.values
        for part in key.split("."):
            if not isinstance(node, dict) or part not in node:
                raise KeyError(f"Parameter '{key}' is not in {PARAMS_PATH.name}")
            node = node[part]
        return node

    def replace(self, **changes) -> "Params":
        """Copy with changed values; write the key with __ for the dot (tests)."""
        values = copy.deepcopy(self.values)
        for key, value in changes.items():
            *parents, leaf = key.split("__")
            node = values
            for part in parents:
                node = node[part]
            if leaf not in node:
                raise KeyError(key)
            node[leaf] = value
        return Params(values)


def validate(p: Params) -> None:
    """Stop early on values that would silently give a wrong cohort."""
    problems = []
    if p("analysis_files.vfd_days") != 28 or p("analysis_files.minimum_free_hours") != 48:
        problems.append("The VFD_28 and R analysis contract requires 28 days and a 48-hour minimum")
    start, end = p("night_window.start_hour"), p("night_window.end_hour")
    if not (12 <= start <= 23 and 0 <= end <= 12):
        problems.append("night_window: start_hour must be 12-23 and end_hour 0-12")
    window_hours = 24 - start + end
    for key in ("sat.eligibility_hours", "sbt.eligibility_hours", "sensitivity.eligibility_hours", "night_window.min_imv_hours"):
        if p(key) > window_hours:
            problems.append(f"{key} is longer than the night window ({window_hours} h)")
    if not (p("sat.eligibility_in_a_row") and p("sbt.eligibility_in_a_row")):
        problems.append("eligibility_in_a_row must be true for SAT and SBT: the sensitivity added_up is the other rule (D-81, D-82)")
    if p("sensitivity.carry_hours") != 6 or p("medications.carry_hours") <= 6:
        problems.append("sensitivity.carry_hours: the columns are named *_carry_6h, so it must be 6, "
                        "and medications.carry_hours must be longer")
    if p("sensitivity.nee_max") != 0.1 or p("sbt.nee_max") <= 0.1:
        problems.append("sensitivity.nee_max: the columns are named *_nee_01, so it must be 0.1, and sbt.nee_max must be higher")
    if p("sensitivity.eligibility_hours") != 5:
        problems.append("sensitivity.eligibility_hours: the columns are named *_5h, so it must be 5")
    if p("sensitivity.paralytic_off_hours") != 24 or p("medications.carry_hours") > 24:
        problems.append("sensitivity.paralytic_off_hours: the columns are named *_paralytic_24h, so it must be 24, "
                        "and medications.carry_hours must not be longer")
    if p("sensitivity.peep_max") != 5:
        problems.append("sensitivity.peep_max: the columns are named *_trial_peep5 and *_night_peep5, so it must be 5")
    if (p("first_extubation.cancel_hours"), p("first_extubation.cancel_hours_long")) != (48, 168) \
            or p("first_extubation.reintubation_hours") != [48, 168] or p("first_extubation.follow_up_days") != 28:
        problems.append("first_extubation: the columns are named *_48h and *_7d and R follows 28 days, "
                        "so the windows must be 48 and 168 hours and the follow-up 28 days")
    unknown = set(p("cleaning.clifpy_outlier_tables")) - set(p("clif_tables"))
    if unknown:
        problems.append(f"cleaning.clifpy_outlier_tables: {sorted(unknown)} not in clif_tables")
    if p("cohort.study_start_year") > p("cohort.study_end_year"):
        problems.append("cohort: study_start_year is after study_end_year")
    for key in ("cohort.min_icu_stay_hours", "cohort.min_icu_hours_ventilated", "cohort.trach_exclusion_hours",
                "imv.intubation_stable_min", "imv.extubation_stable_min"):
        if p(key) < 0:
            problems.append(f"{key} must not be negative")
    agents = all_medications(p)
    if len(agents) != len(set(agents)):
        problems.append("medications: an agent is listed in more than one group")
    for key in ("medications.nee_weights", "medications.preferred_units"):
        unknown = set(p(key)) - set(agents)
        if unknown:
            problems.append(f"{key}: {sorted(unknown)} not in any medication group")
    not_sedatives = set(p("sat.may_keep_running")) - set(p("medications.sedatives"))
    if not_sedatives:
        problems.append(f"sat.may_keep_running: {sorted(not_sedatives)} not in medications.sedatives")
    no_unit = set(p("medications.nee_weights")) - set(p("medications.preferred_units"))
    if no_unit:
        problems.append(f"medications: NEE agents without a preferred unit: {sorted(no_unit)}")
    if problems:
        raise ValueError("Invalid parameters:\n  - " + "\n  - ".join(problems))


def all_medications(p: Params) -> list[str]:
    return p("medications.vasoactives") + p("medications.paralytics") + p("medications.opioids") + p("medications.sedatives")


def load_params(path: Path = PARAMS_PATH) -> Params:
    with open(path, encoding="utf-8") as f:
        p = Params(yaml.load(f, Loader=_UniqueKeyLoader))
    validate(p)
    return p


def load_site_config(path: Path = CONFIG_PATH) -> dict:
    if not path.exists():
        raise FileNotFoundError(f"{path} not found. Copy clif_config_template.json and edit it.")
    with open(path, encoding="utf-8") as f:
        return json.load(f)
