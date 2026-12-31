import XCTest

/// Surprise me's mix: the first is somewhere nobody you know has been, and Another still finds something once finds run out.
/// Which kind comes when is in scripts/surprise-mix-test.swift.
final class SurpriseMixUITests: XCTestCase {
    func testTheFirstIsAFind() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-onboarded", "YES", "-whatsnew.seen", "1.3.6", "-picks", "0", "-surprise.recent", "none", "-surprise.mix", "none"]
        app.launch()
        XCTAssertTrue(app.buttons["Surprise"].waitForExistence(timeout: 20)); sleep(1)
        app.buttons["Surprise"].tap()
        let another = app.buttons["Another"]
        XCTAssertTrue(another.waitForExistence(timeout: 15), "Surprise me found nothing")
        // The page's own words: Home is still underneath, with friends' verdicts of its own.
        let find = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Nobody you know has been'")).firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 5), "The first surprise is a friend's favourite, or one you'd saved")
        print("STREET surprise \(find.label)")
        let a = XCTAttachment(screenshot: app.screenshot()); a.lifetime = .keepAlways; add(a)
        another.tap(); sleep(3)
        XCTAssertTrue(another.waitForExistence(timeout: 15), "Another found nothing")
        XCTAssertTrue(another.isHittable, "Another is under something")
    }
}
