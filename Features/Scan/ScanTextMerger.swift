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
    /// the ingredient list and allergen statements only. With several pages:
    /// - when two photos show the same ingredient list (read a bit differently each time), only the best copy is
    ///   kept, plus any allergen statement only the other copy has;
    /// - a photo without an "Ingredients" header only adds its text when it carries on a list the previous photo
    ///   left unfinished (a label that wraps around the package) and reads like a list. Otherwise (package front,
    ///   marketing, company details) it adds only its allergen statements, if any;
    /// - Nutrition Facts numbers from any photo are added at the end as one "Nutrition Facts" block.
    /// When no photo has a header, the pages' texts are joined as they are.
    static func merge(pageLines: [[String]]) -> MergedScanText {
        let cleaned = dedupe(pageLines).map { OCRTextCleaner.clean(lines: $0) }
        let fullText = joinPages(cleaned.map(\.fullText))
        // Raw (not line-deduped) reads, so two copies of a list are compared whole.
        let raw = pageLines.map { OCRTextCleaner.clean(lines: $0) }
        // Nutrition Facts numbers (calories, sodium, ...) go at the end as their own block, even from one photo,
        // so the calorie card works for a single photo of a panel with both.
        let nutrition = NutritionPanelReader.block(NutritionPanelReader.union(raw.map(\.nutritionRows)))
        guard pageLines.count > 1 else {
            return MergedScanText(text: joinPages([cleaned.first?.ingredientText ?? "", nutrition]), fullText: fullText)
        }

        let headerPages = raw.indices.filter { raw[$0].hasHeader && !raw[$0].list.isEmpty }
        guard !headerPages.isEmpty else {
            let texts = continuingLists(cleaned.map(\.ingredientText))
            return MergedScanText(text: joinPages(texts + [nutrition]), fullText: fullText)
        }

        // Copies of the same list: keep the best one.
        let longest = headerPages.map { IngredientListQuality.items(of: raw[$0].list).count }.max() ?? 0
        let rank = { (i: Int) in IngredientListQuality.rank(raw[i].list, longestItemCount: longest) }
        var dropped = Set<Int>()
        var winners = Set<Int>()
        for i in headerPages {
            for j in headerPages where j > i && !dropped.contains(i) && !dropped.contains(j) {
                guard IngredientListQuality.isSameList(raw[i].list, raw[j].list) else { continue }
                let (keep, drop) = rank(i) >= rank(j) ? (i, j) : (j, i)
                dropped.insert(drop)
                winners.insert(keep)
            }
        }

        // Lists in photo order. Statements on photos that add no list (and on dropped copies) come after, and
        // only when no kept statement says the same.
        var parts: [(list: String, statements: [String])] = []
        var listOpen = false
        var looseStatements: [String] = []
        for index in pageLines.indices {
            if dropped.contains(index) {
                looseStatements += raw[index].statements
                continue
            }
            // A kept copy is used whole; other pages lose lines an earlier photo already showed.
            let page = winners.contains(index) ? raw[index] : cleaned[index]
            if raw[index].hasHeader {
                parts.append((page.list, page.statements))
                listOpen = !page.list.isEmpty && !page.listEnds
            } else if listOpen, !page.list.isEmpty, IngredientListQuality.score(page.list) >= continuationScore {
                if let last = parts.indices.last { parts[last].list = withContinuingComma(parts[last].list) }
                parts.append((page.list, page.statements))
                listOpen = !page.listEnds
            } else {
                looseStatements += page.statements
                listOpen = false
            }
        }
        var kept: [String] = []
        for i in parts.indices {
            parts[i].statements = OCRTextCleaner.mergeStatements(kept, parts[i].statements).dropFirst(kept.count).map { $0 }
            kept += parts[i].statements
        }
        let extra = Array(OCRTextCleaner.mergeStatements(kept, looseStatements).dropFirst(kept.count))
        if !extra.isEmpty, let last = parts.indices.last { parts[last].statements += extra }

        let texts = parts.map { ([$0.list] + $0.statements).filter { !$0.isEmpty }.joined(separator: "\n") }
        return MergedScanText(text: joinPages(texts + [nutrition]), fullText: fullText)
    }

    /// A photo without a header carries on the previous list only if at least this share of its items look like
    /// ingredient names (`IngredientListQuality.score`).
    static let continuationScore = 0.6

    /// "oats, salt" → "oats, salt," so the last item and the next photo's first item stay separate.
    private static func withContinuingComma(_ text: String) -> String {
        guard let last = text.last, last.isLetter || last.isNumber || last == ")" else { return text }
        return text + ","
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
