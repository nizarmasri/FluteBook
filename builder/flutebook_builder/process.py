"""Per-item processing: MusicXML -> flute line -> Verovio MEI (+ accompaniment MIDI) + analysis.

Runs inside crash-isolated worker processes (see pool.py): Verovio is native code and can crash.
"""
from __future__ import annotations

import base64
import json
import math
import statistics
import zlib
from dataclasses import asdict, dataclass, field

import verovio

from . import extract
from . import musicxml as mx

verovio.enableLog(False)

FIFTHS_MAJOR = ["Cb", "Gb", "Db", "Ab", "Eb", "Bb", "F", "C", "G", "D", "A", "E", "B", "F#", "C#"]
FIFTHS_MINOR = ["Ab", "Eb", "Bb", "F", "C", "G", "D", "A", "E", "B", "F#", "C#", "G#", "D#", "A#"]

VRV_OPTS = {"inputFrom": "musicxml", "transposeToSoundingPitch": True, "breaks": "auto",
            "pageWidth": 2100, "pageHeight": 2970, "scale": 40, "adjustPageHeight": False}


@dataclass
class Result:
    ok: bool
    error: str = ""
    line_origin: str = ""
    octave_shift: int = 0
    n_parts: int = 0
    part_names: list[str] = field(default_factory=list)
    key: str = ""
    fifths: int = 0
    mode: str = ""
    meter: str = ""
    tempo_bpm: float = 0.0
    tempo_from_score: bool = False
    bars: int = 0
    seconds: float = 0.0
    notes: int = 0
    lo: int = 0
    hi: int = 0
    out_of_range: int = 0
    accidental_ratio: float = 0.0
    max_leap: int = 0
    mean_leap: float = 0.0
    nps: float = 0.0
    has_tuplets: bool = False
    has_grace: bool = False
    has_lyrics: bool = False
    difficulty_raw: float = 0.0
    fingerprint: str = ""
    pages: int = 0
    mei_z: bytes = b""
    accomp_midi_z: bytes = b""

    def meta(self) -> dict:
        d = asdict(self)
        d.pop("mei_z")
        d.pop("accomp_midi_z")
        return d


_MODE_DEGREE = {"major": 0, "ionian": 0, "dorian": 1, "phrygian": 2, "lydian": 3, "mixolydian": 4,
                "minor": 5, "aeolian": 5, "locrian": 6}
_SHARP_ORDER = "FCGDAEB"


def _major_scale(fifths: int) -> list[str]:
    """Spelled major scale for a key signature, e.g. 2 -> D E F# G A B C#."""
    fifths = max(-7, min(7, fifths))
    tonic = FIFTHS_MAJOR[fifths + 7]
    letters = "CDEFGAB"
    start = letters.index(tonic[0])
    sharps = set(_SHARP_ORDER[:fifths]) if fifths > 0 else set()
    flats = set(_SHARP_ORDER[::-1][:-fifths]) if fifths < 0 else set()
    out = []
    for i in range(7):
        L = letters[(start + i) % 7]
        out.append(L + ("#" if L in sharps else "b" if L in flats else ""))
    return out


def key_name(fifths: int, mode: str) -> str:
    mode = (mode or "major").lower().strip()
    deg = _MODE_DEGREE.get(mode, 0)
    tonic = _major_scale(fifths)[deg]
    label = {"major": "major", "ionian": "major", "minor": "minor", "aeolian": "minor"}.get(mode, mode)
    return f"{tonic} {label}"


def _first_text(root, path: str) -> str:
    el = root.find(path)
    return (el.text or "").strip() if el is not None and el.text else ""


def _tempo(root) -> tuple[float, bool]:
    for s in root.iter("sound"):
        t = s.get("tempo")
        if t:
            try:
                v = float(t)
                if 20 <= v <= 400:
                    return v, True
            except ValueError:
                pass
    for mtr in root.iter("metronome"):
        pm = mtr.findtext("per-minute")
        unit = mtr.findtext("beat-unit") or "quarter"
        try:
            v = float((pm or "").split()[0])
        except (ValueError, IndexError):
            continue
        factor = {"half": 2.0, "eighth": 0.5, "16th": 0.25, "whole": 4.0}.get(unit, 1.0)
        if mtr.find("beat-unit-dot") is not None:
            factor *= 1.5
        q = v * factor
        if 20 <= q <= 400:
            return q, True
    return 0.0, False


def default_tempo(meter: str) -> float:
    """Reasonable practice tempo (quarter notes per minute) when the score has none."""
    if meter in ("6/8", "9/8", "12/8"):
        return 150.0   # dotted quarter ~100
    if meter in ("3/8",):
        return 120.0
    if meter in ("2/2", "4/2"):
        return 160.0
    return 96.0


def _render_check(mei: str) -> tuple[int, list]:
    tk = verovio.toolkit()
    tk.setOptions({"pageWidth": 2100, "pageHeight": 2970, "scale": 40})
    if not tk.loadData(mei):
        raise ValueError("MEI reload failed")
    pages = tk.getPageCount()
    svg = tk.renderToSVG(1)
    if "<svg" not in svg:
        raise ValueError("SVG render failed")
    tm = tk.renderToTimemap({"includeMeasures": True})
    tm = json.loads(tm) if isinstance(tm, str) else tm
    return pages, tm


def process_musicxml(xml: bytes, tempo_hint: float = 0.0) -> Result:
    root = mx.parse(xml)
    if root is None or root.tag not in ("score-partwise",):
        if root is not None and root.tag == "score-timewise":
            return Result(False, "timewise MusicXML not supported")
        return Result(False, "not partwise MusicXML")
    parts = mx.parts(root)
    pitched = [p for p in parts if p.pitched]
    choice = extract.choose_line(parts)
    if choice is None:
        return Result(False, "no pitched line")
    full_doc = root
    line_doc = extract.reduce_to_line(root, choice)
    line_part = mx.parts(line_doc)[0]
    trans = extract.transpose_info(line_doc.find("part"))
    seq = mx.melody_sequence(line_part)
    if len(seq) < 4:
        return Result(False, "too few notes")
    concert = [m + trans for m, _ in seq]
    k = extract.best_octave_shift(concert)
    extract.shift_octaves(line_doc, k)
    concert = [m + 12 * k for m in concert]

    # --- Verovio: MusicXML -> MEI (sounding pitch), then reload MEI to validate render + timemap ---
    tk = verovio.toolkit()
    tk.setOptions(VRV_OPTS)
    if not tk.loadData(mx.tostring(line_doc).decode("utf-8")):
        return Result(False, "verovio load failed")
    mei = tk.getMEI({})
    pages, tm = _render_check(mei)
    onsets = [e for e in tm if e.get("on")]
    if not onsets:
        return Result(False, "no notes in timemap")
    stamps = [e["tstamp"] for e in tm]
    if any(b < a for a, b in zip(stamps, stamps[1:])):
        return Result(False, "non-monotonic timemap")
    measures = sum(1 for e in tm if e.get("measureOn"))

    # --- accompaniment: everything except the chosen part (or the whole piano part for piano_top) ---
    accomp = b""
    if len(pitched) > 1 or choice.origin in ("piano_top", "top_part"):
        acc_doc = full_doc
        if len(pitched) > 1 and choice.origin not in ("piano_top", "top_part"):
            import copy
            acc_doc = copy.deepcopy(full_doc)
            pl = acc_doc.find("part-list")
            for sp in list(pl if pl is not None else []):
                if sp.tag == "score-part" and sp.get("id") == choice.pid:
                    pl.remove(sp)
            for p in acc_doc.findall("part"):
                if p.get("id") == choice.pid:
                    acc_doc.remove(p)
        tk2 = verovio.toolkit()
        tk2.setOptions({"inputFrom": "musicxml", "transposeToSoundingPitch": True, "breaks": "none"})
        if tk2.loadData(mx.tostring(acc_doc).decode("utf-8")):
            b64 = tk2.renderToMIDI()
            if b64:
                accomp = zlib.compress(base64.b64decode(b64), 9)

    # --- analysis ---
    fifths_txt = _first_text(line_doc, ".//attributes/key/fifths")
    mode = _first_text(line_doc, ".//attributes/key/mode") or "major"
    try:
        fifths = int(fifths_txt) if fifths_txt else 0
    except ValueError:
        fifths = 0
    beats, btype = _first_text(line_doc, ".//attributes/time/beats"), _first_text(line_doc, ".//attributes/time/beat-type")
    meter = f"{beats}/{btype}" if beats and btype else ""
    tempo, from_score = _tempo(full_doc)
    if not from_score:
        tempo = tempo_hint or default_tempo(meter)
    total_q = sum(d for _, d in seq) or 1.0
    seconds = total_q * 60.0 / tempo
    leaps = [abs(b - a) for a, b in zip(concert, concert[1:])]
    alters = sum(1 for n in line_doc.iter("accidental") if n.getparent() is not None and n.getparent().tag == "note")
    nps = len(seq) / seconds if seconds > 0 else 0.0
    lo, hi = min(concert), max(concert)
    oor = sum(1 for p in concert if p < extract.FLUTE_LO or p > extract.FLUTE_HI)
    has_tuplets = line_doc.find(".//time-modification") is not None
    has_grace = line_doc.find(".//note/grace") is not None
    has_lyrics = line_doc.find(".//note/lyric") is not None
    raw = (min(nps, 12) * 0.55 + max(0, hi - 88) * 0.25 + max(0, 64 - lo) * 0.15 + abs(fifths) * 0.35
           + (alters / max(1, len(seq))) * 4 + (statistics.mean(leaps) if leaps else 0) * 0.12
           + (max(leaps) if leaps else 0) * 0.04 + (0.6 if has_tuplets else 0) + (0.3 if has_grace else 0))
    ints = [b - a for a, b in zip(concert[:25], concert[1:25])]
    return Result(
        True, line_origin=choice.origin, octave_shift=k, n_parts=len(pitched),
        part_names=[p.name for p in pitched][:8], key=key_name(fifths, mode), fifths=fifths, mode=mode,
        meter=meter, tempo_bpm=round(tempo, 1), tempo_from_score=from_score, bars=measures,
        seconds=round(seconds, 1), notes=len(seq), lo=lo, hi=hi, out_of_range=oor,
        accidental_ratio=round(alters / max(1, len(seq)), 3), max_leap=max(leaps) if leaps else 0,
        mean_leap=round(statistics.mean(leaps), 2) if leaps else 0.0, nps=round(nps, 2),
        has_tuplets=has_tuplets, has_grace=has_grace, has_lyrics=has_lyrics, difficulty_raw=round(raw, 3),
        fingerprint=",".join(map(str, ints)), pages=pages, mei_z=zlib.compress(mei.encode("utf-8"), 9),
        accomp_midi_z=accomp,
    )
