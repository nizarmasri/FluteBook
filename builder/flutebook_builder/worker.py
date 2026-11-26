"""Worker process: reads pickled tasks from stdin, writes pickled results to stdout.

Native crashes exit quietly (crashguard) and the pool marks the task failed and respawns.
"""
from __future__ import annotations

import contextlib
import io
import pickle
import struct
import sys

from . import crashguard


def _read(stream) -> object | None:
    hdr = stream.read(4)
    if len(hdr) < 4:
        return None
    (n,) = struct.unpack("<I", hdr)
    return pickle.loads(stream.read(n))


def _write(stream, obj) -> None:
    data = pickle.dumps(obj, protocol=pickle.HIGHEST_PROTOCOL)
    stream.write(struct.pack("<I", len(data)) + data)
    stream.flush()


def handle(task: dict) -> dict:
    from .process import process_musicxml
    kind = task["kind"]
    if kind == "abc":
        from abc_xml_converter import abc2xml
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            xs = abc2xml.getXmlScores(task["abc"])
        if not xs:
            return {"ok": False, "error": "abc2xml failed"}
        xml = xs[0].encode("utf-8")
    elif kind == "musicxml":
        xml = task["xml"]
    elif kind == "mxl":
        from .musicxml import read_mxl
        xml = read_mxl(task["data"])
    elif kind == "crash":  # test hook: simulate a native crash inside Verovio
        import ctypes
        ctypes.string_at(0)
        return {"ok": False}
    else:
        return {"ok": False, "error": f"unknown task {kind}"}
    res = process_musicxml(xml, task.get("tempo_hint", 0.0))
    out = res.meta()
    out["mei_z"] = res.mei_z
    out["accomp_midi_z"] = res.accomp_midi_z
    return out


def main() -> None:
    crashguard.install()
    inp, out = sys.stdin.buffer, sys.stdout.buffer
    # keep stray prints from libraries away from the protocol stream
    sys.stdout = sys.stderr
    while True:
        task = _read(inp)
        if task is None:
            return
        try:
            res = handle(task)
        except Exception as e:  # noqa: BLE001
            res = {"ok": False, "error": f"{type(e).__name__}: {e}"[:300]}
        _write(out, res)


if __name__ == "__main__":
    main()
