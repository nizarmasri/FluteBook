"""Exact performed durations, computed the way the app plays a score: Verovio's timemap (repeats expanded,
tempo changes honoured), with the library's practice tempo when the score has none. Cached by score checksum,
so a rebuild only times new or changed scores."""
from __future__ import annotations

import os
import sqlite3
import zlib
from multiprocessing import Pool
from pathlib import Path

_tk = None


def _init() -> None:
    global _tk
    import verovio
    verovio.enableLog(verovio.LOG_OFF)
    _tk = verovio.toolkit()
    _tk.setOptions({"breaks": "none"})


def with_tempo(mei: str, bpm: float | None) -> str:
    """Same rule as the app's ScoreSession.withTempo."""
    if not bpm or not (20 <= bpm <= 400) or "midi.bpm" in mei or "<tempo" in mei or "<scoreDef" not in mei:
        return mei
    return mei.replace("<scoreDef", f'<scoreDef midi.bpm="{int(round(bpm))}"', 1)


def _time(job: tuple[int, int, bytes, float]) -> tuple[int, int, float | None]:
    vid, crc, mei_z, tempo = job
    try:
        mei = with_tempo(zlib.decompress(mei_z).decode("utf-8", "replace"), tempo)
        if not _tk.loadData(mei):
            return vid, crc, None
        tm = _tk.renderToTimemap({"includeMeasures": False})
        end = max((e.get("tstamp", 0) for e in tm), default=0) / 1000
        return vid, crc, round(end, 1) if end > 0 else None
    except Exception:
        return vid, crc, None


def apply(db: sqlite3.Connection, cache_path: Path, procs: int | None = None) -> tuple[int, int, int]:
    """Set version.seconds (and work.seconds from each work's main version). Returns (timed, cached, failed)."""
    cache = sqlite3.connect(cache_path)
    cache.execute("CREATE TABLE IF NOT EXISTS dur2(crc INTEGER, size INTEGER, tempo REAL, seconds REAL, PRIMARY KEY (crc, size, tempo))")
    known = {(c, n, t): s for c, n, t, s in cache.execute("SELECT crc, size, tempo, seconds FROM dur2")}
    rows = db.execute("SELECT v.id, v.tempo_bpm, b.mei FROM version v JOIN blob b ON b.version_id = v.id").fetchall()
    updates, jobs = [], []
    for vid, tempo, mei_z in rows:
        crc = zlib.crc32(mei_z)          # (crc, size) together: CRC32 alone collides a few times in 270K scores
        s = known.get((crc, len(mei_z), tempo or 0.0))
        if s is not None:
            updates.append((s, vid))
        else:
            jobs.append((vid, crc, mei_z, tempo or 0.0))
    cached = len(updates)
    failed = 0
    tempo_of = {vid: t for vid, _, _, t in jobs}
    size_of = {vid: len(m) for vid, _, m, _ in jobs}
    if jobs:
        _init()   # fail here, loudly, rather than in workers (a failing Pool initializer respawns forever)
        with Pool(procs or max(1, (os.cpu_count() or 2) - 1), initializer=_init) as pool:
            for n, (vid, crc, secs) in enumerate(pool.imap_unordered(_time, jobs, chunksize=64), 1):
                if secs is None:
                    failed += 1
                    continue
                updates.append((secs, vid))
                cache.execute("INSERT OR REPLACE INTO dur2 VALUES (?,?,?,?)", (crc, size_of[vid], tempo_of[vid], secs))
                if n % 20000 == 0:
                    cache.commit()
                    print(f"  timed {n}/{len(jobs)}", flush=True)
        cache.commit()
    db.executemany("UPDATE version SET seconds=? WHERE id=?", updates)
    db.execute("UPDATE work SET seconds=(SELECT seconds FROM version WHERE id=work.best_version) WHERE kind='interactive'")
    cache.close()
    return len(jobs) - failed, cached, failed
