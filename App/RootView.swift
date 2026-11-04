import SwiftData
import SwiftUI

/// Top-level navigation container.
struct RootView: View {
    @State private var scanModel = ScanViewModel(explainer: ExplainerConfig.resolve().makeExplainer())
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        NavigationStack {
            ScanView(model: scanModel)
        }
        .onAppear {
            // Every result is saved to My Shelf on device. A failed save never blocks the result.
            let store = ShelfStore(context: modelContext)
            scanModel.onResult = { text, analysis in _ = try? store.autoSave(labelText: text, analysis: analysis) }
        }
    }
}

#Preview {
    RootView()
}
