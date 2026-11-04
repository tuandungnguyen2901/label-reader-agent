import XCTest
@testable import LabelReader

@MainActor
final class AskAIViewModelTests: XCTestCase {
    private let prompt = "Product ingredients: Water, Red 40.\n\nExplain Red 40 in plain words."

    private func makeModel(
        opener: RecordingURLOpener? = nil,
        clipboard: RecordingClipboard? = nil
    ) -> AskAIViewModel {
        AskAIViewModel(prompt: prompt, topic: "Red 40",
                       environment: AskAIEnvironment(opener: opener ?? RecordingURLOpener(),
                                                     clipboard: clipboard ?? RecordingClipboard()))
    }

    private func query(of url: URL?) -> String? {
        url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems?.first?.value }
    }

    func testNothingIsSentBeforeTheUserTaps() {
        let opener = RecordingURLOpener()
        let clipboard = RecordingClipboard()
        let model = makeModel(opener: opener, clipboard: clipboard)
        model.select(.claude)
        XCTAssertTrue(opener.opened.isEmpty)
        XCTAssertTrue(clipboard.copied.isEmpty)
        XCTAssertNil(model.status)
        XCTAssertEqual(model.prompt, prompt, "Preview shows the exact text")
    }

    func testChatGPTOpensPrefilledURLWithoutCopying() async {
        let opener = RecordingURLOpener()
        let clipboard = RecordingClipboard()
        let model = makeModel(opener: opener, clipboard: clipboard)
        await model.send()
        XCTAssertEqual(opener.opened.count, 1)
        XCTAssertTrue(opener.opened[0].absoluteString.hasPrefix("https://chatgpt.com/?q="))
        XCTAssertEqual(query(of: opener.opened.first), prompt)
        XCTAssertTrue(clipboard.copied.isEmpty)
        XCTAssertEqual(model.status, "Opened ChatGPT.")
        XCTAssertEqual(model.lastOpenedURL, opener.opened.first)
        XCTAssertEqual(model.sendTitle, "Open ChatGPT")
    }

    func testClaudeOpensPrefilledURL() async {
        let opener = RecordingURLOpener()
        let model = makeModel(opener: opener)
        model.select(.claude)
        await model.send()
        XCTAssertTrue(opener.opened.first?.absoluteString.hasPrefix("https://claude.ai/new?q=") == true)
        XCTAssertEqual(query(of: opener.opened.first), prompt)
    }

    func testGeminiCopiesThenOpensApp() async {
        let opener = RecordingURLOpener()
        let clipboard = RecordingClipboard()
        let model = makeModel(opener: opener, clipboard: clipboard)
        model.select(.gemini)
        XCTAssertEqual(model.sendTitle, "Copy and open Gemini")
        await model.send()
        XCTAssertEqual(clipboard.copied, [prompt])
        XCTAssertEqual(opener.opened, [URL(string: "https://gemini.google.com/app")!])
        XCTAssertEqual(model.status, "Prompt copied. Paste it.")
    }

    func testFailedPrefillFallsBackToCopyAndOpen() async {
        let opener = RecordingURLOpener { $0.query == nil }
        let clipboard = RecordingClipboard()
        let model = makeModel(opener: opener, clipboard: clipboard)
        model.select(.claude)
        await model.send()
        XCTAssertEqual(opener.opened.count, 2)
        XCTAssertEqual(opener.opened.last, URL(string: "https://claude.ai/new")!)
        XCTAssertEqual(clipboard.copied, [prompt])
        XCTAssertEqual(model.status, AskAIConfig.copiedMessage)
    }

    func testNothingOpensStillCopiesAndSaysSo() async {
        let opener = RecordingURLOpener { _ in false }
        let clipboard = RecordingClipboard()
        let model = makeModel(opener: opener, clipboard: clipboard)
        await model.send()
        XCTAssertEqual(clipboard.copied, [prompt])
        XCTAssertEqual(model.status, "Prompt copied. Open ChatGPT and paste it.")
        XCTAssertNil(model.lastOpenedURL)
    }

    func testChangingProviderClearsStatus() async {
        let model = makeModel()
        await model.send()
        XCTAssertNotNil(model.status)
        model.select(.gemini)
        XCTAssertNil(model.status)
    }

    func testFakeOpenerLaunchArgument() {
        XCTAssertTrue(AskAIEnvironment.resolve(arguments: ["-AskAIFakeOpener"]).showsOpenedURL)
        XCTAssertTrue(AskAIEnvironment.resolve(arguments: ["-AskAIFakeOpener"]).opener is RecordingURLOpener)
        XCTAssertFalse(AskAIEnvironment.resolve(arguments: []).showsOpenedURL)
        XCTAssertTrue(AskAIEnvironment.resolve(arguments: []).opener is SystemURLOpener)
    }
}
