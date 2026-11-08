import Foundation

/// One "I ate some" entry, as plain values, so totals can be computed and tested without SwiftData.
struct ServingEntry: Equatable, Sendable {
    var date: Date
    var servings: Double
    var nutrition: NutritionFacts?
    var additiveIDs: [String]
}

enum TotalsPeriod: String, CaseIterable, Identifiable, Sendable {
    case today
    case week

    var id: String { rawValue }

    /// Calendar days covered, ending today.
    var days: Int {
        switch self {
        case .today: 1
        case .week: 7
        }
    }

    var title: String {
        switch self {
        case .today: "Today"
        case .week: "This week"
        }
    }

    /// From the start of the first day up to the start of tomorrow.
    func interval(now: Date, calendar: Calendar = .current) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -(days - 1), to: today) ?? today
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        return DateInterval(start: start, end: end)
    }
}

/// A nutrient total for a period. Only servings whose label printed a number are added up.
struct NutrientTotal: Equatable, Sendable, Identifiable {
    var nutrient: Nutrient
    /// In `nutrient.unit`.
    var amount: Double
    /// Servings that had a printed number for this nutrient.
    var servingsCounted: Double
    /// Servings eaten in the period whose label had no number for this nutrient (not added; unknown, not 0).
    var servingsUnknown: Double
    /// Daily reference times the days in the period, in `nutrient.unit`. Nil when there is no reference.
    var reference: Double?
    var referenceInfo: ReferenceLimits.DailyReference?

    var id: Nutrient { nutrient }

    /// Share of the reference, e.g. 0.5 for half. Nil without a reference.
    var fraction: Double? {
        guard let reference, reference > 0 else { return nil }
        return amount / reference
    }

    var isOverReference: Bool { (fraction ?? 0) > 1 }
    var hasData: Bool { servingsCounted > 0 }
}

/// Calories eaten in a period. Only servings whose label printed calories are added up.
struct CalorieTotal: Equatable, Sendable {
    var amount: Double
    var servingsCounted: Double
    var servingsUnknown: Double
    /// 2,000 a day times the days in the period.
    var reference: Double

    var fraction: Double { reference > 0 ? amount / reference : 0 }
    var hasData: Bool { servingsCounted > 0 }
}

/// How often an additive showed up, plus a comparison with its ADI only when the label stated the amount.
struct AdditiveCount: Equatable, Sendable, Identifiable {
    var limit: ReferenceLimits.AdditiveLimit
    var servingsThisWeek: Double
    var servingsToday: Double
    /// mg eaten today from servings whose label stated the amount. Nil if no label stated it.
    var statedMgToday: Double?
    /// Servings today that contained it without a stated amount.
    var unstatedServingsToday: Double
    /// ADI for the user's body weight, in mg/day. Nil without a body weight, or when a comparison isn't valid.
    var adiMgForBodyWeight: Double?

    var id: String { limit.id }

    /// Only true when we have a printed amount and a body weight.
    var canCompare: Bool { statedMgToday != nil && adiMgForBodyWeight != nil }
}

enum PurchaseTotals {
    static func entries(in period: TotalsPeriod, _ entries: [ServingEntry], now: Date, calendar: Calendar) -> [ServingEntry] {
        let interval = period.interval(now: now, calendar: calendar)
        return entries.filter { $0.date >= interval.start && $0.date < interval.end && $0.servings > 0 }
    }

    static func nutrientTotals(
        _ entries: [ServingEntry],
        period: TotalsPeriod,
        now: Date = .now,
        calendar: Calendar = .current,
        limits: ReferenceLimits
    ) -> [NutrientTotal] {
        let shown = Self.entries(in: period, entries, now: now, calendar: calendar)
        return Nutrient.allCases.map { nutrient in
            var amount = 0.0
            var counted = 0.0
            var unknown = 0.0
            for entry in shown {
                if let perServing = entry.nutrition?.amount(for: nutrient) {
                    amount += perServing * entry.servings
                    counted += entry.servings
                } else {
                    unknown += entry.servings
                }
            }
            let info = limits.reference(for: nutrient)
            let daily = info?.amount(in: nutrient.unit)
            return NutrientTotal(
                nutrient: nutrient,
                amount: amount,
                servingsCounted: counted,
                servingsUnknown: unknown,
                reference: daily.map { $0 * Double(period.days) },
                referenceInfo: daily == nil ? nil : info
            )
        }
    }

    static func calorieTotal(
        _ entries: [ServingEntry],
        period: TotalsPeriod,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> CalorieTotal {
        var total = CalorieTotal(amount: 0, servingsCounted: 0, servingsUnknown: 0,
                                 reference: CalorieGuide.dailyReference * Double(period.days))
        for entry in Self.entries(in: period, entries, now: now, calendar: calendar) {
            if let perServing = entry.nutrition?.calories {
                total.amount += perServing * entry.servings
                total.servingsCounted += entry.servings
            } else {
                total.servingsUnknown += entry.servings
            }
        }
        return total
    }

    /// Additives seen this week, in reference-table order. Additives not eaten this week are left out.
    static func additiveCounts(
        _ entries: [ServingEntry],
        now: Date = .now,
        calendar: Calendar = .current,
        limits: ReferenceLimits,
        bodyWeightKg: Double?
    ) -> [AdditiveCount] {
        let week = Self.entries(in: .week, entries, now: now, calendar: calendar)
        let today = Self.entries(in: .today, entries, now: now, calendar: calendar)
        let weight = bodyWeightKg.flatMap { $0 > 0 && $0.isFinite ? $0 : nil }
        return limits.additives.compactMap { limit in
            let weekServings = week.filter { $0.additiveIDs.contains(limit.id) }.reduce(0) { $0 + $1.servings }
            guard weekServings > 0 else { return nil }
            var stated: Double?
            var unstated = 0.0
            var todayServings = 0.0
            for entry in today where entry.additiveIDs.contains(limit.id) {
                todayServings += entry.servings
                if let mg = entry.nutrition?.statedMg(forAdditive: limit.id) {
                    stated = (stated ?? 0) + mg * entry.servings
                } else {
                    unstated += entry.servings
                }
            }
            let adi = (limit.compareStatedAmounts && stated != nil) ? weight.map { $0 * limit.adiMgPerKgBodyWeight } : nil
            return AdditiveCount(
                limit: limit,
                servingsThisWeek: weekServings,
                servingsToday: todayServings,
                statedMgToday: limit.compareStatedAmounts ? stated : nil,
                unstatedServingsToday: unstated,
                adiMgForBodyWeight: adi
            )
        }
    }
}

// MARK: - Formatting

enum AmountFormat {
    /// "2,300", "1.5", "0.25". At most two decimals, no trailing zeros.
    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)))
    }

    /// For text fields: no thousands separator, so it reads back exactly.
    static func editable(_ value: Double) -> String {
        value.formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
    }

    static func amount(_ value: Double, _ unit: MassUnit) -> String {
        "\(number(value)) \(unit.symbol)"
    }

    static func spoken(_ value: Double, _ unit: MassUnit) -> String {
        "\(number(value)) \(unit.spokenName)"
    }

    static func servings(_ value: Double) -> String {
        "\(number(value)) \(value == 1 ? "serving" : "servings")"
    }
}
