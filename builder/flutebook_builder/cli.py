"""Single-file conversions used by the app (imports and PDF conversion). Writes one JSON result file.

  python -m flutebook_builder.cli convert <file.(musicxml|xml|mxl|abc|mei|krn)> --out result.json
  python -m flutebook_builder.cli omr <file.pdf|png> --out result.json

Result: {"title", "composer", "mei", "accomp_midi_b64", "line_origin", "key", "meter", ..., "flagged_measures"}
or {"error": "..."}.
"""
from __future__ import annotations

import argparse
import base64
import json
import os
import subprocess
import sys
import tempfile
import zlib
from fractions import Fraction
from pathlib import Path

from . import crashguard
from . import musicxml as mx

ROOT = Path(__file__).resolve().parents[1]
AUDIVERIS = ROOT.parent / "tools" / "Audiveris.app" / "Contents" / "MacOS" / "Audiveris"


def _titles(xml: bytes, fallback: str) -> tuple[str, str]:
    root = mx.parse(xml)
    title = ""
    for path in ("work/work-title", "movement-title"):
        el = root.find(path)
        if el is not None and (el.text or "").strip():
            title = el.text.strip()
            break
    if not title:
        for el in root.iter("credit-words"):
            t = (el.text or "").strip()
            if len(t) > 2:
                title = t
                break
    composer = ""
    for el in root.iter("creator"):
        if el.get("type") in (None, "composer") and (el.text or "").strip():
            composer = el.text.strip()
            break
    return title or fallback, composer


def flagged_measures(xml: bytes) -> list[str]:
    """Measures whose notated length doesn't match the time signature (a typical OMR error)."""
    root = mx.parse(xml)
    part = root.find("part")
    if part is None:
        return []
    divisions, beats, beat_type = 1, 4, 4
    out = []
    measures = part.findall("measure")
    for i, m in enumerate(measures):
        a = m.find("attributes")
        if a is not None:
            if a.findtext("divisions"):
                divisions = int(float(a.findtext("divisions")))
            t = a.find("time")
            if t is not None and t.findtext("beats") and t.findtext("beat-type"):
                try:
                    beats, beat_type = int(t.findtext("beats").split("+")[0]), int(t.findtext("beat-type"))
                except ValueError:
                    pass
        pos = best = 0
        for el in m:
            if el.tag == "note":
                if el.find("chord") is not None or el.find("grace") is not None:
                    continue
                pos += int(float(el.findtext("duration") or 0))
            elif el.tag == "backup":
                pos -= int(float(el.findtext("duration") or 0))
            elif el.tag == "forward":
                pos += int(float(el.findtext("duration") or 0))
            best = max(best, pos)
        expected = Fraction(beats * 4, beat_type) * divisions
        if best and Fraction(best) != expected and i not in (0, len(measures) - 1) and m.get("implicit") != "yes":
            out.append(m.get("number", str(i + 1)))
    return out


def _result(xml: bytes, fallback_title: str, flag: bool = False) -> dict:
    from .process import process_musicxml
    res = process_musicxml(xml)
    if not res.ok:
        return {"error": res.error or "no playable line found"}
    title, composer = _titles(xml, fallback_title)
    out = res.meta()
    out.update(title=title, composer=composer, mei=zlib.decompress(res.mei_z).decode("utf-8"),
               accomp_midi_b64=base64.b64encode(zlib.decompress(res.accomp_midi_z)).decode() if res.accomp_midi_z else None)
    if flag:
        out["flagged_measures"] = flagged_measures(xml)
    return out


def convert(path: Path) -> dict:
    ext = path.suffix.lower()
    data = path.read_bytes()
    if ext == ".mxl":
        return _result(mx.read_mxl(data), path.stem)
    if ext in (".musicxml", ".xml"):
        return _result(data, path.stem)
    if ext == ".abc":
        from abc_xml_converter import abc2xml
        import contextlib
        import io
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            xs = abc2xml.getXmlScores(data.decode("utf-8", "replace"))
        if not xs:
            return {"error": "couldn't read this ABC file"}
        return _result(xs[0].encode("utf-8"), path.stem)
    if ext in (".mei", ".krn"):
        import verovio
        verovio.enableLog(False)
        tk = verovio.toolkit()
        if not tk.loadData(data.decode("utf-8", "replace")):
            return {"error": "couldn't read this file"}
        return {"title": path.stem, "composer": "", "mei": tk.getMEI(), "accomp_midi_b64": None, "line_origin": "import"}
    return {"error": f"{ext} files aren't supported yet"}


def omr(path: Path) -> dict:
    if not AUDIVERIS.exists():
        return {"error": "Audiveris isn't installed (tools/Audiveris.app)"}
    with tempfile.TemporaryDirectory(prefix="fb-omr-") as tmp:
        env = dict(os.environ, JAVA_TOOL_OPTIONS="-Djava.awt.headless=true -Dapple.awt.UIElement=true")
        subprocess.run([str(AUDIVERIS), "-batch", "-export", "-output", tmp, str(path)],
                       capture_output=True, timeout=3600, env=env)
        found = sorted(Path(tmp).rglob("*.mxl"))
        if not found:
            return {"error": "no music could be read from this PDF"}
        # one result per movement (Audiveris writes <name>.mvt1.mxl, .mvt2.mxl, ... for multi-movement books)
        results = []
        for i, f in enumerate(found):
            r = _result(mx.read_mxl(f.read_bytes()), path.stem, flag=True)
            if r.get("mei"):
                r["movement"] = i + 1
                results.append(r)
        if not results:
            return {"error": "no playable line could be read from this PDF"}
        first = results[0]
        if len(results) > 1:
            first["more"] = results[1:]
        return first


def main(argv: list[str] | None = None) -> int:
    crashguard.install()
    ap = argparse.ArgumentParser()
    ap.add_argument("verb", choices=["convert", "omr"])
    ap.add_argument("path")
    ap.add_argument("--out", required=True)
    a = ap.parse_args(argv)
    try:
        r = convert(Path(a.path)) if a.verb == "convert" else omr(Path(a.path))
    except Exception as e:  # noqa: BLE001 - report every failure to the app as a message
        r = {"error": f"{type(e).__name__}: {e}"}
    Path(a.out).write_text(json.dumps(r))
    return 0


if __name__ == "__main__":
    sys.exit(main())
