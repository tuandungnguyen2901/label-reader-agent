import SwiftUI

/// Top-level tabs: Scan and Settings.
struct RootView: View {
    @State private var scanModel = ScanViewModel(explainer: ExplainerConfig.resolve().makeExplainer())
    @State private var explainerSettings: ExplainerSettings?

    var body: some View {
        TabView {
            NavigationStack {
                ScanView(model: scanModel)
            }
            .tabItem { Label("Scan", systemImage: "text.viewfinder") }

            NavigationStack {
                if let explainerSettings {
                    SettingsView(explainer: explainerSettings)
                }
            }
            .tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .appTextSize()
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
}
