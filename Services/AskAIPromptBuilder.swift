import Foundation

/// Builds the short, text-only prompt the user shares with an AI chat app.
///
/// Inputs are plain strings from the analysis (ingredient names). Photos never reach this type, and any
/// embedded image data (data URIs, long base64 runs) is stripped as a safety net.
struct AskAIPromptBuilder: Sendable {
    /// Hard cap on the prompt length, in characters. Keeps prefill URLs short and the preview readable.
    var maxLength: Int = 1_200
    /// Longest ingredient name we quote in the question.
    var maxIngredientNameLength: Int = 80

    static let productQuestion =
        "Explain these ingredients in plain words. Which are worth knowing about, and what do regulators say about safe daily amounts?"

    static func ingredientQuestion(_ name: String) -> String {
        "Explain \(name) in plain words. What do regulators say about safe daily amounts?"
    }

    /// Prompt about the whole product.
    func prompt(for analysis: LabelAnalysis) -> String {
        prompt(ingredients: analysis.ingredients.map(\.name), focus: nil)
    }

    /// Prompt about one ingredient, with the product's ingredients as context.
    func prompt(for ingredient: Ingredient, in analysis: LabelAnalysis) -> String {
        prompt(ingredients: analysis.ingredients.map(\.name), focus: ingredient.name)
    }

    func prompt(ingredients: [String], focus: String?) -> String {
        let names = ingredients.map(Self.sanitize).filter { !$0.isEmpty }
        let focusName = focus.map(Self.sanitize).map { Self.truncate($0, to: maxIngredientNameLength) }
        let question = (focusName?.isEmpty == false) ? Self.ingredientQuestion(focusName!) : Self.productQuestion

        guard !names.isEmpty else { return Self.truncate(question, to: maxLength) }

        // Keep the question whole; trim the ingredient list to fit.
        let prefix = "Product ingredients: "
        let joiner = "\n\n"
        let budget = maxLength - prefix.count - joiner.count - question.count - 1 // 1 for the period
        guard budget > 0 else { return Self.truncate(question, to: maxLength) }

        let list = Self.fitList(names, budget: budget)
        guard !list.isEmpty else { return Self.truncate(question, to: maxLength) }
        return prefix + list + "." + joiner + question
    }

    // MARK: - Helpers

    /// Joins names with ", " and drops trailing ones (adding "and N more") until it fits.
    static func fitList(_ names: [String], budget: Int) -> String {
        let full = names.joined(separator: ", ")
        if full.count <= budget { return full }
        for keep in stride(from: names.count - 1, through: 1, by: -1) {
            let candidate = names[..<keep].joined(separator: ", ") + ", and \(names.count - keep) more"
            if candidate.count <= budget { return candidate }
        }
        let first = names[0]
        let more = names.count > 1 ? ", and \(names.count - 1) more" : ""
        let room = budget - more.count
        return room > 1 ? truncate(first, to: room) + more : ""
    }

    static func truncate(_ text: String, to limit: Int) -> String {
        guard limit > 0 else { return "" }
        guard text.count > limit else { return text }
        guard limit > 1 else { return String(text.prefix(limit)) }
        return String(text.prefix(limit - 1)).trimmed + "…"
    }

    private static let dataURIPattern = try! NSRegularExpression(
        pattern: #"data:[a-z0-9.+/-]*;base64,[A-Za-z0-9+/=_-]*"#, options: [.caseInsensitive]
    )
    /// 40+ chars of unbroken base64 never appears in an ingredient name, but does in image data.
    private static let base64RunPattern = try! NSRegularExpression(pattern: #"[A-Za-z0-9+/=_-]{40,}"#)

    /// Removes image data and control characters, and collapses whitespace.
    static func sanitize(_ raw: String) -> String {
        var text = raw
        for regex in [dataURIPattern, base64RunPattern] {
            let range = NSRange(text.startIndex..., in: text)
            text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
        }
        // Only real control characters (Cc). Format characters like the emoji joiner (U+200D) stay.
        var cleaned = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            cleaned.append(scalar.properties.generalCategory == .control ? " " : scalar)
        }
        return String(cleaned)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}
