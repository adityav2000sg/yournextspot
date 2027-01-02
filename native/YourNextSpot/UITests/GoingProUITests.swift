import XCTest
import StoreKitTest

/// The moment someone goes Pro (GoingPro.swift): a gift is held open and ends on what's new, a purchase carries on, and Home answers afterwards.
final class GoingProUITests: XCTestCase {
    private var app: XCUIApplication!
    private var go: XCUIElement { app.buttons["goingPro.go"] }

    override func setUp() { continueAfterFailure = false; app = XCUIApplication() }

    private func launch(_ args: [String]) {
        app.launchArguments = ["-demo", "-onboarded", "YES", "-pro"] + args + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
    }
    private func look(_ n: String) {
        let shot = app.screenshot(), a = XCTAttachment(screenshot: shot); a.name = n; a.lifetime = .keepAlways; add(a)
        if let o = ProcessInfo.processInfo.environment["LOOK_OUT"] { try? shot.pngRepresentation.write(to: URL(fileURLWithPath: "\(o)/\(n.replacingOccurrences(of: " ", with: "-")).png")) }
    }
    private func homeAnswers() {
        let friends = app.tabBars.buttons["Friends"]
        XCTAssertTrue(friends.waitForExistence(timeout: 12), "Home didn't come in")
        friends.tap(); XCTAssertTrue(friends.isSelected)
    }
    private func text(_ s: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", s)).firstMatch }
    /// The words are drawn, not typed: how bright the middle of the screen is says whether something is really there.
    private func light(_ r: CGRect) -> Double {
        guard let img = app.screenshot().image.cgImage else { return 0 }
        let w = CGFloat(img.width), h = CGFloat(img.height)
        guard let c = img.cropping(to: CGRect(x: r.minX * w, y: r.minY * h, width: r.width * w, height: r.height * h)) else { return 0 }
        var px = [UInt8](repeating: 0, count: 4)
        CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
            .draw(c, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (Double(px[0]) + Double(px[1]) + Double(px[2])) / 3
    }
    private let card = CGRect(x: 0.35, y: 0.2, width: 0.3, height: 0.25)

    /// Let go too soon and it stays shut; held, it opens; its button turns it into the list, and a row opens the real thing.
    func testAGiftIsHeldOpen() {
        launch(["-goingPro", "gift", "-firstEdition"])
        XCTAssertTrue(text("have a gift").waitForExistence(timeout: 15), "It never says it's yours")
        look("gift 1 asking")
        XCTAssertLessThan(light(card), 40, "The card should still be dark")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).press(forDuration: 0.3)
        XCTAssertFalse(go.exists, "A tap opened it")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).press(forDuration: 1.8)
        XCTAssertTrue(go.waitForExistence(timeout: 20), "Held, and it never opened")
        sleep(2); look("gift 2 opened")
        XCTAssertTrue(text("You're Pro").exists)
        XCTAssertGreaterThan(light(card), 90, "First Edition isn't on screen")
        XCTAssertTrue(go.isHittable); go.tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Ask Chili'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "No list after it"); sleep(2); look("gift 3 list")
        row.tap()
        let ask = app.tabBars.buttons["Ask"]
        XCTAssertTrue(ask.waitForExistence(timeout: 12)); sleep(2); XCTAssertTrue(ask.isSelected)
        look("gift 4 ask")
    }
    /// Nobody touches it: it opens by itself.
    func testAGiftOpensByItself() {
        launch(["-goingPro", "gift", "-firstEdition"])
        XCTAssertTrue(go.waitForExistence(timeout: 40), "Left alone, it never opened")
        sleep(1); go.tap()
        XCTAssertTrue(app.buttons["Open Chili"].waitForExistence(timeout: 8)); sleep(1); app.buttons["Open Chili"].tap()
        homeAnswers()
    }
    /// Bought: each part comes and goes, and the card ends up solid.
    func testBoughtPlaysThrough() {
        launch(["-goingPro", "bought"])
        for i in 0..<9 { look("bought film \(i)"); usleep(450_000) }
        XCTAssertTrue(go.waitForExistence(timeout: 20)); sleep(2); look("bought end")
        XCTAssertGreaterThan(light(card), 25, "The solid card isn't on screen")
        go.tap(); homeAnswers()
        app.tabBars.buttons["Passport"].tap(); sleep(2); look("passport with pro")
    }
    /// The offer, bought from Settings with sample prices: the moment, then icons, then finishes.
    func testFromTheOffer() throws {
        // Without this the App Store's own sheet waits for a tap.
        let store = try SKTestSession(configurationFileNamed: "ChiliPro")
        store.resetToDefaultState(); store.clearTransactions(); store.disableDialogs = true
        defer { store.clearTransactions() }
        app.launchArguments = ["-demo", "-onboarded", "YES", "-profile", "-paywall"] + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init); app.launch()
        let buy = app.buttons["Try a month free"]
        XCTAssertTrue(buy.waitForExistence(timeout: 25), "No offer. On screen: \(app.buttons.allElementsBoundByIndex.prefix(25).map(\.label))"); sleep(1); look("offer"); buy.tap()
        XCTAssertTrue(go.waitForExistence(timeout: 40), "Bought, and nothing happened"); sleep(1); go.tap()
        XCTAssertTrue(app.staticTexts["Choose your app icon"].waitForExistence(timeout: 8)); look("welcome")
        app.buttons["Next: your card"].tap()
        XCTAssertTrue(app.staticTexts["Choose how your card looks"].waitForExistence(timeout: 8)); sleep(1); look("finishes")
    }
}
