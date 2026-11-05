import Foundation

/// Offline explainer for tests, previews, demo mode, and UI tests.
///
/// It is deterministic: the same text always gives the same result. It splits the label into ingredients
/// in label order, fills in cards from a small fixture table, and gives a generic card to anything it doesn't know.
struct MockExplainer: LabelExplainer {
    /// Optional delay so loading states can be seen and tested.
    var delay: Duration = .zero
    /// If set, every call throws this error.
    var failure: ExplainerError?

    init(delay: Duration = .zero, failure: ExplainerError? = nil) {
        self.delay = delay
        self.failure = failure
    }

    func explain(_ request: ExplainRequest) async throws -> LabelAnalysis {
        if delay > .zero { try await Task.sleep(for: delay) }
        try Task.checkCancellation()
        if let failure { throw failure }
        let request = request.normalized
        guard !request.labelText.isEmpty else { throw ExplainerError.emptyLabel }
        let names = Self.splitIngredients(request.labelText)
        guard !names.isEmpty else { throw ExplainerError.emptyLabel }
        var result = Self.analysis(for: names, avoiding: request.avoiding)
        result.nutrition = MockNutrition.extract(from: request.labelText)
        return result
    }

    // MARK: - Building the result

    static func analysis(for names: [String], avoiding: [String]) -> LabelAnalysis {
        var allergens: [String] = []
        let ingredients: [Ingredient] = names.enumerated().map { index, name in
            let fixture = MockFixtures.match(name)
            if let allergen = fixture?.allergen, !allergens.contains(allergen) { allergens.append(allergen) }
            var card = fixture?.card(position: index, name: name) ?? MockFixtures.generic(position: index, name: name)
            if avoids(avoiding, name: name, allergen: fixture?.allergen, tags: fixture?.tags ?? []) {
                card.flag = .watch
                card.flagNote = "You said you're avoiding this."
            }
            return card
        }

        let watch = ingredients.filter { $0.flag == .watch }.count
        let notes = ingredients.filter { $0.flag == .note }.count
        let verdict: Verdict = watch > 0 ? .caution : (notes > 0 ? .okay : .good)
        let first = ingredients.first?.name ?? "this"
        let headline: String
        switch verdict {
        case .good: headline = "Simple stuff, mostly \(first.lowercased())"
        case .okay: headline = "Mostly \(first.lowercased()), a few extras"
        case .caution: headline = "Mostly \(first.lowercased()), some to watch"
        }
        let worth = watch + notes
        let summary = "\(ingredients.count) \(ingredients.count == 1 ? "ingredient" : "ingredients"), "
            + "listed from most to least. "
            + (worth == 0 ? "Nothing here stands out." : "\(worth) worth knowing about.")
        return LabelAnalysis(
            headline: headline,
            summary: summary,
            verdict: verdict,
            allergens: allergens,
            ingredients: ingredients
        )
    }

    /// Simple, local avoid-list matching for the mock only.
    static func avoids(_ avoiding: [String], name: String, allergen: String?, tags: Set<String>) -> Bool {
        let lowerName = name.lowercased()
        for raw in avoiding {
            let term = raw.lowercased()
            if let allergen, term.contains(allergen) || allergen.contains(term) { return true }
            if lowerName.contains(term) { return true }
            if term.contains("vegan"), tags.contains("animal") { return true }
            if term.contains("sugar"), tags.contains("sugar") { return true }
            if term.contains("peanut"), allergen == "peanuts" { return true }
        }
        return false
    }

    // MARK: - Splitting label text

    /// Splits "Ingredients: a, b (c, d), e." into ["a", "b (c, d)", "e"]. Commas inside brackets stay put.
    static func splitIngredients(_ text: String) -> [String] {
        var body = text.replacingOccurrences(of: "\n", with: " ")
        if let range = body.range(of: "ingredients:", options: .caseInsensitive) {
            body = String(body[range.upperBound...])
        }
        // Stop at "Contains:" allergen statements and the Nutrition Facts section. They're not ingredients.
        for marker in ["contains:", "may contain", "nutrition facts"] {
            if let range = body.range(of: marker, options: .caseInsensitive) {
                body = String(body[..<range.lowerBound])
            }
        }
        var parts: [String] = []
        var current = ""
        var depth = 0
        for ch in body {
            switch ch {
            case "(", "[": depth += 1; current.append(ch)
            case ")", "]": depth = max(0, depth - 1); current.append(ch)
            case ",", ";":
                guard depth == 0 else { current.append(ch); continue }
                parts.append(current)
                current = ""
            default: current.append(ch)
            }
        }
        parts.append(current)
        return parts
            .map { $0.trimmed.trimmingCharacters(in: CharacterSet(charactersIn: ".*").union(.whitespaces)) }
            .filter { !$0.isEmpty }
    }
}

// MARK: - Fixtures

enum MockFixtures {
    struct Entry {
        var keywords: [String]
        var descriptor: String
        var whatItDoes: String
        var inYourBody: String
        var needIt: Bool
        var needItWhy: String
        var flag: IngredientFlag
        var flagNote: String?
        var allergen: String?
        var tags: Set<String> = []

        func card(position: Int, name: String) -> Ingredient {
            Ingredient(
                position: position,
                name: name,
                descriptor: descriptor,
                whatItDoes: whatItDoes,
                inYourBody: inYourBody,
                needIt: needIt,
                needItWhy: needItWhy,
                flag: flag,
                flagNote: flagNote
            )
        }
    }

    /// First match wins, so more specific keywords come first.
    static let entries: [Entry] = [
        Entry(keywords: ["peanut"], descriptor: "legume", whatItDoes: "Main flavor and protein",
              inYourBody: "Protein and healthy fats. A serious allergen for some.",
              needIt: true, needItWhy: "It's the actual food", flag: .note,
              flagNote: "Peanut allergen.", allergen: "peanuts"),
        Entry(keywords: ["high fructose corn syrup", "corn syrup", "glucose syrup"], descriptor: "sweetener",
              whatItDoes: "Sweetens and keeps it soft",
              inYourBody: "Quick sugar. Counts toward added sugar.",
              needIt: false, needItWhy: "Taste and texture only", flag: .note,
              flagNote: "Added sugar.", tags: ["sugar"]),
        Entry(keywords: ["aspartame", "sucralose", "acesulfame", "saccharin"], descriptor: "sweetener",
              whatItDoes: "Sweet taste, no calories",
              inYourBody: "Passes through with no calories. Nothing you'll notice.",
              needIt: false, needItWhy: "Taste only", flag: .note,
              flagNote: "Low-calorie sweetener."),
        Entry(keywords: ["sugar", "dextrose", "sucrose", "honey"], descriptor: "sweetener",
              whatItDoes: "Makes it sweet",
              inYourBody: "Quick energy. Counts toward your daily added sugar.",
              needIt: false, needItWhy: "Taste only", flag: .note,
              flagNote: "Added sugar.", tags: ["sugar"]),
        Entry(keywords: ["sodium nitrite", "nitrite"], descriptor: "preservative",
              whatItDoes: "Keeps meat pink and safe",
              inYourBody: "Stops germs. Experts suggest keeping cured meat modest.",
              needIt: false, needItWhy: "Shelf life and color", flag: .watch,
              flagNote: "Cured-meat preservative."),
        Entry(keywords: ["red 40", "yellow 5", "yellow 6", "blue 1"], descriptor: "color",
              whatItDoes: "Adds bright color",
              inYourBody: "Nothing you'll notice. Some kids may react.",
              needIt: false, needItWhy: "Looks only", flag: .watch,
              flagNote: "Artificial color."),
        Entry(keywords: ["bht", "bha", "tbhq"], descriptor: "preservative",
              whatItDoes: "Keeps fats from going stale",
              inYourBody: "Nothing you'll notice at these amounts.",
              needIt: false, needItWhy: "Shelf life, not nutrition", flag: .watch,
              flagNote: "Some people prefer to avoid it."),
        Entry(keywords: ["palm oil", "hydrogenated"], descriptor: "fat",
              whatItDoes: "Adds richness, stays solid",
              inYourBody: "Mostly saturated fat.",
              needIt: false, needItWhy: "Texture, not nutrition", flag: .note,
              flagNote: "High in saturated fat."),
        Entry(keywords: ["milk", "whey", "casein", "cheese"], descriptor: "dairy",
              whatItDoes: "Creaminess and protein",
              inYourBody: "Protein and calcium. Some people can't digest lactose.",
              needIt: true, needItWhy: "Part of the recipe", flag: .ok,
              allergen: "milk", tags: ["animal"]),
        Entry(keywords: ["egg"], descriptor: "binder", whatItDoes: "Holds it together",
              inYourBody: "Protein. A common allergen.",
              needIt: true, needItWhy: "Part of the recipe", flag: .ok,
              allergen: "eggs", tags: ["animal"]),
        Entry(keywords: ["gelatin"], descriptor: "gelling agent", whatItDoes: "Makes it chewy",
              inYourBody: "Protein from animal parts. Nothing you'll notice.",
              needIt: false, needItWhy: "Texture only", flag: .ok, tags: ["animal"]),
        Entry(keywords: ["wheat"], descriptor: "grain", whatItDoes: "Gives structure",
              inYourBody: "Carbs for energy. Contains gluten.",
              needIt: true, needItWhy: "It's the base", flag: .ok, allergen: "wheat"),
        Entry(keywords: ["soy lecithin", "soy"], descriptor: "emulsifier", whatItDoes: "Keeps oil and water mixed",
              inYourBody: "Tiny amount. Nothing you'll notice.",
              needIt: false, needItWhy: "Smooth texture only", flag: .ok, allergen: "soy"),
        Entry(keywords: ["sesame"], descriptor: "seed", whatItDoes: "Nutty flavor",
              inYourBody: "Healthy fats. A common allergen.",
              needIt: true, needItWhy: "Part of the recipe", flag: .ok, allergen: "sesame"),
        Entry(keywords: ["oat"], descriptor: "whole grain", whatItDoes: "Main grain, gives fiber",
              inYourBody: "Slow energy and fiber that keeps you full.",
              needIt: true, needItWhy: "It's the actual food", flag: .ok),
        Entry(keywords: ["salt"], descriptor: "seasoning", whatItDoes: "Adds flavor",
              inYourBody: "Sodium. Fine in small amounts.",
              needIt: true, needItWhy: "Flavor and balance", flag: .ok),
        Entry(keywords: ["water"], descriptor: "base", whatItDoes: "Liquid base",
              inYourBody: "Just water.",
              needIt: true, needItWhy: "Part of the recipe", flag: .ok),
        Entry(keywords: ["citric acid"], descriptor: "acid", whatItDoes: "Adds tang, keeps it fresh",
              inYourBody: "Same acid as in lemons. Nothing you'll notice.",
              needIt: false, needItWhy: "Flavor and shelf life", flag: .ok),
        Entry(keywords: ["natural flavor", "artificial flavor", "flavour", "flavor"], descriptor: "flavoring",
              whatItDoes: "Adds or boosts taste",
              inYourBody: "Tiny amounts. Nothing you'll notice.",
              needIt: false, needItWhy: "Taste only", flag: .ok),
    ]

    static func match(_ name: String) -> Entry? {
        let lower = name.lowercased()
        return entries.first { entry in entry.keywords.contains { lower.contains($0) } }
    }

    static func generic(position: Int, name: String) -> Ingredient {
        Ingredient(
            position: position,
            name: name,
            descriptor: "ingredient",
            whatItDoes: "Part of the recipe",
            inYourBody: "Nothing you'll notice.",
            needIt: true,
            needItWhy: "Part of the recipe",
            flag: .ok
        )
    }
}

// MARK: - Nutrition facts

/// Reads nutrition numbers that are actually printed in the text, the way the real explainer is asked to.
/// Nothing is estimated: a nutrient that isn't written with a number stays nil.
///
/// Example: "Nutrition: servings per pack 4, serving size 1 bar (40 g), added sugars 10 g, sodium 200 mg.
/// Ingredients: oats, sugar"
enum MockNutrition {
    static func extract(from text: String, limits: ReferenceLimits = .bundled) -> NutritionFacts? {
        let amount = #"([0-9][0-9.,]*)\s*(mcg|µg|mg|g)\b"#
        // Same-line space only, so a number from the next line is never taken.
        let gap = #"[^\S\n]*"#
        var facts = NutritionFacts()
        // "8 servings per container" (US labels) or "servings per pack: 4".
        let servings = firstMatch(#"(?:about[^\S\n]+)?([0-9]+(?:[.,][0-9]+)?)[^\S\n]+servings?[^\S\n]+per[^\S\n]+(?:pack|package|container)\b"#, in: text)
            ?? firstMatch(#"servings?[^\S\n]+per[^\S\n]+(?:pack|package|container)"# + gap + ":?" + gap + #"(?:about"# + gap + #")?([0-9]+(?:[.,][0-9]+)?)"#, in: text)
        if let raw = servings?.first {
            facts.servingsPerPack = NutrientAmountParser.number(raw).flatMap { $0 > 0 ? $0 : nil }
        }
        if let raw = firstMatch(#"serving\s+size\s*:?\s*([^,;\n]+)"#, in: text)?.first {
            let size = raw.trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "."))
            facts.servingSize = size.isEmpty ? nil : size
        }
        // "Includes 10g Added Sugars" (US labels) is read first. "Total Sugars 12g" never counts as added sugar.
        if let groups = firstMatch(#"\bincludes?"# + gap + amount + gap + #"(?:of"# + gap + #")?added"# + gap + "sugars?", in: text),
           groups.count == 2 {
            facts.setAmount(NutrientAmountParser.amount(groups[0] + " " + groups[1], in: Nutrient.addedSugar.unit), for: .addedSugar)
        }
        let patterns: [(Nutrient, String)] = [
            (.addedSugar, #"added\s+sugars?\s*:?\s*"# + amount),
            (.sodium, #"sodium\s*:?\s*"# + amount),
            // \b keeps "Unsaturated Fat" / "Polyunsaturated Fat" out.
            (.saturatedFat, #"\bsat(?:urated|\.)?\s*fat\s*:?\s*"# + amount),
            (.caffeine, #"caffeine\s*:?\s*"# + amount),
        ]
        for (nutrient, pattern) in patterns where facts.amount(for: nutrient) == nil {
            guard let groups = firstMatch(pattern, in: text), groups.count == 2 else { continue }
            facts.setAmount(NutrientAmountParser.amount(groups[0] + " " + groups[1], in: nutrient.unit), for: nutrient)
        }
        for limit in limits.additives {
            for alias in limit.aliases {
                let escaped = NSRegularExpression.escapedPattern(for: alias)
                guard let groups = firstMatch(escaped + #"\s*:?\s*"# + amount, in: text), groups.count == 2,
                      let mg = NutrientAmountParser.amount(groups[0] + " " + groups[1], in: .mg) else { continue }
                facts.statedAdditives.append(StatedAdditiveAmount(additiveID: limit.id, mgPerServing: mg))
                break
            }
        }
        return facts.isEmpty ? nil : facts
    }

    /// Capture groups of the first case-insensitive match.
    private static func firstMatch(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range) else { return nil }
        return (1..<match.numberOfRanges).compactMap { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) }
        }
    }
}
