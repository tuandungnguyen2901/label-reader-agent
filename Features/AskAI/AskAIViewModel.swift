import Foundation
import Observation

/// Drives the Ask more sheet: one fixed prompt, a provider choice, and a user-initiated send.
///
/// Nothing leaves the app until the user taps send or share. Only the prompt text is handed off.
@MainActor
@Observable
final class AskAIViewModel {
    /// The exact text that will be shared. Shown in the preview.
    let prompt: String
    /// What the question is about, e.g. "Red 40" or "this product".
    let topic: String
    var provider: AskAIProvider = .chatGPT
    /// Short result of the last send, e.g. "Prompt copied. Paste it."
    private(set) var status: String?
    /// The last URL that opened (shown on screen only in UI test mode).
    private(set) var lastOpenedURL: URL?
    private(set) var isSending = false

    let showsOpenedURL: Bool
    private let config: AskAIConfig
    private let opener: any AskAIURLOpening
    private let clipboard: any AskAIClipboard

    init(prompt: String, topic: String, environment: AskAIEnvironment) {
        self.prompt = prompt
        self.topic = topic
        self.config = environment.config
        self.opener = environment.opener
        self.clipboard = environment.clipboard
        self.showsOpenedURL = environment.showsOpenedURL
    }

    /// Title for the send button.
    var sendTitle: String {
        config.handoff(for: provider, prompt: prompt)?.needsCopy == true
            ? "Copy and open \(provider.displayName)"
            : "Open \(provider.displayName)"
    }

    var sendHint: String {
        config.handoff(for: provider, prompt: prompt)?.needsCopy == true
            ? "Copies the text, then opens \(provider.displayName). Paste it there."
            : "Opens \(provider.displayName) with this text filled in."
    }

    func select(_ provider: AskAIProvider) {
        self.provider = provider
        status = nil
    }

    /// Prefills when the provider supports it. Otherwise, or if opening fails, copies the prompt and opens
    /// the provider's app page.
    func send() async {
        guard !isSending else { return }
        isSending = true
        defer { isSending = false }
        status = nil
        let name = provider.displayName

        guard let handoff = config.handoff(for: provider, prompt: prompt) else {
            clipboard.copy(prompt)
            status = "Prompt copied. Open \(name) and paste it."
            return
        }

        if !handoff.needsCopy, await open(handoff.url) {
            status = "Opened \(name)."
            return
        }

        clipboard.copy(prompt)
        let fallback = handoff.needsCopy ? handoff.url : config.fallbackURL(for: provider)
        if let fallback, await open(fallback) {
            status = AskAIConfig.copiedMessage
        } else {
            status = "Prompt copied. Open \(name) and paste it."
        }
    }

    private func open(_ url: URL) async -> Bool {
        let opened = await opener.open(url)
        if opened { lastOpenedURL = url }
        return opened
    }
}
