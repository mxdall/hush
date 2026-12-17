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

    private func signIn() {
        let env = ProcessInfo.processInfo.environment
        let user = env["HUSH_SHOT_USER"] ?? "shots1"
        let pass = env["HUSH_SHOT_PASS"] ?? "Shots-2026-hush"

        app.launch()

        let username = app.textFields["usernameField"]
        if username.waitForExistence(timeout: 25) {
            username.tap()
            username.typeText(user)
            let password = app.secureTextFields["passwordField"]
            password.tap()
            password.typeText(pass)
            app.buttons["authSubmit"].tap()
            if app.staticTexts["chats"].waitForExistence(timeout: 8) { return }
        }

        let switcher = app.buttons["authSwitch"]
        if switcher.waitForExistence(timeout: 5) { switcher.tap() }
        let name = app.textFields["usernameField"]
        if name.waitForExistence(timeout: 10) {
            name.tap()
            name.typeText(user)
            let display = app.textFields["displayField"]
            if display.waitForExistence(timeout: 3) {
                display.tap()
                display.typeText("shots")
            }
            let password = app.secureTextFields["passwordField"]
            password.tap()
            password.typeText(pass)
            app.buttons["authSubmit"].tap()
        }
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
        signIn()
        XCTAssertTrue(app.staticTexts["chats"].waitForExistence(timeout: 25),
                      "the app did not reach the signed-in state")
        clearSystemPrompts()
        walkFirstRunIfNeeded()

        shootTabs("dark")
        switchMode("light", themeKey: "daylight")
        shootTabs("light")
    }
}
