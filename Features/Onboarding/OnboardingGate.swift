import Foundation

/// Decides when the first-launch intro shows.
///
/// Shown once, then never again unless Settings > "Show intro again" clears the flag.
/// UI tests never see it unless they ask for it with `-ShowOnboarding`.
enum OnboardingGate {
    /// UserDefaults / @AppStorage key: true once the intro was finished or skipped.
    static let seenDefaultsKey = "onboarding.seen"
    /// Bumped by Settings > "Show intro again". Any change shows the intro.
    static let replayDefaultsKey = "onboarding.replay"
    /// Forces the intro on, even if it was seen. Used by the onboarding UI test.
    static let showArgument = "-ShowOnboarding"
    /// Keeps the intro off.
    static let skipArgument = "-SkipOnboarding"
    /// Any of these means a test launch, so the intro stays out of the way.
    static let testArguments: Set<String> = [
        skipArgument,
        "-UseMockExplainer",
        "-InMemoryShelf",
        "-AskAIFakeOpener",
        "-UITestSilentSpeech",
        "-UITestSamplePhoto",
        "-UITestCameraUnsupported",
        "-UITestDisableAnimations",
    ]

    /// True when the intro should cover the app at launch.
    static func shouldShow(seen: Bool,
                           arguments: [String] = ProcessInfo.processInfo.arguments,
                           environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        if arguments.contains(showArgument) { return true }
        if isTestLaunch(arguments: arguments, environment: environment) { return false }
        return !seen
    }

    static func isTestLaunch(arguments: [String], environment: [String: String]) -> Bool {
        // Unit tests run inside the app; keep the intro out of the host app too.
        if environment["XCTestConfigurationFilePath"] != nil { return true }
        return arguments.contains { testArguments.contains($0) || $0.hasPrefix("-UITest") }
    }
}

/// Reads and edits the "I'm avoiding..." text. It stays the same free text the Scan screen saves
/// (`ScanViewModel.avoidingDefaultsKey`), items joined with ", ", so both screens agree.
@MainActor
enum AvoidListText {
    /// One-tap choices on the intro.
    static let presets = ["Vegan", "Vegetarian", "Gluten", "Peanuts", "Tree nuts",
                          "Milk", "Soy", "Eggs", "Sesame", "Low sugar"]

    static func items(_ text: String) -> [String] { ScanViewModel.parseAvoiding(text) }

    static func contains(_ text: String, _ item: String) -> Bool {
        items(text).contains { $0.caseInsensitiveCompare(item.trimmed) == .orderedSame }
    }

    /// Adds the item if missing, removes it if there. Keeps the order of everything else.
    static func toggling(_ item: String, in text: String) -> String {
        contains(text, item) ? removing(item, from: text) : adding(item, to: text)
    }

    /// Adds one or more items (free text may hold several, e.g. "kiwi, mustard"). Skips ones already there.
    static func adding(_ entry: String, to text: String) -> String {
        var list = items(text)
        for item in items(entry) where !list.contains(where: { $0.caseInsensitiveCompare(item) == .orderedSame }) {
            list.append(item)
        }
        return list.joined(separator: ", ")
    }

    static func removing(_ item: String, from text: String) -> String {
        items(text)
            .filter { $0.caseInsensitiveCompare(item.trimmed) != .orderedSame }
            .joined(separator: ", ")
    }

    /// Items the user typed that aren't one of the presets, shown as their own chips.
    static func customItems(_ text: String) -> [String] {
        items(text).filter { item in
            !presets.contains { $0.caseInsensitiveCompare(item) == .orderedSame }
        }
    }
}
