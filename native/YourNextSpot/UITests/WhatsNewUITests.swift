import XCTest

/// What's new after an update: it plays once, a tap moves it on, Skip goes to the list, and Home answers afterwards.
final class WhatsNewUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    /// TEST_RUNNER_CHILI_ARGS="-appearance 1" runs the same thing in light mode.
    private func launch(_ args: [String]) {
        app.launchArguments = args + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
    }

    private func keep(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name; a.lifetime = .keepAlways
        add(a)
    }

    private func homeAnswers() {
        let friends = app.tabBars.buttons["Friends"]
        XCTAssertTrue(friends.waitForExistence(timeout: 12), "Home didn't come in")
        friends.tap()
        XCTAssertTrue(friends.isSelected)
    }

    /// Left alone, it plays to the list and waits there.
    func testPlaysThrough() {
        launch(["-demo", "-whatsNew"])
        for i in 0..<12 { keep(String(format: "film-%02d", i)); usleep(700_000) }
        let open = app.buttons["Open Chili"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        sleep(2)
        keep("list")
        open.tap()
        homeAnswers()
    }

    func testSkipThenOpenTheCard() {
        launch(["-demo", "-whatsNew"])
        XCTAssertTrue(app.buttons["Skip"].waitForExistence(timeout: 8))
        app.buttons["Skip"].tap()
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Your card, lit up'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 4))
        sleep(1)
        keep("skipped")
        card.tap()
        let passport = app.tabBars.buttons["Passport"]
        XCTAssertTrue(passport.waitForExistence(timeout: 12))
        XCTAssertTrue(passport.isSelected, "The card's row didn't open Passport")
    }

    /// The other two rows open the real thing: where a trip is planned, and a guide to edit.
    func testTripAndGuideRowsOpen() {
        for (row, there) in [("Say where you", "tripSentence"), ("Your favourites, in one link", "guideIntro")] {
            launch(["-demo", "-whatsNew", "built"])
            XCTAssertTrue(app.buttons["Skip"].waitForExistence(timeout: 8)); app.buttons["Skip"].tap()
            let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
            XCTAssertTrue(b.waitForExistence(timeout: 4)); sleep(1); keep("rows"); b.tap()
            XCTAssertTrue(app.descendants(matching: .any)[there].firstMatch.waitForExistence(timeout: 12), "\(row) opened nothing"); sleep(1); keep(row)
            app.terminate()
        }
    }

    /// Nowhere loved yet: the guide's row lands on Passport and says what a guide takes. The trip's row works all the same.
    func testRowsWithNothingLogged() {
        for (row, tab) in [("Your favourites, in one link", "Passport"), ("Say where you", "Home")] {
            launch(["-freshStart", "-onboarded", "YES", "-whatsnew.seen", "1.3.5"])
            XCTAssertTrue(app.buttons["Skip"].waitForExistence(timeout: 12)); app.buttons["Skip"].tap()
            let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).firstMatch
            XCTAssertTrue(b.waitForExistence(timeout: 4)); sleep(1); b.tap()
            if tab == "Passport" {
                XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'three places in one city'")).firstMatch.waitForExistence(timeout: 8), "Nothing said why")
                XCTAssertTrue(app.tabBars.buttons["Passport"].isSelected)
            } else { XCTAssertTrue(app.descendants(matching: .any)["tripSentence"].firstMatch.waitForExistence(timeout: 12), "The trips page didn't open") }
            keep("nothing logged, " + tab); app.terminate()
        }
    }

    /// From Settings, where a sheet is still closing when the guide's opens.
    func testGuideRowFromSettings() {
        launch(["-demo", "-profile"])
        let about = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'About Chili'")).firstMatch
        for _ in 0..<8 where !(about.exists && about.isHittable) { app.swipeUp() }
        about.tap()
        let again = app.buttons["See what's new again"]
        XCTAssertTrue(again.waitForExistence(timeout: 5)); again.tap()
        XCTAssertTrue(app.buttons["Skip"].waitForExistence(timeout: 6)); app.buttons["Skip"].tap()
        let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Your favourites, in one link'")).firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 4)); sleep(1); b.tap()
        XCTAssertTrue(app.descendants(matching: .any)["guideIntro"].firstMatch.waitForExistence(timeout: 12), "The guide didn't open"); keep("guide from settings")
    }

    func testTapsMoveItOn() {
        launch(["-demo", "-whatsNew"])
        XCTAssertTrue(app.buttons["Skip"].waitForExistence(timeout: 8))
        // Up by the title, so a tap that comes after the list is up meets no row.
        for i in 0..<4 { app.coordinate(withNormalizedOffset: .init(dx: 0.3, dy: 0.12)).tap(); usleep(700_000); keep("tap-\(i)") }
        XCTAssertTrue(app.buttons["Open Chili"].waitForExistence(timeout: 6))
    }

    func testSmallUpdateGoesHomeByItself() {
        launch(["-demo", "-whatsNew", "small"])
        sleep(1)
        keep("small")
        homeAnswers()
    }

    /// Someone who had 1.3.5: it plays, and the next open goes straight to Home. A new install never sees it.
    func testPlaysOncePerVersion() {
        launch(["-freshStart"])
        sleep(3)
        XCTAssertFalse(app.buttons["Skip"].exists && app.staticTexts["New on the menu"].exists, "A new install saw what's new")
        app.terminate()
        launch(["-freshStart", "-onboarded", "YES", "-whatsnew.seen", "1.3.5"])
        XCTAssertTrue(app.buttons["Skip"].waitForExistence(timeout: 8), "An update didn't show what's new")
        app.buttons["Skip"].tap()
        let open = app.buttons["Open Chili"]
        XCTAssertTrue(open.waitForExistence(timeout: 4))
        sleep(1)
        open.tap()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 12))
        app.terminate()
        launch(["-onboarded", "YES"])
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["Open Chili"].exists, "It played twice")
    }

    /// The film never gets going (-newsLate): Chili opens without it, and nobody is left on the logo.
    func testNeverStuckOnTheLogo() {
        launch(["-demo", "-whatsNew", "-newsLate"])
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 8), "Stuck on the logo")
        homeAnswers()
    }

    /// A phone that only manages a few frames a second (-newsSlow): the film skips frames and still gets to its end. If it
    /// couldn't start within two seconds (a first launch on a busy machine), Chili opens without it. Never stuck halfway.
    func testSlowPhoneGetsToTheEnd() {
        launch(["-demo", "-whatsNew", "built", "-newsSlow"])
        let end = app.buttons["Open Chili"], home = app.tabBars.buttons["Home"], until = Date.now + 30
        var there: String?
        while there == nil, Date.now < until {
            if end.exists { there = "the end" } else if home.exists { there = "Home" } else { usleep(300_000) }
        }
        keep("slow phone: " + (there ?? "stuck"))
        XCTAssertNotNil(there, "The film stood still")
    }

    /// Opened by a link: what the link is for comes first.
    func testALinkGoesFirst() {
        launch(["-demo", "-whatsNew"])
        XCTAssertTrue(app.buttons["Skip"].waitForExistence(timeout: 8))
        app.open(URL(string: "yournextspot://hottakes")!)
        XCTAssertFalse(app.buttons["Skip"].waitForExistence(timeout: 3) && app.staticTexts["New on the menu"].exists)
        sleep(2)
        keep("link")
    }

    /// Settings: play it again.
    func testReplayFromSettings() {
        launch(["-demo", "-profile"])
        let about = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'About Chili'")).firstMatch
        for _ in 0..<8 where !(about.exists && about.isHittable) { app.swipeUp() }
        about.tap()
        let again = app.buttons["See what's new again"]
        XCTAssertTrue(again.waitForExistence(timeout: 5))
        again.tap()
        XCTAssertTrue(app.buttons["Skip"].waitForExistence(timeout: 6))
        app.buttons["Skip"].tap()
        XCTAssertTrue(app.buttons["Open Chili"].waitForExistence(timeout: 4))
        sleep(1)
        app.buttons["Open Chili"].tap()
        XCTAssertTrue(again.waitForExistence(timeout: 5), "Settings wasn't there afterwards")
    }
}
