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

    private func labels(_ e: XCUIElementSnapshot) -> [String] { (e.label.isEmpty ? [] : [e.label]) + e.children.flatMap(labels) }

    /// Each notification, shown in turn until all four have been seen on the phone. A new simulator can take minutes to
    /// show its first one, so the wait is long; it ends as soon as the last has come.
    func testEachOneArrives() {
        try? FileManager.default.removeItem(atPath: "/tmp/chili-nudges.txt")
        launch(["-nudgeShow", "all"])
        var left = ["near": ["4 minutes' walk away", "on your hit list"], "table": ["tonight at", "You were there in"],
                    "city": ["Back in", "where you loved"], "asked": ["How was", "Hold this"]]
        var seen = Set<String>(), trouble = ""
        let end = Date.now + 600
        while Date.now < end, !left.isEmpty {
            // One look at the whole screen, so a banner can't leave between finding it and reading it.
            do {
                let said = labels(try ios.snapshot())
                if said.contains("Allow"), ios.buttons["Allow"].exists { ios.buttons["Allow"].tap() }
                for t in said { for (k, words) in left where words.allSatisfy(t.contains) { left[k] = nil; shot("nudge-" + k) } }
                for old in ["Psst", "still here", "Got a minute", "Anywhere good"] { XCTAssertFalse(said.contains { $0.contains(old) }, "An old line: \(old)") }
                seen.formUnion(said.filter { $0.count > 25 })
            } catch { trouble = "\(error)" }
            usleep(200_000)
        }
        let steps = (try? String(contentsOfFile: "/tmp/chili-nudges.txt", encoding: .utf8)) ?? "nothing"
        XCTAssertTrue(left.isEmpty, "Never came: \(left.keys.sorted()). App: \(steps.suffix(400)) Trouble: \(trouble.prefix(200)) On screen: \(seen.sorted().joined(separator: " | ").prefix(500))")
    }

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
