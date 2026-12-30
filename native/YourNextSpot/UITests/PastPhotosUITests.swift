import XCTest

/// Photos from your past: where was it first, then how it was. Nothing is saved before both. Everything here is made up.
/// With TEST_RUNNER_LOOK_OUT set to a folder, each screen is photographed there too (never on GitHub: its logs are public).
final class PastPhotosUITests: XCTestCase {
    private let largest = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    private func go(_ args: [String], _ language: String = "en") -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9", "-AppleLanguages", "(\(language))", "-AppleLocale", language, "-import"] + args
        app.launch()
        return app
    }
    private func shot(_ name: String) {
        guard let out = ProcessInfo.processInfo.environment["LOOK_OUT"], !out.isEmpty else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out + "/past " + name + ".png"))
    }
    private func reach(_ e: XCUIElement, in app: XCUIApplication, _ what: String) {
        XCTAssertTrue(e.waitForExistence(timeout: 20), "\(what) isn't there")
        for _ in 0..<10 where !e.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(e.isHittable, "\(what) can't be tapped: \(e.frame)")
        XCTAssertGreaterThanOrEqual(e.frame.minX, 0, what); XCTAssertLessThanOrEqual(e.frame.maxX, app.frame.maxX + 0.5, what)
    }

    /// The name was in the photo: one tap says where, one says how, and the next photo comes up asking where.
    func testWhereThenHow() {
        let app = go(["-pastDemo"])
        let said = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'is in your photo, and in your calendar'")).firstMatch
        XCTAssertTrue(said.waitForExistence(timeout: 30), "Doesn't say why it offers that place"); sleep(2); shot("one name")
        XCTAssertFalse(app.buttons["Obsessed"].exists, "Asked how before where")
        let name = String(said.label.components(separatedBy: " is in your photo")[0])
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        reach(row, in: app, "The place"); row.tap()
        reach(app.buttons["Obsessed"], in: app, "Obsessed"); shot("how was it")
        XCTAssertEqual(app.switches.firstMatch.value as? String, "0", "The photo would have been added without asking")
        // Changed your mind about where.
        app.buttons["Somewhere else"].firstMatch.tap()
        reach(row, in: app, "The place again"); row.tap()
        reach(app.buttons["Obsessed"], in: app, "Obsessed"); app.buttons["Obsessed"].tap()
        XCTAssertTrue(app.staticTexts["These are the places we found right there."].waitForExistence(timeout: 10), "The next photo didn't come"); sleep(1); shot("three places")
        reach(app.buttons["Skip this one"], in: app, "Skip"); app.buttons["Skip this one"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'so we won'")).firstMatch.waitForExistence(timeout: 10), "It guessed in a crowded place"); sleep(1); shot("too many")
        reach(app.buttons["Find the place"], in: app, "Find the place"); app.buttons["Find the place"].tap()
        let field = app.textFields.firstMatch; XCTAssertTrue(field.waitForExistence(timeout: 10)); sleep(6); shot("find it")
        app.buttons["Close"].firstMatch.tap()
        reach(app.buttons["Skip this one"], in: app, "Skip"); app.buttons["Skip this one"].tap()
        XCTAssertTrue(app.staticTexts["That's all of them."].waitForExistence(timeout: 10)); shot("done")
    }

    /// Everything can be read and tapped at the largest text, and in the longest languages.
    func testLargestTextAndLanguages() {
        var app = go(["-pastDemo"] + largest)
        let row = app.buttons["Somewhere else"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30)); sleep(2); shot("largest top")
        reach(row, in: app, "Somewhere else"); shot("largest bottom"); app.terminate()
        for (language, title) in [("pl", "Z Twoich zdjęć"), ("es", "De tus fotos")] {
            app = go(["-pastDemo"], language)
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 30), "\(language): the title isn't translated"); sleep(3); shot(language)
            app.terminate()
        }
    }

    /// Two photos that say nothing about where they were taken: it says so instead of going quiet.
    func testPhotosWithNoLocation() {
        let app = go(["-pastPhotos"])
        let pick = app.buttons["pastPick"].firstMatch
        reach(pick, in: app, "Pick photos"); sleep(1); shot("start"); pick.tap()
        let photos = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo,' OR identifier == 'PXGGridLayout-Info'"))
        XCTAssertTrue(photos.firstMatch.waitForExistence(timeout: 30), "The photo picker didn't open"); sleep(2)
        photos.element(boundBy: 0).tap()
        app.buttons["Add"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Pick other photos"].waitForExistence(timeout: 60), "It never finished"); shot("left out")
        XCTAssertFalse(app.buttons["Obsessed"].exists)
    }
}
