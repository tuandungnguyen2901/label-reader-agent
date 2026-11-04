import Foundation
import Observation

/// Settings for where explanations come from: your proxy, or the built-in sample answers (offline).
@MainActor
@Observable
final class ExplainerSettings {
    /// What the user typed in the proxy field (saved only when valid).
    var proxyURLText: String
    /// Built-in sample answers, no network.
    var demoMode: Bool {
        didSet {
            defaults.set(demoMode, forKey: ExplainerConfig.demoModeDefaultsKey)
            apply()
        }
    }
    /// Short message under the field after Save.
    private(set) var message: String?

    private let defaults: UserDefaults
    private let infoDictionary: [String: Any]?
    private let arguments: [String]
    private let onChange: @MainActor (ExplainerConfig) -> Void

    init(
        defaults: UserDefaults = .standard,
        infoDictionary: [String: Any]? = Bundle.main.infoDictionary,
        arguments: [String] = ProcessInfo.processInfo.arguments,
        onChange: @escaping @MainActor (ExplainerConfig) -> Void = { _ in }
    ) {
        self.defaults = defaults
        self.infoDictionary = infoDictionary
        self.arguments = arguments
        self.onChange = onChange
        self.proxyURLText = defaults.string(forKey: ExplainerConfig.proxyURLDefaultsKey) ?? ""
        self.demoMode = defaults.bool(forKey: ExplainerConfig.demoModeDefaultsKey)
    }

    var config: ExplainerConfig {
        ExplainerConfig.resolve(defaults: defaults, infoDictionary: infoDictionary, arguments: arguments)
    }

    /// One line that says what the app is using right now.
    var status: String {
        let config = config
        if !config.useMock, let url = config.proxyURL {
            return "Using your proxy: \(url.host ?? url.absoluteString)"
        }
        return "Using sample answers (offline)"
    }

    /// Saves the typed URL. Empty clears it. Only https (or http on localhost) is accepted.
    func saveProxyURL() {
        let raw = proxyURLText.trimmed
        if raw.isEmpty {
            defaults.removeObject(forKey: ExplainerConfig.proxyURLDefaultsKey)
            proxyURLText = ""
            message = "Cleared."
        } else if let url = ExplainerConfig.validURL(raw) {
            defaults.set(url.absoluteString, forKey: ExplainerConfig.proxyURLDefaultsKey)
            proxyURLText = url.absoluteString
            message = "Saved."
        } else {
            message = "Use an https:// address."
            return
        }
        apply()
    }

    private func apply() {
        onChange(config)
    }
}
