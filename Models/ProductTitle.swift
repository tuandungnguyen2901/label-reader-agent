import Foundation

/// Where a Shelf item's title came from. A stronger source may replace a weaker automatic one; a name the user
/// typed is never replaced.
enum TitleSource: String, Codable, Sendable {
    /// Typed by the user (Rename, or typed on the Result screen).
    case user
    /// Read from a photo of the package front.
    case front
    /// The explainer's `productName`.
    case answer
    /// A brand found in a maker line ("Dist. by Trader Joe's") or a well-known brand printed on the label.
    case maker
    /// Nothing named the product.
    case unnamed

    var rank: Int {
        switch self {
        case .user: 4
        case .front: 3
        case .answer: 2
        case .maker: 1
        case .unnamed: 0
        }
    }
}

/// A title for a scanned product and where it came from.
struct ProductTitle: Equatable, Sendable {
    var name: String
    var source: TitleSource

    /// Titles in the Shelf list are never longer than this.
    static let maxLength = 40
    static let unnamed = "Unnamed product"

    // MARK: - The chain

    /// front-photo name (if it passes the quality check) → the answer's `productName` → a brand from a maker line
    /// ("Trader Joe's product") → "Unnamed product" (with a short date when one is given).
    /// Never the headline, never the ingredient text, never longer than `maxLength`.
    ///
    /// `otherText` is the rest of the readable package text (front of pack, company lines), when there is any.
    static func make(
        frontName: String?,
        analysis: LabelAnalysis?,
        labelText: String,
        otherText: String? = nil,
        date: Date? = nil
    ) -> ProductTitle {
        let headline = analysis?.headline ?? ""
        let front = frontName.flatMap { usableName($0, headline: headline, labelText: labelText, trimNoise: true) }
        let answer = analysis?.productName.flatMap { usableName($0, headline: headline, labelText: labelText) }

        // The explainer may have fixed the front photo's spelling ("Dorites" -> "Doritos Nacho Cheese").
        if let front, let answer, spellsTheSame(front, answer) { return ProductTitle(name: answer, source: .answer) }
        if let front { return ProductTitle(name: front, source: .front) }
        if let answer { return ProductTitle(name: answer, source: .answer) }

        let text = [labelText, otherText ?? ""].joined(separator: "\n")
        if let brand = makerBrand(in: text) {
            return ProductTitle(name: fit("\(brand) product"), source: .maker)
        }
        guard let date else { return ProductTitle(name: unnamed, source: .unnamed) }
        return ProductTitle(name: "\(unnamed), \(shortDate(date))", source: .unnamed)
    }

    static func shortDate(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day())
    }

    // MARK: - Quality check

    /// A cleaned, shortened name, or nil when it doesn't look like a product name: OCR debris ("1 L8 25 02)5/)g",
    /// "Dorit&s"), a weight, a sentence or verdict, the headline, or a piece of the ingredient list.
    static func usableName(_ raw: String, headline: String = "", labelText: String = "", trimNoise: Bool = false) -> String? {
        var name = clean(raw)
        if trimNoise { name = trimTrailingNoise(name) }
        guard isNameLike(name) else { return nil }
        if !headline.isEmpty, name.caseInsensitiveCompare(headline.trimmed) == .orderedSame { return nil }
        if isIngredientText(name, labelText: labelText) { return nil }
        if looksShouted(name) { name = titleCased(name) }
        let fitted = fit(name)
        return fitted.isEmpty ? nil : fitted
    }

    /// Drops ®, ™ and ©, collapses spaces, and trims stray punctuation and quotes from the ends.
    static func clean(_ text: String) -> String {
        var s = text.replacingOccurrences(of: "[®™©℠]", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        let edges = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\"'“”‘’.,;:!|*-–—"))
        return s.trimmingCharacters(in: edges)
    }

    private static let netWeight = try! NSRegularExpression(
        pattern: #"(\bnet\s*(wt|weight|vol|contents?)\b|\bfl\.?\s*oz\b|\b\d+([.,]\d+)?\s*(g|kg|mg|ml|l|lb|lbs|oz|ct|pack|count)\b|\bcalories\b|\bkcal\b|\bper serving\b|\bserving size\b|\bnutrition facts\b|\bbest (by|before)\b)"#,
        options: [.caseInsensitive]
    )

    /// Verdict and description wording: the explainer wrote about the product instead of naming it.
    private static let verdictLike = try! NSRegularExpression(
        pattern: #"\b(mostly|simple stuff|some to watch|a few extras|worth knowing|ingredients?|this (is|looks)|looks like|contains|unknown|untitled|unnamed|not (shown|visible|named|listed)|n/a|healthy|unhealthy)\b"#,
        options: [.caseInsensitive]
    )

    /// True for short, clean text that could be a product name.
    static func isNameLike(_ name: String) -> Bool {
        guard name.count <= 60 else { return false }
        let letters = name.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
        guard letters >= 2 else { return false }
        let words = name.split(separator: " ")
        guard words.count <= 8 else { return false }
        if hasOddSymbols(name) || isPackageNoise(name) { return false }
        // Digits in more than one word, or in a word with letters around them, is OCR debris or a weight.
        let digitWords = words.filter { $0.contains(where: \.isNumber) }
        if digitWords.count > 1 { return false }
        if let word = digitWords.first, word.contains(where: \.isLetter), !isBrandLikeDigitWord(String(word)) { return false }
        // A sentence: a full stop between words, or a question.
        if name.range(of: #"[.!?]\s+\S"#, options: .regularExpression) != nil || name.hasSuffix("?") { return false }
        let range = NSRange(name.startIndex..., in: name)
        if netWeight.firstMatch(in: name, range: range) != nil { return false }
        if verdictLike.firstMatch(in: name, range: range) != nil { return false }
        return true
    }

    /// Brackets, slashes and the like, or "&" inside a lowercase word ("Dorit&s"). "Ben & Jerry's" and "M&M's" are fine.
    static func hasOddSymbols(_ name: String) -> Bool {
        if name.rangeOfCharacter(from: CharacterSet(charactersIn: "()[]{}<>/\\=_~^#@$%+*|;")) != nil { return true }
        return name.range(of: #"\p{Ll}&|&\p{Ll}"#, options: .regularExpression) != nil
    }

    /// "7UP", "V8", "Clif Builder's 20g"-style words: a short word that's mostly letters with one trailing or
    /// leading number. "L8" passes too (it can't be told from "V8"), but it never comes alone in practice.
    private static func isBrandLikeDigitWord(_ word: String) -> Bool {
        word.count <= 4 && word.range(of: #"^(\d[A-Za-z]{1,3}|[A-Za-z]{1,3}\d)$"#, options: .regularExpression) != nil
    }

    /// Words packages print after the name: "Naturally Flavored" (and OCR'd versions like "Natur Any Flavored"),
    /// "New", "Family Size", "Gluten Free".
    static func trimTrailingNoise(_ name: String) -> String {
        let patterns = [
            #"(\s+(natur|artific)\w*)?(\s+\w{1,4})?\s+flavou?red$"#,
            #"\s+(new|improved|new and improved|family size|party size|value size|gluten[- ]free|non[- ]gmo)$"#,
            // A weight or count read off the front: "CREATINE 500 ge", "Oats 16 oz", "Bars 12ct", "Cola 500".
            // "Diet 7UP" stays: no space between the number and "UP", and "UP" isn't a unit.
            #"\s+\d+([.,]\d+)?(\s+[a-z]{1,3}|\s*(g|kg|mg|ml|l|oz|lb|lbs|ct|pk))\.?$"#,
            #"\s+\d{3,}$"#,
        ]
        // A line that is only package wording is left whole, so it's rejected rather than cut to "Naturally".
        if isPackageNoise(name) { return name }
        var out = name
        var changed = true
        while changed {
            changed = false
            for pattern in patterns {
                let next = out.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
                if next != out, next.contains(where: \.isLetter) { out = clean(next); changed = true }
            }
        }
        return out
    }

    /// A whole line of package wording, not a name: "Naturally Flavored", "New", "Gluten Free".
    static func isPackageNoise(_ text: String) -> Bool {
        text.range(
            of: #"^(((natur|artific)\w*\s+)?(\w{1,4}\s+)?flavou?red|new|improved|new and improved|family size|party size|value size|gluten[- ]free|non[- ]gmo)$"#,
            options: [.regularExpression, .caseInsensitive]
        ) != nil
    }

    /// The start of an ingredient list, or several of its items, rather than a name.
    private static func isIngredientText(_ name: String, labelText: String) -> Bool {
        let lower = name.lowercased()
        if lower.hasPrefix("ingredient") { return true }
        if name.filter({ $0 == "," }).count >= 3 { return true }
        // A long run of words copied from the label text is the scan text, not a title.
        guard name.count > 30, !labelText.isEmpty else { return false }
        return fold(labelText).contains(fold(name))
    }

    /// Cut to `maxLength` between words, without a dangling joiner or comma at the end.
    static func fit(_ name: String, maxLength: Int = maxLength) -> String {
        var name = name.trimmed
        guard name.count > maxLength else { return name }
        var words: [Substring] = []
        for word in name.split(separator: " ") {
            let next = (words + [word]).joined(separator: " ")
            if next.count > maxLength { break }
            words.append(word)
        }
        if words.isEmpty { return String(name.prefix(maxLength)).trimmed }
        let dangling: Set<String> = ["&", "and", "with", "of", "the", "a", "in", "-", "–", "+", "or"]
        while words.count > 1, let last = words.last, dangling.contains(last.lowercased()) { words.removeLast() }
        name = words.joined(separator: " ")
        return name.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-–—&"))
    }

    // MARK: - Brand from the label text

    /// Store and maker brands that are often the only name printed on the back of a pack. Exact matches only:
    /// nothing is spell-fixed on device.
    static let knownBrands = [
        "Trader Joe's", "Whole Foods", "Kirkland Signature", "Great Value", "Good & Gather", "Market Pantry",
        "Quaker", "Kellogg's", "General Mills", "Nabisco", "Kraft", "Heinz", "Campbell's", "Nestlé", "PepsiCo",
        "Frito-Lay", "Hershey's", "Häagen-Dazs", "Ben & Jerry's", "Nature Valley", "Pepperidge Farm", "Barilla",
        "Annie's", "Prego", "Ragú", "Dannon", "Chobani", "Tillamook", "Kettle Brand", "Simply Organic",
    ]

    private static let makerLine = try! NSRegularExpression(
        pattern: #"\b(?:dist(?:ributed)?\.?|sold|manufactured|mfd\.?|made|packed|produced|imported|marketed)(?:\s*(?:&|and)\s*(?:sold|dist(?:ributed)?\.?|packed|marketed))?(?:\s+exclusively)?\s+(?:by|for)\s*:?\s*([^,\n:]{2,40})(,\s*([A-Z]{2})\b)?"#,
        options: [.caseInsensitive]
    )

    private static let companySuffix: Set<String> = ["inc", "llc", "co", "company", "corp", "corporation", "ltd"]
    private static let notBrandWords: Set<String> = [
        "contains", "contain", "may", "ingredients", "ingredient", "milk", "wheat", "soy", "egg", "eggs", "by", "for",
        "dist", "distributed", "manufactured", "sold", "made", "packed", "exclusively", "and", "the", "of", "in",
        "north", "america", "usa", "u.s.a", "at", "from", "acid", "oil", "salt", "sugar",
    ]

    /// The maker's brand: from "Dist. & Sold Exclusively By: Trader Joe's", "FRITO-LAY, INC.",
    /// "CAMPBELL SOUP COMPANY", or a well-known brand printed on the label ("QUAKER"). Nil when there's none.
    static func makerBrand(in text: String) -> String? {
        let flat = text.replacingOccurrences(of: "[®™©]", with: " ", options: .regularExpression)
        let range = NSRange(flat.startIndex..., in: flat)

        // 1. "Dist./Sold/Manufactured by ...".
        for match in makerLine.matches(in: flat, range: range) {
            guard let r = Range(match.range(at: 1), in: flat) else { continue }
            var words = String(flat[r]).split(separator: " ").map(String.init)
            if let known = knownBrand(in: words.joined(separator: " ")) { return known }
            // "TRADER JOE'S MONROVIA, CA": the last word before a state code is the city.
            if match.range(at: 3).location != NSNotFound, words.count > 1 { words.removeLast() }
            while let last = words.last, companySuffix.contains(bare(last)) { words.removeLast() }
            if let brand = brandName(words.prefix(3).map { $0 }) { return brand }
        }

        // 2. "FRITO-LAY, INC." / "CAMPBELL SOUP COMPANY": up to 3 capitalized words before a company suffix.
        let tokens = flat.split(whereSeparator: \.isWhitespace).map(String.init)
        for (i, token) in tokens.enumerated() where i > 0 && companySuffix.contains(bare(token)) {
            guard token.first?.isUppercase == true else { continue }
            var words: [String] = []
            var j = i - 1
            while j >= 0, words.count < 3 {
                var word = tokens[j]
                if word.hasSuffix(",") { word.removeLast() }
                // A full stop or colon ends the previous phrase ("INGREDIENTS. FRITO-LAY", "BY: CAMPBELL").
                if word.hasSuffix(".") || word.hasSuffix(":") || word.isEmpty { break }
                guard word.first?.isUppercase == true, !notBrandWords.contains(bare(word)),
                      !word.contains(where: \.isNumber) else { break }
                words.insert(word, at: 0)
                j -= 1
            }
            if let known = knownBrand(in: words.joined(separator: " ")) { return known }
            if let brand = brandName(words) { return brand }
        }

        // 3. A well-known brand anywhere on the label.
        return knownBrand(in: flat)
    }

    private static func knownBrand(in text: String) -> String? {
        let folded = " " + fold(text) + " "
        return knownBrands.first { folded.contains(" " + fold($0) + " ") }
    }

    private static func brandName(_ words: [String]) -> String? {
        let words = words.filter { !$0.isEmpty }
        guard !words.isEmpty, words.allSatisfy({ !notBrandWords.contains(bare($0)) }) else { return nil }
        let name = clean(words.joined(separator: " "))
        guard name.count >= 2, name.count <= 30, isNameLike(name) else { return nil }
        return looksShouted(name) ? titleCased(name) : name
    }

    // MARK: - Helpers

    /// True when the explainer's name holds a corrected spelling of the front name's first word
    /// ("Dorites" vs "Doritos Nacho Cheese"), so the explainer's spelling is used. An exact match keeps the photo's
    /// name ("Doritos Cool Ranch" stays, even when the answer says "Doritos").
    static func spellsTheSame(_ front: String, _ answer: String) -> Bool {
        let a = fold(front).split(separator: " ").map(String.init)
        let b = fold(answer).split(separator: " ").map(String.init)
        guard let first = a.first, first.count >= 4 else { return false }
        return b.prefix(3).contains { word in
            let distance = editDistance(first, word)
            return word.count >= 4 && distance >= 1 && distance <= max(1, first.count / 4)
        }
    }

    static func looksShouted(_ text: String) -> Bool {
        let letters = text.filter(\.isLetter)
        return letters.count >= 3 && letters == letters.uppercased()
    }

    /// "TRADER JOE'S" -> "Trader Joe's", "FRITO-LAY" -> "Frito-Lay".
    static func titleCased(_ text: String) -> String {
        var out = ""
        var startOfWord = true
        for ch in text.lowercased() {
            out.append(startOfWord ? Character(ch.uppercased()) : ch)
            startOfWord = ch == " " || ch == "-" || ch == "(" || ch == "/"
        }
        return out
    }

    /// Lowercase letters and digits, accents removed, everything else one space.
    static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .replacingOccurrences(of: "[’‘]", with: "'", options: .regularExpression)
            .replacingOccurrences(of: "[^a-z0-9']+", with: " ", options: .regularExpression)
            .trimmed
    }

    private static func bare(_ word: String) -> String {
        word.lowercased().trimmingCharacters(in: CharacterSet.letters.inverted)
    }

    private static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var row = Array(0...b.count)
        for i in 1...max(1, a.count) where !a.isEmpty {
            var next = [i]
            for j in 1...max(1, b.count) where !b.isEmpty {
                next.append(min(row[j] + 1, next[j - 1] + 1, row[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)))
            }
            row = next
        }
        return a.isEmpty ? b.count : (b.isEmpty ? a.count : row[b.count])
    }
}

// MARK: - Front text for the explainer

/// The readable package text that isn't the ingredient text (front of pack, "Dist. by" lines), sent to the
/// explainer only so it can name the product. Text only; never the photos.
enum FrontText {
    static let maxLength = 1500

    /// Lines from the front photo first, then every other photo's lines that aren't already in `labelText`.
    /// Nil when there's nothing left.
    static func make(pages: [(lines: [String], isFront: Bool)], labelText: String) -> String? {
        let label = ProductTitle.fold(labelText)
        var seen = Set<String>()
        var out: [String] = []
        var length = 0
        let ordered = pages.filter(\.isFront) + pages.filter { !$0.isFront }
        for page in ordered {
            let lines = OCRTextCleaner.clean(lines: page.lines).fullText.split(separator: "\n").map { String($0).trimmed }
            for line in lines {
                let key = ProductTitle.fold(line)
                guard key.count >= 2, !(page.isFront ? false : label.contains(key)), seen.insert(key).inserted else { continue }
                guard length + line.count + 1 <= maxLength else { return finish(out) }
                out.append(line)
                length += line.count + 1
            }
        }
        return finish(out)
    }

    private static func finish(_ lines: [String]) -> String? {
        lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}
