import Foundation
import XCTest
import SQLite3
@testable import LitoralCore

final class NFCeImporterTests: XCTestCase {
    private var importer: NFCeImporter!
    private var fixturesDir: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        importer = NFCeImporter()
        fixturesDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LitoralCoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: fixturesDir, withIntermediateDirectories: true)

        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <nfeProc>
          <NFe>
            <infNFe>
              <ide>
                <dhEmi>2024-12-26T10:00:00-03:00</dhEmi>
              </ide>
              <det nItem="1">
                <prod>
                  <xProd>Arroz Tipo 1 5KG</xProd>
                  <qCom>1.0000</qCom>
                  <vProd>22.90</vProd>
                </prod>
              </det>
              <det nItem="2">
                <prod>
                  <xProd>Feijao Carioca 1KG</xProd>
                  <qCom>2.0000</qCom>
                  <vProd>15.80</vProd>
                </prod>
              </det>
            </infNFe>
          </NFe>
        </nfeProc>
        """
        try xml.write(to: fixturesDir.appendingPathComponent("sample.xml"), atomically: true, encoding: .utf8)

        let txt = """
        Data_de_emissao|Descricao_do_Produto_ou_servicos|NCM_prod|CST_prod|Unid_com|Quant_com|Valor_unit_com|Valor_total_prod
        2026-07-05 09:00:02|Macarrao Vitamassa 400G Espagu|19021900|60|UN|1,00|2,39|2,39
        2026-07-05 09:00:02|Ades Morango Tp 1Lt|22029900|00|UN|1,00|10,49|10,49
        """
        try txt.write(to: fixturesDir.appendingPathComponent("sample.txt"), atomically: true, encoding: .utf8)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: fixturesDir)
        try super.tearDownWithError()
    }

    func testParseBRDouble() {
        XCTAssertEqual(NFCeImporter.parseBRDouble("1,00"), 1.0)
        XCTAssertEqual(NFCeImporter.parseBRDouble("10,49"), 10.49)
        XCTAssertEqual(NFCeImporter.parseBRDouble("1.234,56"), 1234.56)
        XCTAssertEqual(NFCeImporter.parseBRDouble("2.39"), 2.39)
    }

    func testNormalizeProduct() {
        XCTAssertEqual(NFCeImporter.normalizeProduct("  Arroz  Tipo 1 "), "ARROZ TIPO 1")
        XCTAssertEqual(
            NFCeImporter.normalizeProduct("Macarrao Vitamassa 400G"),
            NFCeImporter.normalizeProduct("MACARRAO VITAMASSA 400G")
        )
    }

    func testParseFixtureXML() throws {
        let url = fixturesDir.appendingPathComponent("sample.xml")
        let parsed = try XCTUnwrap(importer.parseXMLFile(url))
        XCTAssertEqual(parsed.year, "2024")
        XCTAssertEqual(parsed.items.count, 2)
        XCTAssertEqual(parsed.items[0].product, "ARROZ TIPO 1 5KG")
        XCTAssertEqual(parsed.items[0].qty, 1)
        XCTAssertEqual(parsed.items[0].total, 22.9, accuracy: 0.001)
    }

    func testParseFixtureTXT() throws {
        let url = fixturesDir.appendingPathComponent("sample.txt")
        let rows = importer.parseTXTFile(url)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].year, "2026")
        XCTAssertEqual(rows[0].product, "MACARRAO VITAMASSA 400G ESPAGU")
        XCTAssertEqual(rows[0].qty, 1)
        XCTAssertEqual(rows[0].total, 2.39, accuracy: 0.001)
    }

    func testParseFolderBuildsTrend() throws {
        let result = importer.parseFolder(fixturesDir) { _ in }
        XCTAssertEqual(result.xmlFileCount, 1)
        XCTAssertEqual(result.txtFileCount, 1)
        XCTAssertFalse(result.years.isEmpty)
        XCTAssertTrue(result.years.contains("2024"))
        XCTAssertTrue(result.years.contains("2026"))
        // Single-year fixtures alone cannot meet ≥4-year trend threshold.
        XCTAssertTrue(result.priceTrend.isEmpty)
    }

    func testMultiYearFolderBuildsTrendAndYearly() throws {
        let dir = fixturesDir.appendingPathComponent("multi-year", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        for (year, price) in [("2020", "10.00"), ("2021", "11.00"), ("2022", "12.00"), ("2023", "13.00")] {
            let xml = Self.receiptXML(year: year, product: "Arroz Estavel 1KG", qty: "1.0000", total: price)
            try xml.write(
                to: dir.appendingPathComponent("\(year).xml"),
                atomically: true,
                encoding: .utf8
            )
        }

        let result = importer.parseFolder(dir) { _ in }
        XCTAssertEqual(result.xmlFileCount, 4)
        XCTAssertEqual(result.years.count, 4)
        XCTAssertEqual(result.priceTrend.count, 1)
        let trend = try XCTUnwrap(result.priceTrend.first)
        XCTAssertEqual(trend.product, "ARROZ ESTAVEL 1KG")
        XCTAssertEqual(trend.firstYear, "2020")
        XCTAssertEqual(trend.lastYear, "2023")
        XCTAssertEqual(trend.firstPrice, 10.0, accuracy: 0.001)
        XCTAssertEqual(trend.lastPrice, 13.0, accuracy: 0.001)
        XCTAssertEqual(result.priceYearly.count, 4)
        XCTAssertGreaterThan(trend.totalPctChange, 0)
    }

    func testShrinkflationDetection() throws {
        let dir = fixturesDir.appendingPathComponent("shrink", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let large = Self.receiptXML(year: "2020", product: "Cafe Pilao 500G Tradicional", qty: "1.0000", total: "20.00")
        let small = Self.receiptXML(year: "2023", product: "Cafe Pilao 250G Tradicional", qty: "1.0000", total: "18.00")
        try large.write(to: dir.appendingPathComponent("2020.xml"), atomically: true, encoding: .utf8)
        try small.write(to: dir.appendingPathComponent("2023.xml"), atomically: true, encoding: .utf8)

        let result = importer.parseFolder(dir) { _ in }
        XCTAssertEqual(result.shrinkflation.count, 1)
        let row = try XCTUnwrap(result.shrinkflation.first)
        XCTAssertEqual(row.size0, 500, accuracy: 0.001)
        XCTAssertEqual(row.size1, 250, accuracy: 0.001)
        XCTAssertLessThan(row.pctSizeChange, 0)
        XCTAssertGreaterThan(row.pctPpuChange, 0)
    }

    private static func receiptXML(year: String, product: String, qty: String, total: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <nfeProc>
          <NFe>
            <infNFe>
              <ide>
                <dhEmi>\(year)-06-15T10:00:00-03:00</dhEmi>
              </ide>
              <det nItem="1">
                <prod>
                  <xProd>\(product)</xProd>
                  <qCom>\(qty)</qCom>
                  <vProd>\(total)</vProd>
                </prod>
              </det>
            </infNFe>
          </NFe>
        </nfeProc>
        """
    }
}

final class DatasetStoreTests: XCTestCase {
    func testWriteRoundTripAndMeta() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("litoral-store-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }

        var result = ImportResult()
        result.years = ["2020", "2021", "2022", "2023"]
        result.priceTrend = [
            PriceTrendRow(
                product: "ARROZ ESTAVEL 1KG",
                unit: "",
                firstYear: "2020",
                lastYear: "2023",
                firstPrice: 10,
                lastPrice: 13,
                totalPctChange: 30,
                cagrPct: 9
            )
        ]
        result.priceYearly = [
            StaplePoint(product: "ARROZ ESTAVEL 1KG", year: "2020", price: 10),
            StaplePoint(product: "ARROZ ESTAVEL 1KG", year: "2023", price: 13),
        ]
        result.shrinkflation = [
            ShrinkflationRow(
                id: 1,
                base: "CAFE PILAO TRADICIONAL",
                unit: "G",
                firstYear: "2020",
                lastYear: "2023",
                firstName: "CAFE PILAO 500G TRADICIONAL",
                lastName: "CAFE PILAO 250G TRADICIONAL",
                size0: 500,
                size1: 250,
                pctSizeChange: -50,
                price0: 20,
                price1: 18,
                pctPriceChange: -10,
                ppu0: 0.04,
                ppu1: 0.072,
                pctPpuChange: 80
            )
        ]
        result.productsPerYear = ["2020": 1, "2023": 1]

        let db = try DatasetStore.write(
            result: result,
            to: url,
            source: "unit-test",
            note: "round-trip"
        )
        defer { sqlite3_close(db) }

        let meta = DatasetStore.readMeta(from: db)
        XCTAssertEqual(meta.source, "unit-test")
        XCTAssertEqual(meta.note, "round-trip")
        XCTAssertEqual(meta.nPriceProducts, 1)
        XCTAssertEqual(meta.nShrinkProducts, 1)
        XCTAssertEqual(meta.schemaVersion, DatasetStore.schemaVersion)
        XCTAssertEqual(meta.years, ["2020", "2021", "2022", "2023"])
        XCTAssertFalse(meta.generatedAt.isEmpty)

        var countStmt: OpaquePointer?
        XCTAssertEqual(sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM price_trend", -1, &countStmt, nil), SQLITE_OK)
        XCTAssertEqual(sqlite3_step(countStmt), SQLITE_ROW)
        XCTAssertEqual(sqlite3_column_int(countStmt, 0), 1)
        sqlite3_finalize(countStmt)

        XCTAssertEqual(sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM price_yearly", -1, &countStmt, nil), SQLITE_OK)
        XCTAssertEqual(sqlite3_step(countStmt), SQLITE_ROW)
        XCTAssertEqual(sqlite3_column_int(countStmt, 0), 2)
        sqlite3_finalize(countStmt)

        XCTAssertEqual(sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM shrinkflation", -1, &countStmt, nil), SQLITE_OK)
        XCTAssertEqual(sqlite3_step(countStmt), SQLITE_ROW)
        XCTAssertEqual(sqlite3_column_int(countStmt, 0), 1)
        sqlite3_finalize(countStmt)
    }

    func testReplaceAllRollsBackOnFailure() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("litoral-rollback-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }

        var good = ImportResult()
        good.priceTrend = [
            PriceTrendRow(
                product: "KEEP ME",
                unit: "",
                firstYear: "2020",
                lastYear: "2023",
                firstPrice: 1,
                lastPrice: 2,
                totalPctChange: 100,
                cagrPct: 26
            )
        ]
        let db = try DatasetStore.write(result: good, to: url, source: "seed")
        defer { sqlite3_close(db) }

        var err: UnsafeMutablePointer<CChar>?
        let triggerSQL = """
        CREATE TRIGGER fail_trend_insert BEFORE INSERT ON price_trend
        BEGIN
          SELECT RAISE(ABORT, 'forced failure');
        END;
        """
        XCTAssertEqual(sqlite3_exec(db, triggerSQL, nil, nil, &err), SQLITE_OK)
        sqlite3_free(err)

        var bad = ImportResult()
        bad.priceTrend = [
            PriceTrendRow(
                product: "SHOULD NOT COMMIT",
                unit: "",
                firstYear: "2020",
                lastYear: "2023",
                firstPrice: 9,
                lastPrice: 9,
                totalPctChange: 0,
                cagrPct: 0
            )
        ]
        XCTAssertThrowsError(try DatasetStore.replaceAll(db: db, result: bad, source: "should-fail"))

        let meta = DatasetStore.readMeta(from: db)
        XCTAssertEqual(meta.source, "seed")

        var countStmt: OpaquePointer?
        XCTAssertEqual(
            sqlite3_prepare_v2(db, "SELECT product FROM price_trend LIMIT 1", -1, &countStmt, nil),
            SQLITE_OK
        )
        XCTAssertEqual(sqlite3_step(countStmt), SQLITE_ROW)
        XCTAssertEqual(String(cString: sqlite3_column_text(countStmt, 0)), "KEEP ME")
        sqlite3_finalize(countStmt)
    }
}
