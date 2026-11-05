import Foundation

/// The result of cleaning raw OCR lines.
struct CleanedLabel: Equatable, Sendable {
    /// The ingredient list plus allergen statements, ready to explain, e.g.
    /// "Ingredients: oats, sugar, salt.\nContains: milk." Empty if nothing usable was read.
    var ingredientText: String
    /// Every readable line, normalized but not cut (keeps Nutrition Facts for later use).
    var fullText: String
    /// The lines under a "Nutrition Facts" header, without the header itself, e.g.
    /// "8 servings per container\nServing size\n2/3 cup (55g)\n...". Empty if there's no Nutrition Facts panel.
    var nutritionText: String = ""

    var isEmpty: Bool { ingredientText.isEmpty }
    /// True when the photo shows a Nutrition Facts panel but no ingredient list.
    var isNutritionOnly: Bool { ingredientText.isEmpty && !nutritionText.isEmpty }
}

/// Turns messy OCR lines from a food label into clean ingredient text.
///
/// It only fixes layout and characters. It never guesses words: no spell fixing, no letter swaps.
/// Steps: normalize characters, drop noise lines, rejoin words split across lines, keep the part from
/// "Ingredients" up to the first non-ingredient section (Nutrition Facts, "Distributed by", storage, ...),
/// put allergen statements ("Contains:", "May contain") on their own lines, and tidy punctuation.
enum OCRTextCleaner {

    static func clean(_ rawText: String) -> CleanedLabel {
        clean(lines: rawText.components(separatedBy: .newlines))
    }

    static func clean(lines rawLines: [String]) -> CleanedLabel {
        let normalized = rawLines.map(normalizeCharacters).map(collapseSpaces)
        let lines = normalized.filter(isReadable)
        let fullText = lines.joined(separator: "\n")

        let ingredientsStart = ingredientsHeaderIndex(in: lines)
        // Nutrition keeps number-only lines like "230" (calories) that the ingredient cleanup drops as noise.
        let nutritionText = nutritionBlock(in: normalized.filter { !$0.isEmpty })

        // Without an "Ingredients" header, other text next to a Nutrition Facts panel (brand names, captions)
        // isn't guessed to be the ingredient list.
        if ingredientsStart == nil && !nutritionText.isEmpty {
            return CleanedLabel(ingredientText: "", fullText: fullText, nutritionText: nutritionText)
        }

        // 1. Start at the "Ingredients" header if there is one.
        var body = lines
        if let start = ingredientsStart {
            body = Array(lines[start...])
            let first = body[0]
            if let header = headerRange(in: first) {
                body[0] = "Ingredients: " + String(first[header.upperBound...]).trimmed
            }
        }

        // 2. Stop at the first section that isn't ingredients or allergens.
        var kept: [String] = []
        for line in body {
            if let stop = firstMatch(of: stopPattern, in: line) {
                // "Ingredients: oats, salt. Best before 05/27" keeps the part before the stop.
                let before = String(line[..<stop.lowerBound]).trimmed
                if !before.isEmpty { kept.append(before) }
                break
            }
            kept.append(line)
        }

        // 3. Rejoin into one ingredient paragraph plus one line per allergen statement.
        var blocks: [String] = []
        var current = ""
        func flush() {
            let tidied = tidyPunctuation(current)
            if !tidied.isEmpty && tidied != "Ingredients:" { blocks.append(tidied) }
            current = ""
        }
        for line in kept {
            for (piece, startsStatement) in splitStatements(line) {
                if startsStatement { flush() }
                current = join(current, piece)
            }
        }
        flush()

        return CleanedLabel(ingredientText: blocks.joined(separator: "\n"), fullText: fullText, nutritionText: nutritionText)
    }

    // MARK: - Nutrition Facts

    /// "Nutrition Facts" / "Nutrition Information" header.
    private static let nutritionHeader = try! NSRegularExpression(
        pattern: #"\bnutrition(al)?\s+(facts|information|info)\b\s*:?"#, options: [.caseInsensitive]
    )

    /// The lines after the Nutrition Facts header, up to the ingredient list (when it comes after the panel)
    /// or the next section that isn't nutrition (manufacturer, storage, ...). Lines are kept as read.
    private static func nutritionBlock(in lines: [String]) -> String {
        let ingredientsStart = ingredientsHeaderIndex(in: lines)
        guard let start = lines.firstIndex(where: { firstMatch(of: nutritionHeader, in: $0) != nil }),
              let header = firstMatch(of: nutritionHeader, in: lines[start]) else { return "" }
        var kept: [String] = []
        let rest = String(lines[start][header.upperBound...]).trimmed
        if !rest.isEmpty { kept.append(rest) }
        for index in lines.indices where index > start {
            if index == ingredientsStart { break }
            let line = lines[index]
            if let stop = firstMatch(of: stopPattern, in: line), firstMatch(of: nutritionHeader, in: line) == nil {
                let before = String(line[..<stop.lowerBound]).trimmed
                if !before.isEmpty { kept.append(before) }
                break
            }
            kept.append(line)
        }
        return kept.joined(separator: "\n")
    }

    // MARK: - Characters

    private static let characterMap: [Character: String] = [
        "\u{00A0}": " ", "\u{2007}": " ", "\u{202F}": " ", "\t": " ",
        "\u{2018}": "'", "\u{2019}": "'", "\u{201C}": "\"", "\u{201D}": "\"",
        "\u{2010}": "-", "\u{2011}": "-", "\u{2012}": "-", "\u{2013}": "-", "\u{2014}": "-", "\u{2212}": "-",
        "\u{2022}": ",", "\u{00B7}": ",", "\u{25CF}": ",", "\u{2219}": ",", "\u{25AA}": ",",
        "\u{FF08}": "(", "\u{FF09}": ")", "\u{FF0C}": ",", "\u{FF1A}": ":", "\u{FF1B}": ";",
        "\u{FB01}": "fi", "\u{FB02}": "fl", "\u{FB00}": "ff",
        "\u{200B}": "", "\u{FEFF}": "",
    ]

    static func normalizeCharacters(_ line: String) -> String {
        var out = ""
        out.reserveCapacity(line.count)
        for ch in line {
            if let mapped = characterMap[ch] { out += mapped } else { out.append(ch) }
        }
        return out
    }

    private static func collapseSpaces(_ line: String) -> String {
        line.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    }

    /// Lines with fewer than two letters are OCR noise (barcodes, "|||", stray digits).
    private static func isReadable(_ line: String) -> Bool {
        line.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count >= 2
    }

    // MARK: - Sections

    /// "INGREDIENTS:" or "Ingredient list:" anywhere in a line. Preferred, so a marketing line like
    /// "Made with real ingredients." before the list isn't taken as the header.
    private static let strongHeader = try! NSRegularExpression(
        pattern: #"\bingredients?(\s+list)?\s*:"#, options: [.caseInsensitive]
    )
    /// "Ingredients", "Ingredients -" or "Ingredients." at the start of a line.
    private static let weakHeader = try! NSRegularExpression(
        pattern: #"^ingredients?(\s+list)?\s*(-|\.)?(\s|$)"#, options: [.caseInsensitive]
    )

    private static func ingredientsHeaderIndex(in lines: [String]) -> Int? {
        lines.firstIndex(where: { firstMatch(of: strongHeader, in: $0) != nil })
            ?? lines.firstIndex(where: { firstMatch(of: weakHeader, in: $0) != nil })
    }

    private static func headerRange(in line: String) -> Range<String.Index>? {
        firstMatch(of: strongHeader, in: line) ?? firstMatch(of: weakHeader, in: line)
    }

    /// Sections that come after the ingredients on a label.
    private static let stopPattern = try! NSRegularExpression(
        pattern: #"\b(nutrition(al)?\s+(facts|information|info)|supplement\s+facts|distributed\s+by|manufactured\s+(by|for)|produced\s+by|packed\s+(by|for)|imported\s+by|best\s+(before|by)|use\s+by|sell\s+by|store\s+in|storage\s*:|keep\s+refrigerated|refrigerate\s+after|once\s+opened|net\s+(wt|weight)|directions\s*:|questions\s*\?)"#,
        options: [.caseInsensitive]
    )

    /// Allergen statements. "Contains" only counts with a colon, or at the start of a line when it isn't
    /// "contains 2% or less of", which is still part of the ingredient list.
    private static let statementPattern = try! NSRegularExpression(
        pattern: #"(\bcontains\s*:|^contains\b(?!\s*(\d|less|one\s+or\s+more))|\bmay\s+contain\b|\b(made|processed|produced|manufactured|packed)\s+(in|on)\s+(a\s+)?(facility|equipment|a\s+plant)\b|\ballergens?\s*:|\ballergy\s+advice\b)"#,
        options: [.caseInsensitive]
    )

    /// Splits a line at allergen statements. Each piece says whether it starts a new statement.
    private static func splitStatements(_ line: String) -> [(String, Bool)] {
        let ns = line as NSString
        let matches = statementPattern.matches(in: line, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return [(line, false)] }
        var pieces: [(String, Bool)] = []
        let head = ns.substring(to: matches[0].range.location).trimmed
        if !head.isEmpty { pieces.append((head, false)) }
        for (i, match) in matches.enumerated() {
            let end = i + 1 < matches.count ? matches[i + 1].range.location : ns.length
            let piece = ns.substring(with: NSRange(location: match.range.location, length: end - match.range.location))
            pieces.append((piece.trimmed, true))
        }
        return pieces
    }

    private static func firstMatch(of regex: NSRegularExpression, in line: String) -> Range<String.Index>? {
        guard let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { return nil }
        return Range(match.range, in: line)
    }

    // MARK: - Joining

    /// Joins two OCR lines. A word split as "hydro-" / "genated" is rejoined without a space. The hyphen
    /// stays, because "high-" / "fructose" is a real hyphen and we can't tell the two apart.
    private static func join(_ a: String, _ b: String) -> String {
        guard !a.isEmpty else { return b }
        guard !b.isEmpty else { return a }
        if a.hasSuffix("-"), let next = b.first, next.isLetter,
           let prev = a.dropLast().last, prev.isLetter {
            return a + b
        }
        return a + " " + b
    }

    private static let punctuationFixes: [(NSRegularExpression, String)] = [
        (#"\s+([,.;:)\]])"#, "$1"),          // "sugar ,salt" → "sugar,salt"
        (#"([(\[])\s+"#, "$1"),              // "( cocoa" → "(cocoa"
        (#"([,;])(\s*[,;])+"#, "$1"),        // ",," / ", ," → ","
        (#"([,;:])(?=[^\s\d])"#, "$1 "),     // "sugar,salt" → "sugar, salt" (keeps "1,000")
        (#"\.{2,}"#, "."),                   // "salt.." → "salt."
        (#"\s{2,}"#, " "),
    ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }

    static func tidyPunctuation(_ text: String) -> String {
        var s = text
        for (regex, template) in punctuationFixes {
            s = regex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: template)
        }
        s = s.trimmed
        // No dangling separators at the ends.
        while let first = s.first, ",;".contains(first) { s = String(s.dropFirst()).trimmed }
        while let last = s.last, ",;-".contains(last) { s = String(s.dropLast()).trimmed }
        return s
    }
}
