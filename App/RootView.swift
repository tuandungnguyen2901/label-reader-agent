import SwiftData
import SwiftUI

/// Top-level tabs: Scan, My Shelf, Purchased, and Settings.
struct RootView: View {
    @State private var scanModel = ScanViewModel(explainer: ExplainerConfig.resolve().makeExplainer())
    @State private var explainerSettings: ExplainerSettings?
    @Environment(\.modelContext) private var modelContext
    @State private var tab = 0  // 0 Scan, 1 My Shelf, 2 Purchased, 3 Settings

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                ScanView(model: scanModel)
            }
            .tabItem { Label("Scan", systemImage: "text.viewfinder") }.tag(0)

            NavigationStack {
                ShelfView(scanModel: scanModel)
            }
            .tabItem { Label("My Shelf", systemImage: "books.vertical") }.tag(1)

            NavigationStack {
                PurchasedView()
            }
            .tabItem { Label("Purchased", systemImage: "cart") }.tag(2)

            NavigationStack {
                if let explainerSettings {
                    SettingsView(explainer: explainerSettings)
                }
            }
            .tabItem { Label("Settings", systemImage: "gearshape") }.tag(3)
        }
        .environment(\.openScanTab, OpenScanTabAction { tab = 0 })  // empty-state "Scan a label" buttons
        .onboarding(avoidingText: $scanModel.avoidingText) { tab = 0 }  // first-launch intro; Done goes to Scan
        .appTextSize()
        .onAppear {
            // Every result is saved to My Shelf on device. A failed save never blocks the result.
            guard scanModel.onResult == nil else { return }
            let store = ShelfStore(context: modelContext)
            // Once per launch: items still named with their old headline get a real title. Typed names stay.
            _ = try? store.retitleOldDefaults()
            let model = scanModel
            scanModel.onResult = { text, analysis in
                _ = try? store.autoSave(
                    labelText: text, analysis: analysis, frontName: model.frontPhotoName, otherText: model.frontText
                )
            }
            scanModel.onProductName = { text, name, typed in
                guard let item = try? store.item(withLabelText: text.trimmed) else { return }
                if typed { try? store.rename(item, to: name) } else { try? store.applyFrontName(item, name) }
            }
        }
        .onAppear {
            guard explainerSettings == nil else { return }
            let model = scanModel
            explainerSettings = ExplainerSettings { config in
                model.explainer = config.makeExplainer()
            }
        }
    }
}

#Preview {
    RootView()
        .modelContainer(for: [SavedScan.self, PurchasedItem.self, ServingLog.self], inMemory: true)
}
