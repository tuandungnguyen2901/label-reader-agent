import SwiftUI

/// Today's calories, added sugar, and sodium against general daily references, in plain numbers.
struct TodayGlance: Equatable, Sendable {
    struct Tile: Equatable, Sendable, Identifiable {
        var id: String
        var title: String
        /// Nil when servings were logged today but none of their labels printed this number.
        var amount: Double?
        var reference: Double?
        /// "cal", "g", "mg".
        var unitSymbol: String
        var unitSpoken: String

        var fraction: Double? {
            guard let amount, let reference, reference > 0 else { return nil }
            return amount / reference
        }

        /// "350" / "12 g".
        var valueText: String {
            guard let amount else { return "Not on labels" }
            let number = AmountFormat.number(amount.rounded(toPlaces: id == "calories" ? 0 : 1))
            return id == "calories" ? number : "\(number) \(unitSymbol)"
        }

        /// "of 2,000 cal".
        var referenceText: String? {
            guard amount != nil, let reference else { return nil }
            return "of \(AmountFormat.number(reference)) \(unitSymbol)"
        }

        var spokenValue: String {
            guard let amount else { return "Not on the labels you logged" }
            let number = AmountFormat.number(amount.rounded(toPlaces: id == "calories" ? 0 : 1))
            guard let reference else { return "\(number) \(unitSpoken)" }
            return "\(number) of \(AmountFormat.number(reference)) \(unitSpoken)"
        }
    }

    var tiles: [Tile]
    /// True when nothing was logged today.
    var isEmpty: Bool

    static func make(_ entries: [ServingEntry], now: Date, limits: ReferenceLimits, calendar: Calendar = .current) -> TodayGlance {
        let today = PurchaseTotals.entries(in: .today, entries, now: now, calendar: calendar)
        let calories = PurchaseTotals.calorieTotal(entries, period: .today, now: now, calendar: calendar)
        let nutrients = PurchaseTotals.nutrientTotals(entries, period: .today, now: now, calendar: calendar, limits: limits)
        let empty = today.isEmpty
        var tiles = [Tile(
            id: "calories", title: "Calories",
            amount: empty ? 0 : (calories.hasData ? calories.amount : nil),
            reference: calories.reference, unitSymbol: "cal", unitSpoken: "calories"
        )]
        for nutrient in [Nutrient.addedSugar, .sodium] {
            guard let total = nutrients.first(where: { $0.nutrient == nutrient }) else { continue }
            tiles.append(Tile(
                id: nutrient.rawValue, title: nutrient.title,
                amount: empty ? 0 : (total.hasData ? total.amount : nil),
                reference: total.reference, unitSymbol: nutrient.unit.symbol, unitSpoken: nutrient.unit.spokenName
            ))
        }
        return TodayGlance(tiles: tiles, isEmpty: empty)
    }
}

private extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let factor = pow(10, Double(places))
        return (self * factor).rounded() / factor
    }
}

/// "Today at a glance": three small tiles. Stacks at large text sizes. Numbers carry the meaning; bars are a cue.
struct TodayAtAGlanceView: View {
    let glance: TodayGlance
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Today at a glance")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            // Three across while every tile's words fit on their lines ("Added sugar", "of 2,300 mg");
            // stacked once they'd break, and always at the largest sizes.
            if dynamicTypeSize >= .xxLarge {
                VStack(alignment: .leading, spacing: 8) { tiles(fixed: false) }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 8) { tiles(fixed: true) }
                    VStack(alignment: .leading, spacing: 8) { tiles(fixed: false) }
                }
            }
            if glance.isEmpty {
                Text(TextWrap.withoutOrphan("Nothing logged today. Tap \u{201C}I ate some\u{201D} below after you eat."))
                    .font(.subheadline)
                    .foregroundStyle(Color.mutedText)
                    .accessibilityIdentifier("purchased.glance.none")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("purchased.glance")
    }

    private func tiles(fixed: Bool) -> some View {
        ForEach(glance.tiles) { tile in
            tileView(tile, fixed: fixed)
        }
    }

    /// `fixed`: each line keeps its natural width, so a row of tiles that doesn't fit is noticed and stacked.
    private func tileView(_ tile: TodayGlance.Tile, fixed: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tile.title)
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: fixed, vertical: false)
            Text(TextWrap.keepingNumbersWithUnits(tile.valueText))
                .font(tile.amount == nil ? .subheadline : .title3.weight(.bold))
                .foregroundStyle(tile.amount == nil ? Color.mutedText : Color.primary)
                .fixedSize(horizontal: fixed && tile.amount != nil, vertical: false)
            if let reference = tile.referenceText {
                Text(TextWrap.keepingNumbersWithUnits(reference))
                    .font(.footnote)
                    .foregroundStyle(Color.mutedText)
                    .fixedSize(horizontal: fixed, vertical: false)
            }
            if let fraction = tile.fraction {
                AmountBar(fraction: fraction)
                    .padding(.top, 2)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(tile.title) today")
        .accessibilityValue(tile.spokenValue)
        .accessibilityIdentifier("purchased.glance.\(tile.id)")
    }
}

/// Said once: totals only use numbers printed on labels.
struct LabelNumbersInfoRow: View {
    var body: some View {
        Label {
            Text(TextWrap.withoutOrphan("Totals only count numbers printed on labels. If a label leaves a number out, it isn't guessed."))
        } icon: {
            Image(systemName: "info.circle")
        }
        .font(.footnote)
        .foregroundStyle(Color.mutedText)
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("purchased.info")
    }
}
