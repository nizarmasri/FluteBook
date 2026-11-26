"""The Session (thesession.org) data dump: ABC settings -> tasks."""
from __future__ import annotations

import csv
from collections import defaultdict
from pathlib import Path

from ..abc import build_abc

csv.field_size_limit(10**9)


def load(raw: Path) -> tuple[list[dict], dict[str, list[str]], dict[str, int]]:
    d = raw / "thesession"
    tunes = list(csv.DictReader(open(d / "tunes.csv", encoding="utf-8")))
    aliases: dict[str, list[str]] = defaultdict(list)
    for r in csv.DictReader(open(d / "aliases.csv", encoding="utf-8")):
        if r.get("alias"):
            aliases[r["tune_id"]].append(r["alias"])
    pop = {r["tune_id"]: int(r["tunebooks"] or 0) for r in csv.DictReader(open(d / "tune_popularity.csv", encoding="utf-8"))}
    return tunes, aliases, pop


def tasks(raw: Path):
    """Yield (key, task, meta)."""
    tunes, aliases, pop = load(raw)
    first_setting: dict[str, int] = {}
    for r in tunes:
        sid = int(r["setting_id"])
        first_setting[r["tune_id"]] = min(first_setting.get(r["tune_id"], sid), sid)
    for r in tunes:
        key = f"session:{r['setting_id']}"
        abc = build_abc(r["name"], r["meter"], r["mode"], r["abc"], r["type"], r.get("composer", ""))
        meta = {
            "source": "thesession", "source_id": r["setting_id"], "group": f"session:{r['tune_id']}",
            "title": r["name"], "aliases": aliases.get(r["tune_id"], []), "composer": r.get("composer", ""),
            "artist": "", "genres": "", "tags": r["type"], "tune_type": r["type"], "mode_name": r["mode"],
            "popularity": pop.get(r["tune_id"], 0), "is_first_setting": int(r["setting_id"]) == first_setting[r["tune_id"]],
            "url": f"https://thesession.org/tunes/{r['tune_id']}#setting{r['setting_id']}",
            "license": "ODbL (The Session)",
        }
        yield key, {"kind": "abc", "abc": abc}, meta
