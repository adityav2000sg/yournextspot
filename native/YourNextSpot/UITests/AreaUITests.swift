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
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 7) + "Dishoom")
        XCTAssertTrue(any(app, "Dishoom").waitForExistence(timeout: 10))
        XCTAssertTrue(any(app, "Shoreditch").waitForExistence(timeout: 10)); XCTAssertFalse(any(app, "Hackney").exists)
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 7) + "Naked")
        XCTAssertTrue(any(app, "Naked for Satan").waitForExistence(timeout: 10)); XCTAssertFalse(any(app, "Nicholls Ward").exists)
        // Looked up on Apple Maps, one a second, after the others.
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5) + "Kam's")
        XCTAssertTrue(any(app, "Roast Goose").waitForExistence(timeout: 10))
        XCTAssertTrue(any(app, "Wan Chai").waitForExistence(timeout: 90), "Still the building"); XCTAssertFalse(any(app, "Po Wah").exists)
        shot("area-saved")
    }

    /// It said Hackney.
    func testLondonHasNeighbourhoods() {
        let app = go(["-search"])
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20)); field.tap(); field.typeText("Brat Restaurant Redchurch Street London")
        XCTAssertTrue(any(app, "Brat", "Shoreditch").waitForExistence(timeout: 30), "Brat isn't in Shoreditch"); shot("area-london")
    }

    /// It said "Nicholls Ward".
    func testMelbourneHasNoWards() {
        let app = go(["-search"])
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20)); field.tap(); field.typeText("Naked for Satan Melbourne")
        let found = any(app, "Naked for Satan", "Fitzroy").waitForExistence(timeout: 30); shot("area-melbourne")
        let said = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Naked'")).allElementsBoundByIndex.prefix(8).map(\.label)
        XCTAssertTrue(found, "Naked for Satan isn't in Fitzroy: \(said)")
        XCTAssertFalse(any(app, " Ward").exists)
    }

    /// The name over the map, close in.
    func testTheMapSaysTheNeighbourhood() {
        var said: [String] = []
        for (at, want) in [("25.2028826,55.2505697,3", "Al Wasl, Dubai"), ("51.5245995,-0.0770893,3", "Shoreditch, London"), ("40.8128,-73.9446,3", "Harlem, New York"),
                           ("22.2777,114.1753,3", "Wan Chai, Hong Kong"), ("-37.7985,144.9780,3", "Fitzroy, Melbourne"),
                           // It said "12th Arr.", a block of shops and a block of Shibuya.
                           ("48.8528,2.3600,2", "4th Arr., Paris"), ("-33.8850,151.2110,3", "Surry Hills, Sydney"), ("35.6595,139.7005,3", "Shibuya, Tokyo"), ("47.4980,19.0650,3", "District VII, Budapest"),
                           // Never the street, and a village by its own name.
                           ("1.3450,103.9330,2", "Tampines, Singapore"), ("51.7590,-1.8330,3", "Bibury")] {
            let app = go(["-tab", "home", "-map", "-mapAt", at])
            let name = app.staticTexts["map.name"]
            XCTAssertTrue(name.waitForExistence(timeout: 30), "The full map never opened")
            _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", want), object: name)], timeout: 15)
            shot("area-map " + want); if !name.label.contains(want) || name.label.contains(" Ward") { said.append("\(want): \(name.label)") }
            app.terminate()
        }
        XCTAssertEqual(said, [], "The map says something else")
    }

    /// The card over another app, which names places by itself.
    func testTheShareCardSaysTheNeighbourhood() {
        var said: [String] = []
        for (typed, name, want) in [("Lune Lounge Dubai", "Lune Lounge", "Al Wasl"), ("Brat Restaurant Redchurch Street London", "Brat", "Shoreditch"), ("Naked for Satan Melbourne", "Naked for Satan", "Fitzroy")] {
            let app = go(["-shareCard", "ask"])
            ShareSheet.openChili(app)
            let box = app.textFields["share.name"].firstMatch
            XCTAssertTrue(box.waitForExistence(timeout: 30)); sleep(1); box.tap(); box.typeText(typed)
            let hit = app.buttons.matching(identifier: "share.place").matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
            let found = hit.waitForExistence(timeout: 25); shot("area-card " + name)
            if !found || !hit.label.contains(want) || hit.label.contains(" Ward") { said.append("\(name): \(found ? hit.label : "not found")") }
            app.terminate()
        }
        XCTAssertEqual(said, [], "The card says something else")
    }

    private func shot(_ name: String) {
        guard let out = ProcessInfo.processInfo.environment["LOG_OUT"] else { return }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }
}
