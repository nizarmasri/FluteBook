import Foundation

public struct WorkSummary: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable { case interactive, pdf, pdfOther = "pdf_other", imported }
    public var id: Int
    public var title: String
    public var composer: String
    public var category: String
    public var kind: Kind
    public var difficulty: Int?
    public var key: String
    public var seconds: Double?
    public var versions: Int
    public var hasAccompaniment: Bool
    public var lineOrigin: String
    public var imslpID: Int?
    public init(id: Int, title: String, composer: String, category: String, kind: Kind, difficulty: Int?, key: String,
                seconds: Double?, versions: Int, hasAccompaniment: Bool, lineOrigin: String, imslpID: Int?) {
        self.id = id; self.title = title; self.composer = composer; self.category = category; self.kind = kind
        self.difficulty = difficulty; self.key = key; self.seconds = seconds; self.versions = versions
        self.hasAccompaniment = hasAccompaniment; self.lineOrigin = lineOrigin; self.imslpID = imslpID
    }
}

public struct VersionInfo: Identifiable, Hashable, Sendable {
    public var id: Int
    public var rank: Int
    public var source: String
    public var sourceID: String
    public var url: String
    public var license: String
    public var title: String
    public var composer: String
    public var lineOrigin: String
    public var octaveShift: Int
    public var key: String
    public var meter: String
    public var tempo: Double
    public var tempoFromScore: Bool
    public var bars: Int
    public var seconds: Double
    public var notes: Int
    public var lo: Int, hi: Int
    public var difficulty: Int
    public var hasAccompaniment: Bool
    public var hasLyrics: Bool
    public var partNames: [String]

    public var originLabel: String {
        switch lineOrigin {
        case "flute_part": return "Original flute part"
        case "single_line": return "Melody"
        case "melody_part": return "Melody line"
        case "piano_top": return "Melody from piano arrangement"
        default: return "Top line of the score"
        }
    }
    public var sourceLabel: String {
        switch source {
        case "thesession": return "The Session"
        case "pdmx": return "MuseScore community (PDMX)"
        case "import": return "Imported"
        case "omr": return "Converted from PDF"
        default: return source
        }
    }
}

public struct ImslpFile: Hashable, Sendable, Decodable {
    public var name: String
    public var description: String
    public var section: String
    public var image_type: String
    public var publisher: String
    public var copyright: String
    public var kind: String
    public var role: String
}

public struct ImslpInfo: Hashable, Sendable {
    public var id: Int
    public var pageTitle: String
    public var title: String
    public var composer: String
    public var opus: String
    public var year: String
    public var instrumentation: String
    public var files: [ImslpFile]
    public var pageURL: URL {
        let t = pageTitle.replacingOccurrences(of: " ", with: "_")
        let enc = t.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "?&#"))) ?? t
        return URL(string: "https://imslp.org/wiki/\(enc)")!
    }
    /// Files most useful to a flutist first: flute parts, then complete scores, then other parts; arrangements for
    /// other instruments last; typeset before scans.
    public var flutistFiles: [ImslpFile] {
        let other = try! NSRegularExpression(pattern: #"\b(horn|trumpet|trombone|tuba|clarinet|sax|saxophone|oboe|bassoon|contrabassoon|violin|viola|cello|guitar|recorder|organ|piano solo|harp|voice|euphonium|marimba)\b"#, options: .caseInsensitive)
        func mentionsOther(_ f: ImslpFile) -> Bool {
            let t = f.section + " " + f.description
            return !t.localizedCaseInsensitiveContains("flute") && !t.localizedCaseInsensitiveContains("flauto") &&
                other.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil
        }
        func rank(_ f: ImslpFile) -> Int {
            var r = (f.role == "flute_part" ? 0 : f.role == "score" ? 1 : 2) * 2 + (f.image_type == "Typeset" ? 0 : 1)
            if mentionsOther(f) { r += 10 }
            if f.section.localizedCaseInsensitiveContains("arrangement") && !(f.section + f.description).localizedCaseInsensitiveContains("flute") { r += 4 }
            return r
        }
        return files.filter { $0.kind == "pdf" }.enumerated().sorted { a, b in
            let (ra, rb) = (rank(a.element), rank(b.element))
            return ra != rb ? ra < rb : a.offset < b.offset
        }.map(\.element)
    }
}

public struct CategoryInfo: Identifiable, Hashable, Sendable { public var id: String { name }; public var name: String; public var count: Int }

public enum BrowseSort: String, CaseIterable, Sendable { case popular = "Most popular", title = "A–Z", easiest = "Easiest first" }

public struct SearchFilters: Equatable, Sendable {
    public var category: String? = nil
    public var interactiveOnly = false
    public var maxDifficulty: Int? = nil
    public init(category: String? = nil, interactiveOnly: Bool = false, maxDifficulty: Int? = nil) {
        self.category = category; self.interactiveOnly = interactiveOnly; self.maxDifficulty = maxDifficulty
    }
}

/// Read-only access to FluteLibrary.sqlite.
public final class LibraryStore: @unchecked Sendable {
    public let url: URL
    private let db: SQLiteDB
    private let lock = NSLock()
    public let totalWorks: Int
    public let interactiveWorks: Int

    public static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FluteBook/FluteLibrary.sqlite")
    }

    public init(url: URL = LibraryStore.defaultURL) throws {
        self.url = url
        db = try SQLiteDB(path: url.path, readOnly: true)
        totalWorks = (try? db.query("SELECT count(*) FROM work") { $0.int(0) }.first) ?? 0
        interactiveWorks = (try? db.query("SELECT count(*) FROM work WHERE kind='interactive'") { $0.int(0) }.first) ?? 0
    }

    private func locked<T>(_ f: () throws -> T) rethrows -> T { lock.lock(); defer { lock.unlock() }; return try f() }

    static let summaryColumns = "w.id, w.title, w.composer, w.category, w.kind, w.difficulty, w.key, w.seconds, w.n_versions, w.has_accomp, w.line_origin, w.imslp_id"

    static func summary(_ s: SQLiteDB.Statement) -> WorkSummary {
        WorkSummary(id: s.int(0), title: s.string(1), composer: s.string(2), category: s.string(3),
                    kind: WorkSummary.Kind(rawValue: s.string(4)) ?? .pdfOther, difficulty: s.optionalInt(5),
                    key: s.string(6), seconds: s.isNull(7) ? nil : s.double(7), versions: s.int(8),
                    hasAccompaniment: s.int(9) != 0, lineOrigin: s.string(10), imslpID: s.optionalInt(11))
    }

    public func categories() -> [CategoryInfo] {
        locked { (try? db.query("SELECT name, n_works FROM category WHERE n_works > 0 ORDER BY sort") {
            CategoryInfo(name: $0.string(0), count: $0.int(1)) }) ?? [] }
    }

    /// Normalise like the builder's search_key (lowercase, no accents/punctuation, no leading article).
    public static func searchKey(_ s: String) -> String {
        var k = String(String.UnicodeScalarView(s.decomposedStringWithCompatibilityMapping.unicodeScalars.filter(\.isASCII))).lowercased()
        k = k.replacingOccurrences(of: "[^a-z0-9 ]+", with: " ", options: .regularExpression)
        k = k.trimmingCharacters(in: .whitespaces)
        k = k.replacingOccurrences(of: "^(the|a|an|le|la|les|il|der|die|das|el) ", with: "", options: .regularExpression)
        k = k.replacingOccurrences(of: "\\b(no|nr|op|bwv|k|kv|hwv|rv|twv|d) +([0-9])", with: "$1$2", options: .regularExpression)
        return k.replacingOccurrences(of: " +", with: " ", options: .regularExpression)
    }

    /// FTS tokens: split like SQLite's unicode61 tokenizer (any non letter/number separates), and split
    /// letter-digit boundaries so "op30" / "k314" / "bwv1013" match titles written "Op.30", "K.314", "BWV 1013".
    public static func matchTokens(_ query: String) -> [String] {
        var tokens: [String] = []
        var cur = ""
        var lastIsDigit: Bool?
        for ch in query.lowercased() {
            if ch.isLetter || ch.isNumber {
                let d = ch.isNumber
                if let l = lastIsDigit, l != d, !cur.isEmpty, ch.isASCII { tokens.append(cur); cur = "" }
                cur.append(ch); lastIsDigit = d
            } else if !cur.isEmpty { tokens.append(cur); cur = ""; lastIsDigit = nil }
        }
        if !cur.isEmpty { tokens.append(cur) }
        let stop: Set<String> = ["the", "a", "an", "of", "and", "for"]
        let kept = tokens.filter { !stop.contains($0) }
        return kept.isEmpty ? tokens : kept
    }

    public func search(_ query: String, filters: SearchFilters = .init(), limit: Int = 80) -> [WorkSummary] {
        let key = Self.searchKey(query)
        let tokens = Self.matchTokens(query)
        guard !tokens.isEmpty else { return [] }
        let match = tokens.map { "\"\($0.replacingOccurrences(of: "\"", with: ""))\"*" }.joined(separator: " ")
        var whereExtra = ""
        var args: [SQLiteDB.Value] = [.text(match)]
        if let c = filters.category { whereExtra += " AND w.category = ?"; args.append(.text(c)) }
        if filters.interactiveOnly { whereExtra += " AND w.kind = 'interactive'" }
        if let d = filters.maxDifficulty { whereExtra += " AND (w.difficulty IS NULL OR w.difficulty <= ?)"; args.append(.int(d)) }
        // exact-title boost uses the builder's folded key; never let an empty key match every empty sort_title
        let boostKey = key.isEmpty ? "\u{1}" : key
        args += [.text(boostKey), .text(boostKey + "%")]
        args.append(.int(limit))
        let sql = """
            SELECT \(Self.summaryColumns) FROM work_fts f JOIN work w ON w.id = f.rowid
            WHERE work_fts MATCH ? \(whereExtra)
            ORDER BY bm25(work_fts, 10.0, 3.0, 5.0, 1.0) - w.boost
              - (CASE WHEN w.sort_title = ? THEN 6 WHEN w.sort_title LIKE ? THEN 2 ELSE 0 END)
            LIMIT ?
            """
        var results = locked { (try? db.query(sql, args, Self.summary)) ?? [] }
        let fuzzyKey = tokens.joined(separator: " ")
        if results.count < 5 && fuzzyKey.count >= 4 { results += fuzzy(fuzzyKey, filters: filters, exclude: Set(results.map(\.id))) }
        return results
    }

    /// Typo-tolerant fallback: titles sharing at least half of the query's letter trigrams, best overlap first.
    private func fuzzy(_ key: String, filters: SearchFilters, exclude: Set<Int>) -> [WorkSummary] {
        func trigrams(_ s: String) -> Set<String> {
            let c = Array(s.lowercased().filter { $0.isLetter || $0.isNumber })
            guard c.count >= 3 else { return [] }
            return Set((0...(c.count - 3)).map { String(c[$0..<$0 + 3]) })
        }
        let tris = trigrams(key)
        guard !tris.isEmpty else { return [] }
        let match = tris.map { "\"\($0)\"" }.joined(separator: " OR ")
        var whereExtra = ""
        var args: [SQLiteDB.Value] = [.text(match)]
        if let c = filters.category { whereExtra += " AND w.category = ?"; args.append(.text(c)) }
        if filters.interactiveOnly { whereExtra += " AND w.kind = 'interactive'" }
        let sql = """
            SELECT \(Self.summaryColumns) FROM work_tri t JOIN work w ON w.id = t.rowid
            WHERE work_tri MATCH ? \(whereExtra) ORDER BY bm25(work_tri) - 0.3 * w.boost LIMIT 80
            """
        let candidates = locked { ((try? db.query(sql, args, Self.summary)) ?? []).filter { !exclude.contains($0.id) } }
        let scored = candidates.map { w -> (WorkSummary, Double) in
            let t = trigrams(w.title)
            let overlap = Double(tris.intersection(t).count) / Double(tris.count)
            return (w, overlap)
        }
        return scored.filter { $0.1 >= 0.5 }.sorted { $0.1 > $1.1 }.prefix(20).map(\.0)
    }

    public func browse(category: String, sort: BrowseSort = .popular, interactiveOnly: Bool = false,
                       offset: Int = 0, limit: Int = 100) -> [WorkSummary] {
        let order: String
        switch sort {
        case .popular: order = "w.boost DESC"
        case .title: order = "w.sort_title ASC"
        case .easiest: order = "coalesce(w.difficulty, 9) ASC, w.boost DESC"
        }
        let kindFilter = interactiveOnly ? " AND w.kind = 'interactive'" : " AND w.kind != 'pdf_other'"
        let sql = "SELECT \(Self.summaryColumns) FROM work w WHERE w.category = ? \(kindFilter) ORDER BY \(order) LIMIT ? OFFSET ?"
        return locked { (try? db.query(sql, [.text(category), .int(limit), .int(offset)], Self.summary)) ?? [] }
    }

    public func works(ids: [Int]) -> [WorkSummary] {
        guard !ids.isEmpty else { return [] }
        let list = ids.map(String.init).joined(separator: ",")
        let found = locked { (try? db.query("SELECT \(Self.summaryColumns) FROM work w WHERE w.id IN (\(list))", [], Self.summary)) ?? [] }
        let byID = Dictionary(uniqueKeysWithValues: found.map { ($0.id, $0) })
        return ids.compactMap { byID[$0] }
    }

    public func work(_ id: Int) -> WorkSummary? { works(ids: [id]).first }

    public func versions(work id: Int) -> [VersionInfo] {
        let sql = """
            SELECT id, rank, source, url, license, title, composer, line_origin, octave_shift, key, meter, tempo_bpm,
                   tempo_from_score, bars, seconds, notes, lo, hi, difficulty, has_accomp, has_lyrics, part_names, source_id
            FROM version WHERE work_id = ? ORDER BY rank
            """
        return locked { (try? db.query(sql, [.int(id)]) { s in
            VersionInfo(id: s.int(0), rank: s.int(1), source: s.string(2), sourceID: s.string(22), url: s.string(3), license: s.string(4),
                        title: s.string(5), composer: s.string(6), lineOrigin: s.string(7), octaveShift: s.int(8),
                        key: s.string(9), meter: s.string(10), tempo: s.double(11), tempoFromScore: s.int(12) != 0,
                        bars: s.int(13), seconds: s.double(14), notes: s.int(15), lo: s.int(16), hi: s.int(17),
                        difficulty: s.int(18), hasAccompaniment: s.int(19) != 0, hasLyrics: s.int(20) != 0,
                        partNames: (try? JSONDecoder().decode([String].self, from: Data(s.string(21).utf8))) ?? [])
        }) ?? [] }
    }

    /// MEI text and optional accompaniment MIDI for a version.
    public func score(version id: Int) -> (mei: String, accompaniment: Data?)? {
        locked {
            guard let row = try? db.query("SELECT mei, accomp_midi FROM blob WHERE version_id = ?", [.int(id)], { ($0.data(0), $0.data(1)) }).first,
                  let meiZ = row.0, let meiData = zlibInflate(meiZ), let mei = String(data: meiData, encoding: .utf8) else { return nil }
            return (mei, row.1.flatMap(zlibInflate))
        }
    }

    public func imslp(_ id: Int) -> ImslpInfo? {
        locked {
            try? db.query("SELECT id, page_title, title, composer, opus, year, instrumentation, files FROM imslp_work WHERE id = ?", [.int(id)]) { s in
                ImslpInfo(id: s.int(0), pageTitle: s.string(1), title: s.string(2), composer: s.string(3), opus: s.string(4),
                          year: s.string(5), instrumentation: s.string(6),
                          files: (try? JSONDecoder().decode([ImslpFile].self, from: Data(s.string(7).utf8))) ?? [])
            }.first
        }
    }

    /// Random interactive works for self-tests.
    public func randomInteractive(_ n: Int, seed: Int = 1) -> [WorkSummary] {
        locked { (try? db.query("SELECT \(Self.summaryColumns) FROM work w WHERE w.kind='interactive' ORDER BY ((w.id * 2654435761 + ?) % 1000003) LIMIT ?",
                                [.int(seed), .int(n)], Self.summary)) ?? [] }
    }

    // MARK: stable keys (user data survives library rebuilds)

    /// "v:<source>:<source_id>" for playable works (via the given or best version), "imslp:<page title>" for IMSLP works.
    public func stableKey(_ w: WorkSummary, version: VersionInfo? = nil) -> String {
        if w.kind == .imported { return "user:\(-w.id)" }
        if w.kind == .interactive {
            if let v = version { return "v:\(v.source):\(v.sourceID)" }
            if let k = locked({ try? db.query("SELECT source, source_id FROM version WHERE work_id=? ORDER BY rank LIMIT 1", [.int(w.id)]) { "v:\($0.string(0)):\($0.string(1))" }.first }) { return k }
        }
        if let iid = w.imslpID, let page = locked({ try? db.query("SELECT page_title FROM imslp_work WHERE id=?", [.int(iid)]) { $0.string(0) }.first }) {
            return "imslp:" + page
        }
        return "t:" + Self.searchKey(w.title) + "|" + Self.searchKey(w.composer)
    }

    public static func versionKey(_ v: VersionInfo) -> String { "\(v.source):\(v.sourceID)" }

    /// Every stable key that identifies this work (one per version, plus its IMSLP page): user data saved under any
    /// of them still belongs to the work after a rebuild changes which version is first.
    public func allKeys(_ w: WorkSummary) -> [String] {
        var keys = [stableKey(w)]
        if w.kind == .interactive {
            keys += locked { (try? db.query("SELECT source, source_id FROM version WHERE work_id=? ORDER BY rank", [.int(w.id)]) { "v:\($0.string(0)):\($0.string(1))" }) ?? [] }
        }
        if let iid = w.imslpID, let page = locked({ try? db.query("SELECT page_title FROM imslp_work WHERE id=?", [.int(iid)]) { $0.string(0) }.first }) {
            keys.append("imslp:" + page)
        }
        var seen = Set<String>()
        return keys.filter { seen.insert($0).inserted }
    }

    /// Resolve a stable key to the current library's work (nil if it no longer exists).
    public func resolve(_ key: String) -> WorkSummary? {
        if key.hasPrefix("v:") {
            let rest = key.dropFirst(2)
            guard let colon = rest.firstIndex(of: ":") else { return nil }
            let source = String(rest[..<colon]), sid = String(rest[rest.index(after: colon)...])
            return locked { try? db.query("SELECT \(Self.summaryColumns) FROM version v JOIN work w ON w.id = v.work_id WHERE v.source=? AND v.source_id=? LIMIT 1",
                                          [.text(source), .text(sid)], Self.summary).first } ?? nil
        }
        if key.hasPrefix("imslp:") {
            let page = String(key.dropFirst(6))
            return locked { try? db.query("SELECT \(Self.summaryColumns) FROM imslp_work i JOIN work w ON w.imslp_id = i.id WHERE i.page_title=? ORDER BY w.kind = 'interactive' DESC LIMIT 1",
                                          [.text(page)], Self.summary).first } ?? nil
        }
        if key.hasPrefix("t:") {
            let parts = key.dropFirst(2).split(separator: "|", maxSplits: 1).map(String.init)
            return locked { try? db.query("SELECT \(Self.summaryColumns) FROM work w WHERE w.sort_title=? LIMIT 20", [.text(parts.first ?? "")], Self.summary) }?
                .first { Self.searchKey($0.composer) == (parts.count > 1 ? parts[1] : "") }
        }
        return nil
    }

    func queryDoubles(_ sql: String) throws -> [(Int, Double)] {
        try locked { try db.query(sql) { ($0.int(0), $0.double(1)) } }
    }

    func queryRows(_ sql: String) throws -> [(Int, String)] {
        try locked { try db.query(sql) { ($0.int(0), $0.string(1)) } }
    }

    public var builtAt: String { locked { (try? db.query("SELECT value FROM meta WHERE key='built'") { $0.string(0) }.first) ?? "" } }
}
