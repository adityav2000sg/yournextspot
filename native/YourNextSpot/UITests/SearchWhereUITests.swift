import XCTest

/// A place found by the mall, landmark or area it's in, the way people type it. Searching asks the real Apple Maps.
final class SearchWhereUITests: XCTestCase {
    private let dubai = (25.2048, 55.2708)

    private func search(_ q: String, from c: (Double, Double)) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-city", "singapore", "-searchAt", "\(c.0),\(c.1)", "-onboarded", "YES", "-whatsnew.seen", "9", "-AppleLanguages", "(en)", "-AppleLocale", "en_AE", "-search"]
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20)); field.tap(); field.typeText(q)
        return app
    }
    private func any(_ app: XCUIApplication, _ words: [String]) -> XCUIElement {
        app.descendants(matching: .any).matching(NSCompoundPredicate(andPredicateWithSubpredicates: words.map { NSPredicate(format: "label CONTAINS[c] %@", $0) })).firstMatch
    }
    private func said(_ app: XCUIApplication) -> String {
        app.staticTexts.allElementsBoundByIndex.prefix(24).map(\.label).joined(separator: " | ")
    }

    /// Typed as people type it. The heading says the mall, and the row under it is that branch.
    func testTheOneInTheMall() {
        var wrong: [String] = []
        for q in ["Nala, Mall of Emirates", "nala mall of the emirates", "Nala near MOE"] {
            let app = search(q, from: dubai)
            let heading = any(app, ["In Mall of the Emirates"]), found = heading.waitForExistence(timeout: 40)
            let row = any(app, ["NALA", "Mall of the Emirates", "Al Barsha"])
            if !found || !row.waitForExistence(timeout: 5) { wrong.append("\(q): \(said(app))") }
            shot("where " + q); app.terminate()
        }
        XCTAssertEqual(wrong, [], "Not found in the mall")
    }

    /// The name alone: every branch, and the mall's one says so.
    func testBranchesSayWhichIsWhich() {
        let app = search("Nala", from: dubai)
        let group = any(app, ["spots in Dubai"])
        XCTAssertTrue(group.waitForExistence(timeout: 40), said(app)); sleep(6); group.tap()
        XCTAssertTrue(any(app, ["NALA", "Mall of the Emirates"]).waitForExistence(timeout: 20), said(app))
        XCTAssertTrue(any(app, ["Nala", "Al Quoz"]).exists, said(app)); XCTAssertFalse(any(app, ["Australia, Dubai"]).exists); shot("where branches")
    }

    /// Landmarks, malls and areas in other cities.
    func testLandmarks() {
        headings([("coffee near Burj Khalifa", dubai, "Near Burj Khalifa"), ("Dishoom near Kings Cross", (51.5136, -0.1300), "Near King"),
                  ("Blue Bottle near Shibuya Station", (35.6762, 139.7400), "Shibuya Station")])
    }
    func testMallsElsewhere() {
        headings([("Shake Shack Grand Central", (40.7306, -73.9866), "Grand Central"), ("Starbucks Palladium", (19.0600, 72.8300), "Palladium"),
                  ("din tai fung ion orchard", (1.2850, 103.8500), "In ION Orchard"), ("din tai fung paragon", (1.2850, 103.8500), "In Paragon")])
    }

    private func headings(_ all: [(String, (Double, Double), String)]) {
        var wrong: [String] = []
        for (q, at, want) in all {
            let app = search(q, from: at)
            let starts = ["In ", "Near ", "Closest to "].filter { !["In", "Near"].contains(want.components(separatedBy: " ")[0]) || want.hasPrefix($0) }
            let word = want.components(separatedBy: " ").last!
            let heads = starts.map { NSPredicate(format: "label BEGINSWITH[c] %@ AND label CONTAINS[c] %@", $0, word) }
            let head = app.staticTexts.matching(NSCompoundPredicate(orPredicateWithSubpredicates: heads)).firstMatch
            if !head.waitForExistence(timeout: 40) || (q.hasPrefix("coffee") && !any(app, ["from Burj Khalifa"]).waitForExistence(timeout: 5)) { wrong.append("\(q): \(said(app))") }
            shot("where " + q); app.terminate()
        }
        XCTAssertEqual(wrong, [], "Not found by what's around it")
    }

    /// A plain name still works, and a city isn't taken for a landmark.
    func testPlainNamesStayPlain() {
        let app = search("Lune Lounge Dubai", from: dubai)
        XCTAssertTrue(any(app, ["Lune Lounge", "Al Wasl"]).waitForExistence(timeout: 40), said(app))
        XCTAssertFalse(any(app, ["Near Dubai"]).exists)
    }

    private func shot(_ name: String) {
        guard let out = ProcessInfo.processInfo.environment["LOG_OUT"] else { return }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }
}
