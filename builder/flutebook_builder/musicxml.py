"""Lightweight MusicXML utilities (lxml): normalisation, note extraction, part selection."""
from __future__ import annotations

import io
import zipfile
from dataclasses import dataclass, field

from lxml import etree

STEP = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}
FLUTE_PROGRAMS = {72, 73}  # 0-based GM: piccolo, flute
_PARSER = etree.XMLParser(resolve_entities=False, no_network=True, huge_tree=True, recover=True)


def read_mxl(data: bytes) -> bytes:
    """Return the root MusicXML document from a compressed .mxl (zip) payload."""
    z = zipfile.ZipFile(io.BytesIO(data))
    root_path = None
    if "META-INF/container.xml" in z.namelist():
        c = etree.fromstring(z.read("META-INF/container.xml"), _PARSER)
        rf = c.find(".//{*}rootfile")
        if rf is not None:
            root_path = rf.get("full-path")
    if not root_path:
        root_path = next(n for n in z.namelist() if not n.startswith("META-INF") and n.endswith((".xml", ".musicxml")))
    return z.read(root_path)


def parse(xml: bytes | str) -> etree._Element:
    if isinstance(xml, str):
        xml = xml.encode("utf-8")
    return etree.fromstring(xml, _PARSER)


def tostring(root: etree._Element) -> bytes:
    return etree.tostring(root, xml_declaration=True, encoding="UTF-8")


@dataclass
class Note:
    midi: int | None          # None for rests
    dur_q: float              # duration in quarter notes
    measure: int
    voice: str = "1"
    staff: str = "1"
    chord: bool = False
    grace: bool = False
    tie_stop: bool = False


@dataclass
class PartInfo:
    pid: str
    name: str
    program: int | None
    staves: int
    notes: list[Note] = field(default_factory=list)

    @property
    def pitched(self) -> list[Note]:
        return [n for n in self.notes if n.midi is not None and not n.grace]

    @property
    def is_monophonic(self) -> bool:
        voices = {n.voice for n in self.notes if n.midi is not None}
        return self.staves == 1 and not any(n.chord for n in self.notes) and len(voices) <= 1

    @property
    def range(self) -> tuple[int, int] | None:
        p = [n.midi for n in self.pitched]
        return (min(p), max(p)) if p else None


def parts(root: etree._Element) -> list[PartInfo]:
    info: dict[str, PartInfo] = {}
    for sp in root.iterfind("part-list/score-part"):
        pid = sp.get("id")
        prog = sp.findtext("midi-instrument/midi-program")
        info[pid] = PartInfo(pid, (sp.findtext("part-name") or "").strip(),
                             int(prog) - 1 if prog and prog.strip().isdigit() else None, 1)
    out = []
    for p in root.iterfind("part"):
        pi = info.get(p.get("id")) or PartInfo(p.get("id"), "", None, 1)
        divisions = 1.0
        for mi, m in enumerate(p.iterfind("measure")):
            for el in m:
                if el.tag == "attributes":
                    d = el.findtext("divisions")
                    if d:
                        try:
                            divisions = float(d) or 1.0
                        except ValueError:
                            pass
                    s = el.findtext("staves")
                    if s and s.strip().isdigit():
                        pi.staves = max(pi.staves, int(s))
                elif el.tag == "note":
                    dur = el.findtext("duration")
                    dq = float(dur) / divisions if dur and dur.strip().lstrip("-").replace(".", "", 1).isdigit() else 0.0
                    pt = el.find("pitch")
                    midi = None
                    if pt is not None:
                        step = pt.findtext("step") or "C"
                        try:
                            octv = int(pt.findtext("octave") or 4)
                            alt = round(float(pt.findtext("alter") or 0))
                        except ValueError:
                            octv, alt = 4, 0
                        midi = 12 * (octv + 1) + STEP.get(step, 0) + alt
                    tie_stop = any(t.get("type") == "stop" for t in el.iterfind("tie"))
                    pi.notes.append(Note(midi, dq, mi, (el.findtext("voice") or "1").strip(),
                                         (el.findtext("staff") or "1").strip(), el.find("chord") is not None,
                                         el.find("grace") is not None, tie_stop))
        out.append(pi)
    return out


def ensure_clef(root: etree._Element) -> bool:
    """Insert a treble clef into the first measure of every part that has none. Returns True if changed."""
    changed = False
    for p in root.iterfind("part"):
        m = p.find("measure")
        if m is None or p.find(".//clef") is not None:
            continue
        attrs = m.find("attributes")
        if attrs is None:
            attrs = etree.Element("attributes")
            m.insert(0, attrs)
        clef = etree.Element("clef")
        etree.SubElement(clef, "sign").text = "G"
        etree.SubElement(clef, "line").text = "2"
        # MusicXML order inside <attributes>: divisions, key, time, staves, part-symbol, instruments, clef, ...
        idx = 0
        for i, child in enumerate(attrs):
            if child.tag in ("divisions", "key", "time", "staves", "part-symbol", "instruments"):
                idx = i + 1
        attrs.insert(idx, clef)
        changed = True
    return changed


def melody_sequence(part: PartInfo, merge_ties: bool = True) -> list[tuple[int, float]]:
    """(midi, quarter-duration) sequence of the part's top line; tied notes merged."""
    seq: list[tuple[int, float]] = []
    for n in part.notes:
        if n.midi is None or n.grace or n.chord:
            continue
        if merge_ties and n.tie_stop and seq and seq[-1][0] == n.midi:
            seq[-1] = (seq[-1][0], seq[-1][1] + n.dur_q)
        else:
            seq.append((n.midi, n.dur_q))
    return seq
