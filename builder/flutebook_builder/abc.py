"""Helpers for The Session's ABC settings (body only; headers synthesised from CSV columns)."""
from __future__ import annotations

import re

_MODE_MAP = {
    "major": "", "minor": "m", "dorian": "dor", "mixolydian": "mix",
    "aeolian": "m", "phrygian": "phr", "lydian": "lyd", "locrian": "loc", "ionian": "",
}
_MODE_RE = re.compile(r"^([A-G])([b#]?)\s*([A-Za-z]+)$")

# The Session's default unit note length per tune type (L: header). Everything is 1/8
# except a few types written in quarter/half notes on the site.
_DEFAULT_L = {"three-two": "1/8", "mazurka": "1/8", "waltz": "1/8"}


def key_header(mode: str) -> str:
    """'Edorian' -> 'Edor', 'Gmajor' -> 'G', 'Bminor' -> 'Bm'."""
    m = _MODE_RE.match((mode or "").strip())
    if not m:
        return "C"
    tonic, acc, name = m.groups()
    suffix = _MODE_MAP.get(name.lower(), "")
    return f"{tonic}{acc}{suffix}"


def build_abc(name: str, meter: str, mode: str, body: str, tune_type: str = "", composer: str = "") -> str:
    lines = ["X:1", f"T:{name}"]
    if composer:
        lines.append(f"C:{composer}")
    lines.append(f"M:{meter or '4/4'}")
    lines.append(f"L:{_DEFAULT_L.get(tune_type, '1/8')}")
    lines.append(f"K:{key_header(mode)}")
    body = (body or "").replace("\r\n", "\n").replace("\r", "\n")
    # Drop stray header-looking lines some settings carry (e.g. a second K: is legal ABC, keep it).
    return "\n".join(lines) + "\n" + body.strip() + "\n"
