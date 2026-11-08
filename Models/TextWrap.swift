import Foundation

/// Small fixes so text wraps the way people read it, not the way the line happens to run out.
enum TextWrap {
    /// No-break space: looks like a space, but a line never breaks there.
    static let noBreakSpace = "\u{00A0}"

    /// Keeps a number on the same line as the word after it ("190 cal", "2 worth", "8 fl oz", "1 of 3"), so a
    /// line never ends on a bare number. Only the space right after a number changes; everything else wraps as before.
    static func keepingNumbersWithUnits(_ text: String) -> String {
        guard text.contains(where: \.isNumber) else { return text }
        var result = text.replacingOccurrences(
            of: #"(\d(?:[\d.,]*\d)?%?) (?=[\p{L}\d(])"#, with: "$1" + noBreakSpace, options: .regularExpression)
        // Two-word units stay whole too.
        result = result.replacingOccurrences(of: #"\bfl oz\b"#, with: "fl" + noBreakSpace + "oz",
                                             options: [.regularExpression, .caseInsensitive])
        return result
    }

    /// Joins the last two words with a no-break space so a paragraph never ends on one short word alone
    /// ("...on the Scan / tab." becomes "...on the / Scan tab."). Leaves short texts alone.
    static func withoutOrphan(_ text: String, minLength: Int = 40) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let lastSpace = trimmed.lastIndex(of: " ") else { return text }
        let lastWord = trimmed[trimmed.index(after: lastSpace)...]
        // Only for a short last word, and only when there's enough text for a second line to matter.
        guard lastWord.count <= 10, trimmed.count > minLength else { return text }
        return trimmed.replacingCharacters(in: lastSpace...lastSpace, with: noBreakSpace)
    }

    /// "sugar · avoiding": the tag never starts a line on its own dot or ends one as "sugar ·". A short last word
    /// of the name stays with the tag; a long one ("phospholipase)") may end its line, and the tag starts the next.
    static func tagged(_ name: String, _ tag: String) -> String {
        let glued = "\u{00B7}" + noBreakSpace + tag
        let lastWord = name.split(separator: " ").last ?? ""
        return lastWord.count <= 10 ? name + noBreakSpace + glued : name + " " + glued
    }
}
