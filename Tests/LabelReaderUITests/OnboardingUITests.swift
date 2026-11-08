import XCTest

/// Walks the first-launch intro: what the app does, camera, avoid list. Done lands on Scan with the choices saved.
final class OnboardingUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testWalkThroughIntro() throws {
        let app = XCUIApplication()
        // -UseMockExplainer alone would skip the intro; -ShowOnboarding forces it on.
        app.launchArguments = ["-UseMockExplainer", "-InMemoryShelf", "-UITestDisableAnimations", "-ShowOnboarding"]
        app.launch()

        // 1. What the app does.
        let title = app.staticTexts["onboarding.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertEqual(title.label, "Know what's in your food")
        XCTAssertTrue(app.staticTexts["onboarding.progress"].label.contains("1 of 3"))
        XCTAssertTrue(app.buttons["onboarding.skip"].exists)
        let next = app.buttons["onboarding.next"]
        XCTAssertGreaterThanOrEqual(next.frame.height, 47.5)
        attachScreenshot(app, "onboarding-1-welcome")
        next.tap()

        // 2. Camera. Don't trigger the system prompt; just move on.
        XCTAssertTrue(app.staticTexts["Use your camera"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["onboarding.skip"].exists)
        XCTAssertTrue(app.staticTexts["Photos stay on your phone."].exists)
        let allow = app.buttons["onboarding.camera.allow"]
        let on = app.descendants(matching: .any)["onboarding.camera.on"]
        let settings = app.buttons["onboarding.camera.settings"]
        XCTAssertTrue(allow.exists || on.exists || settings.exists, "Camera choice is shown")
        attachScreenshot(app, "onboarding-2-camera")
        next.tap()

        // 3. Avoid list.
        XCTAssertTrue(app.staticTexts["Anything you're avoiding?"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["onboarding.skip"].exists)
        // Start from an empty list (an earlier run may have saved some).
        for item in ["Vegan", "Vegetarian", "Gluten", "Peanuts", "Tree nuts", "Milk", "Soy", "Eggs", "Sesame", "Low sugar", "kiwi"] {
            let chip = app.buttons["onboarding.chip.\(item)"]
            if chip.exists, chip.isSelected { chip.tap() }
        }
        let peanuts = app.buttons["onboarding.chip.Peanuts"]
        XCTAssertTrue(peanuts.exists)
        XCTAssertFalse(peanuts.isSelected)
        XCTAssertGreaterThanOrEqual(peanuts.frame.height, 47.5)
        peanuts.tap()
        XCTAssertTrue(peanuts.isSelected)
        app.buttons["onboarding.chip.Vegan"].tap()
        let field = app.textFields["onboarding.avoid.field"]
        app.swipeUp()  // bring the field above the bottom bar
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        field.typeText("kiwi")
        app.buttons["onboarding.avoid.add"].tap()
        XCTAssertTrue(app.buttons["onboarding.chip.kiwi"].waitForExistence(timeout: 5))
        XCTAssertEqual(next.label, "Done")
        attachScreenshot(app, "onboarding-3-avoid")
        next.tap()

        // Done goes to Scan, and the Scan screen shows the same list as its chips.
        XCTAssertTrue(app.textFields["scan.avoiding"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["onboarding.title"].exists)
        for item in ["peanuts", "vegan", "kiwi"] {
            XCTAssertTrue(app.descendants(matching: .any)["scan.avoid.chip.\(item)"].waitForExistence(timeout: 5),
                          "Scan shows \(item) from the intro")
        }
        XCTAssertFalse(app.descendants(matching: .any)["scan.avoid.chip.milk"].exists)
    }

    /// Settings > Show intro again brings it back, and Skip closes it onto Scan.
    @MainActor
    func testShowIntroAgainFromSettings() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UseMockExplainer", "-InMemoryShelf", "-UITestDisableAnimations"]
        app.launch()
        XCTAssertFalse(app.staticTexts["onboarding.title"].waitForExistence(timeout: 2), "Tests launch without the intro")

        app.tabBars.buttons["Settings"].tap()
        let row = app.buttons["settings.showIntro"]
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp() }
        XCTAssertTrue(row.isHittable)
        row.tap()

        XCTAssertTrue(app.staticTexts["onboarding.title"].waitForExistence(timeout: 5))
        app.buttons["onboarding.skip"].tap()
        XCTAssertTrue(app.textFields["scan.avoiding"].waitForExistence(timeout: 10), "Skip lands on Scan")
    }

    private func attachScreenshot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
