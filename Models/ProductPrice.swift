import Foundation

/// Package-size units the user can pick when typing a price. Prices are never guessed.
enum PriceUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case g, kg, oz
    case ml, l, flOz
    case count

    enum Dimension: Sendable {
        case weight, volume, count
    }

    var id: String { rawValue }

    var dimension: Dimension {
        switch self {
        case .g, .kg, .oz: .weight
        case .ml, .l, .flOz: .volume
        case .count: .count
        }
    }

    /// Short label shown in the picker.
    var symbol: String {
        switch self {
        case .g: "g"
        case .kg: "kg"
        case .oz: "oz"
        case .ml: "ml"
        case .l: "L"
        case .flOz: "fl oz"
        case .count: "count"
        }
    }

    /// Multiplier to the base unit for its dimension (grams, millilitres, items).
    var toBase: Double {
        switch self {
        case .g, .ml, .count: 1
        case .kg, .l: 1000
        case .oz: 28.349523125          // avoirdupois ounce
        case .flOz: 29.5735295625       // US fluid ounce
        }
    }
}

extension PriceUnit.Dimension {
    /// How many base units one "unit price" covers (per 100 g, per 100 ml, per item).
    var unitPriceQuantity: Double {
        switch self {
        case .weight, .volume: 100
        case .count: 1
        }
    }

    /// "per 100 g", "per 100 ml", "per item".
    var unitPriceLabel: String {
        switch self {
        case .weight: "per 100 g"
        case .volume: "per 100 ml"
        case .count: "per item"
        }
    }
}

/// A price the user typed: price + package size + unit.
struct ProductPrice: Codable, Equatable, Hashable, Sendable {
    var price: Double
    var size: Double
    var unit: PriceUnit

    /// Nil when the numbers can't give a unit price (zero, negative, or not finite).
    var unitPrice: Double? {
        guard price.isFinite, size.isFinite, price > 0, size > 0 else { return nil }
        return price / (size * unit.toBase) * unit.dimension.unitPriceQuantity
    }

    var unitPriceLabel: String { unit.dimension.unitPriceLabel }
}
