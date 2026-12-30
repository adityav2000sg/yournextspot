import XCTest

/// First Edition, a finish picked by hand, and the page that gives it: the right words on each, and no "out of 50".
final class FirstEditionUITests: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() { continueAfterFailure = false; app = XCUIApplication() }

    private func keep(_ name: String) {
        let shot = app.screenshot(), a = XCTAttachment(screenshot: shot)
        a.name = name; a.lifetime = .keepAlways; add(a)
        if let d = ProcessInfo.processInfo.environment["LOOK_OUT"] { try? shot.pngRepresentation.write(to: URL(fileURLWithPath: d + "/" + name + ".png")) }
    }
    private func has(_ s: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch }

    /// Passport, "What makes you one", down to your card.
    private func cardPage(_ args: [String], says words: String, _ name: String) {
        app.launchArguments = ["-demo"] + args; app.launch()
        XCTAssertTrue(app.tabBars.buttons["Passport"].waitForExistence(timeout: 30)); app.tabBars.buttons["Passport"].tap()
        let more = app.buttons["What makes you one"]
        XCTAssertTrue(more.waitForExistence(timeout: 15)); more.tap()
        let line = has(words)
        for _ in 0..<12 where !(line.exists && line.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(line.exists && line.isHittable, "Not on the card page: \(words)"); sleep(1); keep(name)
    }

    func testFirstEditionCard() { cardPage(["-firstEdition", "-card.finish", ""], says: "You were here at the start.", "first edition") }
    func testAPickedScoville() { cardPage(["-invited", "10", "-card.finish", "scoville"], says: "Your pick. It stays the same when your type changes", "scoville picked") }

    func testGrowthHasNoLimit() {
        app.launchArguments = ["-demo", "-profile", "-growthAdmin"]; app.launch()
        let field = app.textFields["Friend code or @username"]
        for _ in 0..<25 where !(field.exists && field.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(field.exists && field.isHittable, "The First Edition section isn't there"); sleep(1); keep("growth first edition")
        XCTAssertFalse(has("of 50").exists); XCTAssertFalse(has("/50").exists); XCTAssertFalse(has("/ 50").exists)
    }
}
