import SwiftUI

/// "Ask more" button for the result screen and each ingredient card. Opens the Ask an AI sheet.
struct AskMoreButton: View {
    /// What the question is about, e.g. "Red 40" or "this product".
    let topic: String
    let prompt: String
    let accessibilityID: String

    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            Label("Ask more", systemImage: "bubble.left.and.text.bubble.right")
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.leading)
                .frame(minHeight: 48)
                .padding(.horizontal, 12)
                .contentShape(Rectangle())
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("Ask more about \(topic)")
        .accessibilityHint("Pick an AI app. You see the text before anything is shared.")
        .accessibilityIdentifier(accessibilityID)
        .sheet(isPresented: $isPresented) {
            AskAISheet(prompt: prompt, topic: topic)
        }
    }
}

/// Pick ChatGPT, Claude, or Gemini, see the exact text, then send or share it. Nothing goes out until the user taps.
struct AskAISheet: View {
    @State private var model: AskAIViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @MainActor
    init(prompt: String, topic: String, environment: AskAIEnvironment? = nil) {
        _model = State(initialValue: AskAIViewModel(prompt: prompt, topic: topic, environment: environment ?? .resolve()))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Ask about \(model.topic)")
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("askai.title")
                    providerPicker
                    preview
                    actions
                    statusView
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle("Ask more")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .frame(minWidth: 48, minHeight: 48)
                        .accessibilityIdentifier("askai.done")
                }
            }
        }
        .sheetTextSize()
        .onChange(of: model.status) { _, newValue in
            if let newValue { AccessibilityNotification.Announcement(newValue).post() }
        }
    }

    // MARK: - Provider

    private var providerPicker: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: 8) {
            Text("Ask in")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            layout {
                ForEach(AskAIProvider.allCases) { provider in
                    let selected = model.provider == provider
                    Button {
                        model.select(provider)
                    } label: {
                        // Checkmark + bold, so color is not the only sign of the choice.
                        Label {
                            Text(provider.displayName)
                        } icon: {
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        }
                        .font(.body.weight(selected ? .bold : .regular))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .padding(.horizontal, 8)
                        .foregroundStyle(selected ? Color(.systemBackground) : Color.primary)
                        .background(selected ? Color.primary : Color(.secondarySystemBackground),
                                    in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(provider.displayName)
                    .accessibilityAddTraits(selected ? [.isSelected] : [])
                    .accessibilityIdentifier("askai.provider.\(provider.rawValue)")
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: - Preview

    private var preview: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Text that will be shared")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(model.prompt)
                .font(.body)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(.separator), lineWidth: 1))
                .accessibilityIdentifier("askai.preview")
            Label("Only this text is shared. No photos.", systemImage: "lock")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("askai.privacy")
        }
    }

    // MARK: - Actions

    private var actions: some View {
        VStack(spacing: 12) {
            Button {
                Task { await model.send() }
            } label: {
                Label(model.sendTitle, systemImage: "arrow.up.forward.app")
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color("AccentFill"))
            .disabled(model.isSending)
            .accessibilityHint(model.sendHint)
            .accessibilityIdentifier("askai.send")

            ShareLink(item: model.prompt) {
                Label("Share text", systemImage: "square.and.arrow.up")
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .accessibilityHint("Opens the share sheet with this text.")
            .accessibilityIdentifier("askai.share")
        }
    }

    @ViewBuilder
    private var statusView: some View {
        if let status = model.status {
            Label(status, systemImage: status == AskAIConfig.copiedMessage ? "doc.on.clipboard" : "info.circle")
                .font(.body.weight(.semibold))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(status)
                .accessibilityIdentifier("askai.status")
        }
        if model.showsOpenedURL, let url = model.lastOpenedURL {
            Text(url.absoluteString)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("askai.openedURL")
        }
    }
}

#Preview {
    AskAISheet(
        prompt: AskAIPromptBuilder().prompt(ingredients: ["Water", "Sugar", "Red 40"], focus: "Red 40"),
        topic: "Red 40",
        environment: AskAIEnvironment(opener: RecordingURLOpener(), clipboard: RecordingClipboard(), showsOpenedURL: true)
    )
}
