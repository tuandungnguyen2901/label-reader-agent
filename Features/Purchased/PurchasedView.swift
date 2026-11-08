import SwiftData
import SwiftUI

/// Purchased: what you bought, what you ate, and plain totals against general daily reference values.
struct PurchasedView: View {
    @Query(sort: \PurchasedItem.addedAt, order: .reverse) private var items: [PurchasedItem]
    /// Queried too, so every total updates as soon as a serving is logged or changed.
    @Query private var logs: [ServingLog]
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var period: TotalsPeriod = .today
    @State private var undo = PurchasedUndo()
    @State private var ateItem: PurchasedItem?
    /// Bumped on every logged serving, for a light haptic.
    @State private var loggedCount = 0
    @AppStorage(PurchaseTracker.bodyWeightDefaultsKey) private var bodyWeightKg: Double = 0

    private let limits = ReferenceLimits.bundled

    var body: some View {
        let entries = logs.compactMap(PurchaseTracker.entry)
        let now = Date.now
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if items.isEmpty {
                    emptyState
                } else {
                    intro
                    TodayAtAGlanceView(glance: TodayGlance.make(entries, now: now, limits: limits))
                    LabelNumbersInfoRow()
                    Divider()
                    itemsSection
                    Divider()
                    VStack(alignment: .leading, spacing: 24) {
                        totalsSection(entries, now: now)
                        additivesSection(entries, now: now)
                    }
                }
                PurchasedFooter()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle("Purchased")
        .navigationDestination(for: PurchasedItem.self) { item in
            PurchasedItemView(item: item, undo: undo)
        }
        .safeAreaInset(edge: .bottom) { UndoBar(undo: undo) }
        .sheet(item: $ateItem) { item in
            AteSomeSheet(item: item) { servings in logServings(item, servings) }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: loggedCount)
    }

    private var tracker: PurchaseTracker { PurchaseTracker(context: modelContext, limits: limits) }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Nothing bought yet", systemImage: "cart")
        } description: {
            Text("Purchased keeps track of food you bought and what you ate from it, with simple daily totals. "
                 + "Scan a label, then tap \u{201C}I bought this\u{201D} on the result.")
        } actions: {
            ScanALabelButton(identifier: "purchased.empty.scan")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("purchased.empty")
    }

    private var intro: some View {
        Text("What you bought, what you ate from it, and how today adds up. All on this phone.")
            .font(.body)
            .foregroundStyle(Color.mutedText)
            .accessibilityIdentifier("purchased.intro")
    }

    private func sectionHeader(_ title: String, systemImage: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: systemImage)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(Color.mutedText)
        }
    }

    // MARK: Totals

    private func totalsSection(_ entries: [ServingEntry], now: Date) -> some View {
        let shown = PurchaseTotals.entries(in: period, entries, now: now, calendar: .current)
        let totals = PurchaseTotals.nutrientTotals(entries, period: period, now: now, limits: limits)
        return VStack(alignment: .leading, spacing: 16) {
            sectionHeader("What you ate", systemImage: "fork.knife",
                          detail: "Totals from the servings you logged with \u{201C}I ate some\u{201D}.")
            periodPicker
            if shown.isEmpty {
                Text(period == .today ? "Nothing logged today." : "Nothing logged this week.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("purchased.total.none")
            } else {
                CalorieTotalRow(total: PurchaseTotals.calorieTotal(entries, period: period, now: now), period: period)
                ForEach(totals) { total in
                    NutrientTotalRow(total: total, period: period)
                }
            }
        }
    }

    private var periodPicker: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            ForEach(TotalsPeriod.allCases) { option in
                let selected = option == period
                Button {
                    period = option
                } label: {
                    Text(option.title)
                        .font(.subheadline.weight(selected ? .bold : .regular))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .foregroundStyle(selected ? Color(.systemBackground) : Color.primary)
                        .background(selected ? Color.primary : Color(.secondarySystemBackground),
                                    in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
                .accessibilityIdentifier("purchased.period.\(option.rawValue)")
            }
        }
    }

    // MARK: Additives

    @ViewBuilder
    private func additivesSection(_ entries: [ServingEntry], now: Date) -> some View {
        let counts = PurchaseTotals.additiveCounts(entries, now: now, limits: limits,
                                                   bodyWeightKg: bodyWeightKg > 0 ? bodyWeightKg : nil)
        if !counts.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                Text("Additives this week")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                ForEach(counts) { count in
                    AdditiveCountRow(count: count, bodyWeightKg: bodyWeightKg)
                }
                if counts.contains(where: { $0.statedMgToday != nil }) {
                    BodyWeightField()
                }
            }
        }
    }

    // MARK: Items

    private var itemsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("What you bought", systemImage: "cart",
                          detail: "Tap an item to fix its label numbers or packages.")
            ForEach(items) { item in
                PurchasedItemCard(item: item, ate: { ateItem = item })
            }
        }
    }

    private func logServings(_ item: PurchasedItem, _ servings: Double) {
        guard let log = try? tracker.logServings(item, servings: servings) else { return }
        loggedCount += 1
        let tracker = tracker
        undo.offer("Logged \(AmountFormat.servings(servings)) of \(item.name).") {
            try? tracker.deleteLog(log)
        }
    }
}

// MARK: - Rows

/// Calories for the period, with a friendly line instead of a warning.
struct CalorieTotalRow: View {
    let total: CalorieTotal
    let period: TotalsPeriod

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Calories")
                    .font(.headline)
                if total.hasData {
                    Text("\(AmountFormat.number(total.amount.rounded())) of about \(AmountFormat.number(total.reference))")
                        .font(.body)
                    AmountBar(fraction: total.fraction)
                    Label(encouragement, systemImage: total.fraction > 1 ? "sun.max" : "leaf")
                        .font(.subheadline)
                } else {
                    Text("No calories on the labels yet")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                if total.hasData, total.servingsUnknown > 0 {
                    Text("\(AmountFormat.servings(total.servingsUnknown)) had no number, so not counted.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("purchased.total.calories")
            SourceLine(text: period == .week ? "FDA: 2,000 calories a day for general advice, times 7 days"
                                             : "FDA: 2,000 calories a day for general advice; your needs may differ",
                       url: CalorieGuide.sourceURL)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private var encouragement: String {
        let left = total.reference - total.amount
        if left <= 0 { return "Past a typical \(period == .today ? "day" : "week"). That's okay, it evens out." }
        if total.fraction < 0.5 { return "Plenty of room: about \(AmountFormat.number(left.rounded())) left." }
        return "On track: about \(AmountFormat.number(left.rounded())) left."
    }
}

/// One nutrient: plain numbers, a simple bar, and the source. Not a score.
struct NutrientTotalRow: View {
    let total: NutrientTotal
    let period: TotalsPeriod

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 6) {
                Text(total.nutrient.title)
                    .font(.headline)
                if total.hasData {
                    Text(TextWrap.keepingNumbersWithUnits(amountText))
                        .font(.body)
                    if let fraction = total.fraction {
                        AmountBar(fraction: fraction)
                        Label(percentText(fraction), systemImage: total.isOverReference ? "arrow.up.circle" : "circle.dashed")
                            .font(.subheadline)
                    }
                } else {
                    Text("No number on the label")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                if total.hasData, total.servingsUnknown > 0 {
                    Text("\(AmountFormat.servings(total.servingsUnknown)) had no number, so not counted.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(total.nutrient.title), \(period.title.lowercased())")
            .accessibilityValue(spokenValue)
            .accessibilityIdentifier("purchased.total.\(total.nutrient.rawValue)")

            if let info = total.referenceInfo {
                SourceLine(text: period == .week ? "\(info.label), times 7 days" : info.label, url: info.url)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private var unit: MassUnit { total.nutrient.unit }

    private var amountText: String {
        if let reference = total.reference {
            return "\(AmountFormat.amount(total.amount, unit)) of \(AmountFormat.amount(reference, unit))"
        }
        return AmountFormat.amount(total.amount, unit)
    }

    private func percentText(_ fraction: Double) -> String {
        let percent = Int((fraction * 100).rounded())
        return fraction > 1 ? "\(percent)% \u{2014} over the daily reference" : "\(percent)% of the daily reference"
    }

    private var spokenValue: String {
        guard total.hasData else { return "No number on the label" }
        var parts: [String] = []
        if let reference = total.reference, let fraction = total.fraction {
            parts.append("\(AmountFormat.number(total.amount)) of \(AmountFormat.spoken(reference, unit))")
            parts.append(percentText(fraction))
        } else {
            parts.append(AmountFormat.spoken(total.amount, unit))
        }
        if total.servingsUnknown > 0 {
            parts.append("\(AmountFormat.servings(total.servingsUnknown)) had no number, so not counted")
        }
        return parts.joined(separator: ". ")
    }
}

/// "Aspartame: in 3 servings this week." plus the official limit as text, with its source.
struct AdditiveCountRow: View {
    let count: AdditiveCount
    let bodyWeightKg: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(count.limit.name): in \(AmountFormat.servings(count.servingsThisWeek)) this week.")
                    .font(.headline)
                Text("\(count.limit.limitText).")
                    .font(.body)
                comparison
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("purchased.additive.\(count.limit.id)")
            SourceLine(text: count.limit.source, url: count.limit.url)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder
    private var comparison: some View {
        if let stated = count.statedMgToday, let adi = count.adiMgForBodyWeight {
            Text("Today: \(AmountFormat.amount(stated, .mg)) of \(AmountFormat.amount(adi, .mg)) "
                 + "(your ADI at \(AmountFormat.number(bodyWeightKg)) kg).")
                .font(.body)
            AmountBar(fraction: adi > 0 ? stated / adi : 0)
            if count.unstatedServingsToday > 0 {
                Text("Some servings didn't say how much.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } else if let stated = count.statedMgToday {
            Text("Today: \(AmountFormat.amount(stated, .mg)), from the label. Add your weight to compare.")
                .font(.body)
        } else {
            Text("Labels don't say how much is inside.")
                .font(.body)
                .foregroundStyle(.secondary)
        }
    }
}

/// Optional body weight, stored on this phone only. Used only to compare amounts a label states with an ADI.
struct BodyWeightField: View {
    @AppStorage(PurchaseTracker.bodyWeightDefaultsKey) private var bodyWeightKg: Double = 0
    @AppStorage(PurchaseTracker.bodyWeightUnitDefaultsKey) private var unitRaw: String = BodyWeightUnit.kg.rawValue
    @State private var text = ""
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var unit: BodyWeightUnit { BodyWeightUnit(rawValue: unitRaw) ?? .kg }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your weight (optional)")
                .font(.headline)
            Text("Stays on this phone.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                TextField("Weight", text: $text)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(.roundedBorder)
                    .frame(minHeight: 48)
                    .accessibilityLabel("Body weight in \(unit == .kg ? "kilograms" : "pounds")")
                    .accessibilityIdentifier("purchased.bodyWeight")
                Picker("Unit", selection: $unitRaw) {
                    ForEach(BodyWeightUnit.allCases) { option in
                        Text(option.rawValue).tag(option.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 140, minHeight: 48)
                .accessibilityIdentifier("purchased.bodyWeightUnit")
            }
        }
        .onAppear { text = Self.display(bodyWeightKg, unit: unit) }
        .onChange(of: unitRaw) { text = Self.display(bodyWeightKg, unit: unit) }
        .onChange(of: text) {
            let value = NutrientAmountParser.number(text) ?? 0
            bodyWeightKg = value > 0 ? unit.kilograms(value) : 0
        }
    }

    private static func display(_ kg: Double, unit: BodyWeightUnit) -> String {
        kg > 0 ? AmountFormat.number(unit.fromKilograms(kg)) : ""
    }
}

/// One bought product with its servings left and "I ate some".
struct PurchasedItemCard: View {
    let item: PurchasedItem
    let ate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            NavigationLink(value: item) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.name)
                            .font(.headline)
                            .multilineTextAlignment(.leading)
                        Text(TextWrap.keepingNumbersWithUnits(detail))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(item.name). \(detail)")
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Edit amounts and servings.")
            .accessibilityIdentifier("purchased.item")

            Button(action: ate) {
                Label("I ate some", systemImage: "fork.knife")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color("AccentFill"))
            .accessibilityHint("Log servings of \(item.name).")
            .accessibilityIdentifier("purchased.item.ate")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .contain)
    }

    private var detail: String {
        var parts = ["\(item.packages) \(item.packages == 1 ? "package" : "packages")"]
        if let left = item.servingsLeft {
            parts.append("\(AmountFormat.servings(left)) left")
        }
        parts.append("\(AmountFormat.servings(item.servingsEaten)) eaten")
        return parts.joined(separator: " · ")
    }
}

#Preview {
    NavigationStack {
        PurchasedView()
    }
    .modelContainer(for: [SavedScan.self, PurchasedItem.self, ServingLog.self], inMemory: true)
}
