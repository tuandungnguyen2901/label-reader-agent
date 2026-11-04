import XCTest

final class ScanFlowUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testTypeLabelAndSeeResult() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UseMockExplainer"]
        app.launch()

        let analyze = app.buttons["scan.analyze"]
        XCTAssertTrue(analyze.waitForExistence(timeout: 10))
        XCTAssertFalse(analyze.isEnabled, "Nothing to explain yet")

        let editor = app.textViews["scan.labelText"]
        editor.tap()
        editor.typeText("Ingredients: water, sugar, salt")

        XCTAssertTrue(app.textFields["scan.avoiding"].exists)

        XCTAssertTrue(analyze.isEnabled)
        analyze.tap()

        XCTAssertTrue(app.staticTexts["result.headline"].waitForExistence(timeout: 10))

        // Back keeps the text so the user can edit and try again.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(analyze.waitForExistence(timeout: 5))
        XCTAssertTrue(analyze.isEnabled)
    }
}
