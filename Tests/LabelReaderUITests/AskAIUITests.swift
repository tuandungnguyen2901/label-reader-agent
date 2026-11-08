import XCTest

/// Ask more: open a result, see the exact text before sharing, and hand off without leaving the app
/// (`-AskAIFakeOpener` records the URL and shows it instead of opening it).
final class AskAIUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testAskMoreShowsExactTextAndBuildsURL() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UseMockExplainer", "-AskAIFakeOpener"]
        app.launch()

        let editor = app.scanTextEditor()
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.tap()
        editor.typeText("Ingredients: water, sugar, sodium nitrite")
        app.buttons["scan.analyze"].tap()
        XCTAssertTrue(app.staticTexts["result.headline"].waitForExistence(timeout: 10))

        // Whole product.
        let askMore = app.buttons["result.askMore"]
        XCTAssertTrue(askMore.waitForExistence(timeout: 5))
        askMore.tap()

        let preview = app.staticTexts["askai.preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        let text = preview.label
        XCTAssertTrue(text.hasPrefix("Product ingredients: "), text)
        XCTAssertTrue(text.range(of: "water, sugar, sodium nitrite.", options: .caseInsensitive) != nil, text)
        XCTAssertTrue(text.hasSuffix(
            "Explain these ingredients in plain words. Which are worth knowing about, and what do regulators say about safe daily amounts?"
        ), text)
        XCTAssertTrue(app.descendants(matching: .any)["askai.privacy"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["askai.share"].exists)

        // Claude: prefilled URL.
        app.buttons["askai.provider.claude"].tap()
        XCTAssertTrue(app.buttons["askai.provider.claude"].isSelected)
        app.buttons["askai.send"].tap()
        let opened = app.staticTexts["askai.openedURL"]
        XCTAssertTrue(opened.waitForExistence(timeout: 5))
        XCTAssertTrue(opened.label.hasPrefix("https://claude.ai/new?q=Product%20ingredients%3A%20"), opened.label)
        XCTAssertFalse(opened.label.contains(" "), "URL-encoded")

        // Gemini: copy + open the app page.
        app.buttons["askai.provider.gemini"].tap()
        app.buttons["askai.send"].tap()
        let status = app.descendants(matching: .any)["askai.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertEqual(status.label, "Prompt copied. Paste it.")
        XCTAssertEqual(opened.label, "https://gemini.google.com/app")

        app.buttons["askai.done"].tap()
        XCTAssertTrue(waitForDisappearance(of: preview))

        // One ingredient card: rows start folded. "Watch for" in the verdict block opens it and scrolls to it
        // (tapping the header directly can land on the pinned action bar when the card sits behind it).
        let watchItem = app.buttons["result.watchItem.2"]
        XCTAssertTrue(watchItem.waitForExistence(timeout: 5))
        watchItem.tap()
        let cardHeader = app.buttons["result.card.2.header"]
        XCTAssertTrue(cardHeader.waitForExistence(timeout: 5))
        XCTAssertEqual(cardHeader.value as? String, "Open")
        XCTAssertEqual(app.buttons["result.card.2.more"].value as? String, "Expanded", "More reflects the jump")
        let cardAsk = app.buttons["result.card.2.askMore"]
        for _ in 0..<4 where !cardAsk.isHittable { app.swipeUp() }
        XCTAssertTrue(cardAsk.waitForExistence(timeout: 5))
        cardAsk.tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertTrue(preview.label.range(
            of: "Explain sodium nitrite in plain words. What do regulators say about safe daily amounts?",
            options: .caseInsensitive
        ) != nil, preview.label)
    }

    private func waitForDisappearance(of element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter().wait(for: [gone], timeout: timeout) == .completed
    }
}
