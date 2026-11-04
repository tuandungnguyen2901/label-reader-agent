import Foundation

/// Where the explainer proxy lives, and whether to use the offline mock.
///
/// The app never holds an API key. It only knows the proxy URL. The proxy holds the key and calls Claude.
/// See docs/BACKEND.md for the contract.
struct ExplainerConfig: Equatable, Sendable {
    /// UserDefaults key for a proxy URL typed in Settings.
    static let proxyURLDefaultsKey = "explainer.proxyURL"
    /// UserDefaults key for demo mode (MockExplainer).
    static let demoModeDefaultsKey = "explainer.demoMode"
    /// Info.plist key for a proxy URL set at build time.
    static let proxyURLInfoKey = "LRProxyURL"
    /// Launch argument that forces the mock (used by UI tests).
    static let mockLaunchArgument = "-UseMockExplainer"

    var proxyURL: URL?
    var useMock: Bool
    /// Per-request timeout in seconds.
    var timeout: TimeInterval = 30

    /// Reads, in order: launch argument, Settings (UserDefaults), then Info.plist.
    /// Falls back to the mock when there's no valid proxy URL, so the app always works offline.
    static func resolve(
        defaults: UserDefaults = .standard,
        infoDictionary: [String: Any]? = Bundle.main.infoDictionary,
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> ExplainerConfig {
        let url = validURL(defaults.string(forKey: proxyURLDefaultsKey))
            ?? validURL(infoDictionary?[proxyURLInfoKey] as? String)
        let forcedMock = arguments.contains(mockLaunchArgument) || defaults.bool(forKey: demoModeDefaultsKey)
        return ExplainerConfig(proxyURL: url, useMock: forcedMock || url == nil)
    }

    /// Accepts only http(s) URLs with a host. Plain http is allowed only for localhost (for local proxy testing).
    static func validURL(_ raw: String?) -> URL? {
        guard let raw = raw?.trimmed, !raw.isEmpty,
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              let host = url.host, !host.isEmpty
        else { return nil }
        if scheme == "https" { return url }
        if scheme == "http", ["localhost", "127.0.0.1"].contains(host.lowercased()) { return url }
        return nil
    }

    /// Builds the explainer this config describes.
    func makeExplainer(session: URLSession = .shared) -> any LabelExplainer {
        if !useMock, let proxyURL {
            return ClaudeProxyExplainer(baseURL: proxyURL, session: session, timeout: timeout)
        }
        return MockExplainer()
    }
}
