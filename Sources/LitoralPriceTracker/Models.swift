import Foundation

struct PriceTrendRow: Identifiable, Hashable {
    var id: String { product }
    let product: String
    let unit: String
    let firstYear: String
    let lastYear: String
    let firstPrice: Double
    let lastPrice: Double
    let totalPctChange: Double
    let cagrPct: Double
}

struct ShrinkflationRow: Identifiable, Hashable {
    let id: Int
    let base: String
    let unit: String
    let firstYear: String
    let lastYear: String
    let firstName: String
    let lastName: String
    let size0: Double
    let size1: Double
    let pctSizeChange: Double
    let price0: Double
    let price1: Double
    let pctPriceChange: Double
    let ppu0: Double
    let ppu1: Double
    let pctPpuChange: Double
}

struct StaplePoint: Identifiable {
    var id: String { product + year }
    let product: String
    let year: String
    let price: Double
}

struct DatasetMeta {
    var source: String = ""
    var generatedAt: String = ""
    var years: [String] = []
    var nPriceProducts: Int = 0
    var nShrinkProducts: Int = 0
}
