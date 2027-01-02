import XCTest

/// What you order on Passport: one list, most often first, each saying why it's there, and all of it a tap away.
/// Boss, 31 December 2026: a pudding had once was number 2, a karak had eight times was in the middle, and the rest couldn't be reached.
final class DishesUITests: XCTestCase {
    private var app: XCUIApplication!

    /// "Karak, 8 times at 3 places" is 8, "Once, at …" is 1.
    private func times(_ label: String) -> Int? {
        if label.contains("Once, at ") { return 1 }
        guard let r = label.range(of: #"\d+ times at "#, options: .regularExpression) else { return nil }
        return Int(label[r].prefix { $0.isNumber })
    }

    func testMostOftenFirstAndAllOfThem() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9", "-AppleLanguages", "(en)", "-tab", "passport", "-freshStart"]
        app.launch()
        let head = app.staticTexts["What you order"].firstMatch
        XCTAssertTrue(app.tabBars.buttons["Passport"].waitForExistence(timeout: 20))
        for _ in 0..<12 where !(head.exists && head.isHittable) { app.swipeUp() }
        XCTAssertTrue(head.exists, "No dishes on Passport")
        XCTAssertFalse(app.staticTexts["Your best dishes"].exists, "Two sections for one thing")
        let all = app.buttons.matching(NSPredicate(format: "label MATCHES 'See all [0-9]+.*'")).firstMatch
        for _ in 0..<4 where !(all.exists && all.isHittable) { app.swipeUp() }
        XCTAssertTrue(all.isHittable, "No way to the rest"); all.tap()
        XCTAssertTrue(app.navigationBars["What you order"].waitForExistence(timeout: 8)); sleep(1)
        let counts = app.buttons.allElementsBoundByIndex.compactMap { times($0.label) }
        XCTAssertGreaterThanOrEqual(counts.count, 3, "The rows don't say how often")
        XCTAssertEqual(counts, counts.sorted(by: >), "Not most often first")
        app.terminate()
    }

    /// A dish on Passport, then the place: it opened underneath the dish, and the tap looked dead (31 December 2026).
    func testAPlaceOpensFromADish() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9", "-AppleLanguages", "(en)", "-tab", "passport", "-freshStart"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Passport"].waitForExistence(timeout: 20))
        let dish = app.buttons.matching(NSPredicate(format: "label MATCHES '.*[0-9]+ times at .*'")).firstMatch
        for _ in 0..<14 where !(dish.exists && dish.isHittable) { app.swipeUp() }
        XCTAssertTrue(dish.isHittable, "No dish on Passport"); dish.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Had '")).firstMatch.waitForExistence(timeout: 8), "The dish didn't open"); sleep(1)
        let rows = app.scrollViews.firstMatch.buttons
        let place = rows.allElementsBoundByIndex.first { $0.isHittable && !$0.label.isEmpty }
        XCTAssertNotNil(place, "No place on the dish's page")
        let tapped = "\(place?.label ?? "") at \(place?.frame ?? .zero)"; place?.tap(); sleep(2)
        // The dish's own line, "Had 2 times, at 1 places": the place's page says "Had it 2 times" beside the dish.
        let had = app.staticTexts.matching(NSPredicate(format: "label MATCHES 'Had (once|[0-9]+ times), at .*'")).firstMatch
        // A slow Mac gets longer: a place that opened underneath stays there.
        for _ in 0..<8 where had.exists && had.isHittable { sleep(1) }
        XCTAssertFalse(had.exists && had.isHittable, "The place opened underneath, after a tap on \(tapped). On screen: \(app.buttons.allElementsBoundByIndex.filter(\.isHittable).prefix(12).map(\.label))")
        app.terminate()
    }
}
