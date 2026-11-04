import Foundation

/// "What changed" between a saved result and a rescan of the same product.
///
/// Deterministic: names are compared after lowercasing, folding accents, and dropping punctuation, so
/// "Sesame Flour." and "sesame flour" are the same ingredient. Nothing is guessed. The caller decides which saved
/// item is being rescanned.
///
/// Order: allergen changes, then flag changes, then the verdict, then added and removed ingredients,
/// then a note if only the order changed.
struct ScanDiff: Equatable, Sendable {
    enum Change: Equatable, Hashable, Sendable {
        case allergenAdded(String)
        case allergenRemoved(String)
        case flagChanged(ingredient: String, from: IngredientFlag, to: IngredientFlag)
        case verdictChanged(from: Verdict, to: Verdict)
        case ingredientAdded(String)
        case ingredientRemoved(String)
        /// Same ingredients, different order (the amounts may have shifted).
        case reordered

        /// Short, plain text, e.g. "New: sesame flour".
        var text: String {
            switch self {
            case .allergenAdded(let name): "New allergen: \(name)"
            case .allergenRemoved(let name): "Allergen gone: \(name)"
            case let .flagChanged(name, from, to): "\(name): now \(to.title) (was \(from.title))"
            case let .verdictChanged(from, to): "Verdict: now \(to.title) (was \(from.title))"
            case .ingredientAdded(let name): "New: \(name)"
            case .ingredientRemoved(let name): "Gone: \(name)"
            case .reordered: "Same ingredients, new order"
            }
        }

        var symbolName: String {
            switch self {
            case .allergenAdded: "exclamationmark.triangle.fill"
            case .allergenRemoved: "checkmark.shield"
            case .flagChanged: "flag"
            case .verdictChanged: "gauge.with.dots.needle.50percent"
            case .ingredientAdded: "plus.circle"
            case .ingredientRemoved: "minus.circle"
            case .reordered: "arrow.up.arrow.down"
            }
        }

        /// Allergen and flag changes. Shown first.
        var isImportant: Bool {
            switch self {
            case .allergenAdded, .allergenRemoved, .flagChanged: true
            default: false
            }
        }
    }

    let changes: [Change]

    var isEmpty: Bool { changes.isEmpty }

    init(old: LabelAnalysis, new: LabelAnalysis) {
        var changes: [Change] = []

        // Allergens.
        let oldAllergens = Set(old.allergens.map(Self.key))
        let newAllergens = Set(new.allergens.map(Self.key))
        changes += Self.unique(new.allergens).filter { !oldAllergens.contains(Self.key($0)) }.map(Change.allergenAdded)
        changes += Self.unique(old.allergens).filter { !newAllergens.contains(Self.key($0)) }.map(Change.allergenRemoved)

        // Flags on ingredients found in both (first occurrence of each name).
        let oldOrdered = old.ingredients.sorted { $0.position < $1.position }
        let newOrdered = new.ingredients.sorted { $0.position < $1.position }
        var oldFlags: [String: IngredientFlag] = [:]
        for ingredient in oldOrdered where oldFlags[Self.key(ingredient.name)] == nil {
            oldFlags[Self.key(ingredient.name)] = ingredient.flag
        }
        var seenFlags = Set<String>()
        for ingredient in newOrdered {
            let key = Self.key(ingredient.name)
            guard seenFlags.insert(key).inserted, let before = oldFlags[key], before != ingredient.flag else { continue }
            changes.append(.flagChanged(ingredient: ingredient.name, from: before, to: ingredient.flag))
        }

        if old.verdict != new.verdict {
            changes.append(.verdictChanged(from: old.verdict, to: new.verdict))
        }

        // Added and removed ingredients. Counts handle a name listed twice.
        let added = Self.extra(in: newOrdered.map(\.name), comparedTo: oldOrdered.map(\.name))
        let removed = Self.extra(in: oldOrdered.map(\.name), comparedTo: newOrdered.map(\.name))
        changes += added.map(Change.ingredientAdded)
        changes += removed.map(Change.ingredientRemoved)

        if added.isEmpty, removed.isEmpty,
           oldOrdered.map({ Self.key($0.name) }) != newOrdered.map({ Self.key($0.name) }) {
            changes.append(.reordered)
        }

        self.changes = changes
    }

    /// Lowercased, accent-free words joined by single spaces.
    static func key(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// Names in `names` beyond how many times each appears in `other`, in order.
    private static func extra(in names: [String], comparedTo other: [String]) -> [String] {
        var remaining: [String: Int] = [:]
        for name in other { remaining[key(name), default: 0] += 1 }
        return names.filter { name in
            let k = key(name)
            guard !k.isEmpty else { return false }
            if let count = remaining[k], count > 0 {
                remaining[k] = count - 1
                return false
            }
            return true
        }
    }

    /// Drops repeats (by key), keeping the first spelling.
    private static func unique(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names.filter { !key($0).isEmpty && seen.insert(key($0)).inserted }
    }
}
