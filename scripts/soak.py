#!/usr/bin/env python3
"""Soak test: open N random playable pieces back to back in the running (automation) app, play each a few seconds
silently, and record memory. Usage: soak.py <automation dir> <library.sqlite> [N]"""
import json
import sqlite3
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from drive import send  # noqa: E402

d, lib = Path(sys.argv[1]), sys.argv[2]
n = int(sys.argv[3]) if len(sys.argv) > 3 else 30
ids = [r[0] for r in sqlite3.connect(lib).execute(
    "SELECT id FROM work WHERE kind='interactive' ORDER BY (id * 2654435761) % 1000003 LIMIT ?", (n,))]
pid = subprocess.run(["pgrep", "-n", "-f", "FluteBook.app/Contents/MacOS/FluteBook"], capture_output=True, text=True).stdout.strip()
send(d, {"action": "settings", "getReadySeconds": 0, "countInBars": 0})
rows, failures = [], []
for i, wid in enumerate(ids):
    t0 = time.time()
    r = send(d, {"action": "openWork", "work": wid})
    opened = time.time() - t0
    if not r.get("ok"):
        failures.append((wid, r.get("error")))
        continue
    send(d, {"action": "play"})
    time.sleep(3)
    st = send(d, {"action": "state"})["state"].get("piece", {})
    send(d, {"action": "pause"})
    send(d, {"action": "back"})
    rss = int(subprocess.run(["ps", "-o", "rss=", "-p", pid], capture_output=True, text=True).stdout.strip() or 0) // 1024
    rows.append({"i": i, "work": wid, "title": st.get("title"), "open_s": round(opened, 2), "advanced": st.get("currentIndex", -1) >= 0,
                 "rss_mb": rss})
    print(json.dumps(rows[-1]), flush=True)
print("FAILURES", failures)
print("SUMMARY", json.dumps({"pieces": len(rows), "advanced": sum(r["advanced"] for r in rows),
                             "rss_first": rows[0]["rss_mb"] if rows else 0, "rss_last": rows[-1]["rss_mb"] if rows else 0,
                             "rss_max": max((r["rss_mb"] for r in rows), default=0)}))
