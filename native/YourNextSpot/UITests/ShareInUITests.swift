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
        let want = app.buttons["Add to Hit list"], been = app.buttons["I've been"]
        XCTAssertTrue(want.waitForExistence(timeout: 20)); sleep(1); shot("sharein-sure")
        XCTAssertTrue(want.isHittable && been.isHittable, "Not both on screen")
        XCTAssertTrue(app.buttons["Another place"].exists)
        want.tap()
        XCTAssertTrue(text("Added Burnt Ends to your Hit list").waitForExistence(timeout: 6), "Not on the Hit list"); shot("sharein-kept")
    }

    /// "I've been" closes this and opens the log card on that place: the verdict saves it, Done brings the card to share, and Done on that ends it. The place
    /// isn't asked about again.
    func testBeenOpensTheLogCard() {
        launch(["-shareIn", "one"])
        XCTAssertTrue(app.buttons["I've been"].waitForExistence(timeout: 20))
        app.buttons["I've been"].tap()
        XCTAssertTrue(app.asksHowItWas(10), "No log card"); sleep(1); shot("sharein-log")
        XCTAssertTrue(text("Burnt Ends").exists)
        app.say("Would go back")
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 10), "The verdict didn't save it"); sleep(1); shot("sharein-logged"); done.tap()
        XCTAssertTrue(app.buttons["Share your card"].firstMatch.waitForExistence(timeout: 20), "No card at the end"); sleep(4)
        done.tap(); sleep(3); shot("sharein-after")
        XCTAssertFalse(app.buttons["I've been"].exists, "Asked about the same place again")
        XCTAssertTrue(app.buttons["Log it"].firstMatch.isHittable, "Not back on Home")
    }

    /// Not sure: it asks, and a tap on one leads to the same three things.
    func testNotSureAsks() {
        launch(["-shareIn", "demo"])
        XCTAssertTrue(text("Which one is it?").waitForExistence(timeout: 20)); sleep(1); shot("sharein-which")
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Atlas'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Add to Hit list"].waitForExistence(timeout: 5)); sleep(1); shot("sharein-picked")
        app.buttons["Another place"].tap()
        XCTAssertTrue(app.textFields["sharein.name"].waitForExistence(timeout: 5)); shot("sharein-another")
    }

    /// A link with no signal: it says so, not that the post had no place in it.
    func testOffline() {
        launch(["-shareIn", "reel", "-offline"])
        XCTAssertTrue(text("You're offline, and looking it up needs a signal.").waitForExistence(timeout: 20)); shot("sharein-offline")
        XCTAssertFalse(text("Couldn't spot a place in that.").exists)
    }

    /// Instagram gives the link and nothing else: it asks for the name and says why.
    func testOnlyALink() {
        launch(["-shareIn", "reel"])
        XCTAssertTrue(text("Which place is it?").waitForExistence(timeout: 20)); sleep(1); shot("sharein-link-only")
        XCTAssertTrue(text("Only the link came across").exists)
        XCTAssertTrue(app.textFields["sharein.name"].isHittable)
    }

    /// Reels sent to @chili.app wait under You, Instagram, and open on the same sheet.
    func testReelsSentToChiliWaitUnderYou() {
        launch(["-reelInbox", "on", "-profile"])
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Instagram'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "No Instagram row")
        for _ in 0..<6 where !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.buttons["Disconnect"].waitForExistence(timeout: 8)); sleep(1); shot("reels-connected")
        let reel = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Burnt Ends'")).firstMatch
        XCTAssertTrue(reel.isHittable); reel.tap()
        XCTAssertTrue(text("From Instagram").waitForExistence(timeout: 12), "The sheet never came"); sleep(3); shot("reels-sheet")
    }

    /// Not connected yet: one row, and what happens when you press it.
    func testConnectInstagram() {
        launch(["-reelInbox", "new", "-profile"])
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Instagram'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        for _ in 0..<6 where !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.buttons["Connect Instagram"].waitForExistence(timeout: 8)); sleep(1); shot("reels-connect")
        XCTAssertTrue(app.buttons["Connect Instagram"].isHittable)
    }
}
