import XCTest

final class PurchasedUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Explain a label with printed numbers, tap "I bought this", log servings, change them, and see totals update.
    @MainActor
    func testBuyLogAndChangeServingsUpdatesTotals() throws {
        let app = XCUIApplication()
        // Mock explainer + in-memory store: starts empty and leaves nothing behind.
        app.launchArguments = ["-UseMockExplainer", "-InMemoryShelf"]
        app.launch()

        // Purchased starts empty.
        app.tabBars.buttons["Purchased"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["purchased.empty"].waitForExistence(timeout: 10))

        // Type a label (no paste prompt) and explain it.
        app.tabBars.buttons["Scan"].tap()
        let editor = app.textViews["scan.labelText"]
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.tap()
        editor.typeText("Nutrition: servings per pack 4, sodium 200 mg. Ingredients: water, salt, aspartame")
        let keyboardDone = app.buttons["Done"]
        if keyboardDone.exists { keyboardDone.tap() }
        app.buttons["scan.analyze"].tap()
        XCTAssertTrue(app.staticTexts["result.headline"].waitForExistence(timeout: 10))

        // I bought this.
        let buy = app.buttons["result.buy"]
        XCTAssertTrue(buy.waitForExistence(timeout: 5))
        for _ in 0..<4 where !buy.isHittable { app.swipeUp() }
        XCTAssertGreaterThanOrEqual(buy.frame.height, 47.5, "48pt tap target")
        buy.tap()
        XCTAssertTrue(app.descendants(matching: .any)["result.buy.confirm"].waitForExistence(timeout: 5))

        // I ate some: default 1, change to 2.
        app.tabBars.buttons["Purchased"].tap()
        let ate = app.buttons["purchased.item.ate"]
        XCTAssertTrue(ate.waitForExistence(timeout: 10))
        XCTAssertGreaterThanOrEqual(ate.frame.height, 47.5, "48pt tap target")
        let row = app.buttons["purchased.item"]
        XCTAssertTrue(row.label.contains("4 servings left"), row.label)
        XCTAssertTrue(app.descendants(matching: .any)["purchased.total.none"].exists, "Nothing eaten yet")

        ate.tap()
        let value = app.staticTexts["purchased.ate.value"]
        XCTAssertTrue(value.waitForExistence(timeout: 5))
        XCTAssertEqual(value.label, "1 serving", "Defaults to 1")
        app.buttons["purchased.ate.plus"].tap()
        app.buttons["purchased.ate.plus"].tap()
        XCTAssertEqual(value.label, "2 servings")
        app.buttons["purchased.ate.save"].tap()

        // Totals: 2 servings x 200 mg sodium, against the 2,300 mg daily reference.
        let sodium = app.descendants(matching: .any)["purchased.total.sodium"]
        XCTAssertTrue(sodium.waitForExistence(timeout: 5))
        XCTAssertTrue(waitFor(sodium, valueContains: "400 of 2,300"), "\(sodium.value ?? "")")
        XCTAssertTrue(row.label.contains("2 servings left"), row.label)

        // Additive: counted in servings, limit as text, no invented mg.
        let aspartame = app.descendants(matching: .any)["purchased.additive.aspartame"]
        for _ in 0..<4 where !aspartame.exists { app.swipeUp() }
        XCTAssertTrue(aspartame.waitForExistence(timeout: 5))
        XCTAssertTrue(aspartame.label.contains("in 2 servings this week"), aspartame.label)
        XCTAssertTrue(aspartame.label.contains("EFSA ADI 40 mg/kg body weight/day"), aspartame.label)
        XCTAssertTrue(aspartame.label.contains("Labels don't say how much"), aspartame.label)

        // Change the logged servings on the item screen; the total follows right away.
        for _ in 0..<4 where !row.isHittable { app.swipeDown() }
        row.tap()
        let logPlus = app.buttons["purchased.log.plus"]
        XCTAssertTrue(logPlus.waitForExistence(timeout: 5))
        logPlus.tap()
        XCTAssertTrue(app.staticTexts["purchased.log.value"].label == "2.5 servings", app.staticTexts["purchased.log.value"].label)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(sodium.waitForExistence(timeout: 5))
        XCTAssertTrue(waitFor(sodium, valueContains: "500 of 2,300"), "\(sodium.value ?? "")")

        // Undo goes back to 2 servings.
        let undo = app.buttons["purchased.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        undo.tap()
        XCTAssertTrue(waitFor(sodium, valueContains: "400 of 2,300"), "\(sodium.value ?? "")")

        // The calm footer is there.
        let footer = app.descendants(matching: .any)["purchased.footer"]
        for _ in 0..<6 where !footer.exists { app.swipeUp() }
        XCTAssertTrue(footer.exists)
        XCTAssertTrue(footer.label.contains("not medical advice"), footer.label)
    }

    private func waitFor(_ element: XCUIElement, valueContains text: String, timeout: TimeInterval = 5) -> Bool {
        let predicate = NSPredicate(format: "value CONTAINS %@", text)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}
