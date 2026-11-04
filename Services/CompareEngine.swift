import Foundation

/// One product in a comparison.
struct CompareProduct: Equatable, Sendable {
    var name: String
    var analysis: LabelAnalysis
    /// Typed by the user. Nil when no price was entered.
    var price: ProductPrice?

    init(name: String, analysis: LabelAnalysis, price: ProductPrice? = nil) {
        self.name = name
        self.analysis = analysis
        self.price = price
    }
}

enum CompareSide: String, CaseIterable, Sendable {
    case first, second

    var other: CompareSide { self == .first ? .second : .first }
}

/// Which rule decided the answer. Reasons always come from this rule.
enum CompareRule: Equatable, Sendable {
    case avoided
    case bothAvoided
    case verdict
    case watchFlags
    case noteFlags
    case needItNo
    case cheaper
    case tie
}

/// The facts shown under one product.
struct CompareSideSummary: Equatable, Sendable {
    var name: String
    var verdict: Verdict
    var allergens: [String]
    /// Allergens or ingredients that match the "I'm avoiding..." list, in label order.
    var avoidedMatches: [String]
    var watchCount: Int
    var noteCount: Int
    var needItNoCount: Int
    /// Ingredient names found only in this product, in label order.
    var onlyHere: [String]
    /// Nil when no valid price was entered.
    var unitPrice: Double?
    var unitPriceLabel: String?
}

enum PriceVerdict: String, Equatable, Sendable {
    case worthIt, notWorthIt, tossUp

    var title: String {
        switch self {
        case .worthIt: "Worth it"
        case .notWorthIt: "Not worth it"
        case .tossUp: "Toss-up"
        }
    }
}

/// How the two prices compare.
enum PriceComparison: Equatable, Sendable {
    /// One or both products have no valid price.
    case missing
    /// Weight vs volume (or count). Can't be compared on price.
    case mismatchedUnits
    /// Same unit price (within half a percent).
    case same(unitLabel: String)
    /// `pricier` costs `percentMore`% more per unit. `verdict`/`why` go on the pricier product.
    case differs(pricier: CompareSide, percentMore: Int, unitLabel: String, verdict: PriceVerdict, why: String)

    /// One-line text for the UI and Read aloud.
    var message: String? {
        switch self {
        case .missing: nil
        case .mismatchedUnits: "Different units, so they can't be compared on price."
        case .same(let unit): "Same price \(unit)."
        case .differs: nil
        }
    }
}

struct CompareResult: Equatable, Sendable {
    /// Nil means no single better pick ("About the same" or "Neither fits...").
    var winner: CompareSide?
    var rule: CompareRule
    /// "Better pick: <name>", "About the same", or "Neither fits what you're avoiding."
    var answer: String
    /// Up to 3 short reasons, max 8 words each.
    var reasons: [String]
    var first: CompareSideSummary
    var second: CompareSideSummary
    var price: PriceComparison

    func summary(for side: CompareSide) -> CompareSideSummary { side == .first ? first : second }

    /// Answer, reasons, then the price line. Used by Read aloud and VoiceOver.
    var spokenText: String {
        var parts = [answer.hasSuffix(".") ? answer : answer + "."]
        parts += reasons.map { $0.hasSuffix(".") ? $0 : $0 + "." }
        switch price {
        case .differs(let pricier, _, _, let verdict, let why):
            parts.append("\(summary(for: pricier).name): \(verdict.title). \(why)")
        default:
            if let message = price.message { parts.append(message) }
        }
        return parts.joined(separator: " ")
    }
}

/// Deterministic "Which one?" comparison. No network, no guessing.
///
/// Rules, in order:
/// 1. Anything the user avoids → the other one wins. Both have one → "Neither fits what you're avoiding."
/// 2. Better verdict wins (good > okay > caution).
/// 3. Fewer "watch" flags, then fewer "note" flags, then fewer "Need it? No".
/// 4. Still tied → "About the same", unless prices exist: then the cheaper per unit wins ("Same stuff, cheaper").
/// Price verdict on the pricier product: not the better pick → "Not worth it"; better pick and ≤ 50% more →
/// "Worth it"; better pick and > 50% more → "Toss-up".
enum CompareEngine {
    static let maxReasons = 3
    static let maxReasonWords = 8
    static let maxWhyWords = 12
    /// Above this many percent more per unit, the better pick is only a "Toss-up".
    static let worthItLimitPercent = 50.0
    /// Unit prices closer than this (percent) count as the same price.
    static let samePriceTolerancePercent = 0.5

    static func compare(_ a: CompareProduct, _ b: CompareProduct, avoiding: [String]) -> CompareResult {
        let (nameA, nameB) = displayNames(a.name, b.name)
        let first = sideSummary(a, name: nameA, other: b, avoiding: avoiding)
        let second = sideSummary(b, name: nameB, other: a, avoiding: avoiding)
        let prices = unitPrices(a.price, b.price)

        var (winner, rule, reasons) = decide(first, second)

        // Rule 4: a full tie is broken by the cheaper unit price.
        if rule == .tie, case .comparable(let p) = prices, let cheaper = p.cheaper {
            winner = cheaper
            rule = .cheaper
            reasons = ["Same stuff, cheaper"]
        }

        let answer: String
        switch (winner, rule) {
        case (.some(let side), _): answer = "Better pick: \(side == .first ? nameA : nameB)"
        case (nil, .bothAvoided): answer = "Neither fits what you're avoiding."
        default: answer = "About the same"
        }

        let price = priceComparison(prices: prices, winner: winner, rule: rule)
        return CompareResult(
            winner: winner,
            rule: rule,
            answer: answer,
            reasons: Array(reasons.map { capWords($0, maxReasonWords) }.prefix(maxReasons)),
            first: first,
            second: second,
            price: price
        )
    }

    // MARK: - Rules 1–3

    private static func decide(
        _ a: CompareSideSummary, _ b: CompareSideSummary
    ) -> (CompareSide?, CompareRule, [String]) {
        // 1. Avoid list.
        switch (a.avoidedMatches.isEmpty, b.avoidedMatches.isEmpty) {
        case (false, false): return (nil, .bothAvoided, [])
        case (false, true): return (.second, .avoided, a.avoidedMatches.map(avoidReason))
        case (true, false): return (.first, .avoided, b.avoidedMatches.map(avoidReason))
        case (true, true): break
        }

        // 2. Verdict.
        if a.verdict != b.verdict {
            let (win, lose) = a.verdict < b.verdict ? (a, b) : (b, a)
            let side: CompareSide = a.verdict < b.verdict ? .first : .second
            return (side, .verdict, ["Better verdict (\(win.verdict.rawValue) vs. \(lose.verdict.rawValue))"])
        }

        // 3. Flag counts, one at a time.
        let steps: [(KeyPath<CompareSideSummary, Int>, CompareRule, String)] = [
            (\.watchCount, .watchFlags, "Fewer ingredients to watch"),
            (\.noteCount, .noteFlags, "Fewer ingredients worth a note"),
            (\.needItNoCount, .needItNo, "Fewer ingredients you don't need"),
        ]
        for (key, rule, text) in steps where a[keyPath: key] != b[keyPath: key] {
            let side: CompareSide = a[keyPath: key] < b[keyPath: key] ? .first : .second
            let (win, lose) = side == .first ? (a, b) : (b, a)
            return (side, rule, ["\(text) (\(win[keyPath: key]) vs. \(lose[keyPath: key]))"])
        }

        return (nil, .tie, ["Same verdict and flag counts"])
    }

    private static func avoidReason(_ match: String) -> String {
        // "No " + up to 5 words + "(you're avoiding)" stays within 8 words.
        let words = match.split(whereSeparator: \.isWhitespace).prefix(5).joined(separator: " ")
        return "No \(words.lowercased()) (you're avoiding)"
    }

    // MARK: - Side facts

    static func sideSummary(
        _ product: CompareProduct, name: String, other: CompareProduct, avoiding: [String]
    ) -> CompareSideSummary {
        let analysis = product.analysis
        let ingredients = analysis.ingredients.sorted { $0.position < $1.position }
        let otherKeys = Set(other.analysis.ingredients.map { ingredientKey($0.name) })
        var seen = Set<String>()
        let onlyHere = ingredients.map(\.name).filter {
            let key = ingredientKey($0)
            return !key.isEmpty && !otherKeys.contains(key) && seen.insert(key).inserted
        }
        return CompareSideSummary(
            name: name,
            verdict: analysis.verdict,
            allergens: analysis.allergens,
            avoidedMatches: avoidedMatches(analysis, avoiding: avoiding),
            watchCount: ingredients.filter { $0.flag == .watch }.count,
            noteCount: ingredients.filter { $0.flag == .note }.count,
            needItNoCount: ingredients.filter { !$0.needIt }.count,
            onlyHere: onlyHere,
            unitPrice: product.price?.unitPrice,
            unitPriceLabel: product.price?.unitPrice == nil ? nil : product.price?.unitPriceLabel
        )
    }

    /// One match per avoid-list entry: the first matching allergen, else the first matching ingredient name.
    static func avoidedMatches(_ analysis: LabelAnalysis, avoiding: [String]) -> [String] {
        let names = analysis.ingredients.sorted { $0.position < $1.position }.map(\.name)
        var result: [String] = []
        for entry in avoiding where !AvoidMatcher.words(entry).isEmpty {
            let hit = analysis.allergens.first { AvoidMatcher.matches($0, avoiding: [entry]) }
                ?? names.first { AvoidMatcher.matches($0, avoiding: [entry]) }
            if let hit, !result.contains(where: { $0.caseInsensitiveCompare(hit) == .orderedSame }) {
                result.append(hit)
            }
        }
        return result
    }

    /// Lowercased words joined by single spaces, so "Sugar." and " sugar" match.
    static func ingredientKey(_ name: String) -> String {
        name.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// Falls back to "First product" / "Second product", and tells identical names apart.
    static func displayNames(_ a: String, _ b: String) -> (String, String) {
        let nameA = a.trimmed.isEmpty ? "First product" : a.trimmed
        let nameB = b.trimmed.isEmpty ? "Second product" : b.trimmed
        if nameA.caseInsensitiveCompare(nameB) == .orderedSame {
            return ("\(nameA) (1st)", "\(nameB) (2nd)")
        }
        return (nameA, nameB)
    }

    // MARK: - Prices

    private struct UnitPrices {
        var first: Double
        var second: Double
        var label: String

        var percentDifference: Double {
            let low = min(first, second)
            return (max(first, second) - low) / low * 100
        }

        var cheaper: CompareSide? {
            guard percentDifference >= CompareEngine.samePriceTolerancePercent else { return nil }
            return first < second ? .first : .second
        }
    }

    private enum PricePair {
        case missing, mismatched, comparable(UnitPrices)
    }

    private static func unitPrices(_ a: ProductPrice?, _ b: ProductPrice?) -> PricePair {
        guard let a, let b, let ua = a.unitPrice, let ub = b.unitPrice else { return .missing }
        guard a.unit.dimension == b.unit.dimension else { return .mismatched }
        return .comparable(UnitPrices(first: ua, second: ub, label: a.unitPriceLabel))
    }

    private static func priceComparison(
        prices: PricePair, winner: CompareSide?, rule: CompareRule
    ) -> PriceComparison {
        let p: UnitPrices
        switch prices {
        case .missing: return .missing
        case .mismatched: return .mismatchedUnits
        case .comparable(let pair): p = pair
        }
        guard let cheaper = p.cheaper else { return .same(unitLabel: p.label) }

        let pricier = cheaper.other
        let percent = p.percentDifference
        let shown = Int(percent.rounded())
        let more = "\(shown)% more \(p.label)"

        let verdict: PriceVerdict
        let why: String
        if winner != pricier {
            verdict = .notWorthIt
            switch rule {
            case .cheaper: why = "Same stuff, \(more)."
            case .bothAvoided: why = "\(more.capitalizedFirst), and neither fits your list."
            default: why = "\(more.capitalizedFirst), and the other is the better pick."
            }
        } else if percent <= worthItLimitPercent + 1e-9 {
            verdict = .worthIt
            why = "Better pick for \(more)."
        } else {
            verdict = .tossUp
            why = "Better pick, but \(more)."
        }
        return .differs(
            pricier: pricier, percentMore: shown, unitLabel: p.label, verdict: verdict, why: capWords(why, maxWhyWords)
        )
    }

    // MARK: - Helpers

    static func capWords(_ text: String, _ limit: Int) -> String {
        let words = text.split(whereSeparator: \.isWhitespace)
        return words.count <= limit ? text : words.prefix(limit).joined(separator: " ")
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
