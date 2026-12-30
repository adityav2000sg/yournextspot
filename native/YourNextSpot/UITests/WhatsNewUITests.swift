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
        for i in 0..<18 { keep(String(format: "film-%02d", i)); usleep(700_000) }
        let open = app.buttons["Open Chili"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        sleep(2)
        keep("list")
        open.tap()
        homeAnswers()
    }

    private func row(_ name: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch }

    /// Every row opens the real thing.
    func testRowsOpenTheirTab() {
        for (name, tab) in [("Ask Chili", "Ask"), ("Trips, ", "Trips"), ("The whole street", "Home")] {
            launch(["-demo", "-whatsNew", "built"])
            XCTAssertTrue(app.buttons["Skip"].waitForExistence(timeout: 8)); app.buttons["Skip"].tap()
            XCTAssertTrue(row(name).waitForExistence(timeout: 4)); sleep(1); keep("skipped"); row(name).tap()
            let there = app.tabBars.buttons[tab]
            XCTAssertTrue(there.waitForExistence(timeout: 12)); sleep(1); keep(name)
            XCTAssertTrue(there.isSelected, "\(name) didn't open \(tab)")
            app.terminate()
        }
    }

    /// Nothing logged yet: the rows work all the same.
    func testRowsWithNothingLogged() {
        for (name, tab) in [("Trips, ", "Trips"), ("The whole street", "Home")] {
            launch(["-freshStart", "-onboarded", "YES", "-whatsnew.seen", "1.3.5"])
            XCTAssertTrue(app.buttons["Skip"].waitForExistence(timeout: 12)); app.buttons["Skip"].tap()
            XCTAssertTrue(row(name).waitForExistence(timeout: 4)); sleep(1); row(name).tap()
            let there = app.tabBars.buttons[tab]
            XCTAssertTrue(there.waitForExistence(timeout: 12)); sleep(1); keep("nothing logged, " + tab)
            XCTAssertTrue(there.isSelected, "\(name) didn't open \(tab)")
            app.terminate()
        }
    }

    /// From Settings, which closes behind it.
    func testRowFromSettings() {
        launch(["-demo", "-profile"])
        let about = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'About Chili'")).firstMatch
        for _ in 0..<8 where !(about.exists && about.isHittable) { app.swipeUp() }
        about.tap()
        let again = app.buttons["See what's new again"]
        XCTAssertTrue(again.waitForExistence(timeout: 5)); again.tap()
        XCTAssertTrue(app.buttons["Skip"].waitForExistence(timeout: 6)); app.buttons["Skip"].tap()
        XCTAssertTrue(row("Trips, ").waitForExistence(timeout: 4)); sleep(1); row("Trips, ").tap()
        let trips = app.tabBars.buttons["Trips"]
        XCTAssertTrue(trips.waitForExistence(timeout: 12)); sleep(1); keep("trips from settings")
        XCTAssertTrue(trips.isSelected, "Trips didn't open")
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
