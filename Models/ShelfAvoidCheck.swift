import Foundation

/// What the avoid-list re-check needs from a saved item.
struct ShelfAllergenEntry: Equatable, Sendable, Identifiable {
    var id: UUID
    var name: String
    var allergens: [String]
}

/// A saved item whose stored allergens match the "I'm avoiding..." list.
struct ShelfAvoidMatch: Equatable, Sendable, Identifiable {
    var id: UUID
    var name: String
    /// Matching allergens, in the item's stored order.
    var allergens: [String]
}

/// Re-checks saved items against the avoid list. Local and deterministic: it only uses each item's stored
/// allergens and `AvoidMatcher`, and never calls the explainer.
enum ShelfAvoidCheck {
    /// UserDefaults key for the avoid list the user last acknowledged on the Shelf.
    static let baselineDefaultsKey = "shelf.avoidBaseline"

    /// Every item with at least one matching allergen, in the given order.
    static func matches(in items: [ShelfAllergenEntry], avoiding: [String]) -> [ShelfAvoidMatch] {
        items.compactMap { item in
            let hit = AvoidMatcher.matchedAllergens(item.allergens, avoiding: avoiding)
            return hit.isEmpty ? nil : ShelfAvoidMatch(id: item.id, name: item.name, allergens: hit)
        }
    }

    /// Items that match an allergen under `current` that they didn't match under `previous`.
    /// Only the newly matching allergens are listed.
    static func newMatches(in items: [ShelfAllergenEntry], previous: [String], current: [String]) -> [ShelfAvoidMatch] {
        items.compactMap { item in
            let before = Set(AvoidMatcher.matchedAllergens(item.allergens, avoiding: previous).map { $0.lowercased() })
            let now = AvoidMatcher.matchedAllergens(item.allergens, avoiding: current)
            let fresh = now.filter { !before.contains($0.lowercased()) }
            return fresh.isEmpty ? nil : ShelfAvoidMatch(id: item.id, name: item.name, allergens: fresh)
        }
    }

    /// Stores an avoid list as one string (entries never contain new lines).
    static func encodeBaseline(_ avoiding: [String]) -> String {
        avoiding.joined(separator: "\n")
    }

    static func decodeBaseline(_ raw: String) -> [String] {
        raw.components(separatedBy: "\n").map(\.trimmed).filter { !$0.isEmpty }
    }
}

extension SavedScan {
    /// The bits the avoid-list re-check needs.
    var allergenEntry: ShelfAllergenEntry {
        ShelfAllergenEntry(id: id, name: name, allergens: allergens)
    }
}
