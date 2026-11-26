import XCTest
@testable import FluteEngine

final class MelodySearchTests: XCTestCase {
    func testFindsTuneFromOpeningInAnyKeyWithAWrongNote() {
        // work 1: "Ode to Joy" E E F G G F E D C C D E E D D
        let ode = [64, 64, 65, 67, 67, 65, 64, 62, 60, 60, 62, 64, 64, 62, 62]
        let fp = { (p: [Int]) in zip(p.dropFirst(), p).map { String($0 - $1) }.joined(separator: ",") }
        let twinkle = [60, 60, 67, 67, 69, 69, 67, 65, 65, 64, 64, 62, 62, 60]
        let idx = MelodyIndex(rows: [(1, fp(ode)), (2, fp(twinkle))])
        // played a fourth higher, with one wrong note
        var played = ode.prefix(9).map { $0 + 5 }
        played[4] += 1
        let r = idx.search(pitches: Array(played))
        XCTAssertEqual(r.first?.work, 1)
        // starting one note late (missed the first note)
        XCTAssertEqual(idx.search(pitches: Array(twinkle.dropFirst().prefix(8))).first?.work, 2)
        XCTAssertTrue(idx.search(pitches: [60, 61, 60, 61]).isEmpty, "too short to search")
    }
}

final class MelodySearchLibraryTests: XCTestCase {
    func testWholeLibrarySearchIsFastAndFindsTheKesh() throws {
        let url = EngineTests.libraryURL
        guard FileManager.default.fileExists(atPath: url.path) else { throw XCTSkip("no library") }
        let lib = try LibraryStore(url: url)
        var t = Date()
        let idx = lib.melodyIndex()
        print("MELODY index \(idx.count) tunes in \(Int(Date().timeIntervalSince(t) * 1000)) ms")
        let kesh = [65, 65, 67, 69, 67, 67, 69, 72, 74, 72, 72]   // The Kesh, a tone low
        // Greensleeves as everyone plays it (A C D E F E D B G A B C A), a fourth up, one wrong note
        var gs = [69, 72, 74, 76, 77, 76, 74, 71, 67, 69, 71, 72, 69].map { $0 + 5 }
        gs[6] += 1
        let g = lib.works(ids: idx.search(pitches: gs).prefix(5).map(\.work)).map(\.title)
        print("MELODY greensleeves: \(g)")
        XCTAssertTrue(g.contains { $0.lowercased().contains("greensleeves") }, "\(g)")
        t = Date()
        let r = idx.search(pitches: kesh)
        let ms = Date().timeIntervalSince(t) * 1000
        let titles = lib.works(ids: r.prefix(5).map(\.work)).map(\.title)
        print("MELODY search \(Int(ms)) ms, \(r.count) hits: \(titles)")
        XCTAssertTrue(titles.contains { $0.lowercased().contains("kesh") }, "\(titles)")
        #if !DEBUG
        XCTAssertLessThan(ms, 1500)   // ~130 ms in release; debug builds are ~100x slower
        #endif
    }
}
