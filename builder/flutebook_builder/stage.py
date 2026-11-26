"""Process a source into the resumable staging DB (data/work/staging.sqlite).

Run: uv run python -m flutebook_builder.stage thesession|pdmx [--workers 6] [--limit N]
"""
from __future__ import annotations

import argparse
import json
import sqlite3
import time
from pathlib import Path

from . import pool

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "data" / "raw"
STAGING = ROOT / "data" / "work" / "staging.sqlite"


def open_staging(path: Path = STAGING) -> sqlite3.Connection:
    path.parent.mkdir(parents=True, exist_ok=True)
    db = sqlite3.connect(path)
    db.execute("PRAGMA journal_mode=WAL")
    db.execute("""CREATE TABLE IF NOT EXISTS setting(
        key TEXT PRIMARY KEY, source TEXT, ok INTEGER, error TEXT, meta TEXT, result TEXT,
        mei_z BLOB, accomp_z BLOB)""")
    return db


def run(source: str, workers: int, limit: int | None) -> None:
    db = open_staging()
    done = {r[0] for r in db.execute("SELECT key FROM setting WHERE source=?", (source,))}
    if source == "thesession":
        from .sources import thesession
        gen = ((k, t, m) for k, t, m in thesession.tasks(RAW) if k not in done)
    elif source == "pdmx":
        from .sources import pdmx
        gen = pdmx.tasks(RAW, skip=done)
    else:
        raise SystemExit(f"unknown source {source}")
    metas: dict[str, dict] = {}

    def feed():
        n = 0
        seen: set[str] = set()
        for k, task, meta in gen:
            if limit is not None and n >= limit:
                return
            if k in seen or k in metas:
                continue
            seen.add(k)
            metas[k] = meta
            n += 1
            yield k, task

    t0, n, ok = time.time(), 0, 0
    batch = []
    for key, res in pool.run(feed(), workers=workers):
        meta = metas.pop(key)
        mei, acc = res.pop("mei_z", None), res.pop("accomp_midi_z", None)
        batch.append((key, source, int(bool(res.get("ok"))), res.get("error", ""), json.dumps(meta),
                      json.dumps(res), mei, acc))
        n += 1
        ok += bool(res.get("ok"))
        if len(batch) >= 500:
            db.executemany("INSERT OR REPLACE INTO setting VALUES (?,?,?,?,?,?,?,?)", batch)
            db.commit()
            batch.clear()
            rate = n / (time.time() - t0)
            print(f"[{source}] {n} processed, {ok} ok ({100*ok/n:.1f}%), {rate:.1f}/s", flush=True)
    if batch:
        db.executemany("INSERT OR REPLACE INTO setting VALUES (?,?,?,?,?,?,?,?)", batch)
        db.commit()
    print(f"[{source}] done: {n} processed, {ok} ok in {time.time()-t0:.0f}s", flush=True)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("source")
    ap.add_argument("--workers", type=int, default=6)
    ap.add_argument("--limit", type=int)
    a = ap.parse_args()
    run(a.source, a.workers, a.limit)
