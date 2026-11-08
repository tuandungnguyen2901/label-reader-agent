import XCTest

final class SettingsUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// A+ makes text bigger, the choice survives a relaunch, and "Back to standard" resets it.
    @MainActor
    func testTextSizeControlPersists() throws {
        let app = XCUIApplication()
        // No "-textSize.step" launch argument: the argument domain would override what the app saves.
        app.launchArguments = ["-UseMockExplainer"]
        app.launch()

        app.tabBars.buttons["Settings"].tap()
        let value = app.staticTexts["settings.textSize.value"]
        XCTAssertTrue(value.waitForExistence(timeout: 10))
        if app.buttons["settings.textSize.reset"].exists {
            app.buttons["settings.textSize.reset"].tap()  // left over from an earlier run
        }
        XCTAssertEqual(value.label, "Text size: Standard")
        let privacy = app.staticTexts["No account. No tracking."]
        for _ in 0..<6 where !privacy.exists { app.swipeUp() }  // the list is longer now (Intro section)
        XCTAssertTrue(privacy.exists, "Privacy note is shown")
        for _ in 0..<6 where !app.buttons["settings.textSize.larger"].isHittable { app.swipeDown() }

        app.buttons["settings.textSize.larger"].tap()
        app.buttons["settings.textSize.larger"].tap()
        XCTAssertEqual(value.label, "Text size: 2 steps larger")

        app.terminate()
        app.launchArguments = ["-UseMockExplainer"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(value.waitForExistence(timeout: 10))
        XCTAssertEqual(value.label, "Text size: 2 steps larger", "Saved across launches")

        app.buttons["settings.textSize.smaller"].tap()
        XCTAssertEqual(value.label, "Text size: 1 step larger")

        let reset = app.buttons["settings.textSize.reset"]
        XCTAssertTrue(reset.exists)
        reset.tap()
        XCTAssertEqual(value.label, "Text size: Standard")
        XCTAssertFalse(reset.exists)
    }
}
