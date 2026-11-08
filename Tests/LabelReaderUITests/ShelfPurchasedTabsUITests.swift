import XCTest

/// Empty states, Shelf rows and filters, Compare from a Shelf swipe, and the Purchased overview.
final class ShelfPurchasedTabsUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Both empty tabs say what they're for and send you to Scan.
    @MainActor
    func testEmptyStatesOpenTheScanTab() throws {
        let app = launch()
        let shelfTab = app.tabBars.buttons["My Shelf"]
        XCTAssertTrue(shelfTab.waitForExistence(timeout: 20))
        shelfTab.tap()
        XCTAssertTrue(app.descendants(matching: .any)["shelf.empty"].waitForExistence(timeout: 10))
        saveScreenshot("shelf-empty", app: app)
        let shelfScan = app.buttons["shelf.empty.scan"]
        XCTAssertTrue(shelfScan.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(shelfScan.frame.height, 47.5, "48pt tap target")
        shelfScan.tap()
        XCTAssertTrue(scanTabShowing(app), "Scan tab is showing")

        app.tabBars.buttons["Purchased"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["purchased.empty"].waitForExistence(timeout: 10))
        saveScreenshot("purchased-empty", app: app)
        let purchasedScan = app.buttons["purchased.empty.scan"]
        XCTAssertTrue(purchasedScan.waitForExistence(timeout: 5))
        purchasedScan.tap()
        XCTAssertTrue(scanTabShowing(app), "Scan tab is showing")
    }

    /// Rows show verdict and flagged count, filters narrow the list, and a swipe starts Compare.
    @MainActor
    func testShelfRowsFiltersAndCompareFromSwipe() throws {
        let app = launch()
        // Red 40 is a "watch" flag in MockExplainer → caution. Oats and salt → good.
        // The brand before the list gives each a product title (never the verdict headline).
        explain("Kraft Ingredients: water, sugar, red 40", in: app)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        explain("Quaker Ingredients: oats, salt", in: app, clearFirst: true)

        app.tabBars.buttons["My Shelf"].tap()
        let rows = app.buttons.matching(identifier: "shelf.row")
        XCTAssertTrue(rows.element(boundBy: 1).waitForExistence(timeout: 10))
        let candy = app.buttons.matching(NSPredicate(format: "identifier == 'shelf.row' AND label CONTAINS 'Kraft'")).firstMatch
        XCTAssertTrue(candy.label.contains("Verdict: Caution"), candy.label)
        XCTAssertTrue(candy.label.contains("flagged ingredient"), candy.label)
        XCTAssertTrue(candy.label.contains("Scanned"), candy.label)
        saveScreenshot("shelf", app: app)

        // Caution only leaves one; All brings both back.
        let caution = app.buttons["shelf.filter.caution"]
        XCTAssertTrue(caution.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(caution.frame.height, 47.5, "48pt tap target")
        caution.tap()
        // Newer iOS reports the selected trait a moment after the tap; wait for it.
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: caution)
        if XCTWaiter().wait(for: [selected], timeout: 3) != .completed { caution.tap() }
        XCTAssertTrue(caution.waitForExistence(timeout: 1) && caution.isSelected)
        XCTAssertTrue(waitForCount(rows, 1))
        app.buttons["shelf.filter.pinned"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["shelf.noMatches"].waitForExistence(timeout: 5))
        app.buttons["shelf.filter.all"].tap()
        XCTAssertTrue(waitForCount(rows, 2))

        // Swipe → Compare with… → pick the other one.
        candy.swipeLeft()
        let compare = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Compare with'")).firstMatch
        XCTAssertTrue(compare.waitForExistence(timeout: 5))
        compare.tap()
        let choices = app.buttons.matching(identifier: "compare.shelf.row")
        XCTAssertTrue(choices.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(choices.count, 1, "The item we started from isn't offered")
        choices.firstMatch.tap()

        let answer = app.descendants(matching: .any)["compare.answer"]
        XCTAssertTrue(answer.waitForExistence(timeout: 10))
        XCTAssertTrue(answer.label.hasPrefix("Better pick: Quaker"), answer.label)
        XCTAssertTrue(app.buttons["compare.side.second"].label.hasPrefix("Better pick"))
        saveScreenshot("compare-from-shelf", app: app)
    }

    /// Purchased: intro, today at a glance, the labels-only note, and the bought/ate split.
    @MainActor
    func testPurchasedOverview() throws {
        let app = launch()
        explain("Nutrition: servings per pack 4, calories 150, sodium 200 mg. Ingredients: water, salt", in: app)
        let buy = app.buttons["result.buy"]
        XCTAssertTrue(buy.waitForExistence(timeout: 5))
        for _ in 0..<4 where !buy.isHittable { app.swipeUp() }
        buy.tap()

        app.tabBars.buttons["Purchased"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["purchased.intro"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["purchased.glance.none"].exists, "Nothing eaten yet")
        XCTAssertTrue(app.descendants(matching: .any)["purchased.info"].exists)

        let ate = app.buttons["purchased.item.ate"]
        XCTAssertTrue(ate.waitForExistence(timeout: 5))
        ate.tap()
        let save = app.buttons["purchased.ate.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()

        let sodium = app.descendants(matching: .any)["purchased.glance.sodium"]
        XCTAssertTrue(sodium.waitForExistence(timeout: 5))
        XCTAssertTrue(waitFor(sodium, valueContains: "200 of 2,300"), "\(sodium.value ?? "")")
        let calories = app.descendants(matching: .any)["purchased.glance.calories"]
        XCTAssertTrue(waitFor(calories, valueContains: "150 of 2,000"), "\(calories.value ?? "")")
        app.buttons["purchased.undo.dismiss"].tap()
        for _ in 0..<4 where !app.descendants(matching: .any)["purchased.intro"].isHittable { app.swipeDown() }
        saveScreenshot("purchased", app: app)
    }

    // MARK: Helpers

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        // In-memory store: starts empty and leaves nothing behind.
        app.launchArguments = ["-UseMockExplainer", "-InMemoryShelf"]
        app.launch()
        return app
    }

    private func explain(_ label: String, in app: XCUIApplication, clearFirst: Bool = false) {
        let editor = app.textViews["scan.labelText"]
        if !editor.waitForExistence(timeout: 5) {
            // The editor may sit behind "Paste text" on the Scan screen.
            let showText = app.buttons["scan.showText"]
            if showText.exists { showText.tap() }
        }
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.tap()
        if clearFirst {
            let old = (editor.value as? String) ?? ""
            editor.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 5))
        }
        editor.typeText(label)
        let analyze = app.buttons["scan.analyze"]
        if !analyze.isHittable, app.buttons["Done"].exists { app.buttons["Done"].tap() }
        analyze.tap()
        XCTAssertTrue(app.staticTexts["result.headline"].waitForExistence(timeout: 10))
    }

    private func scanTabShowing(_ app: XCUIApplication) -> Bool {
        let scan = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier IN {'scan.labelText', 'scan.camera', 'scan.showText'}"
        )).firstMatch
        return scan.waitForExistence(timeout: 5) && app.tabBars.buttons["Scan"].isSelected
    }

    private func waitForCount(_ query: XCUIElementQuery, _ count: Int, timeout: TimeInterval = 5) -> Bool {
        let predicate = NSPredicate(format: "count == %d", count)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: query)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    private func waitFor(_ element: XCUIElement, valueContains text: String, timeout: TimeInterval = 5) -> Bool {
        let predicate = NSPredicate(format: "value CONTAINS %@", text)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// Keeps a screenshot with the test results and, when `LR_SHOTS_DIR` is set, as a PNG in that folder.
    private func saveScreenshot(_ name: String, app: XCUIApplication) {
        let shot = app.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["LR_SHOTS_DIR"] {
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }
}
