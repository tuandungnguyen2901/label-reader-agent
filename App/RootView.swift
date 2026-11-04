import SwiftUI

/// Top-level navigation container. Feature screens are added in later tasks.
struct RootView: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Image(systemName: "text.viewfinder")
                    .font(.largeTitle)
                    .accessibilityHidden(true)
                Text("Label Reader")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("Scan a label. Know what's in it.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding()
            .accessibilityIdentifier("root.welcome")
        }
    }
}

#Preview {
    RootView()
}
