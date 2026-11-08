import SwiftData
import SwiftUI

/// One bought product: packages, label numbers (editable), servings eaten, and Remove.
struct PurchasedItemView: View {
    let item: PurchasedItem
    let undo: PurchasedUndo

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var showingAte = false
    /// Bumped on every logged serving, for a light haptic.
    @State private var loggedCount = 0

    private let limits = ReferenceLimits.bundled

    var body: some View {
        Group {
            if isAlive {
                content
            } else {
                ContentUnavailableView("Removed", systemImage: "cart", description: Text("This item is gone."))
            }
        }
        .navigationTitle("Purchased")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { UndoBar(undo: undo) }
        .sheet(isPresented: $showingAte) {
            AteSomeSheet(item: item) { servings in logServings(servings) }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: loggedCount)
    }

    private var isAlive: Bool { !item.isDeleted && item.modelContext != nil }
    private var tracker: PurchaseTracker { PurchaseTracker(context: modelContext, limits: limits) }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(item.name)
                    .font(.title.bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("purchased.detail.name")

                VStack(alignment: .leading, spacing: 8) {
                    Text("Packages bought")
                        .font(.headline)
                    AmountStepper(value: packagesBinding, step: 1, minimum: 1, maximum: 99,
                                  unitName: "package", idPrefix: "purchased.detail.packages")
                    if let left = item.servingsLeft {
                        Text("\(AmountFormat.servings(left)) left")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("purchased.detail.left")
                    }
                }

                Button {
                    showingAte = true
                } label: {
                    Label("I ate some", systemImage: "fork.knife")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color("AccentFill"))
                .accessibilityIdentifier("purchased.detail.ate")

                logsSection
                NutritionEditor(item: item, tracker: tracker, limits: limits)

                Button(role: .destructive, action: remove) {
                    Label("Remove from Purchased", systemImage: "trash")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.bordered)
                .accessibilityHint("Removes it and its servings. You can undo.")
                .accessibilityIdentifier("purchased.detail.remove")

                PurchasedFooter()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
    }

    private var packagesBinding: Binding<Double> {
        Binding(
            get: { Double(item.packages) },
            set: { newValue in
                let old = item.packages
                let new = Int(newValue.rounded())
                guard new != old else { return }
                let tracker = tracker
                let item = item
                try? tracker.setPackages(item, new)
                undo.offer("\(new) \(new == 1 ? "package" : "packages").") { try? tracker.setPackages(item, old) }
            }
        )
    }

    // MARK: Servings log

    @ViewBuilder
    private var logsSection: some View {
        let logs = item.logs.sorted { $0.date > $1.date }
        VStack(alignment: .leading, spacing: 8) {
            Text("Eaten")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if logs.isEmpty {
                Text("Nothing logged yet.")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            ForEach(logs) { log in
                LogRow(log: log, onChange: { old in
                    let tracker = tracker
                    undo.offer("Changed to \(AmountFormat.servings(log.servings)).") { try? tracker.setServings(log, old) }
                }, onDelete: { delete(log) })
            }
        }
    }

    private func logServings(_ servings: Double) {
        guard let log = try? tracker.logServings(item, servings: servings) else { return }
        loggedCount += 1
        let tracker = tracker
        undo.offer("Logged \(AmountFormat.servings(servings)).") { try? tracker.deleteLog(log) }
    }

    private func delete(_ log: ServingLog) {
        let servings = log.servings
        let date = log.date
        let item = item
        let tracker = tracker
        try? tracker.deleteLog(log)
        undo.offer("Removed \(AmountFormat.servings(servings)).") {
            _ = try? tracker.logServings(item, servings: servings, date: date)
        }
    }

    private func remove() {
        let snapshot = PurchasedSnapshot(item)
        let tracker = tracker
        try? tracker.remove(item)
        undo.offer("Removed \(snapshot.name).") { _ = try? tracker.restore(snapshot) }
        dismiss()
    }
}

/// One "I ate some" entry with its own servings stepper and Delete.
private struct LogRow: View {
    let log: ServingLog
    /// Called after the amount changed, with the old amount (for Undo).
    let onChange: (Double) -> Void
    let onDelete: () -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if !log.isDeleted, log.modelContext != nil {
            VStack(alignment: .leading, spacing: 6) {
                Text(log.date.formatted(date: .abbreviated, time: .shortened))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    AmountStepper(value: servingsBinding, unitName: "serving", idPrefix: "purchased.log")
                    Button(role: .destructive, action: onDelete) {
                        Image(systemName: "trash")
                            .frame(minWidth: 48, minHeight: 48)
                    }
                    .accessibilityLabel("Delete this entry")
                    .accessibilityIdentifier("purchased.log.delete")
                }
            }
            .padding(10)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
            .accessibilityElement(children: .contain)
        }
    }

    private var servingsBinding: Binding<Double> {
        Binding(
            get: { log.servings },
            set: { newValue in
                let old = log.servings
                guard newValue != old else { return }
                try? PurchaseTracker(context: modelContext).setServings(log, newValue)
                onChange(old)
            }
        )
    }
}

/// Label numbers per serving. Filled from the label when it printed them; the user can type or fix them.
/// A blank field means "the label doesn't say" (unknown), never 0.
private struct NutritionEditor: View {
    let item: PurchasedItem
    let tracker: PurchaseTracker
    let limits: ReferenceLimits

    @State private var draft = Draft()
    @State private var loaded = false

    struct Draft: Equatable {
        var servingsPerPack = ""
        var servingSize = ""
        var calories = ""
        var amounts: [Nutrient: String] = [:]
        var additives: [String: String] = [:]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Label numbers")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text("Per serving, as printed. Leave blank if the label doesn't say.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            field("Servings per pack", text: $draft.servingsPerPack, id: "servingsPerPack", decimal: true)
            field("Serving size", text: $draft.servingSize, id: "servingSize", decimal: false)
            field("Calories", text: $draft.calories, id: "calories", decimal: true)
            ForEach(Nutrient.allCases) { nutrient in
                field("\(nutrient.title) (\(nutrient.unit.symbol))", text: amountBinding(nutrient),
                      id: nutrient.rawValue, decimal: true)
            }
            ForEach(comparableAdditives) { limit in
                field("\(limit.name) (mg), only if printed", text: additiveBinding(limit.id),
                      id: "additive.\(limit.id)", decimal: true)
            }
        }
        .onAppear(perform: load)
        .onChange(of: draft) { if loaded { save() } }
    }

    private var comparableAdditives: [ReferenceLimits.AdditiveLimit] {
        item.additiveIDs.compactMap(limits.additive(id:)).filter(\.compareStatedAmounts)
    }

    private func field(_ title: String, text: Binding<String>, id: String, decimal: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            TextField(decimal ? "Not on label" : "e.g. 1 bar (40 g)", text: text)
                .keyboardType(decimal ? .decimalPad : .default)
                .textFieldStyle(.roundedBorder)
                .frame(minHeight: 48)
                .accessibilityLabel(title)
                .accessibilityIdentifier("purchased.edit.\(id)")
        }
    }

    private func amountBinding(_ nutrient: Nutrient) -> Binding<String> {
        Binding(get: { draft.amounts[nutrient] ?? "" }, set: { draft.amounts[nutrient] = $0 })
    }

    private func additiveBinding(_ id: String) -> Binding<String> {
        Binding(get: { draft.additives[id] ?? "" }, set: { draft.additives[id] = $0 })
    }

    private func load() {
        guard !loaded else { return }
        let facts = item.nutrition ?? NutritionFacts()
        var new = Draft()
        new.servingsPerPack = facts.servingsPerPack.map(AmountFormat.editable) ?? ""
        new.servingSize = facts.servingSize ?? ""
        new.calories = facts.calories.map(AmountFormat.editable) ?? ""
        for nutrient in Nutrient.allCases {
            if let value = facts.amount(for: nutrient) { new.amounts[nutrient] = AmountFormat.editable(value) }
        }
        for stated in facts.statedAdditives { new.additives[stated.additiveID] = AmountFormat.editable(stated.mgPerServing) }
        draft = new
        loaded = true
    }

    private func save() {
        var facts = NutritionFacts()
        facts.servingsPerPack = NutrientAmountParser.number(draft.servingsPerPack).flatMap { $0 > 0 ? $0 : nil }
        let size = draft.servingSize.trimmed
        facts.servingSize = size.isEmpty ? nil : size
        facts.calories = NutrientAmountParser.number(draft.calories)
        for nutrient in Nutrient.allCases {
            facts.setAmount(NutrientAmountParser.number(draft.amounts[nutrient] ?? ""), for: nutrient)
        }
        facts.statedAdditives = draft.additives.keys.sorted().compactMap { id in
            NutrientAmountParser.number(draft.additives[id] ?? "").map { StatedAdditiveAmount(additiveID: id, mgPerServing: $0) }
        }
        try? tracker.updateNutrition(item, facts)
    }
}
