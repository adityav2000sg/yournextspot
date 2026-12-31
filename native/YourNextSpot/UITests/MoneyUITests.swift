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

    /// Home asks how many, and never says a number of its own.
    func testYouPickTheNumber() {
        let app = go([])
        let pick = app.buttons["Pick a number"].firstMatch
        for _ in 0..<12 where !(pick.exists && pick.isHittable) { app.swipeUp() }
        XCTAssertTrue(pick.exists, "Home doesn't ask"); shot("goal ask"); pick.tap()
        let field = app.textFields["Your number"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5)); sleep(1); shot("goal sheet")
        let last = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Three a month' OR label BEGINSWITH 'Two a month' OR label BEGINSWITH 'One a week' OR label BEGINSWITH 'Two a week'")).allElementsBoundByIndex.map(\.frame.maxY).max() ?? 0
        let go = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Go for'")).firstMatch
        print("goal sheet: last row \(last), button \(go.frame), screen \(app.frame)")
        XCTAssertGreaterThanOrEqual(go.frame.minY, last - 1, "The button covers a choice"); XCTAssertLessThan(go.frame.minY - last, 100, "Half empty")
        // Which paces are offered depends on last year's count, so it goes by whatever number is there.
        let n = Int(field.value as? String ?? "") ?? 0
        XCTAssertGreaterThan(n, 0); XCTAssertNotEqual(n, 27, "The year's own number again")
        app.buttons["One more"].tap(); XCTAssertEqual(field.value as? String, "\(n + 1)")
        app.buttons["One fewer"].tap(); XCTAssertEqual(field.value as? String, "\(n)")
        field.tap(); sleep(1); field.typeText("51")   // as anybody would: one tap, then the number
        XCTAssertEqual(field.value as? String, "51"); shot("goal typing")
        XCTAssertTrue(app.buttons["Go for 51"].isHittable, "The keyboard hides the button")
        app.buttons["Go for 51"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '0 of 51' AND label CONTAINS '2027'")).firstMatch.waitForExistence(timeout: 5), "Home doesn't show 51"); shot("goal set")
    }
}
