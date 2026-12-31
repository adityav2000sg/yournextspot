import XCTest

/// What friends do because of you: the ask for alerts after a log, the row in Activity, the line on Passport, and the
/// rules in Facts.swift (Monday's pick among them). Runs on the demo; nothing reaches the server.
final class BecauseUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    /// TEST_RUNNER_CHILI_ARGS="-appearance 1" runs the same thing in light mode.
    private func launch(_ args: [String]) {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES"] + args
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
    }

    /// TEST_RUNNER_LOG_OUT=/some/folder keeps a picture of every step.
    private func shot(_ name: String) {
        guard let out = ProcessInfo.processInfo.environment["LOG_OUT"] else { return }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }

    private func element(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func log() {
        launch(["-place", "cicheti", "-log", "-nudgeAsk"])
        let save = app.buttons["Log it"], verdict = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Verdict'")).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 15))
        XCTAssertTrue(verdict.waitForExistence(timeout: 5))
        verdict.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.76)).tap()
        save.tap()
        // Only while nothing is saved: the form stays underneath the finished card, and a tap meant for it lands on the card.
        let done = app.buttons["Done"]
        for _ in 0..<4 where !done.waitForExistence(timeout: 3) && app.staticTexts["Which one wins?"].exists { app.buttons["Too close to call"].tap(); sleep(1) }
        if !done.exists && save.exists && save.isHittable { save.tap() }
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 12), "No finished card")
        sleep(3)
    }

    /// The cross puts it away, and the card's own buttons still answer.
    func testAlertsAskCanWait() {
        log()
        let ask = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Hear what friends think'")).firstMatch, no = app.buttons["No thanks"]
        XCTAssertTrue(ask.waitForExistence(timeout: 15), "No ask for alerts")
        // Each on its own, and with time: a slow Mac answers "can it be tapped?" late.
        for (name, b) in [("The row", ask), ("The cross", no), ("Done", app.buttons["Done"])] {
            XCTAssertTrue(b.wait(for: \.isHittable, toEqual: true, timeout: 20), name + " can't be tapped")
        }
        shot("ask")
        no.tap()
        XCTAssertTrue(ask.waitForNonExistence(timeout: 5), "The cross didn't put it away")
        shot("ask-gone")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Directions"].waitForExistence(timeout: 10), "Not back on the spot's page")
    }

    /// Turning it on brings iOS's own question, and the row goes once that's answered.
    func testAlertsAskTurnsOn() {
        log()
        let ask = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Hear what friends think'")).firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 15), "No ask for alerts")
        ask.tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        // Answered on an earlier run: iOS doesn't ask twice.
        if allow.waitForExistence(timeout: 6) { allow.tap() }
        XCTAssertTrue(ask.waitForNonExistence(timeout: 8), "Still asking after a yes")
    }

    func testActivitySaysIt() {
        launch(["-tab", "friends"])
        let heart = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Activity'")).firstMatch
        XCTAssertTrue(heart.waitForExistence(timeout: 15))
        heart.tap()
        XCTAssertTrue(element("Arjun loved Cicheti, thanks to you").waitForExistence(timeout: 8))
        sleep(1); shot("activity")
    }

    private func passport(_ times: String) -> XCUIElement {
        launch(["-tab", "passport", "-led", times])
        XCTAssertTrue(app.tabBars.buttons["Passport"].waitForExistence(timeout: 15))
        let line = element("Good taste travels")
        for _ in 0..<14 where !(line.exists && line.isHittable) { app.swipeUp() }
        return line
    }

    func testPassportCountsThem() {
        let line = passport("3")
        XCTAssertTrue(line.exists, "No line on Passport")
        XCTAssertTrue(element("Friends have loved spots they first saw on yours 3 times.").exists)
        sleep(1); shot("passport")
    }

    func testOnceReadsRight() {
        XCTAssertTrue(passport("1").exists, "No line on Passport")
        XCTAssertTrue(element("A friend has loved a spot they first saw on yours.").exists)
    }

    /// Nothing yet: nothing said about it.
    func testPassportStaysQuietAtNone() {
        XCTAssertFalse(passport("0").exists)
    }

    /// The day Passport names is the one with the biggest circle, and the number under it is that day's visits.
    func testTheBusiestDayIsTheBiggest() {
        launch(["-tab", "passport"])
        XCTAssertTrue(app.tabBars.buttons["Passport"].waitForExistence(timeout: 15))
        let chart = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Visits by day'")).firstMatch
        for _ in 0..<14 where !(chart.exists && chart.isHittable) { app.swipeUp() }
        XCTAssertTrue(chart.exists, "No circles on Passport")
        // "Sunday, 7; Monday, 5; …"
        let days = (chart.value as? String ?? "").components(separatedBy: "; ").compactMap { d -> (String, Int)? in
            let p = d.components(separatedBy: ", ")
            return p.count == 2 ? Int(p[1]).map { (p[0], $0) } : nil
        }
        XCTAssertEqual(days.count, 7, "The circles say \(chart.value ?? "nothing")")
        let top = days.map(\.1).max() ?? 0, on = days.filter { $0.1 == top }.map(\.0), all = days.map(\.1).reduce(0, +)
        let line = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Your busiest day'")).firstMatch
        if on.count > 2 {
            XCTAssertFalse(line.exists, "\(on.count) level days, and one is named")
        } else {
            XCTAssertTrue(line.exists, "No line under the circles")
            XCTAssertTrue(line.label.hasSuffix("with \(top * on.count) of your \(all) visits."), "\(line.label) for \(days)")
            for d in on { XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label ENDSWITH '.'", d)).firstMatch.exists, "\(d) isn't named") }
        }
        sleep(1); shot("busiest-day")
    }

    /// The card that asks to ask. What it switches on needs a real walk to a real restaurant, so that part isn't tested here.
    func testHomeOffersToAsk() {
        launch(["-nextUp", "howWasIt"])
        let card = element("Let Chili ask how it was")
        XCTAssertTrue(app.tabBars.buttons["Passport"].waitForExistence(timeout: 15))
        for _ in 0..<6 where !(card.exists && card.isHittable) { app.swipeUp() }
        XCTAssertTrue(card.exists && card.isHittable, "Home doesn't offer it")
        sleep(1); shot("ask-how")
    }

    func testProfileHasRateChili() {
        launch(["-profile"])
        let row = element("Rate Chili")
        XCTAssertTrue(app.navigationBars["You"].waitForExistence(timeout: 15))
        for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp() }
        XCTAssertTrue(row.exists && row.isHittable)
        shot("rate")
    }

    /// Every rule about you, on made-up visits. A wrong one stops the app and names itself in the log.
    func testTheRulesHold() {
        launch(["-factsCheck", "-strict"])
        XCTAssertTrue(app.tabBars.buttons["Passport"].waitForExistence(timeout: 15))
        sleep(5)
        XCTAssertEqual(app.state, .runningForeground, "A rule in Facts.swift is wrong")
    }
}
