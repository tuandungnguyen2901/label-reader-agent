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
            "-UseMockExplainer", "-InMemoryShelf", "-UITestDisableAnimations",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()

        // Scan: every input is reachable. Type the label (no paste prompt).
        app.tabBars.buttons["Scan"].tap()
        let camera = app.buttons["scan.camera"]
        XCTAssertTrue(camera.waitForExistence(timeout: 10))
        assertTappable(camera, in: app)
        assertTappable(app.buttons["scan.photo"], in: app)
        let editor = app.scanTextEditor()
        XCTAssertTrue(reveal(editor, in: app), "Label text editor is reachable")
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
        assertTappable(app.buttons["result.readAloud"], in: app, maxSwipes: 20)  // stacked bar sits below a long result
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

        let labelOrder = app.buttons["result.order.label"]
        assertTappable(labelOrder, in: app)
        XCTAssertTrue(tapUntilSelected(labelOrder), "Label order selected")
        let importance = app.buttons["result.order.importance"]
        assertTappable(importance, in: app)
        XCTAssertTrue(tapUntilSelected(importance), "Importance order selected")
        assertTappable(app.buttons["result.group.rest"], in: app)
        let sugarHeader = app.buttons["result.card.1.header"]
        assertTappable(sugarHeader, in: app)
        XCTAssertTrue(sugarHeader.label.contains("Added sugar, just to make it sweet"), "Plain line on the face: \(sugarHeader.label)")
        let sugarMore = app.buttons["result.card.1.more"]
        assertTappable(sugarMore, in: app)
        XCTAssertEqual(sugarMore.label, "More about sugar")
        sugarMore.tap()
        XCTAssertTrue(app.buttons["result.card.1.askMore"].waitForExistence(timeout: 5), "More opens the details")
        assertTappable(app.buttons["compare.open"], in: app)

        // My Shelf: the result was saved; re-open it and reach Rescan.
        app.tabBars.buttons["My Shelf"].tap()
        let row = app.buttons.matching(identifier: "shelf.row").firstMatch
        // The "now matches what you avoid" banner is tall at this size and pushes the row below the fold,
        // and a lazy list only creates rows near the screen, so scroll to it instead of just waiting.
        XCTAssertTrue(app.descendants(matching: .any)["shelf.list"].waitForExistence(timeout: 10))
        XCTAssertTrue(reveal(row, in: app), "Shelf row is reachable")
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
        XCTAssertTrue(reveal(footer, in: app), "Purchased footer is reachable")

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
        // Delete all sits at the bottom of a lazy Form, so it only exists once scrolled into view.
        let deleteAll = app.buttons["settings.shelf.deleteAll"]
        assertTappable(deleteAll, in: app)
        XCTAssertTrue(deleteAll.isEnabled, "A scan and a purchase are saved, so Delete all is on")
    }

    // MARK: Helpers

    /// A tap that lands while the list is still coasting from the last swipe only stops the scroll,
    /// so tap again (up to 3 times) if the button isn't selected yet.
    private func tapUntilSelected(_ element: XCUIElement) -> Bool {
        for _ in 0..<3 {
            element.tap()
            let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: element)
            if XCTWaiter().wait(for: [done], timeout: 2) == .completed { return true }
        }
        return false
    }

    /// Scrolls until the element can be tapped, then checks it is at least 48pt tall.
    /// Lazy lists only create rows near the screen, so this scrolls before expecting the element to exist.
    private func assertTappable(_ element: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 8,
                                file: StaticString = #filePath, line: UInt = #line) {
        guard reveal(element, in: app, maxSwipes: maxSwipes) else {
            XCTFail("\(element) exists and is hittable", file: file, line: line)
            return
        }
        XCTAssertGreaterThanOrEqual(element.frame.height, 47.5, "48pt tap target: \(element)", file: file, line: line)
    }

    /// Returns as soon as the element is on screen and hittable: up to 8 swipes up, then back down.
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, maxSwipes: Int = 8) -> Bool {
        func ready() -> Bool { element.exists && element.isHittable }
        if element.waitForExistence(timeout: 1), element.isHittable { return true }
        for _ in 0..<maxSwipes {
            app.swipeUp()
            if ready() { return true }
        }
        for _ in 0..<(maxSwipes * 2) {
            app.swipeDown()
            if ready() { return true }
        }
        return false
    }
}
