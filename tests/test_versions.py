"""Files made under different definitions are never combined. No site data is read."""
import sys
from pathlib import Path

import polars as pl
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "code"))
from helper import versions  # noqa: E402
from helper.params import load_params  # noqa: E402

P = load_params()


def test_a_file_of_another_version_is_refused(tmp_path):
    new, old, without = (tmp_path / f"{name}.parquet" for name in ("new", "old", "without"))
    frame = pl.DataFrame({"a": [1]})
    versions.write(frame, new, P)
    versions.write(frame, old, P.replace(meta__definitions_version="2026-12-31-rules"))
    frame.write_parquet(without)
    versions.require_current(P, new)
    assert pl.read_parquet(new).equals(frame)
    with pytest.raises(ValueError, match="old.parquet, without.parquet"):
        versions.require_current(P, new, old, without)
