"""Performed length of a score: written bars with repeat signs and 1st/2nd endings expanded.

Works on Verovio MEI text (bars as <measure left="rptstart" right="rptend">, endings as <ending n="1">).
D.C./D.S. are rare in this corpus and ignored."""
from __future__ import annotations

import re

_TOK = re.compile(r"<(/?)(ending|measure)\b([^>]*?)/?>")
_N = re.compile(r'\bn="([^"]*)"')
_LEFT = re.compile(r'\bleft="(\w+)"')
_RIGHT = re.compile(r'\bright="(\w+)"')


def _bars(mei: str) -> list[tuple[frozenset[int] | None, str, str]]:
    bars = []
    ending: frozenset[int] | None = None
    for m in _TOK.finditer(mei):
        close, tag, attrs = m.groups()
        if tag == "ending":
            if close:
                ending = None
            else:
                n = _N.search(attrs)
                nums = {int(x) for x in re.findall(r"\d+", n.group(1))} if n else {1}
                ending = frozenset(nums or {1})
        elif not close:
            left, right = _LEFT.search(attrs), _RIGHT.search(attrs)
            bars.append((ending, left.group(1) if left else "", right.group(1) if right else ""))
    return bars


def performed_bars(mei: str) -> tuple[int, int]:
    """(written bars, performed bars)."""
    bars = _bars(mei)
    n = len(bars)
    if n == 0 or ("rpt" not in mei and "<ending" not in mei):
        return n, n
    played = 0
    i, start, p = 0, 0, 1
    done: set[int] = set()
    steps = 0
    while i < n and steps < 8 * n + 16:
        steps += 1
        ending, left, right = bars[i]
        if left in ("rptstart", "rptboth") and p == 1:
            start = i
        if ending is not None and p not in ending:
            i += 1
            continue
        if ending is None and p > 1 and i > 0 and bars[i - 1][0] is not None:
            p, start = 1, i                 # left the endings block after the last pass
        played += 1
        if right in ("rptend", "rptboth"):
            if i not in done:
                done.add(i)
                p += 1
                i = start
                continue
            p, start = 1, i + 1
        i += 1
    return n, max(played, n)


def repeat_factor(mei: str) -> float:
    written, performed = performed_bars(mei)
    return performed / written if written else 1.0
