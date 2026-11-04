import SwiftData
import SwiftUI

/// "I bought this" on a result or a Shelf item. Adds a package to Purchased, with Undo.
struct BoughtThisButton: View {
    let name: String
    let analysis: LabelAnalysis
    var shelfItemID: UUID? = nil

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var bought: PurchasedItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: buy) {
                Label("I bought this", systemImage: "cart.badge.plus")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .accessibilityHint("Adds it to Purchased, so you can log what you eat.")
            .accessibilityIdentifier("result.buy")

            if let bought, !bought.isDeleted, bought.modelContext != nil {
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    Label(confirmation(bought), systemImage: "checkmark.circle")
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("result.buy.confirm")
                    Button("Undo") { undo(bought) }
                        .font(.subheadline.weight(.semibold))
                        .frame(minWidth: 48, minHeight: 48)
                        .accessibilityHint("Takes back this purchase.")
                        .accessibilityIdentifier("result.buy.undo")
                }
            }
        }
    }

    private var tracker: PurchaseTracker { PurchaseTracker(context: modelContext) }

    private func confirmation(_ item: PurchasedItem) -> String {
        "In Purchased: \(item.packages) \(item.packages == 1 ? "package" : "packages")"
    }

    private func buy() {
        guard let item = try? tracker.buy(name: name, analysis: analysis, shelfItemID: shelfItemID) else { return }
        bought = item
        AccessibilityNotification.Announcement(confirmation(item)).post()
    }

    private func undo(_ item: PurchasedItem) {
        try? tracker.undoBuy(item)
        bought = nil
        AccessibilityNotification.Announcement("Purchase taken back").post()
    }
}
