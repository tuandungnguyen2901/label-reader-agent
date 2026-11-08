import Foundation

/// One Nutrition Facts row as printed, e.g. ("Sodium", "390mg").
struct NutritionRow: Equatable, Hashable, Sendable {
    var label: String
    var value: String

    var line: String { "\(label) \(value)" }
}

/// Picks Nutrition Facts rows ("Calories 190", "Sodium 390mg", "Includes 0g Added Sugars") out of OCR text,
/// even when the panel's text is mixed in with the ingredient list beside it. Only numbers that are printed are
/// kept; nothing is estimated. The rows become one clearly labelled block that the explainer (and the sample
/// explainer's `MockNutrition`) read the numbers from.
enum NutritionPanelReader {
    private static let amount = #"(<\s*)?(\d+(?:\.\d+)?)\s*(mcg|mg|g)\b"#

    /// (label, pattern). Order is the order on a US label and the order of the block.
    private static let patterns: [(String, NSRegularExpression)] = [
        ("Serving size", #"\bserving\s+size\s*:?\s*([^\n]{1,40}?\(\s*\d+(?:\.\d+)?\s*(?:g|ml)\s*\))"#),
        ("Servings per container", #"\bservings?\s+per\s+(?:container|package|pack)\s*:?\s*((?:about\s+)?\d+(?:\.\d+)?)"#),
        ("Servings per container", #"\b((?:about\s+)?\d+(?:\.\d+)?)\s+servings?\s+per\s+(?:container|package|pack)\b"#),
        ("Calories", #"\bcalories\s*:?\s*(\d{1,4})\b(?![.,]\d)"#),
        // The big "35" is often read a little apart from "Calories" ("Calories % Daily Value* 35"), or OCR misreads
        // the word ("Calones", "Calor1es"). Skip only panel wording in between, never another nutrient's amount.
        ("Calories", #"\bcalo(?:r|n)\w{0,4}\s*:?(?:\s|[*:%]|amount|per|serving|daily|value)*?(\d{1,4})\b(?![.,]\d|\s*(?:%|g\b|mg\b|mcg\b))"#),
        // "35 calories per serving". Not the "2,000 calories a day" footnote.
        ("Calories", #"(?<![\d,.])(\d{1,4})\s*calories\b(?!\s+a\s+day)"#),
        ("Total Fat", #"\btotal\s+fat\s*:?\s*"# + amount),
        ("Saturated Fat", #"\bsat(?:urated|\.)?\s*fat\s*:?\s*"# + amount),
        ("Trans Fat", #"\btrans\s+fat\s*:?\s*"# + amount),
        ("Cholesterol", #"\bcholesterol\s*:?\s*"# + amount),
        ("Sodium", #"\bsodium\s*:?\s*"# + amount),
        ("Total Carbohydrate", #"\btotal\s+carb(?:ohydrates?|s)?\.?\s*:?\s*"# + amount),
        ("Dietary Fiber", #"\bdietary\s+fib(?:er|re)\s*:?\s*"# + amount),
        ("Total Sugars", #"\btotal\s+sugars?\s*:?\s*"# + amount),
        ("Added Sugars", #"\bincl(?:udes|\.)?\s+"# + amount + #"\s+added\s+sugars?\b"#),
        ("Added Sugars", #"\badded\s+sugars?\s*:?\s*"# + amount),
        ("Protein", #"\bprotein\s*:?\s*"# + amount),
        ("Vitamin D", #"\bvitamin\s+d\s*:?\s*"# + amount),
        ("Calcium", #"\bcalcium\s*:?\s*"# + amount),
        ("Iron", #"\biron\s*:?\s*"# + amount),
        ("Potassium", #"\bpotassium\s*:?\s*"# + amount),
        ("Caffeine", #"\bcaffeine\s*:?\s*"# + amount),
    ].map { ($0.0, try! NSRegularExpression(pattern: $0.1, options: [.caseInsensitive])) }

    private static let header = try! NSRegularExpression(pattern: #"\bnutrition\s+facts\b"#, options: [.caseInsensitive])

    /// Rows found in the text, one per label, in label order. Empty unless it really looks like a panel: at least
    /// two nutrient rows, or the "Nutrition Facts" header and at least one row.
    static func rows(in text: String) -> [NutritionRow] {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        let range = NSRange(flat.startIndex..., in: flat)
        var rows: [NutritionRow] = []
        for (label, regex) in patterns where !rows.contains(where: { $0.label == label }) {
            guard let match = regex.firstMatch(in: flat, range: range) else { continue }
            let groups = (1..<match.numberOfRanges).compactMap { index -> String? in
                Range(match.range(at: index), in: flat).map { String(flat[$0]) }
            }
            // Amounts are written compactly ("<1g", "390mg"); serving text stays as printed.
            let value = label.hasPrefix("Serving")
                ? groups.joined().trimmed
                : groups.joined().replacingOccurrences(of: " ", with: "").lowercased()
            rows.append(NutritionRow(label: label, value: value))
        }
        let nutrients = rows.filter { !$0.label.hasPrefix("Serving") }.count
        let hasHeader = header.firstMatch(in: flat, range: range) != nil
        guard nutrients >= 2 || (hasHeader && !rows.isEmpty) else { return [] }
        return rows
    }

    /// Rows from several photos: the first photo that prints a row wins it. Kept in label order.
    static func union(_ pages: [[NutritionRow]]) -> [NutritionRow] {
        var seen = Set<String>()
        var rows: [NutritionRow] = []
        for row in pages.flatMap({ $0 }) where seen.insert(row.label).inserted {
            rows.append(row)
        }
        let order = patterns.map(\.0)
        return rows.sorted { (order.firstIndex(of: $0.label) ?? 0) < (order.firstIndex(of: $1.label) ?? 0) }
    }

    /// "Nutrition Facts\nCalories 190\nSodium 390mg", or "" with no rows.
    static func block(_ rows: [NutritionRow]) -> String {
        guard !rows.isEmpty else { return "" }
        return (["Nutrition Facts"] + rows.map(\.line)).joined(separator: "\n")
    }
}
