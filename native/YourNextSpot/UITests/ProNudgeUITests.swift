import XCTest

/// What Chili brings up about Pro by itself when it opens (ProNudge.swift). When it may is in scripts/pro-timing-test.swift.
final class ProNudgeUITests: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() { continueAfterFailure = false; app = XCUIApplication() }

    private func launch(_ args: [String]) {
        app.launchArguments = ["-demo", "-onboarded", "YES"] + args + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
    }
    private func look(_ n: String) {
        let shot = app.screenshot(), a = XCTAttachment(screenshot: shot); a.name = n; a.lifetime = .keepAlways; add(a)
        if let o = ProcessInfo.processInfo.environment["LOOK_OUT"] { try? shot.pngRepresentation.write(to: URL(fileURLWithPath: "\(o)/\(n.replacingOccurrences(of: " ", with: "-")).png")) }
    }
    private func text(_ s: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", s)).firstMatch }
    private func closesToHome() {
        let x = app.buttons["Close"].firstMatch
        XCTAssertTrue(x.isHittable, "No way out"); x.tap()
        let friends = app.tabBars.buttons["Friends"]
        XCTAssertTrue(friends.waitForExistence(timeout: 8)); sleep(1); friends.tap(); XCTAssertTrue(friends.isSelected, "Home doesn't answer")
    }

    /// The price screen comes up over Home by itself, closes, and doesn't come back when Chili is left for a moment.
    func testTheOfferOnOpening() {
        launch(["-proNudge", "offer"])
        XCTAssertTrue(text("Your log, map and friends are always free").waitForExistence(timeout: 15), "No offer"); sleep(1); look("nudge offer")
        closesToHome()
        XCUIDevice.shared.press(.home); sleep(1); app.activate(); sleep(4)
        XCTAssertTrue(app.tabBars.buttons["Friends"].isHittable, "It came up twice")
    }
    /// Nothing comes up without its turn.
    func testQuietOtherwise() {
        launch([])
        XCTAssertTrue(app.tabBars.buttons["Friends"].waitForExistence(timeout: 15)); sleep(5)
        XCTAssertFalse(text("Your log, map and friends are always free").exists)
        XCTAssertTrue(app.tabBars.buttons["Friends"].isHittable)
    }
    /// It carries on: the price, the way out, and Keep just closes.
    func testAFreeWeekThatCarriesOn() {
        launch(["-pro", "-proNudge", "renewing", "-proTally", "2,14,31,62"])
        XCTAssertTrue(text("Your free week ends on").waitForExistence(timeout: 15), "No reminder"); sleep(1); look("nudge renewing")
        XCTAssertTrue(text("trips planned").exists); XCTAssertTrue(text("Leave at least a day before").exists)
        XCTAssertTrue(app.buttons["Leave Chili Pro"].isHittable)
        app.buttons["week.keep"].tap()
        XCTAssertTrue(app.tabBars.buttons["Friends"].waitForExistence(timeout: 8)); sleep(1); XCTAssertTrue(app.tabBars.buttons["Friends"].isHittable)
    }
    /// They've left: nothing to pay, and nothing counted yet.
    func testAFreeWeekThatStops() {
        launch(["-pro", "-proNudge", "leaving"])
        XCTAssertTrue(text("you won't be charged").waitForExistence(timeout: 15), "No reminder"); sleep(1); look("nudge leaving")
        XCTAssertFalse(text("What Pro has done for you").exists); XCTAssertFalse(app.buttons["Leave Chili Pro"].exists)
        XCTAssertTrue(app.buttons["week.keep"].isHittable)
        closesToHome()
    }
}
