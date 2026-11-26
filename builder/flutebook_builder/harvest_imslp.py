"""Harvest IMSLP metadata into data/raw/imslp/ (resumable). Run: uv run python -m flutebook_builder.harvest_imslp"""
from __future__ import annotations

import json
from pathlib import Path

from .sources import imslp

RAW = Path(__file__).resolve().parents[1] / "data" / "raw" / "imslp"


def main() -> None:
    RAW.mkdir(parents=True, exist_ok=True)
    cats_file = RAW / "flute_categories.json"
    if cats_file.exists():
        cats = json.loads(cats_file.read_text())
    else:
        cats = {c: imslp.category_members(c) for c in imslp.FLUTE_CATEGORIES}
        cats_file.write_text(json.dumps(cats))
    titles = sorted({t for v in cats.values() for t in v})
    print("flute-related works:", len(titles), {k: len(v) for k, v in cats.items()}, flush=True)
    imslp.fetch_wikitexts(titles, RAW / "flute_wikitext.jsonl")
    people = imslp.worklist(1, RAW / "people.jsonl")
    print("people:", len(people), flush=True)
    works = imslp.worklist(2, RAW / "works.jsonl")
    print("works:", len(works), flush=True)


if __name__ == "__main__":
    main()
