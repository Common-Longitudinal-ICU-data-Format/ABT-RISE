"""Refresh the line numbers in the YAML comments and in docs/variable_crosswalk.csv.

    uv run python code/helper/sync_docs.py          write
    uv run python code/helper/sync_docs.py --check  only report (exit 1 when out of date)

YAML: each parameter gets a "# used at:" comment listing where its quoted key occurs
in the Python code. Crosswalk: `code_anchor` holds the file and the text to look for;
`lines` is filled with the line numbers where that text is found.
"""
import re
import sys
from pathlib import Path

import polars as pl

ROOT = Path(__file__).resolve().parents[2]
YAML = ROOT / "config" / "abtrise_params.yaml"
CROSSWALK = ROOT / "docs" / "variable_crosswalk.csv"
TAG = "# used at:"


def code_lines() -> dict[str, list[str]]:
    files = sorted((ROOT / "code").glob("*.py")) + sorted((ROOT / "code" / "helper").glob("*.py"))
    return {f.relative_to(ROOT).as_posix(): f.read_text(encoding="utf-8").splitlines()
            for f in files if f.name != "sync_docs.py"}


def find(text: str, lines: list[str]) -> list[int]:
    return [i for i, line in enumerate(lines, 1) if text in line]


def used_at(key: str, code: dict) -> str:
    hits = {f: find(f'"{key}"', lines) for f, lines in code.items()}
    places = [f"{f}:" + ",".join(f"L{n}" for n in ns) for f, ns in hits.items() if ns]
    if not places:
        return "NOT WIRED YET"
    if len(places) == 1 and places[0].startswith("code/helper/params.py"):
        lines = code["code/helper/params.py"]
        start, stop = find("def validate(", lines)[0], find("def all_medications(", lines)[0]
        if all(start < n < stop for n in hits["code/helper/params.py"]):  # a check is not a use
            return f"NOT WIRED YET (only checked in {places[0]})"
    return "; ".join(places)


def sync_yaml(text: str, code: dict) -> str:
    out, section, as_block = [], "", False
    for line in text.splitlines():
        if line.strip().startswith(TAG):
            continue
        if top := re.match(r"(\w+):", line):
            section = top[1]
            as_block = section in ("clif_tables", "vocabulary")  # read whole: one comment
            if as_block:
                out.append(f"{TAG} {used_at(section, code)}")
        elif (key := re.match(r"  (\w+):", line)) and not as_block:
            out.append(f"  {TAG} {used_at(f'{section}.{key[1]}', code)}")
        out.append(line)
    return "\n".join(out) + "\n"


def sync_crosswalk(table: pl.DataFrame, code: dict) -> pl.DataFrame:
    """Anchors look like 'code/a.py :: text'; several are separated by ' || '."""
    def lines(anchor):
        found = []
        for part in (anchor or "").split(" || "):
            if not part:
                continue
            file, text = part.split(" :: ")
            numbers = find(text, code[file])
            if not numbers:
                raise ValueError(f"crosswalk anchor not found: {part}")
            found.append(f"{file}:" + ",".join(f"L{n}" for n in numbers))
        return "; ".join(found) or None

    return table.with_columns(pl.Series("lines", [lines(a) for a in table["code_anchor"]], dtype=pl.Utf8))


def main(check: bool) -> int:
    code = code_lines()
    old_yaml = YAML.read_text(encoding="utf-8")
    old_csv = CROSSWALK.read_text(encoding="utf-8")
    new_yaml = sync_yaml(old_yaml, code)
    new_csv = sync_crosswalk(pl.read_csv(CROSSWALK, infer_schema=False), code).write_csv()
    stale = [p.name for p, a, b in ((YAML, old_yaml, new_yaml), (CROSSWALK, old_csv, new_csv)) if a != b]
    if stale and not check:
        YAML.write_text(new_yaml, encoding="utf-8")
        CROSSWALK.write_text(new_csv, encoding="utf-8")
    print(f"{'Out of date' if check else 'Updated'}: {stale}" if stale else "Line numbers are up to date")
    return int(bool(stale) and check)


if __name__ == "__main__":
    sys.exit(main("--check" in sys.argv))
