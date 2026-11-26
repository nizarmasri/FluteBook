import Foundation
import FluteCore

/// One loaded piece: Verovio toolkit + derived performance data (notes in played order, page of each note).
public final class ScoreSession {
    public enum ViewMode: String, Sendable { case spread, scroll }
    public struct Layout: Equatable, Sendable {
        public var pageWidthPx: Double
        public var pageHeightPx: Double
        public var zoom: Double          // 1.0 = default staff size
        public var mode: ViewMode
        public init(pageWidthPx: Double, pageHeightPx: Double, zoom: Double, mode: ViewMode) {
            self.pageWidthPx = pageWidthPx; self.pageHeightPx = pageHeightPx; self.zoom = zoom; self.mode = mode
        }
    }

    public let mei: String
    public private(set) var transpose = 0
    public private(set) var pages: [String] = []
    public private(set) var timemap: Timemap
    public private(set) var notes: [ScoreNote] = []
    public private(set) var pageOfNote: [String: Int] = [:]
    public private(set) var layout: Layout?
    private let engine = NotationEngine()

    public static let baseScale = 42.0

    /// `defaultTempo` (quarter notes per minute) applies when the score itself has no tempo: the library's practice
    /// tempo for the piece (e.g. a jig at dotted-quarter 100), which its listed duration is also based on.
    public init(mei: String, transpose: Int = 0, defaultTempo: Double? = nil) throws {
        self.mei = Self.withTempo(Self.forFlute(mei), defaultTempo)
        timemap = try Timemap(json: "[]")
        try load(transpose: transpose)
    }

    static func withTempo(_ mei: String, _ bpm: Double?) -> String {
        guard let bpm, bpm >= 20, bpm <= 400, !mei.contains("midi.bpm"), !mei.contains("<tempo"),
              let r = mei.range(of: "<scoreDef") else { return mei }
        return mei.replacingCharacters(in: r, with: "<scoreDef midi.bpm=\"\(Int(bpm.rounded()))\"")
    }

    /// Strip what a flutist doesn't read from a single-line part: chord symbols, instrument labels,
    /// piano pedalling and keyboard fingerings.
    public static func forFlute(_ mei: String) -> String {
        var out = mei
        let patterns = [
            #"<harm\b[^>]*/>"#, #"<harm\b[^>]*>.*?</harm>"#,
            #"<label\b[^>]*>.*?</label>"#, #"<labelAbbr\b[^>]*>.*?</labelAbbr>"#,
            #"<pedal\b[^>]*/>"#, #"<pedal\b[^>]*>.*?</pedal>"#,
            #"<fing\b[^>]*>.*?</fing>"#,
        ]
        for p in patterns {
            guard let re = try? NSRegularExpression(pattern: p, options: [.dotMatchesLineSeparators]) else { continue }
            out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: "")
        }
        // The extracted line is always in treble clef: clef "changes" inside the music (left over from a piano
        // part's hand changes) are redundant clutter. Keep the initial clef in the first scoreDef.
        if let body = out.range(of: "<section") {
            var rest = String(out[body.lowerBound...])
            if let re = try? NSRegularExpression(pattern: #"<clef\b[^>]*shape="G"[^>]*line="2"[^>]*/>"#) {
                rest = re.stringByReplacingMatches(in: rest, range: NSRange(rest.startIndex..., in: rest), withTemplate: "")
            }
            out = String(out[..<body.lowerBound]) + rest
        }
        return out
    }

    public static func interval(forSemitones n: Int) -> String {
        if n == 0 { return "" }
        let names = [1: "m2", 2: "M2", 3: "m3", 4: "M3", 5: "P4", 6: "A4", 7: "P5", 8: "m6", 9: "M6", 10: "m7", 11: "M7", 12: "P8"]
        if let name = names[abs(n)] { return (n < 0 ? "-" : "") + name }
        return String(n)
    }

    public func load(transpose: Int) throws {
        self.transpose = transpose
        engine.setOptions(["transpose": Self.interval(forSemitones: transpose), "breaks": "auto", "header": "none",
                           "footer": "none", "svgViewBox": true, "scale": Self.baseScale])
        guard engine.load(mei) else { throw NSError(domain: "Score", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not load the score"]) }
        _ = engine.midiBase64()   // populates timing tables used by getMIDIValuesForElement
        timemap = try Timemap(json: engine.timemapJSON(includeMeasures: true))
        var pitchCache: [String: Int] = [:]
        notes = timemap.notes { id in
            if let p = pitchCache[id] { return p }
            let json = self.engine.toolkit.getMIDIValuesForElement(id)
            guard let d = json.data(using: .utf8), let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let p = (obj["pitch"] as? NSNumber)?.intValue, p > 0 else { return nil }
            pitchCache[id] = p
            return p
        }
        // Repeats are expanded in performance order with ids like "abc-rend2"; the engraved SVG only has "abc".
        for i in notes.indices { notes[i].id = Self.engravedID(notes[i].id) }
        pages = []
        layout = nil
    }

    /// Lay the score out for a viewport and return SVG pages.
    @discardableResult
    public func layout(_ l: Layout) -> [String] {
        let scale = Self.baseScale * l.zoom
        let pw = max(400, l.pageWidthPx * 100 / scale)
        let ph = l.mode == .scroll ? 60000 : max(400, l.pageHeightPx * 100 / scale)
        engine.setOptions(["pageWidth": Int(pw), "pageHeight": Int(ph), "scale": Int(scale.rounded()),
                           "adjustPageHeight": l.mode == .scroll, "justifyVertically": false,
                           "pageMarginTop": 60, "pageMarginBottom": 40, "pageMarginLeft": 50, "pageMarginRight": 50,
                           "spacingSystem": 14, "breaks": "auto", "svgViewBox": true, "header": "none", "footer": "none",
                           "svgAdditionalAttribute": ["measure@n"]])
        engine.redoLayout(["resetCache": false])
        pages = (1...max(1, engine.pageCount)).map { engine.svg(page: $0) }
        pageOfNote = Self.noteIDsByPage(pages)
        layout = l
        return pages
    }

    public static func engravedID(_ id: String) -> String {
        guard let r = id.range(of: #"-rend\d+$"#, options: .regularExpression) else { return id }
        return String(id[..<r.lowerBound])
    }

    /// Note ids are already in each page's SVG: `<g id="…" class="note">`.
    static func noteIDsByPage(_ pages: [String]) -> [String: Int] {
        var map: [String: Int] = [:]
        let pattern = try! NSRegularExpression(pattern: #"<g id="([^"]+)" class="note[ "]"#)
        for (i, svg) in pages.enumerated() {
            let ns = svg as NSString
            for m in pattern.matches(in: svg, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges > 1 {
                let id = ns.substring(with: m.range(at: 1))
                if map[id] == nil { map[id] = i + 1 }
            }
        }
        return map
    }

    public var pitches: [Int] { notes.map(\.midi) }
    public var durationMs: Double { timemap.durationMs }
}
