import Foundation
import SQLite3

public enum DatasetStore {
    public static let schemaVersion = 1

    private static let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public static func ensureSchema(_ db: OpaquePointer) throws {
        let sql = """
        CREATE TABLE IF NOT EXISTS meta (
            key TEXT PRIMARY KEY,
            value TEXT
        );
        CREATE TABLE IF NOT EXISTS price_trend (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            product TEXT, unit TEXT,
            first_year TEXT, last_year TEXT,
            first_price REAL, last_price REAL,
            total_pct_change REAL, cagr_pct REAL
        );
        CREATE TABLE IF NOT EXISTS price_yearly (
            product TEXT, year TEXT, price REAL
        );
        CREATE TABLE IF NOT EXISTS shrinkflation (
            id INTEGER PRIMARY KEY,
            base TEXT, unit TEXT,
            first_year TEXT, last_year TEXT,
            first_name TEXT, last_name TEXT,
            size0 REAL, size1 REAL, pct_size_change REAL,
            price0 REAL, price1 REAL, pct_price_change REAL,
            ppu0 REAL, ppu1 REAL, pct_ppu_change REAL
        );
        """
        try exec(db, sql)
    }

    /// Opens (or creates) a SQLite file, ensures schema, and writes a full dataset.
    @discardableResult
    public static func write(
        result: ImportResult,
        to url: URL,
        source: String,
        note: String = ""
    ) throws -> OpaquePointer {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        var db: OpaquePointer?
        if sqlite3_open(url.path, &db) != SQLITE_OK {
            throw StoreError.cannotOpen(url.path)
        }
        guard let db else { throw StoreError.cannotOpen(url.path) }

        do {
            try ensureSchema(db)
            try replaceAll(db: db, result: result, source: source, note: note)
        } catch {
            sqlite3_close(db)
            throw error
        }
        return db
    }

    /// Replaces all analytics tables on an already-open connection.
    public static func replaceAll(
        db: OpaquePointer,
        result: ImportResult,
        source: String,
        note: String = ""
    ) throws {
        try ensureSchema(db)
        try exec(db, "BEGIN TRANSACTION")
        do {
            try exec(db, "DELETE FROM price_trend")
            try exec(db, "DELETE FROM price_yearly")
            try exec(db, "DELETE FROM shrinkflation")
            try exec(db, "DELETE FROM meta")

            try insertMeta(db, key: "schema_version", value: String(schemaVersion))
            try insertMeta(db, key: "source", value: source)
            try insertMeta(db, key: "generated_at", value: ISO8601DateFormatter().string(from: Date()))
            try insertMeta(db, key: "n_price_products", value: String(result.priceTrend.count))
            try insertMeta(db, key: "n_shrink_products", value: String(result.shrinkflation.count))
            if !note.isEmpty {
                try insertMeta(db, key: "note", value: note)
            }
            if let yearsData = try? JSONEncoder().encode(result.years),
               let yearsJSON = String(data: yearsData, encoding: .utf8) {
                try insertMeta(db, key: "years_json", value: yearsJSON)
            }
            if let countsData = try? JSONEncoder().encode(result.productsPerYear),
               let countsJSON = String(data: countsData, encoding: .utf8) {
                try insertMeta(db, key: "products_per_year_json", value: countsJSON)
            }

            try insertTrend(db, rows: result.priceTrend)
            try insertYearly(db, points: result.priceYearly)
            try insertShrinkflation(db, rows: result.shrinkflation)
            try exec(db, "COMMIT")
        } catch {
            sqlite3_exec(db, "ROLLBACK", nil, nil, nil)
            throw error
        }
    }

    /// Reads `generated_at` from a SQLite file without leaving the connection open.
    public static func readGeneratedAt(from url: URL) -> String? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              let db else {
            return nil
        }
        defer { sqlite3_close(db) }
        return readMeta(from: db).generatedAt
    }

    public static func readMeta(from db: OpaquePointer) -> DatasetMeta {
        var m = DatasetMeta()
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT key, value FROM meta", -1, &stmt, nil) == SQLITE_OK else {
            return m
        }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            let key = String(cString: sqlite3_column_text(stmt, 0))
            let value = String(cString: sqlite3_column_text(stmt, 1))
            switch key {
            case "source": m.source = value
            case "generated_at", "generated": m.generatedAt = value
            case "n_price_products": m.nPriceProducts = Int(value) ?? 0
            case "n_shrink_products": m.nShrinkProducts = Int(value) ?? 0
            case "schema_version": m.schemaVersion = Int(value) ?? 0
            case "note": m.note = value
            case "years_json":
                if let data = value.data(using: .utf8),
                   let arr = try? JSONDecoder().decode([String].self, from: data) {
                    m.years = arr
                }
            default: break
            }
        }
        return m
    }

    public enum StoreError: Error, CustomStringConvertible {
        case cannotOpen(String)
        case sqlite(String)

        public var description: String {
            switch self {
            case .cannotOpen(let path): return "Cannot open SQLite at \(path)"
            case .sqlite(let message): return message
            }
        }
    }

    // MARK: - Private helpers

    private static func exec(_ db: OpaquePointer, _ sql: String) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        if rc != SQLITE_OK {
            let message = errMsg.map { String(cString: $0) } ?? "SQLite error \(rc)"
            sqlite3_free(errMsg)
            throw StoreError.sqlite(message)
        }
    }

    private static func insertMeta(_ db: OpaquePointer, key: String, value: String) throws {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "INSERT INTO meta (key, value) VALUES (?, ?)", -1, &stmt, nil) == SQLITE_OK,
              let stmt else {
            throw StoreError.sqlite(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, key, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, value, -1, SQLITE_TRANSIENT)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw StoreError.sqlite(String(cString: sqlite3_errmsg(db)))
        }
    }

    private static func insertTrend(_ db: OpaquePointer, rows: [PriceTrendRow]) throws {
        let sql = """
        INSERT INTO price_trend (product, unit, first_year, last_year, first_price, last_price, total_pct_change, cagr_pct)
        VALUES (?,?,?,?,?,?,?,?)
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw StoreError.sqlite(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        for r in rows {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            sqlite3_bind_text(stmt, 1, r.product, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, r.unit, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 3, r.firstYear, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 4, r.lastYear, -1, SQLITE_TRANSIENT)
            sqlite3_bind_double(stmt, 5, r.firstPrice)
            sqlite3_bind_double(stmt, 6, r.lastPrice)
            sqlite3_bind_double(stmt, 7, r.totalPctChange)
            sqlite3_bind_double(stmt, 8, r.cagrPct)
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw StoreError.sqlite(String(cString: sqlite3_errmsg(db)))
            }
        }
    }

    private static func insertYearly(_ db: OpaquePointer, points: [StaplePoint]) throws {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "INSERT INTO price_yearly (product, year, price) VALUES (?,?,?)", -1, &stmt, nil) == SQLITE_OK,
              let stmt else {
            throw StoreError.sqlite(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        for p in points {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            sqlite3_bind_text(stmt, 1, p.product, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, p.year, -1, SQLITE_TRANSIENT)
            sqlite3_bind_double(stmt, 3, p.price)
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw StoreError.sqlite(String(cString: sqlite3_errmsg(db)))
            }
        }
    }

    private static func insertShrinkflation(_ db: OpaquePointer, rows: [ShrinkflationRow]) throws {
        let sql = """
        INSERT INTO shrinkflation (id, base, unit, first_year, last_year, first_name, last_name,
            size0, size1, pct_size_change, price0, price1, pct_price_change, ppu0, ppu1, pct_ppu_change)
        VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw StoreError.sqlite(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        for r in rows {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            sqlite3_bind_int(stmt, 1, Int32(r.id))
            sqlite3_bind_text(stmt, 2, r.base, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 3, r.unit, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 4, r.firstYear, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 5, r.lastYear, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 6, r.firstName, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 7, r.lastName, -1, SQLITE_TRANSIENT)
            sqlite3_bind_double(stmt, 8, r.size0)
            sqlite3_bind_double(stmt, 9, r.size1)
            sqlite3_bind_double(stmt, 10, r.pctSizeChange)
            sqlite3_bind_double(stmt, 11, r.price0)
            sqlite3_bind_double(stmt, 12, r.price1)
            sqlite3_bind_double(stmt, 13, r.pctPriceChange)
            sqlite3_bind_double(stmt, 14, r.ppu0)
            sqlite3_bind_double(stmt, 15, r.ppu1)
            sqlite3_bind_double(stmt, 16, r.pctPpuChange)
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw StoreError.sqlite(String(cString: sqlite3_errmsg(db)))
            }
        }
    }
}
