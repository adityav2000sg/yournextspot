import XCTest

/// Chili's own notifications (Say.swift, Nudges.swift) as they arrive on the phone, on the demo's places. What they say
/// for every mix of facts, and how many may be sent, is in scripts/nudge-test.swift.
final class NudgeUITests: XCTestCase {
    private var app: XCUIApplication!
    private let ios = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    override func setUp() { continueAfterFailure = false; app = XCUIApplication() }

    private func launch(_ args: [String]) {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES"] + args
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
    }
    private func shot(_ name: String) {
        guard let out = ProcessInfo.processInfo.environment["LOG_OUT"] else { return }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }

    /// The banner that says `words`, answering iOS's question first when it comes.
    private func arrives(_ what: String, _ words: [String]) {
        launch(["-nudgeShow", what])
        let allow = ios.buttons["Allow"], end = Date.now + 60
        let banner = ios.descendants(matching: .any).matching(NSCompoundPredicate(andPredicateWithSubpredicates: words.map { NSPredicate(format: "label CONTAINS %@", $0) })).firstMatch
        while Date.now < end, !banner.exists { if allow.exists { allow.tap() }; usleep(300_000) }
        XCTAssertTrue(banner.exists, "\(what) never arrived saying \(words)"); shot("nudge-" + what)
        for old in ["Psst", "still here", "Got a minute", "Anywhere good"] { XCTAssertFalse(banner.label.contains(old), "An old line: \(banner.label)") }
        app.terminate()
    }

    func testNearASavedPlace() { arrives("near", ["4 minutes' walk away", "on your hit list"]) }
    func testBeforeATable() { arrives("table", ["tonight at", "You were there in"]) }
    func testBackInACity() { arrives("city", ["Back in", "where you loved"]) }
    func testAskedAfter() { arrives("asked", ["How was", "Hold this"]) }

    /// The page has a switch for each kind that's left, and none for the ones that went.
    func testTheSwitches() {
        launch(["-profile"])
        let page = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Notifications'")).firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 20))
        for _ in 0..<10 where !(page.isHittable && page.frame.maxY < app.frame.height - 100) { app.swipeUp(velocity: .slow) }
        page.tap()
        func text(_ t: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", t)).firstMatch }
        for t in ["Before a table", "How was it?", "Your best of the month"] {
            for _ in 0..<8 where !text(t).exists { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(text(t).exists, "No switch: \(t)")
        }
        shot("nudge-switches")
        for t in ["Evening check-in", "Friday plan", "Gone-quiet"] { XCTAssertFalse(text(t).exists, "Still there: \(t)") }
    }
}
