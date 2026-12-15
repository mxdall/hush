import XCTest

/// A launch whose network goes nowhere must still leave the splash screen.
/// The app is pointed at a host that refuses connections, which is what "no
/// network" looks like from inside the app.
final class OfflineBootTests: XCTestCase {
    func testLaunchWithNoReachableNetworkLeavesTheSplash() {
        let app = XCUIApplication()
        app.launchArguments = ["-hushBase=http://127.0.0.1:9"]
        app.launch()

        let submit = app.buttons["authSubmit"]
        XCTAssertTrue(
            submit.waitForExistence(timeout: 20),
            "the app never left the splash screen with no reachable network"
        )
    }
}
