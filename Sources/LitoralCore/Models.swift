import Foundation

public struct PriceTrendRow: Identifiable, Hashable, Sendable {
    public var id: String { product }
    public let product: String
    public let unit: String
    public let firstYear: String
    public let lastYear: String
    public let firstPrice: Double
    public let lastPrice: Double
    public let totalPctChange: Double
    public let cagrPct: Double

    public init(
        product: String,
        unit: String,
        firstYear: String,
        lastYear: String,
        firstPrice: Double,
        lastPrice: Double,
        totalPctChange: Double,
        cagrPct: Double
    ) {
        self.product = product
        self.unit = unit
        self.firstYear = firstYear
        self.lastYear = lastYear
        self.firstPrice = firstPrice
        self.lastPrice = lastPrice
        self.totalPctChange = totalPctChange
        self.cagrPct = cagrPct
    }
}

public struct ShrinkflationRow: Identifiable, Hashable, Sendable {
    public let id: Int
    public let base: String
    public let unit: String
    public let firstYear: String
    public let lastYear: String
    public let firstName: String
    public let lastName: String
    public let size0: Double
    public let size1: Double
    public let pctSizeChange: Double
    public let price0: Double
    public let price1: Double
    public let pctPriceChange: Double
    public let ppu0: Double
    public let ppu1: Double
    public let pctPpuChange: Double

    public init(
        id: Int,
        base: String,
        unit: String,
        firstYear: String,
        lastYear: String,
        firstName: String,
        lastName: String,
        size0: Double,
        size1: Double,
        pctSizeChange: Double,
        price0: Double,
        price1: Double,
        pctPriceChange: Double,
        ppu0: Double,
        ppu1: Double,
        pctPpuChange: Double
    ) {
        self.id = id
        self.base = base
        self.unit = unit
        self.firstYear = firstYear
        self.lastYear = lastYear
        self.firstName = firstName
        self.lastName = lastName
        self.size0 = size0
        self.size1 = size1
        self.pctSizeChange = pctSizeChange
        self.price0 = price0
        self.price1 = price1
        self.pctPriceChange = pctPriceChange
        self.ppu0 = ppu0
        self.ppu1 = ppu1
        self.pctPpuChange = pctPpuChange
    }
}

public struct StaplePoint: Identifiable, Sendable {
    public var id: String { product + year }
    public let product: String
    public let year: String
    public let price: Double

    public init(product: String, year: String, price: Double) {
        self.product = product
        self.year = year
        self.price = price
    }
}

public struct DatasetMeta: Sendable {
    public var source: String = ""
    public var generatedAt: String = ""
    public var years: [String] = []
    public var nPriceProducts: Int = 0
    public var nShrinkProducts: Int = 0
    public var schemaVersion: Int = 0
    public var note: String = ""

    public init() {}
}

public struct ImportResult: Sendable {
    public var years: [String] = []
    public var priceTrend: [PriceTrendRow] = []
    public var priceYearly: [StaplePoint] = []
    public var shrinkflation: [ShrinkflationRow] = []
    public var xmlFileCount: Int = 0
    public var txtFileCount: Int = 0
    public var productsPerYear: [String: Int] = [:]

    public init() {}
}
