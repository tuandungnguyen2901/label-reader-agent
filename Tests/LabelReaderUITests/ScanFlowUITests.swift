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

    /// Paste a label with the Paste button, get a result, and switch the filter between All and Worth knowing.
    @MainActor
    func testPasteTextGetResultAndToggleFilter() throws {
        // water → ok, sugar → note, sodium nitrite → watch (MockExplainer fixtures).
        UIPasteboard.general.string = "Ingredients: water, sugar, sodium nitrite"

        let app = XCUIApplication()
        app.launchArguments = ["-UseMockExplainer"]
        app.launch()

        let paste = app.buttons["scan.paste"]
        XCTAssertTrue(paste.waitForExistence(timeout: 10))
        let editor = app.textViews["scan.labelText"]
        let pasted = NSPredicate(format: "value CONTAINS[c] 'sodium nitrite'")
        // The clipboard and the "Allow Paste" prompt can be slow right after a clean install, so try twice.
        var gotText = false
        for _ in 0..<2 where !gotText {
            paste.tap()
            allowPasteIfAsked()
            let expectation = XCTNSPredicateExpectation(predicate: pasted, object: editor)
            gotText = XCTWaiter().wait(for: [expectation], timeout: 8) == .completed
        }
        XCTAssertTrue(gotText, "Paste puts the clipboard text in the editor")

        app.buttons["scan.analyze"].tap()
        XCTAssertTrue(app.staticTexts["result.headline"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["result.verdict"].exists)

        let all = app.buttons["result.filter.all"]
        let worthKnowing = app.buttons["result.filter.worthKnowing"]
        XCTAssertTrue(all.waitForExistence(timeout: 5))
        XCTAssertEqual(all.label, "All (3)")
        XCTAssertEqual(worthKnowing.label, "Worth knowing (2)")
        XCTAssertTrue(all.isSelected)

        let water = app.descendants(matching: .any)["result.card.0"]
        let sugar = app.descendants(matching: .any)["result.card.1"]
        let nitrite = app.descendants(matching: .any)["result.card.2"]
        XCTAssertTrue(water.waitForExistence(timeout: 5), "All shows the plain ingredient")

        worthKnowing.tap()
        XCTAssertTrue(worthKnowing.isSelected)
        XCTAssertTrue(waitForDisappearance(of: water), "Worth knowing hides ok ingredients")
        XCTAssertTrue(sugar.exists)
        XCTAssertTrue(nitrite.exists)

        all.tap()
        XCTAssertTrue(all.isSelected)
        XCTAssertTrue(water.waitForExistence(timeout: 5), "All brings it back")
    }

    /// iOS asks before an app reads the clipboard; tap "Allow Paste" when that alert shows.
    private func allowPasteIfAsked() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow Paste"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
    }

    private func waitForDisappearance(of element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter().wait(for: [gone], timeout: timeout) == .completed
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
