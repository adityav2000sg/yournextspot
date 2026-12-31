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
    /// Ours, not one on Home behind the sheet.
    private func obsessed(_ app: XCUIApplication) -> XCUIElement { app.buttons.matching(NSPredicate(format: "identifier == 'pastVerdict' AND label == 'Obsessed'")).firstMatch }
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
        XCTAssertFalse(obsessed(app).exists, "Asked how before where")
        let name = String(said.label.components(separatedBy: " is in your photo")[0])
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        reach(row, in: app, "The place"); row.tap()
        reach(obsessed(app), in: app, "Obsessed"); shot("how was it")
        XCTAssertEqual(app.switches.firstMatch.value as? String, "0", "The photo would have been added without asking")
        // Changed your mind about where.
        app.buttons["Somewhere else"].firstMatch.tap()
        reach(row, in: app, "The place again"); row.tap()
        reach(obsessed(app), in: app, "Obsessed"); obsessed(app).tap()
        XCTAssertTrue(app.staticTexts["These are the places we found right there."].waitForExistence(timeout: 10), "The next photo didn't come"); sleep(1); shot("three places")
        reach(app.buttons["pastSkip"].firstMatch, in: app, "Skip"); app.buttons["pastSkip"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'so we won'")).firstMatch.waitForExistence(timeout: 10), "It guessed in a crowded place"); sleep(1); shot("too many")
        reach(app.buttons["Find the place"], in: app, "Find the place"); app.buttons["Find the place"].tap()
        let field = app.textFields.firstMatch; XCTAssertTrue(field.waitForExistence(timeout: 10)); sleep(6); shot("find it")
        app.navigationBars["Where was this?"].buttons["Close"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 10), "The search didn't close")
        reach(app.buttons["pastSkip"].firstMatch, in: app, "Skip"); app.buttons["pastSkip"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["That's all of them."].waitForExistence(timeout: 10)); shot("done")
    }

    /// Swiped away halfway, opened again, answered, taken back, and the app closed: the question is always still there.
    func testNothingIsLostOnTheWay() {
        let stalls = NSTemporaryDirectory() + "stalls.txt"
        // Where the time goes, and whether the app itself was stuck: this one has timed out on GitHub's Macs.
        func step(_ s: String) { print("STREET past \(Date.now.formatted(date: .omitted, time: .standard)) \(s)") }
        addTeardownBlock {
            let log = ((try? String(contentsOfFile: stalls, encoding: .utf8)) ?? "no log").split(separator: "\n")
            step("app stuck \(log.filter { $0.hasPrefix("STUCK") }.count) times")
            for l in log.prefix(260) { print("STREET   " + l.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ").prefix(220)) }
        }
        let app = go(["-pastDemo", "-stallLog", stalls])
        let said = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'is in your photo, and in your calendar'")).firstMatch
        XCTAssertTrue(said.waitForExistence(timeout: 30)); sleep(1)
        step("first question"); let name = String(said.label.components(separatedBy: " is in your photo")[0])
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        reach(row, in: app, "The place"); row.tap()
        XCTAssertTrue(obsessed(app).waitForExistence(timeout: 10))
        let bar = app.navigationBars["From your photos"]
        func away() { bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98))) }
        for n in 1...3 {
            step("swipe \(n)"); away(); step("swiped"); XCTAssertTrue(bar.waitForNonExistence(timeout: 10), "Didn't close, time \(n)")
            let open = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Some are still waiting for your answer'")).firstMatch
            step("closed"); reach(open, in: app, "Your photos"); step("row found"); open.tap(); step("row tapped")
            XCTAssertTrue(said.waitForExistence(timeout: 10), "The question was gone, time \(n)"); sleep(1)
        }
        reach(row, in: app, "The place"); row.tap(); reach(obsessed(app), in: app, "Obsessed"); obsessed(app).tap(); step("rated")
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "A slip of the thumb can't be taken back"); undo.tap(); step("undone")
        XCTAssertTrue(said.waitForExistence(timeout: 10), "Undo didn't bring the question back")
        app.terminate()
        app.launchArguments = app.launchArguments.filter { $0 != "-pastDemo" }; step("closing the app"); app.launch(); step("open again")
        let open = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Some are still waiting for your answer'")).firstMatch
        reach(open, in: app, "Your photos"); open.tap()
        XCTAssertTrue(said.waitForExistence(timeout: 10), "Closing the app lost the question")
    }

    /// Untidy entries in a real calendar: "Burnt Ends 8pm" and a booking in the notes are found. People and dentists aren't.
    func testUntidyCalendar() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9", "-AppleLanguages", "(en)", "-tab", "home", "-calendarCheck"]
        app.launch()
        let phone = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = phone.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Allow Full Access'")).firstMatch
        if allow.waitForExistence(timeout: 40) { allow.tap() }
        sleep(40)
        app.launchArguments = app.launchArguments.filter { $0 != "-calendarCheck" } + ["-calendarList"]
        app.terminate(); app.launch()
        func has(_ word: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", word)).firstMatch }
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 30))
        XCTAssertTrue(has("Burnt Ends").waitForExistence(timeout: 30), "Missed the untidy title"); shot("calendar")
        let zuma = has("Zuma")
        for _ in 0..<4 where !zuma.exists { app.swipeUp() }
        XCTAssertTrue(zuma.exists, "Missed the booking in the notes")
        // At 8 in the evening on the clock, but its title says lunch.
        let lunch = has(", Lunch")
        for _ in 0..<4 where !lunch.exists { app.swipeUp() }
        XCTAssertTrue(lunch.exists, "Lunch isn't labelled Lunch")
        for wrong in ["Wilhelmina", "Grandpa", "Dentist", "Study", "Gym"] {
            // Only what's on this page: the people on Home, behind it, are there too.
            let seen = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", wrong)).allElementsBoundByIndex
            XCTAssertFalse(seen.contains { $0.isHittable }, "\(wrong) isn't a place")
        }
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
        XCTAssertTrue(photos.firstMatch.waitForExistence(timeout: 60), "The photo picker didn't open"); sleep(2)
        photos.element(boundBy: 0).tap()
        app.buttons["Add"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Pick other photos"].waitForExistence(timeout: 60), "It never finished"); shot("left out")
        XCTAssertFalse(obsessed(app).exists)
    }

    /// Real photo files through the real thing: read on the phone, looked up on Apple Maps. A name in the photo is offered, a
    /// mall with no name isn't guessed at, and a photo with no place is counted. The photos are our own, with made-up places in them.
    func testReadsPhotoFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("past-photos")
        try? FileManager.default.removeItem(at: folder); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["named", "crowded", "nowhere"] {
            let from = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "jpg"), name)
            try FileManager.default.copyItem(at: from, to: folder.appendingPathComponent(name + ".jpg"))
        }
        let app = go(["-pastFolder", folder.path])
        let page = folder.appendingPathComponent("chili-check.html")
        for _ in 0..<36 where !FileManager.default.fileExists(atPath: page.path) { sleep(5) }
        let said = try String(contentsOf: page, encoding: .utf8).replacingOccurrences(of: "<img[^>]*>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "<(style|script)>.*?</(style|script)>|<[^>]+>", with: " ", options: .regularExpression)
        XCTAssertTrue(said.contains("3 photos. Left out: 1 with no place or time, 0 with nowhere to eat"), said)
        XCTAssertTrue(app.staticTexts["We read Odette in your photo."].waitForExistence(timeout: 20), said); shot("read from a file")
        reach(app.buttons["pastSkip"].firstMatch, in: app, "Skip"); app.buttons["pastSkip"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'so we won'")).firstMatch.waitForExistence(timeout: 10), "It guessed in a mall: " + said)
    }
}
