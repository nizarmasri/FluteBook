#!/usr/bin/env python3
"""Client for FluteBook's in-app automation channel (silent, never activates the app or touches input).

  drive.py launch <dir> [--library PATH] [--size WxH] [--audio WAV]   start the app in the background
  drive.py send <dir> '<json command>'                                 run one command, print the result
  drive.py shot <dir> <png>                                            capture the app window only
  drive.py script <dir> <steps.json> <outdir>                          run a list of commands + shots
  drive.py quit <dir>
"""
import json
import os
import subprocess
import sys
import time
from pathlib import Path

APP = Path(os.environ["FLUTEBOOK_APP"]) if os.environ.get("FLUTEBOOK_APP") else Path(__file__).resolve().parents[1] / "app/build/dd/Build/Products/Debug/FluteBook.app"


def send(d: Path, cmd: dict, timeout: float = 120) -> dict:
    d.mkdir(parents=True, exist_ok=True)
    n = int(time.time() * 1000) % 10_000_000_000
    cmd = dict(cmd, id=n)
    tmp = d / f".cmd-{n:010d}.tmp"
    tmp.write_text(json.dumps(cmd))
    tmp.rename(d / f"cmd-{n:010d}.json")
    res = d / f"res-{n}.json"
    t0 = time.time()
    while time.time() - t0 < timeout:
        if res.exists():
            try:
                r = json.loads(res.read_text())
                res.unlink()
                return r
            except json.JSONDecodeError:
                pass
        time.sleep(0.03)
    raise TimeoutError(f"no response to {cmd['action']}")


def shot(d: Path, png: Path, state: dict | None = None, sheet: bool = False) -> Path:
    state = state or send(d, {"action": "state"})["state"]
    wid = state["sheetWindowNumber"] if sheet and state.get("sheetWindowNumber") else state["windowNumber"]
    png.parent.mkdir(parents=True, exist_ok=True)
    # -o no shadow, -x no shutter sound, -l one window (works while the window is in the background)
    subprocess.run(["screencapture", "-o", "-x", "-l", str(wid), str(png)], check=True)
    return png


def launch(d: Path, library: str | None, size: str | None, audio: str | None, extra: list[str]) -> dict:
    d.mkdir(parents=True, exist_ok=True)
    if subprocess.run(["pgrep", "-f", "--", f"--automation {d}"], capture_output=True, text=True).stdout.strip():
        raise SystemExit(f"an automation instance for {d} is already running; quit it first")
    for f in d.glob("*.json"):
        f.unlink()
    args = ["--automation", str(d)]
    if library:
        args += ["--library", library]
    if size:
        args += ["--window-size", size]
    if audio:
        args += ["--audio-input-file", audio]
    # -g: don't bring to the foreground; -n: new instance; -j: launch hidden is NOT used (window must render)
    subprocess.run(["open", "-g", "-n", str(APP), "--args", *args, *extra], check=True)
    ready = d / "ready.json"
    t0 = time.time()
    while time.time() - t0 < 30:
        if ready.exists():
            r = json.loads(ready.read_text())
            if not r.get("ok"):
                raise SystemExit(f"app refused to start: {r}")
            return r
        time.sleep(0.1)
    raise SystemExit("app did not start")


def run_script(d: Path, steps: list, out: Path) -> list:
    log = []
    for i, step in enumerate(steps):
        if "wait" in step and len(step) == 1:
            time.sleep(step["wait"])
            continue
        if "shot" in step:
            p = shot(d, out / f"{step['shot']}.png", sheet=step.get("sheet", False))
            log.append({"step": i, "shot": str(p)})
            continue
        r = send(d, step)
        log.append({"step": i, "cmd": step, "ok": r.get("ok"), "error": r.get("error"), "result": r.get("result"),
                    "piece": (r.get("state") or {}).get("piece")})
        if not r.get("ok"):
            print(f"step {i} {step} failed: {r.get('error')}", file=sys.stderr)
    return log


if __name__ == "__main__":
    a = sys.argv[1:]
    if not a:
        print(__doc__)
        sys.exit(1)
    verb, d = a[0], Path(a[1])
    if verb == "launch":
        opts = dict(zip(a[2::2], a[3::2]))
        print(json.dumps(launch(d, opts.get("--library"), opts.get("--size"), opts.get("--audio"), []), indent=1)[:600])
    elif verb == "send":
        print(json.dumps(send(d, json.loads(a[2])), indent=1))
    elif verb == "shot":
        print(shot(d, Path(a[2])))
    elif verb == "script":
        print(json.dumps(run_script(d, json.loads(Path(a[2]).read_text()), Path(a[3])), indent=1))
    elif verb == "quit":
        try:
            send(d, {"action": "quit"}, timeout=5)
        except TimeoutError:
            pass
        # make sure no automation instance for this channel survives (they would split commands)
        for _ in range(40):
            r = subprocess.run(["pgrep", "-f", "--", f"--automation {d}"], capture_output=True, text=True)
            if not r.stdout.strip():
                break
            time.sleep(0.1)
        else:
            subprocess.run(["pkill", "-TERM", "-f", "--", f"--automation {d}"])
