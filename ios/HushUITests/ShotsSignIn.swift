import XCTest

/// Signs the screenshot account in and shoots every screen the app has.
///
/// The shots are taken from inside the test process, not by relaunching with
/// simctl, because an unsigned simulator build has no keychain entitlement:
/// the session does not survive a relaunch, so a relaunched app always comes
/// up signed out. In-process the session is live, so the screens are real.
///
/// Every route gets a frame, in both themes, not just the four tab roots. A
/// frame that is missing is a screen nobody checked.
final class ShotsSignIn: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    // MARK: - signing in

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

    // MARK: - framing

    private func shoot(_ name: String) {
        if app.otherElements["offlineBar"].exists {
            NSLog("[shots] the offline bar is up in %@", name)
        }
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        NSLog("[shots] shot %@", name)
    }

    private func clearSystemPrompts() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 8) { allow.tap() }
    }

    private func walkFirstRunIfNeeded() {
        let firstRun = app.otherElements["firstRun"]
        if firstRun.waitForExistence(timeout: 6) {
            shoot("first-run")
            if app.buttons["firstRun-dark"].exists { app.buttons["firstRun-dark"].tap() }
            else if app.buttons["firstRun-light"].exists { app.buttons["firstRun-light"].tap() }
            for _ in 0..<4 {
                let next = app.buttons["firstRunNext"]
                if next.waitForExistence(timeout: 4) { next.tap() }
            }
        }
    }

    private func tap(_ id: String, _ timeout: TimeInterval = 5) -> Bool {
        let el = app.buttons[id]
        if el.waitForExistence(timeout: timeout) {
            el.tap()
            Thread.sleep(forTimeInterval: 1.6)
            return true
        }
        return false
    }

    /// Closes whatever sheet is up: Done if the sheet has one, otherwise a drag
    /// down from the top of the sheet.
    private func closeSheet() {
        let done = app.buttons["Done"]
        if done.exists {
            done.tap()
        } else {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        Thread.sleep(forTimeInterval: 1.2)
    }

    /// Leaves a pushed screen: the back chevron if there is one, else a swipe
    /// from the left edge.
    private func goBack() {
        let back = app.navigationBars.buttons.element(boundBy: 0)
        if back.exists && back.isHittable {
            back.tap()
        } else {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        Thread.sleep(forTimeInterval: 1.2)
    }

    private func backToChats() {
        if tap("tab-chats", 4) { return }
        goBack()
    }

    // MARK: - the routes

    private func shootTabs(_ mode: String) {
        let tabs: [(String, String)] = [
            ("tab-chats", "chats"),
            ("tab-feed", "feed"),
            ("tab-friends", "friends"),
            ("tab-you", "you")
        ]
        for (identifier, name) in tabs {
            _ = tap(identifier, 8)
            Thread.sleep(forTimeInterval: 1.2)
            shoot(name + "-" + mode)
        }
    }

    /// Everything reachable from the chats tab: the thread, its menu, the peer
    /// card, search, archived, and the group sheet.
    private func shootChatRoutes(_ mode: String) {
        _ = tap("tab-chats")

        if app.buttons["chatRow"].firstMatch.waitForExistence(timeout: 8) {
            app.buttons["chatRow"].firstMatch.tap()
            Thread.sleep(forTimeInterval: 2.0)
            shoot("thread-" + mode)

            if tap("chatMenu", 5) {
                shoot("thread-menu-" + mode)
                closeSheet()
            }
            if tap("peerProfileButton", 5) {
                shoot("peer-card-" + mode)
                closeSheet()
            }
            goBack()
        } else {
            NSLog("[shots] no chat row to open for %@", mode)
        }

        if tap("searchDisc") {
            shoot("search-" + mode)
            if tap("searchDisc") { }
        }

        if tap("archivedRow") {
            shoot("archived-" + mode)
        }

        if tap("newDisc") {
            shoot("new-group-" + mode)
            closeSheet()
        }
    }

    /// Everything reachable from the you tab: settings, the theme grid, the two
    /// account sheets, and the profile editor.
    private func shootYouRoutes(_ mode: String) {
        _ = tap("tab-you")

        if tap("settingsGear", 6) {
            shoot("settings-" + mode)
            /* the theme grid is further down the same sheet: scroll to it and
               shoot it there, without tapping a tile, because tapping one would
               change the theme halfway through the pass */
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1.0)
            shoot("settings-themes-" + mode)
            closeSheet()
        }

        if tap("recoveryRow", 6) {
            shoot("recovery-" + mode)
            closeSheet()
        }

        if tap("passwordRow", 6) {
            shoot("password-" + mode)
            closeSheet()
        }

        if tap("editProfile", 6) {
            shoot("edit-profile-" + mode)
            closeSheet()
        }
    }

    private func switchMode(_ label: String, themeKey: String) {
        _ = tap("tab-you")
        if tap("settingsGear", 6) {
            /* the grid sits below the first screenful of the sheet */
            for _ in 0..<3 {
                if app.buttons["theme-" + themeKey].exists { break }
                app.swipeUp()
                Thread.sleep(forTimeInterval: 0.8)
            }
            if tap("theme-" + themeKey, 8) {
                NSLog("[shots] switched theme to %@", themeKey)
            } else {
                NSLog("[shots] could not reach the %@ tile", themeKey)
            }
            closeSheet()
        } else {
            NSLog("[shots] could not open settings to switch to %@", label)
        }
        _ = tap("tab-chats")
        Thread.sleep(forTimeInterval: 1.5)
    }

    func testShots() {
        guard signIn() else { return }
        clearSystemPrompts()
        walkFirstRunIfNeeded()
        XCTAssertTrue(app.staticTexts["chats"].waitForExistence(timeout: 25),
                      "signed in but the chats list never came up. on screen: " + onScreen())

        shootTabs("dark")
        shootChatRoutes("dark")
        shootYouRoutes("dark")

        switchMode("light", themeKey: "daylight")

        shootTabs("light")
        shootChatRoutes("light")
        shootYouRoutes("light")
        backToChats()
    }
}
