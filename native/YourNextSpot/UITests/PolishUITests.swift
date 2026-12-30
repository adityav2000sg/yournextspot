import XCTest

/// The places that used to be cramped or half translated: small iPhones, the largest text, Spanish and Polish.
/// With TEST_RUNNER_LOOK_OUT set to a folder, each screen is photographed there too (never on GitHub: its logs are public).
final class PolishUITests: XCTestCase {
    private let largest = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    private func go(_ args: [String], _ language: String = "en") -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9", "-AppleLanguages", "(\(language))", "-AppleLocale", language] + args
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
        return app
    }
    private func shot(_ name: String) {
        guard let out = ProcessInfo.processInfo.environment["LOOK_OUT"], !out.isEmpty else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out + "/" + name + ".png"))
    }

    /// The last page was taller than a small iPhone, which pushed the story bars and Close off the top.
    func testTheLastHotTakesPageFits() {
        let app = go(["-tab", "passport", "-wrapped", "-slide", "99"])
        let share = app.buttons["Share my year"], close = app.buttons["Close"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 20)); sleep(2); shot("hot takes last page")
        XCTAssertGreaterThanOrEqual(close.frame.minY, 20, "Close is pushed up: \(close.frame)")
        XCTAssertLessThanOrEqual(share.frame.maxY, app.frame.maxY - 8, "Share runs off the bottom: \(share.frame)")
    }

    /// The label is a cream one, on whichever card you picked, and the pick is said out loud too.
    func testYourVoteShows() {
        let app = go(["-showdown", "finals", "-hold"])
        let card = app.buttons.matching(NSPredicate(format: "value ENDSWITH 'votes' OR value ENDSWITH 'vote'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 30)); let name = card.label
        // A match opens a moment after its cards appear.
        let mine = app.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch
        for _ in 0..<8 where !mine.isSelected { mine.tap(); sleep(1) }
        shot("your vote"); XCTAssertTrue(mine.isSelected, "The vote didn't show on \(name)")
    }

    /// A name on four lines pushes what's under it down instead of printing over it.
    func testALongEatingTypeFits() {
        for (n, more) in [("normal", []), ("largest", largest)] as [(String, [String])] {
            let app = go(["-tab", "passport", "-typeKey", "street", "-typeName", "The Street Food Purist", "-typeLine", "You know the bartender's name and the off-menu drink."] + more)
            let link = app.buttons["What makes you one"].firstMatch, since = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Collecting since'")).firstMatch
            if !link.waitForExistence(timeout: 20) { shot("eating type \(n) missing"); print(app.debugDescription) }
            XCTAssertTrue(link.exists); XCTAssertTrue(since.waitForExistence(timeout: 5)); sleep(1); shot("eating type \(n)")
            XCTAssertGreaterThan(since.frame.minY, app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Also'")).firstMatch.frame.maxY + 40, "Printed over each other, \(n)")
            XCTAssertGreaterThanOrEqual(since.frame.midY, link.frame.midY + 24, "Printed over each other, \(n)"); app.terminate()
        }
    }

    /// Singapore has one name in Spanish, on Passport as elsewhere.
    func testACityIsNamedInYourLanguage() {
        let app = go(["-tab", "passport"], "es")
        let there = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Singapur'")).firstMatch
        for _ in 0..<14 where !there.exists { app.swipeUp() }
        shot("passport city es"); XCTAssertTrue(there.exists, "Passport still says Singapore in Spanish")
    }

    /// At the largest text the switch and the count are both whole, and the empty field keeps its full hint for VoiceOver.
    func testYourSpotsInTheLargestText() {
        let app = go(["-spotsList"] + largest, "pl")
        let field = app.textFields.firstMatch, visits = app.buttons["Wizyty"].firstMatch
        XCTAssertTrue(visits.waitForExistence(timeout: 20)); sleep(1); shot("spots largest pl")
        XCTAssertLessThanOrEqual(visits.frame.maxX, app.frame.maxX, "The switch runs off the side: \(visits.frame)")
        XCTAssertTrue(field.label.contains("bar z Samem"), "The field says \(field.label)")
        field.tap(); field.typeText("bar"); XCTAssertEqual(field.value as? String, "bar")
    }
    func testSearchInTheLargestText() {
        let app = go(["-search"] + largest, "es")
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20)); sleep(1); shot("search largest es")
        XCTAssertGreaterThanOrEqual(field.frame.minX, 0); XCTAssertLessThanOrEqual(field.frame.maxX, app.frame.maxX)
    }
    func testWhatYouOrderInPolish() {
        let app = go(["-tab", "passport"], "pl")
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Kawiarnia'")).firstMatch
        for _ in 0..<12 where !(row.exists && row.isHittable) { app.swipeUp() }
        shot("what you order pl"); XCTAssertTrue(row.exists)
    }
}
