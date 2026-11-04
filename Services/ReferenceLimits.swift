import Foundation

/// The bundled, versioned reference table (`additive_limits.json`): daily reference values for nutrients and
/// acceptable daily intakes (ADI) for some additives. Every entry names its source and a URL.
struct ReferenceLimits: Decodable, Equatable, Sendable {
    var version: Int
    var updated: String
    var dailyReferences: [DailyReference]
    var additives: [AdditiveLimit]

    struct DailyReference: Decodable, Equatable, Sendable {
        /// `Nutrient` raw value.
        var nutrient: String
        var amount: Double
        var unit: String
        /// Short text shown under the bar, e.g. "FDA Daily Value".
        var label: String
        var source: String
        var url: URL

        /// The amount in the nutrient's display unit. Nil if the unit is unreadable.
        func amount(in target: MassUnit) -> Double? {
            guard let from = MassUnit(symbol: unit) else { return nil }
            return MassUnit.convert(amount, from: from, to: target)
        }
    }

    struct AdditiveLimit: Decodable, Equatable, Sendable, Identifiable {
        var id: String
        var name: String
        /// Lowercased words that identify it in an ingredient name.
        var aliases: [String]
        var adiMgPerKgBodyWeight: Double
        /// Shown as text, e.g. "EFSA ADI 40 mg/kg body weight/day".
        var limitText: String
        var source: String
        var url: URL
        /// False when a printed amount can't be compared directly (e.g. nitrite ADI is per nitrite ion).
        var compareStatedAmounts: Bool

        func matches(_ ingredientName: String) -> Bool {
            let lower = ingredientName.lowercased()
            return aliases.contains { lower.contains($0.lowercased()) }
        }
    }

    static let resourceName = "additive_limits"

    /// Loaded once from the app bundle. Empty (no references, no additives) if the file is missing or unreadable,
    /// so the app shows plain numbers instead of made-up limits.
    static let bundled: ReferenceLimits = load(from: .main) ?? .empty

    static let empty = ReferenceLimits(version: 0, updated: "", dailyReferences: [], additives: [])

    static func load(from bundle: Bundle) -> ReferenceLimits? {
        guard let url = bundle.url(forResource: resourceName, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ReferenceLimits.self, from: data)
    }

    func reference(for nutrient: Nutrient) -> DailyReference? {
        dailyReferences.first { $0.nutrient == nutrient.rawValue }
    }

    func additive(id: String) -> AdditiveLimit? {
        additives.first { $0.id == id }
    }

    /// Reference ids of the additives found in these ingredient names, in table order, no duplicates.
    func additiveIDs(in ingredientNames: [String]) -> [String] {
        additives.filter { limit in ingredientNames.contains { limit.matches($0) } }.map(\.id)
    }

    /// Maps a printed additive name ("Aspartame") to its reference id, or nil if it's not in the table.
    func additiveID(forName name: String) -> String? {
        if additives.contains(where: { $0.id == name.lowercased() }) { return name.lowercased() }
        return additives.first { $0.matches(name) }?.id
    }
}
