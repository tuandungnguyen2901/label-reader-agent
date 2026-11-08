import XCTest

final class CompareFromShelfUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Save two products by typing their labels, open Compare from one Shelf item, pick the other, see "Better pick".
    @MainActor
    func testCompareTwoShelfItems() throws {
        let app = XCUIApplication()
        // In-memory Shelf: starts empty and leaves nothing behind.
        app.launchArguments = ["-UseMockExplainer", "-InMemoryShelf"]
        app.launch()

        // Red 40 is a "watch" flag in MockExplainer → caution. Oats and salt → good.
        // The brand before the list gives each a product title (never the verdict headline).
        explain("Kraft Ingredients: water, sugar, red 40", in: app)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        explain("Quaker Ingredients: oats, salt", in: app, clearFirst: true)

        // Both are on the Shelf. Open the caution one.
        app.tabBars.buttons["My Shelf"].tap()
        let rows = app.buttons.matching(identifier: "shelf.row")
        XCTAssertTrue(rows.element(boundBy: 1).waitForExistence(timeout: 10), "Both results were saved")
        let candy = app.buttons.matching(NSPredicate(
            format: "identifier == 'shelf.row' AND label CONTAINS 'Kraft'"
        )).firstMatch
        XCTAssertTrue(candy.exists)
        candy.tap()
        XCTAssertTrue(app.staticTexts["result.headline"].waitForExistence(timeout: 10))

        // Compare is at the end of the result.
        let compare = app.buttons["compare.open"]
        XCTAssertTrue(compare.waitForExistence(timeout: 5))
        for _ in 0..<8 where !compare.isHittable { app.swipeUp() }
        compare.tap()

        // Pick the other product from the Shelf. The one we came from isn't offered.
        let fromShelf = app.buttons["compare.second.shelf"]
        XCTAssertTrue(fromShelf.waitForExistence(timeout: 5))
        fromShelf.tap()
        let choices = app.buttons.matching(identifier: "compare.shelf.row")
        XCTAssertTrue(choices.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(choices.count, 1)
        XCTAssertTrue(choices.firstMatch.label.localizedCaseInsensitiveContains("Quaker"), choices.firstMatch.label)
        choices.firstMatch.tap()

        // The answer uses the saved names.
        let answer = app.descendants(matching: .any)["compare.answer"]
        XCTAssertTrue(answer.waitForExistence(timeout: 10))
        XCTAssertTrue(answer.label.hasPrefix("Better pick: Quaker"), answer.label)
        let winner = app.buttons["compare.side.second"]
        XCTAssertTrue(winner.exists)
        XCTAssertTrue(winner.label.hasPrefix("Better pick"), winner.label)
        XCTAssertTrue(app.buttons["compare.side.first"].label.contains("Kraft"))
    }

    /// Types a label on the Scan tab and waits for its result (which is saved to the Shelf).
    private func explain(_ label: String, in app: XCUIApplication, clearFirst: Bool = false) {
        let editor = app.scanTextEditor()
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
}
