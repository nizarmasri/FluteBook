"""Parse the Woodwind Fingering Guide basic flute charts (saved HTML) into structured rows."""
import html
import json
import re
import sys
from pathlib import Path

d = Path(sys.argv[1])
out = []
for i in (1, 2, 3):
    h = (d / f"fl_bas_{i}.html").read_text(encoding="latin-1")
    cur = None
    for r in re.findall(r"<tr.*?</tr>", h, flags=re.S | re.I):
        m = re.search(r'<img src="\.\./n/g/[^"]+"[^>]*alt="([^"]+)"', r)
        if m:
            cur = m.group(1)
        f = re.search(r'<td[^>]*><font face="Times New Roman, Times, serif">(.*?)</font></td>', r, flags=re.S)
        if not f:
            continue
        fing = re.sub(r"<sub>(.*?)</sub>", r"_{\1}", f.group(1))
        fing = re.sub(r"<sup>(.*?)</sup>", r"^{\1}", fing)
        fing = re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", "", fing))).strip()
        imgs = re.findall(r"\.\./k/([a-z0-9_]+)\.gif", r)
        cells = re.findall(r"<td[^>]*>(.*?)</td>", r, flags=re.S)
        desc = re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", cells[-1]))).strip()[:70] if cells else ""
        out.append({"note": cur, "fing": fing, "desc": desc, "keys": imgs})
        print(f"{cur:6s} | {fing:30s} | {desc:45s} | {' '.join(imgs)}")
(d / "wfg_basic.json").write_text(json.dumps(out, indent=1))
