import SwiftData
import SwiftUI

/// "My Shelf" section in Settings: how many scans are saved, and "Delete all".
struct ShelfSettingsSection: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var items: [SavedScan]
    @Query private var purchased: [PurchasedItem]
    @State private var isConfirming = false

    var body: some View {
        Section {
            Button(role: .destructive) {
                isConfirming = true
            } label: {
                Label("Delete all saved scans", systemImage: "trash")
                    .frame(minHeight: 48, alignment: .leading)
            }
            .disabled(items.isEmpty && purchased.isEmpty)
            .accessibilityIdentifier("settings.shelf.deleteAll")
            .confirmationDialog("Delete all saved scans?", isPresented: $isConfirming, titleVisibility: .visible) {
                Button("Delete all", role: .destructive) {
                    try? ShelfStore(context: modelContext).deleteAll()
                    try? PurchaseTracker(context: modelContext).deleteAll()
                }
                .accessibilityIdentifier("settings.shelf.confirmDeleteAll")
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This also deletes everything in Purchased. This can't be undone.")
            }
        } header: {
            Text("My Shelf")
        } footer: {
            Text(items.count == 1 ? "1 scan saved on this phone." : "\(items.count) scans saved on this phone.")
                .accessibilityIdentifier("settings.shelf.count")
        }
    }
}
