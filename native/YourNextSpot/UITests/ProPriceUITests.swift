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
        XCTAssertTrue(tile("Monthly").label.contains("5.99")); XCTAssertTrue(tile("Once, for good").label.contains("149.99"))
        XCTAssertTrue(app.buttons["Try a week free"].isHittable)
        tile("Monthly").tap(); sleep(1); XCTAssertTrue(app.buttons["Get Chili Pro"].isHittable); look("p2 monthly")
        tile("Once, for good").tap(); sleep(1); XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'never renews'")).firstMatch.exists); look("p3 for good")
    }
    func testBuyingYearly() { open(); offer(); app.buttons["Try a week free"].tap(); goingPro(); bought("The yearly plan didn't turn Pro on") }
    func testBuyingMonthly() { open(); offer(); tile("Monthly").tap(); app.buttons["Get Chili Pro"].tap(); goingPro(); bought("The monthly plan didn't turn Pro on") }
    func testBuyingForGoodLastsAndIsRestored() {
        open(); offer(); tile("Once, for good").tap(); app.buttons["Get Chili Pro"].tap(); goingPro(); bought("Lifetime didn't turn Pro on")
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
    /// Someone on monthly today keeps Pro, and can go to paid once.
    @MainActor func testMonthlyStaysAndCanBecomeForGood() async throws {
        try await store.buyProduct(identifier: monthly)
        open(); app.buttons["Surprise"].tap(); bought("Monthly lost Pro")
    }
}
