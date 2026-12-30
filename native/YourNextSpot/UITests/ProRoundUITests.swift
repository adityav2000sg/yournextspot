import XCTest
import StoreKitTest

/// Around buying Pro: the free week's alerts, the plan screen's links and Restore, and no plans from the App Store.
/// Test purchases: nothing is charged.
final class ProRoundUITests: XCTestCase {
    private var app: XCUIApplication!
    private var store: SKTestSession!
    private let yearly = "com.adityavaidya.chili.pro.yearly"

    override func setUpWithError() throws {
        continueAfterFailure = false
        store = try SKTestSession(configurationFileNamed: "ChiliPro")
        store.resetToDefaultState(); store.clearTransactions(); store.disableDialogs = true
        app = XCUIApplication()
    }
    override func tearDown() { store?.clearTransactions() }

    private func open(_ args: [String]) {
        app.terminate()
        app.launchArguments = ["-demo", "-onboarded", "YES", "-whatsnew.seen", "1.3.6", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + args
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
    }
    private func home(_ args: String...) {
        open(args)
        XCTAssertTrue(app.buttons["Surprise"].waitForExistence(timeout: 25)); sleep(2)
    }
    private func look(_ n: String) { let a = XCTAttachment(screenshot: app.screenshot()); a.name = n; a.lifetime = .keepAlways; add(a) }
    /// The X you can see: the page underneath has one too, and XCTest finds that first.
    private func close() {
        let all = app.buttons.matching(NSPredicate(format: "label == 'Close'")).allElementsBoundByIndex
        guard let x = all.first(where: { $0.frame.width < 60 && $0.frame.minY >= 0 }) ?? all.first else { return XCTFail("No way out") }
        x.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    // MARK: The free week's alerts

    private struct Alert { let at: Date, title: String, body: String }
    private var line: XCUIElement { app.staticTexts["pro.alerts"] }
    /// What iOS is holding, once the app's line says what `ready` is after.
    private func alerts(_ why: String, _ ready: @escaping (String) -> Bool) -> [Alert] {
        let there = XCTNSPredicateExpectation(predicate: NSPredicate { [line] _, _ in line.exists && ready(line.label) }, object: nil)
        if XCTWaiter().wait(for: [there], timeout: 40) != .completed { XCTFail("\(why): \(line.exists ? line.label : "no line")") }
        return line.label.split(separator: "\n").compactMap { l in
            let p = l.split(separator: "|", maxSplits: 2).map(String.init)
            return p.count == 3 ? TimeInterval(p[0]).map { Alert(at: Date(timeIntervalSince1970: $0), title: p[1], body: p[2]) } : nil
        }
    }
    /// Two days before the end and one, an hour early, and never at night: ProTiming.alerts, worked out again here.
    private func due(_ ends: Date) -> [Date] {
        let c = Calendar.current
        return [49, 25].map { h in
            let at = ends.addingTimeInterval(TimeInterval(-h * 3600)), hour = c.component(.hour, from: at)
            if (9..<21).contains(hour) { return at }
            let day = hour < 9 ? c.date(byAdding: .day, value: -1, to: at)! : at
            return c.date(bySettingHour: 20, minute: 0, second: 0, of: day)!
        }
    }
    private func check(_ got: [Alert], ends: Date, says: String, never: String) {
        XCTAssertEqual(got.count, 2, "Not two alerts: \(got)")
        for (a, at) in zip(got, due(ends)) { XCTAssertEqual(a.at.timeIntervalSince(at), 0, accuracy: 90, "Wrong time: \(a), due \(at)") }
        for a in got {
            XCTAssertEqual(a.title, "One month of Pro. Imagine a year.")
            XCTAssertTrue(a.body.contains(says), a.body); XCTAssertFalse(a.body.contains(never), a.body)
            // Nothing they've logged ever goes, so nothing may sound like it does.
            for w in ["lose", "losing", "lost", "delete", "erase", "wipe", "gone", "remove", "disappear"] {
                XCTAssertFalse("\(a.title) \(a.body)".localizedCaseInsensitiveContains(w), "Sounds like something is lost: \(a.body)")
            }
        }
    }

    /// Started: two alerts, on the right days, saying what's next. Cancelled: the same two, saying when Pro ends. Refunded: none.
    @MainActor func testFreeWeekAlerts() async throws {
        home("-picks", "3", "-proAlerts")
        let ios = XCUIApplication(bundleIdentifier: "com.apple.springboard"), allow = ios.buttons["Allow"]
        // iOS's question can take a while on a slow Mac. Answered on an earlier try, it doesn't come at all.
        let end = Date.now + 90
        while Date.now < end, !line.exists || line.label == "asking" { if allow.exists { allow.tap() }; sleep(1) }
        if line.label == "asking" { return XCTFail("iOS never got its answer. On screen: \(ios.alerts.buttons.allElementsBoundByIndex.map(\.label))") }
        XCTAssertTrue(alerts("Alerts before there's a free week") { $0 == "none" }.isEmpty)

        app.buttons["Surprise"].tap()
        XCTAssertTrue(app.buttons["Try a month free"].waitForExistence(timeout: 15), "The offer never came"); sleep(1)
        app.buttons["Try a month free"].tap()
        let on = app.buttons["goingPro.go"]
        XCTAssertTrue(on.waitForExistence(timeout: 40), "Bought, and nothing happened"); sleep(1); on.tap()
        XCTAssertTrue(app.buttons["Another"].waitForExistence(timeout: 25), "The free week didn't turn Pro on"); close()

        let paid = try XCTUnwrap(store.allTransactions().first { $0.productIdentifier == yearly })
        let ends = try XCTUnwrap(paid.expirationDate)
        check(alerts("Started, and no two alerts") { $0.split(separator: "\n").count == 2 }, ends: ends, says: "Change your mind any time before", never: "Pro ends on")
        look("free week started")

        try store.disableAutoRenewForTransaction(identifier: paid.identifier)
        home("-proAlerts")
        XCTAssertFalse(app.buttons["pro.banner"].exists, "Cancelled, and Pro went before the week was up")
        let stopped = alerts("Cancelled, and the alerts don't say when Pro ends") { $0.components(separatedBy: "Pro ends on").count == 3 }
        check(stopped, ends: ends, says: "Pro ends on", never: "Change your mind")
        for a in stopped { XCTAssertTrue(a.body.contains("Your places, your map and Chili itself stay yours."), a.body) }
        look("free week cancelled")

        try store.refundTransaction(identifier: paid.identifier)
        XCTAssertTrue(alerts("Refunded, and the alerts stayed") { $0 == "none" }.isEmpty)
        home("-proAlerts"); sleep(5)
        XCTAssertTrue(alerts("Refunded, and the alerts came back") { $0 == "none" }.isEmpty)
    }

    // MARK: The plan screen's small print

    /// Terms and Privacy each open in Safari, and Restore with nothing bought says so and leaves the plans up.
    func testLinksAndRestore() {
        open(["-profile", "-paywall"])
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        for n in ["Terms", "Privacy"] {
            safari.terminate()
            let link = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", n)).firstMatch
            XCTAssertTrue(link.waitForExistence(timeout: 20), "No \(n)"); XCTAssertTrue(link.isHittable, "\(n) is out of reach"); link.tap()
            XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 20), "\(n) opened nothing")
            app.activate(); XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10)); sleep(1)
        }
        app.buttons["Restore"].tap()
        let said = app.alerts["Chili Pro"]
        XCTAssertTrue(said.waitForExistence(timeout: 40), "Restore said nothing")
        XCTAssertTrue(said.staticTexts["There's no Chili Pro on this Apple Account."].exists, said.debugDescription); look("nothing to restore")
        said.buttons.firstMatch.tap()
        XCTAssertTrue(said.waitForNonExistence(timeout: 5)); XCTAssertTrue(app.buttons["Restore"].isHittable, "The plans went")
    }

    // MARK: No plans from the App Store

    /// Three picks used and nothing to buy: Home doesn't sell Pro, and the next picks come all the same.
    func testNoPlans() {
        home("-proFail", "-picks", "3")
        XCTAssertFalse(app.buttons["pro.banner"].exists, "Sells Pro with nothing to buy")
        app.buttons["Surprise"].tap()
        let more = app.buttons["Another"]
        for _ in 0..<2 {
            XCTAssertTrue(more.waitForExistence(timeout: 25), "Locked with nothing to buy"); XCTAssertFalse(app.buttons["Restore"].exists, "An offer with nothing in it")
            more.tap(); sleep(6)
        }
        XCTAssertTrue(more.waitForExistence(timeout: 25)); look("no plans, still picking")
    }
}
