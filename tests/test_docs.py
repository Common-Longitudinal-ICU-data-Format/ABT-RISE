"""The YAML comments, the crosswalk and the decision log must match the code."""
import fnmatch
import re
from pathlib import Path

import polars as pl

from helper import sync_docs
from helper.disclosure import SHARED
from helper.params import load_params

ROOT = Path(__file__).resolve().parents[1]


def test_line_numbers_are_up_to_date():
    assert sync_docs.main(check=True) == 0, "run: uv run python code/helper/sync_docs.py"


def test_every_deviation_in_the_crosswalk_is_in_the_decision_log():
    log = set(re.findall(r"^\| (DEV-\d+) ", (ROOT / "docs" / "DECISION_LOG.md").read_text(), re.M))
    used = pl.read_csv(sync_docs.CROSSWALK, infer_schema=False)["deviation"].drop_nulls().str.split("; ").explode()
    assert set(used) == log


def test_the_guide_to_the_output_names_every_shared_file():
    """output/README.md names each file that step 07 shares, and each file that the coordinating center reads."""
    guide = re.findall(r"`([^`]+)`", (ROOT / "output" / "README.md").read_text(encoding="utf-8"))
    names = {name.rpartition("/")[2] for name in guide}
    unnamed = [pattern for pattern in SHARED if not fnmatch.filter(names, pattern.rpartition("/")[2])]
    combine = (ROOT / "code" / "coordinating" / "combine_sites.R").read_text(encoding="utf-8")
    read = {re.sub(r"_?{site}_?", "", path).rpartition("/")[2].removesuffix(".json") for path in re.findall(r'"([^"]*{site}[^"]*\.(?:csv|json))"', combine)}
    assert not unnamed
    assert len(read) > 30 and not read - names


def test_the_r_scripts_use_the_version_of_the_configuration():
    setup = (ROOT / "code" / "ABTRISE_01_setup_c.R").read_text(encoding="utf-8")
    assert re.search(r'^SPEC_VERSION <- "(.+)"', setup, re.M).group(1) == load_params()("meta.definitions_version")
