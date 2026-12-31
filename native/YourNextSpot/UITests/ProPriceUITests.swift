import XCTest
import StoreKitTest

/// The three ways to pay, with StoreKit test purchases (nothing is charged).
final class ProPriceUITests: XCTestCase {
    private var app: XCUIApplication!
    private var store: SKTestSession!
    private let yearly = "com.adityavaidya.chili.pro.yearly", monthly = "com.adityavaidya.chili.pro.monthly", lifetime = "com.adityavaidya.chili.pro.lifetime"
    private var extra: [String] { (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init) }

    override func setUpWithError() throws {
        continueAfterFailure = false
        store = try SKTestSession(configurationFileNamed: "ChiliPro")
        store.resetToDefaultState(); store.clearTransactions(); store.disableDialogs = true
        app = XCUIApplication()
    }
    override func tearDown() { store.clearTransactions() }

    private func open(_ more: String...) {
        app.terminate()
        app.launchArguments = ["-demo", "-onboarded", "YES", "-whatsnew.seen", "1.3.6", "-picks", "3"] + more + extra
        app.launch()
        XCTAssertTrue(app.buttons["Surprise"].waitForExistence(timeout: 20)); sleep(2)
    }
    private var restore: XCUIElement { app.buttons["Restore"] }
    private func offer() { app.buttons["Surprise"].tap(); XCTAssertTrue(restore.waitForExistence(timeout: 10), "The offer never came"); sleep(1) }
    private func tile(_ s: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", s)).firstMatch }
    /// Straight after buying: the going-Pro moment, then its button.
    private func goingPro() { let on = app.buttons["goingPro.go"]; XCTAssertTrue(on.waitForExistence(timeout: 40), "Bought, and nothing happened"); sleep(1); on.tap() }
    private func bought(_ why: String) { XCTAssertTrue(app.buttons["Another"].waitForExistence(timeout: 25), why); XCTAssertFalse(restore.exists) }
    /// Pro came in by itself (the moment, then its button) or by Restore (straight on): either way the pick they were after comes.
    private func carriedOn(_ why: String) {
        let end = Date.now + 60, on = app.buttons["goingPro.go"], pick = app.buttons["Another"]
        while Date.now < end, !pick.exists { if on.exists, on.isHittable { on.tap() }; usleep(500_000) }
        bought(why)
    }
    private func look(_ n: String) {
        let shot = app.screenshot(), a = XCTAttachment(screenshot: shot); a.name = n; a.lifetime = .keepAlways; add(a)
        if let o = ProcessInfo.processInfo.environment["LOOK_OUT"] { try? shot.pngRepresentation.write(to: URL(fileURLWithPath: "\(o)/\(n.replacingOccurrences(of: " ", with: "-")).png")) }
    }

    func testTheThreePrices() {
        open(); offer(); look("p1 the offer")
        XCTAssertTrue(tile("Yearly").label.contains("49.99"), tile("Yearly").label); XCTAssertTrue(tile("Yearly").label.contains("30"), "No saving: \(tile("Yearly").label)")
        XCTAssertTrue(tile("Yearly").isSelected, "Yearly isn't picked to begin with")
        XCTAssertTrue(tile("Monthly").label.contains("5.99")); XCTAssertTrue(tile("For good").label.contains("149.99"))
        XCTAssertTrue(app.buttons["Try a month free"].isHittable)
        XCTAssertTrue(tile("Yearly").label.contains("First month free"), tile("Yearly").label); XCTAssertTrue(tile("Monthly").label.contains("First month free"), tile("Monthly").label)
        tile("Monthly").tap(); sleep(1); XCTAssertTrue(app.buttons["Try a month free"].isHittable, "No free month on monthly"); look("p2 monthly")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '5.99 a month'")).firstMatch.exists, "Doesn't say what it costs after")
        tile("For good").tap(); sleep(1); XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'never renews'")).firstMatch.exists); look("p3 for good")
    }
    func testBuyingYearly() { open(); offer(); app.buttons["Try a month free"].tap(); goingPro(); bought("The yearly plan didn't turn Pro on") }
    func testBuyingMonthly() { open(); offer(); tile("Monthly").tap(); app.buttons["pro.buy"].tap(); goingPro(); bought("The monthly plan didn't turn Pro on") }
    func testBuyingForGoodLastsAndIsRestored() {
        open(); offer(); tile("For good").tap(); app.buttons["pro.buy"].tap(); goingPro(); bought("Lifetime didn't turn Pro on")
        open(); app.buttons["Surprise"].tap(); bought("Lifetime was forgotten after closing the app")
    }
    @MainActor func testRestoringForGood() async throws {
        open(); offer()
        try await store.buyProduct(identifier: lifetime)
        // Bought elsewhere while the offer is open: it may come in by itself, and then it's a surprise like any other.
        if !app.buttons["goingPro.go"].waitForExistence(timeout: 15), restore.exists { restore.tap() }
        carriedOn("Restore didn't bring lifetime back")
    }
    /// Restore pressed at the very moment the purchase comes in by itself: never "there's no Chili Pro".
    @MainActor func testRestoringWhileItComesIn() async throws {
        open(); offer()
        try await store.buyProduct(identifier: lifetime)
        if restore.exists, restore.isHittable { restore.tap() }
        let none = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'no Chili Pro'")).firstMatch
        XCTAssertFalse(none.waitForExistence(timeout: 6), "Told there's no Pro after paying")
        carriedOn("Restore didn't bring lifetime back")
    }
    /// Lifetime beats a subscription: when that one ends, Pro stays.
    @MainActor func testForGoodOutlastsASubscription() async throws {
        try await store.buyProduct(identifier: monthly)
        try await store.buyProduct(identifier: lifetime)
        open("-profile"); let row = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Your finish, icon and subscription'")).firstMatch
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp() }
        row.tap(); XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Yours for good' OR value CONTAINS 'Yours for good'")).firstMatch.waitForExistence(timeout: 10)); sleep(1); look("p4 still renewing")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'still renews'")).firstMatch.exists, "Doesn't say the subscription goes on")
        try store.expireSubscription(productIdentifier: monthly)
        open(); app.buttons["Surprise"].tap(); bought("Pro ended with the subscription")
    }
    /// Money back from Apple: Pro goes, even while Chili is open, and nothing they logged goes with it.
    @MainActor func testARefundTakesProAndNothingElse() async throws {
        let visits = app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES '.*[0-9]+ visits.*'")).firstMatch, card = app.buttons["pro.banner"]
        open(); XCTAssertTrue(card.waitForExistence(timeout: 15), "No Pro card without Pro"); XCTAssertTrue(visits.exists)
        let before = visits.label
        try await store.buyProduct(identifier: monthly)
        open(); XCTAssertFalse(card.exists, "Paid, and still sold Pro on Home")
        let paid = try XCTUnwrap(store.allTransactions().first { $0.productIdentifier == monthly })
        try store.refundTransaction(identifier: paid.identifier)
        XCTAssertTrue(card.waitForExistence(timeout: 30), "Refunded, and Pro stayed while Chili was open"); look("p5 refunded")
        XCTAssertEqual(visits.label, before)
        open(); XCTAssertEqual(visits.label, before, "Visits went with Pro"); offer(); look("p6 after a refund")
    }
    /// Someone on monthly today keeps Pro, and can go to paid once.
    @MainActor func testMonthlyStaysAndCanBecomeForGood() async throws {
        try await store.buyProduct(identifier: monthly)
        open(); app.buttons["Surprise"].tap(); bought("Monthly lost Pro")
    }
    /// 25% off for three friends: on the way, then theirs. No worked-out price anywhere.
    @MainActor func testTheFriendsDiscount() throws {
        open("-friendsOffer", "2", "-profile", "-paywall")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'One more friend takes 25% off'")).firstMatch.waitForExistence(timeout: 12), "The plan screen doesn't say one more friend"); look("d1 one more friend")
        open("-friendsOffer", "3", "-profile", "-paywall")
        let title = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '25% off is ready'")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 12), "Earned, but not offered"); look("d2 a quarter off")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Apple shows your exact price'")).firstMatch.exists)
        XCTAssertEqual(app.buttons["pro.buy"].label, "Get the yearly plan")
        open("-profile", "-paywall")
        XCTAssertTrue(app.buttons["pro.buy"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '25% off'")).firstMatch.exists, "The discount shows with the server's switch off")
    }
    /// The invite card in Friends: on the way, earned, and nothing at all with the server's switch off.
    @MainActor func testTheFriendsDiscountInFriends() throws {
        let any = app.descendants(matching: .any)
        for (args, id) in [(["-friendsOffer", "2"], "friendsOffer.underway"), (["-friendsOffer", "3"], "friendsOffer.earned"), (["-friendsOffer", "4"], "friendsOffer.coming"), ([], "")] {
            app.terminate()
            app.launchArguments = ["-demo", "-onboarded", "YES", "-whatsnew.seen", "1.3.6", "-tab", "friends"] + args + extra; app.launch()
            let invite = app.staticTexts["Bring friends, get perks"]
            for _ in 0..<14 where !(invite.exists && invite.isHittable) { app.swipeUp() }
            XCTAssertTrue(invite.isHittable, "No invite card"); app.swipeUp(velocity: .slow)
            XCTAssertFalse(any.matching(NSPredicate(format: "label CONTAINS '100' OR label CONTAINS '61'")).firstMatch.exists, "Tells how many places there are")
            if id.isEmpty { XCTAssertEqual(any.matching(NSPredicate(format: "identifier BEGINSWITH 'friendsOffer.'")).count, 0, "The discount shows with the server's switch off") }
            else { XCTAssertTrue(any[id].firstMatch.waitForExistence(timeout: 8), "No row for \(id)"); look("d3 \(id)") }
        }
    }
}
