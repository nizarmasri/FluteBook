#!/usr/bin/env python3
"""Synthesize a flute-like performance WAV (for silent Follow-mode tests). No external deps.

  synth.py notes.json out.wav [--speed 0.85] [--wrong 6] [--skip 12]
notes.json: [[midi, onMs, offMs], ...]
"""
import json
import math
import random
import struct
import sys
import wave

args = sys.argv[1:]
notes = json.load(open(args[0]))
out = args[1]
opts = dict(zip(args[2::2], args[3::2]))
speed = float(opts.get("--speed", 1.0))
wrong = int(opts.get("--wrong", -1))
skip = int(opts.get("--skip", -1))
limit = int(opts.get("--limit", 10**9))
sr = 48000
random.seed(1)
buf = [0.0] * int(sr * 0.4)
phase = 0.0
for i, (midi, on, off) in enumerate(notes[:limit]):
    if i == skip:
        continue
    if i == wrong:
        midi += 1
    dur = max(0.09, (off - on) / 1000 / speed - 0.025)
    f0 = 440 * 2 ** ((midi - 69) / 12)
    n = int(sr * dur)
    for k in range(n):
        t = k / sr
        env = min(1, t / 0.03) * min(1, (dur - t) / 0.03)
        vib = 1 + 0.004 * math.sin(2 * math.pi * 5.2 * t) * min(1, t / 0.25)
        phase += 2 * math.pi * f0 * vib / sr
        s = math.sin(phase) + 0.35 * math.sin(2 * phase) + 0.12 * math.sin(3 * phase)
        buf.append(0.25 * env * s + 0.004 * (random.random() * 2 - 1))
    buf += [0.004 * (random.random() * 2 - 1) for _ in range(int(sr * 0.025))]
buf += [0.0] * int(sr * 0.5)
with wave.open(out, "wb") as w:
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(sr)
    w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, x)) * 32000)) for x in buf))
print(out, f"{len(buf) / sr:.1f}s")
