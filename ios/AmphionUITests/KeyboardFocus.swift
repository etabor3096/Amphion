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
    /// Taps a button the keyboard may cover. On CI the keyboard's suggestion bar, 44 pt above the keyboard's own frame,
    /// covered "Create account", so the tap went to the keyboard and nothing was submitted. Drags the form up until the
    /// button is clear, for up to 3 drags, then taps.
    ///
    /// The drag starts just above the suggestion bar, in the left margin. A swipe on the keyboard itself is swipe typing
    /// and adds a space to the focused field, which `swipeUp()` on the full-screen scroll view did.
    func tapClearOfKeyboard(in app: XCUIApplication) {
        for _ in 0..<3 {
            let keyboard = app.keyboards.firstMatch
            guard keyboard.exists else { break }
            let keyboardTop = keyboard.frame.minY - 44
            guard frame.maxY > keyboardTop - 8 else { break }
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let start = origin.withOffset(CGVector(dx: 8, dy: keyboardTop - 16))
            let end = origin.withOffset(CGVector(dx: 8, dy: max(80, keyboardTop - 16 - (frame.maxY - keyboardTop) - 120)))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        tap()
    }
}
