import SwiftUI

/// Top-level navigation container.
struct RootView: View {
    @State private var scanModel = ScanViewModel(explainer: ExplainerConfig.resolve().makeExplainer())

    var body: some View {
        NavigationStack {
            ScanView(model: scanModel)
        }
    }
}

#Preview {
    RootView()
}
