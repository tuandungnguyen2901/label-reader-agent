import SwiftData
import SwiftUI

/// Top-level tabs: Scan, My Shelf, Purchased, and Settings.
struct RootView: View {
    @State private var scanModel = ScanViewModel(explainer: ExplainerConfig.resolve().makeExplainer())
    @State private var explainerSettings: ExplainerSettings?
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        TabView {
            NavigationStack {
                ScanView(model: scanModel)
            }
            .tabItem { Label("Scan", systemImage: "text.viewfinder") }

            NavigationStack {
                ShelfView(scanModel: scanModel)
            }
            .tabItem { Label("My Shelf", systemImage: "books.vertical") }

            NavigationStack {
                PurchasedView()
            }
            .tabItem { Label("Purchased", systemImage: "cart") }

            NavigationStack {
                if let explainerSettings {
                    SettingsView(explainer: explainerSettings)
                }
            }
            .tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .appTextSize()
        .onAppear {
            // Every result is saved to My Shelf on device. A failed save never blocks the result.
            guard scanModel.onResult == nil else { return }
            let store = ShelfStore(context: modelContext)
            scanModel.onResult = { text, analysis in _ = try? store.autoSave(labelText: text, analysis: analysis) }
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
