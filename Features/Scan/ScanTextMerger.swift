import Foundation

/// Text from one or more label photos, merged and ready to explain.
struct MergedScanText: Equatable, Sendable {
    /// Ingredient text to explain. Pages are joined in order with a blank line between them.
    var text: String
    /// Every readable line of every page (Nutrition Facts included), pages joined with a blank line.
    var fullText: String

    var isEmpty: Bool { text.isEmpty }
}

/// Joins the OCR text of several photos of one label (a label that wraps around a package, or ingredients and
/// Nutrition Facts on different sides). Pure text work, so it's easy to test.
enum ScanTextMerger {
    /// Drops lines from later pages that already appeared on an earlier page (two photos that overlap).
    /// Lines are compared by their letters and digits only, ignoring case and punctuation, so "SUGAR, SALT,"
    /// and "Sugar, salt" count as the same line. Very short lines (under 3 letters/digits) are always kept.
    /// Repeats inside a single page are kept: they're on the label twice.
    static func dedupe(_ pages: [[String]]) -> [[String]] {
        var seen = Set<String>()
        return pages.map { lines in
            let kept = lines.filter { line in
                let key = key(line)
                return key.count < 3 || !seen.contains(key)
            }
            for line in lines {
                let key = key(line)
                if key.count >= 3 { seen.insert(key) }
            }
            return kept
        }
    }

    /// Lowercased letters and digits only.
    static func key(_ line: String) -> String {
        String(line.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    /// Joins page texts in order with a blank line between them. Empty pages are skipped.
    static func joinPages(_ texts: [String]) -> String {
        texts.map(\.trimmed).filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// Raw OCR lines per page → one text to explain.
    ///
    /// Each page is cleaned on its own (`OCRTextCleaner`). With one page this is exactly the single-photo text:
    /// the ingredient list only. With several pages, a page that has no ingredient list (say, the Nutrition Facts
    /// side) adds its readable lines instead, so nothing the user photographed on purpose is dropped.
    static func merge(pageLines: [[String]]) -> MergedScanText {
        let cleaned = dedupe(pageLines).map { OCRTextCleaner.clean(lines: $0) }
        let multiple = pageLines.count > 1
        let texts = cleaned.map { page in
            multiple && page.ingredientText.isEmpty ? page.fullText : page.ingredientText
        }
        return MergedScanText(text: joinPages(continuingLists(texts)), fullText: joinPages(cleaned.map(\.fullText)))
    }

    /// A label that wraps around a package is cut mid-list ("oats, sugar, salt," | "honey, cinnamon."), and
    /// cleaning drops the trailing comma. Put it back when the next page carries on the list, so the last item
    /// of one photo and the first of the next stay separate ingredients.
    static func continuingLists(_ texts: [String]) -> [String] {
        let pages = texts.map(\.trimmed).filter { !$0.isEmpty }
        return pages.enumerated().map { index, text in
            guard index + 1 < pages.count, let last = text.last, last.isLetter || last.isNumber || last == ")" else {
                return text
            }
            let next = pages[index + 1].lowercased()
            let startsSection = ["ingredient", "contains", "may contain", "nutrition", "allergen", "supplement"]
                .contains(where: next.hasPrefix)
            return startsSection ? text : text + ","
        }
    }

    /// True when a page looks like the front of a package rather than part of the label text: short, no
    /// ingredient or nutrition words, and not a comma list. Used only to decide whether to try reading a product
    /// name from it; the name reader still has to find one before the page is left out of the text.
    static func looksLikeFront(_ lines: [String]) -> Bool {
        let text = lines.joined(separator: " ")
        let lower = text.lowercased()
        let labelWords = ["ingredient", "nutrition", "contains", "serving", "calories", "allergen", "may contain",
                          "daily value", "sodium", "protein"]
        if labelWords.contains(where: lower.contains) { return false }
        let words = text.split(whereSeparator: { $0.isWhitespace }).count
        let commas = text.filter { $0 == "," }.count
        return words > 0 && words <= 30 && commas < 3
    }
}

/// A quick check of whether OCR text is worth explaining as is, or should be shown for fixing first.
enum ScanTextQuality {
    enum Problem: Equatable, Sendable {
        /// Hardly any words were read.
        case tooLittleText
        /// No "Ingredients" header, so this may not be the ingredient list.
        case noIngredientsKeyword
        /// A lot of characters that don't belong on a label (OCR noise).
        case garbled
    }

    /// Fewer letters than this is "very little text". "Ingredients: water" has 16.
    static let minimumLetters = 15
    /// More than this share of non-space characters being odd symbols counts as garbled.
    static let maximumOddShare = 0.08

    /// Characters that are normal on a label besides letters, digits and spaces.
    private static let normalPunctuation = CharacterSet(charactersIn: ",.;:()[]%-'&/*!\"+")

    static func problems(_ text: String) -> [Problem] {
        var problems: [Problem] = []
        let scalars = text.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }
        let letters = scalars.filter { CharacterSet.letters.contains($0) }.count
        if letters < minimumLetters { problems.append(.tooLittleText) }
        if !text.lowercased().contains("ingredient") { problems.append(.noIngredientsKeyword) }
        if !scalars.isEmpty {
            let odd = scalars.filter {
                !CharacterSet.alphanumerics.contains($0) && !normalPunctuation.contains($0)
            }.count
            if Double(odd) / Double(scalars.count) > maximumOddShare { problems.append(.garbled) }
        }
        return problems
    }

    /// True when the text should be checked by the user before it's explained.
    static func isPoor(_ text: String) -> Bool { !problems(text).isEmpty }

    /// A short, plain notice for the problems found. Nil when the text looks fine.
    static func notice(for problems: [Problem]) -> String? {
        guard let first = problems.first else { return nil }
        switch first {
        case .tooLittleText:
            return "We could only read a little text. Check it below, or take a closer photo."
        case .noIngredientsKeyword:
            return "We didn't see the word \"Ingredients\". Check that this is the ingredient list."
        case .garbled:
            return "Some of the text came out garbled. Fix anything that looks wrong, then tap Explain it."
        }
    }
}
