import XCTest

/// Surprise me's mix: the first is somewhere nobody you know has been, and Another still finds something once finds run out.
/// Which kind comes when is in scripts/surprise-mix-test.swift.
final class SurpriseMixUITests: XCTestCase {
    func testTheFirstIsAFind() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-onboarded", "YES", "-whatsnew.seen", "1.3.6", "-picks", "0"]
        app.launch()
        XCTAssertTrue(app.buttons["Surprise"].waitForExistence(timeout: 20)); sleep(1)
        app.buttons["Surprise"].tap()
        let another = app.buttons["Another"]
        XCTAssertTrue(another.waitForExistence(timeout: 15), "Surprise me found nothing")
        let theirs = NSPredicate(format: "label CONTAINS 'Obsessed' OR label CONTAINS 'would go back' OR label CONTAINS 'hit list'")
        XCTAssertFalse(app.staticTexts.matching(theirs).firstMatch.exists, "The first surprise is a friend's favourite, or one you'd saved")
        let a = XCTAttachment(screenshot: app.screenshot()); a.lifetime = .keepAlways; add(a)
        another.tap(); sleep(3)
        XCTAssertTrue(another.waitForExistence(timeout: 15), "Another found nothing")
        XCTAssertTrue(another.isHittable, "Another is under something")
    }
}
