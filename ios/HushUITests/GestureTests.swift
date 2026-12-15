import XCTest

/// The reaction picker used to open from a scroll. These tests drive the real
/// gestures in the simulator and read the app's own count of picker opens, so
/// the behaviour is checked rather than assumed.
final class GestureTests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-hushDemoChat", "-hushGestureLog"]
        app.launch()
        return app
    }

    private func opens(_ app: XCUIApplication) -> String {
        let label = app.staticTexts["gestureLog"]
        XCTAssertTrue(label.waitForExistence(timeout: 40), "the gesture counter never appeared")
        return label.label
    }

    /* "you around?" appears once. The longer demo line also shows inside the
       reply quote, so the query matched twice. */
    private func waitFor(_ app: XCUIApplication, _ needle: String, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if opens(app).contains(needle) { return true }
            usleep(300_000)
        }
        return false
    }

    private func bubble(_ app: XCUIApplication) -> XCUIElement {
        let element = app.staticTexts["you around?"].firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 40), "the demo thread never loaded")
        return element
    }

    func testScrollingNeverOpensThePicker() {
        let app = launch()
        XCTAssertTrue(opens(app).hasPrefix("picker opens: 0"), "the picker was open before any gesture")
        let thread = app.scrollViews.firstMatch
        XCTAssertTrue(thread.waitForExistence(timeout: 20))
        for _ in 0..<4 { thread.swipeUp() }
        for _ in 0..<4 { thread.swipeDown() }
        XCTAssertTrue(opens(app).hasPrefix("picker opens: 0"), "scrolling opened the reaction picker")
    }

    func testADeliberateHoldOpensThePicker() {
        let app = launch()
        bubble(app).press(forDuration: 1.0)
        XCTAssertTrue(opens(app).hasPrefix("picker opens: 1"), "a deliberate press did not open the picker")
    }

    func testSwipeRightRepliesWithoutOpeningThePicker() {
        let app = launch()
        bubble(app).swipeRight()
        XCTAssertTrue(waitFor(app, "reply: set", timeout: 10), "swipe right did not start a reply")
        XCTAssertTrue(opens(app).hasPrefix("picker opens: 0"), "the swipe opened the picker")
    }
}
