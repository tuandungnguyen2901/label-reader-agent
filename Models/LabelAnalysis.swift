import Foundation

/// Overall verdict for a product. Ordered best → worst so `Comparable` can rank them.
enum Verdict: String, Codable, CaseIterable, Sendable, Comparable {
    case good
    case okay
    case caution

    /// Rank where a lower number is better.
    var rank: Int {
        switch self {
        case .good: 0
        case .okay: 1
        case .caution: 2
        }
    }

    static func < (lhs: Verdict, rhs: Verdict) -> Bool { lhs.rank < rhs.rank }

    /// Lenient parse: accepts case and whitespace variants plus a few synonyms.
    /// Unknown values return nil so the caller picks the fallback.
    init?(lenient raw: String) {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "good", "great": self = .good
        case "okay", "ok", "fine": self = .okay
        case "caution", "watch", "careful": self = .caution
        default: return nil
        }
    }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        // Unknown verdicts become the neutral middle value. We never guess "good".
        self = Verdict(lenient: raw) ?? .okay
    }
}

/// Per-ingredient flag.
enum IngredientFlag: String, Codable, CaseIterable, Sendable {
    case ok
    case note
    case watch

    init?(lenient raw: String) {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "ok", "okay", "fine", "none", "": self = .ok
        case "note", "info": self = .note
        case "watch", "caution", "warning": self = .watch
        default: return nil
        }
    }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        // Unknown flags become "note" so the user still sees the item under "Worth knowing".
        self = IngredientFlag(lenient: raw) ?? .note
    }

    /// True if the ingredient belongs in the "Worth knowing" filter.
    var isWorthKnowing: Bool { self != .ok }
}

/// How much the food needs an ingredient. Three levels so the middle ground has a place.
enum NeedLevel: String, Codable, CaseIterable, Sendable {
    /// The food is made of it.
    case need
    /// A helper that does a real job; fine to have.
    case okay
    /// Only for looks, taste boost or shelf life; the food would be fine without it.
    case skip

    init?(lenient raw: String) {
        switch raw.trimmed.lowercased() {
        case "need", "need it", "yes", "true", "essential": self = .need
        case "okay", "ok", "fine", "maybe", "helper": self = .okay
        case "skip", "no", "false", "don't need", "dont need", "not needed": self = .skip
        default: return nil
        }
    }

    var title: String {
        switch self {
        case .need: "Need it"
        case .okay: "Okay to have"
        case .skip: "Don't need"
        }
    }

    var symbolName: String {
        switch self {
        case .need: "checkmark.circle.fill"
        case .okay: "circle.lefthalf.filled"
        case .skip: "xmark.circle.fill"
        }
    }
}

/// One ingredient card, in label order.
struct Ingredient: Codable, Equatable, Hashable, Sendable, Identifiable {
    /// Position on the label (0-based). Also serves as a stable id within one analysis.
    var position: Int
    var name: String
    /// Everyday name, e.g. "Food dye" for Red 40. Empty when the explainer didn't send one.
    var simpleName: String
    var descriptor: String
    /// What it does (max 10 words).
    var whatItDoes: String
    /// In your body (max 16 words).
    var inYourBody: String
    /// Need it / Okay to have / Don't need.
    var need: NeedLevel
    /// True unless it's "Don't need". Kept for older code and saved scans.
    /// Max 8 words why.
    var needItWhy: String
    var flag: IngredientFlag
    /// One-line note when flagged.
    var flagNote: String?

    var id: Int { position }

    init(
        position: Int,
        name: String,
        simpleName: String = "",
        descriptor: String = "",
        whatItDoes: String = "",
        inYourBody: String = "",
        needIt: Bool = true,
        need: NeedLevel? = nil,
        needItWhy: String = "",
        flag: IngredientFlag = .ok,
        flagNote: String? = nil
    ) {
        self.position = position
        self.name = name
        self.simpleName = simpleName
        self.descriptor = descriptor
        self.whatItDoes = whatItDoes
        self.inYourBody = inYourBody
        self.need = need ?? (needIt ? .need : .skip)
        self.needItWhy = needItWhy
        self.flag = flag
        self.flagNote = flagNote
    }

    enum CodingKeys: String, CodingKey {
        case position, name, simpleName, descriptor, whatItDoes, inYourBody, need, needIt, needItWhy, flag, flagNote
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // A card without a name is useless. Throwing lets the array decoder skip it.
        let name = (try? c.decode(String.self, forKey: .name))?.trimmed ?? ""
        guard !name.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .name, in: c, debugDescription: "Ingredient has no name")
        }
        self.name = name
        position = (try? c.decode(Int.self, forKey: .position)) ?? -1
        simpleName = (try? c.decode(String.self, forKey: .simpleName))?.trimmed ?? ""
        descriptor = (try? c.decode(String.self, forKey: .descriptor))?.trimmed ?? ""
        whatItDoes = (try? c.decode(String.self, forKey: .whatItDoes))?.trimmed ?? ""
        inYourBody = (try? c.decode(String.self, forKey: .inYourBody))?.trimmed ?? ""
        // "need" wins; older answers only have needIt. Unknown is the middle level, never a guessed "need".
        if let raw = try? c.decode(String.self, forKey: .need), let level = NeedLevel(lenient: raw) {
            need = level
        } else if let old = Self.decodeNeedIt(c) {
            need = old ? .need : .skip
        } else {
            need = .okay
        }
        needItWhy = (try? c.decode(String.self, forKey: .needItWhy))?.trimmed ?? ""
        flag = (try? c.decode(IngredientFlag.self, forKey: .flag)) ?? .ok
        let note = (try? c.decodeIfPresent(String.self, forKey: .flagNote))?.trimmed
        flagNote = (note?.isEmpty ?? true) ? nil : note
    }

    var needIt: Bool { need != .skip }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(position, forKey: .position)
        try c.encode(name, forKey: .name)
        try c.encode(simpleName, forKey: .simpleName)
        try c.encode(descriptor, forKey: .descriptor)
        try c.encode(whatItDoes, forKey: .whatItDoes)
        try c.encode(inYourBody, forKey: .inYourBody)
        try c.encode(need, forKey: .need)
        try c.encode(needIt, forKey: .needIt)
        try c.encode(needItWhy, forKey: .needItWhy)
        try c.encode(flag, forKey: .flag)
        try c.encodeIfPresent(flagNote, forKey: .flagNote)
    }

    /// The everyday name to show: the explainer's, else a local guess, else the label name.
    var everydayName: String {
        if !simpleName.isEmpty { return simpleName }
        return SimpleTerms.everyday(name: name, descriptor: descriptor) ?? name
    }

    /// Row title and subtitle for a level. The label name is never lost: it's the title or the subtitle,
    /// except at Simplest, where the details show it.
    func display(at level: SimpleLevel) -> (title: String, subtitle: String?) {
        let everyday = everydayName
        let same = everyday.caseInsensitiveCompare(name) == .orderedSame
        switch level {
        case .simplest:
            return (everyday, nil)
        case .simple:
            return (everyday, same ? nil : name)
        case .detailed:
            return (name, descriptor.isEmpty ? (same ? nil : everyday) : descriptor)
        }
    }

    /// The plain-words explanation shown to the right of the label name, or nil when there's nothing to add.
    /// Simplest/Simple: the everyday term ("Food dye"). Detailed: the descriptor ("synthetic color (E129)").
    func plainWords(at level: SimpleLevel) -> String? {
        let everyday = everydayName
        let same = everyday.caseInsensitiveCompare(name) == .orderedSame
        let descriptor = descriptor.trimmed
        switch level {
        case .simplest, .simple:
            if !same { return everyday }
            return descriptor.isEmpty ? nil : descriptor
        case .detailed:
            if !descriptor.isEmpty { return descriptor }
            return same ? nil : everyday
        }
    }

    /// Accepts `true`/`false`, `"yes"`/`"no"`, or `"true"`/`"false"`.
    private static func decodeNeedIt(_ c: KeyedDecodingContainer<CodingKeys>) -> Bool? {
        if let bool = try? c.decode(Bool.self, forKey: .needIt) { return bool }
        guard let raw = try? c.decode(String.self, forKey: .needIt) else { return nil }
        switch raw.trimmed.lowercased() {
        case "yes", "y", "true": return true
        case "no", "n", "false": return false
        default: return nil
        }
    }
}

/// Full explanation for one label. This matches the JSON contract the proxy returns.
struct LabelAnalysis: Codable, Equatable, Sendable {
    var headline: String
    /// Two-sentence summary.
    var summary: String
    var verdict: Verdict
    var allergens: [String]
    var ingredients: [Ingredient]
    /// Nutrition facts printed on the label. Nil when the label (or the answer) has none: unknown, never 0.
    var nutrition: NutritionFacts?

    init(
        headline: String,
        summary: String,
        verdict: Verdict,
        allergens: [String],
        ingredients: [Ingredient],
        nutrition: NutritionFacts? = nil
    ) {
        self.headline = headline
        self.summary = summary
        self.verdict = verdict
        self.allergens = allergens
        self.ingredients = ingredients
        self.nutrition = nutrition
    }

    enum CodingKeys: String, CodingKey {
        case headline, summary, verdict, allergens, ingredients, nutrition
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        headline = (try? c.decode(String.self, forKey: .headline))?.trimmed ?? ""
        summary = (try? c.decode(String.self, forKey: .summary))?.trimmed ?? ""
        verdict = (try? c.decode(Verdict.self, forKey: .verdict)) ?? .okay

        let rawAllergens = (try? c.decode([LossyString].self, forKey: .allergens)) ?? []
        var seen = Set<String>()
        allergens = rawAllergens.compactMap(\.value).map(\.trimmed).filter {
            !$0.isEmpty && seen.insert($0.lowercased()).inserted
        }

        // Skip bad elements instead of failing the whole result.
        let lossy = (try? c.decode([Lossy<Ingredient>].self, forKey: .ingredients)) ?? []
        ingredients = lossy.compactMap(\.value).enumerated().map { index, ingredient in
            var copy = ingredient
            copy.position = index
            return copy
        }

        // Optional. A malformed or empty block is treated as missing, so it never breaks the result.
        let facts = (try? c.decodeIfPresent(NutritionFacts.self, forKey: .nutrition)) ?? nil
        nutrition = (facts?.isEmpty ?? true) ? nil : facts

        // With no headline and no ingredients, there's nothing to show. Treat it as invalid.
        if headline.isEmpty && ingredients.isEmpty {
            throw DecodingError.dataCorrupted(.init(
                codingPath: c.codingPath,
                debugDescription: "Analysis has neither a headline nor ingredients"
            ))
        }
    }

    /// Ingredients shown under the "Worth knowing" filter.
    var worthKnowing: [Ingredient] { ingredients.filter { $0.flag.isWorthKnowing } }
}

// MARK: - Decoding entry point

enum LabelAnalysisDecodingError: Error, Equatable {
    /// No JSON object found in the response.
    case noJSON
    /// JSON was found, but it doesn't describe a usable analysis.
    case invalid(String)
}

enum LabelAnalysisDecoder {
    /// Decodes an analysis from raw model output. Tolerates ```json fences and surrounding prose.
    static func decode(_ data: Data) throws -> LabelAnalysis {
        guard let text = String(data: data, encoding: .utf8) else { throw LabelAnalysisDecodingError.noJSON }
        return try decode(text)
    }

    static func decode(_ text: String) throws -> LabelAnalysis {
        guard let json = extractJSONObject(from: text) else { throw LabelAnalysisDecodingError.noJSON }
        do {
            return try JSONDecoder().decode(LabelAnalysis.self, from: Data(json.utf8))
        } catch {
            throw LabelAnalysisDecodingError.invalid(String(describing: error))
        }
    }

    static func encode(_ analysis: LabelAnalysis) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(analysis)
    }

    /// Returns the first balanced `{ ... }` block, skipping braces inside strings.
    static func extractJSONObject(from text: String) -> String? {
        let chars = Array(text)
        guard let start = chars.firstIndex(of: "{") else { return nil }
        var depth = 0
        var inString = false
        var escaped = false
        for i in start..<chars.count {
            let ch = chars[i]
            if inString {
                if escaped { escaped = false }
                else if ch == "\\" { escaped = true }
                else if ch == "\"" { inString = false }
                continue
            }
            switch ch {
            case "\"": inString = true
            case "{": depth += 1
            case "}":
                depth -= 1
                if depth == 0 { return String(chars[start...i]) }
            default: break
            }
        }
        return nil
    }
}

// MARK: - Helpers

/// Decodes a value, or nil if that element is malformed.
struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

/// Decodes a string, or nil for any other JSON type.
struct LossyString: Decodable {
    let value: String?
    init(from decoder: Decoder) throws {
        value = try? decoder.singleValueContainer().decode(String.self)
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
