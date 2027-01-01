"""Files made under different definitions are never combined. No site data is read."""

import polars as pl
import pytest

from helper import versions
from helper.params import load_params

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
