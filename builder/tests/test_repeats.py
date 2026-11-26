from flutebook_builder.repeats import performed_bars


def m(left="", right=""):
    a = (f' left="{left}"' if left else "") + (f' right="{right}"' if right else "")
    return f"<measure n=\"x\"{a}><staff/></measure>"


def test_no_repeats():
    assert performed_bars("<section>" + m() * 8 + "</section>") == (8, 8)


def test_aabb_tune():
    a = m("rptstart") + m() * 6 + m(right="rptend")
    b = m("rptstart") + m() * 6 + m(right="rptend")
    assert performed_bars(a + b) == (16, 32)


def test_implicit_start_and_first_second_endings():
    body = m() * 6 + '<ending n="1">' + m() + m(right="rptend") + '</ending><ending n="2">' + m() + m() + "</ending>" + m() * 4
    # 6 + 2 (1st ending) + 6 + 2 (2nd ending) + 4
    assert performed_bars(body) == (14, 20)


def test_rptboth():
    s = m() * 3 + m(right="rptboth") + m() * 3 + m(right="rptend")
    assert performed_bars(s) == (8, 16)


def test_with_tempo_matches_app_rule():
    from flutebook_builder.durations import with_tempo
    assert with_tempo('<scoreDef meter.count="4">', 96.0) == '<scoreDef midi.bpm="96" meter.count="4">'
    assert with_tempo('<scoreDef midi.bpm="80"><tempo/>', 96.0).count("midi.bpm") == 1
    assert with_tempo('<scoreDef>', None) == '<scoreDef>'
