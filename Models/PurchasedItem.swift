import Foundation
import SwiftData

/// A product the user bought ("I bought this"). Stored on device only (SwiftData).
@Model
final class PurchasedItem {
    @Attribute(.unique) var id: UUID
    var name: String
    /// How many packages the user has bought.
    var packages: Int
    var addedAt: Date
    /// `NutritionFacts` as JSON. Starts from the label and the user can edit it. Nil = the label gave no numbers.
    var nutritionJSON: Data?
    /// Reference ids (additive_limits.json) of additives found in the ingredients.
    var additiveIDs: [String]
    /// The My Shelf item it came from, if any.
    var shelfItemID: UUID?
    @Relationship(deleteRule: .cascade, inverse: \ServingLog.item) var logs: [ServingLog] = []

    init(
        id: UUID = UUID(),
        name: String,
        packages: Int = 1,
        addedAt: Date = .now,
        nutrition: NutritionFacts? = nil,
        additiveIDs: [String] = [],
        shelfItemID: UUID? = nil
    ) {
        self.id = id
        self.name = name
        self.packages = max(1, packages)
        self.addedAt = addedAt
        self.nutritionJSON = Self.encode(nutrition)
        self.additiveIDs = additiveIDs
        self.shelfItemID = shelfItemID
    }

    /// The editable nutrition facts. Setting an empty value clears it (unknown).
    var nutrition: NutritionFacts? {
        get { nutritionJSON.flatMap { try? JSONDecoder().decode(NutritionFacts.self, from: $0) } }
        set { nutritionJSON = Self.encode(newValue) }
    }

    private static func encode(_ facts: NutritionFacts?) -> Data? {
        guard let facts, !facts.isEmpty else { return nil }
        return try? JSONEncoder().encode(facts)
    }

    /// Servings in all packages, when the label says how many servings a pack has.
    var totalServings: Double? {
        nutrition?.servingsPerPack.map { $0 * Double(packages) }
    }

    var servingsEaten: Double { logs.reduce(0) { $0 + $1.servings } }

    /// Servings left in what was bought, never below 0. Nil when servings per pack is unknown.
    var servingsLeft: Double? {
        totalServings.map { max(0, $0 - servingsEaten) }
    }
}

/// "I ate some": a number of servings eaten at a time.
@Model
final class ServingLog {
    @Attribute(.unique) var id: UUID
    var date: Date
    var servings: Double
    var item: PurchasedItem?

    init(id: UUID = UUID(), date: Date = .now, servings: Double = 1) {
        self.id = id
        self.date = date
        self.servings = servings
    }
}
