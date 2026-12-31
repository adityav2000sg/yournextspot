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

    private func open(table seconds: Int) {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-place", "level33", "-outTable", "\(seconds)"]
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        try? FileManager.default.removeItem(atPath: "/tmp/chili-table.txt")
        app.launch()
        XCTAssertTrue(app.buttons["I've been! Log it"].firstMatch.waitForExistence(timeout: 40), "No place page. App: \(labels(try? app.snapshot()).prefix(30).joined(separator: " | "))"); sleep(2)
    }

    private func log(_ verdict: String) {
        let b = app.buttons["I've been! Log it"].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 40), "The place page didn't come back. App: \(labels(try? app.snapshot()).prefix(30).joined(separator: " | "))"); b.tap()
        let v = app.buttons[verdict].firstMatch
        XCTAssertTrue(v.waitForExistence(timeout: 10)); sleep(1); v.tap()
        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 10), "Not saved")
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
