import XCTest

extension XCUIElement {
    /// Taps a text field until it has keyboard focus, for up to 15 s. On a busy CI runner a single tap has left the field
    /// without focus, and typing then fails with "Neither element nor any descendant has keyboard focus".
    func tapUntilFocused(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(waitForExistence(timeout: 10), "\(self) never appeared", file: file, line: line)
        for _ in 0..<5 {
            tap()
            let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: self)
            if XCTWaiter().wait(for: [focused], timeout: 3) == .completed { return }
        }
        XCTFail("\(self) never got keyboard focus", file: file, line: line)
    }
}

extension XCUIElement {
    /// Taps a button the keyboard may cover. The keyboard's height changes with its suggestion bar, and on CI it has
    /// covered "Create account", so the tap went to the keyboard and nothing was submitted. Scrolls the form up until the
    /// button is clear of the keyboard, for up to 3 swipes, then taps.
    func tapClearOfKeyboard(in app: XCUIApplication) {
        for _ in 0..<3 {
            let keyboard = app.keyboards.firstMatch
            guard keyboard.exists, keyboard.frame.intersects(frame) else { break }
            app.scrollViews.firstMatch.swipeUp(velocity: .slow)
        }
        tap()
    }
}
