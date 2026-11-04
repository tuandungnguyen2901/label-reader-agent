import XCTest

final class CompareUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Explain one label, tap Compare, paste a second label, and see the better pick on top.
    @MainActor
    func testCompareTwoPastedLabelsShowsBetterPick() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UseMockExplainer"]
        app.launch()

        // First: red 40 is a "watch" flag in MockExplainer → caution.
        let editor = app.textViews["scan.labelText"]
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.tap()
        editor.typeText("Ingredients: water, sugar, red 40")
        app.buttons["scan.analyze"].tap()
        XCTAssertTrue(app.staticTexts["result.headline"].waitForExistence(timeout: 10))

        let compare = app.buttons["compare.open"]
        XCTAssertTrue(compare.waitForExistence(timeout: 5))
        compare.tap()

        // Second: oats and salt → good.
        let second = app.textViews["compare.second.labelText"]
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        second.tap()
        second.typeText("Ingredients: oats, salt")
        let go = app.buttons["compare.second.analyze"]
        XCTAssertTrue(go.isEnabled)
        go.tap()

        let answer = app.descendants(matching: .any)["compare.answer"]
        XCTAssertTrue(answer.waitForExistence(timeout: 10))
        XCTAssertTrue(answer.label.hasPrefix("Better pick: Second product"), answer.label)
        XCTAssertTrue(answer.label.contains("Better verdict"), answer.label)

        XCTAssertTrue(app.buttons["compare.side.first"].exists)
        let winner = app.buttons["compare.side.second"]
        XCTAssertTrue(winner.exists)
        XCTAssertTrue(winner.label.hasPrefix("Better pick"), winner.label)

        // Tapping a side opens its full ingredient cards.
        winner.tap()
        XCTAssertTrue(app.descendants(matching: .any)["result.card.0"].waitForExistence(timeout: 5))
    }
}
