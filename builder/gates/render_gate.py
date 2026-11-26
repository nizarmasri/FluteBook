"""Phase 0 gate 3: push random items from each source through pinned Verovio and record failures.

Usage: uv run python gates/render_gate.py session [N]
       uv run python gates/render_gate.py pdmx [N]   (needs data/raw/mxl.tar.gz + PDMX.csv)
"""
from __future__ import annotations

import csv
import json
import random
import sys
import time
from pathlib import Path

import verovio

verovio.enableLog(False)

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from flutebook_builder.abc import build_abc  # noqa: E402

RAW = Path(__file__).resolve().parents[1] / "data" / "raw"
csv.field_size_limit(10**9)


def check(tk: verovio.toolkit, data: str | bytes, fmt: str) -> dict:
    t0 = time.perf_counter()
    tk.setOptions({"inputFrom": fmt, "breaks": "auto", "pageWidth": 2100, "pageHeight": 2970,
                   "scale": 40, "adjustPageHeight": True, "svgViewBox": True})
    ok = tk.loadZipDataBuffer(data) if isinstance(data, bytes) else tk.loadData(data)
    if not ok:
        return {"ok": False, "stage": "load", "log": tk.getLog()[:300]}
    pages = tk.getPageCount()
    svg = tk.renderToSVG(1)
    tm = tk.renderToTimemap({"includeMeasures": True})
    tm = json.loads(tm) if isinstance(tm, str) else tm
    notes_on = sum(len(e.get("on", [])) for e in tm)
    stamps = [e["tstamp"] for e in tm]
    mono = all(b >= a for a, b in zip(stamps, stamps[1:]))
    dt = (time.perf_counter() - t0) * 1000
    good = pages > 0 and "<svg" in svg and notes_on > 0 and mono
    return {"ok": good, "stage": "render" if not good else "", "pages": pages, "notes": notes_on,
            "ms": round(dt, 1), "monotonic": mono, "log": (tk.getLog() or "")[:200]}


def gate_session(n: int) -> None:
    rows = list(csv.DictReader(open(RAW / "thesession" / "tunes.csv", encoding="utf-8")))
    random.seed(42)
    sample = random.sample(rows, n)
    tk = verovio.toolkit()
    res = []
    for r in sample:
        abc = build_abc(r["name"], r["meter"], r["mode"], r["abc"], r["type"])
        out = check(tk, abc, "abc")
        out["id"] = r["setting_id"]
        out["name"] = r["name"]
        res.append(out)
    report(res, "session")


def report(res: list[dict], label: str) -> None:
    fails = [r for r in res if not r["ok"]]
    ms = sorted(r.get("ms", 0) for r in res if r["ok"])
    print(f"[{label}] {len(res)} items, {len(fails)} failures ({100*len(fails)/len(res):.1f}%), "
          f"median {ms[len(ms)//2] if ms else 0} ms, p95 {ms[int(len(ms)*.95)] if ms else 0} ms")
    for f in fails[:15]:
        print("  FAIL", f.get("id"), f.get("name", "")[:40], f.get("stage"), f.get("log", "").replace("\n", " ")[:160])


if __name__ == "__main__":
    which = sys.argv[1]
    n = int(sys.argv[2]) if len(sys.argv) > 2 else 50
    {"session": gate_session}[which](n)
