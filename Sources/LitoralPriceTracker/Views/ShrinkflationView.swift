import SwiftUI
import Charts

struct ShrinkflationView: View {
    @EnvironmentObject var db: DatabaseManager

    @State private var rows: [ShrinkflationRow] = []
    @State private var search = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                topChart
                tableSection
            }
            .padding(24)
        }
        .onAppear(perform: reload)
        .navigationTitle("Shrinkflation")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Produtos com Redução de Volume/Peso")
                .font(.title2).bold()
            Text("Mesmo produto (marca/variante) comparado entre anos, quando o tamanho da embalagem diminuiu. \(db.meta.nShrinkProducts) casos detectados.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var topChart: some View {
        let top15 = Array(rows.sorted { $0.pctPpuChange > $1.pctPpuChange }.prefix(15))
        return GroupBox("Top 15 — Maior Alta no Preço por Unidade") {
            Chart {
                ForEach(top15) { row in
                    BarMark(
                        x: .value("Alta %", row.pctPpuChange),
                        y: .value("Produto", short(row.firstName))
                    )
                    .foregroundStyle(.red.opacity(0.8))
                }
            }
            .frame(height: 380)
            .padding(8)
        }
    }

    private var tableSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                TextField("Buscar produto…", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 320)
                    .onChange(of: search) { _, _ in reload() }

                Table(rows) {
                    TableColumn("Antes") { r in
                        VStack(alignment: .leading) {
                            Text(r.firstName).font(.caption)
                            Text("\(r.firstYear) · \(sizeLabel(r.size0, r.unit)) · \(currency(r.price0))")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    TableColumn("Depois") { r in
                        VStack(alignment: .leading) {
                            Text(r.lastName).font(.caption)
                            Text("\(r.lastYear) · \(sizeLabel(r.size1, r.unit)) · \(currency(r.price1))")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    TableColumn("Δ Tamanho") { r in
                        Text(pct(r.pctSizeChange)).foregroundStyle(.green).bold()
                    }.width(90)
                    TableColumn("Δ Preço Nominal") { r in
                        Text(pct(r.pctPriceChange))
                    }.width(110)
                    TableColumn("Δ Preço/Unidade") { r in
                        Text(pct(r.pctPpuChange)).foregroundStyle(.red).bold()
                    }.width(110)
                }
                .frame(minHeight: 420)
            }
            .padding(8)
        } label: {
            Text("Todos os Casos (\(rows.count) exibidos)")
        }
    }

    private func reload() {
        rows = db.fetchShrinkflation(search: search, sortColumn: "pct_ppu_change", ascending: false)
    }

    private func short(_ name: String) -> String {
        String(name.prefix(40))
    }

    private func sizeLabel(_ v: Double, _ unit: String) -> String {
        String(format: "%.0f", v) + (unit == "G" ? "g" : "ml")
    }

    private func currency(_ v: Double) -> String {
        "R$ " + String(format: "%.2f", v)
    }

    private func pct(_ v: Double) -> String {
        (v >= 0 ? "+" : "") + String(format: "%.1f", v) + "%"
    }
}
