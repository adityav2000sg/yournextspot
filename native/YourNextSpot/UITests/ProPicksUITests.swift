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
        XCTAssertTrue(app.buttons["Surprise"].waitForExistence(timeout: 15))
        sleep(1)
    }
    private var offer: XCUIElement { app.buttons["Restore"] }
    private var last: XCUIElement { app.staticTexts["That was your last free pick this month."] }
    private var another: XCUIElement { app.buttons["Another"] }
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
        app.buttons["Surprise"].tap()
        XCTAssertTrue(another.waitForExistence(timeout: 15))
        sleep(1)
        XCTAssertFalse(last.exists)
        look("surprise 1")
        another.tap(); sleep(6)
        XCTAssertTrue(another.waitForExistence(timeout: 15))
        XCTAssertFalse(last.exists)
        another.tap()
        XCTAssertTrue(last.waitForExistence(timeout: 15), "The third should say it's the last")
        look("surprise 3, the last free one")
        another.tap()
        XCTAssertTrue(offer.waitForExistence(timeout: 8), "The fourth should be the offer")
        look("the offer")
        close()
        XCTAssertTrue(last.waitForExistence(timeout: 8), "Closing the offer goes back to the pick")
        sleep(2)
        look("back on the last pick")
        XCTAssertLessThan(app.buttons["Close"].firstMatch.frame.width, 60, "The X takes up the whole screen for VoiceOver")
        close()
        XCTAssertTrue(app.buttons["Log it"].waitForExistence(timeout: 8))
        // Kept after the app is closed.
        open("kept")
        app.buttons["Surprise"].tap()
        XCTAssertTrue(offer.waitForExistence(timeout: 8), "The count was forgotten")
        close()
        XCTAssertTrue(app.buttons["Log it"].waitForExistence(timeout: 8))
        sleep(1)
        look("home after the offer")
        XCTAssertTrue(app.buttons["Log it"].isHittable, "Home doesn't answer after closing the offer")
    }

    /// Bought from Surprise: straight on to the pick, and Another carries on. Over, it locks again.
    func testBuyingGoesOnToThePick() throws {
        open("3")
        app.buttons["Surprise"].tap()
        XCTAssertTrue(offer.waitForExistence(timeout: 8))
        buy()
        XCTAssertTrue(another.waitForExistence(timeout: 25), "Buying didn't go on to the pick")
        XCTAssertFalse(last.exists)
        look("bought, then the pick")
        for _ in 0..<2 { another.tap(); sleep(5); XCTAssertTrue(another.waitForExistence(timeout: 15)); XCTAssertFalse(offer.exists) }
        // Expired.
        try store.expireSubscription(productIdentifier: yearly)
        open("3")
        sleep(3)
        app.buttons["Surprise"].tap()
        XCTAssertTrue(offer.waitForExistence(timeout: 8), "Pro is over, so it's the offer again")
    }

    /// Bought partway through, on the third pick's Another.
    func testBoughtMidway() {
        open("2")
        app.buttons["Surprise"].tap()
        XCTAssertTrue(last.waitForExistence(timeout: 15))
        another.tap()
        XCTAssertTrue(offer.waitForExistence(timeout: 8))
        buy()
        XCTAssertTrue(another.waitForExistence(timeout: 25))
        XCTAssertFalse(last.waitForExistence(timeout: 2))
    }

    /// Already paid on this Apple Account: Restore, and on to the pick.
    @MainActor func testRestored() async throws {
        open("3")
        app.buttons["Surprise"].tap()
        XCTAssertTrue(offer.waitForExistence(timeout: 8))
        try await store.buyProduct(identifier: yearly)
        // The App Store may have said so already; otherwise Restore does.
        let on = app.buttons["goingPro.go"]
        if !on.waitForExistence(timeout: 15), offer.exists { offer.tap() }
        let end = Date.now + 60
        while Date.now < end, !another.exists { if on.exists, on.isHittable { on.tap() }; usleep(500_000) }
        XCTAssertTrue(another.waitForExistence(timeout: 25), "Restore didn't go on to the pick")
    }

    /// Recommend counts too, and once they're used up only the top pick's place changes.
    func testRecommendSharesThem() {
        open("2")
        app.buttons["Recommend"].tap()
        XCTAssertTrue(app.buttons["Another pick"].waitForExistence(timeout: 40), "No top pick")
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
        app.buttons["Recommend"].tap()
        let next = app.buttons["Another pick"]
        func settled(_ what: String) {
            if !next.waitForExistence(timeout: 40) {
                let words = app.staticTexts.allElementsBoundByIndex.prefix(40).map(\.label).joined(separator: " | ")
                return XCTFail("No top pick after \(what). On screen: \(words)")
            }
            sleep(4)
            XCTAssertFalse(app.buttons["morePicks"].exists, "Locked after \(what)")
        }
        settled("opening")
        for k in ["Cafés", "Bars", "Restaurants"] { app.buttons[k].firstMatch.tap(); settled(k) }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.42)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.36)))
        let area = app.buttons["Search this area"]
        XCTAssertTrue(area.waitForExistence(timeout: 6), "The map didn't move")
        area.tap()
        settled("another area")
        XCTAssertFalse(last.exists, "Changing things used picks up")
        next.tap(); settled("the second")
        XCTAssertFalse(last.exists, "Two used, not three")
        next.tap(); settled("the third")
        XCTAssertTrue(last.exists, "The third should say it's the last")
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
        app.buttons["Surprise"].tap()
        for _ in 0..<2 {
            XCTAssertTrue(another.waitForExistence(timeout: 15), "Locked with nothing to buy")
            XCTAssertFalse(offer.exists); XCTAssertFalse(last.exists)
            another.tap(); sleep(6)
        }
        look("surprise, nothing to buy")
        close()
        XCTAssertTrue(app.buttons["Recommend"].waitForExistence(timeout: 8))
        sleep(1)
        app.buttons["Recommend"].tap()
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
        XCTAssertTrue(app.buttons["Surprise"].waitForExistence(timeout: 10))
        sleep(3)
        app.buttons["Surprise"].tap()
        XCTAssertTrue(offer.waitForExistence(timeout: 8), "There are prices, so it should be locked")
        look("locked once there are prices")
    }

    /// Three a month: locked, still locked with the clock moved back, open again next month, and moving back after that gives nothing.
    func testANewMonthBringsThreeMore() {
        func surprise() { app.buttons["Surprise"].tap() }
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
            another.tap()
            if n < 3 { sleep(6) }
        }
        XCTAssertTrue(offer.waitForExistence(timeout: 8), "A fourth in the new month")
        open("kept"); sleep(2); surprise()
        XCTAssertTrue(offer.waitForExistence(timeout: 8), "Going back a month gave picks")
        // Recommend says so too, and opens the month after.
        close()
        sleep(1)
        app.buttons["Recommend"].tap()
        XCTAssertTrue(app.buttons["morePicks"].waitForExistence(timeout: 40))
        sleep(1)
        look("recommend, locked this month")
        open("kept", "-monthsOn", "2"); sleep(2)
        app.buttons["Recommend"].tap()
        XCTAssertTrue(app.buttons["Another pick"].waitForExistence(timeout: 40), "Recommend is still locked in a new month")
        XCTAssertFalse(app.buttons["morePicks"].exists)
    }

    /// Nothing counts while you're offline.
    func testOfflineIsFree() {
        open("2", "-offline")
        app.buttons["Surprise"].tap()
        XCTAssertTrue(another.waitForExistence(timeout: 15))
        another.tap(); sleep(6)
        XCTAssertTrue(another.waitForExistence(timeout: 15))
        XCTAssertFalse(last.exists); XCTAssertFalse(offer.exists)
    }
}
