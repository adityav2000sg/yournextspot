import XCTest

/// Friends offered while their name is being typed, in Ask and in Your spots. Runs on the demo; nothing reaches the server.
final class FriendBubblesUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() { continueAfterFailure = false; app = XCUIApplication() }

    private func launch(_ args: [String]) {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-manyK"] + args
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
    }
    private func shot(_ name: String) {
        guard let out = ProcessInfo.processInfo.environment["LOG_OUT"] else { return }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }
    private var bubbles: XCUIElementQuery { app.buttons.matching(identifier: "friend.bubble") }

    /// Ten people with a K: the row slides, a tap finishes the name, and the keyboard stays.
    func testAskOffersFriends() {
        launch(["-tab", "ask"])
        let field = app.descendants(matching: .any)["ask.field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20)); field.tap()
        app.typeText("The bar with "); sleep(2); shot("ask-no-row")
        app.typeText("K")
        XCTAssertTrue(bubbles.firstMatch.waitForExistence(timeout: 8), "Nobody offered")
        XCTAssertEqual(bubbles.count, 10); sleep(1); shot("ask-k")
        XCTAssertLessThan(bubbles.firstMatch.frame.maxY, field.frame.minY + 1, "The names cover the field")
        let last = bubbles.element(boundBy: 9)
        for _ in 0..<8 where !(last.frame.maxX <= app.frame.width && last.isHittable) { app.scrollViews.containing(.button, identifier: "friend.bubble").firstMatch.swipeLeft() }
        XCTAssertTrue(last.isHittable, "The row doesn't slide"); shot("ask-k-end")
        last.tap()
        XCTAssertEqual(field.value as? String, "The bar with Kofi Mensah ")
        XCTAssertTrue(bubbles.firstMatch.waitForNonExistence(timeout: 4)); XCTAssertTrue(app.keyboards.firstMatch.exists, "The keyboard went")
        app.typeText("in M"); XCTAssertTrue(bubbles.firstMatch.waitForExistence(timeout: 5)); shot("ask-next")
    }

    /// Your spots offers only people you've been out with, and picking one finds the visits with them.
    func testYourSpotsOffersFriends() {
        launch(["-spotsList"])
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20)); field.tap()
        app.typeText("K"); sleep(2)
        XCTAssertFalse(bubbles.firstMatch.exists, "Offers someone they've never been out with")
        app.typeText(XCUIKeyboardKey.delete.rawValue + "ar")
        XCTAssertTrue(bubbles.firstMatch.waitForExistence(timeout: 8), "Nobody offered"); sleep(1); shot("spots-ar")
        XCTAssertEqual(bubbles.count, 1)
        bubbles.firstMatch.tap()
        XCTAssertEqual(field.value as? String, "Arjun ")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "The keyboard went"); sleep(1); shot("spots-arjun")
    }
}
