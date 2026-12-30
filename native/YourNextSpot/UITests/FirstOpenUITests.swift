import XCTest
import StoreKitTest

/// The first open from a new install to tapping round Home: what somebody does in their first minute.
/// Needs the network (places come from Apple Maps) and a simulator on Dubai time or any city with well-known spots.
final class FirstOpenUITests: XCTestCase {
    private var app: XCUIApplication!
    private var store: SKTestSession!

    override func setUpWithError() throws {
        continueAfterFailure = false
        // Test prices, so the offer after setup has something to show.
        store = try SKTestSession(configurationFileNamed: "ChiliPro")
        store.resetToDefaultState()
        store.clearTransactions()
        store.disableDialogs = true
        app = XCUIApplication()
        // TEST_RUNNER_CHILI_ARGS="-appearance 1" runs the same thing in light mode.
        app.launchArguments = ["-freshStart"] + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
    }

    /// What a test buys goes with it, or the next one opens with Pro.
    override func tearDown() { store?.clearTransactions() }

    /// Three places, a verdict each, the card, Later: Home answers the first tap on a pin, a tab and Log it, and no system
    /// question is in the way.
    func testHomeAnswersEveryTapAfterSetup() {
        app.launch()
        finishSetup(["% Arabica", "Arabian Tea House", "Zuma"])
        homeAnswers()
    }

    /// The same, signed in by the last screen. A stand-in account: no real sign-in, nothing reaches the server.
    func testHomeAnswersEveryTapSignedIn() {
        app.launchArguments.append("-standInUser")
        app.launch()
        finishSetup(["% Arabica", "Arabian Tea House", "Zuma"], signedIn: true)
        homeAnswers()
    }

    /// On the full map a tap shows the spot's card. Only a hold asks how it was.
    func testFullMapTapShowsTheSpot() {
        app.launch()
        finishSetup(["% Arabica", "Arabian Tea House", "Zuma"])
        XCTAssertTrue(app.buttons.matching(identifier: "pin").firstMatch.waitForExistence(timeout: 15))
        // Open water, away from the pins and the search bar.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.41)).tap()
        XCTAssertTrue(app.buttons["Find a spot"].waitForExistence(timeout: 20), "The map didn't open")
        sleep(2)
        // Home keeps its own Zuma underneath, so the one that can be tapped. From across the city it can share a numbered
        // pin with its neighbours: a tap on that goes closer.
        func zuma() -> XCUIElement? { app.buttons.matching(NSPredicate(format: "label == 'Zuma'")).allElementsBoundByIndex.first { $0.isHittable } }
        for _ in 0..<4 where zuma() == nil {
            let shared = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'spots here. Zooms in.'")).allElementsBoundByIndex.first { $0.isHittable }
            shared?.tap(); sleep(3)
        }
        guard let pin = zuma() else { return XCTFail("Zuma isn't on the map") }
        pin.tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 8), "No card for the pin")
        XCTAssertFalse(app.staticTexts["How was it?"].exists, "A tap asked for a verdict")
    }

    /// The "…" on a visit card opens its menu.
    func testVisitMenuOpens() {
        app.launchArguments = ["-demo", "-place"]
        app.launch()
        let more = app.buttons["Visit options"].firstMatch
        XCTAssertTrue(app.buttons["Directions"].waitForExistence(timeout: 12))
        for _ in 0..<8 where !(more.exists && more.frame.maxY < app.frame.height - 130) { app.swipeUp(velocity: .slow) }
        sleep(1)
        let shown = app.buttons.count
        more.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(1)
        XCTAssertNotEqual(app.buttons.count, shown, "The menu didn't open: \(more.frame)")
    }

    /// Spots on Home's map: a pin each, and the ones a small map draws as one count because they'd overlap ("2 spots here").
    private func onTheMap() -> Int {
        let crowds = app.buttons.matching(identifier: "crowd").allElementsBoundByIndex
        return app.buttons.matching(identifier: "pin").count + crowds.reduce(0) { $0 + (Int($1.label.prefix { $0.isNumber }) ?? 0) }
    }

    private func homeAnswers() {

        let log = app.buttons["Log it"]
        XCTAssertTrue(log.waitForExistence(timeout: 10), "Home never came")
        noSystemQuestion()
        XCTAssertFalse(app.staticTexts["%"].exists, "A bare % is on Home")

        let pins = app.buttons.matching(identifier: "pin")
        XCTAssertTrue(pins.firstMatch.waitForExistence(timeout: 10), "No pins on Home's map")
        XCTAssertEqual(onTheMap(), 3, "All three spots should be on the map")
        for i in 0..<pins.count { XCTAssertTrue(pins.element(boundBy: i).isHittable, "\(pins.element(boundBy: i).label) can't be tapped") }

        // A pin opens that spot, not a map of the city.
        let name = pins.element(boundBy: 0).label.components(separatedBy: ", ")[0]
        pins.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts[name].firstMatch.waitForExistence(timeout: 8), "The pin didn't open \(name)")
        XCTAssertTrue(gone(log), "The pin didn't open a page")
        goBack()

        XCTAssertTrue(log.waitForExistence(timeout: 8))
        app.tabBars.buttons["Passport"].tap()
        XCTAssertTrue(app.tabBars.buttons["Passport"].isSelected)
        app.tabBars.buttons["Home"].tap()

        XCTAssertTrue(log.waitForExistence(timeout: 8))
        log.tap()
        // The one place that may ask where you are: you've just said you're somewhere. Turned down, it's a search.
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if ask.waitForExistence(timeout: 4) { ask.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Don'")).firstMatch.tap() }
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 10), "Log it didn't open")
    }

    /// Search: a pick empties the field and leaves the keyboard up for the next one.
    func testSearchStaysReadyForTheNextName() {
        app.launch()
        app.buttons["Start my list"].waitThenTap()
        let field = app.textFields["name"]
        field.waitThenTap()
        for (typed, wanted) in [("Zuma", "Zuma"), ("Dishoom Shoreditch", "Dishoom")] {
            field.typeText(typed)
            let hit = app.buttons.matching(identifier: "result").containing(NSPredicate(format: "label CONTAINS[c] %@", wanted)).firstMatch
            let row = hit.exists ? hit : app.buttons.matching(NSPredicate(format: "identifier == 'result' AND label CONTAINS[c] %@", wanted)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15), "\(typed) wasn't found")
            XCTAssertTrue(row.label.contains(","), "A result says where it is: \(row.label)")
            // Seen, not just there: on a small iPhone the results once sat behind the button and the keyboard.
            XCTAssertTrue(row.isHittable, "\(typed)'s result is hidden")
            let look = XCTAttachment(screenshot: app.screenshot()); look.name = "found \(typed)"; look.lifetime = .keepAlways; add(look)
            row.tap()
            XCTAssertTrue(app.keyboards.firstMatch.exists, "The keyboard should stay")
            XCTAssertFalse((field.value as? String ?? "").contains(typed), "The field should empty")
        }
        XCTAssertTrue(app.buttons["rate"].isHittable, "The way on is there with the keyboard up")
    }

    /// Killed on every screen of setup: it comes back to that screen with the places and verdicts kept, and each spot is
    /// logged once.
    func testKilledHalfwayComesBackToTheSameScreen() {
        app.launch()
        app.buttons["Start my list"].waitThenTap()
        XCTAssertTrue(app.staticTexts["One is enough to start."].waitForExistence(timeout: 8))
        for n in ["% Arabica", "Arabian Tea House"] { tapTile(n) }
        look("named two")
        comeBack()
        XCTAssertTrue(app.buttons["rate"].waitForExistence(timeout: 12), "Not back on the places")
        XCTAssertTrue(app.buttons["Rate these 2"].exists, "The two places are gone")
        look("back on the places")
        tapTile("Zuma")
        app.buttons["rate"].waitThenTap()

        XCTAssertTrue(app.staticTexts["1 of 3"].waitForExistence(timeout: 8))
        slide()
        XCTAssertTrue(app.staticTexts["2 of 3"].waitForExistence(timeout: 8))
        comeBack()
        XCTAssertTrue(app.staticTexts["2 of 3"].waitForExistence(timeout: 12), "Not back on the second verdict")
        look("back on the second verdict")
        slide()
        XCTAssertTrue(app.staticTexts["3 of 3"].waitForExistence(timeout: 8))
        slide()

        app.buttons["seeMap"].waitForIt(15)
        comeBack()
        app.buttons["seeMap"].waitThenTap(20)
        app.buttons["later"].waitForIt()
        comeBack()
        XCTAssertTrue(app.staticTexts["Keep your 3 spots."].waitForExistence(timeout: 12), "Not back on the last screen")
        app.buttons["later"].waitThenTap()
        // Killed on the offer itself: setup is done, and it doesn't come back.
        XCTAssertTrue(app.buttons["Restore"].waitForExistence(timeout: 12), "No offer after setup")
        comeBack()
        XCTAssertTrue(app.buttons["Log it"].waitForExistence(timeout: 12), "Home never came")
        XCTAssertFalse(app.buttons["Restore"].waitForExistence(timeout: 4), "The offer came back")
        XCTAssertTrue(app.buttons.matching(identifier: "pin").firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(onTheMap(), 3)
        // Finished: the next open is Home, not setup.
        XCUIDevice.shared.press(.home)
        sleep(2)
        comeBack()
        XCTAssertTrue(app.buttons["Log it"].waitForExistence(timeout: 12), "Setup came back after it was finished")
    }

    // MARK: Steps

    /// Killed, then opened again the ordinary way.
    private func comeBack() {
        sleep(1)
        app.terminate()
        app.launchArguments.removeAll { $0 == "-freshStart" }
        app.launch()
    }

    private func look(_ name: String) {
        if let o = ProcessInfo.processInfo.environment["LOOK_OUT"] { try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(o)/\(name.replacingOccurrences(of: " ", with: "-")).png")) }
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    private func tapTile(_ n: String) {
        let tile = app.buttons.matching(NSPredicate(format: "identifier == 'tile' AND label BEGINSWITH[c] %@", n)).firstMatch
        for i in 0..<8 where !tile.waitForExistence(timeout: i == 0 ? 12 : 2) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(tile.exists, "\(n) isn't among the spots to tap")
        for _ in 0..<5 where !tile.isHittable { app.swipeUp(velocity: .slow) }
        tile.tap()
    }

    private func slide() {
        let y = 0.86
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: y)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: y)))
    }

    private func finishSetup(_ names: [String], signedIn: Bool = false, offered: Bool = true, start: String = "Start my list") {
        app.buttons[start].waitThenTap()
        for n in names {
            let tile = app.buttons.matching(NSPredicate(format: "identifier == 'tile' AND label BEGINSWITH[c] %@", n)).firstMatch
            // On a small phone the later ones aren't there until you scroll.
            for i in 0..<8 where !tile.waitForExistence(timeout: i == 0 ? 12 : 2) { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(tile.exists, "\(n) isn't among the spots to tap")
            for _ in 0..<5 where !tile.isHittable { app.swipeUp(velocity: .slow) }
            tile.tap()
        }
        app.buttons["rate"].waitThenTap()
        for i in 1...names.count {
            // Just the one has no count.
            if names.count > 1 { XCTAssertTrue(app.staticTexts["\(i) of \(names.count)"].waitForExistence(timeout: 8)) } else { sleep(2) }
            // Far left is Never again, far right is Obsessed.
            let y = 0.86
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: y)), to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: y))
            from.press(forDuration: 0.05, thenDragTo: to)
        }
        app.buttons["seeMap"].waitThenTap(15)
        app.buttons[signedIn ? "Show me my map" : "later"].waitThenTap()
        if offered { closeOffer() }
    }

    /// The one look at Chili Pro after setup: Close is there from the start, and Home is behind it.
    private func closeOffer() {
        XCTAssertTrue(app.buttons["Restore"].waitForExistence(timeout: 12), "No offer after setup")
        let x = app.buttons["Close"].firstMatch
        XCTAssertTrue(x.exists, "No way to close the offer")
        look("offer after setup")
        x.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Log it"].waitForExistence(timeout: 10), "Home never came after the offer")
    }

    /// Bought from the offer after setup: the welcome, and Home once it's closed.
    func testBuyingRightAfterSetup() {
        app.launch()
        finishSetup(["% Arabica"], offered: false)
        app.buttons["Try a month free"].waitThenTap()
        XCTAssertTrue(app.buttons["goingPro.go"].waitForExistence(timeout: 40), "Bought, and nothing happened")
        look("bought after setup"); sleep(1)
        app.buttons["goingPro.go"].tap()
        XCTAssertTrue(app.staticTexts["Make it yours."].waitForExistence(timeout: 10))
        app.buttons["Close"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Log it"].waitForExistence(timeout: 10))
    }

    /// Here because of a friend's link: no offer.
    func testInviteLinkMeansNoOffer() {
        app.launch()
        app.buttons["Start my list"].waitForIt()
        app.open(URL(string: "yournextspot://invite/TESTCODE")!)
        sleep(4)
        look("opened by a link")
        // Opening a link launches it again, on the arguments it had: a new install that came in by a link.
        finishSetup(["% Arabica"], offered: false, start: "Join them")
        XCTAssertTrue(app.buttons["Log it"].waitForExistence(timeout: 10), "Home never came")
        XCTAssertFalse(app.buttons["Restore"].waitForExistence(timeout: 4), "An offer, for somebody a friend invited")
    }

    /// The App Store isn't answering: straight to Home, not a page with no prices.
    func testNoPricesMeansNoOffer() {
        app.launchArguments.append("-proFail")
        app.launch()
        finishSetup(["% Arabica"], offered: false)
        XCTAssertTrue(app.buttons["Log it"].waitForExistence(timeout: 10), "Home never came")
        XCTAssertFalse(app.buttons["Restore"].waitForExistence(timeout: 4))
    }

    private func noSystemQuestion() {
        XCTAssertFalse(XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.waitForExistence(timeout: 2.5), "A system question is over Home")
    }

    private func gone(_ e: XCUIElement) -> Bool {
        let x = expectation(for: NSPredicate(format: "isHittable == false"), evaluatedWith: e)
        return XCTWaiter().wait(for: [x], timeout: 8) == .completed
    }

    private func goBack() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
    }
}

private extension XCUIElement {
    func waitForIt(_ t: TimeInterval = 12) { XCTAssertTrue(waitForExistence(timeout: t), "\(self) never came") }
    func waitThenTap(_ t: TimeInterval = 12) {
        XCTAssertTrue(waitForExistence(timeout: t), "\(self) never came")
        // While a page is still sliding in, asking whether its button can be tapped fails the test outright.
        // So wait until it has a place on the screen and has stopped moving.
        let screen = XCUIApplication().frame
        var last = CGRect.null
        for _ in 0..<Int(t * 4) {
            let f = frame
            if !f.isEmpty, f == last, screen.contains(CGPoint(x: f.midX, y: f.midY)) { break }
            last = f
            usleep(250_000)
        }
        let x = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: self)
        if XCTWaiter().wait(for: [x], timeout: t) != .completed {
            // What was in the way, and whether it was only slow.
            if let o = ProcessInfo.processInfo.environment["LOOK_OUT"] { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(o)/in-the-way.png")) }
            let more = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: self)], timeout: 30)
            XCTFail("\(self) can't be tapped after \(Int(t)) s\(more == .completed ? ", but could be later" : ", nor 30 s after that")")
        }
        // The middle, where a finger goes. tap() picks any point it thinks is free, sometimes beside the button.
        coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }
}
