import SwiftData
import SwiftUI

/// The Shelf item a Compare starts from: its id (left out of the picker) and its saved name.
struct CompareShelfSource: Equatable {
    let id: UUID
    let name: String
}

/// Pick the other product from My Shelf. Pinned staples first, searchable, and uses the stored result (no API call).
struct CompareShelfPicker: View {
    /// Left out of the list (the product already on the other side).
    let excludingID: UUID?
    let avoiding: [String]
    let onPick: (SavedScan) -> Void

    @Query private var items: [SavedScan]
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var unreadable = false

    var body: some View {
        let choices = ShelfStore.sorted(items).filter { $0.id != excludingID }
        let shown = choices.filter { ShelfStore.matches($0, query: search) }
        NavigationStack {
            Group {
                if choices.isEmpty {
                    ContentUnavailableView {
                        Label("Nothing else on your Shelf", systemImage: "books.vertical")
                    } description: {
                        Text("Scan, pick, or paste the other product instead.")
                    }
                    .accessibilityIdentifier("compare.shelf.empty")
                } else {
                    List {
                        if unreadable {
                            Label("Can't open that one. Rescan it from My Shelf.", systemImage: "exclamationmark.triangle")
                                .font(.callout)
                        }
                        if shown.isEmpty {
                            Text("No matches for \u{201C}\(search.trimmed)\u{201D}.")
                                .foregroundStyle(.secondary)
                                .frame(minHeight: 48, alignment: .leading)
                        }
                        ForEach(shown) { item in
                            Button {
                                guard item.analysis != nil else { unreadable = true; return }
                                onPick(item)
                                dismiss()
                            } label: {
                                ShelfRow(item: item, avoided: AvoidMatcher.matchedAllergens(item.allergens, avoiding: avoiding))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Compares with this product.")
                            .accessibilityAddTraits(.isButton)
                            .accessibilityIdentifier("compare.shelf.row")
                        }
                    }
                    .accessibilityIdentifier("compare.shelf.list")
                    .searchable(text: $search, prompt: "Name or ingredient")
                }
            }
            .navigationTitle("Pick from My Shelf")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .frame(minWidth: 48, minHeight: 48)
                        .accessibilityIdentifier("compare.shelf.cancel")
                }
            }
        }
        .sheetTextSize()
    }
}
