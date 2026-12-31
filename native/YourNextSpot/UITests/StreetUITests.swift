import XCTest
import CoreLocation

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
    /// Apple turns the phone away for a while when the test before asked a lot, so give the first pins their time.
    private func pinsCame() { let t = Date(); while seen().pins == 0, Date().timeIntervalSince(t) < 100 { sleep(1) } }
    private func say(_ s: String) { print("STREET " + s) }

    /// Every name Apple's own map left out, reachable by zooming alone.
    func testCrowdedStreetsAreAllThere() {
        for (city, at, names) in [("Shibuya", "35.6595,139.7005,0.35", ["Matsuya", "McDonald", "ICHIRAN", "Negishi", "TAMAGO"]),
                                  ("Orchard", "1.3040,103.8320,0.35", ["Chewy Junior", "Canton Paradise", "Taste Paradise", "KOI"]),
                                  ("Istiklal", "41.0345,28.9780,0.35", ["Noveli", "Ayla", "tçü"])] {
            let app = open(at)
            sleep(6); let first = seen()
            pinsCame(); sleep(24); let last = seen()
            XCTAssertGreaterThan(last.pins, 0, "\(city) has no pins")
            let hit = names.filter { n in last.names.contains { $0.localizedCaseInsensitiveContains(n) } }
            say("\(city): after 6 s \(first.pins) pins for \(first.places) places; after 30 s \(last.pins) pins for \(last.places), most in one \(last.most); found \(hit)")
            app.terminate()
        }
    }

    /// The same five pans with the pins and without.
    func testTheMapMovesAsWellWithThem() { pans("", []) }

    /// And with 500 spots of your own as well (-seedVisits makes a place of every third visit, in six cities).
    func testTheMapMovesAsWellWith500SpotsOfYourOwn() { pans("500 of your own, ", ["-seedVisits", "1500"]) }

    private func pans(_ named: String, _ more: [String]) {
        for (what, extra) in [("without", ["-noStreet"]), ("with", []), ("with, straight down", ["-noLean"])] {
            let app = open("35.6595,139.7005,0.35", extra + more)
            if !extra.contains("-noStreet") { pinsCame() }
            sleep(30)
            if !extra.contains("-noStreet") { XCTAssertGreaterThan(seen().pins, 0, "No pins, so this checked nothing") }
            try? FileManager.default.removeItem(atPath: frames)
            let map = big(app)
            for i in 0..<5 { pan(map, up: i % 2 == 0); sleep(2) }
            sleep(3)
            let log = (try? String(contentsOfFile: frames, encoding: .utf8)) ?? ""
            for l in (log.isEmpty ? "nothing logged" : log).split(separator: "\n") { say("\(named)\(what): \(l)") }
            XCTAssertFalse(log.isEmpty, "No frames were logged")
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

    /// Its list opens again after it's closed, and two quick taps leave nothing stuck over the map.
    func testANumberOpensAgainAfterClosing() {
        let app = open("1.3040,103.8320,0.4")
        sleep(25)
        openCloseOpen(app, top: 200, bottom: 120)
        XCTAssertTrue(app.buttons["Back"].firstMatch.isHittable, "Something is still over the map")
    }

    /// The same on Explore, zoomed in from a neighbourhood until the numbers show.
    func testANumberOpensAgainAfterClosingOnExplore() {
        for f in [frames, street] { try? FileManager.default.removeItem(atPath: f) }
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9", "-tab", "home", "-explore", "-exploreArea", "Orchard", "-streetLogTo", street]
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
        let count = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+ spots, .*")).firstMatch
        XCTAssertTrue(count.waitForExistence(timeout: 40), "Explore never filled")
        // The sheet out of the way.
        let grip = count.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grip.press(forDuration: 0.1, thenDragTo: grip.withOffset(CGVector(dx: 0, dy: 500)))
        sleep(2)
        // In small steps: a big pinch goes past the shops, onto one empty plot.
        for _ in 0..<12 where seen().pins == 0 { big(app).pinch(withScale: 1.6, velocity: 1.6); sleep(4) }
        XCTAssertGreaterThan(seen().pins, 0, "Zoomed all the way in and no pins")
        sleep(20)
        openCloseOpen(app, top: 240, bottom: 200)
        XCTAssertTrue(app.buttons["Close"].firstMatch.isHittable, "Something is still over Explore")
    }

    private func openCloseOpen(_ app: XCUIApplication, top: CGFloat, bottom: CGFloat) {
        let bar = app.navigationBars.matching(NSPredicate(format: "identifier MATCHES %@", places)).firstMatch
        func number(_ why: String) -> XCUIElement? {
            let n = numbers(app, top: top, bottom: bottom).first
            if n == nil { XCTFail("No numbered pin " + why) }
            return n
        }
        func close() {
            bar.buttons["Close"].firstMatch.tap()
            XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "The list won't close")
            sleep(1)
        }
        for turn in ["first", "second", "third"] {
            guard let n = number("for the \(turn) time") else { return }
            n.tap()
            guard bar.waitForExistence(timeout: 6) else { return XCTFail("The list didn't open the \(turn) time") }
            close()
        }
        guard let n = number("to tap twice") else { return }
        n.doubleTap()
        // The second tap can land on the list or on the map: either is fine, a list that won't go or comes back isn't.
        sleep(2)
        if bar.exists { close() }
        sleep(2)
        XCTAssertFalse(bar.exists, "The list came back by itself")
        guard let again = number("after two quick taps") else { return }
        again.tap()
        XCTAssertTrue(bar.waitForExistence(timeout: 6), "The list doesn't open after two quick taps")
        if bar.exists { close() }
    }

    /// The longest list there is, at the largest text size and in Polish: its end can be reached and tapped.
    func testTheEndOfALongListCanBeReached() {
        let huge = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"], polish = ["-AppleLanguages", "(pl)", "-AppleLocale", "pl_PL"]
        for (what, extra) in [("largest text", huge), ("Polish, largest text", polish + huge)] {
            let app = open("1.3040,103.8320,0.4", extra)
            sleep(25)
            func count(_ e: XCUIElement) -> Int { Int(e.label.prefix { $0.isNumber }) ?? 0 }
            guard let number = numbers(app, top: 200, bottom: 120).max(by: { count($0) < count($1) }) else { XCTFail("\(what): no numbered pin"); app.terminate(); continue }
            let title = number.label, all = count(number)
            number.tap()
            guard app.navigationBars[title].waitForExistence(timeout: 6) else { XCTFail("\(what): the list didn't open"); app.terminate(); continue }
            guard let list = app.scrollViews.allElementsBoundByIndex.max(by: { $0.frame.height < $1.frame.height }) else { XCTFail("\(what): no list"); app.terminate(); continue }
            var read = Set<String>(), last = "", same = 0
            func rows() -> [XCUIElement] { list.buttons.allElementsBoundByIndex.filter { !$0.label.isEmpty && $0.isHittable } }
            for _ in 0..<40 where same < 2 {
                let now = rows()
                read.formUnion(now.map(\.label))
                let end = now.max { $0.frame.maxY < $1.frame.maxY }?.label ?? ""
                same = end == last ? same + 1 : 0
                last = end
                if same < 2 { list.swipeUp(velocity: .slow); usleep(500_000) }
            }
            say("\(what): \"\(title)\", \(read.count) different names read")
            // Two branches of one chain share a name, so a few fewer is fine.
            XCTAssertGreaterThanOrEqual(read.count, all * 3 / 4, "\(what): most of the \(all) never came by")
            let end = rows().max { $0.frame.maxY < $1.frame.maxY }
            XCTAssertNotNil(end, "\(what): nothing to tap at the end")
            if let end {
                XCTAssertLessThanOrEqual(end.frame.maxY, app.frame.maxY + 1, "\(what): the last one is cut off")
                end.tap()
                XCTAssertTrue(app.navigationBars[title].waitForNonExistence(timeout: 6), "\(what): the last one can't be picked")
            }
            app.terminate()
        }
    }

    /// Odette is on the demo's hit list, in a building full of places: it keeps a pin of its own, and isn't in anyone's number.
    func testYourOwnSpotKeepsItsPin() {
        let app = open("1.2903,103.8515,0.4")
        pinsCame(); sleep(25)
        XCTAssertGreaterThan(seen().places, 0, "No pins around it, so this checked nothing")
        let mine = app.buttons["Odette"].firstMatch
        XCTAssertTrue(mine.exists && mine.isHittable, "Your spot has no pin")
        XCTAssertFalse(seen().names.contains("Odette"), "It's on the map twice")
        guard mine.exists else { return }
        for n in numbers(app, top: 200, bottom: 120) {
            XCTAssertGreaterThan(hypot(n.frame.midX - mine.frame.midX, n.frame.midY - mine.frame.midY), 20, "\(n.label) sits on your spot")
        }
        mine.tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 8), "No card")
        XCTAssertTrue(app.staticTexts["Odette"].firstMatch.waitForExistence(timeout: 4), "The card isn't your spot's")
    }

    /// The café next to Boss's home, which Apple has only in Arabic and files as a food market.
    func testShaiMakhmakhaIsThere() {
        XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 25.2048, longitude: 55.2546))
        let app = open("25.2053,55.2544,0.4"), its = NSPredicate(format: "label CONTAINS %@", "مخمخة")
        sleep(25)
        XCTAssertTrue(seen().names.contains { $0.contains("مخمخة") }, "Not on the map: \(seen().names)")
        var pin = app.buttons.matching(its).allElementsBoundByIndex.first { $0.isHittable }
        if pin == nil {
            // In somebody's number.
            for n in numbers(app, top: 200, bottom: 120) {
                let title = n.label
                n.tap()
                guard app.navigationBars[title].waitForExistence(timeout: 6) else { continue }
                pin = app.buttons.matching(its).allElementsBoundByIndex.first { $0.isHittable }
                if pin != nil { break }
                app.navigationBars[title].buttons["Close"].firstMatch.tap(); sleep(1)
            }
        }
        if let pin {
            pin.tap()
            XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 8), "No card")
            XCTAssertTrue(app.staticTexts.matching(its).firstMatch.waitForExistence(timeout: 4), "The card isn't the café's")
            app.buttons["Close"].firstMatch.tap(); sleep(1)
        } else { XCTFail("On the map, but nothing to tap") }
        // And typed, standing there.
        nearMe(app)
        app.textFields[searchField].tap(); app.typeText("makhmakha")
        XCTAssertTrue(app.buttons.matching(its).firstMatch.waitForExistence(timeout: 15), "Typing it doesn't find it")
    }

    /// The pins ask Apple a lot, and Apple only answers so much a minute: what you ask for yourself must still come.
    func testSearchStillAnswersAfterPanning() {
        XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 35.6595, longitude: 139.7005))
        let app = open("35.6595,139.7005,0.35"), map = big(app)
        sleep(3)
        for i in 0..<4 { pan(map, up: i % 2 == 0); usleep(400_000) }
        let find = app.buttons["Search for a spot"].firstMatch
        find.tap()
        let field = app.textFields[searchField]
        XCTAssertTrue(field.waitForExistence(timeout: 8), "Search never opened")
        field.tap(); app.typeText("Starbucks")
        // Its branches come as one row that opens, or one each: either way its name is on it.
        let t = Date()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Starbucks")).firstMatch.waitForExistence(timeout: 8), "Typing a name found nothing in 8 s")
        say(String(format: "after 4 pans: a name in %.1f s", Date().timeIntervalSince(t)))
        app.buttons["Clear search"].firstMatch.tap()
        nearMe(app, opened: true)
        app.navigationBars.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Back"].firstMatch.waitForExistence(timeout: 6)); sleep(1)
        app.buttons["Back"].firstMatch.tap()
        let recommend = app.buttons["Find a spot"].firstMatch
        XCTAssertTrue(recommend.waitForExistence(timeout: 8), "Home never came back"); sleep(1)
        recommend.tap()
        let r = Date()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[1-9][0-9]* spots, .*")).firstMatch.waitForExistence(timeout: 8), "Recommend had nothing in 8 s")
        say(String(format: "after 4 pans: Recommend in %.1f s", Date().timeIntervalSince(r)))
    }

    /// Search's own "Near me", with somewhere to eat a walk away in 8 seconds.
    private func nearMe(_ app: XCUIApplication, opened: Bool = false) {
        if !opened { app.buttons["Search for a spot"].firstMatch.tap() }
        let near = app.buttons["Near me"].firstMatch
        XCTAssertTrue(near.waitForExistence(timeout: 8), "Search never opened")
        near.tap()
        // Asked once on a new simulator.
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow While Using App"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        let t = Date()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label MATCHES %@", ".*[0-9]+ m(,.*)?")).firstMatch.waitForExistence(timeout: 8), "Near me had nothing in 8 s")
        say(String(format: "near me in %.1f s", Date().timeIntervalSince(t)))
    }

    /// From a city out, only your own pins: opened there, and zoomed out from a crowded street.
    func testNoPinsFromFarAway() {
        for (what, at) in [("Singapore", "1.3300,103.8300,40"), ("Tokyo", "35.6595,139.7005,40"), ("Seoul", "37.5636,126.9826,40"), ("Japan", "36.5,138.0,1500")] {
            let app = open(at)
            sleep(6)
            XCTAssertEqual(seen().pins, 0, "\(what) has street pins")
            XCTAssertEqual(numbers(app, top: 0, bottom: 0).count, 0, "\(what) has numbered street pins")
            app.terminate()
        }
        let app = open("35.6595,139.7005,0.35")
        pinsCame(); sleep(3)
        XCTAssertGreaterThan(seen().pins, 0, "No pins up close, so this checked nothing")
        for _ in 0..<6 { big(app).twoFingerTap(); sleep(1) }
        sleep(4)
        XCTAssertEqual(numbers(app, top: 0, bottom: 0).count, 0, "The street's pins stayed after zooming out")
    }

    // MARK: Steps

    private let places = "[0-9]+ (places|miejsc[aeo]?)", searchField = "A spot, a city, or a dish you had"
    /// The map on top: Home keeps its own underneath.
    private func big(_ app: XCUIApplication) -> XCUIElement { app.maps.allElementsBoundByIndex.max { $0.frame.height < $1.frame.height } ?? app.maps.firstMatch }
    private func pan(_ map: XCUIElement, up: Bool) {
        let a = map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.65 : 0.4)), b = map.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.4 : 0.65))
        a.press(forDuration: 0.02, thenDragTo: b, withVelocity: .fast, thenHoldForDuration: 0)
    }
    /// The numbered pins that can be tapped, clear of what lies over the map's top and bottom.
    private func numbers(_ app: XCUIApplication, top: CGFloat, bottom: CGFloat) -> [XCUIElement] {
        app.buttons.matching(NSPredicate(format: "label MATCHES %@", places)).allElementsBoundByIndex
            .filter { $0.isHittable && $0.frame.minY > top && $0.frame.maxY < app.frame.height - bottom }
    }
}
