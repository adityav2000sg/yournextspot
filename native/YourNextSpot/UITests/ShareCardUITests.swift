import XCTest

/// The card over another app: Share, then Chili, then one tap. The share sheet is the iPhone's own, opened on a page that
/// stands for a Reel; the card is the real share extension. On the demo: nothing reaches the server.
final class ShareCardUITests: XCTestCase {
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

    /// "I want to go": the card says so and closes by itself, and the app has it the next time it opens.
    func testWantFromTheCard() {
        launch(["-shareCard", "one"])
        ShareSheet.openChili(app)
        let want = app.buttons["I want to go"].firstMatch, been = app.buttons["I've been"].firstMatch
        XCTAssertTrue(want.waitForExistence(timeout: 30), "The card never came"); sleep(1); shot("card-sure")
        XCTAssertTrue(want.isHittable && been.isHittable && app.buttons["Another place"].isHittable, "Something is cut off")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Send it to '")).firstMatch.isHittable, "No friends on the card")
        want.tap()
        XCTAssertTrue(text("On your Hit list").waitForExistence(timeout: 5), "The card didn't say so"); shot("card-wanted")
        XCTAssertTrue(want.waitForNonExistence(timeout: 8), "The card stayed")
        app.terminate(); launch([])
        XCTAssertTrue(text("Added Burnt Ends to your Hit list").waitForExistence(timeout: 20), "The app didn't get it"); shot("card-kept")
    }

    /// "I've been": the app opens on how it was, once.
    func testBeenFromTheCard() {
        launch(["-shareCard", "one"])
        ShareSheet.openChili(app)
        let been = app.buttons["I've been"].firstMatch
        XCTAssertTrue(been.waitForExistence(timeout: 30)); sleep(1); been.tap()
        XCTAssertTrue(text("Kept for you").waitForExistence(timeout: 5)); shot("card-been")
        app.terminate(); launch([])
        XCTAssertTrue(app.staticTexts["So, how was it?"].waitForExistence(timeout: 20), "Not asked how it was"); shot("card-asked")
        XCTAssertTrue(text("Burnt Ends").exists)
        app.terminate(); launch([]); sleep(6)
        XCTAssertFalse(app.staticTexts["So, how was it?"].exists, "Asked twice")
    }

    /// Two places it could be, then a friend.
    func testWhichThenAFriend() {
        launch(["-shareCard", "which"])
        ShareSheet.openChili(app)
        let atlas = app.buttons.matching(identifier: "share.place").matching(NSPredicate(format: "label CONTAINS 'Atlas'")).firstMatch   // Home, behind the card, has an Atlas too
        XCTAssertTrue(atlas.waitForExistence(timeout: 30)); sleep(1); shot("card-which"); atlas.tap()
        let face = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Send it to Priya'")).firstMatch
        XCTAssertTrue(face.waitForExistence(timeout: 10), "Priya isn't on the card"); sleep(1); face.tap()
        XCTAssertTrue(text("Sent to Priya").waitForExistence(timeout: 8), "The card didn't say so"); shot("card-sent")
    }

    /// Only the link came: type the name, and Apple Maps finds it.
    func testTypeTheName() {
        launch(["-shareCard", "ask"])
        ShareSheet.openChili(app)
        let box = app.textFields["share.name"].firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 30)); sleep(1); shot("card-ask")
        XCTAssertTrue(box.isHittable, "The keyboard covers it")
        box.tap(); box.typeText("Burnt Ends")
        let hit = app.buttons.matching(identifier: "share.place").matching(NSPredicate(format: "label CONTAINS 'Burnt Ends'")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 20), "Nothing found"); shot("card-typed"); hit.tap()
        XCTAssertTrue(app.buttons["I want to go"].firstMatch.waitForExistence(timeout: 5))
    }
}

/// Presses Chili in the iPhone's share sheet, wherever iOS has put it in the row.
enum ShareSheet {
    static func openChili(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let row = app.cells.matching(NSPredicate(format: "label == 'Chili'")).firstMatch
        let more = app.cells.matching(NSPredicate(format: "label == 'More'")).firstMatch
        _ = row.waitForExistence(timeout: 25)
        if !row.exists || !row.isHittable {
            let any = app.cells.matching(NSPredicate(format: "label IN {'Messages', 'Mail', 'Reminders', 'Chili', 'More'}")).firstMatch
            for _ in 0..<4 where !(row.exists && row.isHittable) && any.exists { any.swipeLeft(); usleep(500_000) }
        }
        if !(row.exists && row.isHittable), more.exists, more.isHittable {
            more.tap()
            let listed = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Chili'")).firstMatch
            XCTAssertTrue(listed.waitForExistence(timeout: 8), "Chili isn't in the share sheet", file: file, line: line)
            listed.tap(); return
        }
        XCTAssertTrue(row.exists && row.isHittable, "Chili isn't in the share sheet", file: file, line: line)
        row.tap()
    }
}
