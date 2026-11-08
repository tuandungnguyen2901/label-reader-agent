import XCTest

extension XCUIApplication {
    /// The Scan screen's text box. It's folded away behind "Paste text" (or "Fix text" after a photo) until asked
    /// for, so this opens it first when needed.
    func scanTextEditor(timeout: TimeInterval = 10) -> XCUIElement {
        let editor = textViews["scan.labelText"]
        let show = buttons["scan.showText"]
        let fix = buttons["scan.fixText"]
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if editor.exists { return editor }
            if show.exists { show.tap(); break }
            if fix.exists { fix.tap(); break }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        _ = editor.waitForExistence(timeout: 5)
        return editor
    }
}
