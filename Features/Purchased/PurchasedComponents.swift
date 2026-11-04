import SwiftUI

/// The last change on Purchased that can be taken back.
@MainActor
@Observable
final class PurchasedUndo {
    private(set) var message: String?
    private var action: (() -> Void)?

    func offer(_ message: String, undo: @escaping () -> Void) {
        self.message = message
        action = undo
        AccessibilityNotification.Announcement(message).post()
    }

    func undo() {
        action?()
        clear()
    }

    func clear() {
        message = nil
        action = nil
    }
}

/// Bottom bar with the last change and an Undo button.
struct UndoBar: View {
    let undo: PurchasedUndo
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if let message = undo.message {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Text(message)
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("purchased.undo.message")
                HStack(spacing: 12) {
                    Button("Undo") { undo.undo() }
                        .font(.headline)
                        .frame(minWidth: 48, minHeight: 48)
                        .accessibilityIdentifier("purchased.undo")
                    Button {
                        undo.clear()
                    } label: {
                        Image(systemName: "xmark")
                            .frame(minWidth: 48, minHeight: 48)
                    }
                    .accessibilityLabel("Dismiss")
                    .accessibilityIdentifier("purchased.undo.dismiss")
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
    }
}

/// Minus / value / plus with 48pt buttons. Used for servings and packages.
struct AmountStepper: View {
    @Binding var value: Double
    var step: Double = 0.5
    var minimum: Double = 0.5
    var maximum: Double = 99
    /// "serving" / "package"; the text adds "s".
    var unitName: String
    var idPrefix: String

    var body: some View {
        HStack(spacing: 12) {
            button("minus", label: "Fewer", enabled: value - step >= minimum - 0.0001) { value = max(minimum, value - step) }
            Text(text)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 48)
                .accessibilityLabel(text)
                .accessibilityIdentifier("\(idPrefix).value")
            button("plus", label: "More", enabled: value + step <= maximum + 0.0001) { value = min(maximum, value + step) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(idPrefix)
    }

    private var text: String {
        "\(AmountFormat.number(value)) \(value == 1 ? unitName : unitName + "s")"
    }

    private func button(_ symbol: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3.weight(.bold))
                .frame(minWidth: 48, minHeight: 48)
                .background(Color(.secondarySystemBackground), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel("\(label) \(unitName)s")
        .accessibilityIdentifier("\(idPrefix).\(symbol)")
    }
}

/// A plain progress bar. The text next to it carries the meaning; the bar is never the only signal.
struct AmountBar: View {
    /// 0...1 fills the bar; above 1 shows full with a marker.
    let fraction: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Capsule()
            .fill(Color(.tertiarySystemFill))
            .frame(height: 12)
            .overlay(alignment: .leading) {
                GeometryReader { geo in
                    Capsule()
                        .fill(isOver ? Color.orange : Color.accentColor)
                        .frame(width: geo.size.width * min(1, max(0, fraction)))
                }
            }
            .overlay(Capsule().strokeBorder(Color(.separator), lineWidth: 1))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: fraction)
            .accessibilityHidden(true)
    }

    private var isOver: Bool { fraction > 1 }
}

/// "Source: FDA" with a link to the reference.
struct SourceLine: View {
    let text: String
    let url: URL

    var body: some View {
        Link(destination: url) {
            Label("Source: \(text)", systemImage: "link")
                .font(.footnote)
                .multilineTextAlignment(.leading)
                .frame(minHeight: 48, alignment: .leading)
        }
        .accessibilityHint("Opens the source in Safari.")
    }
}

/// "I ate some": pick servings (default 1) and log them.
struct AteSomeSheet: View {
    let item: PurchasedItem
    let onLog: (Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var servings: Double = 1

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(item.name)
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    if let size = item.nutrition?.servingSize {
                        Text("1 serving = \(size)")
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }
                    AmountStepper(value: $servings, unitName: "serving", idPrefix: "purchased.ate")
                    Button {
                        onLog(servings)
                        dismiss()
                    } label: {
                        Text("Log \(AmountFormat.servings(servings))")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color("AccentFill"))
                    .accessibilityIdentifier("purchased.ate.save")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle("I ate some")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .frame(minWidth: 48, minHeight: 48)
                        .accessibilityIdentifier("purchased.ate.cancel")
                }
            }
        }
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .sheetTextSize()
    }
}

/// Calm footer shown under every total.
struct PurchasedFooter: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("General info, not medical advice.")
            Text("Limits are for healthy adults.")
            Text("For kids, pregnancy, or a medical diet, ask a professional.")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("purchased.footer")
    }
}
