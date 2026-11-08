import SwiftData
import SwiftUI

/// My Shelf: every past result, saved on this phone. Pinned staples first, then newest first.
struct ShelfView: View {
    /// Read for the current explainer (Rescan, Compare) and the "I'm avoiding..." list.
    let scanModel: ScanViewModel

    @Query private var items: [SavedScan]
    @Environment(\.modelContext) private var modelContext
    @State private var search = ""
    @State private var filter: ShelfFilter = .all
    @State private var summaries = ShelfSummaryCache()
    /// The item a "Compare with…" started from, while its partner is being picked.
    @State private var compareStart: SavedScan?
    /// Set when the partner is picked; pushed once the picker sheet is gone.
    @State private var pendingPair: ShelfComparePair?
    @State private var comparePair: ShelfComparePair?
    /// The avoid list the user last acknowledged here. Nil until the Shelf is first opened.
    @AppStorage(ShelfAvoidCheck.baselineDefaultsKey) private var avoidBaseline: String?

    var body: some View {
        Group {
            if items.isEmpty {
                emptyState
            } else {
                list
            }
        }
        .navigationTitle("My Shelf")
        .navigationDestination(for: SavedScan.self) { item in
            SavedScanDetailView(item: item, scanModel: scanModel)
        }
        .navigationDestination(item: $comparePair) { pair in
            if let first = pair.first.analysis {
                CompareScreen(
                    first: first, avoiding: scanModel.avoiding, explainer: scanModel.explainer,
                    shelfSource: CompareShelfSource(id: pair.first.id, name: pair.first.name),
                    secondShelfItem: pair.second
                )
            }
        }
        .sheet(item: $compareStart, onDismiss: {
            if let pendingPair {
                comparePair = pendingPair
                self.pendingPair = nil
            }
        }) { start in
            CompareShelfPicker(excludingID: start.id, avoiding: scanModel.avoiding) { other in
                pendingPair = ShelfComparePair(first: start, second: other)
            }
        }
        .onAppear {
            if avoidBaseline == nil { avoidBaseline = ShelfAvoidCheck.encodeBaseline(scanModel.avoiding) }
        }
    }

    private var store: ShelfStore { ShelfStore(context: modelContext) }

    // MARK: Empty

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Nothing saved yet", systemImage: "books.vertical")
        } description: {
            Text("My Shelf keeps every label you explain, on this phone, so you can open it again, pin staples, and compare products.")
        } actions: {
            ScanALabelButton(identifier: "shelf.empty.scan")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shelf.empty")
    }

    // MARK: List

    private var list: some View {
        let avoiding = scanModel.avoiding
        // "Delete all" in Settings can leave deleted models in the query for one update; never read those.
        let searched = ShelfStore.shown(items.filter(\.isAlive), query: search)
        let shown = searched.filter { filter.includes($0, summary: summaries.summary(for: $0), avoiding: avoiding) }
        return List {
            if !newMatches.isEmpty {
                Section { avoidBanner }
            }
            Section {
                ShelfFilterBar(selection: $filter, counts: counts(searched, avoiding: avoiding))
                    .listRowSeparator(.hidden)
            }
            Section {
                if shown.isEmpty {
                    Text(emptyText)
                        .foregroundStyle(Color.mutedText)
                        .frame(minHeight: 48, alignment: .leading)
                        .accessibilityIdentifier("shelf.noMatches")
                }
                ForEach(shown) { item in
                    if item.isAlive {
                        row(item)
                    }
                }
            } footer: {
                if items.count > 1 {
                    Text("Swipe left on an item and tap Compare to see which of two is the better pick.")
                        .font(.footnote)
                }
            }
        }
        .accessibilityIdentifier("shelf.list")
        .searchable(text: $search, prompt: "Name or ingredient")
    }

    private func row(_ item: SavedScan) -> some View {
                    NavigationLink(value: item) {
                        ShelfRow(item: item, avoided: avoidedAllergens(item), summary: summaries.summary(for: item))
                    }
                    .accessibilityIdentifier("shelf.row")
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            try? store.delete(item)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        compareButton(item)
                    }
                    .swipeActions(edge: .leading) {
                        pinButton(item)
                    }
                    .contextMenu {
                        compareButton(item)
                        pinButton(item)
                        Button(role: .destructive) {
                            try? store.delete(item)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
    }

    private var emptyText: String {
        let query = search.trimmed
        if !query.isEmpty { return "No matches for \u{201C}\(query)\u{201D}." }
        if filter == .avoiding, scanModel.avoiding.isEmpty {
            return "Your avoid list is empty. Add foods you avoid on the Scan tab."
        }
        return filter.emptyText
    }

    private func counts(_ items: [SavedScan], avoiding: [String]) -> [ShelfFilter: Int] {
        var counts: [ShelfFilter: Int] = [:]
        for option in ShelfFilter.allCases {
            counts[option] = items.filter { option.includes($0, summary: summaries.summary(for: $0), avoiding: avoiding) }.count
        }
        return counts
    }

    // MARK: Avoid-list re-check

    /// Saved items that match the avoid list since the user last dismissed the notice.
    private var newMatches: [ShelfAvoidMatch] {
        guard let avoidBaseline else { return [] }
        return ShelfAvoidCheck.newMatches(
            in: ShelfStore.sorted(items.filter(\.isAlive)).map(\.allergenEntry),
            previous: ShelfAvoidCheck.decodeBaseline(avoidBaseline),
            current: scanModel.avoiding
        )
    }

    private func avoidedAllergens(_ item: SavedScan) -> [String] {
        AvoidMatcher.matchedAllergens(item.allergens, avoiding: scanModel.avoiding)
    }

    private var avoidBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Now matches what you avoid", systemImage: "hand.raised.fill")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach(newMatches) { match in
                Text("\(match.name): \(match.allergens.joined(separator: ", "))")
                    .font(.body)
            }
            Button("Got it") {
                avoidBaseline = ShelfAvoidCheck.encodeBaseline(scanModel.avoiding)
            }
            .frame(minHeight: 48)
            .accessibilityIdentifier("shelf.avoidBanner.dismiss")
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shelf.avoidBanner")
    }

    // MARK: Row actions

    private func pinButton(_ item: SavedScan) -> some View {
        Button {
            try? store.setPinned(item, !item.isPinned)
        } label: {
            Label(item.isPinned ? "Unpin" : "Pin as staple", systemImage: item.isPinned ? "pin.slash" : "pin")
        }
        .tint(.blue)
    }

    @ViewBuilder
    private func compareButton(_ item: SavedScan) -> some View {
        if items.count > 1, item.analysis != nil {
            Button {
                compareStart = item
            } label: {
                Label("Compare with\u{2026}", systemImage: "rectangle.split.2x1")
            }
            .tint(.indigo)
            .accessibilityIdentifier("shelf.row.compare")
        }
    }
}

/// Two Shelf items to compare, started from the Shelf.
extension SavedScan {
    /// False once deleted (for example by "Delete all"), when its properties must not be read.
    var isAlive: Bool { !isDeleted && modelContext != nil }
}

struct ShelfComparePair: Hashable {
    let first: SavedScan
    let second: SavedScan
}

extension ShelfFilter {
    @MainActor
    func includes(_ item: SavedScan, summary: ShelfRowSummary, avoiding: [String]) -> Bool {
        includes(pinned: item.isPinned, allergens: item.allergens, summary: summary, avoiding: avoiding)
    }
}

// MARK: - Filter bar

/// All / Pinned / Caution only / Matches my avoid list, with counts. Wraps onto new lines at large text sizes.
struct ShelfFilterBar: View {
    @Binding var selection: ShelfFilter
    let counts: [ShelfFilter: Int]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            menu
        } else {
            chips
        }
    }

    /// At accessibility sizes four chips would fill the screen, so the choice folds into one menu.
    private var menu: some View {
        Menu {
            Picker("Show", selection: $selection) {
                ForEach(ShelfFilter.allCases) { option in
                    Label("\(option.title) (\(counts[option] ?? 0))", systemImage: option.symbolName)
                        .tag(option)
                }
            }
        } label: {
            IconText(text: "Show: \(selection.title) (\(counts[selection] ?? 0))", systemImage: "line.3.horizontal.decrease.circle")
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Show")
        .accessibilityValue("\(selection.title), \(counts[selection] ?? 0)")
        .accessibilityIdentifier("shelf.filter.menu")
    }

    private var chips: some View {
        FlowLayout(spacing: 8) {
            ForEach(ShelfFilter.allCases) { option in
                let selected = option == selection
                let count = counts[option] ?? 0
                Button {
                    selection = option
                } label: {
                    IconText(text: "\(option.title) (\(count))", systemImage: option.symbolName)
                        .font(.subheadline.weight(selected ? .bold : .regular))
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 48)
                        .foregroundStyle(selected ? Color(.systemBackground) : Color.primary)
                        .background(selected ? Color.primary : Color(.secondarySystemBackground), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color(.separator), lineWidth: selected ? 0 : 1))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(option.title), \(count) \(count == 1 ? "item" : "items")")
                .accessibilityAddTraits(selected ? [.isSelected] : [])
                .accessibilityIdentifier("shelf.filter.\(option.rawValue)")
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Row

/// One saved item: name, verdict (color, icon, and word), flagged count, saved date, pin, and avoided allergens.
struct ShelfRow: View {
    let item: SavedScan
    let avoided: [String]
    var summary: ShelfRowSummary? = nil


    private var info: ShelfRowSummary { summary ?? ShelfRowSummary(item) }

    var body: some View {
        let info = info
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if item.isPinned {
                    Image(systemName: "pin.fill")
                        .foregroundStyle(Color.mutedText)
                }
                Text(item.name)
                    .font(.headline)
                    .multilineTextAlignment(.leading)
            }
            // Side by side when both fit on one line; otherwise stacked, so "5 flagged ingredients" never gets
            // squeezed into a narrow column next to the badge.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 8) {
                    verdictBadge(info)
                    flaggedLine(info).fixedSize()
                }
                VStack(alignment: .leading, spacing: 6) {
                    verdictBadge(info)
                    flaggedLine(info)
                }
            }
            Text("Scanned \(item.scannedAt.formatted(date: .abbreviated, time: .omitted))")
                .font(.subheadline)
                .foregroundStyle(Color.mutedText)
            if !avoided.isEmpty {
                IconText(text: "Has \(avoided.joined(separator: ", "))", systemImage: "hand.raised.fill")
                    .font(.subheadline.weight(.semibold))
            }
            if item.isStale() {
                IconText(text: "Rescan to check the recipe", systemImage: "clock.arrow.circlepath")
                    .font(.subheadline)
                    .foregroundStyle(Color.mutedText)
            }
        }
        .frame(minHeight: 48, alignment: .leading)
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(info))
    }

    @ViewBuilder
    private func verdictBadge(_ info: ShelfRowSummary) -> some View {
        if let verdict = info.verdict {
            ShelfVerdictBadge(verdict: verdict)
        }
    }

    private func flaggedLine(_ info: ShelfRowSummary) -> some View {
        IconText(text: TextWrap.keepingNumbersWithUnits(info.flaggedText),
                 systemImage: info.flaggedCount == 0 ? "checkmark" : "flag.fill")
            .font(.subheadline)
            .foregroundStyle(Color.mutedText)
    }

    private func accessibilityText(_ info: ShelfRowSummary) -> String {
        var parts = [item.name]
        if item.isPinned { parts.append("Staple") }
        if let verdict = info.verdict { parts.append("Verdict: \(verdict.title)") }
        parts.append(info.flaggedText)
        parts.append("Scanned \(item.scannedAt.formatted(date: .long, time: .omitted))")
        if !avoided.isEmpty { parts.append("Has \(avoided.joined(separator: ", ")), which you avoid") }
        if item.isStale() { parts.append("Rescan to check the recipe") }
        return parts.joined(separator: ". ")
    }
}

/// Verdict as a tinted capsule with an icon and the word, so color is never the only signal.
struct ShelfVerdictBadge: View {
    let verdict: Verdict

    var body: some View {
        IconText(text: verdict.title, systemImage: verdict.symbolName, spacing: 6)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(verdict.tint.opacity(0.22), in: Capsule())
            .overlay(Capsule().strokeBorder(verdict.tint, lineWidth: 1))
            .fixedSize()
    }
}

/// Icon and text, laid out the same everywhere. `Label` inside a List row gets the list's wide icon column,
/// which squeezes short badges.
struct IconText: View {
    let text: String
    let systemImage: String
    var spacing: CGFloat = 8

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: spacing) {
            Image(systemName: systemImage)
                .accessibilityHidden(true)
            Text(text)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
