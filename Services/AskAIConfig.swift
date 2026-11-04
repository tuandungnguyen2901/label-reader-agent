import Foundation

/// An AI chat app the user can hand a prompt to. No API keys, no SDKs: we only open a URL.
enum AskAIProvider: String, CaseIterable, Identifiable, Sendable {
    case chatGPT
    case claude
    case gemini

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .chatGPT: "ChatGPT"
        case .claude: "Claude"
        case .gemini: "Gemini"
        }
    }
}

/// How to hand a prompt to a provider.
enum AskAIHandoff: Equatable, Sendable {
    /// Open this URL. The prompt is already filled in.
    case prefill(URL)
    /// Copy the prompt to the clipboard, then open this URL. Show `AskAIConfig.copiedMessage`.
    case copyAndOpen(URL)

    var url: URL {
        switch self {
        case .prefill(let url), .copyAndOpen(let url): url
        }
    }

    var needsCopy: Bool {
        if case .copyAndOpen = self { return true }
        return false
    }
}

/// The one place that knows each provider's URL format.
struct AskAIConfig: Equatable, Sendable {
    struct Endpoint: Equatable, Sendable {
        /// Base URL that accepts the prompt as a query item, or nil if prefill isn't supported.
        var prefillBase: String?
        /// Query item name for the prompt.
        var queryName: String
        /// Opened when prefill isn't supported or fails.
        var fallback: String
    }

    static let copiedMessage = "Prompt copied. Paste it."

    /// Longer URLs are risky (some browsers and servers truncate them), so we copy + open instead.
    var maxURLLength: Int = 16_000

    var endpoints: [AskAIProvider: Endpoint] = [
        .chatGPT: Endpoint(prefillBase: "https://chatgpt.com/", queryName: "q", fallback: "https://chatgpt.com/"),
        .claude: Endpoint(prefillBase: "https://claude.ai/new", queryName: "q", fallback: "https://claude.ai/new"),
        .gemini: Endpoint(prefillBase: nil, queryName: "q", fallback: "https://gemini.google.com/app"),
    ]

    static let standard = AskAIConfig()

    /// Characters left as-is in a query value (RFC 3986 unreserved). Everything else is percent-encoded,
    /// including `&`, `=`, `+`, `?`, `#`, and spaces (as `%20`).
    static let queryValueAllowed = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    static func encodeQueryValue(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? ""
    }

    /// The prefilled URL, or nil if this provider doesn't support prefill or the URL would be too long.
    func prefillURL(for provider: AskAIProvider, prompt: String) -> URL? {
        guard let endpoint = endpoints[provider], let base = endpoint.prefillBase else { return nil }
        let encoded = Self.encodeQueryValue(prompt)
        guard !encoded.isEmpty else { return nil }
        let separator = base.contains("?") ? "&" : "?"
        let raw = base + separator + endpoint.queryName + "=" + encoded
        guard raw.count <= maxURLLength else { return nil }
        return URL(string: raw)
    }

    func fallbackURL(for provider: AskAIProvider) -> URL? {
        endpoints[provider].flatMap { URL(string: $0.fallback) }
    }

    /// Prefill when we can; otherwise copy + open the provider's app page.
    func handoff(for provider: AskAIProvider, prompt: String) -> AskAIHandoff? {
        if let url = prefillURL(for: provider, prompt: prompt) { return .prefill(url) }
        return fallbackURL(for: provider).map(AskAIHandoff.copyAndOpen)
    }
}
