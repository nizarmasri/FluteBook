import XCTest
@testable import FluteCore

final class FollowTests: XCTestCase {
    /// Score: a simple tune with repeated notes, 250 ms per note at score tempo.
    let tune = [72, 74, 76, 76, 77, 79, 79, 79, 77, 76, 74, 72, 74, 76, 74, 72, 71, 72]
    var notes: [ScoreNote] {
        tune.enumerated().map { ScoreNote(id: "n\($0.offset)", midi: $0.element, onMs: Double($0.offset) * 250,
                                          offMs: Double($0.offset + 1) * 250, index: $0.offset) }
    }

    func testSegmenterFindsRepeatedNotesViaTonguing() {
        let played = tune.map { TestSignals.PlayedNote(midi: $0, durationMs: 220, gapMs: 30) }
        let audio = TestSignals.render(played)
        let det = PitchDetector(), seg = NoteSegmenter()
        let onsets = det.process(audio).compactMap { seg.process($0) }
        XCTAssertEqual(onsets.map(\.midi), tune, "segmented \(onsets.map(\.midi))")
    }

    func testFollowerTracksCleanPerformanceAtDifferentTempo() {
        let f = ScoreFollower(notes: notes)
        for (i, m) in tune.enumerated() { f.onset(midi: m, wallMs: Double(i) * 400) }   // played slower
        XCTAssertEqual(f.state.index, tune.count - 1)
        XCTAssertEqual(f.state.tempoRatio, 250.0 / 400.0, accuracy: 0.08)
    }

    func testFollowerToleratesWrongExtraAndSkippedNotes() {
        let f = ScoreFollower(notes: notes)
        var t = 0.0
        func play(_ m: Int) { f.onset(midi: m, wallMs: t); t += 250 }
        [72, 74, 76].forEach(play)               // correct
        play(61)                                 // wrong note (not in window)
        [76, 77].forEach(play)                   // continue
        play(77)                                 // extra repeat
        [79, 79, 79].forEach(play)
        // skip 77, 76 -> play 74
        play(74)
        XCTAssertEqual(f.state.index, 10)
        [72, 74, 76, 74, 72, 71, 72].forEach(play)
        XCTAssertEqual(f.state.index, tune.count - 1)
        XCTAssertFalse(f.state.lost)
    }

    func testFollowerResyncsAfterJumpBack() {
        let f = ScoreFollower(notes: notes)
        var t = 0.0
        for m in tune.prefix(14) { f.onset(midi: m, wallMs: t); t += 250 }
        XCTAssertEqual(f.state.index, 13)
        // player restarts from bar beginning (index 4: 77 79 79 79 77 76)
        for m in [77, 79, 79, 79, 77, 76] { f.onset(midi: m, wallMs: t); t += 250 }
        XCTAssertEqual(f.state.index, 9, "should have re-synced to the repeated phrase")
    }

    func testCursorWaitsForPlayer() {
        let f = ScoreFollower(notes: notes)
        f.onset(midi: 72, wallMs: 0)
        XCTAssertEqual(f.cursorScoreMs(wallMs: 100)!, 100, accuracy: 1)
        XCTAssertLessThan(f.cursorScoreMs(wallMs: 5000)!, notes[1].onMs)   // never runs ahead of the next note
    }

    func testEndToEndAudioFollow() {
        // render a performance with a wrong note and tempo 0.8x, run detector -> segmenter -> follower
        var played = tune.map { TestSignals.PlayedNote(midi: $0, durationMs: 290, gapMs: 25) }
        played.insert(.init(midi: 66, durationMs: 200, gapMs: 25), at: 6)
        let audio = TestSignals.render(played, seed: 7)
        let det = PitchDetector(), seg = NoteSegmenter(), f = ScoreFollower(notes: notes)
        for fr in det.process(audio) { if let o = seg.process(fr) { f.onset(midi: o.midi, wallMs: o.timeMs) } }
        XCTAssertEqual(f.state.index, tune.count - 1)
    }
}

final class NoteNamingTests: XCTestCase {
    func testLatinNamesAndKeys() {
        XCTAssertEqual(Pitch.name(69, naming: .latin), "La4")
        XCTAssertEqual(Pitch.name(60, naming: .latin), "Do4")
        XCTAssertEqual(Pitch.name(70, preferFlats: true, naming: .latin), "Si♭4")
        XCTAssertEqual(Pitch.name(66, naming: .latin), "Fa♯4")
        XCTAssertEqual(Pitch.name(67, naming: .letters), "G4")
        XCTAssertEqual(Pitch.keyName("Bb major", naming: .latin), "Si♭ major")
        XCTAssertEqual(Pitch.keyName("Bb major", naming: .letters), "B♭ major")
        XCTAssertEqual(Pitch.keyName("F# minor", naming: .latin), "Fa♯ minor")
        XCTAssertEqual(Pitch.keyName("D mixolydian", naming: .latin), "Re mixolydian")
        XCTAssertEqual(Pitch.keyName("G", naming: .latin), "Sol")
        XCTAssertEqual(Pitch.keyName("Eb", naming: .latin), "Mi♭")
        XCTAssertEqual(Pitch.keyName("", naming: .latin), "")
        XCTAssertEqual(Pitch.keyName("Atonal", naming: .latin), "Atonal", "words that merely start with A–G are left alone")
    }
}
