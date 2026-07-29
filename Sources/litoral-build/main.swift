import Foundation
import SQLite3
import LitoralCore

@main
enum LitoralBuild {
    static func main() {
        let args = CommandLine.arguments
        guard args.count == 3 else {
            fputs("""
            Usage: litoral-build <input-folder> <output.sqlite>

            Parses NFC-e XML + SEFAZ TXT under <input-folder> and writes a
            fresh analytics database to <output.sqlite>.

            """, stderr)
            exit(2)
        }

        let input = URL(fileURLWithPath: args[1], isDirectory: true)
        let output = URL(fileURLWithPath: args[2])

        guard FileManager.default.fileExists(atPath: input.path) else {
            fputs("Input folder not found: \(input.path)\n", stderr)
            exit(1)
        }

        print("Input:  \(input.path)")
        print("Output: \(output.path)")

        let importer = NFCeImporter()
        let result = importer.parseFolder(input) { message in
            print(message)
        }

        do {
            let db = try DatasetStore.write(
                result: result,
                to: output,
                source: "NOTAS_LITORAL NFC-e XML + SEFAZ TXT (Supermercado Litoral)",
                note: "Rebuilt by litoral-build; XML year folders + root SEFAZ TXT"
            )
            sqlite3_close(db)
        } catch {
            fputs("Write failed: \(error)\n", stderr)
            exit(1)
        }

        print("")
        print("=== Build report ===")
        print("XML files: \(result.xmlFileCount)")
        print("TXT files: \(result.txtFileCount)")
        print("Years: \(result.years.joined(separator: ", "))")
        print("Trend products (≥4 years): \(result.priceTrend.count)")
        print("Yearly rows: \(result.priceYearly.count)")
        print("Shrinkflation: \(result.shrinkflation.count)")
        print("Products per year (all SKUs):")
        for year in result.years {
            let count = result.productsPerYear[year] ?? 0
            print("  \(year): \(count)")
        }
        print("Wrote \(output.path)")
    }
}
