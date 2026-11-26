"""Pick the flute-playable line out of a MusicXML score and reduce the document to it.

Selection order (recorded as line_origin):
  flute_part   an explicit flute/piccolo part (GM program 72/73 or part name)
  single_line  the only pitched part, already monophonic
  melody_part  a monophonic part whose name says melody/voice/violin/oboe/...
  piano_top    top voice of staff 1 of a keyboard/polyphonic part
  top_part     top voice of the first pitched part (fallback)
"""
from __future__ import annotations

import copy
import re
from dataclasses import dataclass

from lxml import etree

from . import musicxml as mx

FLUTE_NAME = re.compile(r"(?<![a-z])(flute|fl[oö]te|fl[uû]te|flauta|flauto|flautas|piccolo|ottavino|fl\.)", re.I)
MELODY_NAME = re.compile(r"(?<![a-z])(melod|voice|vocal|voix|stimme|soprano|lead|canto|singer|violin|violino|"
                         r"oboe|recorder|clarinet|trumpet|sax|whistle|tin whistle|fiddle|ocarina|solo)", re.I)
FLUTE_LO, FLUTE_HI = 59, 96          # B3 .. C7 (flute with B foot; C7 is the practical top)
SWEET_LO, SWEET_HI = 62, 93          # D4 .. A6 comfortable range


@dataclass
class LineChoice:
    pid: str
    origin: str
    top_voice: bool          # True when we had to reduce polyphony to the top voice


def choose_line(parts: list[mx.PartInfo]) -> LineChoice | None:
    pitched = [p for p in parts if len(p.pitched) >= 4]
    if not pitched:
        return None
    flutes = [p for p in pitched if (p.program in mx.FLUTE_PROGRAMS) or FLUTE_NAME.search(p.name or "")]
    if flutes:
        f = flutes[0]
        return LineChoice(f.pid, "flute_part", not f.is_monophonic)
    if len(pitched) == 1:
        p = pitched[0]
        return LineChoice(p.pid, "single_line" if p.is_monophonic else "piano_top", not p.is_monophonic)
    mel = [p for p in pitched if p.is_monophonic and MELODY_NAME.search(p.name or "")]
    if mel:
        return LineChoice(mel[0].pid, "melody_part", False)
    mono = [p for p in pitched if p.is_monophonic]
    if mono:
        # Highest-sounding monophonic part is usually the tune.
        best = max(mono, key=lambda p: sum(n.midi for n in p.pitched) / len(p.pitched))
        return LineChoice(best.pid, "melody_part", False)
    return LineChoice(pitched[0].pid, "top_part", True)


def _first_voice_of_staff1(measure: etree._Element) -> str | None:
    for n in measure.iterfind("note"):
        if (n.findtext("staff") or "1").strip() == "1" and n.find("chord") is None:
            return (n.findtext("voice") or "1").strip()
    return None


def _midi(note: etree._Element) -> int:
    pt = note.find("pitch")
    if pt is None:
        return -1
    try:
        return 12 * (int(pt.findtext("octave") or 4) + 1) + mx.STEP.get(pt.findtext("step") or "C", 0) + round(float(pt.findtext("alter") or 0))
    except ValueError:
        return -1


def reduce_to_line(root: etree._Element, choice: LineChoice) -> etree._Element:
    """Return a new document containing only the chosen part, reduced to one treble-clef voice."""
    doc = copy.deepcopy(root)
    pl = doc.find("part-list")
    if pl is not None:
        for el in list(pl):
            if el.tag == "part-group" or (el.tag == "score-part" and el.get("id") != choice.pid):
                pl.remove(el)
    for p in doc.findall("part"):
        if p.get("id") != choice.pid:
            doc.remove(p)
    part = doc.find("part")
    if part is None:
        raise ValueError("chosen part missing")
    voice_keep: str | None = None
    for m in part.iterfind("measure"):
        v = _first_voice_of_staff1(m)
        if v is not None:
            voice_keep = v
        seen_backup = False
        children = list(m)
        i = 0
        while i < len(children):
            el = children[i]
            tag = el.tag
            if tag == "backup":
                seen_backup = True
                m.remove(el)
            elif tag == "forward":
                fv = (el.findtext("voice") or voice_keep or "1").strip()
                fs = (el.findtext("staff") or "1").strip()
                if fv != (voice_keep or "1") or fs != "1":
                    m.remove(el)
            elif tag == "note":
                staff = (el.findtext("staff") or "1").strip()
                voice = (el.findtext("voice") or "1").strip()
                if staff != "1" or (voice_keep is not None and voice != voice_keep):
                    m.remove(el)
                else:
                    # collapse chord: this note + following <chord/> notes -> keep highest pitch
                    group = [el]
                    j = i + 1
                    while j < len(children) and children[j].tag == "note" and children[j].find("chord") is not None:
                        group.append(children[j])
                        j += 1
                    if len(group) > 1:
                        keep = max(group, key=_midi)
                        for g in group:
                            if g is not keep:
                                m.remove(g)
                        ch = keep.find("chord")
                        if ch is not None:
                            keep.remove(ch)
                        i = j - 1
            elif tag == "direction":
                ds = (el.findtext("staff") or "1").strip()
                if seen_backup or ds != "1":
                    m.remove(el)
                else:
                    for sub in el.findall("staff"):
                        el.remove(sub)
            elif tag == "harmony" and seen_backup:
                m.remove(el)
            elif tag == "attributes":
                for st in el.findall("staves"):
                    el.remove(st)
                for ps in el.findall("part-symbol"):
                    el.remove(ps)
                for clef in el.findall("clef"):
                    num = clef.get("number")
                    if num not in (None, "1"):
                        el.remove(clef)
                        continue
                    for c in list(clef):
                        el_tag = c.tag
                        if el_tag == "sign":
                            c.text = "G"
                        elif el_tag == "line":
                            c.text = "2"
                        elif el_tag == "clef-octave-change":
                            clef.remove(c)
                    if clef.find("line") is None:
                        etree.SubElement(clef, "line").text = "2"
                    if "number" in clef.attrib:
                        del clef.attrib["number"]
                for key in el.findall("key"):
                    if key.get("number") not in (None, "1"):
                        el.remove(key)
                    elif "number" in key.attrib:
                        del key.attrib["number"]
                for sd in el.findall("staff-details"):
                    if sd.get("number") not in (None, "1"):
                        el.remove(sd)
            i += 1
        # drop staff tags left on remaining notes
        for n in m.iterfind("note"):
            for s in n.findall("staff"):
                n.remove(s)
    mx.ensure_clef(doc)
    return doc


def transpose_info(part_el: etree._Element) -> int:
    """Semitones from written to sounding pitch for a transposing part (0 if none)."""
    t = part_el.find(".//attributes/transpose")
    if t is None:
        return 0
    try:
        return int(t.findtext("chromatic") or 0) + 12 * int(t.findtext("octave-change") or 0)
    except ValueError:
        return 0


def best_octave_shift(pitches: list[int]) -> int:
    """Octaves to add so the line sits on the flute: fewest out-of-range notes, then most in the sweet range."""
    if not pitches:
        return 0
    best, best_key = 0, None
    for k in range(-3, 4):
        sh = [p + 12 * k for p in pitches]
        out = sum(1 for p in sh if p < FLUTE_LO or p > FLUTE_HI)
        unsweet = sum(1 for p in sh if p < SWEET_LO or p > SWEET_HI)
        key = (out, unsweet, abs(k))
        if best_key is None or key < best_key:
            best, best_key = k, key
    return best


def shift_octaves(doc: etree._Element, k: int) -> None:
    if not k:
        return
    for o in doc.iter("octave"):
        if o.getparent() is not None and o.getparent().tag == "pitch":
            try:
                o.text = str(int(o.text) + k)
            except (TypeError, ValueError):
                pass
