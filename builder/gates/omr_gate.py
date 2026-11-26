"""Phase 0 gate 1: OMR accuracy on single-line music with known ground truth.

Pipeline per case: ground-truth MusicXML -> Verovio SVG pages -> WebKit PNG (300 dpi)
[-> optional scan degradation] -> Audiveris -> MusicXML -> note sequence -> edit-distance accuracy.

Usage: uv run python gates/omr_gate.py session 20 [--degrade]
"""
from __future__ import annotations

import contextlib
import csv
import io
import json
import random
import shutil
import subprocess
import sys
import time
from pathlib import Path

import verovio

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from flutebook_builder import musicxml as mx  # noqa: E402
from flutebook_builder.abc import build_abc  # noqa: E402

verovio.enableLog(False)
TOOLS = ROOT.parent / "tools"
AUDIVERIS = TOOLS / "Audiveris.app" / "Contents" / "MacOS" / "Audiveris"
SVGRENDER = TOOLS / "svgrender" / "svgrender"
WORK = ROOT / "data" / "work" / "omr_gate"
csv.field_size_limit(10**9)


def levenshtein(a: list, b: list) -> int:
    prev = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        cur = [i] + [0] * len(b)
        for j, y in enumerate(b, 1):
            cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (x != y))
        prev = cur
    return prev[-1]


def render_pages(xml: bytes, outdir: Path) -> list[Path]:
    tk = verovio.toolkit()
    tk.setOptions({"pageWidth": 2100, "pageHeight": 2970, "scale": 45, "header": "none", "footer": "none",
                   "pageMarginLeft": 100, "pageMarginRight": 100, "pageMarginTop": 100, "pageMarginBottom": 100})
    tk.loadData(xml.decode("utf-8"))
    pngs = []
    for p in range(1, tk.getPageCount() + 1):
        svg = outdir / f"page{p}.svg"
        svg.write_text(tk.renderToSVG(p))
        png = outdir / f"page{p}.png"
        subprocess.run([str(SVGRENDER), str(svg), str(png), "300"], check=True, capture_output=True, timeout=60)
        pngs.append(png)
    return pngs


def degrade(png: Path) -> None:
    """Approximate an old scan: slight rotation, blur, noise, contrast loss."""
    subprocess.run(["magick", str(png), "-colorspace", "Gray", "-rotate", "0.6", "-blur", "0x0.8",
                    "-attenuate", "0.35", "+noise", "Gaussian", "-level", "8%,92%", "-background", "white",
                    "-flatten", str(png)], check=True, capture_output=True, timeout=120)


def run_audiveris(png: Path, outdir: Path) -> bytes | None:
    import os
    env = dict(os.environ, JAVA_TOOL_OPTIONS="-Djava.awt.headless=true -Dapple.awt.UIElement=true")
    subprocess.run([str(AUDIVERIS), "-batch", "-export", "-output", str(outdir), str(png)],
                   capture_output=True, timeout=600, env=env)
    found = sorted(outdir.rglob(f"{png.stem}*.mxl"))
    return mx.read_mxl(found[0].read_bytes()) if found else None


def best_part_seq(xml: bytes) -> list[tuple[int, float]]:
    parts = mx.parts(mx.parse(xml))
    seqs = [mx.melody_sequence(p) for p in parts]
    return max(seqs, key=len) if seqs else []


def evaluate(name: str, gt_xml: bytes, degrade_scan: bool) -> dict:
    case = WORK / "".join(c if c.isalnum() else "_" for c in name)[:60]
    shutil.rmtree(case, ignore_errors=True)
    case.mkdir(parents=True)
    root = mx.parse(gt_xml)
    mx.ensure_clef(root)
    gt_xml = mx.tostring(root)
    gt = best_part_seq(gt_xml)
    t0 = time.time()
    got: list[tuple[int, float]] = []
    pngs = render_pages(gt_xml, case)
    for png in pngs:
        if degrade_scan:
            degrade(png)
        out = run_audiveris(png, case / "out")
        if out:
            got += best_part_seq(out)
    pitch_err = levenshtein([m for m, _ in gt], [m for m, _ in got])
    full_err = levenshtein([(m, round(d, 3)) for m, d in gt], [(m, round(d, 3)) for m, d in got])
    return {"name": name, "pages": len(pngs), "gt_notes": len(gt), "omr_notes": len(got),
            "pitch_acc": round(1 - pitch_err / max(1, len(gt)), 4),
            "note_acc": round(1 - full_err / max(1, len(gt)), 4), "secs": round(time.time() - t0, 1)}


def session_cases(n: int) -> list[tuple[str, bytes]]:
    from abc_xml_converter import abc2xml
    rows = list(csv.DictReader(open(ROOT / "data/raw/thesession/tunes.csv", encoding="utf-8")))
    random.seed(7)
    out = []
    for r in random.sample(rows, n):
        abc = build_abc(r["name"], r["meter"], r["mode"], r["abc"], r["type"])
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            xs = abc2xml.getXmlScores(abc)
        if xs:
            out.append((f"session_{r['setting_id']}_{r['name']}", xs[0].encode("utf-8")))
    return out


def pdmx_cases(n: int) -> list[tuple[str, bytes]]:
    listing = WORK.parent / "pdmx_flute_cases"
    files = sorted(listing.glob("*.musicxml"))
    random.seed(11)
    return [(f"pdmx_{f.stem}", f.read_bytes()) for f in random.sample(files, min(n, len(files)))]


if __name__ == "__main__":
    src, n = sys.argv[1], int(sys.argv[2])
    deg = "--degrade" in sys.argv
    cases = {"session": session_cases, "pdmx": pdmx_cases}[src](n)
    results = []
    for name, xml in cases:
        try:
            r = evaluate(name, xml, deg)
        except Exception as e:  # keep going; report
            r = {"name": name, "error": repr(e)[:200]}
        results.append(r)
        print(json.dumps(r), flush=True)
    ok = [r for r in results if "note_acc" in r]
    if ok:
        tot = sum(r["gt_notes"] for r in ok)
        wp = sum(r["pitch_acc"] * r["gt_notes"] for r in ok) / tot
        wn = sum(r["note_acc"] * r["gt_notes"] for r in ok) / tot
        print(f"SUMMARY {src} degrade={deg}: {len(ok)}/{len(results)} cases, notes={tot}, "
              f"weighted pitch acc={wp:.3f}, pitch+rhythm acc={wn:.3f}")
