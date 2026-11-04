import SwiftUI

/// Text size, where explanations come from, and the privacy note.
struct SettingsView: View {
    @Bindable var explainer: ExplainerSettings
    @AppStorage(TextSize.stepDefaultsKey) private var textStep = 0
    @Environment(\.systemDynamicTypeSize) private var systemSize
    @FocusState private var urlFocused: Bool

    var body: some View {
        Form {
            textSizeSection
            explainerSection
            privacySection
            ShelfSettingsSection()
        }
        .navigationTitle("Settings")
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { urlFocused = false }
            }
        }
    }

    // MARK: Text size

    private var textSizeSection: some View {
        Section {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { textSizeButtons }
                VStack(spacing: 12) { textSizeButtons }
            }
            .padding(.vertical, 4)
            Text("Ingredients in plain words.")
                .font(.body)
                .accessibilityHidden(true)
            if textStep != 0 {
                Button("Back to standard") { textStep = 0 }
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("settings.textSize.reset")
            }
        } header: {
            Text("Text size")
        } footer: {
            Text("Adds to your iPhone's text size setting.")
        }
    }

    @ViewBuilder
    private var textSizeButtons: some View {
        Button {
            textStep = TextSize.clamp(textStep - 1)
        } label: {
            Text("A-")
                .font(.title3.bold())
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.bordered)
        .disabled(!TextSize.canShrink(systemSize, step: textStep))
        .accessibilityLabel("Smaller text")
        .accessibilityIdentifier("settings.textSize.smaller")

        Text(TextSize.describe(step: textStep))
            .font(.headline)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityLabel("Text size: \(TextSize.describe(step: textStep))")
            .accessibilityIdentifier("settings.textSize.value")

        Button {
            textStep = TextSize.clamp(textStep + 1)
        } label: {
            Text("A+")
                .font(.title3.bold())
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.bordered)
        .disabled(!TextSize.canGrow(systemSize, step: textStep))
        .accessibilityLabel("Larger text")
        .accessibilityIdentifier("settings.textSize.larger")
    }

    // MARK: Explanations

    private var explainerSection: some View {
        Section {
            Label(explainer.status, systemImage: explainer.config.useMock ? "tray" : "network")
                .accessibilityIdentifier("settings.explainer.status")
            Toggle("Sample answers (offline)", isOn: $explainer.demoMode)
                .frame(minHeight: 48)
                .accessibilityIdentifier("settings.explainer.demo")
            TextField("https://your-proxy.example.com", text: $explainer.proxyURLText)
                .focused($urlFocused)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .frame(minHeight: 48)
                .onSubmit { explainer.saveProxyURL() }
                .accessibilityLabel("Proxy address")
                .accessibilityIdentifier("settings.explainer.url")
            Button("Save address") {
                urlFocused = false
                explainer.saveProxyURL()
            }
            .frame(minHeight: 48)
            .accessibilityIdentifier("settings.explainer.save")
            if let message = explainer.message {
                Text(message)
                    .font(.footnote)
                    .accessibilityIdentifier("settings.explainer.message")
            }
        } header: {
            Text("Explanations")
        } footer: {
            Text("Your proxy talks to Claude. No API key lives in the app.")
        }
    }

    // MARK: Privacy

    private var privacySection: some View {
        Section("Privacy") {
            privacyRow("No account. No tracking.", icon: "person.crop.circle.badge.xmark")
            privacyRow("Photos stay on your phone.", icon: "photo")
            privacyRow("Only the label text is sent, to explain it.", icon: "text.alignleft")
        }
        .accessibilityIdentifier("settings.privacy")
    }

    private func privacyRow(_ text: String, icon: String) -> some View {
        Label(text, systemImage: icon)
            .frame(minHeight: 48, alignment: .leading)
    }
}
