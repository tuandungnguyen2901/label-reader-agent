import XCTest

final class ReadAloudUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Read aloud switches to Stop while speaking, and back when tapped again.
    @MainActor
    func testReadAloudSwitchesToStop() throws {
        let app = XCUIApplication()
        // Silent speech keeps "speaking" until stopped, so the state doesn't depend on simulator audio.
        app.launchArguments = ["-UseMockExplainer", "-UITestSilentSpeech"]
        app.launch()

        let editor = app.textViews["scan.labelText"]
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.tap()
        editor.typeText("Ingredients: water, sugar, salt")
        app.buttons["scan.analyze"].tap()
        XCTAssertTrue(app.staticTexts["result.headline"].waitForExistence(timeout: 10))

        let readAloud = app.buttons["result.readAloud"]
        XCTAssertTrue(readAloud.waitForExistence(timeout: 5))
        XCTAssertEqual(readAloud.label, "Read aloud")
        // 48pt tap target; small tolerance so layout rounding (47.99999...) can't flake it.
        XCTAssertGreaterThanOrEqual(readAloud.frame.height, 47.5)

        readAloud.tap()
        XCTAssertTrue(waitForLabel(readAloud, "Stop reading aloud"), "Tapping starts reading and shows Stop")

        readAloud.tap()
        XCTAssertTrue(waitForLabel(readAloud, "Read aloud"), "Tapping again stops")
    }

    private func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval = 5) -> Bool {
        let predicate = NSPredicate(format: "label == %@", label)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}
