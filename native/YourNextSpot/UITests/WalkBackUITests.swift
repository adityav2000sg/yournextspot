import XCTest

/// Your past: the year on the page, the calendar being read, and the questions one at a time.
final class WalkBackUITests: XCTestCase {
    private var app: XCUIApplication!
    private func go(_ more: [String]) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9", "-AppleLanguages", "(en)"] + more
        app.launch()
    }
    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    private func says(_ s: String) -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch.waitForExistence(timeout: 5)
    }

    func testTheCalendarIsReadBack() {
        go(["-tab", "passport", "-yourPast", "-scanDemo"])
        XCTAssertTrue(app.staticTexts["Reading your calendar"].waitForExistence(timeout: 20)); shot("reading")
        XCTAssertTrue(app.staticTexts["Found just now"].waitForExistence(timeout: 20)); shot("reading, a find")
        XCTAssertTrue(app.buttons["past.walk"].waitForExistence(timeout: 60)); shot("your past")
    }

    /// Yes comes first and the verdict after it. No moves on, and Undo brings it back.
    func testOneQuestionAtATime() {
        go(["-tab", "passport", "-yourPast", "-pastFinds"])
        let walk = app.buttons["past.walk"].firstMatch
        XCTAssertTrue(walk.waitForExistence(timeout: 20)); sleep(2); shot("year")
        for _ in 0..<4 where !walk.isHittable { app.swipeUp() }
        walk.tap()
        XCTAssertTrue(app.buttons["walk.yes"].waitForExistence(timeout: 8)); sleep(3); shot("question")
        XCTAssertFalse(app.buttons["Obsessed"].exists, "The verdict came before the yes")
        XCTAssertTrue(app.navigationBars["5 to go"].exists)
        XCTAssertTrue(says("From your calendar “Personal (iCloud)”"), "It doesn't say which calendar")
        app.buttons["walk.no"].tap()
        XCTAssertTrue(app.navigationBars["4 to go"].waitForExistence(timeout: 5)); sleep(1); shot("three days")
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["5 to go"].waitForExistence(timeout: 5))
        app.buttons["walk.yes"].tap(); sleep(1); shot("verdict")
        app.buttons["Obsessed"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["4 to go"].waitForExistence(timeout: 5))
        // The next place was found on three days: one tap saves them all.
        app.buttons["Solid"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["3 to go"].waitForExistence(timeout: 5)); sleep(3); shot("next")
        app.buttons["walk.list"].tap(); sleep(1); shot("all of them")
        app.terminate()
    }

    func testWaitingOnYouOpened() {
        go(["-tab", "home", "-pending", "9"])
        let all = app.buttons.matching(NSPredicate(format: "label MATCHES 'See all [0-9]+'")).firstMatch
        for _ in 0..<6 where !all.isHittable { app.swipeUp() }
        all.tap()
        XCTAssertTrue(app.staticTexts["People"].waitForExistence(timeout: 8)); sleep(2); shot("waiting on you")
        XCTAssertTrue(says("From your calendar “Personal (iCloud)”"), "Last night's dinner doesn't say where it's from")
        let walk = app.buttons["waiting.walk"].firstMatch
        for _ in 0..<4 where !walk.isHittable { app.swipeUp() }
        shot("waiting on you, further down"); walk.tap()
        XCTAssertTrue(app.buttons["walk.yes"].waitForExistence(timeout: 8))
    }
}
