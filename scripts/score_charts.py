#!/usr/bin/env python3
"""Turn score/*.json into Mermaid bar charts and write them into README.md.

A simplified version of the app's Scores window: one chart per metric, bars
sorted best first, model names shortened the same way (`LFM3-1.7B-Q4_K_M` →
`LFM3 (1.7B)`, see `shortModelName` in lib/ui/scores/model_colors.dart).

Each chart goes between a pair of markers in README.md:

    <!-- chart:score -->
    ...generated...
    <!-- /chart:score -->

Run with `make charts`.
"""

import json
import math
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCORE_DIR = ROOT / "score"
README = ROOT / "README.md"

SIZE_TOKEN = re.compile(r"^(.+?)[-_](E?\d+(?:\.\d+)?[BM])(?=[-_.]|$)", re.IGNORECASE)

# marker id -> (title, y-axis label, value getter, percent?)
CHARTS = {
    "score": ("Intelligence Score", "Score", lambda s: s.get("intelligence_score"), False),
    "density": ("Intelligence Density", "Score per B params", lambda s: s.get("intelligence_density"), False),
    "model_alone": ("Model alone", "Accuracy %", lambda s: s["components"].get("model_alone"), True),
    "with_web_search": ("With web search", "Accuracy %", lambda s: s["components"].get("with_web_search"), True),
    "hallucination_free": ("Hallucination-free", "%", lambda s: s["components"].get("hallucination_free"), True),
    "agentic": ("Agentic", "Cases passed %", lambda s: s["components"].get("agentic"), True),
}


def short_name(model: str) -> str:
    m = SIZE_TOKEN.match(model)
    return f"{m[1]} ({m[2].upper()})" if m else model


def nice_max(v: float) -> float:
    """Axis top on a 1/2/2.5/5 × 10ⁿ step, like niceScale in the app."""
    if v <= 0:
        return 1
    raw = v / 4
    mag = 10 ** math.floor(math.log10(raw))
    step = next(m * mag for m in (1, 2, 2.5, 5, 10) if m * mag >= raw)
    return step * 4


def fmt(v: float) -> str:
    return f"{v:.1f}".rstrip("0").rstrip(".")


def chart(scores: list[dict], title: str, axis: str, get, percent: bool) -> str:
    rows = [(s, get(s)) for s in scores if get(s) is not None]
    if not rows:
        return "_No scores yet._"
    rows.sort(key=lambda r: r[1], reverse=True)
    values = [v * 100 if percent else v for _, v in rows]
    labels = []
    for (s, _), v in zip(rows, values):
        name = short_name(s["model"]) + (" *" if s.get("thinking") else "")
        # The value goes in the label: Mermaid shrinks data labels on short
        # bars until they can't be read.
        value = f"{v:.0f}%" if percent else fmt(v)
        labels.append(json.dumps(f"{name} — {value}", ensure_ascii=False))
    thinking = any(s.get("thinking") for s, _ in rows)
    top = 100 if percent or title == "Intelligence Score" else nice_max(max(values))
    return "\n".join([
        "```mermaid",
        '%%{init: {"xyChart": {"showDataLabel": false, "xAxis": {"labelPadding": 16}}}}%%',
        "xychart-beta horizontal",
        f'    title "{title}"',
        f"    x-axis [{', '.join(labels)}]",
        f'    y-axis "{axis}" 0 --> {fmt(top)}',
        f"    bar [{', '.join(fmt(v) for v in values)}]",
        "```",
        *(["\\* thinking on"] if thinking else []),
    ])


def main() -> int:
    scores = []
    for f in sorted(SCORE_DIR.glob("*.json")):
        if f.name == "index.json":
            continue
        try:
            scores.append(json.loads(f.read_text()))
        except (OSError, json.JSONDecodeError) as e:
            print(f"skipped {f.name}: {e}", file=sys.stderr)

    text = README.read_text()
    for key, (title, axis, get, percent) in CHARTS.items():
        pattern = re.compile(rf"(<!-- chart:{key} -->\n).*?(<!-- /chart:{key} -->)", re.DOTALL)
        if not pattern.search(text):
            print(f"README.md has no <!-- chart:{key} --> marker, skipped", file=sys.stderr)
            continue
        body = chart(scores, title, axis, get, percent)
        text = pattern.sub(lambda m: m[1] + body + "\n" + m[2], text)

    README.write_text(text)
    print(f"README.md: {len(CHARTS)} charts from {len(scores)} score file(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
