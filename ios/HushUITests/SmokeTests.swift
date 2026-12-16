import XCTest

/// The smoke suite that runs on every build, in the simulator, so the app is
/// tested by something other than him.
///
/// Everything here runs in the app's own demo modes: no account, no network,
/// no device. That keeps it fast and repeatable, and it means the suite cannot
/// cover the things that actually need hardware, which are listed at the bottom
/// of this file rather than pretended away.
final class SmokeTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = args
        app.launch()
        return app
    }

    /// 1. Signed out, the app lands on the sign-in screen and does not crash.
    func testSignedOutLaunchShowsSignIn() {
        let app = launch(["-hushAuth"])
        /* the labels are the app's own: this screen offers Google and a
           username, not an email button and not Apple. The first run of this
           suite asserted labels copied from the web app and failed on its own
           mistake, not on the app. */
        let google = app.buttons["Continue with Google"]
        XCTAssertTrue(google.waitForExistence(timeout: 40), "the sign-in screen never appeared")
        let submit = app.buttons["Sign in"]
        XCTAssertTrue(submit.exists, "the sign-in button is missing from the sign-in screen")
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.exists, "there is no username field on the sign-in screen")
    }

    /// 2. The thread opens and the demo messages are on screen.
    func testThreadOpensWithItsMessages() {
        let app = launch(["-hushDemoChat"])
        let bubble = app.staticTexts["you around?"].firstMatch
        XCTAssertTrue(bubble.waitForExistence(timeout: 40), "the demo thread never loaded")
        let field = app.textFields["Message"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "the composer is missing")
    }

    /// 3. Typing a message and sending it puts it in the thread. This is the one
    /// that keeps coming back: a send that silently does nothing.
    func testSendingAMessageShowsIt() {
        let app = launch(["-hushDemoChat"])
        let field = app.textFields["Message"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 40), "the composer never appeared")
        let words = "smoke test \(Int(Date().timeIntervalSince1970))"
        field.tap()
        field.typeText(words)
        /* the send control is an icon, so it needs its own identifier: the
           first run looked for a button called "Send", did not find one, typed
           a newline into a field that accepts several lines, and nothing sent */
        let send = app.buttons["sendMessage"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 10), "there is no send control in the composer")
        send.tap()
        let sent = app.staticTexts[words].firstMatch
        XCTAssertTrue(sent.waitForExistence(timeout: 15), "the message never appeared in the thread")
        XCTAssertTrue(field.exists, "the composer went away after sending")
    }

    /// 4. The call screen opens and reports its media state, so a broken capture
    /// path shows up as a failed assertion rather than a silent black screen.
    func testCallScreenOpensAndReportsMedia() {
        let app = launch(["-hushDemoCall", "-hushCallLog"])
        let log = app.staticTexts["callDiagnostics"].firstMatch
        XCTAssertTrue(log.waitForExistence(timeout: 40), "the call screen never showed its media state")
        let state = log.label.lowercased()
        XCTAssertTrue(state.contains("mic") || state.contains("cam"),
                      "the call screen did not report microphone or camera state: \(state)")
        /* the camera control has to be there: a voice call can start video */
        let camera = app.buttons["startVideo"].firstMatch
        let flip = app.buttons["flipCamera"].firstMatch
        XCTAssertTrue(camera.exists || flip.exists, "neither the start-video nor the flip-camera control is on the call screen")
    }

    /// 6. The owner's announcement is on the chat list. Both apps read only
    /// their own tables, so a wave from the owner showed up on the web and
    /// nowhere else; this is the check that the app reads it now.
    func testAnnouncementBannerIsShown() {
        let app = launch(["-hushDemo"])
        let bar = app.otherElements["announcementBar"].firstMatch
        let words = app.staticTexts["Welcome to Hush"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 40) || words.exists,
                      "the announcement banner never appeared on the chat list")
        let notice = app.otherElements["noticeBar"].firstMatch
        let noticeWords = app.staticTexts["A wave from the owner"].firstMatch
        XCTAssertTrue(notice.exists || noticeWords.exists,
                      "the notice addressed to me never appeared")
    }

    /// 5. The updater opens and reads its own build number out of the bundle,
    /// which is the number the release tag carries.
    func testUpdaterShowsTheBuildNumber() {
        let app = launch(["-hushUpdates"])
        let title = app.navigationBars["Updates"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 40), "the updater never opened")
        let label = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'build '")).firstMatch
        XCTAssertTrue(label.waitForExistence(timeout: 15), "the updater did not show a build number")
        XCTAssertFalse(label.label.contains("build 0"),
                       "the build number is zero, so the workflow is not stamping CURRENT_PROJECT_VERSION")
    }
}

/* What this suite cannot reach, on purpose, so nobody reads a green run as more
   than it is:
   - camera frames and the local preview actually drawing pixels: needs a
     camera, and the simulator has none
   - a real call between two phones, and whether media traverses the TURN server
   - Face ID: the simulator can be enrolled, but not actually satisfied by a face
   - push notifications and background audio
   - the passphrase gate succeeding, because that needs the real secret and a
     signed-in owner account
   Those stay his hands-on checks, and the report says so. */
