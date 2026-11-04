import XCTest

/// Walks the main screens at the largest accessibility text size and checks the key controls are there,
/// reachable, and at least 48pt tall.
final class AccessibilityUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testMainScreensAtLargestTextSize() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "-UseMockExplainer", "-InMemoryShelf",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()

        // Scan: every input is reachable. Type the label (no paste prompt).
        app.tabBars.buttons["Scan"].tap()
        let camera = app.buttons["scan.camera"]
        XCTAssertTrue(camera.waitForExistence(timeout: 10))
        assertTappable(camera, in: app)
        assertTappable(app.buttons["scan.photo"], in: app)
        let editor = app.textViews["scan.labelText"]
        scrollUntilHittable(editor, in: app)
        editor.tap()
        editor.typeText("Ingredients: water, sugar, peanuts, sodium nitrite")
        let keyboardDone = app.buttons["Done"]
        if keyboardDone.exists { keyboardDone.tap() }
        assertTappable(app.buttons["scan.paste"], in: app)
        let analyze = app.buttons["scan.analyze"]
        assertTappable(analyze, in: app)
        analyze.tap()

        // Result: headline, verdict, Read aloud, filter, cards.
        let headline = app.staticTexts["result.headline"]
        XCTAssertTrue(headline.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["result.verdict"].exists)
        let verdict = app.descendants(matching: .any)["result.verdict"]
        XCTAssertTrue(verdict.label.hasPrefix("Verdict:"), "Verdict is spoken as words: \(verdict.label)")
        assertTappable(app.buttons["result.readAloud"], in: app)
        assertTappable(app.buttons["result.askMore"], in: app)

        // Ask more sheet, at the same text size.
        app.buttons["result.askMore"].tap()
        let send = app.buttons["askai.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        assertTappable(send, in: app)
        let askDone = app.buttons["askai.done"]
        XCTAssertTrue(askDone.isHittable)
        askDone.tap()
        XCTAssertTrue(app.buttons["result.askMore"].waitForExistence(timeout: 5))

        let buy = app.buttons["result.buy"]
        assertTappable(buy, in: app)
        buy.tap()
        XCTAssertTrue(app.descendants(matching: .any)["result.buy.confirm"].waitForExistence(timeout: 5))

        let worthKnowing = app.buttons["result.filter.worthKnowing"]
        assertTappable(worthKnowing, in: app)
        worthKnowing.tap()
        XCTAssertTrue(worthKnowing.isSelected)
        let all = app.buttons["result.filter.all"]
        assertTappable(all, in: app)
        all.tap()
        XCTAssertTrue(all.isSelected)
        assertTappable(app.buttons["result.card.1.header"], in: app)
        assertTappable(app.buttons["compare.open"], in: app)

        // My Shelf: the result was saved; re-open it and reach Rescan.
        app.tabBars.buttons["My Shelf"].tap()
        let row = app.buttons.matching(identifier: "shelf.row").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        assertTappable(row, in: app)
        row.tap()
        XCTAssertTrue(app.staticTexts["result.headline"].waitForExistence(timeout: 10))
        let rescan = app.buttons["shelf.detail.rescan"]
        XCTAssertTrue(rescan.waitForExistence(timeout: 5))
        assertTappable(rescan, in: app)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))

        // Purchased: totals header, the bought item, and "I ate some".
        app.tabBars.buttons["Purchased"].tap()
        let ate = app.buttons["purchased.item.ate"]
        XCTAssertTrue(ate.waitForExistence(timeout: 10))
        assertTappable(ate, in: app)
        assertTappable(app.buttons["purchased.item"], in: app)
        let footer = app.descendants(matching: .any)["purchased.footer"]
        for _ in 0..<10 where !footer.isHittable { app.swipeUp() }
        XCTAssertTrue(footer.exists)

        // Settings: A- / A+ and Delete all are reachable.
        app.tabBars.buttons["Settings"].tap()
        let larger = app.buttons["settings.textSize.larger"]
        XCTAssertTrue(larger.waitForExistence(timeout: 10))
        assertTappable(larger, in: app)
        assertTappable(app.buttons["settings.textSize.smaller"], in: app)
        let value = app.staticTexts["settings.textSize.value"]
        if !value.label.contains("smaller") {
            XCTAssertFalse(larger.isEnabled, "Already the largest size, so A+ is off")
        }
        assertTappable(app.buttons["settings.shelf.deleteAll"], in: app)
    }

    // MARK: Helpers

    /// Scrolls until the element can be tapped, then checks it is at least 48pt tall.
    private func assertTappable(_ element: XCUIElement, in app: XCUIApplication,
                                file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 5), "\(element) exists", file: file, line: line)
        scrollUntilHittable(element, in: app)
        XCTAssertTrue(element.isHittable, "\(element) is hittable", file: file, line: line)
        XCTAssertGreaterThanOrEqual(element.frame.height, 47.5, "48pt tap target: \(element)", file: file, line: line)
    }

    private func scrollUntilHittable(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<10 where !(element.exists && element.isHittable) { app.swipeUp() }
        for _ in 0..<10 where !(element.exists && element.isHittable) { app.swipeDown() }
    }
}
