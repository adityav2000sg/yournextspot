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
        XCTAssertTrue(app.buttons["Search for a spot"].waitForExistence(timeout: 20), "The map didn't open")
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

        XCTAssertTrue(log.waitForExistence(timeout: 8), "Home didn't come back from \(name). On screen: \(app.buttons.allElementsBoundByIndex.prefix(25).map(\.label))")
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

    /// The first screen, after its film and again without it: nothing touches anything else, in every language, at the largest
    /// text, with an invite or a copied link on it, and both ways in answer.
    func testTheOpeningFits() {
        app.launch()
        let start = app.buttons["hook.start"]
        start.waitForIt()
        // The buttons rise at the end of the film, later still on a slow first start.
        for _ in 0..<40 where !(start.isHittable && app.buttons["hook.signIn"].isHittable) { usleep(500_000) }
        sleep(3)   // the globe comes to rest
        opening("after the film")
        app.buttons["Sign in"].waitThenTap()
        XCTAssertTrue(app.staticTexts["Welcome back."].waitForExistence(timeout: 6), "Sign in didn't open")
        look("sign in")

        let big = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        var ways: [(String, [String])] = [("large text", big), ("light", ["-appearance", "1"]), ("invite", ["-crewInvite"]), ("paste row", ["-pasteRow"]),
                                          ("invite large text", ["-crewInvite"] + big), ("paste row large text", ["-pasteRow"] + big)]
        for l in ["es", "pt-BR", "pt-PT", "pl"] { ways.append((l, ["-pasteRow", "-AppleLanguages", "(\(l))"])); ways.append((l + " invite large text", ["-crewInvite", "-AppleLanguages", "(\(l))"] + big)) }
        for (name, args) in ways {
            app.terminate()
            app.launchArguments = ["-demo", "-onboarding"] + args
            app.launch()
            start.waitForIt()
            sleep(2)
            opening(name)
        }
        // A tap during the film goes straight to the end of it.
        app.terminate()
        app.launchArguments = ["-demo", "-onboarding", "-film"]
        app.launch()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        start.waitThenTap()
        XCTAssertTrue(app.textFields["name"].waitForExistence(timeout: 8), "The button didn't go anywhere after a skip")
    }

    /// Take a look: eight cards, each with its own words on the screen, by Next, a tap on the picture and a swipe, then into setup.
    func testTakeALook() {
        app.launch()
        app.buttons["hook.look"].waitThenTap()
        let next = app.buttons["how.next"]
        next.waitForIt()
        var seen: [String] = []
        for i in 1...8 {
            sleep(i == 2 ? 5 : 2)   // the slider shows its range once
            look("how \(i)")
            let t = title()
            XCTAssertFalse(seen.contains(t), "\(t) came twice"); seen.append(t)
            fits(i)
            if i == 2 {
                let slider = app.verdictSlider
                XCTAssertTrue((slider?.value as? String ?? "").hasPrefix("Obsessed"), "It didn't get to Obsessed: \(slider?.value ?? "nothing")")
                app.say("Meh"); sleep(1)
                XCTAssertTrue((app.verdictSlider?.value as? String ?? "").hasPrefix("Meh"), "The slider can't be tried"); look("how 2 tried")
                app.verdictSpot("Meh").press(forDuration: 0.1, thenDragTo: app.verdictSpot("Never again")); sleep(1)
                XCTAssertEqual(title(), t, "Sliding the verdict turned the page")
            }
            if i == 5 { app.buttons["Year"].waitThenTap(); sleep(1); XCTAssertEqual(title(), t, "A tab turned the page"); look("how 5 year") }
            switch i {
            case 3: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).tap()
            case 4: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.6)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.6)))
            case 8: break
            default: next.tap()
            }
        }
        // Back is the one before, and the last button leads into setup.
        app.buttons["Back"].firstMatch.tap(); sleep(1)
        XCTAssertEqual(title(), seen[6])
        next.tap(); sleep(1)
        XCTAssertEqual(next.label, "Log my first place")
        next.tap()
        XCTAssertTrue(app.textFields["name"].waitForExistence(timeout: 8), "The last card didn't lead into setup")
    }

    /// Out of the cards at any point, back out of the first one, and eight quick taps on Next.
    func testLeavingTheCards() {
        app.launchArguments = ["-demo", "-onboarding"]
        app.launch()
        app.buttons["hook.look"].waitThenTap()
        let next = app.buttons["how.next"]
        next.waitForIt(); sleep(1)
        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(app.buttons["hook.look"].waitForExistence(timeout: 5)); sleep(1)
        app.buttons["hook.look"].waitThenTap()
        next.waitForIt(); sleep(1)
        for _ in 0..<7 { next.tap() }
        sleep(1)
        XCTAssertEqual(title(), "Your Passport shows everywhere you've been.")
        app.buttons["how.leave"].tap()
        XCTAssertTrue(app.textFields["name"].waitForExistence(timeout: 8), "Start logging didn't lead anywhere. On screen: \(app.buttons.allElementsBoundByIndex.prefix(20).map(\.label))")
    }

    /// Sent by a friend: their button is still the first one, and Done on the cards comes back to it.
    func testTheCardsKeepAnInvite() {
        app.launchArguments = ["-demo", "-onboarding", "-crewInvite"]
        app.launch()
        app.buttons["hook.start"].waitForIt()
        XCTAssertLessThan(app.buttons["hook.start"].frame.minY, app.buttons["hook.look"].frame.minY, "The invite isn't the first button")
        app.buttons["hook.look"].waitThenTap()
        app.buttons["how.leave"].waitForIt(); sleep(1); look("how from an invite")
        XCTAssertEqual(app.buttons["how.leave"].label, "Done")
        app.buttons["how.leave"].tap(); sleep(1)
        XCTAssertTrue(app.buttons["hook.start"].isHittable, "Done lost the invite")
    }

    /// Every card in every language, and in the largest text: the words and both buttons stay on the screen.
    func testTheCardsFit() {
        let big = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        var ways: [(String, [String])] = [("large text", big)]   // they're night in both looks
        for l in ["es", "pt-BR", "pl"] { ways.append((l, ["-AppleLanguages", "(\(l))"])) }
        ways.append(("pl large text", ["-AppleLanguages", "(pl)"] + big))
        for (name, args) in ways {
            app.terminate()
            app.launchArguments = ["-demo", "-onboarding", "-how", "1"] + args
            app.launch()
            app.buttons["how.next"].waitForIt()
            for i in 1...8 { sleep(i == 2 ? 5 : 1); look("how \(name) \(i)"); fits(i, name); if i < 8 { app.buttons["how.next"].tap() } }
        }
    }

    /// Again from Profile, and back to it.
    func testTheCardsFromProfile() {
        app.launchArguments = ["-demo", "-onboarded", "YES", "-profile"]
        app.launch()
        let row = app.buttons["profile.how"]
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        for _ in 0..<6 where !row.isHittable { app.swipeUp(velocity: .slow) }
        row.waitThenTap()
        app.buttons["how.next"].waitForIt(); sleep(1); look("how from profile")
        for _ in 0..<7 { app.buttons["how.next"].tap() }
        sleep(1)
        XCTAssertEqual(app.buttons["how.next"].label, "Done")
        app.buttons["how.next"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5)); sleep(1); XCTAssertTrue(row.isHittable, "Not back on Profile")
    }

    /// The title of the card in front.
    private func title() -> String {
        app.staticTexts.matching(identifier: "how.title").allElementsBoundByIndex.first { $0.exists && $0.frame.midX > 0 && $0.frame.midX < app.frame.width }?.label ?? "none"
    }

    private func fits(_ i: Int, _ name: String = "") {
        let next = app.buttons["how.next"], leave = app.buttons["how.leave"], screen = app.frame
        XCTAssertTrue(next.isHittable && leave.isHittable, "\(name) \(i): a button is covered")
        for e in [next, leave] { XCTAssertTrue(screen.contains(e.frame), "\(name) \(i): \(e.identifier) runs off the screen \(e.frame)") }
        let words = app.staticTexts.matching(identifier: "how.title").allElementsBoundByIndex.first { $0.frame.midX > 0 && $0.frame.midX < screen.width }
        XCTAssertNotNil(words, "\(name) \(i): no title")
        if let f = words?.frame { XCTAssertTrue(f.minX >= 0 && f.maxX <= screen.width && f.minY >= leave.frame.maxY - 2, "\(name) \(i): the title is at \(f)") }
    }

    private func opening(_ name: String) {
        look("opening " + name)
        let line = app.descendants(matching: .any)["hook.line"].firstMatch, start = app.buttons["hook.start"], tour = app.buttons["hook.look"], signIn = app.buttons["hook.signIn"]
        XCTAssertTrue(line.exists && start.isHittable && tour.isHittable && signIn.isHittable, "\(name): something is missing or covered")
        let screen = app.frame
        for e in [line, start, tour, signIn] { XCTAssertTrue(screen.contains(e.frame), "\(name): \(e.identifier) runs off the screen \(e.frame)") }
        XCTAssertGreaterThan(line.frame.minY, signIn.frame.maxY, "\(name): the words reach Sign in")
        XCTAssertGreaterThan(min(start.frame.minY, tour.frame.minY), line.frame.maxY, "\(name): the words reach the button")
        XCTAssertGreaterThanOrEqual(signIn.frame.height, 44, "\(name): Sign in is too small to tap")
    }

    /// Search: a pick empties the field and leaves the keyboard up for the next one.
    func testSearchStaysReadyForTheNextName() {
        app.launch()
        app.buttons["Log my first place"].waitThenTap()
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
        app.buttons["Log my first place"].waitThenTap()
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

    private func finishSetup(_ names: [String], signedIn: Bool = false, offered: Bool = true, start: String = "Log my first place") {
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
        XCTAssertTrue(app.staticTexts["Choose your app icon"].waitForExistence(timeout: 10))
        app.buttons["Close"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Log it"].waitForExistence(timeout: 10))
    }

    /// Here because of a friend's link: no offer.
    func testInviteLinkMeansNoOffer() {
        app.launch()
        app.buttons["Log my first place"].waitForIt()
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
        // While a page is still sliding in, only asking whether its button can be tapped fails the test outright ("activation
        // point invalid"). That answer means not yet, so it's asked again until it's yes.
        func free(_ seconds: TimeInterval) -> Bool {
            let end = Date.now.addingTimeInterval(seconds)
            let o = XCTExpectedFailure.Options(); o.isStrict = false
            o.issueMatcher = { $0.compactDescription.contains("hittability") }
            while Date.now < end {
                var yes = false
                XCTExpectFailure("Still sliding in", options: o) { yes = isHittable }
                if yes { return true }
                usleep(400_000)
            }
            return false
        }
        if !free(t) {
            // What was in the way, and whether it was only slow.
            if let o = ProcessInfo.processInfo.environment["LOOK_OUT"] { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(o)/in-the-way.png")) }
            XCTFail("\(self) can't be tapped after \(Int(t)) s\(free(30) ? ", but could be later" : ", nor 30 s after that")")
        }
        // The middle, where a finger goes. tap() picks any point it thinks is free, sometimes beside the button.
        coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }
}
