import SwiftUI

/// Shows a `LabelAnalysis`: headline, verdict, summary, allergen chips, then one card per ingredient in label order.
struct ResultView: View {
    let analysis: LabelAnalysis
    /// The "I'm avoiding..." list, used to highlight matching allergen chips.
    var avoiding: [String] = []
    /// When set, shows "Compare" so the user can pick a second product. Nil hides it.
    var compareExplainer: (any LabelExplainer)? = nil
    /// When set, shows "I bought this" with this product name. Nil hides it.
    var purchaseName: String? = nil
    /// The My Shelf item this result came from, so buying it twice adds a package.
    var purchaseShelfItemID: UUID? = nil
    /// Set when this result is a Shelf item, so Compare uses its saved name.
    var compareShelfSource: CompareShelfSource? = nil
    /// Shown above the headline (for example a Shelf item's name and Rescan at large text sizes).
    var topContent: AnyView? = nil

    @State private var filter: ResultFilter = .all
    @State private var collapsed: Set<Int> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let topContent { topContent }
                header
                AskMoreButton(topic: "this product", prompt: AskAIPromptBuilder().prompt(for: analysis), accessibilityID: "result.askMore")
                if let purchaseName {
                    BoughtThisButton(name: purchaseName, analysis: analysis, shelfItemID: purchaseShelfItemID)
                }
                if !analysis.allergens.isEmpty {
                    allergenSection
                }
                filterPicker
                cards
                if let compareExplainer {
                    CompareLink(first: analysis, avoiding: avoiding, explainer: compareExplainer, shelfSource: compareShelfSource)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle("Result")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(analysis.headline)
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("result.headline")
            VerdictBadge(verdict: analysis.verdict)
            ReadAloudButton(analysis: analysis)
            if !analysis.summary.isEmpty {
                Text(analysis.summary)
                    .font(.body)
                    .accessibilityIdentifier("result.summary")
            }
        }
    }

    // MARK: - Allergens

    private var allergenSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Allergens")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            FlowLayout(spacing: 8) {
                ForEach(analysis.allergens, id: \.self) { allergen in
                    AllergenChip(name: allergen, avoided: AvoidMatcher.matches(allergen, avoiding: avoiding))
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("result.allergens")
    }

    // MARK: - Filter + cards

    /// Two big buttons instead of a segmented control, so the labels scale with Dynamic Type.
    private var filterPicker: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            ForEach(ResultFilter.allCases) { option in
                let selected = filter == option
                Button {
                    animatedFilter.wrappedValue = option
                } label: {
                    Text(option.label(for: analysis.ingredients))
                        .font(.subheadline.weight(selected ? .bold : .regular))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .padding(.horizontal, 8)
                        .foregroundStyle(selected ? Color(.systemBackground) : Color.primary)
                        .background(selected ? Color.primary : Color(.secondarySystemBackground),
                                    in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? [.isSelected] : [])
                .accessibilityIdentifier("result.filter.\(option.rawValue)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Show")
        .accessibilityIdentifier("result.filter")
    }

    private var animatedFilter: Binding<ResultFilter> {
        Binding(
            get: { filter },
            set: { newValue in
                if reduceMotion { filter = newValue } else { withAnimation(.easeInOut(duration: 0.2)) { filter = newValue } }
            }
        )
    }

    @ViewBuilder
    private var cards: some View {
        let shown = filter.apply(to: analysis.ingredients)
        if shown.isEmpty {
            Label(filter == .worthKnowing ? "Nothing to flag here." : "No ingredients found.",
                  systemImage: "checkmark.seal")
                .font(.body)
                .foregroundStyle(.secondary)
                .padding(.vertical, 8)
                .accessibilityIdentifier("result.empty")
        } else {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(shown) { ingredient in
                    IngredientCard(
                        ingredient: ingredient,
                        isExpanded: !collapsed.contains(ingredient.id),
                        toggle: { toggle(ingredient.id) },
                        askPrompt: AskAIPromptBuilder().prompt(for: ingredient, in: analysis)
                    )
                }
            }
        }
    }

    private func toggle(_ id: Int) {
        let change = {
            if collapsed.contains(id) { collapsed.remove(id) } else { collapsed.insert(id) }
        }
        if reduceMotion { change() } else { withAnimation(.easeInOut(duration: 0.2), change) }
    }
}

// MARK: - Pieces

/// Verdict with icon + word, so color is never the only signal.
struct VerdictBadge: View {
    let verdict: Verdict

    var body: some View {
        Label(verdict.title, systemImage: verdict.symbolName)
            .font(.headline)
            .foregroundStyle(.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(verdict.tint.opacity(0.22), in: Capsule())
            .overlay(Capsule().strokeBorder(verdict.tint, lineWidth: 1.5))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Verdict: \(verdict.title)")
            .accessibilityIdentifier("result.verdict")
    }
}

struct AllergenChip: View {
    let name: String
    let avoided: Bool

    var body: some View {
        // One Text so it wraps between words at large sizes instead of breaking inside them.
        Group {
            if avoided {
                Text("\(Image(systemName: "hand.raised.fill")) \(name) \(Text("· avoiding").fontWeight(.semibold))")
            } else {
                Text(name)
            }
        }
        .font(.subheadline)
        .foregroundStyle(.primary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(avoided ? Color.red.opacity(0.2) : Color(.secondarySystemBackground), in: Capsule())
        .overlay(Capsule().strokeBorder(avoided ? Color.red : Color(.separator), lineWidth: avoided ? 2 : 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(avoided ? "\(name). You're avoiding this." : name)
    }
}

struct IngredientCard: View {
    let ingredient: Ingredient
    let isExpanded: Bool
    let toggle: () -> Void
    /// Prompt for the "Ask more" button. Nil hides the button.
    var askPrompt: String? = nil
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Side by side normally; stacked at accessibility sizes so words never break mid-word.
    private var rowLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: toggle) {
                HStack(alignment: .top, spacing: 8) {
                    rowLayout {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ingredient.name)
                            .font(.headline)
                            .multilineTextAlignment(.leading)
                        if !ingredient.descriptor.isEmpty {
                            Text(ingredient.descriptor)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
                    if ingredient.flag != .ok {
                        FlagBadge(flag: ingredient.flag)
                    }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(isExpanded ? 0 : -90))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(headerAccessibilityLabel)
            .accessibilityValue(isExpanded ? "Open" : "Closed")
            .accessibilityHint(isExpanded ? "Double tap to close" : "Double tap to open")
            .accessibilityIdentifier("result.card.\(ingredient.position).header")

            if isExpanded {
                if ingredient.flag != .ok, let note = ingredient.flagNote {
                    Label(note, systemImage: ingredient.flag.symbolName)
                        .font(.subheadline.weight(.semibold))
                        .accessibilityLabel("\(ingredient.flag.title): \(note)")
                }
                row(title: "What it does", text: ingredient.whatItDoes)
                row(title: "In your body", text: ingredient.inYourBody)
                needIt
                if let askPrompt {
                    AskMoreButton(topic: ingredient.name, prompt: askPrompt,
                                  accessibilityID: "result.card.\(ingredient.position).askMore")
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .leading) {
            // Side stripe adds a quick visual cue; the badge text carries the meaning.
            if ingredient.flag != .ok {
                UnevenRoundedRectangle(topLeadingRadius: 14, bottomLeadingRadius: 14)
                    .fill(ingredient.flag.tint)
                    .frame(width: 5)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("result.card.\(ingredient.position)")
    }

    private var headerAccessibilityLabel: String {
        var parts = [ingredient.name]
        if !ingredient.descriptor.isEmpty { parts.append(ingredient.descriptor) }
        if ingredient.flag != .ok { parts.append("Flag: \(ingredient.flag.title)") }
        return parts.joined(separator: ". ")
    }

    @ViewBuilder
    private func row(title: String, text: String) -> some View {
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Text(text)
                    .font(.body)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var needIt: some View {
        rowLayout {
            Text("Need it?")
                .font(.subheadline.weight(.semibold))
            Label(ingredient.needIt ? "Yes" : "No",
                  systemImage: ingredient.needIt ? "checkmark" : "xmark")
                .font(.subheadline.weight(.bold))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background((ingredient.needIt ? Color.green : Color.gray).opacity(0.22), in: Capsule())
            if !ingredient.needItWhy.isEmpty {
                Text(ingredient.needItWhy)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Need it? \(ingredient.needIt ? "Yes" : "No"). \(ingredient.needItWhy)")
        .accessibilityIdentifier("result.card.\(ingredient.position).needIt")
    }
}

struct FlagBadge: View {
    let flag: IngredientFlag

    var body: some View {
        Label(flag.title, systemImage: flag.symbolName)
            .font(.caption.weight(.bold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(flag.tint.opacity(0.22), in: Capsule())
            .overlay(Capsule().strokeBorder(flag.tint, lineWidth: 1))
            .fixedSize()
            .accessibilityHidden(true)
    }
}

extension Verdict {
    var tint: Color {
        switch self {
        case .good: .green
        case .okay: .yellow
        case .caution: .orange
        }
    }
}

extension IngredientFlag {
    var tint: Color {
        switch self {
        case .ok: .green
        case .note: .blue
        case .watch: .orange
        }
    }
}

// MARK: - Flow layout

/// Wraps children onto new lines, so chips never clip at large Dynamic Type sizes.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews: subviews, width: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews: subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height))
                x += min(size.width, bounds.width) + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(subviews: Subviews, width maxWidth: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            let itemWidth = min(size.width, maxWidth)
            let needed = current.indices.isEmpty ? itemWidth : current.width + spacing + itemWidth
            if needed > maxWidth, !current.indices.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? itemWidth : current.width + spacing + itemWidth
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

#Preview {
    NavigationStack {
        ResultView(
            analysis: MockExplainer.analysis(for: ["water", "sugar", "peanuts", "red 40"], avoiding: ["peanuts"]),
            avoiding: ["peanuts"]
        )
    }
}
