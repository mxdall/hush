import XCTest

/// Signs the screenshot account in once, so the app's keychain holds a session
/// and the shots job can relaunch it straight onto a tab. It creates the
/// account if it does not exist yet.
final class ShotsSignIn: XCTestCase {
    func testSignIn() throws {
        let env = ProcessInfo.processInfo.environment
        let user = env["HUSH_SHOT_USER"] ?? "shots1"
        let pass = env["HUSH_SHOT_PASS"] ?? "Shots-2026-hush"

        let app = XCUIApplication()
        app.launch()

        let username = app.textFields["usernameField"]
        if username.waitForExistence(timeout: 25) {
            username.tap()
            username.typeText(user)
            let password = app.secureTextFields["passwordField"]
            password.tap()
            password.typeText(pass)
            app.buttons["authSubmit"].tap()
            if app.staticTexts["Chats"].waitForExistence(timeout: 6) { return }
        }

        /* no account yet: make one, then it is signed in */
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
        XCTAssertTrue(app.staticTexts["chats"].waitForExistence(timeout: 20),
                      "the app did not reach the signed-in state")

        /* the notification permission alert sits over the app and every later
           screenshot would be a picture of it, so answer it once here */
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 8) { allow.tap() }
    }
}
