import Foundation

/// The result of cleaning raw OCR lines.
struct CleanedLabel: Equatable, Sendable {
    /// The ingredient list plus allergen statements, ready to explain, e.g.
    /// "Ingredients: oats, sugar, salt.\nContains: milk." Empty if nothing usable was read.
    var ingredientText: String
    /// Every readable line, normalized but not cut (keeps Nutrition Facts for later use).
    var fullText: String
    /// The ingredient paragraph alone, e.g. "Ingredients: oats, sugar, salt." Empty if none.
    var list: String = ""
    /// Allergen statements, one per entry, e.g. ["Contains: milk."].
    var statements: [String] = []
    /// True when an "Ingredients" header (possibly cut off, like "GREDIENTS:") was found.
    var hasHeader: Bool = false
    /// True when the list clearly ends on this photo: it ends with a period, is followed by an allergen
    /// statement, or by another section ("Distributed by", "Nutrition Facts", ...). False means the list may
    /// carry on in the next photo.
    var listEnds: Bool = false
    /// Nutrition Facts rows found anywhere in the text (empty unless it looks like a panel).
    var nutritionRows: [NutritionRow] = []

    var isEmpty: Bool { ingredientText.isEmpty }
}

/// Turns messy OCR lines from a food label into clean ingredient text.
///
/// It only fixes layout and characters. It never guesses words: no spell fixing, no letter swaps.
/// Steps: normalize characters, drop noise lines, rejoin words split across lines, keep the part from
/// "Ingredients" up to the first non-ingredient section (Nutrition Facts, "Distributed by", company, contact,
/// storage, certification, marketing claims, ...), keep the best copy when the list was read twice, drop
/// Nutrition Facts fragments mixed into the list, put allergen statements ("Contains:", "May contain") on their
/// own lines (each ends at its sentence end), and tidy punctuation.
enum OCRTextCleaner {

    static func clean(_ rawText: String) -> CleanedLabel {
        clean(lines: rawText.components(separatedBy: .newlines))
    }

    static func clean(lines rawLines: [String]) -> CleanedLabel {
        let lines = rawLines.map(normalizeCharacters).map(collapseSpaces).filter(isReadable)
        let fullText = lines.joined(separator: "\n")
        let nutritionRows = NutritionPanelReader.rows(in: fullText)

        // 1. Start at the "Ingredients" header if there is one.
        var body = lines
        var hasHeader = false
        if let start = lines.firstIndex(where: { firstMatch(of: strongHeader, in: $0) != nil })
            ?? lines.firstIndex(where: { firstMatch(of: weakHeader, in: $0) != nil }) {
            hasHeader = true
            body = Array(lines[start...])
            let first = body[0]
            if let header = headerRange(in: first) {
                body[0] = "Ingredients: " + String(first[header.upperBound...]).trimmed
            }
        }
        let text = joinLines(body)

        // 2. The same list read twice (two copies of the panel): keep the best copy.
        let section = bestSection(of: text, hasHeader: hasHeader)

        let blocks = ([section.list] + section.statements).filter { !$0.isEmpty }
        return CleanedLabel(
            ingredientText: blocks.joined(separator: "\n"),
            fullText: fullText,
            list: section.list,
            statements: section.statements,
            hasHeader: hasHeader,
            listEnds: section.ends,
            nutritionRows: nutritionRows
        )
    }

    // MARK: - Sections

    struct Section: Equatable {
        var list: String
        var statements: [String]
        /// Cut at a stop phrase, ended with a period, or followed by a statement.
        var ends: Bool
    }

    /// Splits the text at every "Ingredients:" header outside brackets. When two pieces are copies of one list,
    /// only the best scoring copy is kept (with any statement the other copy has and it lacks). Pieces that
    /// aren't copies (a second component's list) stay as they were.
    private static func bestSection(of text: String, hasHeader: Bool) -> Section {
        let pieces = hasHeader ? splitAtHeaders(text) : [text]
        guard pieces.count > 1 else { return section(of: text) }
        let sections = pieces.map(section(of:))
        let longest = sections.map { IngredientListQuality.items(of: $0.list).count }.max() ?? 0
        let ranks = sections.map { IngredientListQuality.rank($0.list, longestItemCount: longest) }
        var dropped = Set<Int>()
        for i in sections.indices {
            for j in sections.indices where j > i && !dropped.contains(i) && !dropped.contains(j) {
                guard !sections[i].list.isEmpty, !sections[j].list.isEmpty,
                      IngredientListQuality.isSameList(sections[i].list, sections[j].list) else { continue }
                dropped.insert(ranks[i] >= ranks[j] ? j : i)
            }
        }
        guard !dropped.isEmpty else { return section(of: text) }
        var keptPieces = pieces.indices.filter { !dropped.contains($0) }.map { pieces[$0] }
        if let first = keptPieces.first, !first.hasPrefix("Ingredients: "), let header = headerRange(in: first) {
            keptPieces[0] = "Ingredients: " + String(first[header.upperBound...]).trimmed
        }
        var best = section(of: keptPieces.joined(separator: "\n"))
        for index in dropped.sorted() {
            best.statements = mergeStatements(best.statements, sections[index].statements)
        }
        return best
    }

    /// Adds statements from another read that aren't already there (same kind, mostly the same words).
    static func mergeStatements(_ kept: [String], _ more: [String]) -> [String] {
        var out = kept
        for statement in more where !out.contains(where: { IngredientListQuality.isSameStatement($0, statement) }) {
            out.append(statement)
        }
        return out
    }

    private static func splitAtHeaders(_ text: String) -> [String] {
        let ns = text as NSString
        let prefix = ("Ingredients: " as NSString).length
        guard ns.length > prefix else { return [text] }
        let matches = strongHeader.matches(in: text, range: NSRange(location: prefix, length: ns.length - prefix))
            .filter { bracketDepth(in: ns, before: $0.range.location) == 0 }
        guard !matches.isEmpty else { return [text] }
        var pieces: [String] = []
        var start = 0
        for match in matches {
            pieces.append(ns.substring(with: NSRange(location: start, length: match.range.location - start)))
            start = match.range.location
        }
        pieces.append(ns.substring(from: start))
        return pieces.map(\.trimmed).filter { !$0.isEmpty }
    }

    /// One stretch of text → its list and allergen statements.
    private static func section(of text: String) -> Section {
        // Stop at the first section that isn't ingredients or allergens.
        var region = text
        var ends = false
        if let stop = firstMatch(of: stopPattern, in: region) {
            region = String(region[..<stop.lowerBound])
            ends = true
        }

        // Allergen statements: everything before the first is the list. Each ends at its sentence end; text after
        // the end that isn't another statement is dropped (company names, claims).
        let ns = region as NSString
        let matches = statementPattern.matches(in: region, range: NSRange(location: 0, length: ns.length))
            .filter { bracketDepth(in: ns, before: $0.range.location) == 0 }
        var list = matches.first.map { ns.substring(to: $0.range.location) } ?? region
        var statements: [String] = []
        for (i, match) in matches.enumerated() {
            let end = i + 1 < matches.count ? matches[i + 1].range.location : ns.length
            let piece = ns.substring(with: NSRange(location: match.range.location, length: end - match.range.location))
            let statement = tidy(removeNutritionFragments(endOfStatement(piece)))
            if !statement.isEmpty { statements.append(statement) }
        }
        list = tidy(removeNutritionFragments(list))
        if list == "Ingredients:" { list = "" }
        if list.hasSuffix(".") || !statements.isEmpty { ends = true }
        return Section(list: list, statements: statements, ends: ends)
    }

    /// "Ingredients: ..." / "INGREDIENTS:" anywhere in a line. Preferred, so a marketing line like
    /// "Made with real ingredients." before the list isn't taken as the header. The start may be cut off by the
    /// photo edge ("NGREDIENTS:", "GREDIENTS:").
    private static let strongHeader = try! NSRegularExpression(
        pattern: #"\b(ingredients?|ngredients?|gredients?)(\s+list)?\s*:"#, options: [.caseInsensitive]
    )
    /// "Ingredients", "Ingredients -" or "Ingredients." at the start of a line.
    private static let weakHeader = try! NSRegularExpression(
        pattern: #"^(ingredients?|ngredients?)(\s+list)?\s*(-|\.)?(\s|$)"#, options: [.caseInsensitive]
    )

    private static func headerRange(in line: String) -> Range<String.Index>? {
        firstMatch(of: strongHeader, in: line) ?? firstMatch(of: weakHeader, in: line)
    }

    /// Sections that come after the ingredients on a label: other panels, company and contact details, storage
    /// and dates, certification, and front-of-pack claims.
    private static let stopPattern: NSRegularExpression = {
        let phrases = [
            // Other panels
            #"\bnutrition(al)?\s+(facts|information|info)"#, #"\bsupplement\s+facts"#,
            #"\bdirections\s*(:|for\s+use)"#, #"\bsuggested\s+use"#, #"\bwarnings?\s*:"#,
            #"\bdo\s+not\s+(exceed|purchase|use|eat|microwave|freeze|refreeze)\b"#,
            #"\brecommended\s+(daily\s+)?(dose|intake|serving|use)\b"#, #"\bupon\s+awakening\b"#,
            // Company, contact
            #"\b(distributed|dist\.?)\s*(&|and)?\s*(sold\s+)?(exclusively\s+)?by\b"#, #"\bsold\s+exclusively\s+by\b"#,
            #"\b(manufactured|mfd\.?|made|produced|packed|marketed|imported)\s+(by|for)\b"#,
            #"[A-Za-z][\w&'.-]*,?\s+(inc|llc|ltd|corp|gmbh)\b\.?"#,
            #"©"#, #"\(c\)\s*\d{4}"#, #"\bsku\s*#?"#, #"\bupc\b"#,
            #"\bsmart\s*label"#, #"\bwww\."#, #"\b[\w-]+\.(com|org|net)\b"#,
            #"\b1?[-. (]*8\d\d[-. )]+\d{3}[-. ]+\d{2,4}\b"#, #"\b\d{3}[-. ]\d{3}[-. ]\d{4}\b"#,
            #"\bquestions\b"#, #"\bcomments\s*\?"#, #"\b(find|learn)\s+out\s+more\b"#, #"\bvisit\s+us\b"#,
            #"\bcall\s+(us|toll)\b"#,
            // Origin, packaging, storage, dates
            #"\b(made|product)\s+(in|of)\s+(the\s+)?(usa|u\.s\.a|canada|mexico|china|italy|germany|france|thailand)\b"#,
            #"\bnet\s+(wt|weight|contents)"#, #"\bbest\s+(before|by|if\s+used)"#, #"\b(use|sell)\s+by\b"#,
            #"\bexp(iry|iration)?\.?\s+date\b"#, #"\bstore\s+(in|at)\b"#, #"\bstorage\s*:"#,
            #"\bkeep\s+(refrigerated|frozen|cool|dry|out\s+of\s+reach|this|in\s+a)\b"#, #"\brefrigerate\s+after"#,
            #"\bonce\s+opened"#, #"\bplease\s+recycle\b"#,
            // Certification and other notices
            #"\brainforest\s+alliance\b"#, #"\bnon[-\s]?gmo\s+project\b"#,
            #"\bcertified\s+(by|gluten|kosher|vegan|humane|organic\s+by)\b"#, #"\bbioengineered\b"#,
            #"\b(partially\s+)?produced\s+with\s+genetic"#, #"\bgenetically\s+(modified|engineered)\b"#,
            // Front-of-pack claims
            #"\bserving\s+suggestion\b"#, #"\b(good|excellent|great)\s+source\s+of\b"#, #"\bheart\s+healthy\b"#,
            #"\bno\s+(artificial|sugar\s+added)\b"#, #"\bno\s+added\s+(sugar|colou?rs?|preservatives)\b"#,
        ]
        return try! NSRegularExpression(pattern: "(" + phrases.joined(separator: "|") + ")", options: [.caseInsensitive])
    }()

    /// Allergen statements. "Contains" only counts with a colon, or at the start of a line or sentence when it isn't
    /// "contains 2% or less of", which is still part of the ingredient list. "Product may ..." covers a
    /// "This product may contain" whose "contain" didn't come out.
    private static let statementPattern = try! NSRegularExpression(
        pattern: #"(\bcontains\s*:|(^|(?<=\.\s))contains\b(?!\s*(\d|less|one\s+or\s+more))|\bmay\s+contain\b|\b(this\s+)?product\s+may\b(?!\s+be\b)|\b(made|processed|produced|manufactured|packed)\s+(in|on)\s+(a\s+)?(facility|equipment|a\s+plant)\b|\ballergens?\s*:|\ballergy\s+advice\b)"#,
        options: [.caseInsensitive, .anchorsMatchLines]
    )

    /// A statement ends after "... ingredients" ("Contains milk ingredients") or at its first sentence end.
    private static let statementEnd = try! NSRegularExpression(
        pattern: #"(\bingredients\b\.?|\.(?=\s|$))"#, options: [.caseInsensitive]
    )

    private static func endOfStatement(_ piece: String) -> String {
        let ns = piece as NSString
        for match in statementEnd.matches(in: piece, range: NSRange(location: 0, length: ns.length))
        where bracketDepth(in: ns, before: match.range.location) == 0 {
            return ns.substring(to: match.range.location + match.range.length)
        }
        return piece
    }

    /// Nutrition Facts text read into the list when the panel sits beside it: "Per serving Per Container",
    /// "% DV*", "Amount/serving", "Calories 190", "Total Fat 5g", "Includes 0g Added Sugars". Real ingredient
    /// text ("less than 2% of", "vitamin A 1,000 IU", "Red 40") is left alone.
    private static let nutritionFragments: [NSRegularExpression] = [
        #"\bper\s+\S+\s+per\s+container\b"#,
        #"\bper\s+(serving|container)\b"#,
        #"%\s*(dv|daily\s+values?)\b\*?"#,
        #"\bdaily\s+values?\b\*?"#,
        #"\bamount\s*/\s*serving\b"#, #"\bamount\s+per\s+serving\b"#,
        #"\bcalories\b(\s*:?\s*\d[\d,]*)?"#,
        #"\bincl(udes|\.)?\s+<?\s*\d+(\.\d+)?\s*g\s+added\s+sugars?\b(\s*\d+\s*%)?"#,
        #"\b(total\s+fat|sat(urated|\.)?\s*fat|trans\s+fat|cholesterol|sodium|total\s+carb(ohydrates?|s)?|dietary\s+fib(er|re)|total\s+sugars?|added\s+sugars?|protein|potassium|calcium|iron)\s*:?\s*<?\s*\d+(\.\d+)?\s*(mcg|mg|g)\b(\s*\d+\s*%)?"#,
    ].map { try! NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    static func removeNutritionFragments(_ text: String) -> String {
        var s = text
        for regex in nutritionFragments {
            s = regex.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: " ")
        }
        return s
    }

    /// Open "(" / "[" before a position, counted from the start of its OCR line only, so a ")" the OCR lost
    /// earlier in the list doesn't hide a "CONTAINS: EGG, MILK." line further down.
    private static func bracketDepth(in ns: NSString, before location: Int) -> Int {
        let end = min(location, ns.length)
        let lineStart = ns.range(of: "\n", options: .backwards, range: NSRange(location: 0, length: end)).location
        var depth = 0
        for i in (lineStart == NSNotFound ? 0 : lineStart + 1)..<max(end, 0) {
            switch ns.character(at: i) {
            case 0x28, 0x5B: depth += 1
            case 0x29, 0x5D: depth = max(0, depth - 1)
            default: break
            }
        }
        return depth
    }

    private static func firstMatch(of regex: NSRegularExpression, in line: String) -> Range<String.Index>? {
        guard let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { return nil }
        return Range(match.range, in: line)
    }

    // MARK: - Joining

    /// Joins lines with "\n" (so "Contains" at a line start can still be found), except a word split as
    /// "hydro-" / "genated", which is rejoined without a break. The hyphen stays, because "high-" / "fructose" is
    /// a real hyphen and we can't tell the two apart.
    private static func joinLines(_ lines: [String]) -> String {
        var out = ""
        for line in lines {
            if out.isEmpty { out = line; continue }
            if out.hasSuffix("-"), let next = line.first, next.isLetter,
               let prev = out.dropLast().last, prev.isLetter {
                out += line
            } else {
                out += "\n" + line
            }
        }
        return out
    }

    /// Lines → one paragraph, tidied.
    private static func tidy(_ text: String) -> String {
        tidyPunctuation(text.replacingOccurrences(of: "\n", with: " "))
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
