import Foundation

/// The All / Worth knowing toggle on the result screen.
enum ResultFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case worthKnowing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .worthKnowing: "Worth knowing"
        }
    }

    /// Ingredients to show, always in label order.
    func apply(to ingredients: [Ingredient]) -> [Ingredient] {
        switch self {
        case .all: ingredients.sorted { $0.position < $1.position }
        case .worthKnowing: ingredients.filter { $0.flag.isWorthKnowing }.sorted { $0.position < $1.position }
        }
    }

    /// Segment label with a count, e.g. "Worth knowing (2)".
    func label(for ingredients: [Ingredient]) -> String {
        "\(title) (\(apply(to: ingredients).count))"
    }
}

/// Short, plain words for each verdict and flag. Icons pair with them so color is never the only signal.
extension Verdict {
    var title: String {
        switch self {
        case .good: "Good"
        case .okay: "Okay"
        case .caution: "Caution"
        }
    }

    var symbolName: String {
        switch self {
        case .good: "checkmark.circle.fill"
        case .okay: "minus.circle.fill"
        case .caution: "exclamationmark.triangle.fill"
        }
    }
}

extension IngredientFlag {
    var title: String {
        switch self {
        case .ok: "OK"
        case .note: "Note"
        case .watch: "Watch"
        }
    }

    var symbolName: String {
        switch self {
        case .ok: "checkmark.circle"
        case .note: "info.circle.fill"
        case .watch: "eye.fill"
        }
    }
}
