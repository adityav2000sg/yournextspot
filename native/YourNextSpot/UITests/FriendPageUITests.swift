import XCTest

/// A friend's page: Message and Friends are plainly buttons, the match says why, and nothing hides under anything.
final class FriendPageUITests: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() { continueAfterFailure = false }

    private func open(_ id: String) {
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9", "-AppleLanguages", "(en)", "-AppleLocale", "en_SG", "-tab", "friends", "-friend", id, "-store", "SGP", "-freshStart"]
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
}
