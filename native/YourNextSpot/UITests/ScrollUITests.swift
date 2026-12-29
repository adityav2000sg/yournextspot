import XCTest

/// Home and the full map moved about with a lot of spots on them. Run with TEST_RUNNER_LOOK_OUT set; the app writes its late
/// frames to tmp/frames.txt (see FrameLog), and scripts read them. Nothing here passes judgement on a simulator's speed.
final class ScrollUITests: XCTestCase {
    private let env = ProcessInfo.processInfo.environment
    private func go(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-frameLog", "-whatsnew.seen", "9"] + extra + (env["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
        sleep(10)
        return app
    }
    private func shot(_ name: String) throws {
        guard let out = env["LOOK_OUT"], !out.isEmpty else { return }
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out + "/" + name + ".png"))
    }
    func testHome() throws {
        let app = go(["-tab", "home"])
        for _ in 0..<4 { app.swipeUp(velocity: .fast) }
        for _ in 0..<4 { app.swipeDown(velocity: .fast) }
        try shot("home")
        XCTAssertTrue(app.buttons["Log it"].firstMatch.waitForExistence(timeout: 5))
    }
    func testMap() throws {
        let app = go(["-tab", "home", "-map"])
        try shot("map")
        let map = app.maps.firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 5))
        for _ in 0..<3 { map.swipeLeft(velocity: .fast); map.swipeRight(velocity: .fast); map.swipeUp(velocity: .fast) }
        try shot("map before pinch")
        map.pinch(withScale: 0.4, velocity: -2)
        sleep(2)
        try shot("map zoomed out")
        map.pinch(withScale: 3, velocity: 2)
        sleep(2)
        try shot("map moved")
        XCTAssertEqual(app.state, .runningForeground)
    }
}
