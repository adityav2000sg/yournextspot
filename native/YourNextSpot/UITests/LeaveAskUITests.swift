import XCTest

/// "Want Chili to ask how it was after each place?", once after Done on a finished visit's card (LeaveAsk.swift), and the
/// list the alert for a crowded spot opens (Stops.swift). Runs on the demo; nothing reaches the server and iOS is asked for nothing.
final class LeaveAskUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(_ args: [String]) {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES"] + args
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
    }

    private func text(_ start: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    private func row(_ start: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", start)).firstMatch
    }

    /// Logs a place and stops on its finished card. A different place in each test: a second visit the same day is asked about first.
    private func logToCard(_ place: String) {
        launch(["-place", place, "-log", "-leaveAsk"])
        XCTAssertTrue(app.asksHowItWas(25), "The form never came")
        app.say("Would go back")
        app.saveLog()
        ties()
        XCTAssertTrue(app.buttons["Share your card"].firstMatch.waitForExistence(timeout: 20), "No finished card")
        sleep(4)
    }

    private var doneOnCard: XCUIElement? { app.buttons.matching(identifier: "Done").allElementsBoundByIndex.last(where: \.isHittable) }

    /// Ranking it against the others comes before the card, and can come over it.
    private func ties() {
        for _ in 0..<6 {
            sleep(2)
            guard app.staticTexts["Which one wins?"].exists else { return }
            app.buttons["It's a tie"].firstMatch.tap()
        }
    }

    private func tapDone() {
        ties()
        for _ in 0..<12 where doneOnCard == nil { sleep(1) }
        // On the small iPhone the card's Done doesn't report as hittable though a finger gets it (QuickLogUITests taps it the same way).
        guard let done = doneOnCard ?? app.buttons.matching(identifier: "Done").allElementsBoundByIndex.last else { return XCTFail("No Done on the card") }
        done.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    /// The card doesn't ask for alerts as well; Done brings the one screen, everything on it is in reach, and "Not now" goes on
    /// to where Done always went.
    func testDoneAsksOnceAndNotNowGoesOn() {
        logToCard("cicheti")
        XCTAssertFalse(app.staticTexts["Hear what friends think"].exists, "The card asks for alerts too: that's two asks")
        tapDone()
        XCTAssertTrue(text("Want Chili to ask how it was").waitForExistence(timeout: 8), "Done didn't bring the screen")
        sleep(1)
        for part in ["Alerts", "Location, set to Always"] { XCTAssertTrue(text(part).exists, "\(part) isn't explained") }
        XCTAssertTrue(text("iPhone asks you for both next").exists, "It doesn't say where to turn it off")
        let yes = app.buttons["leaveAskYes"], no = app.buttons["leaveAskNo"]
        XCTAssertTrue(yes.isHittable && no.isHittable, "A button is out of reach")
        XCTAssertLessThanOrEqual(no.frame.maxY, app.frame.height, "Not now runs off the screen")
        XCTAssertGreaterThanOrEqual(yes.frame.height, 44); XCTAssertGreaterThanOrEqual(no.frame.height, 44)
        XCTAssertLessThanOrEqual(text("Want Chili to ask how it was").frame.maxX, app.frame.width, "The title runs off the side")
        no.tap()
        XCTAssertTrue(text("Want Chili to ask how it was").waitForNonExistence(timeout: 8), "Not now did nothing")
        XCTAssertTrue(app.buttons["Share your card"].firstMatch.waitForNonExistence(timeout: 8), "The card stayed after Not now")
    }

    /// What sits over the card's Done when it can't be tapped: everything whose frame holds the middle of the button, in the
    /// app and on the iPhone's own layer. Prints, then fails only if the tap does nothing.
    func testWhatCoversDone() {
        logToCard("kiln")
        ties()
        sleep(8)
        let all = app.buttons.matching(identifier: "Done").allElementsBoundByIndex
        print("DONE-BUTTONS " + all.map { "\($0.frame) hittable \($0.isHittable)" }.joined(separator: "; ") + " screen \(app.frame)")
        guard let done = all.last else { return XCTFail("No Done at all") }
        let mid = CGPoint(x: done.frame.midX, y: done.frame.midY)
        for (name, root) in [("app", app!), ("springboard", XCUIApplication(bundleIdentifier: "com.apple.springboard"))] {
            for e in root.descendants(matching: .any).allElementsBoundByIndex where e.frame.contains(mid) && e.frame.height < 400 {
                print("OVER-DONE \(name) type \(e.elementType.rawValue) id '\(e.identifier)' label '\(e.label.prefix(60))' frame \(e.frame) hittable \(e.isHittable)")
            }
        }
        print("WINDOWS " + app.windows.allElementsBoundByIndex.map { "\($0.frame)" }.joined(separator: "; "))
        done.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(text("Want Chili to ask how it was").waitForExistence(timeout: 8), "A tap on the middle of Done did nothing")
    }

    /// Yes closes it and goes on the same way. (In the demo iOS is asked for nothing.)
    func testYesGoesOn() {
        logToCard("odette")
        tapDone()
        let yes = app.buttons["leaveAskYes"]
        XCTAssertTrue(yes.waitForExistence(timeout: 8), "Done didn't bring the screen"); sleep(1)
        yes.tap()
        XCTAssertTrue(yes.waitForNonExistence(timeout: 8), "Yes did nothing")
        XCTAssertTrue(app.buttons["Share your card"].firstMatch.waitForNonExistence(timeout: 8), "The card stayed after Yes")
    }

    /// The alert for a crowded spot was tapped: no place is picked for you, both are offered, and picking one opens its form.
    func testTheStopListAsksWhichOne() {
        launch(["-stop", "cicheti,odette"])
        XCTAssertTrue(app.staticTexts["Which one was it?"].waitForExistence(timeout: 25), "It didn't ask which place"); sleep(1)
        XCTAssertFalse(app.asksHowItWas(1), "It picked a place by itself")
        for name in ["Cicheti", "Odette"] { XCTAssertTrue(row(name).exists, "\(name) isn't offered") }
        XCTAssertTrue(app.buttons["notOut"].exists, "No way to say the alert was wrong")
        XCTAssertTrue(app.buttons["notOut"].label.contains("Chili won't ask at this spot again"), "The button doesn't say what it changes")
        XCTAssertGreaterThanOrEqual(app.buttons["notOut"].frame.height, 44)
        XCTAssertTrue(text("Find another place").exists, "No search for a place that isn't listed")
        row("Odette").tap()
        XCTAssertTrue(app.asksHowItWas(8), "Picking a place didn't open its form")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Odette'")).firstMatch.exists, "The form is for another place")
    }

    /// "I wasn't at any of them" closes it and nothing is logged.
    func testNotOutClosesIt() {
        launch(["-stop", "cicheti,odette"])
        let out = app.buttons["notOut"]
        XCTAssertTrue(out.waitForExistence(timeout: 25), "No way to say the alert was wrong"); sleep(1)
        for _ in 0..<4 where !out.isHittable { app.swipeUp(velocity: .slow) }
        out.tap()
        XCTAssertTrue(app.staticTexts["Which one was it?"].waitForNonExistence(timeout: 8), "It stayed open")
        XCTAssertFalse(app.asksHowItWas(1), "A form opened")
    }
}
