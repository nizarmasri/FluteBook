import zlib

from flutebook_builder import extract, musicxml as mx
from flutebook_builder.process import process_musicxml

import scores


def _line_midis(res):
    mei = zlib.decompress(res.mei_z).decode()
    return mei


def test_flute_part_is_chosen_and_piano_becomes_accompaniment():
    r = process_musicxml(scores.flute_and_piano())
    assert r.ok, r.error
    assert r.line_origin == "flute_part"
    assert r.n_parts == 2
    assert r.octave_shift == 0
    assert (r.lo, r.hi) == (72, 83)
    assert r.accomp_midi_z, "piano part should be exported as accompaniment MIDI"
    assert zlib.decompress(r.accomp_midi_z)[:4] == b"MThd"


def test_piano_solo_reduces_to_top_voice_of_right_hand():
    root = mx.parse(scores.piano_solo())
    choice = extract.choose_line(mx.parts(root))
    assert choice.origin == "piano_top"
    doc = extract.reduce_to_line(root, choice)
    seq = mx.melody_sequence(mx.parts(doc)[0])
    assert [m for m, _ in seq] == [76, 74, 72, 74, 76, 76]   # E5 D5 C5 D5 | E5 E5 (chord tops kept)
    assert doc.find(".//backup") is None
    assert doc.find(".//staves") is None
    assert all(c.findtext("sign") == "G" for c in doc.iter("clef"))
    r = process_musicxml(scores.piano_solo())
    assert r.ok and r.line_origin == "piano_top" and r.accomp_midi_z


def test_transposing_instrument_is_analysed_at_concert_pitch():
    r = process_musicxml(scores.clarinet_bb())
    assert r.ok, r.error
    assert (r.lo, r.hi) == (72, 84)            # written D5..D6 sounds C5..C6
    mei = zlib.decompress(r.mei_z).decode()
    assert 'pname="c"' in mei                  # MEI is at sounding pitch


def test_bass_clef_line_is_raised_into_flute_range_with_treble_clef():
    r = process_musicxml(scores.cello_line())
    assert r.ok, r.error
    assert r.octave_shift == 2                 # C3..C4 -> C5..C6 sits in the sweet range
    assert (r.lo, r.hi) == (72, 84)
    assert r.out_of_range == 0
    mei = zlib.decompress(r.mei_z).decode()
    assert 'shape="F"' not in mei


def test_voice_part_preferred_over_accompaniment_and_lyrics_kept():
    r = process_musicxml(scores.song_with_lyrics())
    assert r.ok, r.error
    assert r.line_origin == "melody_part"
    assert r.has_lyrics
    assert r.octave_shift == 0                 # G4..A4 already sits in the flute sweet range


def test_best_octave_shift_prefers_no_shift_when_in_range():
    assert extract.best_octave_shift([74, 76, 79, 81]) == 0
    assert extract.best_octave_shift([98, 100, 103]) == -1
    assert extract.best_octave_shift([]) == 0


def test_key_names_include_modal_tonic():
    from flutebook_builder.process import key_name
    assert key_name(2, "dorian") == "E dorian"
    assert key_name(2, "mixolydian") == "A mixolydian"
    assert key_name(1, "major") == "G major"
    assert key_name(-3, "minor") == "C minor"
    assert key_name(-1, "major") == "F major"
    assert key_name(0, "minor") == "A minor"
