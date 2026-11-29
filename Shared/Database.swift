import Foundation
import SQLite3

enum SQLValue {
    case int(Int)
    case text(String)
    case null

    var int: Int {
        switch self {
        case .int(let value): return value
        case .text(let value): return Int(value) ?? 0
        case .null: return 0
        }
    }

    var text: String {
        switch self {
        case .int(let value): return String(value)
        case .text(let value): return value
        case .null: return ""
        }
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// A minimal SQLite wrapper. The app and the widget extension open the same file; WAL mode and a
/// busy timeout let both processes read and write safely.
final class SQLiteDatabase {
    private var handle: OpaquePointer?

    init(path: String) throws {
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(path, &handle, flags, nil) != SQLITE_OK {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
            sqlite3_close(handle)
            throw AppError("无法打开数据库：\(message)")
        }
        sqlite3_busy_timeout(handle, 5000)
        try execute("PRAGMA journal_mode=WAL")
        try execute("PRAGMA foreign_keys=OFF")
    }

    deinit { sqlite3_close(handle) }

    private func errorMessage() -> String { handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown" }

    private func prepare(_ sql: String, _ args: [SQLValue]) throws -> OpaquePointer {
        var statement: OpaquePointer?
        if sqlite3_prepare_v2(handle, sql, -1, &statement, nil) != SQLITE_OK || statement == nil {
            throw AppError("数据库语句错误：\(errorMessage())")
        }
        for (index, value) in args.enumerated() {
            let position = Int32(index + 1)
            switch value {
            case .int(let number): sqlite3_bind_int64(statement, position, sqlite3_int64(number))
            case .text(let string): sqlite3_bind_text(statement, position, string, -1, SQLITE_TRANSIENT)
            case .null: sqlite3_bind_null(statement, position)
            }
        }
        return statement!
    }

    func execute(_ sql: String, _ args: [SQLValue] = []) throws {
        let statement = try prepare(sql, args)
        defer { sqlite3_finalize(statement) }
        var result = sqlite3_step(statement)
        while result == SQLITE_ROW { result = sqlite3_step(statement) }
        if result != SQLITE_DONE { throw AppError("数据库写入失败：\(errorMessage())") }
    }

    func query(_ sql: String, _ args: [SQLValue] = []) throws -> [[SQLValue]] {
        let statement = try prepare(sql, args)
        defer { sqlite3_finalize(statement) }
        var rows: [[SQLValue]] = []
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_DONE { break }
            if result != SQLITE_ROW { throw AppError("数据库读取失败：\(errorMessage())") }
            var row: [SQLValue] = []
            for column in 0..<sqlite3_column_count(statement) {
                switch sqlite3_column_type(statement, column) {
                case SQLITE_INTEGER: row.append(.int(Int(sqlite3_column_int64(statement, column))))
                case SQLITE_NULL: row.append(.null)
                default:
                    if let text = sqlite3_column_text(statement, column) { row.append(.text(String(cString: text))) }
                    else { row.append(.null) }
                }
            }
            rows.append(row)
        }
        return rows
    }

    var changes: Int { Int(sqlite3_changes(handle)) }

    var userVersion: Int { (try? query("PRAGMA user_version"))?.first?.first?.int ?? 0 }

    func setUserVersion(_ version: Int) throws { try execute("PRAGMA user_version = \(version)") }
}
