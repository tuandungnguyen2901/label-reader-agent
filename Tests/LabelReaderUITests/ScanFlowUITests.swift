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

    /// The sample photo stands in for the system picker (empty library in the simulator) and runs real Vision OCR.
    @MainActor
    func testPickPhotoAndSeeResult() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UseMockExplainer", "-UITestSamplePhoto"]
        app.launch()

        let photo = app.buttons["scan.photo"]
        XCTAssertTrue(photo.waitForExistence(timeout: 10))
        photo.tap()

        XCTAssertTrue(app.staticTexts["result.headline"].waitForExistence(timeout: 20))

        // Back shows the text read from the photo, so the user can fix it.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let editor = app.textViews["scan.labelText"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let text = (editor.value as? String ?? "").lowercased()
        XCTAssertTrue(text.contains("sugar"), text)
    }

    /// The simulator has no camera: Scan shows a short notice and the photo and paste paths still work.
    @MainActor
    func testCameraScanFallsBackInSimulator() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UseMockExplainer", "-UITestCameraUnsupported"]
        app.launch()

        let camera = app.buttons["scan.camera"]
        XCTAssertTrue(camera.waitForExistence(timeout: 10))
        camera.tap()

        let notice = app.descendants(matching: .any)["scan.cameraNotice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["camera.capture"].exists, "No camera sheet without a camera")
        XCTAssertTrue(app.buttons["scan.photo"].isHittable)
        XCTAssertTrue(app.textViews["scan.labelText"].exists)
    }
}
