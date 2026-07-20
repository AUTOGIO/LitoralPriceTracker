import Foundation
import SQLite3

// Raw sqlite3 C API wrapper. Deliberately dependency-free: no SQLite.swift/GRDB,
// just the system libsqlite3 that ships with macOS.
final class DatabaseManager: ObservableObject {

    @Published var meta = DatasetMeta()
    @Published var lastError: String?

    private var db: OpaquePointer?
    let dbURL: URL

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = appSupport.appendingPathComponent("LitoralPriceTracker", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.dbURL = dir.appendingPathComponent("litoral.sqlite")

        if !FileManager.default.fileExists(atPath: dbURL.path) {
            if let bundled = Bundle.module.url(forResource: "litoral", withExtension: "sqlite") {
                try? FileManager.default.copyItem(at: bundled, to: dbURL)
            }
        }
        openDatabase()
        loadMeta()
    }

    deinit {
        if db != nil { sqlite3_close(db) }
    }

    private func openDatabase() {
        if sqlite3_open(dbURL.path, &db) != SQLITE_OK {
            lastError = "Não foi possível abrir o banco de dados em \(dbURL.path)"
            db = nil
        }
    }

    // MARK: - Meta

    private func loadMeta() {
        guard let db else { return }
        var m = DatasetMeta()
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT key, value FROM meta", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                let key = String(cString: sqlite3_column_text(stmt, 0))
                let value = String(cString: sqlite3_column_text(stmt, 1))
                switch key {
                case "source": m.source = value
                case "generated_at": m.generatedAt = value
                case "n_price_products": m.nPriceProducts = Int(value) ?? 0
                case "n_shrink_products": m.nShrinkProducts = Int(value) ?? 0
                case "years_json":
                    if let data = value.data(using: .utf8),
                       let arr = try? JSONDecoder().decode([String].self, from: data) {
                        m.years = arr
                    }
                default: break
                }
            }
        }
        sqlite3_finalize(stmt)
        DispatchQueue.main.async { self.meta = m }
    }

    // MARK: - Price trend

    func fetchPriceTrend(search: String, sortColumn: String, ascending: Bool) -> [PriceTrendRow] {
        guard let db else { return [] }
        var rows: [PriceTrendRow] = []
        let allowedCols: Set<String> = ["product", "first_price", "last_price", "total_pct_change", "cagr_pct"]
        let col = allowedCols.contains(sortColumn) ? sortColumn : "total_pct_change"
        let dir = ascending ? "ASC" : "DESC"
        let sql = """
        SELECT product, unit, first_year, last_year, first_price, last_price, total_pct_change, cagr_pct
        FROM price_trend
        WHERE product LIKE ?
        ORDER BY \(col) \(dir)
        LIMIT 500
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        let pattern = "%\(search)%"
        sqlite3_bind_text(stmt, 1, pattern, -1, SQLITE_TRANSIENT)
        while sqlite3_step(stmt) == SQLITE_ROW {
            rows.append(PriceTrendRow(
                product: String(cString: sqlite3_column_text(stmt, 0)),
                unit: String(cString: sqlite3_column_text(stmt, 1)),
                firstYear: String(cString: sqlite3_column_text(stmt, 2)),
                lastYear: String(cString: sqlite3_column_text(stmt, 3)),
                firstPrice: sqlite3_column_double(stmt, 4),
                lastPrice: sqlite3_column_double(stmt, 5),
                totalPctChange: sqlite3_column_double(stmt, 6),
                cagrPct: sqlite3_column_double(stmt, 7)
            ))
        }
        return rows
    }

    func fetchYearlyPrices(for products: [String]) -> [StaplePoint] {
        guard let db, !products.isEmpty else { return [] }
        var points: [StaplePoint] = []
        let placeholders = products.map { _ in "?" }.joined(separator: ",")
        let sql = "SELECT product, year, price FROM price_yearly WHERE product IN (\(placeholders)) ORDER BY year"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        for (i, p) in products.enumerated() {
            sqlite3_bind_text(stmt, Int32(i + 1), p, -1, SQLITE_TRANSIENT)
        }
        while sqlite3_step(stmt) == SQLITE_ROW {
            points.append(StaplePoint(
                product: String(cString: sqlite3_column_text(stmt, 0)),
                year: String(cString: sqlite3_column_text(stmt, 1)),
                price: sqlite3_column_double(stmt, 2)
            ))
        }
        return points
    }

    // MARK: - Shrinkflation

    func fetchShrinkflation(search: String, sortColumn: String, ascending: Bool) -> [ShrinkflationRow] {
        guard let db else { return [] }
        var rows: [ShrinkflationRow] = []
        let allowedCols: Set<String> = ["first_name", "pct_size_change", "pct_price_change", "pct_ppu_change"]
        let col = allowedCols.contains(sortColumn) ? sortColumn : "pct_ppu_change"
        let dir = ascending ? "ASC" : "DESC"
        let sql = """
        SELECT id, base, unit, first_year, last_year, first_name, last_name,
               size0, size1, pct_size_change, price0, price1, pct_price_change, ppu0, ppu1, pct_ppu_change
        FROM shrinkflation
        WHERE first_name LIKE ? OR last_name LIKE ?
        ORDER BY \(col) \(dir)
        LIMIT 500
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        let pattern = "%\(search)%"
        sqlite3_bind_text(stmt, 1, pattern, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, pattern, -1, SQLITE_TRANSIENT)
        while sqlite3_step(stmt) == SQLITE_ROW {
            rows.append(ShrinkflationRow(
                id: Int(sqlite3_column_int(stmt, 0)),
                base: String(cString: sqlite3_column_text(stmt, 1)),
                unit: String(cString: sqlite3_column_text(stmt, 2)),
                firstYear: String(cString: sqlite3_column_text(stmt, 3)),
                lastYear: String(cString: sqlite3_column_text(stmt, 4)),
                firstName: String(cString: sqlite3_column_text(stmt, 5)),
                lastName: String(cString: sqlite3_column_text(stmt, 6)),
                size0: sqlite3_column_double(stmt, 7),
                size1: sqlite3_column_double(stmt, 8),
                pctSizeChange: sqlite3_column_double(stmt, 9),
                price0: sqlite3_column_double(stmt, 10),
                price1: sqlite3_column_double(stmt, 11),
                pctPriceChange: sqlite3_column_double(stmt, 12),
                ppu0: sqlite3_column_double(stmt, 13),
                ppu1: sqlite3_column_double(stmt, 14),
                pctPpuChange: sqlite3_column_double(stmt, 15)
            ))
        }
        return rows
    }

    // MARK: - Re-import (rebuild the whole database from a folder of NFC-e XML files)

    func reimport(from folder: URL, progress: @escaping (String) -> Void) {
        guard let db else { return }
        progress("Procurando arquivos XML…")
        let importer = NFCeImporter()
        let result = importer.parseFolder(folder, progress: progress)

        progress("Gravando banco de dados…")
        sqlite3_exec(db, "BEGIN TRANSACTION", nil, nil, nil)
        sqlite3_exec(db, "DELETE FROM price_trend", nil, nil, nil)
        sqlite3_exec(db, "DELETE FROM price_yearly", nil, nil, nil)
        sqlite3_exec(db, "DELETE FROM shrinkflation", nil, nil, nil)
        sqlite3_exec(db, "DELETE FROM meta", nil, nil, nil)

        insertMeta(key: "source", value: "NOTAS_LITORAL NFC-e XML (reimportado)")
        insertMeta(key: "generated_at", value: ISO8601DateFormatter().string(from: Date()))
        insertMeta(key: "n_price_products", value: String(result.priceTrend.count))
        insertMeta(key: "n_shrink_products", value: String(result.shrinkflation.count))
        if let yearsData = try? JSONEncoder().encode(result.years),
           let yearsJSON = String(data: yearsData, encoding: .utf8) {
            insertMeta(key: "years_json", value: yearsJSON)
        }

        let insertTrendSQL = """
        INSERT INTO price_trend (product, unit, first_year, last_year, first_price, last_price, total_pct_change, cagr_pct)
        VALUES (?,?,?,?,?,?,?,?)
        """
        var trendStmt: OpaquePointer?
        sqlite3_prepare_v2(db, insertTrendSQL, -1, &trendStmt, nil)
        for r in result.priceTrend {
            sqlite3_reset(trendStmt)
            sqlite3_bind_text(trendStmt, 1, r.product, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(trendStmt, 2, r.unit, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(trendStmt, 3, r.firstYear, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(trendStmt, 4, r.lastYear, -1, SQLITE_TRANSIENT)
            sqlite3_bind_double(trendStmt, 5, r.firstPrice)
            sqlite3_bind_double(trendStmt, 6, r.lastPrice)
            sqlite3_bind_double(trendStmt, 7, r.totalPctChange)
            sqlite3_bind_double(trendStmt, 8, r.cagrPct)
            sqlite3_step(trendStmt)
        }
        sqlite3_finalize(trendStmt)

        let insertYearlySQL = "INSERT INTO price_yearly (product, year, price) VALUES (?,?,?)"
        var yearlyStmt: OpaquePointer?
        sqlite3_prepare_v2(db, insertYearlySQL, -1, &yearlyStmt, nil)
        for p in result.priceYearly {
            sqlite3_reset(yearlyStmt)
            sqlite3_bind_text(yearlyStmt, 1, p.product, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(yearlyStmt, 2, p.year, -1, SQLITE_TRANSIENT)
            sqlite3_bind_double(yearlyStmt, 3, p.price)
            sqlite3_step(yearlyStmt)
        }
        sqlite3_finalize(yearlyStmt)

        let insertShrinkSQL = """
        INSERT INTO shrinkflation (base, unit, first_year, last_year, first_name, last_name,
            size0, size1, pct_size_change, price0, price1, pct_price_change, ppu0, ppu1, pct_ppu_change)
        VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
        """
        var shrinkStmt: OpaquePointer?
        sqlite3_prepare_v2(db, insertShrinkSQL, -1, &shrinkStmt, nil)
        for r in result.shrinkflation {
            sqlite3_reset(shrinkStmt)
            sqlite3_bind_text(shrinkStmt, 1, r.base, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(shrinkStmt, 2, r.unit, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(shrinkStmt, 3, r.firstYear, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(shrinkStmt, 4, r.lastYear, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(shrinkStmt, 5, r.firstName, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(shrinkStmt, 6, r.lastName, -1, SQLITE_TRANSIENT)
            sqlite3_bind_double(shrinkStmt, 7, r.size0)
            sqlite3_bind_double(shrinkStmt, 8, r.size1)
            sqlite3_bind_double(shrinkStmt, 9, r.pctSizeChange)
            sqlite3_bind_double(shrinkStmt, 10, r.price0)
            sqlite3_bind_double(shrinkStmt, 11, r.price1)
            sqlite3_bind_double(shrinkStmt, 12, r.pctPriceChange)
            sqlite3_bind_double(shrinkStmt, 13, r.ppu0)
            sqlite3_bind_double(shrinkStmt, 14, r.ppu1)
            sqlite3_bind_double(shrinkStmt, 15, r.pctPpuChange)
            sqlite3_step(shrinkStmt)
        }
        sqlite3_finalize(shrinkStmt)

        sqlite3_exec(db, "COMMIT", nil, nil, nil)
        progress("Concluído: \(result.priceTrend.count) produtos rastreados, \(result.shrinkflation.count) reduções de volume detectadas.")
        loadMeta()
    }

    private func insertMeta(key: String, value: String) {
        guard let db else { return }
        var stmt: OpaquePointer?
        sqlite3_prepare_v2(db, "INSERT INTO meta (key, value) VALUES (?, ?)", -1, &stmt, nil)
        sqlite3_bind_text(stmt, 1, key, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, value, -1, SQLITE_TRANSIENT)
        sqlite3_step(stmt)
        sqlite3_finalize(stmt)
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
