import Foundation

/// Parses NFC-e XML receipts and SEFAZ pipe-delimited TXT dumps, then builds
/// price-trend and shrinkflation datasets. Pure Foundation — no third-party deps.
public final class NFCeImporter {

    public init() {}

    // MARK: - Single-file XML parsing

    private final class ReceiptDelegate: NSObject, XMLParserDelegate {
        var year: String?
        var items: [(product: String, qty: Double, total: Double)] = []

        private var currentElement = ""
        private var buffer = ""
        private var xProd: String?
        private var qCom: Double?
        private var vProd: Double?

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            currentElement = elementName
            buffer = ""
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            buffer += string
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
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
                    items.append((product: NFCeImporter.normalizeProduct(p), qty: q, total: v))
                }
                xProd = nil; qCom = nil; vProd = nil
            default:
                break
            }
            buffer = ""
        }
    }

    public func parseXMLFile(_ url: URL) -> (year: String, items: [(product: String, qty: Double, total: Double)])? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let parser = XMLParser(data: data)
        let delegate = ReceiptDelegate()
        parser.delegate = delegate
        guard parser.parse(), let year = delegate.year else { return nil }
        return (year, delegate.items)
    }

    // MARK: - SEFAZ TXT

    /// Parses one SEFAZ pipe-delimited dump. Header:
    /// `Data_de_emissao|Descricao_do_Produto_ou_servicos|...|Quant_com|Valor_unit_com|Valor_total_prod`
    public func parseTXTFile(_ url: URL) -> [(year: String, product: String, qty: Double, total: Double)] {
        guard let raw = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        var rows: [(year: String, product: String, qty: Double, total: Double)] = []
        var isHeader = true
        for line in raw.split(whereSeparator: \.isNewline) {
            if isHeader {
                isHeader = false
                continue
            }
            let parts = line.split(separator: "|", omittingEmptySubsequences: false)
            guard parts.count >= 8 else { continue }
            let date = String(parts[0])
            guard date.count >= 4 else { continue }
            let year = String(date.prefix(4))
            let product = Self.normalizeProduct(String(parts[1]))
            guard !product.isEmpty else { continue }
            guard let qty = Self.parseBRDouble(String(parts[5])),
                  let total = Self.parseBRDouble(String(parts[7])),
                  qty > 0 else { continue }
            rows.append((year: year, product: product, qty: qty, total: total))
        }
        return rows
    }

    private static func looksLikeSEFAZDump(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let data = handle.readData(ofLength: 200)
        guard let head = String(data: data, encoding: .utf8) else { return false }
        return head.contains("Data_de_emissao") && head.contains("Descricao_do_Produto")
    }

    public static func parseBRDouble(_ value: String) -> Double? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        if trimmed.contains(",") {
            let normalized = trimmed
                .replacingOccurrences(of: ".", with: "")
                .replacingOccurrences(of: ",", with: ".")
            return Double(normalized)
        }
        return Double(trimmed)
    }

    /// Canonical product key so XML/TXT casing differences (e.g. 2026) still match.
    public static func normalizeProduct(_ name: String) -> String {
        name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .uppercased()
    }

    // MARK: - Folder walk + aggregation

    public func parseFolder(_ folder: URL, progress: @escaping (String) -> Void) -> ImportResult {
        let fm = FileManager.default
        var xmlFiles: [URL] = []
        var txtFiles: [URL] = []
        if let enumerator = fm.enumerator(at: folder, includingPropertiesForKeys: nil) {
            for case let fileURL as URL in enumerator {
                switch fileURL.pathExtension.lowercased() {
                case "xml":
                    xmlFiles.append(fileURL)
                case "txt":
                    // Only SEFAZ pipe dumps (skip e.g. CHAVES_NAO_ENCONTRADAS.txt)
                    if Self.looksLikeSEFAZDump(fileURL) {
                        txtFiles.append(fileURL)
                    }
                default: break
                }
            }
        }
        progress("Encontrados \(xmlFiles.count) XML e \(txtFiles.count) TXT. Processando…")

        var qtyByKey: [String: Double] = [:]
        var revByKey: [String: Double] = [:]
        var yearsSeen = Set<String>()

        var processed = 0
        for url in xmlFiles {
            if let parsed = parseXMLFile(url) {
                yearsSeen.insert(parsed.year)
                for item in parsed.items {
                    let key = item.product + "\u{1}" + parsed.year
                    qtyByKey[key, default: 0] += item.qty
                    revByKey[key, default: 0] += item.total
                }
            }
            processed += 1
            if processed % 2000 == 0 {
                progress("Processados \(processed)/\(xmlFiles.count) XML…")
            }
        }

        for url in txtFiles {
            let rows = parseTXTFile(url)
            for row in rows {
                yearsSeen.insert(row.year)
                let key = row.product + "\u{1}" + row.year
                qtyByKey[key, default: 0] += row.qty
                revByKey[key, default: 0] += row.total
            }
            progress("Processado TXT: \(url.lastPathComponent) (\(rows.count) linhas)…")
        }

        let years = yearsSeen.sorted()
        progress("Calculando variação de preços em \(years.count) anos…")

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
        result.xmlFileCount = xmlFiles.count
        result.txtFileCount = txtFiles.count

        var productsPerYear: [String: Int] = [:]
        for year in years {
            productsPerYear[year] = priceByProductYear.values.filter { $0[year] != nil }.count
        }
        result.productsPerYear = productsPerYear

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

            trendRows.append(PriceTrendRow(
                product: product, unit: "", firstYear: firstYear, lastYear: lastYear,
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

    // MARK: - Shrinkflation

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
