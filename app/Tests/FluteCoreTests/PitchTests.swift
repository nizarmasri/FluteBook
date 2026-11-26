import XCTest
@testable import FluteCore

final class PitchTests: XCTestCase {
    func testNamesAndFrequency() {
        XCTAssertEqual(Pitch.name(72), "C5")
        XCTAssertEqual(Pitch.name(70, preferFlats: true), "B♭4")
        XCTAssertEqual(Pitch.frequency(midi: 69), 440, accuracy: 1e-9)
        XCTAssertEqual(Pitch.midi(frequency: 523.2511), 72, accuracy: 1e-3)
    }

    func testDetectorAcrossFluteRange() {
        for midi in [59, 62, 67, 72, 76, 81, 86, 91, 96, 98] {
            let audio = TestSignals.render([.init(midi: midi, durationMs: 400)], vibratoCents: 15)
            let det = PitchDetector()
            let frames = det.process(audio).filter { $0.frequency > 0 && $0.confidence > 0.85 }
            XCTAssertGreaterThan(frames.count, 20, "no voiced frames for \(midi)")
            let med = frames.map(\.midi).sorted()[frames.count / 2]
            XCTAssertEqual(med, Double(midi), accuracy: 0.3, "midi \(midi) detected as \(med)")
        }
    }

    func testDetectorIsSilentOnSilence() {
        let det = PitchDetector()
        let frames = det.process([Float](repeating: 0, count: 48_000))
        XCTAssertTrue(frames.allSatisfy { $0.frequency == 0 })
    }

    func testRangeFit() {
        XCTAssertEqual(RangeFit.bestOctaveShift([48, 50, 52, 55]), 2)
        XCTAssertEqual(RangeFit.bestOctaveShift([74, 76, 79]), 0)
        XCTAssertEqual(RangeFit.outOfRange([58, 60, 97], shift: 0), 2)
    }
}
