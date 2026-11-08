import Foundation

/// Scores how much an extracted ingredient list looks like a real list, and tells near-duplicate copies apart.
///
/// Used to pick the best copy when two photos (or two header occurrences in one photo) give the same list,
/// OCR'd differently each time. Pure text work: it never changes the text.
enum IngredientListQuality {

    /// 0...1: the share of comma-separated items that look like ingredient names. Items lose out for digits
    /// (outside "2% or less of", "Red 40", "vitamin B12", "1,000 IU"), nutrition words ("Per Container",
    /// "% DV", "Calories"), sentence-like length, marketing words, or mostly 1-2 letter garbage tokens.
    static func score(_ list: String) -> Double {
        let items = items(of: list)
        guard !items.isEmpty else { return 0 }
        // A bare amount ("1,000 IU" from "vitamin A (1,000 IU)") says nothing either way.
        let counted = items.filter { !isBareAmount($0) }
        guard !counted.isEmpty else { return 0 }
        let good = counted.filter(looksLikeIngredient).count
        return Double(good) / Double(counted.count)
    }

    /// Score weighted by how complete the list is compared to the longest candidate, so a short clean fragment
    /// doesn't beat a full list that has one OCR slip.
    static func rank(_ list: String, longestItemCount: Int) -> Double {
        let count = items(of: list).count
        guard longestItemCount > 0 else { return score(list) }
        return score(list) * (0.5 + 0.5 * Double(count) / Double(longestItemCount))
    }

    /// Items split at commas, semicolons and brackets, with the "Ingredients:" header removed.
    static func items(of list: String) -> [String] {
        var body = list
        if let header = body.range(of: #"^\s*ingredients?\s*:"#, options: [.regularExpression, .caseInsensitive]) {
            body = String(body[header.upperBound...])
        }
        // Commas inside numbers ("1,000") don't split.
        let marked = itemBreak.stringByReplacingMatches(in: body, range: NSRange(body.startIndex..., in: body),
                                                        withTemplate: "\u{1}")
        return marked.components(separatedBy: "\u{1}")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " .*:-'\"")) }
            .filter { !$0.isEmpty }
    }

    private static let allowedDigits = try! NSRegularExpression(
        pattern: #"(\d+(\.\d+)?\s*%\s*(or\s+less|of)|(less\s+than|contains)\s+\d+(\.\d+)?\s*%|\b(red|yellow|blue|green)\s+(no\.?\s*)?\d+\b|\b(vitamin\s+)?[abdek]\d{1,2}\b|\d[\d,.]*\s*(iu|mcg|mg|ppm|µg)\b)"#,
        options: [.caseInsensitive]
    )
    private static let nutritionWords = try! NSRegularExpression(
        pattern: #"(\bper\s+(serving|container)\b|%\s*dv\b|\bdaily\s+values?\b|\bcalories\b|\bamount\s*/\s*serving\b|\btotal\s+(fat|carb|sugars))"#,
        options: [.caseInsensitive]
    )
    private static let marketingWords = try! NSRegularExpression(
        pattern: #"\b(you|your|our|we|enjoy|delicious|taste|morning|source\s+of|healthy|nourishing|recipe)\b"#,
        options: [.caseInsensitive]
    )
    /// Short words that are fine in ingredient names.
    private static let shortWords: Set<String> = ["of", "or", "in", "to", "no", "as", "an", "&"]

    private static let itemBreak = try! NSRegularExpression(pattern: #"(,(?!\d{3}\b)|[;()\[\]\n])"#)
    private static let bareAmount = try! NSRegularExpression(
        pattern: #"^[\d.,\s]+(iu|mcg|mg|g|ppm|µg|%)?$"#, options: [.caseInsensitive]
    )

    private static func isBareAmount(_ item: String) -> Bool {
        bareAmount.firstMatch(in: item, range: NSRange(item.startIndex..., in: item)) != nil
    }

    private static func looksLikeIngredient(_ item: String) -> Bool {
        let range = NSRange(item.startIndex..., in: item)
        guard item.contains(where: \.isLetter) else { return false }
        if nutritionWords.firstMatch(in: item, range: range) != nil { return false }
        if marketingWords.firstMatch(in: item, range: range) != nil { return false }
        if item.contains(where: \.isNumber) {
            let withoutAllowed = allowedDigits.stringByReplacingMatches(in: item, range: range, withTemplate: "")
            if withoutAllowed.contains(where: \.isNumber) { return false }
        }
        let words = item.split(whereSeparator: { $0 == " " }).map(String.init)
        if words.count > 7 { return false }
        // Words with digits ("B12", "D3") aren't garbage; only letter-only words are checked.
        let letterWords = words.filter { !$0.contains(where: \.isNumber) }
            .map { $0.filter(\.isLetter) }.filter { !$0.isEmpty }
        let garbage = letterWords.filter { $0.count <= 2 && !shortWords.contains($0.lowercased()) }.count
        if garbage > 0 && garbage * 2 >= letterWords.count { return false }
        return letterWords.contains { $0.count >= 3 } || words.contains { $0.count >= 3 && $0.contains(where: \.isLetter) }
    }

    // MARK: - Similarity

    private static let ignoredTokens: Set<String> = [
        "ingredients", "ingredient", "contains", "contain", "may", "and", "with", "less", "than", "the", "following",
    ]

    /// Lowercased words of 3+ letters, minus filler words.
    static func tokens(_ text: String) -> Set<String> {
        let words = text.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
        return Set(words.filter { $0.count >= 3 && !ignoredTokens.contains($0) })
    }

    /// Share of the smaller text's words that appear in the other (0...1). A word one letter off counts as the
    /// same ("MILX" / "MILK"), so two OCR passes over the same panel score high even with misread words; a list
    /// and a continuation of it score low.
    static func similarity(_ a: String, _ b: String) -> Double {
        let ta = tokens(a), tb = tokens(b)
        let (smaller, larger) = ta.count <= tb.count ? (ta, tb) : (tb, ta)
        guard !smaller.isEmpty else { return 0 }
        let shared = smaller.filter { word in
            larger.contains(word) || (word.count >= 4 && larger.contains { $0.count >= 4 && isOneEditApart(word, $0) })
        }.count
        return Double(shared) / Double(smaller.count)
    }

    /// One letter changed, added or removed.
    static func isOneEditApart(_ a: String, _ b: String) -> Bool {
        let x = Array(a), y = Array(b)
        guard abs(x.count - y.count) <= 1 else { return false }
        var i = 0, j = 0, edits = 0
        while i < x.count && j < y.count {
            if x[i] == y[j] { i += 1; j += 1; continue }
            edits += 1
            if edits > 1 { return false }
            if x.count > y.count { i += 1 } else if y.count > x.count { j += 1 } else { i += 1; j += 1 }
        }
        return edits + (x.count - i) + (y.count - j) <= 1
    }

    /// Lists at or above this similarity are copies of the same list.
    static let duplicateThreshold = 0.55

    static func isSameList(_ a: String, _ b: String) -> Bool {
        similarity(a, b) >= duplicateThreshold
    }

    // MARK: - Allergen statements

    enum StatementKind: Equatable, Sendable { case contains, mayContain, facility, other }

    static func kind(ofStatement statement: String) -> StatementKind {
        let lower = statement.lowercased()
        if lower.hasPrefix("contains") { return .contains }
        if lower.hasPrefix("may contain") || lower.contains("product may") { return .mayContain }
        if lower.contains("facility") || lower.contains("equipment") || lower.contains("plant") { return .facility }
        return .other
    }

    /// Same kind of statement and mostly the same words: two reads of one statement.
    static func isSameStatement(_ a: String, _ b: String) -> Bool {
        kind(ofStatement: a) == kind(ofStatement: b) && similarity(a, b) >= 0.5
    }
}
