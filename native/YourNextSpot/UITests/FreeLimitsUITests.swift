import XCTest

/// What's free and what's Pro (FreeRules.swift): somebody new meets each limit once and always has a way on without paying;
/// somebody who was here before never meets one. Everyone and everywhere here is made up.
/// With TEST_RUNNER_LOOK_OUT set to a folder, each screen is photographed there too (never on GitHub: its logs are public).
final class FreeLimitsUITests: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() { continueAfterFailure = false; app = XCUIApplication() }

    private func go(_ args: [String], rules: String = "new") {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9", "-freeRules", rules, "-calendar-months-back", "12"] + args
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20)); sleep(3)   // the prices are asked for at launch
    }
    private func shot(_ name: String) {
        guard let out = ProcessInfo.processInfo.environment["LOOK_OUT"], !out.isEmpty else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out + "/free " + name + ".png"))
    }
    @discardableResult private func reach(_ e: XCUIElement, _ what: String) -> XCUIElement {
        _ = e.waitForExistence(timeout: 8)
        for _ in 0..<14 where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(e.exists && e.isHittable, "\(what) can't be reached"); return e
    }
    private var asked: XCUIElement { app.buttons["pro.ask.go"] }
    private func theAsk(_ words: String, _ name: String) {
        XCTAssertTrue(asked.waitForExistence(timeout: 8), "\(name): Pro never came up"); sleep(1); shot(name)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.exists, "\(name) doesn't say \(words)")
        XCTAssertTrue(app.buttons["Close"].firstMatch.isHittable, "\(name): no way out")
        XCTAssertTrue(asked.isHittable, "\(name): the button is off the screen")
    }

    // MARK: Receipts

    func testTheSixthReceiptCanBeTypedIn() {
        go(["-place", "cicheti", "-log", "-scans", "5"])
        reach(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Snap the receipt'")).firstMatch, "Snap the receipt").tap()
        theAsk("Five receipts a month are free.", "receipt")
        app.buttons["pro.ask.other"].tap()
        XCTAssertTrue(app.buttons["Add a dish or a drink"].waitForExistence(timeout: 8), "Typing it in went nowhere"); shot("receipt by hand")
        // Half typed, it survives a swipe down, a trip out of the app and a Cancel by mistake.
        let total = app.textFields["receipt.total"]
        reach(total, "The total").tap(); total.typeText("1234.50"); shot("receipt half typed")
        if app.buttons["Done"].firstMatch.exists { app.buttons["Done"].firstMatch.tap() }
        app.navigationBars.staticTexts["The bill"].firstMatch.press(forDuration: 0.1, thenDragTo: app.windows.firstMatch); sleep(1)
        XCTAssertTrue(total.exists, "A swipe down threw the bill away")
        XCTAssertEqual(total.value as? String, "1234.50", "The swipe emptied the total")
        XCUIDevice.shared.press(.home); sleep(1); app.activate(); sleep(1)
        XCTAssertEqual(total.value as? String, "1234.50", "Leaving the app lost the total")
        app.navigationBars["The bill"].buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Discard changes"].waitForExistence(timeout: 5), "Cancel didn't ask first"); shot("receipt cancel")
        app.buttons["Discard changes"].tap()
        XCTAssertTrue(total.waitForNonExistence(timeout: 5))
    }

    // MARK: The tab

    /// Who paid, a tick, and the tab with the one who still owes: all of it free.
    func testABillKnowsWhoPaid() {
        go(["-place", "cicheti", "-visit"])
        reach(app.buttons["bill.payer"], "Who paid?"); shot("bill before"); app.buttons["bill.payer"].tap()
        app.buttons["You"].firstMatch.tap()
        let priya = app.buttons["paid.u:f-priya"]
        XCTAssertTrue(priya.waitForExistence(timeout: 6), "No tick by Priya"); XCTAssertFalse(app.buttons["paid.u:me"].exists, "You owe yourself")
        XCTAssertTrue(priya.label.hasPrefix("Mark as paid"), "It doesn't say what it's for: \(priya.label)")
        reach(priya, "Priya's tick").tap(); sleep(1); shot("bill ticked")
        XCTAssertEqual(priya.label, "Paid, Priya")
        reach(app.buttons["bill.tab"], "Your tab with Arjun").tap()
        XCTAssertTrue(app.descendants(matching: .any)["tab.person"].waitForExistence(timeout: 8)); sleep(1); shot("tab from the bill")
        XCTAssertFalse(asked.exists, "A friend's tab asked for Pro")
        app.buttons["Close"].firstMatch.tap()
    }
    /// Everybody's tab opens, after one is settled too, with no Pro label anywhere. Settling comes with Undo.
    func testEveryTabIsFree() {
        go(["-tab", "friends"])
        let tabRow = reach(app.buttons["tab.row"], "The tab")
        XCTAssertTrue(tabRow.label.contains("Friends owe you"), tabRow.label); tabRow.tap()
        XCTAssertTrue(app.descendants(matching: .any)["tab.sum"].waitForExistence(timeout: 8)); sleep(1); shot("tab everyone")
        XCTAssertFalse(app.descendants(matching: .any)["Chili Pro"].exists, "A Pro label on the tab")
        func row(_ n: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label CONTAINS %@", n)).firstMatch }
        // Looking uses nothing up, and a swipe back that stops halfway leaves the page as it was.
        reach(row("Arjun"), "Arjun").tap()
        let person = app.descendants(matching: .any)["tab.person"]
        XCTAssertTrue(person.waitForExistence(timeout: 8))
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)), withVelocity: .slow, thenHoldForDuration: 0.5); sleep(1)
        if person.exists { app.navigationBars.buttons.firstMatch.tap() }
        sleep(1)
        reach(row("Priya"), "Priya").tap()
        XCTAssertTrue(person.waitForExistence(timeout: 8)); XCTAssertFalse(asked.exists, "Priya's tab asked for Pro"); sleep(1); shot("tab Priya")
        // What to do is written out in order, above the buttons it names, and goes once there's nothing left to pay.
        let todo = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Send Priya the tab, to show")).firstMatch
        XCTAssertTrue(todo.waitForExistence(timeout: 5), "Nothing says how the tab gets settled")
        reach(app.buttons["tab.settle"], "Priya has paid").tap()
        XCTAssertTrue(app.staticTexts["You and Priya are all square."].waitForExistence(timeout: 6) || app.descendants(matching: .any)["tab.person"].label.contains("all square")); sleep(1); shot("tab square")
        app.buttons["Undo"].firstMatch.tap(); XCTAssertTrue(app.buttons["tab.settle"].waitForExistence(timeout: 6), "Undo did nothing")
        app.navigationBars.buttons.firstMatch.tap(); sleep(1)
        reach(row("Arjun"), "Arjun").tap()
        XCTAssertTrue(person.waitForExistence(timeout: 8), "A second friend's tab didn't open"); XCTAssertFalse(asked.exists, "The second friend's tab asked for Pro")
    }

    /// A whole trip at once, free too: one page with who pays whom.
    func testATripSettlesAtOnce() {
        go(["-tab", "trips", "-tripsMade", "one", "-tripTab"])
        let trip = app.descendants(matching: .any)["trips.next"]; reach(trip, "The trip").tap()
        reach(app.buttons["trip.settle"], "Settle the trip").tap()
        XCTAssertTrue(app.staticTexts["trip.payments"].waitForExistence(timeout: 8)); sleep(1); shot("trip settled")
        reach(app.buttons["trip.settled"], "Everyone has paid").tap()
        XCTAssertTrue(app.staticTexts["Everyone is settled up."].waitForExistence(timeout: 6))
    }

    // MARK: Filters, lists, Hot Takes, your past

    func testHotTakesAnyTime() {
        go(["-tab", "passport", "-hotTakesShelf"])
        sleep(2); shot("hot takes shelf")
        let pro = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Pro'")).firstMatch
        reach(pro, "Another year or city").tap()
        theAsk("Your year in December is free.", "hot takes")
        app.buttons["Close"].firstMatch.tap()
    }
    func testFurtherBackAsksAndByHandDoesnt() {
        go(["-tab", "passport", "-yourPast", "-pastOn", "-calendarOpen"])
        reach(app.buttons["past.further"], "Look further back"); shot("your past"); app.buttons["past.further"].tap()
        theAsk("The last 12 months are free.", "past")
        app.buttons["Close"].firstMatch.tap(); sleep(1)
        reach(app.buttons["past.photos"], "Start from your photos").tap()
        XCTAssertTrue(app.buttons["pastPick"].waitForExistence(timeout: 8)); app.buttons["Close"].firstMatch.tap(); sleep(1)
        reach(app.buttons["past.hand"], "Add a place by hand").tap(); sleep(2)
        XCTAssertFalse(asked.exists, "Adding by hand asked for Pro"); shot("past by hand")
    }
    /// The calendar is Pro wherever Chili would read it, for whoever was here before too, and by hand stays free.
    func testTheCalendarIsPro() {
        for rules in ["new", "early"] {
            go(["-tab", "passport", "-yourPast"], rules: rules)
            reach(app.buttons["past.calendar"], "Look in your calendar"); shot("calendar in your past"); app.buttons["past.calendar"].tap()
            theAsk("Adding a place by hand is free.", "calendar \(rules)")
            app.buttons["pro.ask.other"].tap(); XCTAssertTrue(asked.waitForNonExistence(timeout: 8)); sleep(2); shot("calendar by hand")
            XCTAssertFalse(app.buttons["past.calendar"].isHittable, "By hand went nowhere"); app.terminate()
        }
        go(["-tab", "trips", "-tripsMade", "one"])
        reach(app.buttons["trips.connect"], "The calendar on Trips"); shot("calendar on trips"); app.buttons["trips.connect"].tap()
        theAsk("Picking the dates yourself is free.", "calendar trips")
        app.buttons["Close"].firstMatch.tap(); XCTAssertTrue(asked.waitForNonExistence(timeout: 8)); app.terminate()
        go(["-tab", "home", "-profile", "-setupLeft"])
        reach(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Get set up'")).firstMatch, "Get set up").tap()
        reach(app.buttons["setup.calendar"], "The calendar in setup"); shot("calendar in setup"); app.buttons["setup.calendar"].tap()
        theAsk("Adding a place by hand is free.", "calendar setup")
        app.buttons["Close"].firstMatch.tap(); XCTAssertTrue(app.buttons["setup.calendar"].waitForExistence(timeout: 8), "Setup went with it")
    }
    /// With it, or with nothing to buy in this country: no ask and no Pro label.
    func testNobodyWithTheCalendarIsAsked() {
        for had in ["-calendarOpen", "-notSold"] {
            go(["-tab", "passport", "-yourPast", had])
            XCTAssertTrue(app.buttons["past.hand"].waitForExistence(timeout: 12)); XCTAssertFalse(app.buttons["past.calendar"].exists, "\(had): asked to connect again"); app.terminate()
        }
    }
    /// Here before these rules: nothing asks.
    func testWhoWasHereBeforeNeverMeetsALimit() {
        go(["-place", "cicheti", "-log", "-scans", "9"], rules: "early")
        reach(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Snap the receipt'")).firstMatch, "Snap the receipt").tap(); sleep(2)
        XCTAssertFalse(asked.exists, "A receipt asked for Pro")
        app.terminate()
        go(["-tab", "passport", "-yourPast", "-calendarOpen"], rules: "early")
        reach(app.buttons["past.further"], "Look further back").tap(); sleep(2)
        XCTAssertFalse(asked.exists, "Their past asked for Pro")
    }

    // MARK: Where Pro isn't on sale

    /// The App Store has nothing to sell in this country (`-notSold`): no limit, no Pro label and no plan screen with
    /// nothing on it, for somebody new. Chili Pro in Profile says how it is, and closes.
    func testNothingIsLockedWhereProIsNotOnSale() {
        go(["-place", "cicheti", "-log", "-scans", "9", "-notSold"])
        reach(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Snap the receipt'")).firstMatch, "Snap the receipt").tap(); sleep(2)
        XCTAssertFalse(asked.exists, "A receipt asked for Pro"); app.terminate()
        go(["-tab", "trips", "-tripsMade", "one", "-tripTab", "-notSold"])
        XCTAssertFalse(app.staticTexts["trips.rule"].exists, "It talks about a free trip")
        reach(app.descendants(matching: .any)["trips.next"], "The trip").tap(); sleep(2); shot("not sold trip")
        XCTAssertFalse(app.buttons["See every day"].exists, "Days are locked")
        reach(app.buttons["trip.settle"], "Settle the trip").tap()
        XCTAssertTrue(app.staticTexts["trip.payments"].waitForExistence(timeout: 8)); app.terminate()
        go(["-tab", "friends", "-notSold"])
        reach(app.buttons["tab.row"], "The tab").tap(); sleep(2); shot("not sold tab")
        XCTAssertFalse(app.staticTexts["Pro"].exists, "A Pro label with no Pro to buy"); app.terminate()
        go(["-profile", "-paywall", "-notSold"])
        XCTAssertTrue(app.staticTexts["pro.elsewhere"].waitForExistence(timeout: 20)); sleep(1); shot("not sold pro")
        XCTAssertFalse(app.buttons["pro.buy"].exists); XCTAssertFalse(app.buttons["Try again"].exists)
        app.buttons["Close"].firstMatch.tap(); XCTAssertTrue(app.staticTexts["pro.elsewhere"].waitForNonExistence(timeout: 6)); app.terminate()
        go(["-profile", "-finishPicker", "-notSold"]); sleep(5); shot("not sold finishes")
        XCTAssertFalse(app.staticTexts["Pro"].exists, "A finish that can't be had")
    }
    /// The App Store not answering is something else: it says so, and offers another try.
    func testNoAnswerIsNotNotOnSale() {
        go(["-profile", "-paywall", "-proFail"])
        XCTAssertTrue(app.buttons["Try again"].waitForExistence(timeout: 25)); XCTAssertFalse(app.staticTexts["pro.elsewhere"].exists)
    }

    // MARK: Largest text, and Polish

    func testNothingIsCutOffWhenBig() {
        let big = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        go(["-tab", "passport", "-yourPast"] + big)
        reach(app.buttons["past.calendar"], "Look in your calendar").tap()
        XCTAssertTrue(app.descendants(matching: .any)["pro.ask"].waitForExistence(timeout: 8)); sleep(1); shot("past largest")
        reach(asked, "The button, in the largest text"); XCTAssertTrue(app.buttons["Close"].firstMatch.isHittable)
        app.terminate()
        go(["-tab", "friends", "-AppleLanguages", "(pl)", "-AppleLocale", "pl_PL"])
        reach(app.buttons["tab.row"], "The tab in Polish").tap(); sleep(2); shot("tab Polish")
    }
}
