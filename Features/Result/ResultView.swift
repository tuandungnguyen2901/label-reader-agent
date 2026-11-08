import PhotosUI
import SwiftUI

/// Shows a `LabelAnalysis`, verdict first: the food name and a verdict block with the top things to watch, any
/// avoid-list match, calories and allergens, then the ingredient cards grouped by importance (Watch, Note,
/// Everything else) or in label order. One action bar holds I bought this, Compare, Read aloud and Ask more.
struct ResultView: View {
    let analysis: LabelAnalysis
    /// The "I'm avoiding..." list, used to highlight matching allergen chips and ingredients.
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
    /// The food's name (from a front photo or the Shelf). Nil shows the explainer's headline.
    var productName: String? = nil
    /// The label text that was explained, shown folded at the end. Nil hides it.
    var scannedText: String? = nil
    /// Name from a front photo. Nil hides the "snap the front" button.
    var frontPhoto: FrontPhotoNaming? = nil
    /// True when the answer came from the built-in sample explainer. Nil works it out (see `showsSampleBanner`).
    var isSampleAnswer: Bool? = nil

    @State private var order: ResultOrder = .importance
    @State private var expanded: Set<Int> = []
    @State private var restOpen: Bool?
    @AccessibilityFocusState private var focusedCard: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// A fresh scan made with the sample explainer is a sample answer. Saved Shelf items don't record where their
    /// answer came from, so they never show the banner unless the caller says so.
    var showsSampleBanner: Bool {
        if let isSampleAnswer { return isSampleAnswer }
        return compareExplainer is MockExplainer && purchaseShelfItemID == nil && compareShelfSource == nil
    }

    private var avoidedItems: [Ingredient] { AvoidCheck.avoided(analysis.ingredients, avoiding: avoiding) }
    private var avoidedIDs: Set<Int> { Set(avoidedItems.map(\.id)) }
    private var isRestOpen: Bool { restOpen ?? !ResultGrouping.restStartsCollapsed(analysis.ingredients) }
    private var stackedActions: Bool { dynamicTypeSize.isAccessibilitySize }

    private var actions: ResultActions {
        ResultActions(
            analysis: analysis, avoiding: avoiding, isSample: showsSampleBanner,
            purchaseName: purchaseName.map { productName ?? $0 }, purchaseShelfItemID: purchaseShelfItemID,
            compareExplainer: compareExplainer, compareShelfSource: compareShelfSource
        )
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let topContent { topContent }
                    if showsSampleBanner { SampleAnswerBanner() }
                    header
                    verdictBlock(proxy)
                    if !avoidedItems.isEmpty {
                        AvoidBanner(items: avoidedItems) { jump(to: avoidedItems, proxy: proxy) }
                    }
                    if let nudge = CalorieGuide.nudge(for: analysis.nutrition) {
                        CalorieCard(nudge: nudge, servingSize: analysis.nutrition?.servingSize)
                    }
                    if !analysis.allergens.isEmpty {
                        allergenSection
                    }
                    ingredientsSection
                    if let scannedText, !scannedText.trimmed.isEmpty {
                        ScannedTextSection(text: scannedText)
                    }
                    if stackedActions {
                        ResultActionBar(actions: actions, stacked: true)
                            .padding(.top, 8)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .safeAreaInset(edge: .bottom) {
                if !stackedActions {
                    ResultActionBar(actions: actions, stacked: false)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(.bar)
                        .overlay(alignment: .top) { Divider() }
                }
            }
        }
        .navigationTitle("Result")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Header + verdict

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(productName ?? analysis.headline)
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("result.headline")
            if let frontPhoto {
                FrontPhotoButton(naming: frontPhoto, hasName: productName != nil)
            }
        }
    }

    private func verdictBlock(_ proxy: ScrollViewProxy) -> some View {
        let top = ResultGrouping.topWatch(analysis.ingredients, avoiding: avoiding)
        let watchCount = analysis.ingredients.filter { $0.flag == .watch || avoidedIDs.contains($0.id) }.count
        let noteCount = analysis.ingredients.filter { $0.flag == .note && !avoidedIDs.contains($0.id) }.count
        return VStack(alignment: .leading, spacing: 12) {
            VerdictBadge(verdict: analysis.verdict)
            if productName != nil, !analysis.headline.isEmpty {
                Text(analysis.headline)
                    .font(.headline)
                    .accessibilityIdentifier("result.verdictHeadline")
            }
            if !analysis.summary.isEmpty {
                Text(analysis.summary)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("result.summary")
            }
            if top.isEmpty {
                Label(noteCount == 0 ? "Nothing to watch for."
                                     : "Nothing to watch for. \(noteCount) \(noteCount == 1 ? "note" : "notes") below.",
                      systemImage: "checkmark.seal")
                    .font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("result.watchList.none")
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Watch for")
                        .font(.subheadline.weight(.bold))
                        .textCase(.uppercase)
                        .foregroundStyle(.secondary)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(top) { ingredient in
                        WatchListRow(ingredient: ingredient, avoided: avoidedIDs.contains(ingredient.id)) {
                            jump(to: [ingredient], proxy: proxy)
                        }
                    }
                    if watchCount > top.count {
                        Text("\(watchCount - top.count) more to watch below")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("result.watchList")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(analysis.verdict.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(analysis.verdict.tint.opacity(0.7), lineWidth: 1.5))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("result.verdictBlock")
    }

    /// Opens these cards (and their group), scrolls to the first, and moves VoiceOver there.
    private func jump(to items: [Ingredient], proxy: ScrollViewProxy) {
        guard let first = items.first else { return }
        let change = {
            if order == .importance, items.contains(where: { ImportanceGroup($0.flag) == .rest }) { restOpen = true }
            expanded.formUnion(items.map(\.id))
        }
        if reduceMotion { change() } else { withAnimation(.easeInOut(duration: 0.2), change) }
        // Let the opened cards lay out before scrolling.
        DispatchQueue.main.async {
            if reduceMotion { proxy.scrollTo(cardAnchor(first.id), anchor: .top) }
            else { withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(cardAnchor(first.id), anchor: .top) } }
            focusedCard = first.id
        }
    }

    private func cardAnchor(_ id: Int) -> String { "result.card.anchor.\(id)" }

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

    // MARK: - Order + cards

    private var ingredientsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Ingredients (\(analysis.ingredients.count))")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("result.ingredientsTitle")
            orderPicker
            cards
        }
    }

    /// Two big buttons instead of a segmented control, so the labels scale with Dynamic Type.
    private var orderPicker: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            ForEach(ResultOrder.allCases) { option in
                let selected = order == option
                Button {
                    if reduceMotion { order = option } else { withAnimation(.easeInOut(duration: 0.2)) { order = option } }
                } label: {
                    Text(option.title)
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
                .accessibilityIdentifier("result.order.\(option.rawValue)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Order")
        .accessibilityIdentifier("result.order")
    }

    @ViewBuilder
    private var cards: some View {
        if analysis.ingredients.isEmpty {
            Label("No ingredients found.", systemImage: "checkmark.seal")
                .font(.body)
                .foregroundStyle(.secondary)
                .padding(.vertical, 8)
                .accessibilityIdentifier("result.empty")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                columnHeader
                switch order {
                case .label:
                    ForEach(ResultGrouping.labelOrder(analysis.ingredients)) { card($0) }
                case .importance:
                    ForEach(ResultGrouping.groups(analysis.ingredients), id: \.group) { entry in
                        groupHeader(entry.group, count: entry.items.count)
                        if entry.group != .rest || isRestOpen {
                            ForEach(entry.items) { card($0) }
                        }
                    }
                }
            }
        }
    }

    private var columnHeader: some View {
        HStack {
            Text("Ingredient")
            Spacer()
            Text("In plain words")
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .textCase(.uppercase)
        .padding(.horizontal, 14)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func groupHeader(_ group: ImportanceGroup, count: Int) -> some View {
        if group == .rest {
            Button {
                let change = { restOpen = !isRestOpen }
                if reduceMotion { change() } else { withAnimation(.easeInOut(duration: 0.2), change) }
            } label: {
                HStack(spacing: 8) {
                    Label("\(group.title) (\(count))", systemImage: group.symbolName)
                        .font(.headline)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(isRestOpen ? 0 : -90))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .padding(.horizontal, 14)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
            .accessibilityLabel("\(group.title), \(count) \(count == 1 ? "ingredient" : "ingredients")")
            .accessibilityValue(isRestOpen ? "Open" : "Closed")
            .accessibilityHint(isRestOpen ? "Double tap to fold" : "Double tap to show them")
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("result.group.rest")
        } else {
            Label("\(group.title) (\(count))", systemImage: group.symbolName)
                .font(.headline)
                .padding(.top, 8)
                .padding(.horizontal, 4)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(group.title), \(count) \(count == 1 ? "ingredient" : "ingredients")")
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("result.group.\(group.rawValue)")
        }
    }

    private func card(_ ingredient: Ingredient) -> some View {
        IngredientCard(
            ingredient: ingredient,
            isExpanded: expanded.contains(ingredient.id),
            toggle: { toggle(ingredient.id) },
            askPrompt: AskAIPromptBuilder().prompt(for: ingredient, in: analysis),
            avoided: avoidedIDs.contains(ingredient.id),
            focus: $focusedCard
        )
        .id(cardAnchor(ingredient.id))
    }

    private func toggle(_ id: Int) {
        let change = {
            if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
        }
        if reduceMotion { change() } else { withAnimation(.easeInOut(duration: 0.2), change) }
    }
}

// MARK: - Banners

/// Shown when the answer came from the built-in sample explainer, so it's never mistaken for a real check.
struct SampleAnswerBanner: View {
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "theatermasks.fill")
                .font(.title3)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Sample answer — not from the label checker")
                    .font(.headline)
                Text("This is a built-in example. Connect the label checker in Settings for a real answer.")
                    .font(.subheadline)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(.primary)
        .padding(14)
        .background(Color.purple.opacity(0.16), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.purple, style: StrokeStyle(lineWidth: 2, dash: [6, 4])))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("result.sampleBanner")
    }
}

/// "Contains 1 ingredient you're avoiding". Tapping jumps to it.
struct AvoidBanner: View {
    let items: [Ingredient]
    let jump: () -> Void

    var body: some View {
        Button(action: jump) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "hand.raised.fill")
                    .font(.title3)
                    .foregroundStyle(Color.needItRed)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(AvoidCheck.bannerTitle(count: items.count))
                        .font(.headline)
                        .multilineTextAlignment(.leading)
                    Text(items.map(\.name).joined(separator: ", "))
                        .font(.subheadline)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.down.circle")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(.primary)
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(Color.red.opacity(0.16), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.red, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(AvoidCheck.bannerTitle(count: items.count)): \(items.map(\.name).joined(separator: ", "))")
        .accessibilityHint(items.count == 1 ? "Double tap to go to it" : "Double tap to go to them")
        .accessibilityIdentifier("result.avoidBanner")
    }
}

/// One line in the verdict block's "Watch for" list. Tapping opens that card.
struct WatchListRow: View {
    let ingredient: Ingredient
    let avoided: Bool
    let jump: () -> Void

    private var detail: String? {
        if let note = ingredient.flagNote, !note.isEmpty { return note }
        let everyday = ingredient.everydayName
        return everyday.caseInsensitiveCompare(ingredient.name) == .orderedSame ? nil : everyday
    }

    var body: some View {
        Button(action: jump) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: avoided ? "hand.raised.fill" : IngredientFlag.watch.symbolName)
                    .foregroundStyle(avoided ? Color.needItRed : Color.needItAmber)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(avoided ? "\(ingredient.name) · avoiding" : ingredient.name)
                        .font(.body.weight(.semibold))
                    if let detail {
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel([ingredient.name, avoided ? "You're avoiding this" : nil, detail]
            .compactMap { $0 }.joined(separator: ". "))
        .accessibilityHint("Double tap to open its card")
        .accessibilityIdentifier("result.watchItem.\(ingredient.position)")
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
    /// True when it matches the person's avoid list.
    var avoided: Bool = false
    /// Lets the result move VoiceOver to this card after a jump.
    var focus: AccessibilityFocusState<Int?>.Binding
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage(SimpleLevel.defaultsKey) private var levelRaw = SimpleLevel.default.rawValue

    private var level: SimpleLevel { SimpleLevel(rawValue: levelRaw) ?? .default }
    private var plain: String? { ingredient.plainWords(at: level) }
    private var tint: Color { ingredient.need.tint }

    /// Side by side normally; stacked at accessibility sizes so words never break mid-word.
    private var rowLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: toggle) {
                HStack(alignment: .center, spacing: 8) {
                    rowLayout {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(ingredient.name)
                                .font(.headline)
                                .multilineTextAlignment(.leading)
                                .accessibilityIdentifier("result.card.\(ingredient.position).title")
                            NeedItMark(need: ingredient.need)
                                .accessibilityIdentifier("result.card.\(ingredient.position).needIt")
                            if avoided || ingredient.flag != .ok {
                                // Wraps instead of pushing the card wider than the screen at large text sizes.
                                FlowLayout(spacing: 6) {
                                    if avoided { AvoidingBadge() }
                                    if ingredient.flag != .ok { FlagBadge(flag: ingredient.flag) }
                                }
                            }
                        }
                        if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
                        if let plain {
                            Text(plain)
                                .font(.subheadline.weight(.semibold))
                                .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
                                .accessibilityIdentifier("result.card.\(ingredient.position).plain")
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
            .accessibilityHint(isExpanded ? "Double tap to close" : "Double tap for details")
            .accessibilityFocused(focus, equals: ingredient.id)
            .accessibilityIdentifier("result.card.\(ingredient.position).header")

            if isExpanded {
                if level != .detailed, !ingredient.descriptor.isEmpty, ingredient.descriptor != plain {
                    Text(ingredient.descriptor)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if ingredient.flag != .ok, let note = ingredient.flagNote {
                    Label(note, systemImage: ingredient.flag.symbolName)
                        .font(.subheadline.weight(.semibold))
                        .accessibilityLabel("\(ingredient.flag.title): \(note)")
                }
                row(title: "What it does", text: ingredient.whatItDoes)
                row(title: "In your body", text: ingredient.inYourBody)
                row(title: ingredient.need == .need ? "Why you need it" : "Why it's there", text: ingredient.needItWhy)
                if let askPrompt {
                    AskMoreButton(topic: ingredient.name, prompt: askPrompt,
                                  accessibilityID: "result.card.\(ingredient.position).askMore")
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(tint.opacity(0.7), lineWidth: 1.5))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("result.card.\(ingredient.position)")
    }

    private var headerAccessibilityLabel: String {
        var parts = [ingredient.name]
        if avoided { parts.append("You're avoiding this") }
        if let plain { parts.append(plain) }
        parts.append(ingredient.need.title)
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
}

/// "Need it" / "Don't need" with an icon, so color is never the only signal.
struct NeedItMark: View {
    let need: NeedLevel

    var body: some View {
        Label(need.title, systemImage: need.symbolName)
            .font(.caption.weight(.bold))
            .foregroundStyle(need.textColor)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension NeedLevel {
    /// Card tint: green, amber, red. A cue only; the words carry the meaning.
    var tint: Color {
        switch self {
        case .need: .green
        case .okay: .orange
        case .skip: .red
        }
    }

    var textColor: Color {
        switch self {
        case .need: .needItGreen
        case .okay: .needItAmber
        case .skip: .needItRed
        }
    }
}

extension Color {
    static let needItAmber = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 1.0, green: 0.75, blue: 0.35, alpha: 1) : UIColor(red: 0.6, green: 0.33, blue: 0.0, alpha: 1) })
    /// Darker than system green/red so the small label stays readable on the tinted card.
    static let needItGreen = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.45, green: 0.85, blue: 0.5, alpha: 1) : UIColor(red: 0.0, green: 0.45, blue: 0.15, alpha: 1) })
    static let needItRed = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 1.0, green: 0.55, blue: 0.5, alpha: 1) : UIColor(red: 0.7, green: 0.1, blue: 0.1, alpha: 1) })
}

/// Calories per serving with a friendly nudge. Tint is a cue only; the words carry the meaning.
struct CalorieCard: View {
    let nudge: CalorieGuide.Nudge
    var servingSize: String? = nil

    private var tint: Color {
        switch nudge.level {
        case .light, .moderate: .green
        case .filling: .yellow
        case .hearty: .orange
        }
    }

    private var symbol: String {
        switch nudge.level {
        case .light: "leaf.fill"
        case .moderate: "hand.thumbsup.fill"
        case .filling: "fork.knife"
        case .hearty: "person.2.fill"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Text(AmountFormat.number(nudge.calories))
                    .font(.title.bold())
                    .monospacedDigit()
                Text("cal")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(minWidth: 64)
            VStack(alignment: .leading, spacing: 4) {
                Label(nudge.title, systemImage: symbol)
                    .font(.headline)
                    .accessibilityIdentifier("result.calories.title")
                Text(nudge.message)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                if let servingSize {
                    Text("Serving: \(servingSize)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let packLine = nudge.packLine {
                    Text(packLine)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(tint.opacity(0.7), lineWidth: 1.5))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("result.calories")
    }
}

/// The text read from the label, folded so it doesn't crowd the result.
struct ScannedTextSection: View {
    let text: String
    @State private var isOpen = false

    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            Text(text)
                .font(.callout.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
                .accessibilityIdentifier("result.scannedText.body")
        } label: {
            Label("What we read from the label", systemImage: "text.viewfinder")
                .font(.headline)
                .frame(minHeight: 48)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityIdentifier("result.scannedText")
    }
}

/// What the result needs to name the food from a front photo.
struct FrontPhotoNaming {
    var isReading: Bool
    var notice: String?
    var onImage: (UIImage) -> Void
    var onTypedName: (String) -> Void
}

/// "Snap the front for the name": live camera on a phone, photo picker elsewhere. The photo stays on device.
struct FrontPhotoButton: View {
    let naming: FrontPhotoNaming
    let hasName: Bool
    @State private var showCamera = false
    @State private var photoItem: PhotosPickerItem?
    @State private var isTyping = false
    @State private var draft = ""
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var title: String { hasName ? "Retake front photo" : "Snap the front for the name" }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if naming.isReading {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Reading the name...").font(.subheadline)
                }
                .frame(minHeight: 48)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("result.name.reading")
            } else {
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    snapButton
                    Button {
                        draft = ""
                        isTyping = true
                    } label: {
                        Label("Type it", systemImage: "pencil")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 48)
                    }
                    .accessibilityIdentifier("result.name.type")
                }
            }
            if let notice = naming.notice {
                Text(notice)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("result.name.notice")
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraScanSheet(title: "Snap the front",
                            hint: "Point at the product name on the front, then tap Capture.") { image in
                naming.onImage(image)
            }
        }
        .alert("Food name", isPresented: $isTyping) {
            TextField("e.g. Oat Crunch Cereal", text: $draft)
            Button("Save") { naming.onTypedName(draft) }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var snapButton: some View {
        if CameraScanStatus.current == .available {
            Button { showCamera = true } label: { snapLabel }
                .accessibilityIdentifier("result.name.snap")
        } else {
            PhotosPicker(selection: $photoItem, matching: .images, photoLibrary: .shared()) { snapLabel }
                .accessibilityIdentifier("result.name.snap")
                .onChange(of: photoItem) { _, item in
                    guard let item else { return }
                    photoItem = nil
                    Task {
                        if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                            naming.onImage(image)
                        }
                    }
                }
        }
    }

    private var snapLabel: some View {
        Label(title, systemImage: "camera")
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: 48)
    }
}

/// "Avoiding" on a card that matches the avoid list, styled like the avoided allergen chip.
struct AvoidingBadge: View {
    var body: some View {
        Label("Avoiding", systemImage: "hand.raised.fill")
            .font(.caption.weight(.bold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.red.opacity(0.2), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.red, lineWidth: 1.5))
            .fixedSize()
            .accessibilityHidden(true)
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
            analysis: MockExplainer.analysis(for: ["water", "sugar", "peanuts", "red 40", "salt"], avoiding: ["peanuts"]),
            avoiding: ["peanuts"],
            compareExplainer: MockExplainer(),
            purchaseName: "Sample"
        )
    }
}
