import XCTest

/// The year's video is seen before it's shared. Demo data, so it needs no server.
final class YearVideoUITests: XCTestCase {
    func testTheVideoIsSeenFirst() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9", "-tab", "passport"]
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'My year on the map'")).firstMatch
        XCTAssertTrue(app.buttons["Profile"].firstMatch.waitForExistence(timeout: 30)); sleep(2)
        for _ in 0..<30 where !(row.exists && row.frame.midY < app.frame.height * 0.75) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(row.exists, "No way to the video on Passport"); sleep(1); row.tap()
        let share = app.buttons["Share video"].firstMatch, sheet = app.otherElements["ActivityListView"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 10), "The page didn't open"); XCTAssertFalse(share.isEnabled, "Nothing to share yet")
        let before = share.frame
        XCTAssertTrue(app.staticTexts["Your video is ready"].waitForExistence(timeout: 300), "Never finished"); sleep(3)
        XCTAssertFalse(sheet.exists, "It went straight to sharing")
        XCTAssertTrue(share.isEnabled && share.isHittable); XCTAssertEqual(share.frame.minY, before.minY, accuracy: 2, "The page jumped")
        XCTAssertLessThanOrEqual(share.frame.maxY, app.frame.maxY - 8, "The button runs off the bottom")
        share.tap(); XCTAssertTrue(sheet.waitForExistence(timeout: 20), "Nothing to share with")
    }
}
