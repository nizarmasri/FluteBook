"""Tiny MusicXML builders for tests."""
from __future__ import annotations


def note(step: str, octave: int, dur: int = 1, typ: str = "quarter", alter: int = 0, voice: str = "1",
         staff: str | None = None, chord: bool = False, rest: bool = False, lyric: str | None = None) -> str:
    p = "<rest/>" if rest else (f"<pitch><step>{step}</step>" + (f"<alter>{alter}</alter>" if alter else "") +
                               f"<octave>{octave}</octave></pitch>")
    return ("<note>" + ("<chord/>" if chord else "") + p + f"<duration>{dur}</duration><voice>{voice}</voice>"
            f"<type>{typ}</type>" + (f"<staff>{staff}</staff>" if staff else "") +
            (f"<lyric><text>{lyric}</text></lyric>" if lyric else "") + "</note>")


def attrs(fifths: int = 0, beats: int = 4, staves: int = 1, clefs: list[tuple[str, int]] | None = None,
          transpose: tuple[int, int] | None = None, mode: str = "major") -> str:
    clefs = clefs or [("G", 2)]
    c = "".join(f'<clef number="{i+1}"><sign>{s}</sign><line>{l}</line></clef>' if staves > 1 else
                f"<clef><sign>{s}</sign><line>{l}</line></clef>" for i, (s, l) in enumerate(clefs))
    t = (f"<transpose><diatonic>{transpose[0]}</diatonic><chromatic>{transpose[1]}</chromatic></transpose>"
         if transpose else "")
    return (f"<attributes><divisions>1</divisions><key><fifths>{fifths}</fifths><mode>{mode}</mode></key>"
            f"<time><beats>{beats}</beats><beat-type>4</beat-type></time>" +
            (f"<staves>{staves}</staves>" if staves > 1 else "") + c + t + "</attributes>")


def score(parts: list[dict]) -> bytes:
    """parts: [{id, name, program (1-based GM), measures: [str contents...]}]"""
    pl = "".join(f'<score-part id="{p["id"]}"><part-name>{p["name"]}</part-name>' +
                 (f'<midi-instrument id="{p["id"]}-I1"><midi-program>{p["program"]}</midi-program></midi-instrument>'
                  if p.get("program") else "") + "</score-part>" for p in parts)
    body = "".join(f'<part id="{p["id"]}">' + "".join(f'<measure number="{i+1}">{m}</measure>'
                                                       for i, m in enumerate(p["measures"])) + "</part>" for p in parts)
    return (f'<?xml version="1.0" encoding="UTF-8"?><score-partwise version="4.0"><part-list>{pl}</part-list>'
            f"{body}</score-partwise>").encode()


def scale_measures(start_octave: int = 5, staff: str | None = None) -> list[str]:
    m1 = "".join(note(s, start_octave, staff=staff) for s in "CDEF")
    m2 = "".join(note(s, start_octave, staff=staff) for s in "GABA")
    return [m1, m2]


def flute_and_piano() -> bytes:
    fl = scale_measures(5)
    fl[0] = attrs() + fl[0]
    rh = [attrs(staves=2, clefs=[("G", 2), ("F", 4)]) +
          note("C", 4, 4, "whole", staff="1") + note("E", 4, 4, "whole", staff="1", chord=True) +
          "<backup><duration>4</duration></backup>" + note("C", 3, 4, "whole", staff="2", voice="5"),
          note("G", 4, 4, "whole", staff="1") + "<backup><duration>4</duration></backup>" +
          note("G", 2, 4, "whole", staff="2", voice="5")]
    return score([{"id": "P1", "name": "Flute", "program": 74, "measures": fl},
                  {"id": "P2", "name": "Piano", "program": 1, "measures": rh}])


def piano_solo() -> bytes:
    m1 = (attrs(staves=2, clefs=[("G", 2), ("F", 4)]) +
          note("E", 5, staff="1") + note("C", 5, staff="1", chord=True) + note("G", 4, staff="1", chord=True) +
          note("D", 5, staff="1") + note("C", 5, staff="1") + note("D", 5, staff="1") +
          "<backup><duration>4</duration></backup>" +
          note("C", 3, 2, "half", staff="2", voice="5") + note("G", 2, 2, "half", staff="2", voice="5"))
    m2 = (note("E", 5, 2, "half", staff="1") + note("E", 5, 2, "half", staff="1") +
          "<backup><duration>4</duration></backup>" + note("C", 3, 4, "whole", staff="2", voice="5"))
    return score([{"id": "P1", "name": "Piano", "program": 1, "measures": [m1, m2]}])


def clarinet_bb() -> bytes:
    # Written D5 E5 F#5 G5 | A5 B5 C#6 D6 in D major (fifths=2) sounds C5.. in C major
    m1 = attrs(fifths=2, transpose=(-1, -2)) + note("D", 5) + note("E", 5) + note("F", 5, alter=1) + note("G", 5)
    m2 = note("A", 5) + note("B", 5) + note("C", 6, alter=1) + note("D", 6)
    return score([{"id": "P1", "name": "Clarinet in Bb", "program": 72, "measures": [m1, m2]}])


def cello_line() -> bytes:
    m1 = attrs(clefs=[("F", 4)]) + note("C", 3) + note("D", 3) + note("E", 3) + note("F", 3)
    m2 = note("G", 3) + note("A", 3) + note("B", 3) + note("C", 4)
    return score([{"id": "P1", "name": "Violoncello", "program": 43, "measures": [m1, m2]}])


def song_with_lyrics() -> bytes:
    m1 = attrs() + note("G", 4, lyric="Si") + note("A", 4, lyric="lent") + note("G", 4, lyric="night") + note("E", 4, rest=False)
    m2 = note("G", 4) + note("A", 4) + note("G", 4) + note("E", 4)
    voice = {"id": "P1", "name": "Voice", "program": 53, "measures": [m1, m2]}
    acc = {"id": "P2", "name": "Guitar", "program": 25,
           "measures": [attrs() + note("C", 4, 4, "whole") + note("E", 4, 4, "whole", chord=True),
                        note("G", 3, 4, "whole") + note("C", 4, 4, "whole", chord=True)]}
    return score([acc, voice])
