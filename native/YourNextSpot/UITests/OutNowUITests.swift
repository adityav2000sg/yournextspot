import XCTest

/// The Live Activity for a booked table (Shared/OutNow.swift), read off the phone's own Lock Screen. `-outTable 90` is a
/// table that many seconds from launch; nothing reaches the server.
final class OutNowUITests: XCTestCase {
    private var app: XCUIApplication!
    private let ios = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    override func setUp() { continueAfterFailure = false; app = XCUIApplication() }
    override func tearDown() { XCUIDevice.shared.press(.home) }

    /// It counts down to the table, then asks at the time of it with Chili closed away, and a verdict there is saved once.
    func testCountsDownThenAsks() {
        open(table: 150)
        lockScreen(); XCTAssertTrue(waiting.waitForExistence(timeout: 60), "It never started. \(told)"); shot("table-lock")
        XCTAssertFalse(asks.exists, "Asking before the table")
        XCUIDevice.shared.press(.home); sleep(2); shot("table-island")
        lockScreen(); XCTAssertTrue(asks.waitForExistence(timeout: 300), "The time came and it didn't ask. \(told)"); shot("table-asks")
        let solid = ios.buttons.matching(NSPredicate(format: "label CONTAINS 'Solid'")).firstMatch
        XCTAssertTrue(solid.waitForExistence(timeout: 5)); let tapped = Date.now; solid.tap()
        let word = ios.staticTexts["Logged"].firstMatch.waitForExistence(timeout: 60), still = asks.exists
        // Read before Chili is opened again: opening it would let a verdict that was held up through.
        let told = "Tapped \(tapped). " + self.told
        shot("table-logged")
        XCUIDevice.shared.press(.home); app.activate()
        XCTAssertTrue(app.buttons["Log round 2"].firstMatch.waitForExistence(timeout: 10), "Not saved, or saved twice. Said Logged: \(word), still asking: \(still). \(told)")
        XCTAssertTrue(word, "Saved, but it never said Logged. Still asking: \(still). \(told)")
    }

    /// Logged in Chili: gone straight away, so it never asks what's been answered.
    func testLoggingInChiliTakesItDown() {
        open(table: 900)
        lockScreen(); XCTAssertTrue(waiting.waitForExistence(timeout: 60), "It never started. \(told)")
        XCUIDevice.shared.press(.home); app.activate()
        log("Would go back")
        lockScreen(); sleep(4)
        XCTAssertFalse(waiting.exists || asks.exists, "Still up for a place that's logged"); shot("table-gone")
        // Nor does opening Chili again bring it back.
        XCUIDevice.shared.press(.home); app.activate(); sleep(4); lockScreen(); sleep(3)
        XCTAssertFalse(waiting.exists || asks.exists, "It came back for a place that's logged. \(told)")
    }

    /// Logged before its hour: it never comes up.
    func testLoggedBeforeItsHourItNeverComes() {
        open(table: 3780)
        log("Solid")
        lockScreen(); XCTAssertFalse(waiting.waitForExistence(timeout: 200), "It came up for a place that's logged. \(told)")
        XCTAssertFalse(asks.exists)
    }

    /// Booked in Chili, with a long name: all of it is on the card. Cancelled there: gone.
    func testCancelledItGoes() {
        open(table: 2400, ["-outBooked", "-outLong", "-bookLink", "https://example.com/book"])
        lockScreen(); XCTAssertTrue(waiting.waitForExistence(timeout: 60), "It never started. \(told)"); sleep(1); shot("table-long-name")
        let name = ios.staticTexts["The Kitchen at Marina Bay Financial Centre Brewery & Bar"].firstMatch
        XCTAssertTrue(name.exists, "Not the name. \(told)")
        XCTAssertGreaterThan(name.frame.height, 30, "The name is on one line, so it's cut: \(name.frame)")
        XCTAssertLessThan(name.frame.maxX, ios.frame.maxX - 16)
        XCUIDevice.shared.press(.home); sleep(2); shot("table-island-long"); app.activate()
        tap("place.table"); tap("table.change"); tap("table.cancel")
        tap(app.descendants(matching: .any)["table.go"].firstMatch.waitForExistence(timeout: 8) ? "table.go" : "table.other")
        let done = app.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 15) { done.tap() }
        tap("table.yes"); sleep(2)
        lockScreen(); sleep(4)
        XCTAssertFalse(waiting.exists || asks.exists, "Still up for a cancelled table. \(told)")
    }

    /// Never answered: it asks, and goes by itself when Chili next runs after the evening (here twenty seconds).
    func testLeftAloneItGoesAfterTheMeal() {
        open(table: 60, ["-outLasts", "20"])
        lockScreen(); XCTAssertTrue(asks.waitForExistence(timeout: 200), "It never asked. \(told)")
        sleep(25); XCTAssertTrue(asks.exists, "Gone before Chili ran")
        XCUIDevice.shared.press(.home); app.activate(); sleep(3); lockScreen(); sleep(4)
        XCTAssertFalse(waiting.exists || asks.exists, "Still asking after the evening. \(told)")
    }

    /// Set for later: not there yet, then up by itself an hour before the table without Chili being opened.
    func testItComesUpByItself() {
        open(table: 3660)
        lockScreen(); XCTAssertFalse(waiting.exists, "Up too early")
        XCTAssertTrue(waiting.waitForExistence(timeout: 150), "It never came up by itself. \(told)"); shot("table-by-itself")
    }

    // MARK: Steps

    /// For a failure: what iOS answered Chili, and what the phone shows.
    private var told: String {
        "Now \(Date.now). Chili: \((try? String(contentsOfFile: "/tmp/chili-table.txt", encoding: .utf8)) ?? "never asked"). On screen: \(labels(try? ios.snapshot()).prefix(40).joined(separator: " | "))"
    }
    /// One look at the whole screen: asked for one by one, a label can leave before it's read.
    private func labels(_ e: XCUIElementSnapshot?) -> [String] { e.map { ($0.label.isEmpty ? [] : [$0.label]) + $0.children.flatMap { labels($0) } } ?? [] }
    private var asks: XCUIElement { ios.staticTexts["How is it?"].firstMatch }
    private var waiting: XCUIElement { ios.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Your table at'")).firstMatch }

    private func open(table seconds: Int, _ more: [String] = []) {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-place", "level33", "-outTable", "\(seconds)"] + more
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        try? FileManager.default.removeItem(atPath: "/tmp/chili-table.txt")
        app.launch()
        XCTAssertTrue(app.buttons["I've been! Log it"].firstMatch.waitForExistence(timeout: 40), "No place page. App: \(labels(try? app.snapshot()).prefix(30).joined(separator: " | "))"); sleep(2)
    }

    private func tap(_ id: String, line: UInt = #line) {
        let e = app.descendants(matching: .any)[id].firstMatch
        XCTAssertTrue(e.waitForExistence(timeout: 12), "No \(id). App: \(labels(try? app.snapshot()).prefix(40).joined(separator: " | "))", line: line)
        for _ in 0..<5 where !e.isHittable { app.swipeUp(velocity: .slow) }
        sleep(1); e.tap()
    }

    private func log(_ verdict: String) {
        let b = app.buttons["I've been! Log it"].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 40), "The place page didn't come back. App: \(labels(try? app.snapshot()).prefix(30).joined(separator: " | "))"); b.tap()
        XCTAssertTrue(app.asksHowItWas(), "Log it never asked"); sleep(1)
        app.say(verdict)
        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 20), "Not saved")
    }

    /// Home, then the Lock Screen pulled down over it.
    private func lockScreen() {
        XCUIDevice.shared.press(.home); sleep(1)
        ios.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.002))
            .press(forDuration: 0.1, thenDragTo: ios.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.9)))
        sleep(1)
        // The first time, iOS asks whether Chili may keep doing this.
        let allow = ios.buttons["Allow"].firstMatch
        if allow.exists { allow.tap() }
    }

    private func shot(_ name: String) {
        guard let out = ProcessInfo.processInfo.environment["LOG_OUT"] else { return }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }
}
