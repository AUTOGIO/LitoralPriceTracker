import Foundation

/// Parses a folder of NFC-e XML receipts (recursively) and rebuilds the
/// price-trend and shrinkflation datasets from scratch. Pure Foundation:
/// XMLParser + NSRegularExpression, no third-party dependencies.
final class NFCeImporter {

    struct ImportResult {
        var years: [String] = []
        var priceTrend: [PriceTrendRow] = []
        var priceYearly: [StaplePoint] = []
        var shrinkflation: [ShrinkflationRow] = []
    }

    // MARK: - Single-file parsing

    private final class ReceiptDelegate: NSObject, XMLParserDelegate {
        var year: String?
        var items: [(product: String, qty: Double, total: Double)] = []

        private var currentElement = ""
        private var buffer = ""
        private var xProd: String?
        private var qCom: Double?
        private var vProd: Double?

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            currentElement = elementName
            buffer = ""
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            buffer += string
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            let value = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            switch elementName {
            case "dhEmi":
                if year == nil, value.count >= 4 {
                    year = String(value.prefix(4))
                }
            case "xProd":
                xProd = value
            case "qCom":
                qCom = Double(value)
            case "vProd":
                vProd = Double(value)
            case "det":
                if let p = xProd, let q = qCom, let v = vProd {
                    items.append((product: p, qty: q, total: v))
                }
                xProd = nil; qCom = nil; vProd = nil
            default:
                break
            }
            buffer = ""
        }
    }

    private func parseFile(_ url: URL) -> (year: String, items: [(product: String, qty: Double, total: Double)])? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let parser = XMLParser(data: data)
        let delegate = ReceiptDelegate()
        parser.delegate = delegate
        guard parser.parse(), let year = delegate.year else { return nil }
        return (year, delegate.items)
    }

    // MARK: - Folder walk + aggregation

    func parseFolder(_ folder: URL, progress: @escaping (String) -> Void) -> ImportResult {
        let fm = FileManager.default
        var xmlFiles: [URL] = []
        if let enumerator = fm.enumerator(at: folder, includingPropertiesForKeys: nil) {
            for case let fileURL as URL in enumerator where fileURL.pathExtension.lowercased() == "xml" {
                xmlFiles.append(fileURL)
            }
        }
        progress("Encontrados \(xmlFiles.count) arquivos XML. Processando…")

        // (product, year) -> aggregated qty / revenue
        var qtyByKey: [String: Double] = [:]
        var revByKey: [String: Double] = [:]
        var yearsSeen = Set<String>()

        var processed = 0
        for url in xmlFiles {
            if let parsed = parseFile(url) {
                yearsSeen.insert(parsed.year)
                for item in parsed.items {
                    let key = item.product + "\u{1}" + parsed.year
                    qtyByKey[key, default: 0] += item.qty
                    revByKey[key, default: 0] += item.total
                }
            }
            processed += 1
            if processed % 2000 == 0 {
                progress("Processados \(processed)/\(xmlFiles.count) arquivos…")
            }
        }

        let years = yearsSeen.sorted()
        progress("Calculando variação de preços em \(years.count) anos…")

        // product -> year -> price
        var priceByProductYear: [String: [String: Double]] = [:]
        for (key, qty) in qtyByKey where qty > 0 {
            let parts = key.split(separator: "\u{1}", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let product = String(parts[0])
            let year = String(parts[1])
            let rev = revByKey[key] ?? 0
            priceByProductYear[product, default: [:]][year] = rev / qty
        }

        var result = ImportResult()
        result.years = years

        var trendRows: [PriceTrendRow] = []
        var yearlyPoints: [StaplePoint] = []

        for (product, yearPrices) in priceByProductYear {
            let presentYears = years.filter { yearPrices[$0] != nil }
            guard presentYears.count >= 4 else { continue }
            let firstYear = presentYears.first!
            let lastYear = presentYears.last!
            guard firstYear != lastYear,
                  let p0 = yearPrices[firstYear], p0 > 0,
                  let p1 = yearPrices[lastYear] else { continue }

            let totalPct = (p1 - p0) / p0 * 100
            let nYears = (Int(lastYear) ?? 0) - (Int(firstYear) ?? 0)
            let cagr = nYears > 0 ? (pow(p1 / p0, 1.0 / Double(nYears)) - 1) * 100 : 0

            let unit = "" // unit isn't tracked at this granularity (matches sales unit, not size)
            trendRows.append(PriceTrendRow(
                product: product, unit: unit, firstYear: firstYear, lastYear: lastYear,
                firstPrice: p0, lastPrice: p1, totalPctChange: totalPct, cagrPct: cagr
            ))
            for y in years {
                if let p = yearPrices[y] {
                    yearlyPoints.append(StaplePoint(product: product, year: y, price: p))
                }
            }
        }

        result.priceTrend = trendRows
        result.priceYearly = yearlyPoints

        progress("Detectando reduções de embalagem (shrinkflation)…")
        result.shrinkflation = detectShrinkflation(priceByProductYear: priceByProductYear)

        return result
    }

    // MARK: - Shrinkflation detection (ports the same rules as the Python analysis)

    private static let sizeRegex = try! NSRegularExpression(
        pattern: "(\\d+(?:[.,]\\d+)?)\\s?(KG|GR|G|ML|L|LT)\\b",
        options: [.caseInsensitive]
    )

    private func parseSize(_ name: String) -> (base: String, value: Double, unit: String, rawUnit: String)? {
        let ns = name as NSString
        guard let match = Self.sizeRegex.firstMatch(in: name, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        let numStr = ns.substring(with: match.range(at: 1)).replacingOccurrences(of: ",", with: ".")
        let rawUnit = ns.substring(with: match.range(at: 2)).uppercased()
        guard let num = Double(numStr) else { return nil }

        var value = num
        var unit = rawUnit
        switch rawUnit {
        case "KG": value = num * 1000; unit = "G"
        case "G", "GR": unit = "G"
        case "L", "LT": value = num * 1000; unit = "ML"
        case "ML": unit = "ML"
        default: break
        }

        let before = ns.substring(to: match.range.location)
        let after = ns.substring(from: match.range.location + match.range.length)
        let base = (before + after)
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "  ", with: " ")
            .uppercased()
        return (base, value, unit, rawUnit)
    }

    private func detectShrinkflation(priceByProductYear: [String: [String: Double]]) -> [ShrinkflationRow] {
        // (base, unit) -> year -> [(size, productName, price, rawUnit)]
        struct Variant { let size: Double; let name: String; let price: Double; let rawUnit: String }
        var grouped: [String: [String: [Variant]]] = [:]

        for (product, yearPrices) in priceByProductYear {
            guard let parsed = parseSize(product) else { continue }
            let groupKey = parsed.base + "\u{1}" + parsed.unit
            for (year, price) in yearPrices {
                grouped[groupKey, default: [:]][year, default: []].append(
                    Variant(size: parsed.value, name: product, price: price, rawUnit: parsed.rawUnit)
                )
            }
        }

        var results: [ShrinkflationRow] = []
        var nextID = 1

        for (groupKey, yearData) in grouped {
            let parts = groupKey.split(separator: "\u{1}", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let unit = String(parts[1])
            let years = yearData.keys.sorted()
            guard years.count >= 2 else { continue }

            var yearSize: [String: Double] = [:]
            var yearPrice: [String: Double] = [:]
            var yearName: [String: String] = [:]
            var yearRawUnit: [String: String] = [:]

            for y in years {
                let variants = yearData[y]!
                let sizeCounts = Dictionary(grouping: variants, by: { $0.size }).mapValues { $0.count }
                let mostCommonSize = sizeCounts.max(by: { $0.value < $1.value })?.key ?? variants[0].size
                let matching = variants.filter { $0.size == mostCommonSize }
                yearSize[y] = mostCommonSize
                yearPrice[y] = matching.map(\.price).reduce(0, +) / Double(matching.count)
                yearName[y] = matching[0].name
                yearRawUnit[y] = matching[0].rawUnit
            }

            guard Set(yearSize.values).count >= 2 else { continue }
            let firstYear = years.first!, lastYear = years.last!
            guard yearRawUnit[firstYear] == yearRawUnit[lastYear] else { continue }

            let s0 = yearSize[firstYear]!, s1 = yearSize[lastYear]!
            guard s1 < s0, s0 > 0 else { continue }
            let pctSize = (s1 - s0) / s0 * 100
            guard pctSize >= -80, pctSize <= -3 else { continue }

            let p0 = yearPrice[firstYear]!, p1 = yearPrice[lastYear]!
            guard p0 > 0 else { continue }
            let ppu0 = p0 / s0, ppu1 = p1 / s1
            let pctPrice = (p1 - p0) / p0 * 100
            let pctPpu = (ppu1 - ppu0) / ppu0 * 100
            guard pctPpu <= 400 else { continue }

            results.append(ShrinkflationRow(
                id: nextID, base: String(parts[0]), unit: unit,
                firstYear: firstYear, lastYear: lastYear,
                firstName: yearName[firstYear]!, lastName: yearName[lastYear]!,
                size0: s0, size1: s1, pctSizeChange: pctSize,
                price0: p0, price1: p1, pctPriceChange: pctPrice,
                ppu0: ppu0, ppu1: ppu1, pctPpuChange: pctPpu
            ))
            nextID += 1
        }

        return results.sorted { $0.pctPpuChange > $1.pctPpuChange }
    }
}
