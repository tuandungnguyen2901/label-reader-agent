import SwiftUI

/// Opens Compare from a result. Builds the view model only when the screen is shown.
struct CompareScreen: View {
    let first: LabelAnalysis
    let avoiding: [String]
    let explainer: any LabelExplainer
    /// Set when the first product is a Shelf item: its saved name names it.
    var shelfSource: CompareShelfSource? = nil
    /// Set when Compare starts from My Shelf with both products already chosen.
    var secondShelfItem: SavedScan? = nil
    @State private var model: CompareViewModel?

    var body: some View {
        Group {
            if let model {
                CompareView(model: model)
            } else {
                ProgressView()
            }
        }
        .onAppear {
            if model == nil {
                let model = CompareViewModel(first: first, avoiding: avoiding, explainer: explainer)
                if let shelfSource { model.useFirstFromShelf(id: shelfSource.id, name: shelfSource.name) }
                if let secondShelfItem { model.pickSecond(from: secondShelfItem) }
                self.model = model
            }
        }
    }
}

/// "Which one?": the answer on top, then both products side by side (stacked when narrow or at large text sizes).
struct CompareView: View {
    @Bindable var model: CompareViewModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var width: CGFloat = 400

    /// Below this width two columns get too tight, so the products stack.
    private static let sideBySideMinWidth: CGFloat = 360
    /// At one size up, two columns only read well on the widest phones; elsewhere lines break every word or two.
    private static let sideBySideMinWidthLargeText: CGFloat = 430

    private var stacked: Bool {
        dynamicTypeSize >= .xxLarge || width < Self.sideBySideMinWidth
            || (dynamicTypeSize >= .xLarge && width < Self.sideBySideMinWidthLargeText)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let result = model.result {
                    CompareAnswerCard(result: result, stacked: stacked)
                    sides(result)
                    changeButton
                    CompareDetailsSection(model: model)
                    footer
                } else {
                    CompareSecondInput(scan: model.second, first: model.first, shelfPick: shelfPick)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
            }
        }
        .navigationTitle("Compare")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var shelfPick: CompareSecondInput.ShelfPick {
        let model = model
        return CompareSecondInput.ShelfPick(excludingID: model.firstShelfID, avoiding: model.avoiding) { item in
            model.pickSecond(from: item)
        }
    }

    private func sides(_ result: CompareResult) -> some View {
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return layout {
            ForEach(CompareSide.allCases, id: \.self) { side in
                sideLink(side, result: result)
            }
        }
    }

    @ViewBuilder
    private func sideLink(_ side: CompareSide, result: CompareResult) -> some View {
        if let analysis = model.analysis(for: side) {
            let summary = result.summary(for: side)
            let card = CompareSideCard(side: side, summary: summary, isWinner: result.winner == side, price: result.price)
            NavigationLink {
                ResultView(analysis: analysis, avoiding: model.avoiding)
            } label: {
                card
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(card.accessibilityText)
            .accessibilityHint("Shows all ingredient cards.")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("compare.side.\(side.rawValue)")
        }
    }

    private var changeButton: some View {
        Button {
            model.changeSecond()
        } label: {
            Label("Pick a different second product", systemImage: "arrow.triangle.2.circlepath")
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .contentShape(Rectangle())
        }
        .accessibilityIdentifier("compare.change")
    }

    private var footer: some View {
        Text("Prices are what you entered. Check the shelf tag.")
            .font(.footnote)
            .foregroundStyle(Color.mutedText)
            .accessibilityIdentifier("compare.footer")
    }
}

// MARK: - Answer

/// "Better pick: X" (or "About the same"), up to 3 reasons, and the price line. Read first by VoiceOver.
struct CompareAnswerCard: View {
    let result: CompareResult
    /// Stack the two summary tiles (narrow screens, large text).
    var stacked = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(result.answer, systemImage: result.winner == nil ? "equal.circle.fill" : "hand.thumbsup.fill")
                .font(.title2.bold())
                .accessibilityIdentifier("compare.answerText")
            CompareWinnerStrip(result: result, stacked: stacked)
            if !result.reasons.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Why")
                        .font(.headline)
                    ForEach(result.reasons, id: \.self) { reason in
                        Label(reason, systemImage: "checkmark")
                            .font(.body)
                    }
                }
            }
            priceLine
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.accentColor, lineWidth: 1.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(result.spokenText)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("compare.answer")
    }

    @ViewBuilder
    private var priceLine: some View {
        switch result.price {
        case .missing:
            EmptyView()
        case .differs(let pricier, _, _, let verdict, let why):
            VStack(alignment: .leading, spacing: 2) {
                Text("\(result.summary(for: pricier).name): \(verdict.title)")
                    .font(.headline)
                Text(why)
                    .font(.subheadline)
            }
            .padding(.top, 4)
            .accessibilityIdentifier("compare.priceVerdict")
        case .mismatchedUnits, .same:
            if let message = result.price.message {
                Text(message)
                    .font(.subheadline)
                    .padding(.top, 4)
                    .accessibilityIdentifier("compare.priceMessage")
            }
        }
    }
}

// MARK: - Winner at a glance

/// Both products side by side, the better pick marked, before the reasons. VoiceOver hears this in the answer
/// and again on each side card, so the strip itself is visual only.
struct CompareWinnerStrip: View {
    let result: CompareResult
    let stacked: Bool

    var body: some View {
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        layout {
            ForEach(CompareSide.allCases, id: \.self) { side in
                tile(result.summary(for: side), isWinner: result.winner == side)
            }
        }
        .accessibilityHidden(true)
        .accessibilityIdentifier("compare.winnerStrip")
    }

    private func tile(_ summary: CompareSideSummary, isWinner: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if isWinner {
                Label("Better pick", systemImage: "star.fill")
                    .font(.caption.weight(.bold))
                    .textCase(.uppercase)
            } else if result.winner == nil {
                Label("Same", systemImage: "equal")
                    .font(.caption.weight(.bold))
                    .textCase(.uppercase)
                    .foregroundStyle(Color.mutedText)
            }
            Text(summary.name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(3)
                .multilineTextAlignment(.leading)
            ShelfVerdictBadge(verdict: summary.verdict)
            Text(summary.watchCount == 0 ? "Nothing to watch" : "\(summary.watchCount) to watch")
                .font(.footnote)
                .foregroundStyle(Color.mutedText)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(isWinner ? Color.accentColor : Color(.separator), lineWidth: isWinner ? 2.5 : 1)
        )
    }
}

// MARK: - One side

/// One product's facts. VoiceOver reads it as one group; tapping opens the full ingredient cards.
struct CompareSideCard: View {
    let side: CompareSide
    let summary: CompareSideSummary
    let isWinner: Bool
    let price: PriceComparison

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if isWinner {
                Label("Better pick", systemImage: "star.fill")
                    .font(.caption.weight(.bold))
                    .textCase(.uppercase)
            }
            Text(summary.name)
                .font(.headline)
                .multilineTextAlignment(.leading)
            Label(summary.verdict.title, systemImage: summary.verdict.symbolName)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(summary.verdict.tint.opacity(0.22), in: Capsule())
                .overlay(Capsule().strokeBorder(summary.verdict.tint, lineWidth: 1))
            if !summary.allergens.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(summary.allergens, id: \.self) { allergen in
                        AllergenChip(name: allergen, avoided: isAvoided(allergen))
                    }
                }
            }
            counts
            if !summary.onlyHere.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Only in this one")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.mutedText)
                        .textCase(.uppercase)
                    Text(summary.onlyHere.joined(separator: ", "))
                        .font(.subheadline)
                        .multilineTextAlignment(.leading)
                }
            }
            if let unitPrice = unitPriceText {
                Text(unitPrice)
                    .font(.subheadline.weight(.semibold))
            }
            if let more = percentMoreText {
                Text(more)
                    .font(.subheadline)
            }
            // "See all" in a narrow column, so it never wraps to "See all / ingredients".
            ViewThatFits(in: .horizontal) {
                Label("See all ingredients", systemImage: "chevron.right").fixedSize()
                Label("See all", systemImage: "chevron.right").fixedSize()
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.accentColor)
            .frame(minHeight: 48)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(isWinner ? Color.accentColor : Color(.separator), lineWidth: isWinner ? 2.5 : 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 14))
    }

    private var counts: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(countLine(summary.watchCount, "to watch"), systemImage: IngredientFlag.watch.symbolName)
            Label(countLine(summary.noteCount, summary.noteCount == 1 ? "note" : "notes"),
                  systemImage: IngredientFlag.note.symbolName)
            Label(countLine(summary.needItNoCount, "you don't need"), systemImage: "xmark")
        }
        .font(.subheadline)
    }

    private func countText(_ count: Int, _ what: String) -> String { "\(count) \(what)" }

    /// On screen, the number stays with its words and "don't need" stays together.
    private func countLine(_ count: Int, _ what: String) -> String {
        TextWrap.keepingNumbersWithUnits(countText(count, what)).replacingOccurrences(of: "don't need", with: "don't\u{00A0}need")
    }

    private func isAvoided(_ allergen: String) -> Bool {
        summary.avoidedMatches.contains { $0.caseInsensitiveCompare(allergen) == .orderedSame }
    }

    private var unitPriceText: String? {
        guard let value = summary.unitPrice, let label = summary.unitPriceLabel else { return nil }
        return "\(CompareFormat.money(value)) \(label)"
    }

    private var percentMoreText: String? {
        guard case .differs(let pricier, let percent, let unit, _, _) = price, pricier == side else { return nil }
        return "\(percent)% more \(unit)"
    }

    /// The whole side as one sentence list, so VoiceOver reads it as one group.
    var accessibilityText: String {
        var parts: [String] = []
        if isWinner { parts.append("Better pick") }
        parts.append(summary.name)
        parts.append("Verdict: \(summary.verdict.title)")
        if !summary.allergens.isEmpty {
            let chips = summary.allergens.map { isAvoided($0) ? "\($0), you're avoiding this" : $0 }
            parts.append("Allergens: \(chips.joined(separator: ", "))")
        }
        parts.append(countText(summary.watchCount, "to watch"))
        parts.append(countText(summary.noteCount, summary.noteCount == 1 ? "note" : "notes"))
        parts.append(countText(summary.needItNoCount, "you don't need"))
        if !summary.onlyHere.isEmpty {
            parts.append("Only in this one: \(summary.onlyHere.joined(separator: ", "))")
        }
        if let unitPriceText { parts.append(unitPriceText) }
        if let percentMoreText { parts.append(percentMoreText) }
        return parts.joined(separator: ". ")
    }
}

enum CompareFormat {
    static func money(_ value: Double) -> String {
        let code = Locale.current.currency?.identifier ?? "USD"
        return value.formatted(.currency(code: code))
    }
}

// MARK: - Names and prices

/// Optional names and prices. Typed by the user, never guessed.
struct CompareDetailsSection: View {
    @Bindable var model: CompareViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Names and prices (optional)")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            CompareProductFields(
                side: .first, name: $model.firstName, price: $model.firstPrice,
                fallbackName: "First product"
            )
            CompareProductFields(
                side: .second, name: $model.secondName, price: $model.secondPrice,
                fallbackName: "Second product"
            )
        }
    }
}

struct CompareProductFields: View {
    let side: CompareSide
    @Binding var name: String
    @Binding var price: PriceInput
    let fallbackName: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(fallbackName)
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            field("Name", text: $name, keyboard: .default, id: "name")
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                field("Price", text: $price.priceText, keyboard: .decimalPad, id: "price")
                field("Size", text: $price.sizeText, keyboard: .decimalPad, id: "size")
                unitPicker
            }
            if !price.isEmpty && price.price == nil {
                Text("Enter a price and a size above zero.")
                    .font(.footnote)
                    .foregroundStyle(Color.mutedText)
            }
        }
        .padding(12)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private func field(_ title: String, text: Binding<String>, keyboard: UIKeyboardType, id: String) -> some View {
        TextField(title, text: text)
            .keyboardType(keyboard)
            .autocorrectionDisabled()
            .padding(.horizontal, 10)
            .frame(minHeight: 48)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityLabel("\(fallbackName) \(title.lowercased())")
            .accessibilityIdentifier("compare.\(side.rawValue).\(id)")
    }

    private var unitPicker: some View {
        Picker("Unit", selection: $price.unit) {
            ForEach(PriceUnit.allCases) { unit in
                Text(unit.symbol).tag(unit)
            }
        }
        .pickerStyle(.menu)
        .frame(minHeight: 48)
        .accessibilityLabel("\(fallbackName) unit")
        .accessibilityValue(price.unit.symbol)
        .accessibilityIdentifier("compare.\(side.rawValue).unit")
    }
}

// MARK: - Entry point from a result

/// The "Compare" button on a result screen.
struct CompareLink: View {
    let first: LabelAnalysis
    let avoiding: [String]
    let explainer: any LabelExplainer
    /// Set when the first product is a Shelf item.
    var shelfSource: CompareShelfSource? = nil

    var body: some View {
        NavigationLink {
            CompareScreen(first: first, avoiding: avoiding, explainer: explainer, shelfSource: shelfSource)
        } label: {
            Label("Compare with another product", systemImage: "rectangle.split.2x1")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.bordered)
        .accessibilityHint("Scan, pick, paste, or choose from My Shelf a second product to see which one is the better pick.")
        .accessibilityIdentifier("compare.open")
    }
}
