import AVFoundation
import XCTest
@testable import FluteCore
@testable import FluteEngine

/// Follow mode against a real human performance (public-domain Commons recording), processed offline.
/// Set FLUTEBOOK_RECORDING=<wav> and FLUTEBOOK_RECORDING_QUERY=<search> to run.
final class RealRecordingTests: XCTestCase {
    func testFollowsRealRecording() throws {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["FLUTEBOOK_RECORDING"], let query = env["FLUTEBOOK_RECORDING_QUERY"] else { throw XCTSkip("no recording") }
        let lib = try LibraryStore(url: EngineTests.libraryURL)
        let w = try XCTUnwrap(lib.search(query, filters: .init(interactiveOnly: true)).first)
        let v = try XCTUnwrap(lib.versions(work: w.id).first)
        let session = try ScoreSession(mei: try XCTUnwrap(lib.score(version: v.id)).mei)
        let notes = session.notes

        let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
        let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buf)
        let samples = Array(UnsafeBufferPointer(start: buf.floatChannelData![0], count: Int(buf.frameLength)))
        let det = PitchDetector(sampleRate: file.processingFormat.sampleRate)
        let seg = NoteSegmenter()
        let follower = ScoreFollower(notes: notes)
        var trace: [(Double, Int)] = []
        var lostFrames = 0, frames = 0
        var onsets = 0
        for chunkStart in stride(from: 0, to: samples.count, by: 1024) {
            let chunk = Array(samples[chunkStart..<min(samples.count, chunkStart + 1024)])
            for f in det.process(chunk) {
                if let o = seg.process(f) {
                    onsets += 1
                    let st = follower.onset(midi: o.midi, wallMs: f.timeMs)
                    if let i = st.index { trace.append((f.timeMs, i)) }
                }
            }
            frames += 1
            if follower.state.lost { lostFrames += 1 }
        }
        let final = follower.state.index ?? -1
        let maxIdx = trace.map(\.1).max() ?? -1
        // monotonic progress: count backward jumps of more than a few notes
        var backJumps = 0
        for k in 1..<max(1, trace.count) where trace[k].1 < trace[k - 1].1 - 3 { backJumps += 1 }
        let report = "notes=\(notes.count) onsets=\(onsets) final=\(final) max=\(maxIdx) lost=\(Int(100 * Double(lostFrames) / Double(max(1, frames))))% backJumps=\(backJumps)"
        print("REALREC", w.title, report)
        for k in stride(from: 0, to: trace.count, by: max(1, trace.count / 12)) { print("REALREC trace t=\(Int(trace[k].0 / 1000))s idx=\(trace[k].1)") }
        XCTAssertGreaterThan(Double(maxIdx) / Double(notes.count), 0.85, report)
    }
}
