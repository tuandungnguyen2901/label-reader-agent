import Foundation

/// Everyday names for label ingredients: "Red 40" → "Food dye", "natural flavors" → "Flavoring".
///
/// Used when the explainer didn't send a `simpleName` (sample answers, older saved scans). Keyword match on the
/// ingredient name, then its descriptor. First match wins, so specific keywords come first.
enum SimpleTerms {
    private static let table: [(keywords: [String], term: String)] = [
        (["maltodextrin"], "Starch filler"),
        (["ascorbic acid", "vitamin", "niacin", "thiamin", "riboflavin", "folic acid", "reduced iron",
          "zinc oxide", "pyridoxine", "cyanocobalamin", "tocopherol", "fortified"], "Added vitamin"),
        (["monosodium glutamate", "msg", "yeast extract", "disodium inosinate", "disodium guanylate",
          "hydrolyzed"], "Flavor booster"),
        (["red 40", "red 3", "yellow 5", "yellow 6", "blue 1", "blue 2", "green 3", "caramel color",
          "annatto", "titanium dioxide", "beta carotene", "paprika extract", "turmeric extract", " lake",
          "color", "colour", "dye"], "Food dye"),
        (["aspartame", "sucralose", "acesulfame", "saccharin", "stevia", "rebaudioside", "erythritol",
          "sorbitol", "xylitol", "maltitol", "monk fruit"], "No-sugar sweetener"),
        (["corn syrup", "fructose", "dextrose", "sucrose", "glucose", "maltose", "cane", "honey", "molasses",
          "syrup", "sugar", "sweetener"], "Sugar"),
        (["benzoate", "sorbate", "nitrite", "nitrate", "bht", "bha", "tbhq", "sulfite", "propionate",
          "edta", "natamycin", "nisin", "preservative"], "Preservative"),
        (["lecithin", "diglyceride", "polysorbate", "stearoyl", "emulsifier"], "Keeps it smooth"),
        (["xanthan", "guar", "gum", "carrageenan", "pectin", "cellulose", "agar", "gelatin", "modified",
          "starch", "thickener", "gelling"], "Thickener"),
        (["baking soda", "bicarbonate", "leavening", "phosphate", "baking powder"], "Rising agent"),
        (["citric acid", "malic acid", "lactic acid", "phosphoric acid", "acetic acid", "vinegar", "acid"],
         "Sour taste"),
        (["vanillin", "flavor", "flavour", "flavoring", "extract", "spice"], "Flavoring"),
        (["hydrogenated", "shortening", "oil", "butter", "lard", "fat"], "Fat / oil"),
        (["salt", "sodium chloride"], "Salt"),
        (["whey", "casein", "milk", "cream", "cheese", "dairy"], "Dairy"),
        (["protein isolate", "protein concentrate", "protein"], "Protein"),
        (["flour", "wheat", "oat", "rice", "corn", "grain"], "Grain"),
        (["water"], "Water"),
    ]

    /// The everyday term, or nil if nothing matched.
    static func everyday(name: String, descriptor: String = "") -> String? {
        let haystacks = [" " + name.lowercased() + " ", " " + descriptor.lowercased() + " "]
        for hay in haystacks {
            for row in table where row.keywords.contains(where: { matches($0, in: hay) }) {
                return row.term
            }
        }
        return nil
    }

    /// A stock plain line per everyday term, for cards with no `plain` and no `whatItDoes` (sample answers,
    /// older saved scans). Kept general on purpose: only what the term itself says is true.
    private static let lines: [String: String] = [
        "Starch filler": "A starch powder that thickens it",
        "Added vitamin": "A vitamin or mineral added for nutrition",
        "Flavor booster": "Makes the taste stronger",
        "Food dye": "Food dye, only for color",
        "No-sugar sweetener": "Sweet taste without the sugar",
        "Sugar": "A kind of sugar; makes it sweet",
        "Preservative": "Keeps it fresh for longer",
        "Keeps it smooth": "Keeps the mix smooth and even",
        "Thickener": "Makes it thicker",
        "Rising agent": "Helps the dough rise",
        "Sour taste": "Adds a tangy, sour taste",
        "Flavoring": "Adds or boosts the flavor",
        "Fat / oil": "A fat or oil; adds richness",
        "Salt": "Salt, for flavor",
        "Dairy": "Comes from milk",
        "Protein": "Adds protein",
        "Grain": "A grain or flour",
        "Water": "The liquid base",
    ]

    /// The stock plain line for the ingredient's everyday term, or nil if nothing matched.
    static func plainLine(name: String, descriptor: String = "") -> String? {
        everyday(name: name, descriptor: descriptor).flatMap { lines[$0] }
    }

    /// Short keywords ("msg", "bht", "oil", "gum") must be whole words, so "boiled" isn't "oil".
    private static func matches(_ keyword: String, in hay: String) -> Bool {
        guard keyword.count <= 4 else { return hay.contains(keyword) }
        let pattern = "\\b" + NSRegularExpression.escapedPattern(for: keyword.trimmed) + "s?\\b"
        return hay.range(of: pattern, options: .regularExpression) != nil
    }
}
