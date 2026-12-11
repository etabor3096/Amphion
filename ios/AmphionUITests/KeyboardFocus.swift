import XCTest

extension XCUIElement {
    /// Taps a text field until it has keyboard focus, for up to 15 s. On a busy CI runner a single tap has left the field
    /// without focus, and typing then fails with "Neither element nor any descendant has keyboard focus".
    func tapUntilFocused(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(waitForExistence(timeout: 10), "\(self) never appeared", file: file, line: line)
        for _ in 0..<5 {
            scrollClearOfKeyboard(in: XCUIApplication())
            tap()
            let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: self)
            if XCTWaiter().wait(for: [focused], timeout: 3) == .completed { return }
        }
        XCTFail("\(self) never got keyboard focus", file: file, line: line)
    }
}

extension XCUIElement {
    /// Taps a control the keyboard may cover, such as a form button or a field's Show password button.
    func tapClearOfKeyboard(in app: XCUIApplication) {
        scrollClearOfKeyboard(in: app)
        tap()
    }

    /// Drags the form up until this element is clear of the keyboard, for up to 3 drags. On CI the keyboard's suggestion
    /// bar, 44 pt above the keyboard's own frame, covered "Create account" and a Show password button, so taps went to
    /// the keyboard. With no on-screen keyboard (a simulator using the Mac's keyboard) it does nothing.
    ///
    /// The drag starts in the left margin just above the suggestion bar. A swipe on the keyboard itself is swipe typing
    /// and adds a space to the focused field, which `swipeUp()` on the full-screen scroll view did.
    func scrollClearOfKeyboard(in app: XCUIApplication) {
        for _ in 0..<3 {
            let keyboard = app.keyboards.firstMatch
            guard keyboard.exists else { return }
            let keyboardTop = keyboard.frame.minY - 44
            guard frame.maxY > keyboardTop - 8 else { return }
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let start = origin.withOffset(CGVector(dx: 8, dy: keyboardTop - 16))
            let end = origin.withOffset(CGVector(dx: 8, dy: max(80, keyboardTop - 16 - (frame.maxY - keyboardTop) - 120)))
            // Slow, then held before lifting, so the form doesn't keep scrolling: a tap during that glide only stops
            // the scroll and never reaches the button.
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.5)
        }
    }
}
