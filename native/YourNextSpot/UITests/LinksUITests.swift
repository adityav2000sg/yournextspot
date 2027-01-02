import XCTest

/// Whatever Chili names opens: a visit opens the visit, and from it the place, the people and the dishes.
/// Boss, 31 December 2026: "making sure things link to each other, like how Revolut does it."
final class LinksUITests: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() { continueAfterFailure = false; app = XCUIApplication() }

    private func open(_ args: String...) {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9", "-AppleLanguages", "(en)", "-freshStart"] + args
        app.launch()
    }
    private func button(_ format: String, _ a: String = "") -> XCUIElement { app.buttons.matching(NSPredicate(format: format, a)).firstMatch }
    private func find(_ e: XCUIElement, _ what: String) -> XCUIElement {
        _ = e.waitForExistence(timeout: 6)
        for _ in 0..<10 where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(e.exists && e.isHittable, "\(what) isn't there to tap"); return e
    }
    private var onVisit: XCUIElement { app.buttons["Edit"].firstMatch }
    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    func testAVisitOpensTheVisitAndEverythingOnIt() {
        open("-place", "cicheti", "-visit")
        XCTAssertTrue(onVisit.waitForExistence(timeout: 20), "The visit didn't open"); sleep(1); shot("links visit")
        find(button("label CONTAINS 'Priya' AND NOT (label CONTAINS 'their visit')"), "Priya's name").tap(); sleep(2); shot("links friend")
        XCTAssertFalse(onVisit.isHittable, "Her name opened nothing")
    }

    func testTheListOfVisitsOpensVisits() {
        open("-visits")
        let row = app.scrollViews.buttons.matching(NSPredicate(format: "label CONTAINS ' in '")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20)); row.tap()
        XCTAssertTrue(onVisit.waitForExistence(timeout: 10), "The list opened the place, not the visit"); sleep(1); shot("links from the list")
        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(onVisit.waitForNonExistence(timeout: 6), "Back didn't go back")
    }

    func testADishOnThePlaceOpensTheDish() {
        open("-place", "cicheti")
        XCTAssertTrue(app.buttons["Directions"].waitForExistence(timeout: 20))
        find(app.buttons["place.dish"].firstMatch, "A dish you've had").tap(); sleep(1); shot("links dish tapped")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Had '")).firstMatch.waitForExistence(timeout: 8), "The dish didn't open"); shot("links dish")
    }
}
