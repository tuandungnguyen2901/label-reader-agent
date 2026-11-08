import SwiftData
import SwiftUI

/// What the result's action bar can do. Optional pieces are hidden when nil.
struct ResultActions {
    var analysis: LabelAnalysis
    var avoiding: [String]
    var isSample: Bool
    /// "I bought this" with this name. Nil hides it.
    var purchaseName: String?
    var purchaseShelfItemID: UUID?
    /// "Compare" with this explainer. Nil hides it.
    var compareExplainer: (any LabelExplainer)?
    var compareShelfSource: CompareShelfSource?
}

/// One bar for every result action: I bought this, Compare, Read aloud, Ask more.
///
/// Normally a row of equal buttons (icon over a word) pinned to the bottom of the screen.
/// At accessibility text sizes it's a stack of full-width buttons that scrolls with the result,
/// so it never covers most of the screen.
struct ResultActionBar: View {
    let actions: ResultActions
    /// True at accessibility sizes: full-width rows instead of a pinned row of icons.
    let stacked: Bool

    @Environment(\.modelContext) private var modelContext
    @State private var bought: PurchasedItem?
    @State private var saveCount = 0
    @State private var isAsking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let bought, !bought.isDeleted, bought.modelContext != nil {
                boughtConfirmation(bought)
            }
            let layout = stacked
                ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
            layout {
                if actions.purchaseName != nil { buyButton }
                if let explainer = actions.compareExplainer { compareButton(explainer) }
                ReadAloudButton(analysis: actions.analysis, isSample: actions.isSample, stacked: stacked)
                askButton
            }
        }
        // A light tap you can feel when the purchase is saved.
        .sensoryFeedback(.impact(weight: .light), trigger: saveCount)
        .sheet(isPresented: $isAsking) {
            AskAISheet(prompt: AskAIPromptBuilder().prompt(for: actions.analysis), topic: "this product")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Actions")
        .accessibilityIdentifier("result.actions")
    }

    // MARK: - I bought this

    private var buyButton: some View {
        Button(action: buy) {
            ResultActionLabel(title: "I bought this", systemImage: "cart.badge.plus", stacked: stacked,
                              shortTitle: "Bought it")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("I bought this")
        .accessibilityHint("Adds it to Purchased, so you can log what you eat.")
        .accessibilityIdentifier("result.buy")
    }

    private func boughtConfirmation(_ item: PurchasedItem) -> some View {
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Label(confirmation(item), systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("result.buy.confirm")
            Button("Undo") { undo(item) }
                .font(.subheadline.weight(.semibold))
                .frame(minWidth: 48, minHeight: 48)
                .contentShape(Rectangle())
                .accessibilityHint("Takes back this purchase.")
                .accessibilityIdentifier("result.buy.undo")
        }
    }

    private var tracker: PurchaseTracker { PurchaseTracker(context: modelContext) }

    private func confirmation(_ item: PurchasedItem) -> String {
        "In Purchased: \(item.packages) \(item.packages == 1 ? "package" : "packages")"
    }

    private func buy() {
        guard let name = actions.purchaseName,
              let item = try? tracker.buy(name: name, analysis: actions.analysis, shelfItemID: actions.purchaseShelfItemID)
        else { return }
        bought = item
        saveCount += 1
        AccessibilityNotification.Announcement(confirmation(item)).post()
    }

    private func undo(_ item: PurchasedItem) {
        try? tracker.undoBuy(item)
        bought = nil
        AccessibilityNotification.Announcement("Purchase taken back").post()
    }

    // MARK: - Compare, Ask more

    private func compareButton(_ explainer: any LabelExplainer) -> some View {
        NavigationLink {
            CompareScreen(first: actions.analysis, avoiding: actions.avoiding, explainer: explainer,
                          shelfSource: actions.compareShelfSource)
        } label: {
            ResultActionLabel(title: "Compare", systemImage: "rectangle.split.2x1", stacked: stacked)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Compare with another product")
        .accessibilityHint("Scan, pick, paste, or choose from My Shelf a second product to see which one is the better pick.")
        .accessibilityIdentifier("compare.open")
    }

    private var askButton: some View {
        Button { isAsking = true } label: {
            ResultActionLabel(title: "Ask more", systemImage: "bubble.left.and.text.bubble.right", stacked: stacked)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ask more about this product")
        .accessibilityHint("Pick an AI app. You see the text before anything is shared.")
        .accessibilityIdentifier("result.askMore")
    }
}

/// The look shared by every action: same size, same shape, so the bar reads as one control.
struct ResultActionLabel: View {
    let title: String
    let systemImage: String
    let stacked: Bool
    var isActive: Bool = false
    /// Used in the row when the title won't fit on one line, so it never wraps as "I bought / this".
    var shortTitle: String? = nil

    var body: some View {
        Group {
            if stacked {
                Label(title, systemImage: systemImage)
                    .font(.headline)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 4) {
                    Image(systemName: systemImage)
                        .font(.title3)
                        .frame(height: 24)
                    // The full title on one line if it fits, else the short one, else wrap as a last resort.
                    ViewThatFits(in: .horizontal) {
                        Text(title).fixedSize()
                        if let shortTitle { Text(shortTitle).fixedSize() }
                        Text(shortTitle ?? title)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                    }
                    .font(.footnote.weight(.semibold))
                    .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 56)
                .padding(.vertical, 4)
                .padding(.horizontal, 2)
            }
        }
        .foregroundStyle(isActive ? Color(.systemBackground) : Color.primary)
        .background(isActive ? Color.primary : Color(.secondarySystemBackground),
                    in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(.separator), lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 12))
    }
}
