import Foundation

/// Local, deterministic matching of allergen names against the "I'm avoiding..." list.
/// Used to highlight allergen chips. It only compares words, so it never guesses.
enum AvoidMatcher {
    /// True if `allergen` matches any entry in `avoiding` ("peanuts" matches "Peanut", "tree nuts" matches "nuts").
    static func matches(_ allergen: String, avoiding: [String]) -> Bool {
        let allergenWords = words(allergen)
        guard !allergenWords.isEmpty else { return false }
        return avoiding.contains { entry in
            let entryWords = words(entry)
            guard !entryWords.isEmpty else { return false }
            // Every word of the shorter phrase appears in the longer one.
            let (short, long) = entryWords.count <= allergenWords.count
                ? (entryWords, allergenWords) : (allergenWords, entryWords)
            return short.allSatisfy(long.contains)
        }
    }

    /// The allergens that match the avoid list, in their original order.
    static func matchedAllergens(_ allergens: [String], avoiding: [String]) -> [String] {
        allergens.filter { matches($0, avoiding: avoiding) }
    }

    /// Lowercased words with a simple plural "s"/"es" stripped. Filler words ("allergy", "free", "no") are ignored.
    static func words(_ text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.letters.inverted)
            .filter { $0.count > 1 && !fillerWords.contains($0) }
            .map(singular)
    }

    private static let fillerWords: Set<String> = ["allergy", "allergies", "free", "no", "and", "or", "the", "avoid", "intolerance"]

    private static func singular(_ word: String) -> String {
        if word.hasSuffix("ies"), word.count > 4 { return String(word.dropLast(3)) + "y" }
        if word.hasSuffix("shes") || word.hasSuffix("ches") { return String(word.dropLast(2)) }
        if word.hasSuffix("s"), !word.hasSuffix("ss"), word.count > 3 { return String(word.dropLast()) }
        return word
    }
}
