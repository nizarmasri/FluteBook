import Foundation

/// Per-piece practice settings the user chose (remembered across sessions).
public struct PieceSettings: Equatable, Sendable {
    public var versionKey: String?           // "source:source_id" of the chosen version (stable across rebuilds)
    public var tempoFactor: Double = 1.0
    public var transpose: Int = 0           // semitones relative to the library version
    public var zoom: Double = 1.0
    public var accompaniment: Bool = true
    public var metronome: Bool = false
    public var melody: Bool = true             // hear the flute line (off = play along with the accompaniment only)
    public var viewMode: String = "spread"   // spread | scroll
    public init() {}
}

extension PieceSettings: Codable {
    enum CodingKeys: String, CodingKey { case versionKey, tempoFactor, transpose, zoom, accompaniment, metronome, melody, viewMode }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        versionKey = try c.decodeIfPresent(String.self, forKey: .versionKey)
        tempoFactor = try c.decodeIfPresent(Double.self, forKey: .tempoFactor) ?? 1
        transpose = try c.decodeIfPresent(Int.self, forKey: .transpose) ?? 0
        zoom = try c.decodeIfPresent(Double.self, forKey: .zoom) ?? 1
        accompaniment = try c.decodeIfPresent(Bool.self, forKey: .accompaniment) ?? true
        metronome = try c.decodeIfPresent(Bool.self, forKey: .metronome) ?? false
        melody = try c.decodeIfPresent(Bool.self, forKey: .melody) ?? true
        viewMode = try c.decodeIfPresent(String.self, forKey: .viewMode) ?? "spread"
    }
}

/// A piece the user imported or converted (OMR); stored outside the read-only library.
public struct UserPiece: Identifiable, Hashable, Sendable {
    public var id: Int
    public var title: String
    public var composer: String
    public var origin: String        // import | omr
    public var created: Date
    public var sourcePath: String
}

/// A user playlist (a practice list or a concert set). Items are stable keys, so playlists survive library rebuilds.
public struct Playlist: Identifiable, Hashable, Sendable {
    public var id: Int
    public var name: String
    public var count: Int
}

public struct PlaylistEntry: Identifiable, Hashable, Sendable {
    public var id: Int          // entry id (the same piece may only appear once, but ids keep reordering simple)
    public var key: String
}

public struct DownloadedPDF: Identifiable, Hashable, Sendable {
    public var id: Int
    public var key: String
    public var fileName: String
    public var path: String
    public var title: String
    public var added: Date
}

/// Mutable user data: favorites, recents, per-piece settings, imports, downloaded PDFs. Separate from the library
/// so rebuilding the library never touches it. Everything is keyed by a *stable key* (see `LibraryStore.stableKey`),
/// never by library row ids, which change on every rebuild.
public final class UserStore: @unchecked Sendable {
    private let db: SQLiteDB
    public let folder: URL

    public static var defaultFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("FluteBook")
    }

    public init(folder: URL = UserStore.defaultFolder) throws {
        self.folder = folder
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("PDFs"), withIntermediateDirectories: true)
        db = try SQLiteDB(path: folder.appendingPathComponent("UserData.sqlite").path, readOnly: false)
        try db.exec("""
            CREATE TABLE IF NOT EXISTS favorite(key TEXT PRIMARY KEY, added REAL);
            CREATE TABLE IF NOT EXISTS recent(key TEXT PRIMARY KEY, opened REAL);
            CREATE TABLE IF NOT EXISTS piece_settings(key TEXT PRIMARY KEY, json TEXT);
            CREATE TABLE IF NOT EXISTS user_piece(id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT, composer TEXT,
                origin TEXT, created REAL, source_path TEXT, mei BLOB, accomp BLOB, meta TEXT);
            CREATE TABLE IF NOT EXISTS pdf(id INTEGER PRIMARY KEY AUTOINCREMENT, key TEXT, file_name TEXT,
                path TEXT, title TEXT, added REAL);
            CREATE TABLE IF NOT EXISTS playlist(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, created REAL);
            CREATE TABLE IF NOT EXISTS playlist_item(id INTEGER PRIMARY KEY AUTOINCREMENT, playlist_id INTEGER, pos REAL, key TEXT);
            CREATE INDEX IF NOT EXISTS playlist_item_pl ON playlist_item(playlist_id, pos);
            """)
    }

    // MARK: favorites
    public func isFavorite(_ key: String) -> Bool { ((try? db.query("SELECT 1 FROM favorite WHERE key=?", [.text(key)]) { _ in 1 }) ?? []).isEmpty == false }
    public func setFavorite(_ key: String, _ on: Bool) {
        if on { _ = try? db.run("INSERT OR REPLACE INTO favorite VALUES (?, ?)", [.text(key), .double(Date().timeIntervalSince1970)]) }
        else { _ = try? db.run("DELETE FROM favorite WHERE key=?", [.text(key)]) }
    }
    public func favorites() -> [String] { (try? db.query("SELECT key FROM favorite ORDER BY added DESC") { $0.string(0) }) ?? [] }

    // MARK: recents
    public func touch(_ key: String) {
        _ = try? db.run("INSERT OR REPLACE INTO recent VALUES (?, ?)", [.text(key), .double(Date().timeIntervalSince1970)])
        _ = try? db.run("DELETE FROM recent WHERE key NOT IN (SELECT key FROM recent ORDER BY opened DESC LIMIT 50)")
    }
    public func recents(limit: Int = 12) -> [String] { (try? db.query("SELECT key FROM recent ORDER BY opened DESC LIMIT ?", [.int(limit)]) { $0.string(0) }) ?? [] }
    public func clearRecents() { _ = try? db.run("DELETE FROM recent") }

    // MARK: per-piece settings
    public func settings(for key: String) -> PieceSettings {
        guard let json = (try? db.query("SELECT json FROM piece_settings WHERE key=?", [.text(key)]) { $0.string(0) })?.first,
              let s = try? JSONDecoder().decode(PieceSettings.self, from: Data(json.utf8)) else { return PieceSettings() }
        return s
    }
    public func save(_ s: PieceSettings, for key: String) {
        guard let d = try? JSONEncoder().encode(s), let json = String(data: d, encoding: .utf8) else { return }
        _ = try? db.run("INSERT OR REPLACE INTO piece_settings VALUES (?, ?)", [.text(key), .text(json)])
    }

    // MARK: imported / converted pieces
    @discardableResult
    public func addPiece(title: String, composer: String, origin: String, sourcePath: String, mei: String, accompaniment: Data?, metaJSON: String) -> Int {
        _ = try? db.run("INSERT INTO user_piece(title, composer, origin, created, source_path, mei, accomp, meta) VALUES (?,?,?,?,?,?,?,?)",
                        [.text(title), .text(composer), .text(origin), .double(Date().timeIntervalSince1970), .text(sourcePath),
                         .blob(Data(mei.utf8)), accompaniment.map { .blob($0) } ?? .null, .text(metaJSON)])
        return db.lastInsertID
    }
    public func pieces() -> [UserPiece] {
        (try? db.query("SELECT id, title, composer, origin, created, source_path FROM user_piece ORDER BY created DESC") {
            UserPiece(id: $0.int(0), title: $0.string(1), composer: $0.string(2), origin: $0.string(3),
                      created: Date(timeIntervalSince1970: $0.double(4)), sourcePath: $0.string(5)) }) ?? []
    }
    public func piece(_ id: Int) -> (piece: UserPiece, mei: String, accompaniment: Data?, meta: String)? {
        (try? db.query("SELECT id, title, composer, origin, created, source_path, mei, accomp, meta FROM user_piece WHERE id=?", [.int(id)]) {
            (UserPiece(id: $0.int(0), title: $0.string(1), composer: $0.string(2), origin: $0.string(3),
                       created: Date(timeIntervalSince1970: $0.double(4)), sourcePath: $0.string(5)),
             String(data: $0.data(6) ?? Data(), encoding: .utf8) ?? "", $0.data(7), $0.string(8)) })?.first
    }
    public func deletePiece(_ id: Int) {
        _ = try? db.run("DELETE FROM user_piece WHERE id=?", [.int(id)])
        _ = try? db.run("DELETE FROM favorite WHERE key=?", [.text("user:\(id)")])
        _ = try? db.run("DELETE FROM recent WHERE key=?", [.text("user:\(id)")])
        _ = try? db.run("DELETE FROM playlist_item WHERE key=?", [.text("user:\(id)")])
    }

    // MARK: playlists
    public func playlists() -> [Playlist] {
        (try? db.query("SELECT p.id, p.name, (SELECT count(*) FROM playlist_item i WHERE i.playlist_id = p.id) FROM playlist p ORDER BY p.created, p.id") {
            Playlist(id: $0.int(0), name: $0.string(1), count: $0.int(2)) }) ?? []
    }
    @discardableResult
    public func createPlaylist(name: String) -> Int {
        _ = try? db.run("INSERT INTO playlist(name, created) VALUES (?, ?)", [.text(name), .double(Date().timeIntervalSince1970)])
        return db.lastInsertID
    }
    public func renamePlaylist(_ id: Int, to name: String) {
        _ = try? db.run("UPDATE playlist SET name=? WHERE id=?", [.text(name), .int(id)])
    }
    public func deletePlaylist(_ id: Int) {
        _ = try? db.run("DELETE FROM playlist_item WHERE playlist_id=?", [.int(id)])
        _ = try? db.run("DELETE FROM playlist WHERE id=?", [.int(id)])
    }
    public func playlistEntries(_ id: Int) -> [PlaylistEntry] {
        (try? db.query("SELECT id, key FROM playlist_item WHERE playlist_id=? ORDER BY pos, id", [.int(id)]) {
            PlaylistEntry(id: $0.int(0), key: $0.string(1)) }) ?? []
    }
    public func addToPlaylist(_ id: Int, key: String) {
        _ = try? db.run("INSERT INTO playlist_item(playlist_id, pos, key) VALUES (?, (SELECT coalesce(max(pos), 0) + 1 FROM playlist_item WHERE playlist_id=?), ?)",
                        [.int(id), .int(id), .text(key)])
    }
    public func removePlaylistEntry(_ entryID: Int) {
        _ = try? db.run("DELETE FROM playlist_item WHERE id=?", [.int(entryID)])
    }
    /// Store a new order (entry ids, first to last).
    public func reorderPlaylist(_ id: Int, entryIDs: [Int]) {
        try? db.exec("BEGIN")
        for (i, e) in entryIDs.enumerated() {
            _ = try? db.run("UPDATE playlist_item SET pos=? WHERE id=? AND playlist_id=?", [.double(Double(i + 1)), .int(e), .int(id)])
        }
        try? db.exec("COMMIT")
    }

    // MARK: PDFs (IMSLP downloads, imported PDFs)
    public var pdfFolder: URL { folder.appendingPathComponent("PDFs") }
    @discardableResult
    public func addPDF(key: String, fileName: String, path: String, title: String) -> Int {
        _ = try? db.run("INSERT INTO pdf(key, file_name, path, title, added) VALUES (?,?,?,?,?)",
                        [.text(key), .text(fileName), .text(path), .text(title), .double(Date().timeIntervalSince1970)])
        return db.lastInsertID
    }
    public func pdfs(key: String) -> [DownloadedPDF] {
        (try? db.query("SELECT id, key, file_name, path, title, added FROM pdf WHERE key=? ORDER BY added DESC", [.text(key)]) {
            DownloadedPDF(id: $0.int(0), key: $0.string(1), fileName: $0.string(2), path: $0.string(3), title: $0.string(4),
                          added: Date(timeIntervalSince1970: $0.double(5))) }) ?? []
    }
    public func allPDFs() -> [DownloadedPDF] {
        (try? db.query("SELECT id, key, file_name, path, title, added FROM pdf ORDER BY added DESC") {
            DownloadedPDF(id: $0.int(0), key: $0.string(1), fileName: $0.string(2), path: $0.string(3), title: $0.string(4),
                          added: Date(timeIntervalSince1970: $0.double(5))) }) ?? []
    }
    public func deletePDF(_ id: Int) { _ = try? db.run("DELETE FROM pdf WHERE id=?", [.int(id)]) }
}
