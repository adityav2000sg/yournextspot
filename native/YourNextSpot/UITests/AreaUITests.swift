import XCTest

/// The neighbourhood under a spot's name: "Al Wasl", where it said "Bur Dubai". Searching asks the real Apple Maps.
final class AreaUITests: XCTestCase {
    private func go(_ args: [String]) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9", "-AppleLanguages", "(en)", "-AppleLocale", "en_AE"] + args
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
        return app
    }
    private func any(_ app: XCUIApplication, _ words: String...) -> XCUIElement {
        app.descendants(matching: .any).matching(NSCompoundPredicate(andPredicateWithSubpredicates: words.map { NSPredicate(format: "label CONTAINS %@", $0) })).firstMatch
    }

    func testASearchSaysTheNeighbourhood() {
        let app = go(["-search"])
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20)); field.tap(); field.typeText("Lune Lounge Dubai")
        XCTAssertTrue(any(app, "Lune Lounge", "Al Wasl").waitForExistence(timeout: 30), "Lune Lounge isn't in Al Wasl")
        XCTAssertFalse(any(app, "Lune Lounge", "Bur Dubai").exists)
    }

    /// All Apple has here is "Manhattan".
    func testNewYorkHasNeighbourhoods() {
        let app = go(["-search"])
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20)); field.tap(); field.typeText("Katz's Delicatessen New York")
        XCTAssertTrue(any(app, "Katz", "Lower East Side").waitForExistence(timeout: 30), "Katz's isn't on the Lower East Side")
    }

    /// It had the building's name.
    func testHongKongHasTowns() {
        let app = go(["-search"])
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20)); field.tap(); field.typeText("Kam's Roast Goose Wan Chai")
        XCTAssertTrue(any(app, "Kam's Roast Goose", "Wan Chai").waitForExistence(timeout: 30), "Kam's isn't in Wan Chai")
    }

    /// Logged before the fix: right by itself once the app has been opened.
    func testSavedSpotsCorrectThemselves() {
        let app = go(["-spotsList", "-wrongArea"])
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20)); field.tap(); field.typeText("Lune")
        XCTAssertTrue(any(app, "Lune Lounge").waitForExistence(timeout: 10))
        XCTAssertTrue(any(app, "Al Wasl").waitForExistence(timeout: 10), "Still the old area")
        XCTAssertFalse(any(app, "Bur Dubai").exists)
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "Canteen")
        XCTAssertTrue(any(app, "Bombay Canteen").waitForExistence(timeout: 10))
        XCTAssertTrue(any(app, "Lower Parel").waitForExistence(timeout: 10)); XCTAssertFalse(any(app, "Kamla Mills").exists)
    }
}
