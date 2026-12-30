import XCTest

/// The Live Activity for a place you're at (Shared/OutNow.swift), read off the phone's own Lock Screen. `-outNow` stands
/// in for being there; nothing reaches the server.
final class OutNowUITests: XCTestCase {
    private var app: XCUIApplication!
    private let ios = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    override func setUp() { continueAfterFailure = false; app = XCUIApplication() }
    override func tearDown() { XCUIDevice.shared.press(.home) }

    /// It's there while you're out, and gone the moment you log the place in Chili: it never asks what you've answered.
    func testLoggingInChiliTakesItDown() {
        open()
        lockScreen(); XCTAssertTrue(asks.waitForExistence(timeout: 15), "It never started"); shot("out-lock")
        XCUIDevice.shared.press(.home); sleep(2); shot("out-island")
        app.activate()
        log("Would go back")
        // Straight out of the app from the finished card, as someone does at the table.
        lockScreen(); XCTAssertFalse(asks.waitForExistence(timeout: 6), "Still asking about a place that's logged"); shot("out-gone")
    }

    /// A verdict on the Lock Screen is saved, once, and says so before it goes.
    func testAVerdictOnTheLockScreen() {
        open()
        lockScreen(); XCTAssertTrue(asks.waitForExistence(timeout: 15), "It never started")
        let solid = ios.buttons.matching(NSPredicate(format: "label CONTAINS 'Solid'")).firstMatch
        XCTAssertTrue(solid.waitForExistence(timeout: 5)); solid.tap()
        XCTAssertTrue(ios.staticTexts["Logged"].firstMatch.waitForExistence(timeout: 6), "It left without the word"); shot("out-logged")
        XCUIDevice.shared.press(.home); app.activate()
        XCTAssertTrue(app.buttons["Log round 2"].firstMatch.waitForExistence(timeout: 10), "Not saved, or saved twice")
    }

    // MARK: Steps

    private var asks: XCUIElement { ios.staticTexts["How is it?"].firstMatch }

    private func open() {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-place", "level33", "-outNow"]
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
        XCTAssertTrue(app.buttons["I've been! Log it"].firstMatch.waitForExistence(timeout: 20), "No place page"); sleep(2)
    }

    private func log(_ verdict: String) {
        let b = app.buttons["I've been! Log it"].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 10)); b.tap()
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
