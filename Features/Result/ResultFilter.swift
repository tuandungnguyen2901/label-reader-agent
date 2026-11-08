import Foundation

/// How the ingredient cards are ordered on the result screen.
/// "By importance" (the default) groups Watch, then Note, then everything else; "Label order" is the plain list.
enum ResultOrder: String, CaseIterable, Identifiable, Sendable {
    case importance
    case label

    var id: String { rawValue }

    var title: String {
        switch self {
        case .importance: "By importance"
        case .label: "Label order"
        }
    }
}

/// One importance group: Watch, Note, or Everything else.
enum ImportanceGroup: String, CaseIterable, Identifiable, Sendable {
    case watch
    case note
    case rest

    var id: String { rawValue }

    var title: String {
        switch self {
        case .watch: "Watch"
        case .note: "Note"
        case .rest: "Everything else"
        }
    }

    var symbolName: String {
        switch self {
        case .watch: IngredientFlag.watch.symbolName
        case .note: IngredientFlag.note.symbolName
        case .rest: "list.bullet"
        }
    }

    init(_ flag: IngredientFlag) {
        switch flag {
        case .watch: self = .watch
        case .note: self = .note
        case .ok: self = .rest
        }
    }
}

/// Pure ordering and grouping for the result screen, so it can be unit tested.
enum ResultGrouping {
    /// All ingredients in label order.
    static func labelOrder(_ ingredients: [Ingredient]) -> [Ingredient] {
        ingredients.sorted { $0.position < $1.position }
    }

    /// Non-empty groups in importance order (Watch, Note, Everything else), each in label order.
    static func groups(_ ingredients: [Ingredient]) -> [(group: ImportanceGroup, items: [Ingredient])] {
        let sorted = labelOrder(ingredients)
        return ImportanceGroup.allCases.compactMap { group in
            let items = sorted.filter { ImportanceGroup($0.flag) == group }
            return items.isEmpty ? nil : (group, items)
        }
    }

    /// "Everything else" starts folded only when something sits above it; on its own it's the whole list.
    static func restStartsCollapsed(_ ingredients: [Ingredient]) -> Bool {
        ingredients.contains { $0.flag != .ok }
    }

    /// The first few items to watch for the verdict block: ones the person avoids first, then the rest in label order.
    static func topWatch(_ ingredients: [Ingredient], avoiding: [String], limit: Int = 3) -> [Ingredient] {
        let watch = labelOrder(ingredients).filter {
            $0.flag == .watch || AvoidCheck.isAvoided($0, avoiding: avoiding)
        }
        let avoided = watch.filter { AvoidCheck.isAvoided($0, avoiding: avoiding) }
        let others = watch.filter { !AvoidCheck.isAvoided($0, avoiding: avoiding) }
        return Array((avoided + others).prefix(limit))
    }
}

/// Which ingredients match the person's "I'm avoiding..." list.
///
/// The proxy marks an avoid match as flag "watch" with a personal note ("Whey is from milk, so it's not vegan."),
/// and the sample explainer uses "You said you're avoiding this." There's no dedicated field, so this checks:
/// the ingredient's own name against the list (`AvoidMatcher`, word based, never guesses), or a "watch" note that
/// names something on the list or speaks to the person ("you're avoiding").
enum AvoidCheck {
    static func isAvoided(_ ingredient: Ingredient, avoiding: [String]) -> Bool {
        let list = avoiding.map(\.trimmed).filter { !$0.isEmpty }
        guard !list.isEmpty else { return false }
        if AvoidMatcher.matches(ingredient.name, avoiding: list) { return true }
        if !ingredient.simpleName.isEmpty, AvoidMatcher.matches(ingredient.simpleName, avoiding: list) { return true }
        guard ingredient.flag == .watch, let note = ingredient.flagNote?.lowercased() else { return false }
        if personalPhrases.contains(where: note.contains) { return true }
        // Only list entries matter here: every word of the entry must be in the note ("vegan" in "...not vegan").
        return list.contains { entry in
            let words = AvoidMatcher.words(entry)
            let noteWords = Set(AvoidMatcher.words(note))
            return !words.isEmpty && words.allSatisfy(noteWords.contains)
        }
    }

    /// Avoided ingredients in label order.
    static func avoided(_ ingredients: [Ingredient], avoiding: [String]) -> [Ingredient] {
        ResultGrouping.labelOrder(ingredients).filter { isAvoided($0, avoiding: avoiding) }
    }

    /// "Contains 1 ingredient you're avoiding".
    static func bannerTitle(count: Int) -> String {
        count == 1 ? "Contains 1 ingredient you're avoiding" : "Contains \(count) ingredients you're avoiding"
    }

    private static let personalPhrases = ["you're avoiding", "you are avoiding", "you avoid", "you said you", "your avoid"]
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
