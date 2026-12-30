import XCTest

/// A Reel, a TikTok or any link shared to Chili: keep the place, log it, or send it on. Runs on the demo; nothing
/// reaches the server.
final class ShareInUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() { continueAfterFailure = false; app = XCUIApplication() }

    private func launch(_ args: [String]) {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES"] + args
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
    }
    private func shot(_ name: String) {
        guard let out = ProcessInfo.processInfo.environment["LOG_OUT"] else { return }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }
    private func text(_ t: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", t)).firstMatch }

    /// Sure of the place: it says so and offers the three things, with nothing cut off.
    func testSureOfThePlace() {
        launch(["-shareIn", "one"])
        let want = app.buttons["I want to go"], been = app.buttons["I've been"]
        XCTAssertTrue(want.waitForExistence(timeout: 20)); sleep(1); shot("sharein-sure")
        XCTAssertTrue(want.isHittable && been.isHittable, "Not both on screen")
        XCTAssertTrue(app.buttons["Another place"].exists)
        want.tap()
        XCTAssertTrue(text("Added Burnt Ends to your Hit list").waitForExistence(timeout: 6), "Not on the Hit list"); shot("sharein-kept")
    }

    /// "I've been" closes this and opens the log card on that place.
    func testBeenOpensTheLogCard() {
        launch(["-shareIn", "one"])
        XCTAssertTrue(app.buttons["I've been"].waitForExistence(timeout: 20))
        app.buttons["I've been"].tap()
        XCTAssertTrue(app.buttons["Log it"].waitForExistence(timeout: 10), "No log card"); sleep(1); shot("sharein-log")
        XCTAssertTrue(text("Burnt Ends").exists)
    }

    /// Not sure: it asks, and a tap on one leads to the same three things.
    func testNotSureAsks() {
        launch(["-shareIn", "demo"])
        XCTAssertTrue(text("Which one is it?").waitForExistence(timeout: 20)); sleep(1); shot("sharein-which")
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Atlas'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["I want to go"].waitForExistence(timeout: 5)); sleep(1); shot("sharein-picked")
        app.buttons["Another place"].tap()
        XCTAssertTrue(app.textFields["sharein.name"].waitForExistence(timeout: 5)); shot("sharein-another")
    }

    /// Instagram gives the link and nothing else: it asks for the name and says why.
    func testOnlyALink() {
        launch(["-shareIn", "reel"])
        XCTAssertTrue(text("Which place is it?").waitForExistence(timeout: 20)); sleep(1); shot("sharein-link-only")
        XCTAssertTrue(text("Only the link came across").exists)
        XCTAssertTrue(app.textFields["sharein.name"].isHittable)
    }
}
