import Foundation
import UIKit

/// Opens a URL outside the app. Injected so tests can check the URL instead of leaving the app.
@MainActor
protocol AskAIURLOpening: AnyObject {
    /// Returns true if the URL opened.
    func open(_ url: URL) async -> Bool
}

/// Puts text on the clipboard. Injected so tests don't touch the real pasteboard.
@MainActor
protocol AskAIClipboard: AnyObject {
    func copy(_ text: String)
}

final class SystemURLOpener: AskAIURLOpening {
    func open(_ url: URL) async -> Bool {
        await UIApplication.shared.open(url)
    }
}

final class SystemClipboard: AskAIClipboard {
    func copy(_ text: String) {
        UIPasteboard.general.string = text
    }
}

/// Records URLs instead of opening them. Used by unit tests and by UI tests via `-AskAIFakeOpener`.
final class RecordingURLOpener: AskAIURLOpening {
    private(set) var opened: [URL] = []
    /// What `open` reports. A closure so tests can fail only some URLs.
    var result: (URL) -> Bool

    init(result: @escaping (URL) -> Bool = { _ in true }) {
        self.result = result
    }

    func open(_ url: URL) async -> Bool {
        opened.append(url)
        return result(url)
    }
}

final class RecordingClipboard: AskAIClipboard {
    private(set) var copied: [String] = []

    func copy(_ text: String) {
        copied.append(text)
    }
}

/// What the Ask more sheet uses to hand off a prompt.
@MainActor
struct AskAIEnvironment {
    /// Launch argument for UI tests: record URLs instead of opening them, and show the URL on screen.
    static let fakeOpenerLaunchArgument = "-AskAIFakeOpener"

    var config: AskAIConfig = .standard
    var opener: any AskAIURLOpening
    var clipboard: any AskAIClipboard
    /// When true, the sheet shows the URL it would have opened (UI tests only).
    var showsOpenedURL = false

    static func resolve(arguments: [String] = ProcessInfo.processInfo.arguments) -> AskAIEnvironment {
        if arguments.contains(fakeOpenerLaunchArgument) {
            return AskAIEnvironment(opener: RecordingURLOpener(), clipboard: RecordingClipboard(), showsOpenedURL: true)
        }
        return AskAIEnvironment(opener: SystemURLOpener(), clipboard: SystemClipboard())
    }
}
