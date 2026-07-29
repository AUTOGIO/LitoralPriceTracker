import SwiftUI
import Charts

struct PriceEvolutionView: View {
    @EnvironmentObject var db: DatabaseManager

    @State private var rows: [PriceTrendRow] = []
    @State private var staplePoints: [StaplePoint] = []
    @State private var staplesNote: String?
    @State private var search = ""
    @State private var sortColumn = "total_pct_change"
    @State private var ascending = false

    private let staples = [
        "ARROZ TIO JOAO 1KG POLIDO",
        "FEIJAO COMETA 1KG PRETO",
        "CAFE PILAO 250G TRADICIONAL VACUO",
        "ACUCAR ESTRELA 1KG REF.ESPECIAL",
        "OLEO SOYA 900ML DE SOJA PET",
        "BANANA PRATA KG",
        "PAO LITORAL FRANCES KG",
        "LEITE BETANIA 1L INTEGRAL TAMPA ROSCA",
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                staplesChart
                tableSection
            }
            .padding(24)
        }
        .onAppear(perform: reload)
        .navigationTitle("Evolução de Preços")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Evolução de Preços (\(db.meta.years.first ?? "")–\(db.meta.years.last ?? ""))")
                .font(.title2).bold()
            Text("Preço médio ponderado por quantidade, comparando o primeiro e o último ano com dados de cada produto.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var staplesChart: some View {
        GroupBox("Itens Básicos ao Longo dos Anos") {
            VStack(alignment: .leading, spacing: 8) {
                if let staplesNote {
                    Text(staplesNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if staplePoints.isEmpty {
                    Text("Nenhum item básico encontrado no banco atual.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(height: 120, alignment: .center)
                        .frame(maxWidth: .infinity)
                } else {
                    Chart {
                        ForEach(staplePoints) { point in
                            LineMark(
                                x: .value("Ano", point.year),
                                y: .value("Preço", point.price)
                            )
                            .foregroundStyle(by: .value("Produto", shortName(point.product)))
                            .symbol(by: .value("Produto", shortName(point.product)))
                        }
                    }
                    .frame(height: 320)
                    .padding(8)
                }
            }
        }
    }

    private var tableSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                TextField("Buscar produto…", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 320)
                    .onChange(of: search) { _, _ in reloadTable() }

                Table(rows) {
                    TableColumn("Produto") { row in
                        Text(row.product).font(.callout)
                    }
                    TableColumn("Ano Inicial") { row in Text(row.firstYear) }.width(70)
                    TableColumn("Preço Inicial") { row in Text(currency(row.firstPrice)) }.width(100)
                    TableColumn("Ano Final") { row in Text(row.lastYear) }.width(70)
                    TableColumn("Preço Final") { row in Text(currency(row.lastPrice)) }.width(100)
                    TableColumn("Variação") { row in
                        Text(pct(row.totalPctChange))
                            .foregroundStyle(row.totalPctChange >= 0 ? .red : .green)
                            .bold()
                    }.width(90)
                    TableColumn("CAGR/ano") { row in Text(pct(row.cagrPct)) }.width(90)
                }
                .frame(minHeight: 420)
            }
            .padding(8)
        } label: {
            Text("Produtos (\(rows.count) exibidos, ordenados por maior variação)")
        }
    }

    private func reload() {
        var points = db.fetchYearlyPrices(for: staples)
        let present = Set(points.map(\.product))
        let missing = staples.filter { !present.contains($0) }
        if points.isEmpty {
            let fallback = db.fetchTopProductsByYearCoverage(limit: staples.count)
            points = db.fetchYearlyPrices(for: fallback)
            staplesNote = points.isEmpty
                ? nil
                : "Itens básicos padrão ausentes; mostrando \(fallback.count) produtos com maior cobertura anual."
        } else if !missing.isEmpty {
            staplesNote = "\(missing.count) item(ns) básico(s) ausente(s) no banco (ex.: \(missing[0]))."
        } else {
            staplesNote = nil
        }
        staplePoints = points
        reloadTable()
    }

    private func reloadTable() {
        rows = db.fetchPriceTrend(search: search, sortColumn: sortColumn, ascending: ascending)
    }

    private func shortName(_ name: String) -> String {
        let words = name.split(separator: " ")
        return words.prefix(3).joined(separator: " ")
    }

    private func currency(_ v: Double) -> String {
        "R$ " + String(format: "%.2f", v)
    }

    private func pct(_ v: Double) -> String {
        (v >= 0 ? "+" : "") + String(format: "%.1f", v) + "%"
    }
}
