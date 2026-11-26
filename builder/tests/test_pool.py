from flutebook_builder import pool

import scores


def test_pool_processes_tasks_and_survives_bad_input():
    tasks = [(i, {"kind": "musicxml", "xml": scores.flute_and_piano()}) for i in range(5)]
    tasks.append(("bad", {"kind": "musicxml", "xml": b"<not-music/>"}))
    tasks.append(("abc", {"kind": "abc", "abc": "X:1\nT:t\nM:4/4\nL:1/8\nK:D\nDEFG ABcd|efga b4|]\n"}))
    out = dict(pool.run(tasks, workers=2))
    assert len(out) == 7
    assert all(out[i]["ok"] for i in range(5))
    assert not out["bad"]["ok"]
    assert out["abc"]["ok"], out["abc"]
    assert out["abc"]["notes"] == 13


def test_pool_survives_native_crash():
    # A task that segfaults the worker: crash must be contained and reported, others still succeed.
    import ctypes  # noqa: F401
    tasks = [(0, {"kind": "musicxml", "xml": scores.cello_line()}), ("boom", {"kind": "crash"}),
             (1, {"kind": "musicxml", "xml": scores.cello_line()})]
    out = dict(pool.run(tasks, workers=1))
    assert out[0]["ok"] and out[1]["ok"]
    assert not out["boom"]["ok"]
