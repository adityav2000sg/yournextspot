import XCTest
import StoreKitTest

/// Three free picks between Recommend and Surprise, then Chili Pro, with StoreKit test purchases (nothing is charged).
/// The demo's friends and guides do the voting, so no account or server is needed.
final class ProPicksUITests: XCTestCase {
    private var app: XCUIApplication!
    private var store: SKTestSession!
    private let yearly = "com.adityavaidya.chili.pro.yearly"
    private var extra: [String] { (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init) }

    override func setUpWithError() throws {
        continueAfterFailure = false
        store = try SKTestSession(configurationFileNamed: "ChiliPro")
        store.resetToDefaultState()
        store.clearTransactions()
        store.disableDialogs = true
        app = XCUIApplication()
    }
    override func tearDown() { store.clearTransactions() }

    private func open(_ picks: String, _ more: String...) {
        app.terminate()
        app.launchArguments = ["-demo", "-onboarded", "YES", "-whatsnew.seen", "1.3.6", "-picks", picks] + more + extra
        app.launch()
        XCTAssertTrue(app.buttons["Find a spot"].waitForExistence(timeout: 15))
        sleep(1)
    }
    private var offer: XCUIElement { app.buttons["Restore"] }
    private var last: XCUIElement { app.staticTexts["That was your last free pick this month."] }
    private var another: XCUIElement { app.buttons["Another"] }
    /// "Another", once the door in front of it is open: until then a person can't see it, but XCTest finds it.
    private func anotherOne() {
        for _ in 0..<30 where !another.isHittable { usleep(300_000) }
        another.tap()
    }
    /// TEST_RUNNER_LOOK_OUT=/some/folder also writes the pictures there.
    private func look(_ n: String) {
        let shot = app.screenshot(), a = XCTAttachment(screenshot: shot)
        a.name = n; a.lifetime = .keepAlways; add(a)
        if let o = ProcessInfo.processInfo.environment["LOOK_OUT"] { try? shot.pngRepresentation.write(to: URL(fileURLWithPath: "\(o)/\(n.replacingOccurrences(of: " ", with: "-")).png")) }
    }
    /// The X you can see: the page underneath has one too, and XCTest finds that first.
    private func close() {
        let all = app.buttons.matching(NSPredicate(format: "label == 'Close'")).allElementsBoundByIndex
        let x = all.first { $0.frame.width < 60 && $0.frame.minY >= 0 } ?? all[0]
        x.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }
    private func buy() {
        let b = app.buttons["Try a month free"].exists ? app.buttons["Try a month free"] : app.buttons["pro.buy"]
        XCTAssertTrue(b.waitForExistence(timeout: 15), "No price, so no button")
        b.tap()
        // The going-Pro moment, then on with it.
        let on = app.buttons["goingPro.go"]
        XCTAssertTrue(on.waitForExistence(timeout: 40), "Bought, and nothing happened")
        sleep(1); on.tap()
    }

    /// 0, 1, 2, 3 used, and the fourth is the offer.
    func testSurpriseCountsToThree() {
        open("0")
        app.surpriseMe()
        XCTAssertTrue(another.waitForExistence(timeout: 15))
        sleep(1)
        XCTAssertFalse(last.exists)
        look("surprise 1")
        anotherOne(); sleep(6)
        XCTAssertTrue(another.waitForExistence(timeout: 15))
        XCTAssertFalse(last.exists)
        anotherOne()
        XCTAssertTrue(last.waitForExistence(timeout: 15), "The third should say it's the last")
        look("surprise 3, the last free one")
        anotherOne()
        XCTAssertTrue(offer.waitForExistence(timeout: 8), "The fourth should be the offer")
        look("the offer")
        close()
        XCTAssertTrue(last.waitForExistence(timeout: 8), "Closing the offer goes back to the pick")
        sleep(2)
        look("back on the last pick")
        XCTAssertLessThan(app.buttons["Close"].firstMatch.frame.width, 60, "The X takes up the whole screen for VoiceOver")
        close()
        app.backHome()
        // Kept after the app is closed.
        open("kept")
        app.surpriseMe()
        XCTAssertTrue(offer.waitForExistence(timeout: 8), "The count was forgotten")
        close()
        app.backHome()
        sleep(1)
        look("home after the offer")
        XCTAssertTrue(app.buttons["Log it"].isHittable, "Home doesn't answer after closing the offer")
    }

    /// Bought from Surprise: straight on to the pick, and Another carries on. Over, it locks again.
    func testBuyingGoesOnToThePick() throws {
        open("3")
        app.surpriseMe()
        XCTAssertTrue(offer.waitForExistence(timeout: 8))
        buy()
        XCTAssertTrue(another.waitForExistence(timeout: 25), "Buying didn't go on to the pick")
        XCTAssertFalse(last.exists)
        look("bought, then the pick")
        for _ in 0..<2 { anotherOne(); sleep(5); XCTAssertTrue(another.waitForExistence(timeout: 15)); XCTAssertFalse(offer.exists) }
        // Expired.
        try store.expireSubscription(productIdentifier: yearly)
        open("3")
        sleep(3)
        app.surpriseMe()
        XCTAssertTrue(offer.waitForExistence(timeout: 8), "Pro is over, so it's the offer again")
    }

    /// Bought partway through, on the third pick's Another.
    func testBoughtMidway() {
        open("2")
        app.surpriseMe()
        XCTAssertTrue(last.waitForExistence(timeout: 15))
        anotherOne()
        XCTAssertTrue(offer.waitForExistence(timeout: 8))
        buy()
        XCTAssertTrue(another.waitForExistence(timeout: 25))
        XCTAssertFalse(last.waitForExistence(timeout: 2))
    }

    /// Already paid on this Apple Account: Restore, and on to the pick.
    @MainActor func testRestored() async throws {
        open("3")
        app.surpriseMe()
        XCTAssertTrue(offer.waitForExistence(timeout: 8))
        try await store.buyProduct(identifier: yearly)
        // The App Store may have said so already; otherwise Restore does.
        let on = app.buttons["goingPro.go"]
        if !on.waitForExistence(timeout: 15), offer.exists { offer.tap() }
        let end = Date.now + 60
        while Date.now < end, !another.exists { if on.exists, on.isHittable { on.tap() }; usleep(500_000) }
        XCTAssertTrue(another.waitForExistence(timeout: 25), "Restore didn't go on to the pick")
    }

    /// Find a spot's top pick counts once its photo and name are on the screen: on a small iPhone they start below it.
    private func showTopPick() {
        let next = app.buttons["Another pick"]
        for _ in 0..<5 where next.exists && next.frame.minY + 270 > app.frame.maxY {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.88)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.66)))
            sleep(1)
        }
    }

    /// A pick nobody has seen yet isn't used up: look at Find a spot without scrolling to the card, then open it again.
    func testAPickBelowTheScreenIsFree() throws {
        open("2")
        app.buttons["Find a spot"].tap()
        let next = app.buttons["Another pick"]
        XCTAssertTrue(next.waitForExistence(timeout: 40), "No top pick")
        sleep(3)
        try XCTSkipIf(next.frame.minY + 256 <= app.frame.maxY, "The whole card is on the screen here")
        XCTAssertFalse(last.exists, "Counted before it was seen")
        showTopPick()
        XCTAssertTrue(last.waitForExistence(timeout: 8), "Seen, but not counted")
    }

    /// Recommend counts too, and once they're used up only the top pick's place changes.
    func testRecommendSharesThem() {
        open("2")
        app.buttons["Find a spot"].tap()
        XCTAssertTrue(app.buttons["Another pick"].waitForExistence(timeout: 40), "No top pick")
        showTopPick()
        XCTAssertTrue(last.waitForExistence(timeout: 8))
        look("recommend, the last free one")
        app.buttons["Another pick"].tap()
        let more = app.buttons["morePicks"]
        XCTAssertTrue(more.waitForExistence(timeout: 10), "No row where the pick was")
        sleep(1)
        look("recommend, none left")
        XCTAssertFalse(app.buttons["Another pick"].exists && app.buttons["Another pick"].isHittable)
        more.tap()
        XCTAssertTrue(offer.waitForExistence(timeout: 8))
        buy()
        XCTAssertTrue(app.buttons["Another pick"].waitForExistence(timeout: 25), "Bought, but no top pick")
        sleep(2)
        look("recommend, bought")
    }

    /// Opening Recommend is one pick, whatever you change in it; Another is one each.
    func testLookingAroundRecommendIsOnePick() {
        open("0")
        app.buttons["Find a spot"].tap()
        let next = app.buttons["Another pick"]
        func settled(_ what: String) {
            // On a large iPhone the card can end up above what's showing, and a list only keeps what's near: back up to it.
            for _ in 0..<6 where !next.waitForExistence(timeout: 7) && app.staticTexts["More recommended places"].exists {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.66)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.8)))
            }
            if !next.waitForExistence(timeout: 40) {
                let words = app.staticTexts.allElementsBoundByIndex.prefix(40).map(\.label).joined(separator: " | ")
                return XCTFail("No top pick after \(what). On screen: \(words)")
            }
            showTopPick()
            sleep(4)
            XCTAssertFalse(app.buttons["morePicks"].exists, "Locked after \(what)")
        }
        settled("opening")
        for k in ["Cafés", "Bars", "Restaurants"] { app.buttons[k].firstMatch.tap(); settled(k) }
        // Back at the top, where the map is, and a little at a time: one long drag missed it, or ended over the sea with no spots.
        for _ in 0..<3 { app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.6)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.9))) }
        let area = app.buttons["Search this area"]
        for _ in 0..<5 where !area.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.3)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.28)))
            _ = area.waitForExistence(timeout: 3)
        }
        XCTAssertTrue(area.exists, "The map didn't move")
        area.tap()
        settled("another area")
        XCTAssertFalse(last.exists, "Changing things used picks up")
        next.tap(); settled("the second"); sleep(6)   // a pick counts once its photo is there, which takes a slow Mac longer
        XCTAssertFalse(last.exists, "Two used, not three")
        // One that was the top pick before the area changed has been counted already today, and comes round free.
        next.tap(); settled("the third")
        for k in 0..<3 where !last.waitForExistence(timeout: 10) { next.tap(); settled("one more, \(k)") }
        XCTAssertTrue(last.exists, "The third new one should say it's the last")
        look("recommend, third after looking around")
        // Still the same look: changing the kind doesn't lock it.
        app.buttons["Cafés"].firstMatch.tap(); settled("a change on the last one")
        next.tap()
        XCTAssertTrue(app.buttons["morePicks"].waitForExistence(timeout: 10), "The fourth should be locked")
    }

    /// The App Store has no plans to sell: nobody is locked out. Once it does, the lock starts.
    func testNothingToBuyNeverLocks() throws {
        store = nil
        let empty = try SKTestSession(configurationFileNamed: "NothingToBuy")
        store = empty
        open("3")
        sleep(2)
        app.surpriseMe()
        for _ in 0..<2 {
            XCTAssertTrue(another.waitForExistence(timeout: 15), "Locked with nothing to buy")
            XCTAssertFalse(offer.exists); XCTAssertFalse(last.exists)
            anotherOne(); sleep(6)
        }
        look("surprise, nothing to buy")
        close()
        app.backHome()
        sleep(1)
        app.buttons["Find a spot"].tap()
        let next = app.buttons["Another pick"]
        XCTAssertTrue(next.waitForExistence(timeout: 40), "No top pick with nothing to buy")
        sleep(3); next.tap(); sleep(3)
        XCTAssertTrue(next.exists); XCTAssertFalse(app.buttons["morePicks"].exists); XCTAssertFalse(last.exists)
        look("recommend, nothing to buy")
        // Prices arrive while Chili is in the background.
        app.buttons["Close"].firstMatch.tap()
        XCUIDevice.shared.press(.home); sleep(2)
        store = try SKTestSession(configurationFileNamed: "ChiliPro")
        store.disableDialogs = true; store.clearTransactions()
        app.activate()
        XCTAssertTrue(app.buttons["Find a spot"].waitForExistence(timeout: 10))
        sleep(3)
        app.surpriseMe()
        XCTAssertTrue(offer.waitForExistence(timeout: 8), "There are prices, so it should be locked")
        look("locked once there are prices")
    }

    /// Three a month: locked, still locked with the clock moved back, open again next month, and moving back after that gives nothing.
    func testANewMonthBringsThreeMore() {
        func surprise() { app.surpriseMe() }
        // The third, for real, so it's kept.
        open("2")
        surprise()
        XCTAssertTrue(last.waitForExistence(timeout: 15))
        open("kept"); sleep(2); surprise()
        XCTAssertTrue(offer.waitForExistence(timeout: 8), "Three used this month")
        open("kept", "-monthsOn", "-1"); sleep(2); surprise()
        XCTAssertTrue(offer.waitForExistence(timeout: 8), "Moving the clock back gave picks")
        // Next month: exactly three.
        open("kept", "-monthsOn", "1"); sleep(2); surprise()
        for n in 1...3 {
            XCTAssertTrue(another.waitForExistence(timeout: 15), "Still locked in a new month")
            sleep(1)
            XCTAssertEqual(last.exists, n == 3, "Pick \(n) of the new month")
            if n == 3 { look("last free pick of the new month") }
            anotherOne()
            if n < 3 { sleep(6) }
        }
        XCTAssertTrue(offer.waitForExistence(timeout: 8), "A fourth in the new month")
        open("kept"); sleep(2); surprise()
        XCTAssertTrue(offer.waitForExistence(timeout: 8), "Going back a month gave picks")
        // Recommend says so too, and opens the month after.
        close()
        app.backHome()
        app.buttons["Find a spot"].tap()
        XCTAssertTrue(app.buttons["morePicks"].waitForExistence(timeout: 40))
        sleep(1)
        look("recommend, locked this month")
        open("kept", "-monthsOn", "2"); sleep(2)
        app.buttons["Find a spot"].tap()
        XCTAssertTrue(app.buttons["Another pick"].waitForExistence(timeout: 40), "Recommend is still locked in a new month")
        XCTAssertFalse(app.buttons["morePicks"].exists)
    }

    /// Nothing counts while you're offline.
    func testOfflineIsFree() {
        open("2", "-offline")
        app.surpriseMe()
        XCTAssertTrue(another.waitForExistence(timeout: 15))
        anotherOne(); sleep(6)
        XCTAssertTrue(another.waitForExistence(timeout: 15))
        XCTAssertFalse(last.exists); XCTAssertFalse(offer.exists)
    }
}
