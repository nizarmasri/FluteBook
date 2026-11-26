import XCTest
@testable import FluteEngine

/// Search acceptance: each query must put a matching title (and composer, where it matters) in the top 3.
final class SearchQualityTests: XCTestCase {
    struct Case { let q: String; let title: String; let composer: String? }
    static let cases: [Case] = [
        .init(q: "syrinx", title: "syrinx", composer: "debussy"),
        .init(q: "badinerie", title: "badinerie", composer: nil),
        .init(q: "bwv 1013", title: "partita", composer: "bach"),
        .init(q: "andersen op 30", title: "etude", composer: "andersen"),
        .init(q: "mozart flute concerto", title: "concerto", composer: "mozart"),
        .init(q: "faure fantaisie", title: "fantaisie", composer: "faur"),
        .init(q: "blessed spirits", title: "spirits", composer: nil),
        .init(q: "clair de lune", title: "clair de lune", composer: "debussy"),
        .init(q: "the swan saint saens", title: "swan|cygne", composer: "saint"),
        .init(q: "silent night", title: "silent night", composer: nil),
        .init(q: "greensleeves", title: "greensleeves", composer: nil),
        .init(q: "song of storms", title: "song of storms", composer: "kondo"),
        .init(q: "schindlers list", title: "schindler", composer: "williams"),
        .init(q: "misty mountains", title: "misty mountain", composer: nil),
        .init(q: "drowsy maggie", title: "drowsy maggie", composer: nil),
        .init(q: "drowsey magie", title: "drowsy maggie", composer: nil),
        .init(q: "the kesh", title: "kesh", composer: nil),
        .init(q: "danny boy", title: "danny boy|londonderry", composer: nil),
        .init(q: "londonderry air", title: "danny boy|londonderry", composer: nil),
        .init(q: "ave maria", title: "ave maria", composer: nil),
    ]

    func testAcceptanceQueries() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: EngineTests.libraryURL.path))
        let lib = try LibraryStore(url: EngineTests.libraryURL)
        var failures: [String] = []
        for c in Self.cases {
            let top = Array(lib.search(c.q).prefix(3))
            let ok = top.contains { w in
                w.title.range(of: c.title, options: [.regularExpression, .caseInsensitive, .diacriticInsensitive]) != nil &&
                (c.composer == nil || w.composer.range(of: c.composer!, options: [.caseInsensitive, .diacriticInsensitive]) != nil)
            }
            if !ok { failures.append("\(c.q) -> \(top.map { "\($0.title) | \($0.composer)" })") }
        }
        XCTAssertTrue(failures.isEmpty, "\n" + failures.joined(separator: "\n"))
    }
}
