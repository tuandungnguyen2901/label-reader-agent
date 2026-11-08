import SwiftData
import SwiftUI

/// A saved result, opened offline from the stored JSON. No explainer call.
struct SavedScanDetailView: View {
    let item: SavedScan
    let scanModel: ScanViewModel

    @Environment(\.modelContext) private var modelContext
    @State private var rescan: RescanViewModel?
    @State private var isRenaming = false
    @State private var draftName = ""
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if !isAlive {
                // Deleted elsewhere (for example "Delete all" in Settings) while open.
                ContentUnavailableView("Deleted", systemImage: "trash", description: Text("This scan is gone."))
            } else if let analysis = item.analysis {
                // At accessibility sizes a pinned bottom bar would cover most of the screen, so it scrolls with the result.
                let inline = dynamicTypeSize.isAccessibilitySize
                ResultView(
                    analysis: analysis, avoiding: scanModel.avoiding, compareExplainer: scanModel.explainer,
                    purchaseName: item.name, purchaseShelfItemID: item.id,
                    compareShelfSource: CompareShelfSource(id: item.id, name: item.name),
                    topContent: inline ? AnyView(infoBar(analysis, inline: true)) : nil,
                    productName: item.name,
                    scannedText: item.labelText
                )
                    .safeAreaInset(edge: .bottom) {
                        if !inline { infoBar(analysis, inline: false) }
                    }
            } else {
                ContentUnavailableView {
                    Label("Can't open this one", systemImage: "exclamationmark.triangle")
                } description: {
                    Text("Rescan the label to see it again.")
                }
            }
        }
        .toolbar {
            if isAlive {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            draftName = item.name
                            isRenaming = true
                        } label: {
                            Label("Rename", systemImage: "pencil")
                        }
                        .accessibilityIdentifier("shelf.detail.rename")
                        Button {
                            try? store.setPinned(item, !item.isPinned)
                        } label: {
                            Label(item.isPinned ? "Unpin" : "Pin as staple", systemImage: item.isPinned ? "pin.slash" : "pin")
                        }
                        .accessibilityIdentifier("shelf.detail.pin")
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                            .frame(minWidth: 48, minHeight: 48)
                    }
                    .accessibilityIdentifier("shelf.detail.more")
                }
            }
        }
        .alert("Rename", isPresented: $isRenaming) {
            TextField("Name", text: $draftName)
                .accessibilityIdentifier("shelf.detail.nameField")
            Button("Save") { try? store.rename(item, to: draftName) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Give it a name you'll know.")
        }
        .sheet(isPresented: rescanPresented) {
            if let rescan {
                RescanView(model: rescan)
            }
        }
    }

    private var store: ShelfStore { ShelfStore(context: modelContext) }

    /// False once the item is deleted elsewhere, so its properties are never read after that.
    private var isAlive: Bool { !item.isDeleted && item.modelContext != nil }

    private var rescanPresented: Binding<Bool> {
        Binding(get: { rescan != nil }, set: { if !$0 { rescan?.cancel(); rescan = nil } })
    }

    private func infoBar(_ analysis: LabelAnalysis, inline: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.headline)
                    .accessibilityIdentifier("shelf.detail.name")
                Text("Scanned \(item.scannedAt.formatted(date: .abbreviated, time: .omitted))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Scanned \(item.scannedAt.formatted(date: .long, time: .omitted))")
                    .accessibilityIdentifier("shelf.detail.scannedDate")
                if item.isStale() {
                    Label("Rescan to check the recipe", systemImage: "clock.arrow.circlepath")
                        .font(.subheadline.weight(.semibold))
                        .accessibilityIdentifier("shelf.detail.stale")
                }
            }
            Button {
                startRescan(analysis)
            } label: {
                Label("Rescan", systemImage: "arrow.triangle.2.circlepath.camera")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color("AccentFill"))
            .accessibilityHint("Scan the label again and see what changed.")
            .accessibilityIdentifier("shelf.detail.rescan")
        }
        .padding(.horizontal, inline ? 0 : 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(inline ? AnyShapeStyle(Color.clear) : AnyShapeStyle(.bar))
    }

    private func startRescan(_ analysis: LabelAnalysis) {
        let item = item
        let store = store
        rescan = RescanViewModel(
            oldAnalysis: analysis,
            savedLabelText: item.labelText,
            explainer: scanModel.explainer,
            avoiding: scanModel.avoiding,
            onSave: { text, newAnalysis in try? store.replace(item, labelText: text, analysis: newAnalysis) }
        )
    }
}
