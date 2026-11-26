"""IMSLP metadata harvest (metadata only; PDFs are fetched by the user in the app).

Polite: <= 1 request/second, generic User-Agent, everything cached under data/raw/imslp/ and resumable.
"""
from __future__ import annotations

import json
import re
import time
import urllib.parse
import urllib.request
from dataclasses import asdict, dataclass, field
from pathlib import Path

API = "https://imslp.org/api.php"
WORKLIST = "https://imslp.org/imslpscripts/API.ISCR.php?account=worklist/disclaimer=accepted/sort=id/type={t}/start={s}/retformat=json"
UA = "FluteBook-personal/0.1 (personal practice app; metadata only)"
FLUTE_CATEGORIES = ["Category:Scores featuring the flute", "Category:For flute", "Category:For flute, piano",
                    "Category:Scores featuring the piccolo", "Category:For 2 flutes"]

_last = 0.0


def _get(url: str) -> bytes:
    global _last
    wait = 1.05 - (time.time() - _last)
    if wait > 0:
        time.sleep(wait)
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    for attempt in range(3):
        try:
            with urllib.request.urlopen(req, timeout=90) as r:
                _last = time.time()
                return r.read()
        except Exception:  # noqa: BLE001
            _last = time.time()
            time.sleep(3 * (attempt + 1))
    raise RuntimeError(f"failed: {url}")


def category_members(cat: str) -> list[str]:
    out, cont = [], None
    while True:
        q = {"action": "query", "list": "categorymembers", "cmtitle": cat, "cmlimit": "500", "format": "json"}
        if cont:
            q["cmcontinue"] = cont
        d = json.loads(_get(API + "?" + urllib.parse.urlencode(q)))
        out += [m["title"] for m in d.get("query", {}).get("categorymembers", []) if m.get("ns") == 0]
        cont = d.get("query-continue", {}).get("categorymembers", {}).get("cmcontinue") or d.get("continue", {}).get("cmcontinue")
        if not cont:
            return out


def _fetch_batch(batch: list[str]) -> list[tuple[str, str]]:
    q = {"action": "query", "prop": "revisions", "rvprop": "content", "format": "json", "redirects": "1",
         "titles": "|".join(batch)}
    try:
        d = json.loads(_get(API + "?" + urllib.parse.urlencode(q)))
    except Exception:  # noqa: BLE001
        if len(batch) == 1:
            print(f"  skip unreadable page: {batch[0]}", flush=True)
            return []
        mid = len(batch) // 2
        return _fetch_batch(batch[:mid]) + _fetch_batch(batch[mid:])
    redirects = {r["to"]: r["from"] for r in d.get("query", {}).get("redirects", [])}
    out = []
    for p in d.get("query", {}).get("pages", {}).values():
        revs = p.get("revisions")
        if not revs:
            continue
        title = p["title"]
        text = revs[0].get("*", "")
        for t in {title, redirects.get(title, title)}:
            out.append((t, text))
    return out


def fetch_wikitexts(titles: list[str], cache: Path) -> dict[str, str]:
    """Batch-fetch page wikitext (up to 40 per request) into a JSONL cache; returns {title: wikitext}."""
    have: dict[str, str] = {}
    if cache.exists():
        for line in cache.open(encoding="utf-8"):
            rec = json.loads(line)
            have[rec["title"]] = rec["text"]
    todo = [t for t in titles if t not in have]
    with cache.open("a", encoding="utf-8") as f:
        for i in range(0, len(todo), 40):
            for t, text in _fetch_batch(todo[i:i + 40]):
                have[t] = text
                f.write(json.dumps({"title": t, "text": text}) + "\n")
            f.flush()
            print(f"  imslp wikitext {min(i + 40, len(todo))}/{len(todo)}", flush=True)
    return have


def worklist(kind: int, cache: Path) -> list[dict]:
    """kind=1 people, kind=2 works. Cached as JSONL."""
    rows: list[dict] = []
    if cache.exists():
        return [json.loads(l) for l in cache.open(encoding="utf-8")]
    start = 0
    with cache.open("w", encoding="utf-8") as f:
        while True:
            d = json.loads(_get(WORKLIST.format(t=kind, s=start)))
            meta = d.pop("metadata", {})
            for v in d.values():
                rows.append(v)
                f.write(json.dumps(v) + "\n")
            print(f"  imslp worklist type={kind} {len(rows)}", flush=True)
            if not meta.get("moreresultsavailable"):
                break
            start += 1000
    return rows


# ---------------------------------------------------------------- parsing

@dataclass
class ImslpFile:
    name: str
    description: str
    section: str               # e.g. "Complete Score", "Parts", "Arrangements: For Flute, Piano (Taffanel)"
    image_type: str            # "Normal Scan" | "Typeset" | ...
    publisher: str
    copyright: str
    kind: str                  # pdf | midi | source | audio | other
    role: str                  # score | flute_part | piano_part | part | source | midi


@dataclass
class ImslpWork:
    title: str
    work_title: str
    composer: str
    alt_titles: list[str]
    opus: str
    year: str
    instrumentation: str
    piece_style: str
    tags: str
    files: list[ImslpFile] = field(default_factory=list)

    def to_json(self) -> dict:
        return asdict(self)


_FIELD = re.compile(r"^\|([^=|\n]+?)=(.*)$", re.M)
_TITLE_RE = re.compile(r"^(.*)\s+\(([^()]+)\)$")


def _clean(s: str) -> str:
    s = re.sub(r"\{\{P\|([^|}]*)\|([^|}]*)\|([^|}]*)\|[^|}]*\|([^|}]*)\|[^}]*\}\}",
               lambda m: ", ".join(x for x in (m.group(2) or m.group(1), m.group(3), m.group(4)) if x), s)
    s = re.sub(r"\{\{LinkEd\|([^|}]*)\|?([^|}]*)\|?[^}]*\}\}", lambda m: f"{m.group(1)} {m.group(2)}".strip(), s)
    s = re.sub(r"\{\{[^{}]*\}\}", "", s)
    s = re.sub(r"\[\[(?:[^|\]]*\|)?([^\]]*)\]\]", r"\1", s)
    s = re.sub(r"<[^>]+>", " ", s)
    return re.sub(r"\s+", " ", s).strip()


def _file_kind(name: str, desc: str) -> tuple[str, str]:
    n, d = name.lower(), desc.lower()
    if n.endswith((".mid", ".midi")):
        return "midi", "midi"
    if n.endswith((".mp3", ".ogg", ".flac", ".wav", ".m4a")):
        return "audio", "audio"
    if n.endswith((".mxl", ".xml", ".musicxml", ".mscz", ".mscx", ".ly", ".zip", ".sib", ".mus", ".musx")) or \
            "engraving" in d or "source" in d or "musicxml" in d or "lilypond" in d:
        return "source", "source"
    if n.endswith(".pdf"):
        if re.search(r"\b(flute|flauto|flöte|flûte|piccolo)\b", d) and "score" not in d:
            return "pdf", "flute_part"
        if re.search(r"\bpiano\b", d) and "score" not in d:
            return "pdf", "piano_part"
        if "score" in d or "complete" in d:
            return "pdf", "score"
        return "pdf", "part"
    return "other", "other"


def parse_work(page_title: str, wikitext: str) -> ImslpWork | None:
    if not wikitext or wikitext.startswith("#REDIRECT"):
        return None
    m = _TITLE_RE.match(page_title)
    composer = m.group(2) if m else ""
    fields = {k.strip(): v.strip() for k, v in _FIELD.findall(wikitext.split("*****FILES*****")[-1])}
    work = ImslpWork(
        title=page_title, work_title=_clean(fields.get("Work Title", m.group(1) if m else page_title)),
        composer=composer,
        alt_titles=[t.strip() for t in re.split(r";|<br\s*/?>", _clean(fields.get("Alternative Title", ""))) if t.strip()],
        opus=_clean(fields.get("Opus/Catalogue Number", "")), year=_clean(fields.get("Year/Date of Composition", "")),
        instrumentation=_clean(fields.get("Instrumentation", "")), piece_style=_clean(fields.get("Piece Style", "")),
        tags=_clean(fields.get("Tags", "")))
    files_part = wikitext.split("*****FILES*****", 1)[-1].split("*****WORK INFO*****", 1)[0]
    section = "Complete Score"
    pos = 0
    block_re = re.compile(r"\{\{#fte:imslpfile(.*?)\n\}\}", re.S)
    header_re = re.compile(r"^={2,4}\s*(.*?)\s*={2,4}\s*$", re.M)
    events = sorted([(h.start(), "h", h.group(1)) for h in header_re.finditer(files_part)] +
                    [(b.start(), "b", b.group(1)) for b in block_re.finditer(files_part)])
    for _, typ, content in events:
        if typ == "h":
            section = _clean(content)
            continue
        flds = {k.strip(): v.strip() for k, v in _FIELD.findall(content)}
        common = dict(image_type=_clean(flds.get("Image Type", "")), publisher=_clean(flds.get("Publisher Information", "")),
                      copyright=_clean(flds.get("Copyright", "")))
        for k, v in flds.items():
            mm = re.match(r"File Name (\d+)", k)
            if not mm:
                continue
            desc = _clean(flds.get(f"File Description {mm.group(1)}", ""))
            kind, role = _file_kind(v, desc)
            work.files.append(ImslpFile(name=v, description=desc, section=section, kind=kind, role=role, **common))
    _ = pos
    return work
