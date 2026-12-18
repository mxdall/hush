import XCTest
import CryptoKit
import UIKit

/// Signs the screenshot account in and shoots every screen the app has.
///
/// The shots are taken from inside the test process, not by relaunching with
/// simctl, because an unsigned simulator build has no keychain entitlement:
/// the session does not survive a relaunch, so a relaunched app always comes
/// up signed out. In-process the session is live, so the screens are real.
///
/// Every route gets a frame, in both themes, and every step is verified: a tab
/// that did not come up, or a route that did not open, is recorded and fails
/// the test at the end. The last run shot eleven frames of which five were the
/// same picture, because a pushed screen was never left and every later tap
/// landed on nothing. A frame nobody can trust is worse than a red build.
final class ShotsSignIn: XCTestCase {
    private let app = XCUIApplication()
    private var failures: [String] = []
    /// Every frame's hash and average brightness, so two identical pictures and
    /// a theme switch that never happened are both caught by the harness rather
    /// than by whoever happens to look at the artifact.
    private var frameHashes: [(name: String, hash: String)] = []
    private var frameLuma: [(name: String, luma: Double)] = []

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    // MARK: - signing in

    /// Focuses a field by coordinate and empties it.
    ///
    /// The element tap is not used here: on a cold runner it asks the
    /// accessibility service to scroll the field into view first, and the last
    /// run's very first tap sat in "Synthesize event" for thirty-three seconds
    /// and then timed out, while the app's own log shows the keyboard being
    /// configured two minutes later. The event was late, not wrong.
    private func clear(_ field: XCUIElement) {
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 0.8)
        if let value = field.value as? String, !value.isEmpty {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: value.count + 2))
        }
    }

    /// A secure field reports its contents as bullets and an empty one reports
    /// its placeholder, which is not empty text. So the check is about the shape
    /// of what came back, not about whether something came back at all: an empty
    /// password field answers with "at least 8 characters" and looks fine to
    /// anything that only asks whether the answer was non-empty.
    private func passwordLanded(_ field: XCUIElement, _ typed: String) -> Bool {
        guard let value = field.value as? String else { return false }
        if value.isEmpty || value == "at least 8 characters" { return false }
        /* Anything else counts as text in the field. A secure field usually
           answers with bullets, but the point of this check is only to catch a
           field that answers "yes, typed" and stays empty, so a shape the system
           does not recognise must not be read as a failure. */
        return true
    }

    private func onScreen() -> String {
        return app.staticTexts.allElementsBoundByIndex.prefix(10).map { $0.label }.joined(separator: " / ")
    }

    private func waitForSignedIn(_ timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if app.staticTexts["chats"].exists { return true }
            if app.otherElements["firstRun"].exists { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return false
    }

    /// Signs in, allowing the first attempt to fail without failing the run.
    ///
    /// A cold Mac runner has now twice spent the first interaction of the walk
    /// timing out on event synthesis while the tap itself eventually landed. That
    /// is the runner, not the app, and a retry is the standard answer. The retry
    /// is not a free pass: the second attempt's failures are recorded as usual,
    /// and if the second attempt cannot sign in the run is red and there are no
    /// frames.
    private func signIn() -> Bool {
        var signedIn = false
        XCTExpectFailure("the first sign-in on a cold runner can time out synthesizing events",
                         strict: false) {
            signedIn = signInOnce()
        }
        if signedIn { return true }

        NSLog("[shots] the first sign-in attempt did not land; relaunching once")
        app.terminate()
        Thread.sleep(forTimeInterval: 3.0)
        if signInOnce() { return true }

        /* No failure screenshot here. The last run's one attempt at a picture
           after a wedged runner timed out inside the screenshot request and took
           the whole test down with it, so the log is the evidence instead. */
        XCTFail("sign-in did not reach the signed-in state on either attempt. on screen: " + onScreen())
        return false
    }

    private func signInOnce() -> Bool {
        let env = ProcessInfo.processInfo.environment
        let user = env["HUSH_SHOT_USER"] ?? "shots1"
        let pass = env["HUSH_SHOT_PASS"] ?? "Shots-2026-hush"

        app.launch()
        /* the app's first seconds are fonts, boot and the session probe; a tap
           sent into that window is the one that timed out */
        Thread.sleep(forTimeInterval: 3.0)

        if app.textFields["displayField"].waitForExistence(timeout: 3) {
            let back = app.buttons["authSwitch"]
            if back.exists {
                back.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                Thread.sleep(forTimeInterval: 1.0)
            }
        }

        let username = app.textFields["usernameField"]
        guard username.waitForExistence(timeout: 25) else {
            XCTFail("no sign-in form after launch")
            return false
        }
        clear(username)
        username.typeText(user)
        /* The password field is the one that lied: typing was reported as
           synthesized, the field stayed empty, and Sign in was pressed against an
           empty field, which fails validation and leaves the form exactly as it
           was. So the field is read back and typed into again until it holds
           something, and if it never does the walk says so instead of pressing a
           button that cannot work. */
        let password = app.secureTextFields["passwordField"]
        var landed = false
        for attempt in 1...3 {
            clear(password)
            password.typeText(pass)
            Thread.sleep(forTimeInterval: 0.8)
            if passwordLanded(password, pass) {
                landed = true
                break
            }
            NSLog("[shots] the password field is still empty after typing, attempt %d, value is %@",
                  attempt, String(describing: password.value))
        }
        guard landed else {
            XCTFail("the password field stayed empty after three attempts at typing into it")
            return false
        }

        /* Submitting through the app's own path first. The password field is
           wired to submit on return (SignInView: .onSubmit { submit() }), so a
           newline typed into it runs the same code the keyboard's return key
           runs. That is a different mechanism from pressing a button, which is
           what four runs in a row failed to do: the press was reported as
           synthesized, the form never left, and no sign-in request ever reached
           the app. */
        password.typeText("\n")
        if waitForSignedIn(20) {
            NSLog("[shots] signed in through the password field's return key")
            return true
        }
        NSLog("[shots] the return key did not submit; pressing the button. on screen: %@", onScreen())

        /* Second route: the element tap, which is what the last green walk used,
           rather than a coordinate tap. */
        let submit = app.buttons["authSubmit"]
        if submit.exists {
            submit.tap()
        }
        if waitForSignedIn(25) { return true }

        NSLog("[shots] sign-in as %@ did not reach the signed-in state. on screen: %@", user, onScreen())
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

        if let png = shot.image.pngData() {
            let digest = SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined()
            frameHashes.append((name: name, hash: digest))
        }
        let luma = averageLuma(shot.image)
        frameLuma.append((name: name, luma: luma))
        NSLog("[shots] shot %@ hash %@ luma %.3f", name, String(frameHashes.last?.hash.prefix(12) ?? ""), luma)
    }

    /// The average colour of the whole frame, drawn into a single pixel. A dark
    /// theme lands near 0.05 and a light one near 0.9, so the two cannot be
    /// confused and a theme switch that did not happen is visible here.
    private func averageLuma(_ image: UIImage) -> Double {
        guard let cg = image.cgImage else { return -1 }
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8,
                                  bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return -1 }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let r = Double(pixel[0]) / 255
        let g = Double(pixel[1]) / 255
        let b = Double(pixel[2]) / 255
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    /// Two frames with the same hash are one picture shot twice, which means a
    /// tap went nowhere. That is a failure, not something to notice later.
    private func checkDistinct() {
        var seen: [String: String] = [:]
        for frame in frameHashes {
            if let first = seen[frame.hash] {
                failures.append("frame " + frame.name + " is the same picture as " + first)
            } else {
                seen[frame.hash] = frame.name
            }
        }
    }

    /// A frame named -light has to look light, and one named -dark has to look
    /// dark. Five dark frames were labelled light once and nothing noticed.
    private func checkThemes() {
        for frame in frameLuma {
            guard frame.luma >= 0 else { continue }
            if frame.name.hasSuffix("-light") && frame.luma < 0.5 {
                failures.append("frame " + frame.name + " is not light (luma " + String(format: "%.2f", frame.luma) + ")")
            }
            if frame.name.hasSuffix("-dark") && frame.luma > 0.5 {
                failures.append("frame " + frame.name + " is not dark (luma " + String(format: "%.2f", frame.luma) + ")")
            }
        }
    }

    private func clearSystemPrompts() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons["Allow"]
        if allow.waitForExistence(timeout: 8) { allow.tap() }
    }

    /// The first run is a theme choice and then five slides, and the last one
    /// says "start". Four taps used to leave it unfinished, which put every tab
    /// out of reach and made the whole pass photograph one screen.
    private func walkFirstRunIfNeeded() {
        let firstRun = app.otherElements["firstRun"]
        guard firstRun.waitForExistence(timeout: 6) else { return }
        shoot("first-run")
        if app.buttons["firstRun-dark"].exists {
            app.buttons["firstRun-dark"].tap()
            Thread.sleep(forTimeInterval: 1.0)
        } else if app.buttons["firstRun-light"].exists {
            app.buttons["firstRun-light"].tap()
            Thread.sleep(forTimeInterval: 1.0)
        }
        for _ in 0..<10 {
            if app.staticTexts["chats"].waitForExistence(timeout: 2) { return }
            let next = app.buttons["firstRunNext"]
            if next.exists {
                next.tap()
                Thread.sleep(forTimeInterval: 0.8)
            } else {
                break
            }
        }
        if !app.staticTexts["chats"].waitForExistence(timeout: 10) {
            NSLog("[shots] the first run did not finish. on screen: %@", onScreen())
            shoot("first-run-stuck")
            failures.append("first run did not finish")
        }
    }

    // MARK: - getting in and out of screens

    /// Leaves whatever is on top: a pushed thread, a sheet, or nothing at all.
    private func escape() {
        /* every control that leaves a screen has to be here, or the walk stalls
           on it and every frame after it is the same picture */
        for id in ["threadBack", "groupBack", "peerClose", "Done", "Close", "Cancel"] {
            let b = app.buttons[id]
            if b.exists && b.isHittable {
                /* by coordinate, like every other tap here: the element tap asks
                   the accessibility service to scroll the control into view, and
                   that call is what throws kAXErrorCannotComplete */
                b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                Thread.sleep(forTimeInterval: 1.2)
                if backOnATab() { return }
            }
        }
        /* a pushed screen goes back with a rightward swipe */
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
        Thread.sleep(forTimeInterval: 1.2)
        if backOnATab() { return }
        /* a sheet goes away with a downward drag */
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98))
        top.press(forDuration: 0.05, thenDragTo: bottom)
        Thread.sleep(forTimeInterval: 1.2)
    }

    /// True when the tab bar is reachable again, which is the only thing that
    /// means the screen on top actually went away.
    ///
    /// Reachable, not present: a sheet covering the app leaves the tab bar in the
    /// hierarchy, so `exists` alone told the last walk it had left the new group
    /// sheet while it was still inside it, and every tap after that landed on the
    /// sheet.
    private func backOnATab() -> Bool {
        for tab in ["chats", "feed", "friends", "you"] {
            let b = app.buttons["tab-" + tab]
            if b.exists && b.isHittable { return true }
        }
        return false
    }

    private func tabMarker(_ tab: String) -> XCUIElement {
        switch tab {
        case "chats": return app.staticTexts["chats"]
        case "feed": return app.staticTexts["feed"]
        case "friends": return app.staticTexts["friends"]
        default: return app.buttons["settingsGear"]
        }
    }

    /// Taps a tab and says whether that tab actually came up.
    @discardableResult
    private func goToTab(_ tab: String) -> Bool {
        for attempt in 1...3 {
            let button = app.buttons["tab-" + tab]
            if button.waitForExistence(timeout: 6) {
                /* Tapped by coordinate, not by element.tap(): the element tap
                   asks the accessibility service to scroll it into view first,
                   and that call is what failed on the last run with
                   kAXErrorCannotComplete and a hit point of {-1, -1} on a tab
                   that was plainly on screen. A coordinate tap needs the frame
                   and nothing else. */
                button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                Thread.sleep(forTimeInterval: 1.4)
                if tabMarker(tab).waitForExistence(timeout: 8) { return true }
                NSLog("[shots] tab %@ did not come up on attempt %d", tab, attempt)
            } else {
                NSLog("[shots] tab button %@ is not on screen on attempt %d, on screen: %@", tab, attempt, onScreen())
            }
            escape()
        }
        failures.append("tab " + tab)
        return false
    }

    /// Opens a control, waits, and says whether it opened. Records the failure
    /// unless the caller says the control is optional on this account.
    @discardableResult
    private func open(_ id: String, _ name: String, mode: String, required: Bool = true, timeout: TimeInterval = 6) -> Bool {
        let el = app.buttons[id]
        guard el.waitForExistence(timeout: timeout) else {
            if required {
                failures.append(name)
                NSLog("[shots] could not open %@ (%@), on screen: %@", name, id, onScreen())
            }
            return false
        }
        /* By coordinate, not by element.tap(): the element tap asks the
           accessibility service to scroll the control into view first, and that
           call fails with kAXErrorCannotComplete and a hit point of {-1, -1} on
           controls that are plainly on screen. It killed the walk twice, the
           second time on the gear inside the settings sheet. A coordinate tap
           needs the frame and nothing else. */
        el.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 1.8)
        shoot(name + "-" + mode)
        escape()
        return true
    }

    /// Any theme tile that is on screen, or nil. The tiles carry the theme's own
    /// key, which changes as the sheet scrolls, so the grid is found by its
    /// labels rather than by one key that may not be visible yet.
    private func themeTile() -> XCUIElement? {
        for key in ["void", "abyss", "ember", "daylight", "sand", "paper"] {
            let b = app.buttons["theme-" + key]
            if b.exists { return b }
        }
        return nil
    }

    // MARK: - the routes

    private func shootTabs(_ mode: String) {
        for tab in ["chats", "feed", "friends", "you"] {
            if goToTab(tab) {
                shoot(tab + "-" + mode)
            } else {
                shoot("missing-" + tab + "-" + mode)
            }
        }
    }

    private func shootChatRoutes(_ mode: String) {
        guard goToTab("chats") else { return }

        /* the thread is pushed, and its own controls only exist while it is up,
           so it is walked here rather than through open() */
        let row = app.buttons["chatRow"].firstMatch
        if row.waitForExistence(timeout: 8) {
            if !row.isHittable {
                /* scrolled into view by a drag inside the list, because the
                   element tap that used to do it is the call that threw */
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                    .press(forDuration: 0.05,
                           thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
                Thread.sleep(forTimeInterval: 1.0)
            }
            row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: 2.2)
            if app.buttons["threadBack"].waitForExistence(timeout: 8) {
                shoot("thread-" + mode)

                if app.buttons["chatMenu"].waitForExistence(timeout: 5) {
                    app.buttons["chatMenu"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                    Thread.sleep(forTimeInterval: 1.8)
                    shoot("thread-menu-" + mode)
                    escape()
                } else {
                    failures.append("thread menu")
                }

                if app.buttons["peerProfileButton"].waitForExistence(timeout: 5) {
                    app.buttons["peerProfileButton"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                    Thread.sleep(forTimeInterval: 1.8)
                    shoot("peer-card-" + mode)
                    escape()
                } else {
                    failures.append("peer card")
                }

                let back = app.buttons["threadBack"]
                if back.exists && back.isHittable {
                    back.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                    Thread.sleep(forTimeInterval: 1.2)
                }
            } else {
                failures.append("thread")
                shoot("missing-thread-" + mode)
                escape()
            }
        } else {
            failures.append("chat row")
        }

        guard goToTab("chats") else { return }
        _ = open("searchDisc", "search", mode: mode)
        /* back on the chats tab before the header discs: the search screen is a
           pushed list of its own, and the last walk tried to open the new-group
           disc while it was still up. */
        escape()
        _ = goToTab("chats")
        _ = open("archivedRow", "archived", mode: mode, required: false, timeout: 2)
        goToTab("chats")
    }

    /// The new group sheet, shot last in each pass and closed by tapping its own
    /// Cancel.
    ///
    /// It used to be shot in the middle of the dark pass and dismissed with a
    /// swipe, and the swipe did nothing: the sheet stayed up and swallowed every
    /// tap after it, so six you-tab taps, six gear waits and finally the chat row
    /// all landed on the sheet, and a stray tap ticked a member's checkbox. A
    /// sheet that will not close cannot damage frames that were already taken, so
    /// it goes last, and the way out is a control rather than a gesture.
    private func shootNewGroup(_ mode: String) {
        guard goToTab("chats") else { return }
        let disc = app.buttons["newDisc"]
        guard disc.waitForExistence(timeout: 8) else {
            failures.append("new-group")
            NSLog("[shots] no new-group disc, on screen: %@", onScreen())
            return
        }
        disc.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 2.0)
        shoot("new-group-" + mode)

        let cancel = app.buttons["Cancel"]
        if cancel.waitForExistence(timeout: 6) {
            cancel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: 1.5)
        }
        if !backOnATab() { escape() }
        if !backOnATab() {
            failures.append("new-group sheet did not close")
            NSLog("[shots] the new group sheet would not close, on screen: %@", onScreen())
        }
    }

    private func shootYouRoutes(_ mode: String) {
        guard goToTab("you") else { return }

        /* The settings sheet holds two frames, so it is walked here rather than
           through open(), which shoots once and leaves the screen. The last run
           named a frame settings-themes and showed the you page, because open()
           had already closed the sheet before the scroll. */
        let gear = app.buttons["settingsGear"]
        if gear.waitForExistence(timeout: 6) {
            gear.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: 1.8)
            shoot("settings-" + mode)
            /* the theme grid is at the bottom of the same sheet, so drag inside
               it until a tile is actually there rather than assuming one swipe
               reaches the end. The last run named a frame settings-themes and
               showed the middle of the sheet. */
            /* The sheet usually opens with the whole grid already on screen. In
               that case the second frame is the same picture, which fails the
               set's own distinctness check while proving nothing the settings
               frame did not: a complete set that cannot go green is a harness
               fault, not a design one. So the second frame is only taken when
               the drag actually had to reveal something. */
            let gridWasOnScreen = themeTile() != nil
            if !gridWasOnScreen {
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.86))
                let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
                for _ in 1...4 {
                    if themeTile() != nil { break }
                    from.press(forDuration: 0.05, thenDragTo: to)
                    Thread.sleep(forTimeInterval: 0.9)
                }
            }
            if themeTile() == nil { failures.append("theme grid") }
            if !gridWasOnScreen { shoot("settings-themes-" + mode) }
            escape()
        } else {
            failures.append("settings")
            NSLog("[shots] could not open settings (settingsGear), on screen: %@", onScreen())
        }

        _ = open("recoveryRow", "recovery", mode: mode)
        _ = open("passwordRow", "password", mode: mode)
        _ = open("editProfile", "edit-profile", mode: mode)
        goToTab("you")
    }

    private func switchMode(_ themeKey: String) {
        guard goToTab("you") else { return }
        /* the gear is opened here rather than through open(), because open()
           shoots once and then leaves the screen, and the sheet has to stay up
           for the tile to be found and tapped. */
        let gear = app.buttons["settingsGear"]
        guard gear.waitForExistence(timeout: 6) else {
            failures.append("theme " + themeKey)
            NSLog("[shots] no gear for the theme switch, on screen: %@", onScreen())
            return
        }
        gear.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 1.8)

        for _ in 0..<4 {
            if app.buttons["theme-" + themeKey].exists { break }
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.86))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
            from.press(forDuration: 0.05, thenDragTo: to)
            Thread.sleep(forTimeInterval: 0.8)
        }
        let tile = app.buttons["theme-" + themeKey]
        if tile.waitForExistence(timeout: 8) {
            tile.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: 1.5)
            NSLog("[shots] switched theme to %@", themeKey)
        } else {
            failures.append("theme " + themeKey)
            NSLog("[shots] could not reach the %@ tile", themeKey)
        }
        escape()
    }

    /// The owner badge, on its own, in both themes. The screen exists in debug
    /// builds only and draws the badge with the flag the database would have
    /// set, so the drawing is proved without going near the owner's account.
    private func shootOwnerBadge() {
        app.launchArguments = ["-hushBadgeShot"]
        app.launch()
        Thread.sleep(forTimeInterval: 2.5)
        /* the screen itself has to be on screen: without this check a build where
           the flag did nothing would photograph the sign-in form and call it the
           badge */
        if !app.staticTexts["badgeScreen"].waitForExistence(timeout: 10) {
            failures.append("owner badge screen")
            NSLog("[shots] the badge screen did not come up, on screen: %@", onScreen())
        }
        shoot("owner-badge-dark")

        app.launchArguments = ["-hushBadgeShot", "-hushBadgeShotLight"]
        app.launch()
        Thread.sleep(forTimeInterval: 2.5)
        if !app.staticTexts["badgeScreen"].waitForExistence(timeout: 10) {
            failures.append("owner badge screen light")
            NSLog("[shots] the badge screen did not come up for the light theme, on screen: %@", onScreen())
        }
        shoot("owner-badge-light")
        app.launchArguments = []
    }

    /// The avatar crop, on its own, in both themes: the same test photo through
    /// the old upload path and the new one, in a disc at row size and at profile
    /// size. Last with the badge, because both relaunch the app.
    private func shootCrop() {
        app.launchArguments = ["-hushCropShot"]
        app.launch()
        Thread.sleep(forTimeInterval: 2.5)
        if !app.staticTexts["cropScreen"].waitForExistence(timeout: 10) {
            failures.append("avatar crop screen")
            NSLog("[shots] the crop screen did not come up, on screen: %@", onScreen())
        }
        shoot("avatar-crop-dark")

        app.launchArguments = ["-hushCropShot", "-hushCropShotLight"]
        app.launch()
        Thread.sleep(forTimeInterval: 2.5)
        if !app.staticTexts["cropScreen"].waitForExistence(timeout: 10) {
            failures.append("avatar crop screen light")
            NSLog("[shots] the crop screen did not come up for the light theme, on screen: %@", onScreen())
        }
        shoot("avatar-crop-light")
        app.launchArguments = []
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
        shootNewGroup("dark")

        switchMode("daylight")

        shootTabs("light")
        shootChatRoutes("light")
        shootYouRoutes("light")
        shootNewGroup("light")

        /* last, because they relaunch the app and there is no session after it */
        shootOwnerBadge()
        shootCrop()

        checkDistinct()
        checkThemes()

        if !failures.isEmpty {
            XCTFail("the pair set is not trustworthy: " + failures.joined(separator: ", "))
        }
    }
}
