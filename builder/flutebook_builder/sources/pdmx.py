"""PDMX (Zenodo): stream mxl.tar.gz and join each file with its PDMX.csv metadata row."""
from __future__ import annotations

import csv
import tarfile
from pathlib import Path

csv.field_size_limit(10**9)


def _na(v: str | None) -> str:
    return "" if v in (None, "NA", "nan") else v.strip()


def load_rows(raw: Path) -> dict[str, dict]:
    rows = {}
    for r in csv.DictReader(open(raw / "PDMX.csv", encoding="utf-8")):
        rows[r["mxl"].lstrip("./")] = r
    return rows


def tasks(raw: Path, skip: set[str] | None = None):
    rows = load_rows(raw)
    skip = skip or set()
    import zlib
    tf = tarfile.open(raw / "mxl.tar.gz", mode="r|gz")
    members = iter(tf)
    while True:
        try:
            m = next(members)
        except StopIteration:
            break
        except (EOFError, tarfile.ReadError, zlib.error, OSError) as e:   # partial download: stop cleanly
            print(f"[pdmx] archive ends early ({type(e).__name__}); rerun after the download completes", flush=True)
            break
        if True:
            if not m.isfile() or not m.name.endswith(".mxl"):
                continue
            row = rows.get(m.name.lstrip("./"))
            if row is None:
                continue
            key = "pdmx:" + Path(m.name).stem
            if key in skip:
                continue
            try:
                data = tf.extractfile(m).read()
            except (EOFError, tarfile.ReadError, zlib.error, OSError):
                print("[pdmx] archive ends early; rerun after the download completes", flush=True)
                break
            def f(k: str) -> float:
                try:
                    return float(row.get(k) or 0)
                except ValueError:
                    return 0.0
            meta = {
                "source": "pdmx", "source_id": Path(m.name).stem,
                "group": "pdmxgrp:" + Path(_na(row.get("best_unique_arrangement")) or m.name).stem,
                "title": _na(row.get("song_name")) or _na(row.get("title")), "full_title": _na(row.get("title")),
                "subtitle": _na(row.get("subtitle")), "composer": _na(row.get("composer_name")),
                "artist": _na(row.get("artist_name")), "genres": _na(row.get("genres")), "tags": _na(row.get("tags")),
                "groups": _na(row.get("groups")), "views": f("n_views"), "favorites": f("n_favorites"),
                "rating": f("rating"), "n_ratings": f("n_ratings"), "is_draft": row.get("is_draft") == "True",
                "is_original": row.get("is_original") == "True", "license": _na(row.get("license")),
                "license_conflict": row.get("license_conflict") == "True", "tracks": _na(row.get("tracks")),
                "url": "", "metadata_path": _na(row.get("metadata")),
            }
            yield key, {"kind": "mxl", "data": data}, meta
