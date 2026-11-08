import Foundation

/// Turns calories per serving into a friendly nudge: encouraging, never shaming.
///
/// Bands follow the FDA's general guide on the Nutrition Facts label: 40 calories a serving is low,
/// 100 is moderate, 400 or more is high. 2,000 calories a day is the FDA's figure for general advice.
enum CalorieGuide {
    static let dailyReference = 2000.0
    static let sourceLabel = "FDA: 40 is low, 100 moderate, 400+ high per serving; 2,000 a day for general advice"
    static let sourceURL = URL(string: "https://www.fda.gov/food/nutrition-facts-label/how-understand-and-use-nutrition-facts-label")!

    enum Level: String, Equatable, Sendable {
        /// 40 or less.
        case light
        /// 41-100.
        case moderate
        /// 101-399.
        case filling
        /// 400 or more.
        case hearty
    }

    struct Nudge: Equatable, Sendable {
        var level: Level
        var calories: Double
        /// Short, upbeat call: "Go for it", "Maybe share this one".
        var title: String
        /// One or two plain sentences.
        var message: String
        /// "The whole pack: 3 servings, 570 calories." Nil for single-serving packs or when unknown.
        var packLine: String?
    }

    static func level(perServing calories: Double) -> Level {
        switch calories {
        case ...40: .light
        case ...100: .moderate
        case ..<400: .filling
        default: .hearty
        }
    }

    /// Share of a 2,000-calorie day, rounded to a whole percent.
    static func percentOfDay(_ calories: Double) -> Int {
        Int((calories / dailyReference * 100).rounded())
    }

    /// Nil when the label didn't print calories.
    static func nudge(for facts: NutritionFacts?) -> Nudge? {
        guard let calories = facts?.calories, calories.isFinite, calories >= 0 else { return nil }
        let level = level(perServing: calories)
        let cal = "\(AmountFormat.number(calories)) \(calories == 1 ? "calorie" : "calories") a serving"
        let percent = percentOfDay(calories)
        let title: String
        let message: String
        switch level {
        case .light:
            title = "Go for it"
            message = "Just \(cal). A light pick."
        case .moderate:
            title = "Good pick"
            message = "\(cal.prefix(1).uppercased() + cal.dropFirst()). Easy to fit into your day."
        case .filling:
            title = "Enjoy a serving"
            message = "\(cal.prefix(1).uppercased() + cal.dropFirst()), about \(percent)% of a 2,000-calorie day. One serving goes a long way."
        case .hearty:
            title = "Maybe share this one"
            message = "\(cal.prefix(1).uppercased() + cal.dropFirst()), about \(percent)% of a day. Great as a meal; as a snack, try half."
        }
        var packLine: String?
        if let servings = facts?.servingsPerPack, servings > 1 {
            let total = calories * servings
            packLine = "The whole pack: \(AmountFormat.number(servings)) servings, \(AmountFormat.number(total.rounded())) calories."
        }
        return Nudge(level: level, calories: calories, title: title, message: message, packLine: packLine)
    }
}
