"""CONSORT diagrams: one JSON layout, one drawing style, and pooling across sites.

A diagram is a list of nodes, drawn top to bottom:
    box(...)        main column: counts that remain
    exclusion(...)  side box: how many left, and why
    panel(...)      full-width box: breakdown of the final group
Every line keeps its raw count (and denominator for a percent), so site files
can be added together:
    uv run python code/helper/consort.py siteA/consort_cohort_A.json siteB/consort_cohort_B.json --out pooled
"""
import argparse
import json
import textwrap
from datetime import date
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.font_manager import FontProperties, fontManager
from matplotlib.patches import Rectangle

SCHEMA = "abtrise-consort/1"


# -- building -----------------------------------------------------------------
def line(id: str, label: str, n: int, denominator: int | None = None) -> dict:
    out = {"id": id, "label": label, "n": int(n)}
    if denominator is not None:
        out["denominator"] = int(denominator)
    return out


def box(id: str, *lines: dict) -> dict:
    return {"kind": "box", "id": id, "lines": list(lines)}


def exclusion(id: str, n: int, reasons: list[dict]) -> dict:
    return {"kind": "exclusion", "id": id, "lines": [line("total", "Excluded", n), *reasons]}


def panel(id: str, heading: str, *lines: dict) -> dict:
    return {"kind": "panel", "id": id, "heading": heading, "lines": list(lines)}


def diagram(name: str, title: str, site: str, nodes: list[dict], parameters: dict,
            definitions_version: str, notes: list[str] | None = None) -> dict:
    doc = {
        "schema": SCHEMA, "diagram": name, "title": title, "sites": [site],
        "created": date.today().isoformat(), "definitions_version": definitions_version,
        "parameters": parameters, "notes": notes or [], "nodes": nodes,
    }
    check(doc)
    return doc


def add(*counts: int | None) -> int | None:
    """The sum, or None when a count is hidden (helper/disclosure.py)."""
    return None if None in counts else sum(counts)


def shown(n: int | None) -> str:
    return "hidden" if n is None else f"{n:,}"


def check(doc: dict) -> None:
    """Every box must equal the box above minus the exclusion between them. A hidden step (None) is not compared."""
    remaining = None
    for node in doc["nodes"]:
        first = node["lines"][0]["n"]
        if node["kind"] == "box":
            if remaining is not None and first is not None and first != remaining:
                raise ValueError(f"CONSORT '{doc['diagram']}': {node['id']} is {first}, expected {remaining}")
            remaining = first
        elif node["kind"] == "exclusion":
            reasons = add(*(x["n"] for x in node["lines"][1:]))
            if None not in (reasons, first) and reasons != first:
                raise ValueError(f"CONSORT '{doc['diagram']}': reasons in {node['id']} add to {reasons}, not {first}")
            remaining = None if None in (remaining, first) else remaining - first


def pool(docs: list[dict]) -> dict:
    """Add site diagrams together. They must share structure and parameters."""
    def shape(doc):
        return [(n["kind"], n["id"], [x["id"] for x in n["lines"]]) for n in doc["nodes"]]

    base = json.loads(json.dumps(docs[0]))
    for doc in docs[1:]:
        for key in ("schema", "diagram", "parameters", "definitions_version"):
            if doc[key] != base[key]:
                raise ValueError(f"Cannot pool {doc['sites']}: '{key}' differs from {base['sites']}")
        if shape(doc) != shape(base):
            raise ValueError(f"Cannot pool {doc['sites']}: the steps differ from {base['sites']}")
        repeated = set(doc["sites"]) & set(base["sites"])
        if repeated:
            raise ValueError(f"Site given twice: {sorted(repeated)}")
        base["sites"] += doc["sites"]
        base["notes"] += [n for n in doc["notes"] if n not in base["notes"]]
        for node, other in zip(base["nodes"], doc["nodes"], strict=True):
            for a, b in zip(node["lines"], other["lines"], strict=True):
                a["n"] = add(a["n"], b["n"])
                if "denominator" in a:
                    a["denominator"] = add(a["denominator"], b["denominator"])
    base["created"] = date.today().isoformat()
    check(base)
    return base


# -- drawing ------------------------------------------------------------------
# All sizes are in points (1/72 inch).
FILL, EDGE, ARROW, TEXT = "#edf0f6", "#8593a5", "#5a6878", "#111111"
WIDTH, MARGIN = 880, 35
MAIN_W, SIDE_X, SIDE_W = 390, 470, 375
LINE_H, PAD_X, PAD_Y, INDENT, GAP = 19, 14, 10, 20, 9
SIZE, SIZE_TITLE, SIZE_NOTE = 11, 14, 9
_INSTALLED = {f.name for f in fontManager.ttflist}
FAMILY = [f for f in ("Arial", "Helvetica", "Liberation Sans", "DejaVu Sans") if f in _INSTALLED]


def draw(doc: dict, path: Path) -> None:
    with matplotlib.rc_context({"font.family": FAMILY}):
        _draw(doc, path)


def _draw(doc: dict, path: Path) -> None:
    fig = plt.figure(figsize=(WIDTH / 72, 10))
    renderer = fig.canvas.get_renderer()
    regular, bold = FontProperties(size=SIZE), FontProperties(size=SIZE, weight="bold")

    def width(text, font):
        return renderer.get_text_width_height_descent(text, font, False)[0] * 72 / fig.dpi

    def wrap(text, limit, font=regular):
        rows = [""]
        for word in text.split():
            trial = f"{rows[-1]} {word}".strip()
            if rows[-1] and width(trial, font) > limit:
                rows.append(word)
            else:
                rows[-1] = trial
        return rows

    def lay_out(node):
        """Text pieces (dx, row, text, bold, align), row count and box width."""
        box_w = {"box": MAIN_W, "exclusion": SIDE_W, "panel": WIDTH - 2 * MARGIN}[node["kind"]]
        lines, pieces, row = node["lines"], [], 0
        num_w = max(width(shown(x["n"]), bold) for x in lines)
        if node["kind"] == "panel":
            pieces.append((PAD_X, 0, node["heading"], False, "left"))
            row = 1
        # One reason only: fold it into the first line, "Excluded (no ICU stay)".
        if node["kind"] == "exclusion" and len(lines) == 2:
            label = lines[1]["label"]
            lower = label if label[:2].isupper() else label[0].lower() + label[1:]
            lines = [{**lines[0], "label": f"Excluded ({lower})"}]
        for i, item in enumerate(lines):
            indent = INDENT if (i > 0 or node["kind"] == "panel") else 0
            right = PAD_X + indent + num_w
            label = item["label"]
            if item.get("denominator") and item["n"] is not None:
                label += f" ({100 * item['n'] / item['denominator']:.1f}%)"
            pieces.append((right, row, shown(item["n"]), True, "right"))
            for text in wrap(label, box_w - right - GAP - PAD_X):
                pieces.append((right + GAP, row, text, False, "left"))
                row += 1
        return pieces, row, box_w

    # Vertical positions, measured down from the top.
    title = wrap(f"{doc['title']}, {' + '.join(doc['sites'])}", WIDTH - 2 * MARGIN,
                 FontProperties(size=SIZE_TITLE, weight="bold"))
    y = 28 + 20 * len(title) + 14
    placed, above = [], None
    for node in doc["nodes"]:
        pieces, rows, box_w = lay_out(node)
        height = rows * LINE_H + 2 * PAD_Y
        if above is not None:
            y += 24 if "exclusion" in (above, node["kind"]) else 38
        placed.append((node, pieces, SIDE_X if node["kind"] == "exclusion" else MARGIN, y, box_w, height))
        y += height
        above = node["kind"]
    notes = [t for n in doc["notes"] for t in textwrap.wrap(n, 150)]
    total = y + 24 + 13 * len(notes) + (8 if notes else 0)

    fig.set_size_inches(WIDTH / 72, total / 72)
    ax = fig.add_axes([0, 0, 1, 1])
    ax.set_xlim(0, WIDTH)
    ax.set_ylim(total, 0)
    ax.axis("off")
    for i, text in enumerate(title):
        ax.text(MARGIN, 37 + 20 * i, text, fontsize=SIZE_TITLE, fontweight="bold", color=TEXT, va="center")

    def arrow(x0, y0, x1, y1):
        ax.annotate("", xy=(x1, y1), xytext=(x0, y0), arrowprops=dict(
            arrowstyle="-|>,head_width=0.2,head_length=0.45", color=ARROW, lw=1, shrinkA=0, shrinkB=0))

    trunk, bottom = MARGIN + MAIN_W / 2, None
    for node, pieces, x, top, box_w, height in placed:
        ax.add_patch(Rectangle((x, top), box_w, height, facecolor=FILL, edgecolor=EDGE, lw=1))
        for dx, row, text, is_bold, align in pieces:
            ax.text(x + dx, top + PAD_Y + (row + 0.5) * LINE_H, text, fontsize=SIZE, color=TEXT,
                    fontweight="bold" if is_bold else "normal", ha=align, va="center_baseline")
        if node["kind"] == "exclusion":
            arrow(trunk, top + height / 2, SIDE_X, top + height / 2)
        else:
            if bottom is not None:
                arrow(trunk, bottom, trunk, top)
            bottom = top + height
    for i, text in enumerate(notes):
        ax.text(MARGIN, y + 22 + 13 * i, text, fontsize=SIZE_NOTE, color="#555555", va="center")
    fig.savefig(path, dpi=144, facecolor="white")
    plt.close(fig)


def save(doc: dict, folder: Path) -> Path:
    """Write consort_<diagram>_<sites>.json and .png; return the JSON path."""
    check(doc)
    folder = Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    name = f"consort_{doc['diagram']}_{'+'.join(doc['sites'])}"
    json_path = folder / f"{name}.json"
    json_path.write_text(json.dumps(doc, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    draw(doc, folder / f"{name}.png")
    return json_path


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description="Pool site CONSORT files into one JSON and PNG")
    cli.add_argument("files", nargs="+", type=Path)
    cli.add_argument("--out", type=Path, default=Path("output_to_share/pooled"))
    args = cli.parse_args()
    print(save(pool([json.loads(f.read_text(encoding="utf-8")) for f in args.files]), args.out))
