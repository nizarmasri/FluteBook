import json
from pathlib import Path

from flutebook_builder.sources.imslp import parse_work

SAMPLE = Path(__file__).parents[1] / "data/raw/imslp/sample_syrinx.json"


def test_parse_syrinx_page():
    d = json.loads(SAMPLE.read_text())
    text = list(d["query"]["pages"].values())[0]["revisions"][0]["*"]
    w = parse_work("Syrinx, CD 137 (Debussy, Claude)", text)
    assert w.work_title == "Syrinx"
    assert w.composer == "Debussy, Claude"
    assert w.year == "1913"
    assert w.instrumentation == "flute"
    pdfs = [f for f in w.files if f.kind == "pdf"]
    assert len(pdfs) >= 9
    assert any(f.image_type == "Typeset" for f in pdfs)
    assert any("Jobert" in f.publisher for f in pdfs)
    assert any(f.kind == "source" for f in w.files)          # WIMA engraving zip
