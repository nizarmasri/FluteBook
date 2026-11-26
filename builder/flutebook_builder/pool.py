"""Crash-isolated process pool. A worker that dies (native crash) fails only its current task."""
from __future__ import annotations

import os
import pickle
import select
import struct
import subprocess
import sys
from collections.abc import Iterable, Iterator
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class _Worker:
    def __init__(self) -> None:
        self.proc = subprocess.Popen([sys.executable, "-m", "flutebook_builder.worker"], cwd=ROOT,
                                     stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                     env=dict(os.environ, PYTHONPATH=str(ROOT)))
        self.key = None
        self.buf = b""
        self.fd = self.proc.stdout.fileno()
        os.set_blocking(self.fd, False)

    def send(self, key, task: dict) -> None:
        data = pickle.dumps(task, protocol=pickle.HIGHEST_PROTOCOL)
        self.key = key
        self.proc.stdin.write(struct.pack("<I", len(data)) + data)
        self.proc.stdin.flush()

    def poll_result(self):
        """Read available bytes; return result if a full message arrived, raise EOFError if worker died."""
        try:
            chunk = os.read(self.fd, 1 << 20)
        except BlockingIOError:
            return None
        if not chunk:
            raise EOFError
        self.buf += chunk
        if len(self.buf) >= 4:
            (n,) = struct.unpack("<I", self.buf[:4])
            if len(self.buf) >= 4 + n:
                obj = pickle.loads(self.buf[4:4 + n])
                self.buf = self.buf[4 + n:]
                return obj
        return None

    def close(self) -> None:
        try:
            self.proc.stdin.close()
            self.proc.wait(timeout=5)
        except Exception:  # noqa: BLE001
            self.proc.kill()


def run(tasks: Iterable[tuple[object, dict]], workers: int = 6, timeout: float = 120.0) -> Iterator[tuple[object, dict]]:
    """Yield (key, result) for every (key, task). Results come back in completion order."""
    import time
    it = iter(tasks)
    pool = [_Worker() for _ in range(workers)]
    started: dict[int, float] = {}
    exhausted = False

    def feed(w: _Worker) -> bool:
        nonlocal exhausted
        if exhausted:
            return False
        try:
            key, task = next(it)
        except StopIteration:
            exhausted = True
            return False
        w.send(key, task)
        started[id(w)] = time.time()
        return True

    for w in pool:
        feed(w)
    try:
        while True:
            busy = [w for w in pool if w.key is not None]
            if not busy:
                break
            ready, _, _ = select.select([w.fd for w in busy], [], [], 1.0)
            for i, w in enumerate(pool):
                if w.key is None:
                    continue
                res = None
                died = False
                if w.fd in ready:
                    try:
                        res = w.poll_result()
                    except EOFError:
                        died = True
                if not died and res is None and time.time() - started.get(id(w), time.time()) > timeout:
                    w.proc.kill()
                    died = True
                    res = {"ok": False, "error": "timeout"}
                if died:
                    key = w.key
                    w.close()
                    yield key, res or {"ok": False, "error": f"worker crashed (exit {w.proc.returncode})"}
                    pool[i] = w = _Worker()
                    feed(w)
                elif res is not None:
                    key = w.key
                    w.key = None
                    yield key, res
                    feed(w)
    finally:
        for w in pool:
            w.close()
