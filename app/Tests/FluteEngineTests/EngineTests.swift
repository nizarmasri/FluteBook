import AVFoundation
import XCTest
@testable import FluteCore
@testable import FluteEngine

/// Integration tests against the real library. Uses FLUTEBOOK_LIBRARY or the dev build; skipped if missing.
final class EngineTests: XCTestCase {
    static var libraryURL: URL {
        if let p = ProcessInfo.processInfo.environment["FLUTEBOOK_LIBRARY"] { return URL(fileURLWithPath: p) }
        let dev = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("builder/data/work/FluteLibrary.dev.sqlite")
        return FileManager.default.fileExists(atPath: dev.path) ? dev : LibraryStore.defaultURL
    }

    func library() throws -> LibraryStore {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: Self.libraryURL.path), "no library built")
        return try LibraryStore(url: Self.libraryURL)
    }

    func testSearchFindsWellKnownTunes() throws {
        let lib = try library()
        XCTAssertGreaterThan(lib.totalWorks, 1000)
        for (q, expect) in [("drowsy maggie", "Drowsy Maggie"), ("kesh", "The Kesh"), ("syrinx", "Syrinx")] {
            let r = lib.search(q)
            XCTAssertEqual(r.first?.title, expect, "query \(q) -> \(r.prefix(3).map(\.title))")
        }
        XCTAssertFalse(lib.search("drowsey magie").isEmpty, "typo search should fall back to fuzzy")
        XCTAssertFalse(lib.categories().isEmpty)
    }

    func testScoreSessionLayoutAndPages() throws {
        let lib = try library()
        let w = try XCTUnwrap(lib.search("drowsy maggie").first)
        let v = try XCTUnwrap(lib.versions(work: w.id).first)
        let s = try XCTUnwrap(lib.score(version: v.id))
        let session = try ScoreSession(mei: s.mei)
        XCTAssertGreaterThan(session.notes.count, 100)
        let pages = session.layout(.init(pageWidthPx: 700, pageHeightPx: 900, zoom: 1, mode: .spread))
        XCTAssertGreaterThanOrEqual(pages.count, 1)
        XCTAssertTrue(pages[0].contains("<svg"))
        XCTAssertEqual(session.pageOfNote.count, Set(session.notes.map(\.id)).count)
        // transposition changes pitches by the interval
        let before = session.pitches
        try session.load(transpose: 2)
        XCTAssertEqual(session.pitches.first.map { $0 - 2 }, before.first)
    }

    func testSilentPlaybackRendersTheRightNotes() throws {
        let lib = try library()
        let w = try XCTUnwrap(lib.search("kesh").first)
        let v = try XCTUnwrap(lib.versions(work: w.id).first)
        let session = try ScoreSession(mei: try XCTUnwrap(lib.score(version: v.id)).mei)
        let engine = try PlaybackEngine(output: .silent)
        engine.captureRendered = true
        engine.prepare(notes: session.notes, timemap: session.timemap, accompaniment: nil, meter: v.meter, transpose: 0)
        var opts = PlaybackEngine.Options()
        opts.tempoFactor = 4      // fast: 4x speed to keep the test short
        opts.getReadyMs = 0
        opts.countInBars = 0
        let firstNotes = Array(session.notes.prefix(16))
        opts.loop = nil
        let done = expectation(description: "finished")
        engine.onFinished = { done.fulfill() }
        engine.play(fromScoreMs: 0, options: opts, leadIn: false)
        // stop after the first 16 notes
        let stopAt = firstNotes.last!.offMs / 4 / 1000 + 0.3
        DispatchQueue.main.asyncAfter(deadline: .now() + stopAt) { engine.stop(); done.fulfill() }
        wait(for: [done], timeout: 30)
        XCTAssertGreaterThan(engine.rendered.count, 1000)
        // detect pitches in the rendered audio and compare to the score
        let det = PitchDetector(sampleRate: 48_000)
        let seg = NoteSegmenter()
        seg.stableFrames = 2
        let heard = det.process(engine.rendered).compactMap { seg.process($0)?.midi }
        let expected = firstNotes.map(\.midi)
        XCTAssertGreaterThan(lcsRatio(heard, expected), 0.8, "heard \(heard.prefix(16)) expected \(expected)")
    }

    /// "Flute part" off: the flute line is silent (the player plays it); the clock still runs for the cursor.
    func testFlutePartOffIsSilentButTheCursorRuns() throws {
        let lib = try library()
        let w = try XCTUnwrap(lib.search("kesh").first)
        let v = try XCTUnwrap(lib.versions(work: w.id).first)
        let session = try ScoreSession(mei: try XCTUnwrap(lib.score(version: v.id)).mei)
        func render(melody: Bool) -> (rms: Double, pos: Double) {
            let engine = try! PlaybackEngine(output: .silent)
            engine.captureRendered = true
            engine.prepare(notes: session.notes, timemap: session.timemap, accompaniment: nil, meter: v.meter, transpose: 0)
            var o = PlaybackEngine.Options()
            o.tempoFactor = 4; o.getReadyMs = 0; o.countInBars = 0; o.melody = melody; o.metronome = false
            engine.play(fromScoreMs: 0, options: o, leadIn: false)
            Thread.sleep(forTimeInterval: 1.2)
            let pos = engine.scorePositionMs() ?? 0
            engine.stop()
            let r = engine.rendered
            return (r.isEmpty ? 0 : sqrt(r.reduce(0) { $0 + Double($1 * $1) } / Double(r.count)), pos)
        }
        let on = render(melody: true), off = render(melody: false)
        XCTAssertGreaterThan(on.rms, 0.002)
        XCTAssertLessThan(off.rms, on.rms * 0.05, "flute part should be silent")
        XCTAssertGreaterThan(off.pos, 1000, "the score clock keeps running for the cursor")
    }

    func testFollowEngineWithInjectedAudioFile() throws { try followInjected(chunk: 1024) }

    /// The microphone delivers ~100 ms buffers; several notes can arrive in one buffer.
    func testFollowEngineWithLargeMicrophoneBuffers() throws { try followInjected(chunk: 4800) }

    func followInjected(chunk: Int) throws {
        let lib = try library()
        let w = try XCTUnwrap(lib.search("kesh").first)
        let v = try XCTUnwrap(lib.versions(work: w.id).first)
        let session = try ScoreSession(mei: try XCTUnwrap(lib.score(version: v.id)).mei)
        let notes = Array(session.notes.prefix(24))
        // synthesize a performance at 80% speed with one wrong note
        var played = notes.map { TestSignals.PlayedNote(midi: $0.midi, durationMs: max(120, ($0.offMs - $0.onMs) / 0.8 - 25), gapMs: 25) }
        played.insert(.init(midi: notes[5].midi + 1, durationMs: 150, gapMs: 25), at: 6)
        let audio = TestSignals.render(played)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("follow-test.wav")
        try TestAudio.writeWAV(audio, to: url)
        let follow = FollowEngine(notes: session.notes, input: .file(url))
        follow.fileChunk = chunk
        try follow.start()
        let seconds = Double(audio.count) / 48_000 + 0.5
        let exp = expectation(description: "played")
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { exp.fulfill() }
        wait(for: [exp], timeout: seconds + 5)
        follow.stop()
        XCTAssertGreaterThanOrEqual(follow.state.index ?? -1, notes.count - 3, "follower ended at \(String(describing: follow.state.index))")
    }

    /// The path the user actually hears: realtime engine on the output device, with the final gain at zero so it is
    /// inaudible, and the mix captured just before that gain stage.
    func testRealtimeSpeakerPathMuted() throws {
        let lib = try library()
        let w = try XCTUnwrap(lib.search("kesh").first)
        let v = try XCTUnwrap(lib.versions(work: w.id).first)
        let session = try ScoreSession(mei: try XCTUnwrap(lib.score(version: v.id)).mei)
        let engine = try PlaybackEngine(output: .speakers)
        try XCTSkipIf(engine.output != .speakers, "process is locked silent")
        engine.muteOutputAndCapture()
        engine.prepare(notes: session.notes, timemap: session.timemap, accompaniment: nil, meter: v.meter, transpose: 0)
        var opts = PlaybackEngine.Options()
        opts.tempoFactor = 2
        opts.getReadyMs = 0
        opts.countInBars = 0
        let first = Array(session.notes.prefix(12))
        engine.play(fromScoreMs: 0, options: opts, leadIn: false)
        let exp = expectation(description: "played")
        DispatchQueue.main.asyncAfter(deadline: .now() + first.last!.offMs / 2 / 1000 + 0.4) { engine.stop(); exp.fulfill() }
        wait(for: [exp], timeout: 20)
        let det = PitchDetector(sampleRate: engine.renderedSampleRate)
        let seg = NoteSegmenter()
        seg.stableFrames = 2
        let heard = det.process(engine.rendered).compactMap { seg.process($0)?.midi }
        let expected = first.map(\.midi)
        XCTAssertGreaterThan(lcsRatio(heard, expected), 0.8, "heard \(heard.prefix(12)) expected \(expected)")
    }

    func testCountInOnlyWhenRequested() throws {
        let lib = try library()
        let w = try XCTUnwrap(lib.search("kesh").first)
        let v = try XCTUnwrap(lib.versions(work: w.id).first)
        let session = try ScoreSession(mei: try XCTUnwrap(lib.score(version: v.id)).mei)
        let engine = try PlaybackEngine(output: .silent)
        engine.prepare(notes: session.notes, timemap: session.timemap, accompaniment: nil, meter: v.meter, transpose: 0)
        var o = PlaybackEngine.Options()
        o.getReadyMs = 0
        o.countInBars = 1
        engine.play(fromScoreMs: 0, options: o, leadIn: false)
        // without a lead-in the music starts immediately
        Thread.sleep(forTimeInterval: 0.2)
        XCTAssertNotNil(engine.scorePositionMs())
        engine.stop()
    }

    func testSearchHandlesCatalogueNumbersAndScripts() throws {
        let lib = try library()
        XCTAssertFalse(lib.search("bwv 1013").isEmpty)
        XCTAssertFalse(lib.search("andersen op 30").isEmpty)
        XCTAssertFalse(lib.search("k314").isEmpty)
        XCTAssertEqual(LibraryStore.matchTokens("BWV1013 Op.30"), ["bwv", "1013", "op", "30"])
        XCTAssertEqual(LibraryStore.matchTokens("Чайковский"), ["чайковский"])
        _ = lib.search("Чайковский")   // must not crash or match every empty sort title
    }

    /// Accompaniment MIDI (full score minus the flute line) must line up with the flute line's timeline,
    /// including expanded repeats: it should start near the beginning and end near the end of the score.
    func testAccompanimentAlignsWithScore() throws {
        let lib = try library()
        var checked = 0
        for w in lib.search("silent night", filters: .init(interactiveOnly: true)).prefix(30) where w.hasAccompaniment {
            guard let v = lib.versions(work: w.id).first(where: \.hasAccompaniment), let s = lib.score(version: v.id),
                  let accData = s.accompaniment else { continue }
            let session = try ScoreSession(mei: s.mei)
            let acc = try MIDIFile(data: accData)
            let ons = acc.notes.filter(\.on)
            guard let firstQ = ons.map(\.quarters).min(), let lastQ = ons.map(\.quarters).max() else { continue }
            let firstMs = session.timemap.ms(atQuarters: firstQ), lastMs = session.timemap.ms(atQuarters: lastQ)
            XCTAssertLessThan(firstMs, max(4000, session.durationMs * 0.25), "\(w.title): accompaniment starts late")
            XCTAssertGreaterThan(lastMs, session.durationMs * 0.7, "\(w.title): accompaniment ends early (\(lastMs) of \(session.durationMs))")
            XCTAssertLessThan(lastMs, session.durationMs * 1.15 + 2000, "\(w.title): accompaniment runs past the end")
            checked += 1
            if checked >= 5 { break }
        }
        XCTAssertGreaterThan(checked, 0)
    }
}

/// Fraction of `expected` found in order in `heard` (longest common subsequence): robust to one merged or extra note.
func lcsRatio(_ heard: [Int], _ expected: [Int]) -> Double {
    guard !expected.isEmpty else { return 0 }
    var prev = [Int](repeating: 0, count: expected.count + 1)
    for h in heard {
        var cur = [Int](repeating: 0, count: expected.count + 1)
        for (j, e) in expected.enumerated() { cur[j + 1] = h == e ? prev[j] + 1 : max(prev[j + 1], cur[j]) }
        prev = cur
    }
    return Double(prev[expected.count]) / Double(expected.count)
}
