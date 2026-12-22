import CSupport
import Foundation

public enum SQLValue: Equatable, Sendable {
    case null, int(Int64), double(Double), text(String), blob(Data)
}

/// Valori che si possono passare come parametri di una query.
public protocol SQLArg { var sql: SQLValue { get } }
extension Int: SQLArg { public var sql: SQLValue { .int(Int64(self)) } }
extension Int64: SQLArg { public var sql: SQLValue { .int(self) } }
extension Double: SQLArg { public var sql: SQLValue { .double(self) } }
extension Bool: SQLArg { public var sql: SQLValue { .int(self ? 1 : 0) } }
extension String: SQLArg { public var sql: SQLValue { .text(self) } }
extension Data: SQLArg { public var sql: SQLValue { .blob(self) } }
extension SQLValue: SQLArg { public var sql: SQLValue { self } }
extension Optional: SQLArg where Wrapped: SQLArg { public var sql: SQLValue { self?.sql ?? .null } }

/// Riga di una lettura: colonna → valore.
public struct Row: Sendable {
    let index: [String: Int]
    let values: [SQLValue]

    public subscript(k: String) -> SQLValue { index[k].map { values[$0] } ?? .null }
    public func int64(_ k: String) -> Int64? {
        switch self[k] {
        case .int(let v): return v
        case .double(let v): return Int64(v)
        default: return nil
        }
    }
    public func int(_ k: String) -> Int? { int64(k).map(Int.init) }
    public func double(_ k: String) -> Double? {
        switch self[k] {
        case .int(let v): return Double(v)
        case .double(let v): return v
        default: return nil
        }
    }
    public func str(_ k: String) -> String? {
        switch self[k] {
        case .text(let v): return v
        case .int(let v): return String(v)
        case .double(let v): return String(v)
        case .blob(let v): return String(decoding: v, as: UTF8.self)
        case .null: return nil
        }
    }
    public func bool(_ k: String) -> Bool { (int64(k) ?? 0) != 0 }
}

public struct SQLiteError: Error, CustomStringConvertible {
    public let message: String
    public var description: String { message }
}

/// Accesso minimo a SQLite: una connessione, usata da un thread alla volta.
/// Gli errori delle query sono errori di programmazione: si annotano in `lastError` e la query non dà righe.
public final class Database: @unchecked Sendable {
    private var handle: OpaquePointer?
    private let lock = NSRecursiveLock()
    private var cache: [String: OpaquePointer] = [:]
    private var depth = 0
    public private(set) var lastError: String?

    /// `path` nil: database in memoria (test).
    public init(path: String? = nil) throws {
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path ?? ":memory:", &handle, flags, nil) == SQLITE_OK else {
            throw SQLiteError(message: "Impossibile aprire la fototeca: \(String(cString: sqlite3_errmsg(handle)))")
        }
        exec("PRAGMA journal_mode=WAL")
        exec("PRAGMA synchronous=NORMAL")
        exec("PRAGMA foreign_keys=ON")
        lastError = nil
    }

    deinit {
        cache.values.forEach { sqlite3_finalize($0) }
        sqlite3_close(handle)
    }

    private func fail(_ sql: String) {
        lastError = "\(String(cString: sqlite3_errmsg(handle))) — \(sql.prefix(300))"
        #if DEBUG
        FileHandle.standardError.write(Data("SQL: \(lastError!)\n".utf8))
        #endif
    }

    private func prepare(_ sql: String, _ args: [SQLArg]) -> OpaquePointer? {
        var st = cache[sql]
        if st == nil {
            guard sqlite3_prepare_v2(handle, sql, -1, &st, nil) == SQLITE_OK else { fail(sql); return nil }
            // solo le query brevi: quelle con gli elenchi di id sono sempre diverse
            if sql.utf8.count < 2500 {
                if cache.count > 200 { cache.values.forEach { sqlite3_finalize($0) }; cache.removeAll() }
                cache[sql] = st
            }
        }
        for (i, a) in args.enumerated() {
            let n = Int32(i + 1)
            switch a.sql {
            case .null: sqlite3_bind_null(st, n)
            case .int(let v): sqlite3_bind_int64(st, n, v)
            case .double(let v): sqlite3_bind_double(st, n, v)
            case .text(let v): _ = mpl_bind_text(st, n, v, Int32(v.utf8.count))
            case .blob(let v): _ = v.withUnsafeBytes { mpl_bind_blob(st, n, $0.baseAddress, Int32($0.count)) }
            }
        }
        return st
    }

    private func finish(_ sql: String, _ st: OpaquePointer?) {
        if cache[sql] == nil { sqlite3_finalize(st) } else { sqlite3_reset(st); sqlite3_clear_bindings(st) }
    }

    public func query(_ sql: String, _ args: [SQLArg] = []) -> [Row] {
        lock.lock(); defer { lock.unlock() }
        guard let st = prepare(sql, args) else { return [] }
        defer { finish(sql, st) }
        let n = Int(sqlite3_column_count(st))
        var index: [String: Int] = [:]
        for c in 0..<n { index[String(cString: sqlite3_column_name(st, Int32(c)))] = c }
        var out: [Row] = []
        while true {
            let r = sqlite3_step(st)
            if r == SQLITE_DONE { break }
            guard r == SQLITE_ROW else { fail(sql); break }
            var vals: [SQLValue] = []
            vals.reserveCapacity(n)
            for c in 0..<Int32(n) {
                switch sqlite3_column_type(st, c) {
                case SQLITE_INTEGER: vals.append(.int(sqlite3_column_int64(st, c)))
                case SQLITE_FLOAT: vals.append(.double(sqlite3_column_double(st, c)))
                case SQLITE_TEXT: vals.append(.text(String(cString: sqlite3_column_text(st, c))))
                case SQLITE_BLOB:
                    let len = Int(sqlite3_column_bytes(st, c))
                    vals.append(.blob(sqlite3_column_blob(st, c).map { Data(bytes: $0, count: len) } ?? Data()))
                default: vals.append(.null)
                }
            }
            out.append(Row(index: index, values: vals))
        }
        return out
    }

    public func one(_ sql: String, _ args: [SQLArg] = []) -> Row? { query(sql, args).first }

    public func scalar(_ sql: String, _ args: [SQLArg] = []) -> Int {
        guard let v = query(sql, args).first?.values.first else { return 0 }
        switch v {
        case .int(let n): return Int(n)
        case .double(let d): return Int(d)
        default: return 0
        }
    }

    /// Esegue un comando; restituisce il numero di righe toccate.
    @discardableResult
    public func exec(_ sql: String, _ args: [SQLArg] = []) -> Int {
        lock.lock(); defer { lock.unlock() }
        guard let st = prepare(sql, args) else { return 0 }
        defer { finish(sql, st) }
        var r = sqlite3_step(st)
        while r == SQLITE_ROW { r = sqlite3_step(st) }
        if r != SQLITE_DONE { fail(sql); return 0 }
        return Int(sqlite3_changes(handle))
    }

    /// INSERT: restituisce il rowid della riga inserita.
    @discardableResult
    public func insert(_ sql: String, _ args: [SQLArg] = []) -> Int64 {
        lock.lock(); defer { lock.unlock() }
        exec(sql, args)
        return sqlite3_last_insert_rowid(handle)
    }

    @discardableResult
    public func transaction<T>(_ block: () throws -> T) rethrows -> T {
        lock.lock(); defer { lock.unlock() }
        if depth > 0 { return try block() }
        depth += 1
        exec("BEGIN")
        do {
            let r = try block()
            depth -= 1
            exec("COMMIT")
            return r
        } catch {
            depth -= 1
            exec("ROLLBACK")
            throw error
        }
    }
}

/// «(1,2,3)» per una clausola IN: gli id sono numeri, quindi si scrivono nella query senza rischi.
func idList<S: Sequence>(_ ids: S) -> String where S.Element == Int64 {
    let s = ids.map(String.init).joined(separator: ",")
    return "(\(s.isEmpty ? "0" : s))"
}
