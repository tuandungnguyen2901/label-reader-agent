import SwiftData
import SwiftUI

/// My Shelf: every past result, saved on this phone. Pinned staples first, then newest first.
struct ShelfView: View {
    /// Read for the current explainer (Rescan) and the "I'm avoiding..." list.
    let scanModel: ScanViewModel

    @Query private var items: [SavedScan]
    @Environment(\.modelContext) private var modelContext
    @State private var search = ""
    /// The avoid list the user last acknowledged here. Nil until the Shelf is first opened.
    @AppStorage(ShelfAvoidCheck.baselineDefaultsKey) private var avoidBaseline: String?

    var body: some View {
        let shown = ShelfStore.shown(items, query: search)
        Group {
            if items.isEmpty {
                ContentUnavailableView {
                    Label("Nothing saved yet", systemImage: "books.vertical")
                } description: {
                    Text("Every label you explain is saved here, on this phone.")
                }
                .accessibilityIdentifier("shelf.empty")
            } else {
                List {
                    if !newMatches.isEmpty {
                        Section { avoidBanner }
                    }
                    Section {
                        if shown.isEmpty {
                            Text("No matches for \u{201C}\(search.trimmed)\u{201D}.")
                                .foregroundStyle(.secondary)
                                .frame(minHeight: 48, alignment: .leading)
                                .accessibilityIdentifier("shelf.noMatches")
                        }
                        ForEach(shown) { item in
                            NavigationLink(value: item) {
                                ShelfRow(item: item, avoided: avoidedAllergens(item))
                            }
                            .accessibilityIdentifier("shelf.row")
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    try? store.delete(item)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                            .swipeActions(edge: .leading) {
                                pinButton(item)
                            }
                            .contextMenu {
                                pinButton(item)
                                Button(role: .destructive) {
                                    try? store.delete(item)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
                .accessibilityIdentifier("shelf.list")
                .searchable(text: $search, prompt: "Name or ingredient")
            }
        }
        .navigationTitle("My Shelf")
        .navigationDestination(for: SavedScan.self) { item in
            SavedScanDetailView(item: item, scanModel: scanModel)
        }
        .onAppear {
            if avoidBaseline == nil { avoidBaseline = ShelfAvoidCheck.encodeBaseline(scanModel.avoiding) }
        }
    }

    private var store: ShelfStore { ShelfStore(context: modelContext) }

    // MARK: Avoid-list re-check

    /// Saved items that match the avoid list since the user last dismissed the notice.
    private var newMatches: [ShelfAvoidMatch] {
        guard let avoidBaseline else { return [] }
        return ShelfAvoidCheck.newMatches(
            in: ShelfStore.sorted(items).map(\.allergenEntry),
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

    private func pinButton(_ item: SavedScan) -> some View {
        Button {
            try? store.setPinned(item, !item.isPinned)
        } label: {
            Label(item.isPinned ? "Unpin" : "Pin as staple", systemImage: item.isPinned ? "pin.slash" : "pin")
        }
        .tint(.blue)
    }
}

/// One saved item: name, date, staple pin, verdict, and any allergens the user avoids.
struct ShelfRow: View {
    let item: SavedScan
    let avoided: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if item.isPinned {
                    Image(systemName: "pin.fill")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                Text(item.name)
                    .font(.headline)
            }
            Text("Scanned \(item.scannedAt.formatted(date: .abbreviated, time: .omitted))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if !avoided.isEmpty {
                Label("Has \(avoided.joined(separator: ", "))", systemImage: "hand.raised.fill")
                    .font(.subheadline.weight(.semibold))
            }
            if item.isStale() {
                Label("Rescan to check the recipe", systemImage: "clock.arrow.circlepath")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: 48, alignment: .leading)
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        var parts = [item.name]
        if item.isPinned { parts.append("Staple") }
        parts.append("Scanned \(item.scannedAt.formatted(date: .long, time: .omitted))")
        if !avoided.isEmpty { parts.append("Has \(avoided.joined(separator: ", ")), which you avoid") }
        if item.isStale() { parts.append("Rescan to check the recipe") }
        return parts.joined(separator: ". ")
    }
}
