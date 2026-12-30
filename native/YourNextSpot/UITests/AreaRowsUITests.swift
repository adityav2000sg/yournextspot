import XCTest

/// Passport's areas are rows that open, like its cities. Demo data, so it needs no server.
final class AreaRowsUITests: XCTestCase {
    func testAnAreaOpensYourSpotsThere() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9", "-tab", "passport"]
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
        let rows = app.buttons.matching(identifier: "area.row"), first = rows.firstMatch
        XCTAssertTrue(app.buttons["Profile"].firstMatch.waitForExistence(timeout: 30)); sleep(2)
        for _ in 0..<20 where !(first.exists && first.frame.midY < app.frame.height * 0.7) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(first.exists, "No areas on Passport"); sleep(1)
        XCTAssertLessThanOrEqual(rows.count, 5)
        XCTAssertGreaterThan(first.frame.width, app.frame.width * 0.8, "Not a full row: \(first.frame)")
        XCTAssertGreaterThanOrEqual(first.frame.height, 44)
        XCTAssertTrue(first.label.contains("visit"), "Doesn't say how often: \(first.label)")
        let name = first.label.components(separatedBy: ",")[0]
        first.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(first.waitForNonExistence(timeout: 8), "\(name) didn't open")
    }
}
