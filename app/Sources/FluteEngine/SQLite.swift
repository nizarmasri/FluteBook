import Foundation
import SQLite3

/// Minimal SQLite wrapper (system libsqlite3).
public final class SQLiteDB {
    public enum Error: Swift.Error, CustomStringConvertible {
        case open(String), prepare(String, String), step(String)
        public var description: String {
            switch self { case .open(let m): return "open: \(m)"; case .prepare(let s, let m): return "prepare \(s): \(m)"; case .step(let m): return "step: \(m)" }
        }
    }
    let handle: OpaquePointer
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init(path: String, readOnly: Bool) throws {
        var h: OpaquePointer?
        let flags = readOnly ? (SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX) : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX)
        guard sqlite3_open_v2(path, &h, flags, nil) == SQLITE_OK, let h else {
            throw Error.open(h.map { String(cString: sqlite3_errmsg($0)) } ?? path)
        }
        handle = h
        if readOnly { try? exec("PRAGMA mmap_size=268435456; PRAGMA query_only=1;") }
        else { try? exec("PRAGMA journal_mode=WAL; PRAGMA foreign_keys=ON;") }
    }
    deinit { sqlite3_close_v2(handle) }

    public func exec(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(handle, sql, nil, nil, &err) != SQLITE_OK {
            let m = err.map { String(cString: $0) } ?? "?"
            sqlite3_free(err)
            throw Error.step(m)
        }
    }

    public final class Statement {
        let stmt: OpaquePointer
        init(_ s: OpaquePointer) { stmt = s }
        deinit { sqlite3_finalize(stmt) }
        public func int(_ i: Int32) -> Int { Int(sqlite3_column_int64(stmt, i)) }
        public func double(_ i: Int32) -> Double { sqlite3_column_double(stmt, i) }
        public func string(_ i: Int32) -> String { sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? "" }
        public func isNull(_ i: Int32) -> Bool { sqlite3_column_type(stmt, i) == SQLITE_NULL }
        public func optionalInt(_ i: Int32) -> Int? { isNull(i) ? nil : int(i) }
        public func data(_ i: Int32) -> Data? {
            guard let p = sqlite3_column_blob(stmt, i) else { return nil }
            return Data(bytes: p, count: Int(sqlite3_column_bytes(stmt, i)))
        }
    }

    public enum Value { case int(Int), double(Double), text(String), blob(Data), null }

    private func prepare(_ sql: String, _ args: [Value]) throws -> OpaquePointer {
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &s, nil) == SQLITE_OK, let s else {
            throw Error.prepare(sql, String(cString: sqlite3_errmsg(handle)))
        }
        for (i, a) in args.enumerated() {
            let idx = Int32(i + 1)
            switch a {
            case .int(let v): sqlite3_bind_int64(s, idx, Int64(v))
            case .double(let v): sqlite3_bind_double(s, idx, v)
            case .text(let v): sqlite3_bind_text(s, idx, v, -1, Self.transient)
            case .blob(let d): _ = d.withUnsafeBytes { sqlite3_bind_blob(s, idx, $0.baseAddress, Int32(d.count), Self.transient) }
            case .null: sqlite3_bind_null(s, idx)
            }
        }
        return s
    }

    /// Run a query and map each row.
    public func query<T>(_ sql: String, _ args: [Value] = [], _ map: (Statement) throws -> T) throws -> [T] {
        let st = Statement(try prepare(sql, args))
        var out: [T] = []
        while true {
            let rc = sqlite3_step(st.stmt)
            if rc == SQLITE_ROW { out.append(try map(st)) } else if rc == SQLITE_DONE { break }
            else { throw Error.step(String(cString: sqlite3_errmsg(handle))) }
        }
        return out
    }

    @discardableResult
    public func run(_ sql: String, _ args: [Value] = []) throws -> Int {
        let st = Statement(try prepare(sql, args))
        let rc = sqlite3_step(st.stmt)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else { throw Error.step(String(cString: sqlite3_errmsg(handle))) }
        return Int(sqlite3_changes(handle))
    }

    public var lastInsertID: Int { Int(sqlite3_last_insert_rowid(handle)) }
}
