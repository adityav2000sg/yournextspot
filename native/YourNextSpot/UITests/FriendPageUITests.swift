import XCTest

/// A friend's page: Message and Friends are plainly buttons, the match says why, and nothing hides under anything.
final class FriendPageUITests: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() { continueAfterFailure = false }

    private func open(_ id: String, _ more: String...) {
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9", "-AppleLanguages", "(en)", "-AppleLocale", "en_SG", "-tab", "friends", "-friend", id, "-store", "SGP", "-freshStart"] + more
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
    }
    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
        if let o = ProcessInfo.processInfo.environment["LOOK_OUT"] { try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(o)/\(name.replacingOccurrences(of: " ", with: "-")).png")) }
    }
    private func says(_ s: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch }
    private func reach(_ s: String) {
        for _ in 0..<12 where !(says(s).exists && says(s).isHittable && says(s).frame.maxY < app.frame.height * 0.94) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(says(s).exists && says(s).isHittable, "\(s) can't be reached"); XCTAssertLessThanOrEqual(says(s).frame.maxX, app.frame.width, "\(s) runs off the side")
    }

    /// The map of where they go fills the screen, and a pin opens your friend's visit.
    func testTheirMapOpens() {
        open("f-priya")
        XCTAssertTrue(says("You and Priya").waitForExistence(timeout: 25))
        let map = app.descendants(matching: .any)["map.whole"].firstMatch
        for _ in 0..<12 where !(map.exists && map.isHittable && map.frame.maxY < app.frame.height * 0.9) { app.swipeUp(velocity: .slow) }
        map.tap()
        let pin = app.buttons["map.whole.pin"].firstMatch
        XCTAssertTrue(pin.waitForExistence(timeout: 12), "No pins to tap"); sleep(2); shot("whole map"); pin.tap()
        let row = app.descendants(matching: .any)["map.whole.open"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6), "Nothing came up"); sleep(1); shot("pin tapped"); row.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 8), "The visit didn't open"); sleep(1); shot("the visit")
    }

    func testWhyYouMatch() {
        open("f-priya")
        XCTAssertTrue(says("You and Priya").waitForExistence(timeout: 25)); sleep(3); shot("friend page")
        XCTAssertTrue(app.buttons["profile.message"].isHittable, "No Message button")
        for (i, line) in ["You both love", "Where you disagree", "You're harder to please", "All 8 places", "Where Priya goes", "Recent spots"].enumerated() { reach(line); shot("friend page \(i + 2)") }
    }

    func testTooFewPlacesInCommon() {
        open("f-arjun")
        XCTAssertTrue(says("You and Arjun").waitForExistence(timeout: 25)); reach("After 3 places in common"); shot("friend page, no match yet")
    }

    /// In the largest text: both buttons whole and on the screen, and the match still reachable.
    func testTheLargestText() {
        open("f-priya", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL")
        XCTAssertTrue(app.buttons["profile.message"].waitForExistence(timeout: 25)); sleep(3); shot("friend page, largest text")
        let message = app.buttons["profile.message"].firstMatch, friends = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Friends, '")).firstMatch
        reach("Message"); shot("friend page, largest text 2")
        for b in [message, friends] {
            XCTAssertTrue(b.exists, "A button is missing")
            XCTAssertGreaterThanOrEqual(b.frame.minX, 0); XCTAssertLessThanOrEqual(b.frame.maxX, app.frame.width, "\(b.label) runs off the side")
        }
        XCTAssertFalse(message.frame.intersects(friends.frame), "Message and Friends overlap")
        for (i, line) in ["You both love", "Where you disagree"].enumerated() { reach(line); shot("friend page, largest text \(i + 3)") }
    }
}
