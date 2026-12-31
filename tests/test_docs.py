"""The YAML comments, the crosswalk and the decision log must match the code."""
import re
import sys
from pathlib import Path

import polars as pl

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "code"))
from helper import sync_docs  # noqa: E402
from helper.params import load_params  # noqa: E402


def test_line_numbers_are_up_to_date():
    assert sync_docs.main(check=True) == 0, "run: uv run python code/helper/sync_docs.py"


def test_every_deviation_in_the_crosswalk_is_in_the_decision_log():
    log = set(re.findall(r"^\| (DEV-\d+) ", (ROOT / "docs" / "DECISION_LOG.md").read_text(), re.M))
    used = pl.read_csv(sync_docs.CROSSWALK, infer_schema=False)["deviation"].drop_nulls().str.split("; ").explode()
    assert set(used) == log


def test_the_r_scripts_use_the_version_and_the_words_of_the_configuration():
    config = load_params()
    setup = (ROOT / "code" / "ABTRISE_01_setup_c.R").read_text(encoding="utf-8")
    flowsheet = (ROOT / "code" / "helper" / "flowsheet.R").read_text(encoding="utf-8")
    assert re.search(r'^SPEC_VERSION <- "(.+)"', setup, re.M).group(1) == config("meta.definitions_version")
    words = re.search(r"^AFFIRMATIVE_WORDS <- c\((.+)\)", flowsheet, re.M).group(1)
    assert re.findall(r'"(\w+)"', words) == config("assessments.affirmative_words")
