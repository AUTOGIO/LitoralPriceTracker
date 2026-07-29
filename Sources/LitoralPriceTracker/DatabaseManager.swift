import Foundation
import SQLite3
import LitoralCore

// Raw sqlite3 C API wrapper. Deliberately dependency-free: no SQLite.swift/GRDB,
// just the system libsqlite3 that ships with macOS.
//
// All sqlite3_* calls on `db` go through `dbQueue` so UI reads never race
// with background reimport writes (AUDIT-002).
final class DatabaseManager: ObservableObject {

    @Published var meta = DatasetMeta()
    @Published var lastError: String?
    @Published var isImporting = false

    private var db: OpaquePointer?
    private let dbQueue = DispatchQueue(label: "com.litoral.databasemanager")
    let dbURL: URL

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = appSupport.appendingPathComponent("LitoralPriceTracker", isDirectory: true)
        self.dbURL = dir.appendingPathComponent("litoral.sqlite")

        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            lastError = "Não foi possível criar Application Support: \(error.localizedDescription)"
        }

        seedFromBundleIfNeeded()
        openDatabase()
        if let db {
            do {
                try DatasetStore.ensureSchema(db)
            } catch {
                lastError = "Falha ao garantir schema: \(error)"
            }
        }
        loadMeta()
    }

    deinit {
        dbQueue.sync {
            if db != nil { sqlite3_close(db) }
            db = nil
        }
    }

    // MARK: - Seed / refresh from bundled snapshot (AUDIT-003, AUDIT-006)

    /// Copies the bundled sqlite into Application Support when missing, or when
    /// the bundle's `generated_at` is newer than the local copy (and the local
    /// copy was not produced by a UI reimport).
    private func seedFromBundleIfNeeded() {
        let fm = FileManager.default
        guard let bundled = Bundle.module.url(forResource: "litoral", withExtension: "sqlite") else {
            if !fm.fileExists(atPath: dbURL.path) {
                lastError = "Snapshot embutido (litoral.sqlite) não encontrado no bundle."
            }
            return
        }

        if !fm.fileExists(atPath: dbURL.path) {
            do {
                try fm.copyItem(at: bundled, to: dbURL)
            } catch {
                lastError = "Falha ao copiar snapshot embutido: \(error.localizedDescription)"
            }
            return
        }

        let localGenerated = DatasetStore.readGeneratedAt(from: dbURL) ?? ""
        let bundleGenerated = DatasetStore.readGeneratedAt(from: bundled) ?? ""
        guard !bundleGenerated.isEmpty,
              bundleGenerated > localGenerated else {
            return
        }

        // Preserve intentional UI reimports (note marks them); otherwise refresh.
        if let db = openTemporary(dbURL),
           DatasetStore.readMeta(from: db).note.contains("Reimportado pela UI") {
            sqlite3_close(db)
            return
        }

        do {
            let backup = dbURL.appendingPathExtension("old")
            if fm.fileExists(atPath: backup.path) {
                try fm.removeItem(at: backup)
            }
            try fm.moveItem(at: dbURL, to: backup)
            try fm.copyItem(at: bundled, to: dbURL)
            try? fm.removeItem(at: backup)
        } catch {
            lastError = "Falha ao atualizar snapshot local a partir do bundle: \(error.localizedDescription)"
        }
    }

    private func openTemporary(_ url: URL) -> OpaquePointer? {
        var handle: OpaquePointer?
        guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            return nil
        }
        return handle
    }

    private func openDatabase() {
        if sqlite3_open(dbURL.path, &db) != SQLITE_OK {
            lastError = "Não foi possível abrir o banco de dados em \(dbURL.path)"
            db = nil
        }
    }

    private func closeDatabase() {
        if let db {
            sqlite3_close(db)
            self.db = nil
        }
    }

    // MARK: - Meta

    private func loadMeta() {
        let snapshot: DatasetMeta = dbQueue.sync {
            guard let db else { return DatasetMeta() }
            return DatasetStore.readMeta(from: db)
        }
        if Thread.isMainThread {
            meta = snapshot
        } else {
            DispatchQueue.main.async { self.meta = snapshot }
        }
    }

    // MARK: - Price trend

    func fetchPriceTrend(search: String, sortColumn: String, ascending: Bool) -> [PriceTrendRow] {
        dbQueue.sync {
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
    }

    func fetchYearlyPrices(for products: [String]) -> [StaplePoint] {
        dbQueue.sync {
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
    }

    /// Products with the widest year coverage (fallback when hardcoded staples drift).
    func fetchTopProductsByYearCoverage(limit: Int) -> [String] {
        dbQueue.sync {
            guard let db, limit > 0 else { return [] }
            var names: [String] = []
            let sql = """
            SELECT product, COUNT(DISTINCT year) AS n
            FROM price_yearly
            GROUP BY product
            ORDER BY n DESC, product ASC
            LIMIT ?
            """
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int(stmt, 1, Int32(limit))
            while sqlite3_step(stmt) == SQLITE_ROW {
                names.append(String(cString: sqlite3_column_text(stmt, 0)))
            }
            return names
        }
    }

    // MARK: - Shrinkflation

    func fetchShrinkflation(search: String, sortColumn: String, ascending: Bool) -> [ShrinkflationRow] {
        dbQueue.sync {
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
    }

    // MARK: - Re-import

    /// Parses on the caller's queue, then closes the live connection and writes
    /// via `DatasetStore.write` on `dbQueue` so UI queries never share the handle.
    func reimport(from folder: URL, progress: @escaping (String) -> Void) {
        progress("Procurando arquivos XML e TXT…")
        let importer = NFCeImporter()
        let result = importer.parseFolder(folder, progress: progress)

        progress("Gravando banco de dados…")
        var writeError: String?
        dbQueue.sync {
            closeDatabase()
            do {
                let handle = try DatasetStore.write(
                    result: result,
                    to: dbURL,
                    source: "NOTAS_LITORAL NFC-e XML + SEFAZ TXT (reimportado)",
                    note: "Reimportado pela UI do app"
                )
                sqlite3_close(handle)
                openDatabase()
            } catch {
                writeError = "Falha ao gravar reimportação: \(error)"
                openDatabase()
            }
        }

        if let writeError {
            DispatchQueue.main.async { self.lastError = writeError }
            progress(writeError)
            return
        }

        progress("Concluído: \(result.priceTrend.count) produtos rastreados, \(result.shrinkflation.count) reduções de volume detectadas.")
        loadMeta()
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
