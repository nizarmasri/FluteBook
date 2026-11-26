import XCTest
@testable import FluteCore

final class TimemapTests: XCTestCase {
    func testNotesInPerformanceOrderWithRepeats() throws {
        let json = """
        [{"tstamp":0,"qstamp":0,"on":["a"],"tempo":100,"measureOn":"m1"},{"tstamp":600,"qstamp":1,"on":["b"],"off":["a"]},
         {"tstamp":1200,"qstamp":2,"on":["a"],"off":["b"],"measureOn":"m1"},{"tstamp":1800,"qstamp":3,"on":["b"],"off":["a"]},
         {"tstamp":2400,"qstamp":4,"off":["b"]}]
        """
        let tm = try Timemap(json: json)
        XCTAssertEqual(tm.baseTempo, 100)
        let notes = tm.notes { ["a": 72, "b": 74][$0] }
        XCTAssertEqual(notes.map(\.id), ["a", "b", "a", "b"])
        XCTAssertEqual(notes.map(\.onMs), [0, 600, 1200, 1800])
        XCTAssertEqual(notes.last?.offMs, 2400)
        XCTAssertEqual(tm.measureStarts, [0, 1200])
        XCTAssertEqual(noteIndex(at: 1300, in: notes), 2)
        XCTAssertNil(noteIndex(at: -5, in: notes))
        let clock = PlaybackClock(tempoFactor: 0.5, leadInMs: 1000)
        XCTAssertEqual(clock.wall(fromScore: 600), 2200)
        XCTAssertEqual(clock.score(fromWall: 2200), 600)
    }

    func testMIDIFileParsing() throws {
        // format 0, division 480, tempo 500000 (120 qpm), program 73, C5 on at 0 off at 480 ticks (500 ms)
        var b: [UInt8] = Array("MThd".utf8) + [0,0,0,6, 0,0, 0,1, 0x01,0xE0]
        let trk: [UInt8] = [0x00, 0xFF,0x51,0x03, 0x07,0xA1,0x20, 0x00, 0xC0, 73, 0x00, 0x90, 72, 100, 0x83,0x60, 0x80, 72, 0, 0x00, 0xFF,0x2F,0x00]
        b += Array("MTrk".utf8) + [0,0,0,UInt8(trk.count)] + trk
        let m = try MIDIFile(data: Data(b))
        XCTAssertEqual(m.programs.first?.program, 73)
        XCTAssertEqual(m.notes.count, 2)
        XCTAssertEqual(m.notes[1].ms, 500, accuracy: 0.01)
        XCTAssertTrue(m.notes[0].on && !m.notes[1].on)
    }
}
