import SwiftUI

/// "Reading the label..." with a spinner and Stop. Side by side normally; stacked at accessibility text sizes
/// so the words never get squeezed next to the button.
struct ProgressRow: View {
    let text: String
    let stopID: String
    let onStop: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    ProgressView()
                    Text(text)
                }
                stopButton
            }
        } else {
            HStack(spacing: 12) {
                ProgressView()
                Text(text)
                Spacer()
                stopButton
            }
        }
    }

    private var stopButton: some View {
        Button("Stop", action: onStop)
            .frame(minWidth: 48, minHeight: 48)
            .accessibilityHint("Stops reading the label.")
            .accessibilityIdentifier(stopID)
    }
}
