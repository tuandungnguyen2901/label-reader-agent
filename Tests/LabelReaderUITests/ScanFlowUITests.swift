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

        // Camera first: the text box is folded away behind "Paste text".
        XCTAssertTrue(app.buttons["scan.camera"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.textViews["scan.labelText"].exists, "Text box starts folded")
        let editor = app.scanTextEditor()
        let analyze = app.buttons["scan.analyze"]
        XCTAssertTrue(analyze.waitForExistence(timeout: 5))
        XCTAssertFalse(analyze.isEnabled, "Nothing to explain yet")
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

    /// Paste a label with the Paste button, get a result, and switch between By importance and Label order.
    @MainActor
    func testPasteTextGetResultAndToggleFilter() throws {
        // water → ok, sugar → note, sodium nitrite → watch (MockExplainer fixtures).
        UIPasteboard.general.string = "Ingredients: water, sugar, sodium nitrite"

        let app = XCUIApplication()
        app.launchArguments = ["-UseMockExplainer"]
        app.launch()

        let editor = app.scanTextEditor()
        let paste = app.buttons["scan.paste"]
        XCTAssertTrue(paste.waitForExistence(timeout: 10))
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

        // Verdict first: the watch item is listed in the verdict block.
        XCTAssertTrue(app.buttons["result.watchItem.2"].exists, "Sodium nitrite is in Watch for")
        // Each card's face carries its plain line, folded or not.
        let nitriteHeader = app.buttons["result.card.2.header"]
        XCTAssertTrue(nitriteHeader.waitForExistence(timeout: 5))
        XCTAssertTrue(nitriteHeader.label.contains("Keeps cured meat pink and safe"), nitriteHeader.label)
        XCTAssertEqual(nitriteHeader.value as? String, "Closed")

        // By importance is the default: Watch, then Note, then a folded "Everything else".
        let importance = app.buttons["result.order.importance"]
        let labelOrder = app.buttons["result.order.label"]
        XCTAssertTrue(importance.waitForExistence(timeout: 5))
        XCTAssertTrue(importance.isSelected)

        let water = app.descendants(matching: .any)["result.card.0"]
        let sugar = app.descendants(matching: .any)["result.card.1"]
        let nitrite = app.descendants(matching: .any)["result.card.2"]
        XCTAssertTrue(nitrite.waitForExistence(timeout: 5))
        XCTAssertTrue(sugar.exists)
        XCTAssertFalse(water.exists, "Everything else starts folded")
        let rest = app.buttons["result.group.rest"]
        for _ in 0..<4 where !rest.isHittable { app.swipeUp() }
        XCTAssertTrue(rest.label.hasPrefix("Everything else, 1"), rest.label)
        rest.tap()
        XCTAssertTrue(water.waitForExistence(timeout: 5), "Opening Everything else shows the plain ingredient")
        rest.tap()
        XCTAssertTrue(waitForDisappearance(of: water))

        // Label order shows everything, flat.
        for _ in 0..<4 where !labelOrder.isHittable { app.swipeDown() }
        labelOrder.tap()
        XCTAssertTrue(labelOrder.isSelected)
        XCTAssertTrue(water.waitForExistence(timeout: 5), "Label order shows every card")
        XCTAssertTrue(sugar.exists)
        XCTAssertTrue(nitrite.exists)
        XCTAssertLessThan(water.frame.minY, sugar.frame.minY)
        XCTAssertLessThan(sugar.frame.minY, nitrite.frame.minY)

        importance.tap()
        XCTAssertTrue(importance.isSelected)
        XCTAssertTrue(waitForDisappearance(of: water), "Back to importance folds the rest again")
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

        // Back shows the photo and a "Fix text" action that opens the text read from it.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.descendants(matching: .any)["scan.pages"].waitForExistence(timeout: 5))
        let fix = app.buttons["scan.fixText"]
        XCTAssertTrue(fix.waitForExistence(timeout: 5))
        fix.tap()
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
        XCTAssertTrue(app.buttons["scan.showText"].isHittable)
    }

    /// Two overlapping photos of one label (sample photos, real Vision OCR): read in order, the repeated line
    /// is dropped, explained once, and the thumbnails stay on Scan, removable.
    @MainActor
    func testMultiplePhotosAreMergedAndExplainedOnce() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UseMockExplainer", "-UITestSamplePhotos"]
        app.launch()

        let photo = app.buttons["scan.photo"]
        XCTAssertTrue(photo.waitForExistence(timeout: 10))
        photo.tap()
        XCTAssertTrue(app.staticTexts["result.headline"].waitForExistence(timeout: 30))

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.descendants(matching: .any)["scan.pages"].waitForExistence(timeout: 5))
        let removeSecond = app.buttons["scan.page.remove.2"]
        XCTAssertTrue(removeSecond.exists, "Each photo can be removed")

        app.buttons["scan.fixText"].tap()
        let editor = app.textViews["scan.labelText"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let text = (editor.value as? String ?? "").lowercased()
        XCTAssertTrue(text.contains("oats"), text)
        XCTAssertTrue(text.contains("peanuts"), text)
        XCTAssertEqual(text.components(separatedBy: "salt").count - 1, 1, "Overlapping line kept once: \(text)")

        removeSecond.tap()
        XCTAssertFalse(app.buttons["scan.page.remove.2"].exists)
        let after = (editor.value as? String ?? "").lowercased()
        XCTAssertFalse(after.contains("peanuts"), "Removing a photo removes its text: \(after)")
    }
}
