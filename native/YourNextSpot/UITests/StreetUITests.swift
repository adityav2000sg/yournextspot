import XCTest

/// Chili's own pins in crowded streets: how many places they reach, and whether the map still moves smoothly with them.
/// Prints a line starting with STREET for each look. Needs the network (the places come from Apple Maps).
final class StreetUITests: XCTestCase {
    private let frames = "/tmp/chili-frames.txt", street = "/tmp/chili-street.txt"

    private func open(_ at: String, _ extra: [String] = []) -> XCUIApplication {
        for f in [frames, street] { try? FileManager.default.removeItem(atPath: f) }
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9", "-tab", "home", "-map", "-mapAt", at,
                               "-frameLog", "-frameLogTo", frames, "-streetLogTo", street] + extra
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
        XCTAssertTrue(app.staticTexts["map.name"].waitForExistence(timeout: 30), "The map never opened")
        return app
    }
    private func seen() -> (pins: Int, places: Int, most: Int, names: [String]) {
        let l = ((try? String(contentsOfFile: street, encoding: .utf8)) ?? "").components(separatedBy: "\n")
        guard l.count >= 3 else { return (0, 0, 0, []) }
        return (Int(l[0]) ?? 0, Int(l[1]) ?? 0, Int(l[2]) ?? 0, Array(l.dropFirst(3)))
    }
    private func say(_ s: String) { print("STREET " + s) }

    /// Every name Apple's own map left out, reachable by zooming alone.
    func testCrowdedStreetsAreAllThere() {
        for (city, at, names) in [("Shibuya", "35.6595,139.7005,0.6", ["Matsuya", "McDonald", "ICHIRAN", "Negishi", "TAMAGO"]),
                                  ("Orchard", "1.3040,103.8320,0.6", ["Chewy Junior", "Canton Paradise", "Taste Paradise", "KOI"]),
                                  ("Istiklal", "41.0345,28.9780,0.6", ["Noveli", "Ayla", "tçü"])] {
            let app = open(at)
            sleep(6); let first = seen()
            sleep(24); let last = seen()
            let hit = names.filter { n in last.names.contains { $0.localizedCaseInsensitiveContains(n) } }
            say("\(city): after 6 s \(first.pins) pins for \(first.places) places; after 30 s \(last.pins) pins for \(last.places), most in one \(last.most); found \(hit)")
            app.terminate()
        }
    }

    /// The same five pans with the pins and without.
    func testTheMapMovesAsWellWithThem() {
        for (what, extra) in [("without", ["-noStreet"]), ("with", []), ("with, straight down", ["-noLean"])] {
            let app = open("35.6595,139.7005,0.6", extra)
            sleep(30)
            try? FileManager.default.removeItem(atPath: frames)
            let map = app.maps.allElementsBoundByIndex.max { $0.frame.height < $1.frame.height } ?? app.maps.firstMatch
            for i in 0..<5 {
                let a = map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: i % 2 == 0 ? 0.65 : 0.4)), b = map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: i % 2 == 0 ? 0.4 : 0.65))
                a.press(forDuration: 0.02, thenDragTo: b, withVelocity: .fast, thenHoldForDuration: 0)
                sleep(2)
            }
            sleep(3)
            for l in ((try? String(contentsOfFile: frames, encoding: .utf8)) ?? "nothing logged").split(separator: "\n") { say("\(what): \(l)") }
            app.terminate()
        }
    }

    /// A numbered pin lists its places by name, and the one picked opens its card.
    func testANumberListsItsPlaces() {
        let app = open("1.3040,103.8320,0.4")
        sleep(25)
        let number = app.buttons.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+ places")).allElementsBoundByIndex.first { $0.isHittable && $0.frame.minY > 200 && $0.frame.maxY < app.frame.height - 120 }
        guard let number else { return XCTFail("No numbered pin on a mall") }
        let title = number.label
        number.tap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 6), "The list didn't open")
        let row = app.scrollViews.buttons.allElementsBoundByIndex.first { $0.isHittable && !$0.label.isEmpty && $0.frame.minY > app.frame.height * 0.55 }
        guard let row else { return XCTFail("Nothing in the list") }
        let name = row.label
        row.tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 8), "No card")
        XCTAssertTrue(app.staticTexts[name].firstMatch.waitForExistence(timeout: 4), "The card isn't \(name)")
    }
}
