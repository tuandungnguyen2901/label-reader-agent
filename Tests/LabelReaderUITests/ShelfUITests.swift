import XCTest

final class ShelfUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Paste a label, get a result, find it on My Shelf, re-open it offline, rescan it, then delete all in Settings.
    @MainActor
    func testResultIsSavedToShelfAndReopens() throws {
        UIPasteboard.general.string = "Ingredients: water, sugar, sodium nitrite"

        let app = XCUIApplication()
        // In-memory Shelf: starts empty and leaves nothing behind.
        app.launchArguments = ["-UseMockExplainer", "-InMemoryShelf"]
        app.launch()

        // Empty at first.
        app.tabBars.buttons["My Shelf"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["shelf.empty"].waitForExistence(timeout: 10))

        // Paste and explain.
        app.tabBars.buttons["Scan"].tap()
        let editor = app.scanTextEditor()
        let paste = app.buttons["scan.paste"]
        XCTAssertTrue(paste.waitForExistence(timeout: 10))
        let pasted = NSPredicate(format: "value CONTAINS[c] 'sodium nitrite'")
        var gotText = false
        for _ in 0..<2 where !gotText {
            paste.tap()
            allowPasteIfAsked()
            let expectation = XCTNSPredicateExpectation(predicate: pasted, object: editor)
            gotText = XCTWaiter().wait(for: [expectation], timeout: 8) == .completed
        }
        if !gotText {
            // The clipboard prompt never showed up; type it so the rest of the flow is still checked.
            editor.tap()
            editor.typeText("Ingredients: water, sugar, sodium nitrite")
        }
        app.buttons["scan.analyze"].tap()
        XCTAssertTrue(app.staticTexts["result.headline"].waitForExistence(timeout: 10))

        // It's on the Shelf.
        app.tabBars.buttons["My Shelf"].tap()
        let row = app.buttons.matching(identifier: "shelf.row").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "The result was saved")
        // Nothing on this label names the product, so it gets a dated "Unnamed product" title, never the headline.
        XCTAssertTrue(row.label.contains("Unnamed product"), row.label)
        XCTAssertFalse(row.label.contains("Mostly water"), row.label)
        XCTAssertTrue(row.label.contains("Scanned"), row.label)

        // Re-open it from storage, with the scan date.
        row.tap()
        XCTAssertTrue(app.staticTexts["result.headline"].waitForExistence(timeout: 10))
        let date = app.staticTexts["shelf.detail.scannedDate"]
        XCTAssertTrue(date.waitForExistence(timeout: 5))
        XCTAssertTrue(date.label.hasPrefix("Scanned"), date.label)
        XCTAssertFalse(app.descendants(matching: .any)["shelf.detail.stale"].exists, "A new scan isn't stale")

        // Rescan with a changed recipe and see what changed.
        app.buttons["shelf.detail.rescan"].tap()
        let newText = app.textViews["rescan.labelText"]
        XCTAssertTrue(newText.waitForExistence(timeout: 5))
        newText.tap()
        newText.typeText("Ingredients: water, sugar, sodium nitrite, sesame flour")
        let keyboardDone = app.buttons["Done"]
        if keyboardDone.exists { keyboardDone.tap() }
        app.buttons["rescan.run"].tap()
        let change = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'New: sesame flour'")).firstMatch
        XCTAssertTrue(change.waitForExistence(timeout: 10), "What changed lists the new ingredient")
        app.buttons["rescan.done"].tap()

        // Back to the list, then Delete all in Settings empties it.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        app.tabBars.buttons["Settings"].tap()
        let deleteAll = app.buttons["settings.shelf.deleteAll"]
        for _ in 0..<6 where !deleteAll.isHittable { app.swipeUp() }
        XCTAssertTrue(deleteAll.isHittable)
        deleteAll.tap()
        let confirm = app.buttons.matching(NSPredicate(
            format: "identifier == 'settings.shelf.confirmDeleteAll' OR label == 'Delete all'"
        )).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        app.tabBars.buttons["My Shelf"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["shelf.empty"].waitForExistence(timeout: 5))
    }

    /// iOS asks before an app reads the clipboard; tap "Allow Paste" when that alert shows.
    private func allowPasteIfAsked() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow Paste"]
        if allow.waitForExistence(timeout: 5) { allow.tap() }
    }
}
