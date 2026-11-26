"""Convert parsed WFG basic chart rows (key images) into app fingering data keyed by MIDI number."""
import json
import re
import sys
from pathlib import Path

rows = json.loads(Path(sys.argv[1]).read_text())
NOTE = {"C": 0, "C#": 1, "Db": 1, "D": 2, "D#": 3, "Eb": 3, "E": 4, "F": 5, "F#": 6, "Gb": 6, "G": 7, "G#": 8,
        "Ab": 8, "A": 9, "A#": 10, "Bb": 10, "B": 11}


def midi_of(alt: str) -> int:
    m = re.match(r"([A-G][#b]?)(\d)", alt)
    name, reg = m.group(1), int(m.group(2))
    octave = reg + 3
    return 12 * (octave + 1) + NOTE[name]


def keys_of(imgs: list[str]) -> list[str]:
    keys, left, right = [], ["L1", "L2", "L3"], ["R1", "R2", "R3"]
    li = ri = 0
    side = "L"
    for k in imgs:
        if k == "p":
            side = "R"
        elif k == "flltb":
            keys.append("LT")
        elif k == "flltbb":
            keys.append("LTb")
        elif k in ("c", "o"):
            if side == "L":
                if k == "c":
                    keys.append(left[li])
                li += 1
            else:
                if k == "c":
                    keys.append(right[ri])
                ri += 1
        elif k == "flab":
            keys.append("Gs")
        elif k == "bsliver":
            keys.append("T1" if ri == 1 else "T2")
        elif k == "flbb":
            keys.append("RBb")
        elif k == "fleb":
            keys.append("Ds")
        elif k == "flc":
            keys.append("C")
        elif k == "fldb":
            keys.append("Cs")
        elif k == "flb":
            keys.append("B")
        elif k == "flgizmo":
            keys.append("Gz")
        else:
            raise SystemExit(f"unknown key image {k}")
    return keys


out: dict[int, dict] = {}
for r in rows:
    midi = midi_of(r["note"])
    keys = keys_of(r["keys"])
    desc = r["desc"].replace(" .", ".").replace("  ", " ")
    e = out.setdefault(midi, {"midi": midi, "primary": None, "alternates": []})
    is_basic = desc.lower().startswith("basic")
    if e["primary"] is None and is_basic and "B-foot" not in desc:
        e["primary"] = keys
    else:
        e["alternates"].append({"keys": keys, "note": desc})
for e in out.values():
    if e["primary"] is None and e["alternates"]:
        e["primary"] = e["alternates"].pop(0)["keys"]
data = {"source": "The Woodwind Fingering Guide — Basic Fingering Chart for Flute and Piccolo, © 1998–2005 Timothy Reichard (wfg.woodwind.org)",
        "keys": {"LT": "Left thumb (B key)", "LTb": "Left thumb on B♭ lever", "L1": "Left index", "L2": "Left middle",
                 "L3": "Left ring", "Gs": "Left pinky G♯ key", "R1": "Right index", "R2": "Right middle", "R3": "Right ring",
                 "T1": "1st trill key (D)", "T2": "2nd trill key (D♯)", "RBb": "Right-hand B♭ side lever",
                 "Ds": "Right pinky E♭ key", "Cs": "Right pinky C♯ roller", "C": "Right pinky low C roller",
                 "B": "Right pinky low B key", "Gz": "Gizmo key (B-foot)"},
        "notes": [out[k] for k in sorted(out)]}
Path(sys.argv[2]).write_text(json.dumps(data, indent=1, ensure_ascii=False))
for e in data["notes"]:
    print(e["midi"], " ".join(e["primary"]), "|", "; ".join(" ".join(a["keys"]) + f" ({a['note'][:30]})" for a in e["alternates"]))
