"""GitHub-like release server for scripts/installer-test/run.sh: redirects, byte ranges, 416, and injected faults.

usage: server.py ROOT FAULTS.json LOG PORTFILE
FAULTS maps a file name to a list of actions, one consumed per GET of that file:
  "drop:N"        send N bytes of the body, then hang up (Content-Length promises more)
  "stall:N:S"     send N bytes, then go silent for S seconds, then hang up
  "corrupt"       send the whole body with one byte flipped
  "slow:BPS"      send at BPS bytes/second
  "404"           not found
  "ok"            normal
"""
import json, os, sys, time, threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT, FAULTS, LOG, PORTFILE = sys.argv[1:5]
faults = json.load(open(FAULTS))
lock = threading.Lock()


def log(**kw):
    with lock, open(LOG, "a") as f:
        f.write(json.dumps(kw) + "\n")


class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def do_GET(self):
        p = self.path
        if p.startswith("/rel/") or p.startswith("/lib/"):
            self.send_response(302)
            self.send_header("Location", "/blob/" + p.split("/", 2)[2])
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        if not p.startswith("/blob/"):
            self.send_error(404); return
        name = p[len("/blob/"):]
        path = os.path.join(ROOT, name)
        with lock:
            queue = faults.get(name, [])
            action = queue.pop(0) if queue else "ok"
        rng = self.headers.get("Range")
        if action == "404" or not os.path.isfile(path):
            log(name=name, range=rng, action=action, status=404)
            self.send_error(404); return
        size = os.path.getsize(path)
        start = 0
        if rng and rng.startswith("bytes="):
            start = int(rng[6:].split("-")[0] or 0)
        if start >= size and rng:
            log(name=name, range=rng, action=action, status=416)
            self.send_response(416)
            self.send_header("Content-Range", f"bytes */{size}")
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        status = 206 if rng else 200
        self.send_response(status)
        if rng:
            self.send_header("Content-Range", f"bytes {start}-{size - 1}/{size}")
        self.send_header("Content-Length", str(size - start))
        self.send_header("Accept-Ranges", "bytes")
        self.end_headers()
        log(name=name, range=rng, action=action, status=status, start=start)
        limit, stall, bps, flip = None, 0, None, None
        kind, *args = action.split(":")
        if kind == "drop": limit = int(args[0])
        elif kind == "stall": limit, stall = int(args[0]), float(args[1])
        elif kind == "slow": bps = int(args[0])
        elif kind == "corrupt": flip = (size // 2) - start
        sent = 0
        try:
            with open(path, "rb") as f:
                f.seek(start)
                while True:
                    chunk = f.read(1 << 20 if bps is None else max(1, bps // 10))
                    if not chunk: break
                    if limit is not None and sent + len(chunk) > limit:
                        chunk = chunk[: limit - sent]
                    if flip is not None and 0 <= flip - sent < len(chunk):
                        b = bytearray(chunk); b[flip - sent] ^= 0xFF; chunk = bytes(b)
                    self.wfile.write(chunk); sent += len(chunk)
                    if bps is not None: time.sleep(0.1)
                    if limit is not None and sent >= limit:
                        if stall: time.sleep(stall)
                        break
        except (BrokenPipeError, ConnectionResetError):
            pass
        self.close_connection = True


srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
open(PORTFILE, "w").write(str(srv.server_address[1]))
srv.serve_forever()
