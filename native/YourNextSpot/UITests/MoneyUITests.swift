import XCTest

/// Money by week, month, year and your own dates, and picking your own number for the year.
/// With TEST_RUNNER_LOOK_OUT set to a folder, each screen is photographed there too (never on GitHub: its logs are public).
final class MoneyUITests: XCTestCase {
    private let largest = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    private func go(_ args: [String], _ language: String = "en") -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9", "-money.by", "month", "-AppleLanguages", "(\(language))", "-AppleLocale", language] + args
        app.launch()
        return app
    }
    private func shot(_ name: String) {
        guard let out = ProcessInfo.processInfo.environment["LOOK_OUT"], !out.isEmpty else { return }
        sleep(1); try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out + "/" + name + ".png"))
    }
    private func money(_ args: [String] = [], _ language: String = "en") -> XCUIApplication {
        let app = go(["-tab", "passport", "-costs"] + args, language)
        let all = app.descendants(matching: .any)["money.all"].firstMatch
        for _ in 0..<20 where !(all.exists && all.isHittable) { app.swipeUp() }
        XCTAssertTrue(all.exists, "No way into Money"); all.tap()
        XCTAssertTrue(app.buttons["money.week"].waitForExistence(timeout: 10))
        return app
    }
    private func title(_ app: XCUIApplication) -> String { app.descendants(matching: .any)["money.period"].firstMatch.label }

    func testEachFilterAndTheArrows() {
        let app = money()
        XCTAssertTrue(title(app).contains("This month"), title(app)); shot("money month")
        XCTAssertFalse(app.buttons["Later"].isEnabled, "There's nothing after today")
        app.buttons["money.week"].tap(); XCTAssertTrue(title(app).contains("This week"), title(app)); shot("money week")
        app.buttons["Earlier"].tap(); XCTAssertTrue(title(app).contains("Last week"), title(app))
        app.buttons["Later"].tap(); XCTAssertTrue(title(app).contains("This week"), title(app))
        app.buttons["money.year"].tap(); shot("money year")
        // A month's bar opens that month.
        let bar = app.buttons.matching(NSPredicate(format: "NOT label ENDSWITH '$0' AND label MATCHES '(January|February|March|April|May|June|July|August|September|October|November|December): .*'")).firstMatch
        // On the first days of January this year has nothing in it yet: last year does.
        if !bar.waitForExistence(timeout: 5) { app.buttons["Earlier"].tap() }
        XCTAssertTrue(bar.waitForExistence(timeout: 5)); let name = String(bar.label.prefix { $0 != ":" }); bar.tap()
        XCTAssertTrue(app.buttons["money.month"].isSelected); XCTAssertTrue(title(app).contains(name), "\(title(app)) isn't \(name)")
    }

    func testYourOwnDates() {
        let app = money()
        app.buttons["money.dates"].tap()
        XCTAssertTrue(app.buttons["Last 7 days"].waitForExistence(timeout: 5)); shot("money dates")
        // The sheet is as tall as six weeks: nothing under the button's fade, and no empty half.
        let see = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'See '")).firstMatch, top = app.staticTexts["Pick your dates"].firstMatch
        print("dates sheet: title \(top.frame), button \(see.frame), screen \(app.frame)")
        XCTAssertLessThanOrEqual(see.frame.maxY, app.frame.maxY); XCTAssertLessThan(see.frame.minY - top.frame.maxY, 560, "Half empty")
        app.buttons["Last 7 days"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["money.period"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(title(app).contains("7 days"), title(app)); XCTAssertTrue(app.buttons["money.dates"].isSelected); shot("money 7 days")
        // Tapped by hand: the last day first, then the first one starts again.
        app.buttons["money.dates"].tap(); XCTAssertTrue(app.buttons["Last 7 days"].waitForExistence(timeout: 5)); app.buttons["Earlier"].firstMatch.tap()
        func day(_ n: Int) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label MATCHES %@", "[A-Za-z]+,? ([A-Za-z]+ \(n)|\(n) [A-Za-z]+)")).firstMatch }
        XCTAssertTrue(day(10).waitForExistence(timeout: 5)); day(10).tap(); day(4).tap(); day(11).tap(); shot("money dates picked")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'See '")).firstMatch.tap()
        XCTAssertTrue(app.buttons["money.dates"].waitForExistence(timeout: 5)); XCTAssertTrue(title(app).contains("8 days"), title(app))
    }

    /// Nothing cut or off the edge at the largest text, or where the words are longer.
    func testItFits() {
        for (n, more, l) in [("largest", largest, "en"), ("pl", [], "pl"), ("pt", [], "pt-BR")] as [(String, [String], String)] {
            let app = money(more, l); shot("money \(n)")
            let week = app.buttons["money.week"]
            XCTAssertGreaterThanOrEqual(week.frame.minX, 16); XCTAssertGreaterThanOrEqual(week.frame.height, 43.5)
            let p = app.descendants(matching: .any)["money.period"].firstMatch
            XCTAssertLessThanOrEqual(p.frame.maxX, app.frame.maxX - 16); app.terminate()
        }
    }

    /// The year's number is the same for everyone: Home says it, and nothing there or on its page changes it.
    func testTheNumberIsFixed() {
        let app = go([])
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS 'of 27' AND label CONTAINS '2027'")).firstMatch
        for _ in 0..<12 where !(card.exists && card.isHittable) { app.swipeUp() }
        XCTAssertTrue(card.exists, "Home doesn't show the challenge"); shot("challenge home")
        XCTAssertFalse(app.buttons["Pick a number"].exists)
        card.tap()
        XCTAssertTrue(app.navigationBars["27 in 2027"].waitForExistence(timeout: 8)); sleep(1); shot("challenge page")
        XCTAssertFalse(app.navigationBars.buttons["Change"].exists, "The number can be changed")
        XCTAssertFalse(app.buttons["Share it"].exists, "There's nothing to share yet")
    }

    /// The card at 11, at 27 and past it: what Home says, and the page with its share card.
    func testTheCardOnTheWay() {
        for (n, line) in [(11, "16 more new places"), (26, "1 more new place and"), (27, "You earned this card on"), (31, "You earned this card on")] {
            let app = go(["-goalCount", "\(n)"])
            let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", line)).firstMatch
            for _ in 0..<12 where !(card.exists && card.isHittable) { app.swipeUp() }
            XCTAssertTrue(card.exists, "Home doesn't say \(line)"); shot("card home \(n)")
            card.tap()
            XCTAssertTrue(app.staticTexts["\(n) of 27"].waitForExistence(timeout: 8)); sleep(1); shot("card page \(n)")
            app.buttons["Share it"].firstMatch.tap()
            XCTAssertTrue(app.buttons["Share to your story"].waitForExistence(timeout: 10)); sleep(1); shot("card share \(n)")
            app.terminate()
        }
    }

    /// The largest text, and the languages whose words are longer.
    func testTheCardFits() {
        for (n, more, l) in [("largest", largest, "en"), ("pl", [], "pl"), ("pt", [], "pt-BR"), ("es", [], "es")] as [(String, [String], String)] {
            let app = go(["-goalCount", "11"] + more, l)
            let card = app.buttons.matching(NSPredicate(format: "label CONTAINS '11' AND label CONTAINS '16' AND label CONTAINS '2027'")).firstMatch
            for _ in 0..<16 where !(card.exists && card.isHittable) { app.swipeUp() }
            XCTAssertTrue(card.exists, "No card in \(n)"); shot("card fits \(n)")
            XCTAssertLessThanOrEqual(card.frame.maxX, app.frame.maxX); app.terminate()
        }
    }

    /// Logging the 27th new place: the card is on the screen that comes after.
    func testTheTwentySeventh() {
        let app = go(["-goalCount", "26", "-here", "odette"])
        let log = app.buttons["Log it"].firstMatch
        XCTAssertTrue(log.waitForExistence(timeout: 25)); sleep(1)
        for _ in 0..<8 where !(log.isHittable && log.frame.maxY < app.frame.height - 130) { app.swipeUp(velocity: .slow) }
        log.tap()
        XCTAssertTrue(app.asksHowItWas(8)); app.say("Would go back")
        XCTAssertTrue(app.staticTexts["Saved. Add anything you like, or just tap Done."].waitForExistence(timeout: 10))
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Share your card"].firstMatch.waitForExistence(timeout: 20)); sleep(5); shot("card earned")
        let yours = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'This card is yours'")).firstMatch
        XCTAssertTrue(yours.exists, "The 27th doesn't show the card")
        app.swipeUp(); sleep(1); shot("card earned below")
    }
}
