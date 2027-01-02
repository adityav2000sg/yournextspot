import XCTest

/// Boss's small fixes of 30 December: menu colours read off the screen pixel by pixel, areas as rows, the year's video seen first,
/// a box on Ask, no switch for a finish, and Home saying where its map is.
/// Demo data, so it needs no server. No picture leaves the test.
final class SmallFixesUITests: XCTestCase {
    private var app: XCUIApplication!
    private func open(_ args: [String]) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9"] + args
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
    }

    /// The month's alert opens the visit it names, and November's opens the picking.
    func testAlertsOpenWhatTheyName() {
        open(["-pushBest"])
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Cicheti'")).firstMatch.waitForExistence(timeout: 25), "Not the place")
        XCTAssertTrue(app.buttons["Edit"].firstMatch.waitForExistence(timeout: 10) || app.buttons["Edit visit"].firstMatch.exists, "Not the visit itself")
        app.terminate()
        open(["-final", "-finalYear", "\(Calendar.current.component(.year, from: .now) - 1)", "-pushTopFive"])
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'head to head'")).firstMatch.waitForExistence(timeout: 25), "Not the top five")
        XCTAssertFalse(app.tabBars.buttons["Passport"].isHittable, "Still on Passport")
    }

    /// One name for it, on the button and on the page.
    func testPickWithFriendsSaysSo() {
        open(["-showdown", "start"])
        XCTAssertTrue(app.staticTexts["Pick with friends"].firstMatch.waitForExistence(timeout: 25))
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'showdown'")).firstMatch.exists)
    }

    /// The whole table's bill with no total: Log it asks, and either way is a tap.
    func testABillWithNoTotalIsAskedAbout() {
        open(["-place", "cicheti", "-log"])
        let save = app.buttons["Log it"], v = app.descendants(matching: .any)["Verdict"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 25)); XCTAssertTrue(v.waitForExistence(timeout: 5))
        v.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.76)).tap(); sleep(1)
        let table = app.buttons["Whole table"].firstMatch
        for _ in 0..<10 where !(table.exists && table.isHittable) { app.swipeUp(velocity: .slow) }
        table.tap(); sleep(1); save.tap()
        XCTAssertTrue(app.buttons["Add the total"].waitForExistence(timeout: 5), "Saved without a word")
        app.buttons["Add the total"].tap(); sleep(1)
        XCTAssertTrue(app.textFields["cost"].isHittable, "Not taken to the total")
        save.tap(); let without = app.buttons["Log it without the bill"]; XCTAssertTrue(without.waitForExistence(timeout: 5)); without.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 15), "Not logged")
    }

    /// The number pad has a bar of its own: Done closes it, pulling it down does too, and the form stays.
    func testTheNumberPadClosesBothWays() {
        open(["-place", "cicheti", "-log"])
        XCTAssertTrue(app.buttons["Log it"].waitForExistence(timeout: 25))
        let cost = app.textFields["cost"], keys = app.keyboards.firstMatch, done = app.buttons["Done"]
        for _ in 0..<10 where !(cost.exists && cost.isHittable) { app.swipeUp(velocity: .slow) }
        cost.tap(); XCTAssertTrue(keys.waitForExistence(timeout: 8), "No number pad"); cost.typeText("112"); sleep(1); shot("number pad")
        XCTAssertTrue(done.isHittable, "No Done over the keys"); XCTAssertLessThanOrEqual(cost.frame.maxY, done.frame.minY, "The bar covers the number")
        done.tap(); XCTAssertTrue(keys.waitForNonExistence(timeout: 5), "Done leaves it up")
        XCTAssertTrue(app.buttons["Log it"].waitForExistence(timeout: 5), "Log it didn't come back")
        cost.tap(); XCTAssertTrue(keys.waitForExistence(timeout: 8)); sleep(1)
        let handle = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.midX, dy: done.frame.minY + 4))
        handle.press(forDuration: 0.05, thenDragTo: handle.withOffset(CGVector(dx: 0, dy: 160)))
        XCTAssertTrue(keys.waitForNonExistence(timeout: 5), "Pulling it down leaves it up")
        XCTAssertTrue(cost.exists, "The form went with it"); XCTAssertEqual(cost.value as? String, "112")
    }

    /// A place's name goes into the bar as it scrolls up, and comes out of it again.
    func testTheNameGoesIntoTheBar() {
        open(["-place", "cicheti"])
        XCTAssertTrue(app.buttons["Directions"].waitForExistence(timeout: 25)); sleep(1)
        let bar = app.navigationBars.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Cicheti'")).firstMatch
        XCTAssertFalse(bar.exists, "In the bar before anything moved")
        app.swipeUp(velocity: .slow); app.swipeUp(velocity: .slow)
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "Not in the bar")
        for _ in 0..<4 { app.swipeDown(velocity: .slow) }
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "Still in the bar at the top")
    }

    /// The menu that comes when you hold a visit on a place's page.
    func testAVisitsMenu() {
        open(["-place"])
        let more = app.buttons["place.visit"].firstMatch
        XCTAssertTrue(app.buttons["Directions"].waitForExistence(timeout: 25))
        for _ in 0..<10 where !(more.exists && more.frame.maxY < app.frame.height - 130) { app.swipeUp(velocity: .slow) }
        sleep(1); more.press(forDuration: 1.2)
        plain("Edit this visit"); red("Delete this visit")
    }

    /// The menu that comes when you hold a row.
    func testAHeldRow() {
        open(["-dayTwo", "-hitlist"])
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Odette'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 25)); row.press(forDuration: 1.2)
        plain("Add to another list"); red("Remove from Hit list")
    }

    /// A friend's "…" menu, in light and in dark: red only for what blocks.
    func testRedIsOnlyForDeleting() {
        defer { XCUIDevice.shared.appearance = .light }
        for look in [XCUIDevice.Appearance.light, .dark] {
            XCUIDevice.shared.appearance = look
            open(["-tab", "friends", "-friend", "f-priya"])
            let more = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'More for'")).firstMatch
            XCTAssertTrue(more.waitForExistence(timeout: 30)); sleep(2); more.tap()
            plain("Report"); red("Block"); app.terminate()
        }
    }

    func testAnAreaOpensYourSpotsThere() {
        open(["-tab", "passport"])
        let rows = app.buttons.matching(identifier: "area.row"), first = rows.firstMatch
        XCTAssertTrue(app.buttons["Settings"].firstMatch.waitForExistence(timeout: 30)); sleep(2)
        for _ in 0..<20 where !(first.exists && first.frame.midY < app.frame.height * 0.7) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(first.exists, "No areas on Passport"); sleep(1)
        XCTAssertLessThanOrEqual(rows.count, 5)
        XCTAssertGreaterThan(first.frame.width, app.frame.width * 0.8, "Not a full row: \(first.frame)")
        XCTAssertGreaterThanOrEqual(first.frame.height, 44)
        XCTAssertTrue(first.label.contains("visit"), "Doesn't say how often: \(first.label)")
        let name = first.label.components(separatedBy: ",")[0]
        first.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(first.waitForNonExistence(timeout: 8), "\(name) didn't open")
    }

    func testTheVideoIsSeenFirst() {
        open(["-tab", "passport", "-yourYears"])
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'My year on the map'")).firstMatch
        XCTAssertTrue(app.staticTexts["Your years"].firstMatch.waitForExistence(timeout: 30)); sleep(2)
        for _ in 0..<30 where !(row.exists && row.frame.midY < app.frame.height * 0.75) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(row.exists, "No way to the video on Your years"); sleep(1); row.tap()
        let share = app.buttons["Share video"].firstMatch, sheet = app.otherElements["ActivityListView"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 10), "The page didn't open"); XCTAssertFalse(share.isEnabled, "Nothing to share yet")
        let before = share.frame
        XCTAssertTrue(app.staticTexts["Your video is ready"].waitForExistence(timeout: 300), "Never finished"); sleep(3)
        XCTAssertFalse(sheet.exists, "It went straight to sharing")
        XCTAssertTrue(share.isEnabled && share.isHittable); XCTAssertEqual(share.frame.minY, before.minY, accuracy: 2, "The page jumped")
        XCTAssertLessThanOrEqual(share.frame.maxY, app.frame.maxY - 8, "The button runs off the bottom")
        share.tap(); XCTAssertTrue(sheet.waitForExistence(timeout: 20), "Nothing to share with")
    }

    /// Ask has a box to type in, as wide as the page, with its button in it. Its words change nothing's place.
    func testAskHasABox() {
        open(["-tab", "ask"])
        let field = app.descendants(matching: .any)["ask.field"].firstMatch, send = app.buttons["ask.send"]
        XCTAssertTrue(field.waitForExistence(timeout: 30)); sleep(3)
        XCTAssertEqual(field.label, "Ask Chili a question")
        XCTAssertGreaterThan(field.frame.width, app.frame.width * 0.6)
        field.tap(); XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8), "No keyboard")
        XCTAssertLessThanOrEqual(field.frame.maxY, app.keyboards.firstMatch.frame.minY + 1, "The keyboard covers it")
        app.typeText("Best coffee"); XCTAssertEqual(field.value as? String, "Best coffee")
        XCTAssertTrue(send.waitForExistence(timeout: 4) && send.isEnabled && send.isHittable, "Nothing to send it with")
        XCTAssertGreaterThanOrEqual(send.frame.minX, field.frame.maxX, "The words run under the button"); XCTAssertLessThan(send.frame.maxX, app.frame.width - 8)
        // A long question makes the box taller, over the keyboard, and Return still sends it.
        let line = field.frame.height
        app.typeText(" and a slice of cake near the office, somewhere quiet enough to read for an hour with a friend, please"); sleep(1)
        XCTAssertGreaterThan(field.frame.height, line * 2.5, "The box didn't grow"); XCTAssertLessThan(field.frame.height, line * 5)
        XCTAssertLessThanOrEqual(field.frame.maxY, app.keyboards.firstMatch.frame.minY + 1, "The keyboard covers it"); XCTAssertTrue(send.isHittable)
        app.typeText("\n"); sleep(2)
        XCTAssertFalse((field.value as? String ?? "").contains("coffee"), "Return didn't send it")
    }

    /// The first of the month, and nobody has logged: no empty column beside the names, and a line that says why.
    func testNobodyRankedYet() {
        open(["-tab", "friends", "-boardEmpty"])
        let line = app.staticTexts["Nobody is ranked yet this month. Log somewhere new and you're first."].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 20), "Nothing says why there's no order"); sleep(1); shot("nobody-ranked")
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Priya' AND NOT identifier BEGINSWITH 'chats'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8)); XCTAssertFalse(row.label.contains("0 "), row.label)
        XCTAssertLessThan(abs(row.frame.minX - line.frame.minX), 24, "The names stand in from the page's edge")
    }

    /// One button for how far, what cuisine and what price, and it says what's set.
    func testOneDoorToTheFilters() {
        open(["-explore"])
        let door = app.buttons["explore.filters"]
        XCTAssertTrue(door.waitForExistence(timeout: 30)); XCTAssertEqual(door.label, "Filters"); sleep(2); shot("find-a-spot"); door.tap()
        let price = app.buttons["Up to $$"].firstMatch
        XCTAssertTrue(app.buttons["Show spots"].waitForExistence(timeout: 8)); let show = app.buttons["Show spots"]
        for _ in 0..<6 where !(price.isHittable && price.frame.maxY < show.frame.minY) { app.swipeUp(velocity: .slow) }
        price.tap(); show.tap(); sleep(1)
        XCTAssertEqual(door.label, "Up to $$"); shot("find-a-spot-set")
    }

    /// No switch for a card's finish on Friends: the way to it opens every finish.
    func testNoSwitchForTheFinish() {
        open(["-tab", "friends", "-invited", "10"])
        let title = app.staticTexts["Scoville finish"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 30)); sleep(3)
        for _ in 0..<12 where !(title.isHittable && title.frame.maxY < app.frame.height - 140) { app.swipeUp(velocity: .slow) }
        XCTAssertEqual(app.switches.count, 0, "There's still a switch")
        let ways = app.buttons.matching(identifier: "See it"); XCTAssertEqual(ways.count, 2)
        ways.element(boundBy: 1).tap(); XCTAssertTrue(app.staticTexts["Choose how your card looks"].waitForExistence(timeout: 8), "The finishes didn't open")
    }

    /// Home says what its map shows, over the search bar, and the page under it still clears the tab bar.
    func testHomeSaysWhere() {
        open(["-tab", "home"])
        let name = app.staticTexts["home.place"], search = app.buttons["Search and add"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 30)); sleep(5); print("HOME \(name.label)")
        XCTAssertTrue(name.label.contains("Singapore"), "It says \(name.label)")
        XCTAssertLessThanOrEqual(name.frame.maxY, search.frame.minY + 1, "The heading touches the bar"); XCTAssertGreaterThanOrEqual(name.frame.minY, 18); XCTAssertLessThan(name.frame.minX, 48)
        // Words and not a button, on the same left edge as the search bar and the filters, and the same gap apart.
        let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'All '")).firstMatch
        XCTAssertEqual(name.frame.minX, search.frame.minX, accuracy: 1.5); XCTAssertEqual(all.frame.minX, search.frame.minX, accuracy: 1.5); XCTAssertFalse(app.buttons["home.place"].exists)
        // As drawn: the heading's font keeps 6 points free under its letters, and a filter is 34 high inside its 44 to touch.
        let over = search.frame.minY - name.frame.maxY + 6, under = all.frame.minY + max(0, all.frame.height - 34) / 2 - search.frame.maxY
        print("GAPS \(over) and \(under)")
        XCTAssertEqual(over, under, accuracy: 2)
        XCTAssertLessThan(app.buttons["Log it"].firstMatch.frame.maxY, app.tabBars.firstMatch.frame.minY + 1, "Log it is behind the tab bar")
    }

    /// In a city of yours, Home opens on the streets around you: your nearest spots are in the clear part of the map, under the
    /// filters and over the page, and not a city's worth of them.
    func testHomeOpensAroundYou() {
        open(["-tab", "home", "-hereAt", "1.3048,103.8318"])
        let pins = app.buttons.matching(NSPredicate(format: "identifier == 'pin' OR identifier == 'crowd'")), log = app.buttons["Log it"].firstMatch
        XCTAssertTrue(pins.firstMatch.waitForExistence(timeout: 30)); sleep(5)
        let chips = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'All '")).firstMatch
        let clear = pins.allElementsBoundByIndex.map(\.frame).filter { $0.midY > chips.frame.maxY && $0.maxY < log.frame.minY && $0.midX > 0 && $0.midX < app.frame.width }
        print("AROUND \(app.staticTexts["home.place"].label): \(clear.count) of \(pins.count) in the clear")
        XCTAssertGreaterThanOrEqual(clear.count, 1, "No spot in the clear part of the map")
        // Close enough in to be a neighbourhood: "Orchard, Singapore".
        XCTAssertTrue(app.staticTexts["home.place"].label.hasSuffix(", Singapore"), "It says \(app.staticTexts["home.place"].label)")
        // At home, 12 km from the nearest spot: still the neighbourhood, never the street or the whole island.
        app.terminate(); open(["-tab", "home", "-hereAt", "1.3450,103.9330"])
        let home = app.staticTexts["home.place"]
        XCTAssertTrue(home.waitForExistence(timeout: 30))
        // The names on the way there are never seen: one, or two when the phone took more than two seconds to find out.
        var seen: [String] = []
        for _ in 0..<12 { let l = home.exists ? home.label : ""; if !l.isEmpty, seen.last != l { seen.append(l) }; usleep(250_000) }
        print("OPENS \(seen)"); XCTAssertLessThanOrEqual(seen.count, 2, "\(seen)")
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Tampines, Singapore"), object: home)], timeout: 15)
        XCTAssertEqual(home.label, "Tampines, Singapore")
    }

    /// Trips with nothing planned: a place to say where, and no list of cities they've eaten in.
    func testTripsWithNothingPlanned() {
        open(["-tab", "trips"])
        XCTAssertTrue(app.descendants(matching: .any)["tripSentence"].firstMatch.waitForExistence(timeout: 30))
        XCTAssertFalse(app.descendants(matching: .any)["trips.next"].firstMatch.exists)
        for _ in 0..<3 { app.swipeUp(velocity: .slow) }
        XCTAssertFalse(app.staticTexts["Your cities"].exists)
    }
    /// With one trip: where they're eating on its first day, and each opens.
    func testTripsWithOnePlanned() {
        open(["-tab", "trips", "-tripsMade", "one"])
        XCTAssertTrue(app.descendants(matching: .any)["trips.next"].firstMatch.waitForExistence(timeout: 30))
        let ahead = app.descendants(matching: .any)["trips.ahead"].firstMatch, first = ahead.buttons.firstMatch
        for _ in 0..<8 where !(first.exists && first.frame.maxY < app.frame.height - 130) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(first.exists, "The first day isn't there"); XCTAssertGreaterThanOrEqual(first.frame.height, 44)
        XCTAssertFalse(app.staticTexts["Your cities"].exists)
        first.tap(); XCTAssertTrue(first.waitForNonExistence(timeout: 8), "It didn't open")
    }

    private typealias Ink = (r: Double, g: Double, b: Double)
    private func plain(_ name: String) {
        let (icon, word) = inks(name)
        XCTAssertLessThan(apart(icon, word), 0.2, "\(name): the icon is \(icon), the word \(word)")
        XCTAssertLessThan(max(icon.r, icon.g, icon.b) - min(icon.r, icon.g, icon.b), 0.2, "\(name): the icon has a colour, \(icon)")
    }
    private func red(_ name: String) {
        let (icon, word) = inks(name)
        XCTAssertLessThan(apart(icon, word), 0.12, "\(name): the icon is \(icon), the word \(word)")
        for i in [icon, word] { XCTAssertGreaterThan(i.r - max(i.g, i.b), 0.35, "\(name) isn't red: \(i)") }
    }
    private func apart(_ a: Ink, _ b: Ink) -> Double { ((a.r - b.r) * (a.r - b.r) + (a.g - b.g) * (a.g - b.g) + (a.b - b.b) * (a.b - b.b)).squareRoot() }

    /// The colour of a menu row's icon and of its word: the few pixels furthest from the row's own ground, on each side.
    private func inks(_ name: String) -> (Ink, Ink) {
        let e = app.buttons[name].firstMatch
        XCTAssertTrue(e.waitForExistence(timeout: 8), "No \(name) in the menu"); sleep(2)
        // The icon has the first 50 points to itself, the words start after it.
        let found = (ink(of: e, 6, 50), ink(of: e, 50, Double(e.frame.width) - 12))
        print("MENU \(name): icon \(found.0), word \(found.1)")
        return found
    }
    /// The colour of what's drawn on a view between two points across it.
    private func ink(of e: XCUIElement, _ from: Double = 4, _ to: Double? = nil) -> Ink {
        let shot = e.screenshot().image, cg = shot.cgImage!, w = cg.width, h = cg.height, scale = Double(w) / e.frame.width
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        func at(_ x: Int, _ y: Int) -> Ink { let i = (y * w + x) * 4; return (Double(px[i]) / 255, Double(px[i + 1]) / 255, Double(px[i + 2]) / 255) }
        func read(_ xs: Range<Int>) -> Ink {   // the middle of the pixels furthest from the ground
            var all: [Ink] = []
            for y in (h / 5)..<(h * 4 / 5) { for x in xs { all.append(at(x, y)) } }
            func middle(_ v: [Double]) -> Double { v.sorted()[v.count / 2] }
            let ground: Ink = (middle(all.map(\.r)), middle(all.map(\.g)), middle(all.map(\.b)))
            let far = all.sorted { apart($0, ground) > apart($1, ground) }.prefix(max(6, all.count / 200))
            return (middle(far.map(\.r)), middle(far.map(\.g)), middle(far.map(\.b)))
        }
        return read(Int(from * scale)..<Int((to ?? Double(e.frame.width) - 4) * scale))
    }

    private func shot(_ name: String) {
        guard let out = ProcessInfo.processInfo.environment["LOG_OUT"] else { return }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }
}
