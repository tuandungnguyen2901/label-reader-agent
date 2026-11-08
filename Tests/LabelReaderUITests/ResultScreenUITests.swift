import XCTest

/// The result screen, verdict first: sample banner, avoid banner, Watch for list, groups and the action bar.
final class ResultScreenUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testVerdictFirstAvoidBannerAndActionBar() throws {
        let app = XCUIApplication()
        // The avoid list comes in through the argument domain, so nothing is saved for other tests.
        app.launchArguments = ["-UseMockExplainer", "-InMemoryShelf", "-scan.avoiding", "peanuts"]
        app.launch()

        let scanTab = app.tabBars.buttons["Scan"]
        XCTAssertTrue(scanTab.waitForExistence(timeout: 10))
        scanTab.tap()
        let editor = app.scanTextEditor()
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.tap()
        editor.typeText("Ingredients: water, sugar, salt, peanuts, red 40")
        let keyboardDone = app.buttons["Done"]
        if keyboardDone.exists { keyboardDone.tap() }
        app.buttons["scan.analyze"].tap()
        XCTAssertTrue(app.staticTexts["result.headline"].waitForExistence(timeout: 10))

        // The sample explainer answered, so it says so.
        let sample = app.descendants(matching: .any)["result.sampleBanner"]
        XCTAssertTrue(sample.exists)
        XCTAssertTrue(sample.label.contains("Sample answer"), sample.label)

        // Verdict block lists the avoided item first, then the other watch item.
        XCTAssertTrue(app.descendants(matching: .any)["result.verdict"].exists)
        let peanutsItem = app.buttons["result.watchItem.3"]
        XCTAssertTrue(peanutsItem.exists)
        XCTAssertTrue(app.buttons["result.watchItem.4"].exists)
        XCTAssertLessThan(peanutsItem.frame.minY, app.buttons["result.watchItem.4"].frame.minY)

        // Avoid banner jumps to the card and opens it.
        let banner = app.buttons["result.avoidBanner"]
        XCTAssertTrue(banner.exists)
        XCTAssertTrue(banner.label.hasPrefix("Contains 1 ingredient you're avoiding"), banner.label)
        XCTAssertGreaterThanOrEqual(banner.frame.height, 47.5)
        banner.tap()
        let peanutsHeader = app.buttons["result.card.3.header"]
        XCTAssertTrue(peanutsHeader.waitForExistence(timeout: 5))
        XCTAssertTrue(waitFor(peanutsHeader, value: "Open"), "The jump opens the card")
        XCTAssertTrue(peanutsHeader.isHittable, "The jump scrolls to the card")
        XCTAssertTrue(peanutsHeader.label.contains("You're avoiding this"), peanutsHeader.label)
        XCTAssertTrue(waitFor(app.buttons["result.card.3.more"], value: "Expanded"), "More shows the card is open")

        // The face of each card says what it is without opening anything.
        let dyeHeader = app.buttons["result.card.4.header"]
        for _ in 0..<6 where !dyeHeader.isHittable { app.swipeUp() }
        XCTAssertTrue(dyeHeader.label.contains("Food dye, only for color"), dyeHeader.label)
        XCTAssertEqual(dyeHeader.value as? String, "Closed")
        XCTAssertFalse(app.buttons["result.card.4.askMore"].exists, "Details start folded")

        // "More" opens and closes the details: a 48pt target named for the ingredient.
        let dyeMore = app.buttons["result.card.4.more"]
        for _ in 0..<4 where !dyeMore.isHittable { app.swipeUp() }
        XCTAssertTrue(dyeMore.isHittable)
        XCTAssertEqual(dyeMore.label, "More about red 40")
        XCTAssertEqual(dyeMore.value as? String, "Collapsed")
        XCTAssertGreaterThanOrEqual(dyeMore.frame.height, 43.5)
        XCTAssertGreaterThanOrEqual(dyeMore.frame.width, 43.5)
        dyeMore.tap()
        XCTAssertTrue(waitFor(dyeMore, value: "Expanded"))
        XCTAssertTrue(waitFor(dyeHeader, value: "Open"))
        XCTAssertTrue(app.buttons["result.card.4.askMore"].waitForExistence(timeout: 5), "Details have Ask more")
        dyeMore.tap()
        XCTAssertTrue(waitFor(dyeMore, value: "Collapsed"))
        XCTAssertTrue(waitForDisappearance(of: app.buttons["result.card.4.askMore"]))
        for _ in 0..<6 { app.swipeDown() }

        // Group headings are headers so the VoiceOver rotor can jump between them.
        XCTAssertTrue(app.descendants(matching: .any)["result.group.watch"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["result.group.note"].exists)
        XCTAssertTrue(app.buttons["result.group.rest"].exists)

        // One action bar, always on screen, 48pt targets.
        for id in ["result.buy", "compare.open", "result.readAloud", "result.askMore"] {
            let button = app.buttons[id]
            XCTAssertTrue(button.exists, id)
            XCTAssertTrue(button.isHittable, "\(id) is on screen without scrolling")
            XCTAssertGreaterThanOrEqual(button.frame.height, 47.5, id)
        }
        let buy = app.buttons["result.buy"]
        let askMore = app.buttons["result.askMore"]
        XCTAssertEqual(buy.frame.minY, askMore.frame.minY, accuracy: 1, "Actions share one row")

        buy.tap()
        XCTAssertTrue(app.descendants(matching: .any)["result.buy.confirm"].waitForExistence(timeout: 5))
        let undo = app.buttons["result.buy.undo"]
        XCTAssertTrue(undo.exists)
        undo.tap()
        XCTAssertTrue(waitForDisappearance(of: app.descendants(matching: .any)["result.buy.confirm"]))
    }

    private func waitFor(_ element: XCUIElement, value: String, timeout: TimeInterval = 5) -> Bool {
        let predicate = NSPredicate(format: "value == %@", value)
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: element)],
                                timeout: timeout) == .completed
    }

    private func waitForDisappearance(of element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter().wait(for: [gone], timeout: timeout) == .completed
    }
}
