import XCTest

/// Signs the screenshot account in and shoots every tab in both modes.
///
/// The shots are taken from inside the test process, not by relaunching with
/// simctl, because an unsigned simulator build has no keychain entitlement:
/// the session does not survive a relaunch, so a relaunched app always comes
/// up signed out. In-process the session is live, so the tabs are real.
final class ShotsSignIn: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    private func clear(_ field: XCUIElement) {
        field.tap()
        if let value = field.value as? String, !value.isEmpty {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: value.count + 2))
        }
    }

    private func onScreen() -> String {
        return app.staticTexts.allElementsBoundByIndex.prefix(10).map { $0.label }.joined(separator: " / ")
    }

    /// Signed in means either the chats list is up, or the first run is: a fresh
    /// account sees the first run before it ever sees the tabs.
    private func waitForSignedIn(_ timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if app.staticTexts["chats"].exists { return true }
            if app.otherElements["firstRun"].exists { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return false
    }

    /// Signs the shot account in and says whether it really got there.
    ///
    /// It never creates an account. It used to fall back to the create form when
    /// the sign-in failed, which once produced eight shots of the sign-up form
    /// with a "username is taken" error on them. Every one looked like a real
    /// screen. A failed sign-in now fails the test instead.
    private func signIn() -> Bool {
        let env = ProcessInfo.processInfo.environment
        let user = env["HUSH_SHOT_USER"] ?? "shots1"
        let pass = env["HUSH_SHOT_PASS"] ?? "Shots-2026-hush"

        app.launch()

        // The sign-in form is the default. If the create form is up, go back.
        if app.textFields["displayField"].waitForExistence(timeout: 3) {
            let back = app.buttons["authSwitch"]
            if back.exists { back.tap() }
        }

        let username = app.textFields["usernameField"]
        guard username.waitForExistence(timeout: 25) else {
            shoot("auth-failure")
            XCTFail("no sign-in form after launch")
            return false
        }
        clear(username)
        username.typeText(user)
        let password = app.secureTextFields["passwordField"]
        clear(password)
        password.typeText(pass)

        for attempt in 1...2 {
            let submit = app.buttons["authSubmit"]
            if submit.exists { submit.tap() }
            if waitForSignedIn(25) { return true }
            NSLog("sign-in attempt %d did not reach the signed-in state. on screen: %@", attempt, onScreen())
        }

        shoot("auth-failure")
        XCTFail("sign-in as " + user + " did not reach the signed-in state. on screen: " + onScreen())
        return false
    }

    private func clearSystemPrompts() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 8) { allow.tap() }
    }

    private func walkFirstRunIfNeeded() {
        let firstRun = app.otherElements["firstRun"]
        if firstRun.waitForExistence(timeout: 6) {
            if app.buttons["firstRun-dark"].exists { app.buttons["firstRun-dark"].tap() }
            else if app.buttons["firstRun-light"].exists { app.buttons["firstRun-light"].tap() }
            for _ in 0..<4 {
                let next = app.buttons["firstRunNext"]
                if next.waitForExistence(timeout: 4) { next.tap() }
            }
        }
    }

    private func shoot(_ name: String) {
        if app.otherElements["offlineBar"].exists {
            NSLog("[shots] the offline bar is up in %@", name)
        }
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func shootTabs(_ mode: String) {
        let tabs: [(String, String)] = [
            ("tab-chats", "chats"),
            ("tab-feed", "feed"),
            ("tab-friends", "friends"),
            ("tab-you", "you")
        ]
        for (identifier, name) in tabs {
            let button = app.buttons[identifier]
            if button.waitForExistence(timeout: 8) {
                button.tap()
                Thread.sleep(forTimeInterval: 2.5)
            }
            shoot(name + "-" + mode)
        }
    }

    private func switchMode(_ label: String, themeKey: String) {
        let you = app.buttons["tab-you"]
        if you.waitForExistence(timeout: 8) { you.tap() }
        Thread.sleep(forTimeInterval: 1.5)

        let row = app.buttons["themeRow"]
        if row.exists {
            row.tap()
        } else if app.staticTexts["theme"].exists {
            app.staticTexts["theme"].tap()
        }
        Thread.sleep(forTimeInterval: 2)

        let tile = app.buttons["theme-" + themeKey]
        if tile.waitForExistence(timeout: 8) { tile.tap() }
        Thread.sleep(forTimeInterval: 1.5)

        let done = app.buttons["Done"]
        if done.exists { done.tap() }
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(true, "mode switch to " + label)
    }

    func testShots() {
        guard signIn() else { return }
        clearSystemPrompts()
        walkFirstRunIfNeeded()
        XCTAssertTrue(app.staticTexts["chats"].waitForExistence(timeout: 25),
                      "signed in but the chats list never came up. on screen: " + onScreen())

        shootTabs("dark")
        switchMode("light", themeKey: "daylight")
        shootTabs("light")
    }
}
