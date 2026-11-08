import Foundation

/// Nutrition facts printed on the label. Every field is optional: nil means "the label didn't say" (unknown),
/// which is never the same as 0. Amounts come only from numbers on the label or numbers the user typed.
struct NutritionFacts: Codable, Equatable, Hashable, Sendable {
    var servingsPerPack: Double?
    /// As printed, e.g. "1 can (355 mL)".
    var servingSize: String?
    /// Calories (kcal) per serving, as printed.
    var calories: Double?
    var addedSugarG: Double?
    var sodiumMg: Double?
    var saturatedFatG: Double?
    var caffeineMg: Double?
    /// Additive amounts per serving, only when the label states them (rare).
    var statedAdditives: [StatedAdditiveAmount]

    init(
        servingsPerPack: Double? = nil,
        servingSize: String? = nil,
        calories: Double? = nil,
        addedSugarG: Double? = nil,
        sodiumMg: Double? = nil,
        saturatedFatG: Double? = nil,
        caffeineMg: Double? = nil,
        statedAdditives: [StatedAdditiveAmount] = []
    ) {
        self.servingsPerPack = servingsPerPack
        self.servingSize = servingSize
        self.calories = calories
        self.addedSugarG = addedSugarG
        self.sodiumMg = sodiumMg
        self.saturatedFatG = saturatedFatG
        self.caffeineMg = caffeineMg
        self.statedAdditives = statedAdditives
    }

    enum CodingKeys: String, CodingKey {
        case servingsPerPack, servingSize, calories, addedSugarG, sodiumMg, saturatedFatG, caffeineMg, statedAdditives
    }

    /// Defensive: numbers may be JSON numbers or strings with a unit ("140 mg", "0.14 g"). Anything unreadable,
    /// negative, or missing becomes nil (unknown). A printed 0 stays 0.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        servingsPerPack = Self.number(c, .servingsPerPack, unit: nil).flatMap { $0 > 0 ? $0 : nil }
        let size = (try? c.decodeIfPresent(String.self, forKey: .servingSize))?.trimmed
        servingSize = (size?.isEmpty ?? true) ? nil : size
        calories = Self.calorieCount(c)
        addedSugarG = Self.number(c, .addedSugarG, unit: .g)
        sodiumMg = Self.number(c, .sodiumMg, unit: .mg)
        saturatedFatG = Self.number(c, .saturatedFatG, unit: .g)
        caffeineMg = Self.number(c, .caffeineMg, unit: .mg)
        let lossy = (try? c.decode([Lossy<StatedAdditiveAmount>].self, forKey: .statedAdditives)) ?? []
        statedAdditives = lossy.compactMap(\.value)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(servingsPerPack, forKey: .servingsPerPack)
        try c.encodeIfPresent(servingSize, forKey: .servingSize)
        try c.encodeIfPresent(calories, forKey: .calories)
        try c.encodeIfPresent(addedSugarG, forKey: .addedSugarG)
        try c.encodeIfPresent(sodiumMg, forKey: .sodiumMg)
        try c.encodeIfPresent(saturatedFatG, forKey: .saturatedFatG)
        try c.encodeIfPresent(caffeineMg, forKey: .caffeineMg)
        if !statedAdditives.isEmpty { try c.encode(statedAdditives, forKey: .statedAdditives) }
    }

    private static func number(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys, unit: MassUnit?) -> Double? {
        if let value = try? c.decode(Double.self, forKey: key) {
            return value.isFinite && value >= 0 ? value : nil
        }
        guard let raw = try? c.decode(String.self, forKey: key) else { return nil }
        return NutrientAmountParser.amount(raw, in: unit)
    }

    /// Calories as a number, or a string like "190", "190 kcal", "190 Cal". Unreadable or "<5" is unknown.
    private static func calorieCount(_ c: KeyedDecodingContainer<CodingKeys>) -> Double? {
        if let value = try? c.decode(Double.self, forKey: .calories) {
            return value.isFinite && value >= 0 ? value : nil
        }
        guard let raw = try? c.decode(String.self, forKey: .calories) else { return nil }
        return NutrientAmountParser.calories(raw)
    }

    /// True when the label gave no numbers and no serving size at all.
    var isEmpty: Bool {
        servingsPerPack == nil && servingSize == nil && calories == nil && statedAdditives.isEmpty
            && Nutrient.allCases.allSatisfy { amount(for: $0) == nil }
    }

    /// Per-serving amount for a nutrient, in that nutrient's unit. Nil = unknown.
    func amount(for nutrient: Nutrient) -> Double? {
        switch nutrient {
        case .addedSugar: addedSugarG
        case .sodium: sodiumMg
        case .saturatedFat: saturatedFatG
        case .caffeine: caffeineMg
        }
    }

    mutating func setAmount(_ value: Double?, for nutrient: Nutrient) {
        let clean = value.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        switch nutrient {
        case .addedSugar: addedSugarG = clean
        case .sodium: sodiumMg = clean
        case .saturatedFat: saturatedFatG = clean
        case .caffeine: caffeineMg = clean
        }
    }

    /// Stated mg per serving for an additive reference id, if the label printed one.
    func statedMg(forAdditive id: String) -> Double? {
        statedAdditives.first { $0.additiveID == id }?.mgPerServing
    }
}

/// An additive amount the label actually printed, e.g. "Caffeine-free. Aspartame 180 mg per can".
struct StatedAdditiveAmount: Codable, Equatable, Hashable, Sendable {
    /// Reference id in additive_limits.json (e.g. "aspartame"), or the printed name if unmatched.
    var additiveID: String
    var mgPerServing: Double

    init(additiveID: String, mgPerServing: Double) {
        self.additiveID = additiveID
        self.mgPerServing = mgPerServing
    }

    enum CodingKeys: String, CodingKey { case additiveID = "additive", mgPerServing }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = (try? c.decode(String.self, forKey: .additiveID))?.trimmed.lowercased() ?? ""
        let mg: Double?
        if let value = try? c.decode(Double.self, forKey: .mgPerServing) {
            mg = value.isFinite && value >= 0 ? value : nil
        } else if let raw = try? c.decode(String.self, forKey: .mgPerServing) {
            mg = NutrientAmountParser.amount(raw, in: .mg)
        } else {
            mg = nil
        }
        guard !id.isEmpty, let mg else {
            throw DecodingError.dataCorruptedError(forKey: .additiveID, in: c, debugDescription: "Need a name and an amount")
        }
        additiveID = id
        mgPerServing = mg
    }
}

/// The nutrients we total. Each has a fixed display unit.
enum Nutrient: String, CaseIterable, Identifiable, Sendable {
    case addedSugar
    case sodium
    case saturatedFat
    case caffeine

    var id: String { rawValue }

    var title: String {
        switch self {
        case .addedSugar: "Added sugar"
        case .sodium: "Sodium"
        case .saturatedFat: "Saturated fat"
        case .caffeine: "Caffeine"
        }
    }

    var unit: MassUnit {
        switch self {
        case .addedSugar, .saturatedFat: .g
        case .sodium, .caffeine: .mg
        }
    }
}

// MARK: - Units

enum MassUnit: String, CaseIterable, Sendable {
    case mcg
    case mg
    case g

    /// Size of one unit in milligrams.
    var milligrams: Double {
        switch self {
        case .mcg: 0.001
        case .mg: 1
        case .g: 1000
        }
    }

    var symbol: String { rawValue }

    /// Spoken name for VoiceOver.
    var spokenName: String {
        switch self {
        case .mcg: "micrograms"
        case .mg: "milligrams"
        case .g: "grams"
        }
    }

    static func convert(_ value: Double, from: MassUnit, to: MassUnit) -> Double {
        value * from.milligrams / to.milligrams
    }

    init?(symbol raw: String) {
        switch raw.trimmed.lowercased() {
        case "mcg", "µg", "μg", "ug": self = .mcg
        case "mg", "milligram", "milligrams": self = .mg
        case "g", "gram", "grams", "gr": self = .g
        default: return nil
        }
    }
}

enum BodyWeightUnit: String, CaseIterable, Identifiable, Sendable {
    case kg
    case lb

    var id: String { rawValue }

    static let kilogramsPerPound = 0.45359237

    func kilograms(_ value: Double) -> Double {
        switch self {
        case .kg: value
        case .lb: value * Self.kilogramsPerPound
        }
    }

    func fromKilograms(_ kg: Double) -> Double {
        switch self {
        case .kg: kg
        case .lb: kg / Self.kilogramsPerPound
        }
    }
}

/// Reads printed amounts like "140 mg", "1,5 g", "2,300mg", "<1 g". Never guesses.
enum NutrientAmountParser {
    /// Parses a number. A comma followed by exactly three digits is a thousands separator; otherwise it's a decimal.
    static func number(_ raw: String) -> Double? {
        let text = raw.trimmed
        guard !text.isEmpty else { return nil }
        var cleaned = ""
        let chars = Array(text)
        for (i, ch) in chars.enumerated() {
            if ch.isNumber, ch.isASCII { cleaned.append(ch); continue }
            if ch == "." { cleaned.append("."); continue }
            if ch == "," {
                let rest = chars[(i + 1)...].prefix { $0.isNumber && $0.isASCII }
                let afterRest = i + 1 + rest.count
                let endsThere = afterRest >= chars.count || !(chars[afterRest].isNumber && chars[afterRest].isASCII)
                if rest.count == 3 && endsThere && !cleaned.contains(".") { continue }
                cleaned.append(".")
                continue
            }
            return nil
        }
        guard let value = Double(cleaned), value.isFinite, value >= 0 else { return nil }
        return value
    }

    /// Parses a printed calorie count: "190", "190 kcal", "190 Cal", "190 calories". "<5" and the like are unknown.
    static func calories(_ raw: String) -> Double? {
        var text = raw.trimmed.lowercased()
        guard !text.isEmpty, !text.contains("<"), !text.contains(">") else { return nil }
        for suffix in ["kcal", "calories", "calorie", "cal"] where text.hasSuffix(suffix) {
            text = String(text.dropLast(suffix.count)).trimmed
            break
        }
        return number(text)
    }

    /// Parses "140 mg" into the target unit. With no unit printed, the number is taken as already in `target`.
    /// `target == nil` means a plain count (servings). "<1 g" and similar are unknown, not guessed.
    static func amount(_ raw: String, in target: MassUnit?) -> Double? {
        let text = raw.trimmed.lowercased()
        guard !text.isEmpty, !text.contains("<"), !text.contains(">") else { return nil }
        var text2 = text
        for prefix in ["about ", "approx. ", "approx ", "~"] where text2.hasPrefix(prefix) {
            text2 = String(text2.dropFirst(prefix.count))
        }
        let numberPart = text2.prefix { $0.isNumber || $0 == "." || $0 == "," }
        guard let value = number(String(numberPart)) else { return nil }
        let unitPart = String(text2.dropFirst(numberPart.count)).trimmed
        guard let target else { return unitPart.isEmpty || unitPart.hasPrefix("serving") ? value : nil }
        if unitPart.isEmpty { return value }
        guard let unit = MassUnit(symbol: unitPart) else { return nil }
        return MassUnit.convert(value, from: unit, to: target)
    }
}
