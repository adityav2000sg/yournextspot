import XCTest
import StoreKitTest

/// Buying Pro when it doesn't go straight: backed out, failed, waiting for a parent's yes, over. And each free limit, from
/// meeting it to having what's behind it. Apple's test store: nothing is charged.
final class ProBuyUITests: XCTestCase {
    private var app: XCUIApplication!
    private var store: SKTestSession!
    private let yearly = "com.adityavaidya.chili.pro.yearly", monthly = "com.adityavaidya.chili.pro.monthly"

    override func setUpWithError() throws {
        continueAfterFailure = false
        store = try SKTestSession(configurationFileNamed: "ChiliPro")
        store.resetToDefaultState(); store.clearTransactions(); store.disableDialogs = true
        app = XCUIApplication()
    }
    override func tearDown() { store?.resetToDefaultState(); store?.clearTransactions() }

    private func open(_ args: [String]) {
        app.terminate()
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + args
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch(); XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20)); sleep(3)   // the prices are asked for at launch
    }
    private var restore: XCUIElement { app.buttons["Restore"] }
    private var buy: XCUIElement { app.buttons["pro.buy"] }
    private var on: XCUIElement { app.buttons["goingPro.go"] }
    private var sold: XCUIElement { app.buttons["pro.banner"] }
    private func says(_ s: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch }
    private func look(_ n: String) { let a = XCTAttachment(screenshot: app.screenshot()); a.name = n; a.lifetime = .keepAlways; add(a) }
    private func close() {
        let all = app.buttons.matching(NSPredicate(format: "label == 'Close'")).allElementsBoundByIndex
        guard let x = all.first(where: { $0.frame.width < 60 && $0.frame.minY >= 0 }) ?? all.first else { return XCTFail("No way out") }
        x.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }
    @discardableResult private func reach(_ e: XCUIElement, _ what: String) -> XCUIElement {
        _ = e.waitForExistence(timeout: 8)
        for _ in 0..<14 where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(e.exists && e.isHittable, "\(what) can't be reached"); return e
    }
    /// Three picks used: Surprise is the plan page.
    private func plans(_ more: String...) {
        open(["-picks", "3"] + more)
        XCTAssertTrue(app.buttons["Surprise"].waitForExistence(timeout: 25)); app.buttons["Surprise"].tap()
        XCTAssertTrue(restore.waitForExistence(timeout: 15), "The plans never came"); XCTAssertTrue(buy.waitForExistence(timeout: 15), "No button"); sleep(1)
    }
    private func pro(_ why: String) {
        XCTAssertTrue(on.waitForExistence(timeout: 40), why); sleep(1); on.tap()
        XCTAssertTrue(app.buttons["Another"].waitForExistence(timeout: 25), why)
    }

    // MARK: When it doesn't go through

    /// Apple's sheet closed: nothing is said, the plans stay, and the next try works.
    @MainActor func testBackingOutThenBuying() async throws {
        plans()
        try await store.setSimulatedError(.generic(.userCancelled), forAPI: .purchase)
        buy.tap(); sleep(4); look("backed out")
        XCTAssertEqual(app.alerts.count, 0, "Told off for backing out"); XCTAssertTrue(buy.isEnabled && buy.isHittable, "Stuck after backing out"); XCTAssertFalse(on.exists)
        try await store.setSimulatedError(nil, forAPI: .purchase)
        buy.tap(); pro("The second try didn't turn Pro on")
    }
    /// No signal while buying, and the App Store refusing: said plainly, still not Pro, and the next try works.
    @MainActor func testAFailedPayment() async throws {
        plans()
        for (n, e) in [("no signal", SKTestFailures.Purchase.generic(.networkError(URLError(.notConnectedToInternet)))), ("refused", .purchase(.purchaseNotAllowed))] {
            try await store.setSimulatedError(e, forAPI: .purchase)
            buy.tap()
            let said = app.alerts["Chili Pro"]
            XCTAssertTrue(said.waitForExistence(timeout: 20), "\(n): nothing was said"); look(n)
            XCTAssertTrue(said.staticTexts["That didn't go through, and you haven't been charged. Try again in a moment."].exists, said.debugDescription)
            said.buttons.firstMatch.tap(); XCTAssertTrue(said.waitForNonExistence(timeout: 5))
            XCTAssertFalse(on.exists, "\(n): Pro without paying"); XCTAssertTrue(buy.isEnabled && buy.isHittable, "\(n): no second try")
        }
        try await store.setSimulatedError(nil, forAPI: .purchase)
        buy.tap(); pro("The second try didn't turn Pro on")
    }
    /// A child asks; the yes comes later, with Chili closed: Pro is there at the next opening, and says so.
    @MainActor func testAParentSaysYes() async throws {
        store.askToBuyEnabled = true
        plans(); buy.tap()
        XCTAssertTrue(says("Asked. Pro turns on by itself once they say yes.").waitForExistence(timeout: 20), "Asking said nothing"); look("asked")
        XCTAssertFalse(on.exists, "Pro before the yes")
        close(); XCTAssertTrue(app.buttons["Surprise"].waitForExistence(timeout: 8)); app.terminate()
        let waiting = try XCTUnwrap(store.allTransactions().first { $0.pendingAskToBuyConfirmation })
        try store.approveAskToBuyTransaction(identifier: waiting.identifier)
        open(["-picks", "3"]); XCTAssertTrue(app.buttons["Surprise"].waitForExistence(timeout: 25))
        if on.waitForExistence(timeout: 15) { look("the yes came"); on.tap(); sleep(2) }
        if app.buttons["Close"].firstMatch.exists { close(); sleep(1) }
        app.buttons["Surprise"].tap(); XCTAssertTrue(app.buttons["Another"].waitForExistence(timeout: 25), "The yes didn't turn Pro on")
    }
    /// A no: not Pro, and it can be asked again.
    @MainActor func testAParentSaysNo() async throws {
        store.askToBuyEnabled = true
        plans(); buy.tap()
        XCTAssertTrue(says("Asked. Pro turns on by itself").waitForExistence(timeout: 20))
        let waiting = try XCTUnwrap(store.allTransactions().first { $0.pendingAskToBuyConfirmation })
        try store.declineAskToBuyTransaction(identifier: waiting.identifier); sleep(4)
        XCTAssertFalse(on.exists, "Pro after a no")
        plans(); XCTAssertTrue(buy.isEnabled && buy.isHittable, "No way to ask again")
    }

    // MARK: Still Pro, and then not

    /// Yearly and monthly: closed and opened again, it's still Pro and nothing sells it.
    func testStillProAfterClosing() {
        for plan in ["Yearly", "Monthly"] {
            store.resetToDefaultState(); store.clearTransactions(); store.disableDialogs = true
            plans(); app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", plan)).firstMatch.tap(); buy.tap(); pro("\(plan) didn't turn Pro on")
            open(["-picks", "3", "-proBanner", "1"]); XCTAssertTrue(app.buttons["Surprise"].waitForExistence(timeout: 25))
            XCTAssertFalse(sold.exists, "\(plan): paid, and still sold Pro"); app.buttons["Surprise"].tap()
            XCTAssertTrue(app.buttons["Another"].waitForExistence(timeout: 25), "\(plan) was forgotten")
        }
    }
    /// Over: the limit is back, the visits are all there, and coming back costs money from the first day, said before paying.
    @MainActor func testOverAndBackAgain() async throws {
        let visits = says(" visits")
        open(["-picks", "3"]); XCTAssertTrue(app.buttons["Surprise"].waitForExistence(timeout: 25)); XCTAssertTrue(visits.waitForExistence(timeout: 10)); let before = visits.label
        try await store.buyProduct(identifier: monthly); sleep(3)
        try store.expireSubscription(productIdentifier: monthly)
        plans(); look("over, the plans again")
        XCTAssertFalse(buy.label.contains("free"), "A second free month: \(buy.label)"); XCTAssertFalse(says("First month free").exists, "A second free month on the page")
        buy.tap(); pro("Coming back didn't turn Pro on")
        open(["-picks", "3"]); XCTAssertTrue(visits.waitForExistence(timeout: 25)); XCTAssertEqual(visits.label, before, "Visits changed")
    }

    // MARK: From each limit to what's behind it

    private var ask: XCUIElement { app.buttons["pro.ask.go"] }
    /// Pro's page over the limit, the plans, bought, and on.
    private func pay(_ what: String, asks: Bool = true) {
        if asks { XCTAssertTrue(ask.waitForExistence(timeout: 10), "\(what): Pro never came up"); sleep(1); ask.tap() }
        XCTAssertTrue(restore.waitForExistence(timeout: 12), "\(what): no plans"); XCTAssertTrue(buy.waitForExistence(timeout: 12)); sleep(1); look("\(what), the plans"); buy.tap()
        XCTAssertTrue(on.waitForExistence(timeout: 40), "\(what): bought, and nothing happened"); sleep(1); look("\(what), bought"); on.tap(); sleep(3); look("\(what), after")
        XCTAssertFalse(restore.exists, "\(what): the plans stayed"); XCTAssertFalse(ask.exists, "\(what): still asked")
    }
    private let new = ["-freeRules", "new", "-calendar-months-back", "12"]

    func testReceiptThenPro() {
        open(["-place", "cicheti", "-log", "-scans", "5"] + new)
        reach(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Snap the receipt'")).firstMatch, "Snap the receipt").tap()
        pay("receipt"); XCTAssertTrue(says("Crab spaghettini").waitForExistence(timeout: 10), "The receipt wasn't read after paying")
    }
    func testSecondTabThenPro() {
        open(["-tab", "friends"] + new); reach(app.buttons["tab.row"], "The tab").tap()
        func row(_ n: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label CONTAINS %@", n)).firstMatch }
        reach(row("Priya"), "Priya").tap(); reach(app.buttons["tab.settle"], "Settle").tap(); sleep(1); app.navigationBars.buttons.firstMatch.tap(); sleep(1)
        reach(row("Arjun"), "Arjun").tap(); pay("tab")
        XCTAssertTrue(app.descendants(matching: .any)["tab.person"].waitForExistence(timeout: 10), "Arjun's tab didn't open after paying")
    }
    func testTripTabThenPro() {
        open(["-tab", "trips", "-tripsMade", "one", "-tripTab"] + new); reach(app.descendants(matching: .any)["trips.next"], "The trip").tap()
        reach(app.buttons["trip.settle"], "Settle the trip").tap(); pay("trip tab")
        XCTAssertTrue(app.staticTexts["trip.payments"].waitForExistence(timeout: 10), "The trip didn't settle after paying")
    }
    func testHotTakesThenPro() {
        open(["-tab", "passport", "-hotTakesShelf"] + new)
        reach(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Pro'")).firstMatch, "Another year").tap(); pay("hot takes")
        XCTAssertFalse(app.navigationBars["Hot Takes"].buttons.firstMatch.isHittable, "Hot Takes didn't open after paying")
    }
    func testFurtherBackThenPro() {
        open(["-tab", "passport", "-yourPast", "-pastOn"] + new); reach(app.buttons["past.further"], "Further back").tap(); pay("past")
        if app.buttons["past.further"].exists { reach(app.buttons["past.further"], "Further back").tap(); sleep(2); XCTAssertFalse(ask.exists, "Asked again after paying") }
    }
    func testFourthListThenPro() {
        open(["-place", "cicheti", "-lists"] + new)
        let add = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'New list'")).firstMatch, field = app.textFields.firstMatch
        for i in 1...4 {
            reach(add, "New list").tap(); if ask.waitForExistence(timeout: 3) { break }
            XCTAssertLessThan(i, 4, "A fourth list was free")
            XCTAssertTrue(field.waitForExistence(timeout: 6)); field.tap(); field.typeText("List \(i)\n"); sleep(2)
        }
        pay("list"); XCTAssertTrue(field.waitForExistence(timeout: 10), "The list can't be named after paying")
        field.tap(); field.typeText("Paid for\n"); XCTAssertTrue(says("Paid for").waitForExistence(timeout: 8), "The list wasn't made")
    }
}
