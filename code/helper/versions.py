"""Keep files made under different definitions apart.

A file says with which version of the definitions it was made (meta.definitions_version in the YAML). Each step
checks the files it reads. So a step that was not run again after an update stops the next one, here or in R.
Steps 01 and 05 write their marked files last. Their other files are then of the same run.
"""
from pathlib import Path

import polars as pl

from helper.params import Params

KEY = "definitions_version"


def write(frame: pl.DataFrame, path: Path, p: Params) -> None:
    frame.write_parquet(path, metadata={KEY: p(f"meta.{KEY}")})


def require_current(p: Params, *paths: Path) -> None:
    current = p(f"meta.{KEY}")
    old = [path.name for path in paths if pl.read_parquet_metadata(path).get(KEY) != current]
    if old:
        raise ValueError(f"Not made with definitions version {current}: {', '.join(old)}. Run the pipeline again from step 01")
