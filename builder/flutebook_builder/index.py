"""Build the final read-only library: data/work/staging.sqlite + IMSLP metadata -> FluteLibrary.sqlite.

Run: uv run python -m flutebook_builder.index [--out PATH]
"""
from __future__ import annotations

import argparse
import json
import zlib
import math
import re
import sqlite3
import time
from collections import Counter, defaultdict
from pathlib import Path

from . import normalize as nz
from .repeats import repeat_factor
from . import durations
from .sources import imslp

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "data" / "raw"
STAGING = ROOT / "data" / "work" / "staging.sqlite"
DEFAULT_OUT = Path.home() / "Library" / "Application Support" / "FluteBook" / "FluteLibrary.sqlite"
SCHEMA_VERSION = 1
MAX_VERSIONS = 8

ORIGIN_SCORE = {"flute_part": 3.0, "single_line": 2.5, "melody_part": 2.2, "piano_top": 1.1, "top_part": 0.9}

SCHEMA = """
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT);
CREATE TABLE work(
  id INTEGER PRIMARY KEY, title TEXT NOT NULL, composer TEXT, category TEXT, tags TEXT,
  popularity REAL, kind TEXT,            -- 'interactive' | 'pdf' | 'pdf_other'
  best_version INTEGER, n_versions INTEGER, difficulty INTEGER, key TEXT, meter TEXT,
  seconds REAL, has_accomp INTEGER, line_origin TEXT, imslp_id INTEGER, sort_title TEXT, boost REAL DEFAULT 0);
CREATE TABLE version(
  id INTEGER PRIMARY KEY, work_id INTEGER NOT NULL, rank INTEGER, source TEXT, source_id TEXT, url TEXT,
  license TEXT, title TEXT, composer TEXT, line_origin TEXT, octave_shift INTEGER, key TEXT, fifths INTEGER,
  mode TEXT, meter TEXT, tempo_bpm REAL, tempo_from_score INTEGER, bars INTEGER, seconds REAL, notes INTEGER,
  lo INTEGER, hi INTEGER, out_of_range INTEGER, difficulty INTEGER, quality REAL, has_accomp INTEGER,
  has_lyrics INTEGER, pages INTEGER, copyright_suspect INTEGER, n_parts INTEGER, part_names TEXT,
  fingerprint TEXT);
CREATE TABLE blob(version_id INTEGER PRIMARY KEY, mei BLOB NOT NULL, accomp_midi BLOB);
CREATE TABLE imslp_work(
  id INTEGER PRIMARY KEY, page_title TEXT, title TEXT, composer TEXT, opus TEXT, year TEXT,
  instrumentation TEXT, style TEXT, tags TEXT, files TEXT);
CREATE TABLE alias(work_id INTEGER, alias TEXT);
CREATE TABLE category(name TEXT PRIMARY KEY, sort INTEGER, n_works INTEGER);
CREATE VIRTUAL TABLE work_fts USING fts5(title, aliases, composer, tags, tokenize='unicode61 remove_diacritics 2', prefix='2 3 4');
CREATE VIRTUAL TABLE work_tri USING fts5(text, tokenize='trigram remove_diacritics 1', detail='none');
"""
INDEXES = """
CREATE INDEX version_work ON version(work_id, rank);
CREATE INDEX work_cat ON work(category, popularity DESC);
CREATE INDEX work_kind ON work(kind, popularity DESC);
CREATE INDEX work_boost ON work(category, boost DESC);
CREATE INDEX alias_work ON alias(work_id);
CREATE INDEX version_source ON version(source, source_id);
CREATE INDEX work_imslp ON work(imslp_id);
CREATE INDEX imslp_page ON imslp_work(page_title);
"""


def _lev(a: list, b: list) -> int:
    prev = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        cur = [i] + [0] * len(b)
        for j, y in enumerate(b, 1):
            cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (x != y))
        prev = cur
    return prev[-1]


class UF:
    def __init__(self) -> None:
        self.p: dict[str, str] = {}

    def find(self, x: str) -> str:
        self.p.setdefault(x, x)
        while self.p[x] != x:
            self.p[x] = self.p[self.p[x]]
            x = self.p[x]
        return x

    def union(self, a: str, b: str) -> None:
        ra, rb = self.find(a), self.find(b)
        if ra != rb:
            self.p[rb] = ra


def _surname(name: str) -> str:
    k = nz.search_key(name)
    return k.split()[-1] if k else ""


def _known_composer_surnames() -> set[str]:
    """Surnames of composers with >= 3 works on IMSLP: a vote for these beats an uploader's artist credit."""
    wl = RAW / "imslp" / "works.jsonl"
    counts: Counter = Counter()
    if wl.exists():
        with wl.open() as f:
            for line in f:
                try:
                    comp = json.loads(line).get("intvals", {}).get("composer", "")
                except (ValueError, AttributeError):
                    continue
                if comp:
                    counts[nz.search_key(comp.split(",", 1)[0])] += 1
    return {k for k, n in counts.items() if n >= 3 and len(k) > 2}


def _quality(meta: dict, res: dict) -> float:
    q = ORIGIN_SCORE.get(res["line_origin"], 1.0)
    if meta["source"] == "pdmx":
        if meta.get("n_ratings", 0) > 0 and meta.get("rating", 0) > 0:
            q += 0.35 * (meta["rating"] - 3.5)
        q += 0.25 * math.log10(meta.get("views", 0) + 1) + 0.3 * math.log10(meta.get("favorites", 0) + 1)
        if meta.get("is_draft"):
            q -= 0.6
    else:
        q += 0.35 * math.log10(meta.get("popularity", 0) + 1) + (0.4 if meta.get("is_first_setting") else 0)
    notes = res.get("notes", 0)
    if notes < 16:
        q -= 1.5
    if res.get("bars", 0) < 4:
        q -= 0.8
    if notes and res.get("out_of_range", 0) / notes > 0.05:
        q -= 1.2
    if res.get("seconds", 0) > 20 * 60:
        q -= 0.5
    # a melody that spans more than three octaves or keeps leaping by two octaves is usually an extraction
    # artefact (top line hopping between melody and accompaniment), not something to play on the flute
    span = res.get("hi", 0) - res.get("lo", 0)
    if span > 36:
        q -= 1.0
    if res.get("max_leap", 0) > 24 and res["line_origin"] in ("piano_top", "top_part"):
        q -= 0.6
    if res.get("mean_leap", 0) > 5:
        q -= 0.8
    return round(q, 3)


def _popularity(meta: dict) -> float:
    if meta["source"] == "pdmx":
        return meta.get("views", 0) + 20 * meta.get("favorites", 0)
    return 40 * meta.get("popularity", 0)


def build(out: Path) -> None:
    t0 = time.time()
    st = sqlite3.connect(STAGING)
    rows = st.execute("SELECT key, meta, result FROM setting WHERE ok=1").fetchall()
    print(f"settings ok: {len(rows)}", flush=True)
    items: dict[str, dict] = {}
    for key, meta_s, res_s in rows:
        meta, res = json.loads(meta_s), json.loads(res_s)
        composer, hint = nz.clean_composer(meta.get("composer", ""), meta.get("artist", ""))
        title = nz.clean_title(meta.get("title") or meta.get("full_title") or "", meta.get("composer", ""), meta.get("artist", ""))
        cat, tags = nz.categorize(meta, composer, hint, res["line_origin"])
        items[key] = {"meta": meta, "res": res, "title": title, "composer": composer, "category": cat,
                      "tags": tags, "tkey": nz.search_key(title), "ckey": _surname(composer),
                      "fp8": ",".join(res["fingerprint"].split(",")[:8]), "quality": _quality(meta, res)}
    # ---- group settings into works
    # 1) The Session's own tune ids are authoritative.
    # 2) Same normalised title + compatible composer + similar opening melody (interval edit distance <= 3 over
    #    the first 12 intervals) -> same work. PDMX's own dedup groups are NOT used: they chain unrelated tunes.
    uf = UF()
    by_group, by_title = defaultdict(list), defaultdict(list)
    for k, it in items.items():
        uf.find(k)
        if it["meta"]["source"] == "thesession":
            by_group[it["meta"]["group"]].append(k)
        if it["tkey"]:
            by_title[it["tkey"]].append(k)
    for ks in by_group.values():
        for k in ks[1:]:
            uf.union(ks[0], k)
    # The Session's aliases ("Kesh Jig", "Kincora Jig") are more titles for the same tune
    for ks in by_group.values():
        akeys = {nz.search_key(a) for k in ks for a in items[k]["meta"].get("aliases", [])} - {items[ks[0]]["tkey"]}
        for ak in akeys:
            if ak and len(ak) > 3:
                by_title[ak].append(ks[0])

    def ivs(it):
        # fold octaves: arrangements often move a phrase up or down an octave
        return [((int(x) + 6) % 12) - 6 for x in it["res"]["fingerprint"].split(",")[:25] if x.lstrip("-").isdigit()]

    def close(a, b):
        if not a or not b:
            return False
        n = min(len(a), len(b))
        if _lev(a[:n], b[:n]) <= max(1, n // 4):
            return True
        # arrangements often add an intro: look for one opening inside the other (8 intervals, <= 1 mismatch)
        for x, y in ((a, b), (b, a)):
            if len(x) >= 8:
                head = x[:8]
                for i in range(1, len(y) - 7):
                    if sum(p != q for p, q in zip(head, y[i:i + 8])) <= 1:
                        return True
        return False

    known_early = _known_composer_surnames()
    THEME_CATS = {"Film & TV", "Video Games", "Anime", "Pop & Rock"}

    def compatible(c1, c2):
        # an uploader's name or a junk credit ("Tloz", an arranger) is not evidence of a different work: the melody decides
        return (not c1 or not c2 or c1 == c2 or c1 in ("traditional", "anonymous") or c2 in ("traditional", "anonymous")
                or c1 not in known_early or c2 not in known_early)

    # Words that alone don't identify a piece ("Minuet in G" by Bach is several different minuets).
    generic = set("""sonata sonatina sonatine minuet menuet minuetto prelude praeludium waltz walzer valse march marche etude
        study studie exercise theme song lied aria air gavotte bourree allegro andante adagio largo presto moderato rondo
        fugue fuga nocturne mazurka polonaise invention canon chorale choral hymn untitled variations variation concerto
        symphony suite partita scherzo impromptu fantasia fantasie toccata dance tanz piece pieces no op in major minor
        a b c d e f g flat sharp the of for and solo duet trio movement mvt part main title score jig reel hornpipe
        polka hymne cantata mass psalm overture intermezzo romance serenade lullaby berceuse""".split())

    def specific(tkey: str) -> bool:
        return any(len(w) >= 3 and w not in generic and not w.isdigit() for w in tkey.split())

    title_only_merges: list[tuple[str, str]] = []
    for tkey, ks in by_title.items():
        clusters: list[tuple[str, list[int], str]] = []   # (rep key, rep intervals, composer key)
        named_ok = specific(tkey)
        for k in sorted(ks, key=lambda k: -items[k]["quality"]):
            it = items[k]
            iv = ivs(it)
            for rep, riv, rc in clusters:
                same_composer = bool(it["ckey"]) and it["ckey"] == rc and rc not in ("traditional", "anonymous")
                # A specific title by the same film/game/pop composer is one piece whatever the arrangement's opening.
                # Not for classical composers: "Carmen" or "Le quattro stagioni" uploads are different excerpts.
                # Only for film/game/pop themes, where uploads differ mainly by intro. Classical and trad always need a
                # melody match: one Session composer has many tunes called "Paddy Fahey's"; "Swan Lake" uploads are
                # different numbers of the ballet.
                title_only = (same_composer and named_ok
                              and items[rep]["category"] in THEME_CATS and it["category"] in THEME_CATS
                              and items[rep]["meta"]["source"] == "pdmx" and it["meta"]["source"] == "pdmx")
                melodic = compatible(it["ckey"], rc) and close(iv, riv)
                if title_only or melodic:
                    if title_only and not melodic:
                        title_only_merges.append((it["title"], it["composer"]))
                    uf.union(rep, k)
                    break
            else:
                clusters.append((k, iv, it["ckey"]))
    print(f"title-only merges: {len(title_only_merges)}; sample: {title_only_merges[::max(1, len(title_only_merges) // 25)][:25]}", flush=True)
    known = _known_composer_surnames()
    works: dict[str, list[str]] = defaultdict(list)
    for k in items:
        works[uf.find(k)].append(k)
    print(f"works (interactive): {len(works)}", flush=True)

    # ---- difficulty: map raw scores to 1..5 by global quantiles
    raws = sorted(it["res"]["difficulty_raw"] for it in items.values())
    cuts = [raws[int(len(raws) * q)] for q in (0.2, 0.45, 0.7, 0.9)] if raws else [0, 0, 0, 0]

    def level(raw: float) -> int:
        return 1 + sum(raw > c for c in cuts)

    if out.exists():
        out.unlink()
    out.parent.mkdir(parents=True, exist_ok=True)
    db = sqlite3.connect(out)
    db.executescript("PRAGMA journal_mode=OFF; PRAGMA synchronous=OFF; PRAGMA page_size=8192;" + SCHEMA)
    vid = 0
    wid = 0
    cat_counts: Counter = Counter()
    fts_rows, tri_rows, alias_rows = [], [], []
    work_title_index: dict[tuple[str, str], int] = {}
    for root_key, keys in works.items():
        keys.sort(key=lambda k: -items[k]["quality"])
        keep = keys[:MAX_VERSIONS]
        best = items[keep[0]]
        if best["quality"] < 0:      # junk (tiny/broken/out of range)
            continue
        if re.match(r"^\s*test\b\s*[:\-]", best["title"], re.I):   # uploaders' test pieces ("TEST: K:G clef=bass")
            continue
        wid += 1
        titles = Counter(items[k]["title"] for k in keys)
        title = best["title"] if titles[best["title"]] * 2 >= titles.most_common(1)[0][1] else titles.most_common(1)[0][0]
        comps = Counter(items[k]["composer"] for k in keys if items[k]["composer"])
        # weighted vote: a real (IMSLP-known) composer outweighs arranger/artist credits
        votes = {c: n + (3 if _surname(c) in known else 0) + (1 if c == "Traditional" else 0) for c, n in comps.items()}
        composer = max(votes, key=lambda c: (votes[c], comps[c])) if votes else ""
        # an unknown name credited on a small minority of versions is usually an arranger or a performer
        if composer and _surname(composer) not in known and composer != "Traditional" and comps[composer] * 3 < len(keys):
            composer = ""
        # a composer named on only a minority of settings (e.g. one Session user's credit) is not trusted
        if composer and comps[composer] * 2 < len(keys) and all(items[k]["meta"]["source"] == "thesession" for k in keys):
            composer = "Traditional"
        elif not composer and any(items[k]["meta"]["source"] == "thesession" for k in keys):
            composer = "Traditional"
        cats = Counter(items[k]["category"] for k in keys)
        category = best["category"] if best["category"] != "Other" else cats.most_common(1)[0][0]
        tags = sorted({t for k in keys for t in items[k]["tags"] if t})
        aliases = sorted({a for k in keys for a in items[k]["meta"].get("aliases", [])} |
                         {items[k]["title"] for k in keys} - {title})[:30]
        popularity = sum(_popularity(items[k]["meta"]) for k in keys)
        br = best["res"]
        version_ids = []
        work_seconds = br["seconds"]
        best_has_acc = 0
        for rank, k in enumerate(keep):
            it = items[k]
            r, m = it["res"], it["meta"]
            vid += 1
            version_ids.append(vid)
            mei, acc = st.execute("SELECT mei_z, accomp_z FROM setting WHERE key=?", (k,)).fetchone()
            # performed length: repeats and 1st/2nd endings played as written (staging measured written notes only)
            try:
                secs = round(r["seconds"] * repeat_factor(zlib.decompress(mei).decode("utf-8", "replace")), 1)
            except zlib.error:
                secs = r["seconds"]
            if rank == 0:
                work_seconds = secs
            suspect = int(m["source"] == "pdmx" and it["category"] in ("Pop & Rock", "Film & TV", "Video Games", "Anime"))
            db.execute("INSERT INTO version VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)", (
                vid, wid, rank, m["source"], m["source_id"], m.get("url", ""), m.get("license", ""), it["title"],
                it["composer"], r["line_origin"], r["octave_shift"], r["key"], r["fifths"], r["mode"], r["meter"],
                r["tempo_bpm"], int(r["tempo_from_score"]), r["bars"], secs, r["notes"], r["lo"], r["hi"],
                r["out_of_range"], level(r["difficulty_raw"]), it["quality"], int(bool(acc)), int(r["has_lyrics"]),
                r["pages"], suspect, r["n_parts"], json.dumps(r["part_names"]), r.get("fingerprint", "")))
            db.execute("INSERT INTO blob VALUES (?,?,?)", (vid, mei, acc))
            if rank == 0:
                best_has_acc = int(bool(acc))
        db.execute("INSERT INTO work(id,title,composer,category,tags,popularity,kind,best_version,n_versions,difficulty,key,meter,seconds,has_accomp,line_origin,imslp_id,sort_title) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)", (
            wid, title, composer, category, json.dumps(tags), popularity, "interactive", version_ids[0], len(keep),
            level(br["difficulty_raw"]), br["key"], br["meter"], work_seconds, best_has_acc,
            br["line_origin"], None, nz.search_key(title)))
        cat_counts[category] += 1
        fts_rows.append((wid, title, " ".join(aliases), composer, " ".join(tags + [category])))
        tri_rows.append((wid, f"{title} {composer}"))
        alias_rows += [(wid, a) for a in aliases]
        work_title_index.setdefault((nz.search_key(title), _surname(composer)), wid)
        if wid % 20000 == 0:
            print(f"  wrote {wid} works", flush=True)
            db.commit()

    # ---- IMSLP flute works (PDF tier) + link to interactive works
    n_imslp = 0
    wt_cache = RAW / "imslp" / "flute_wikitext.jsonl"
    original_flute: set[str] = set()
    cats_file = RAW / "imslp" / "flute_categories.json"
    if cats_file.exists():
        for cat, members in json.loads(cats_file.read_text()).items():
            if cat.startswith("Category:For "):
                original_flute.update(members)
    pageid_by_title: dict[str, int] = {}
    if (RAW / "imslp" / "works.jsonl").exists():
        for line in (RAW / "imslp" / "works.jsonl").open(encoding="utf-8"):
            try:
                rec = json.loads(line)
                pid = rec.get("intvals", {}).get("pageid", "")
                if str(pid).isdigit():
                    pageid_by_title[rec["id"]] = int(pid)
            except (ValueError, KeyError, AttributeError):
                continue
    if wt_cache.exists():
        seen_pages = set()
        for line in wt_cache.open(encoding="utf-8"):
            rec = json.loads(line)
            if rec["title"] in seen_pages:
                continue
            seen_pages.add(rec["title"])
            w = imslp.parse_work(rec["title"], rec["text"])
            if w is None or not any(f.kind == "pdf" for f in w.files):
                continue
            n_imslp += 1
            iid = pageid_by_title.get(rec["title"], 900_000_000 + n_imslp)   # IMSLP page id (stable across builds)
            composer = " ".join(reversed([p.strip() for p in w.composer.split(",", 1)])) if "," in w.composer else w.composer
            files = [f.__dict__ for f in w.files if f.kind in ("pdf", "source", "midi")]
            db.execute("INSERT INTO imslp_work VALUES (?,?,?,?,?,?,?,?,?,?)", (
                iid, w.title, w.work_title, composer, w.opus, w.year, w.instrumentation, w.piece_style, w.tags,
                json.dumps(files)))
            # IMSLP's page title is canonical and specific ("Flute Concerto in D major, K.314/285d"); its "Work Title"
            # field is often generic ("Flute Concerto"). Show the page title, link by either.
            pm = imslp._TITLE_RE.match(rec["title"])
            display = (pm.group(1).strip() if pm else "") or w.work_title
            link = (work_title_index.get((nz.search_key(w.work_title), _surname(composer)))
                    or work_title_index.get((nz.search_key(display), _surname(composer))))
            if link:
                # IMSLP's composer name is canonical ("Claude Debussy" rather than an uploader's "Cl. Debussy")
                db.execute("UPDATE work SET imslp_id=?, composer=CASE WHEN length(?) > length(coalesce(composer,'')) THEN ? ELSE composer END WHERE id=?",
                           (iid, composer, composer, link))
                if rec["title"] in original_flute:   # written for flute (IMSLP "For flute…" categories)
                    db.execute("UPDATE work SET category='Flute Repertoire' WHERE id=?", (link,))
                continue
            wid += 1
            pop = 30.0 * len(files)
            cat = "Études & Exercises" if re.search(r"[ée]tude|stud|exercis|übung|method", f"{w.work_title} {w.tags}", re.I) else "Flute Repertoire"
            db.execute("INSERT INTO work(id,title,composer,category,tags,popularity,kind,best_version,n_versions,difficulty,key,meter,seconds,has_accomp,line_origin,imslp_id,sort_title) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)", (
                wid, display, composer, cat, json.dumps([w.instrumentation, w.piece_style]), pop, "pdf",
                None, 0, None, "", "", None, 0, "", iid, nz.search_key(display)))
            cat_counts[cat] += 1
            alts = [a for a in w.alt_titles + ([w.work_title] if w.work_title != display else []) if a]
            fts_rows.append((wid, display, " ".join(alts + [w.opus]), composer,
                             f"{cat} {w.instrumentation} {w.tags}"))
            tri_rows.append((wid, f"{w.work_title} {composer}"))
            alias_rows += [(wid, a) for a in alts]
    print(f"imslp flute works: {n_imslp}", flush=True)

    # ---- IMSLP general worklist (fallback: any classical work, PDF not flute-specific)
    n_other = 0
    wl = RAW / "imslp" / "works.jsonl"
    flute_titles = {r[0] for r in db.execute("SELECT page_title FROM imslp_work")}
    seen_ids = {r[0] for r in db.execute("SELECT id FROM imslp_work")}
    other_rows: list[tuple] = []
    if wl.exists():
        for line in wl.open(encoding="utf-8"):
            rec = json.loads(line)
            iv = rec.get("intvals", {})
            page = rec.get("id", "")
            if not page or page in flute_titles:
                continue
            title = iv.get("worktitle") or page
            pid = int(iv["pageid"]) if str(iv.get("pageid", "")).isdigit() else None
            if pid in seen_ids:
                pid = None
            comp_raw = iv.get("composer", "")
            composer = " ".join(reversed([p.strip() for p in comp_raw.split(",", 1)])) if "," in comp_raw else comp_raw
            wid += 1
            n_other += 1
            db.execute("INSERT INTO work(id,title,composer,category,tags,popularity,kind,best_version,n_versions,difficulty,key,meter,seconds,has_accomp,line_origin,imslp_id,sort_title) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)", (
                wid, title, composer, "Classical", "[]", 0.0, "pdf_other", None, 0, None, "", "", None, 0, "",
                pid, nz.search_key(title)))
            if pid is not None:
                other_rows.append((pid, page, title, composer, iv.get("icatno", ""), "", "", "", "", "[]"))
            fts_rows.append((wid, title, iv.get("icatno", ""), composer, "imslp score"))
    db.executemany("INSERT OR IGNORE INTO imslp_work VALUES (?,?,?,?,?,?,?,?,?,?)", other_rows)
    print(f"imslp other works: {n_other}", flush=True)

    # exact performed durations (what the app will actually play); estimates stay where timing fails
    db.commit()
    td = time.time()
    timed, cached, failed = durations.apply(db, ROOT / "data" / "work" / "durations_cache.sqlite")
    print(f"durations: {timed} timed, {cached} cached, {failed} kept estimates ({time.time()-td:.0f}s)", flush=True)

    # ranking boost used by search: popularity + tier (interactive > IMSLP flute PDF > other IMSLP)
    db.execute("""UPDATE work SET boost = 0.45 * ln(popularity + 1)
                  + CASE kind WHEN 'interactive' THEN 2.5 WHEN 'pdf' THEN 1.5 ELSE -3.0 END
                  + CASE category WHEN 'Flute Repertoire' THEN 1.0 WHEN 'Études & Exercises' THEN 0.4 ELSE 0 END
                  + 0.15 * coalesce(n_versions, 0)""")
    db.executemany("INSERT INTO work_fts(rowid, title, aliases, composer, tags) VALUES (?,?,?,?,?)", fts_rows)
    db.executemany("INSERT INTO work_tri(rowid, text) VALUES (?,?)", tri_rows)
    db.executemany("INSERT INTO alias VALUES (?,?)", alias_rows)
    for i, c in enumerate(nz.CATEGORIES):
        db.execute("INSERT INTO category VALUES (?,?,(SELECT count(*) FROM work WHERE category=? AND kind != 'pdf_other'))", (c, i, c))
    meta = {"schema": SCHEMA_VERSION, "built": time.strftime("%Y-%m-%dT%H:%M:%S"), "works": wid,
            "versions": vid, "sources": "PDMX (CC-BY-4.0); The Session (ODbL); IMSLP metadata"}
    db.executemany("INSERT INTO meta VALUES (?,?)", [(k, str(v)) for k, v in meta.items()])
    db.executescript(INDEXES)
    db.execute("INSERT INTO work_fts(work_fts) VALUES('optimize')")
    db.commit()
    db.execute("VACUUM")
    db.close()
    print(f"built {out} in {time.time()-t0:.0f}s: works={wid} versions={vid} "
          f"size={out.stat().st_size/1e6:.0f} MB; categories={dict(cat_counts)}", flush=True)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT)
    build(ap.parse_args().out)
