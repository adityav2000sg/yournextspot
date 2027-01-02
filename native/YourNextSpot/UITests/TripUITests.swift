import XCTest
import StoreKitTest

/// Trips that build themselves, on a Chili server running on this Mac and a made-up calendar. Never the real server.
final class TripUITests: XCTestCase {
    private var app: XCUIApplication!
    private static let api = ProcessInfo.processInfo.environment["CHILI_API"] ?? "http://localhost:8099"
    private struct Someone { let id: String, token: String }
    private var me: Someone!
    private var myName = ""

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard ["localhost", "127.0.0.1"].contains(URL(string: Self.api)?.host() ?? ""), raw("GET", "/config", nil).0 != 0 else { throw XCTSkip("No Chili server on this Mac") }
        let tag = String((0..<6).map { _ in "abcdefghijklmnopqrstuvwxyz".randomElement()! })
        myName = "Tess " + tag; me = signIn(myName)
        let pal = signIn("Gio " + tag)
        _ = raw("POST", "/friends/\(pal.id)/request", me, [:]); _ = raw("POST", "/friends/\(me.id)/accept", pal, [:])
        for (i, c) in ["Singapore", "Singapore", "Dubai"].enumerated() { log(me, "Trattoria \(i)", "restaurant", "Italian", c, c == "Dubai" ? "AE" : "SG", c == "Dubai" ? 25.19 : 1.28 + Double(i) / 100, c == "Dubai" ? 55.27 : 103.84, dish: "Tiramisu") }
        for (n, k, la, lo) in [("Trattoria Trippa", "restaurant", 45.4522, 9.2036), ("Ratanà", "restaurant", 45.4853, 9.1926), ("Pavé", "coffee", 45.4801, 9.2050), ("Orsonero Coffee", "coffee", 45.4790, 9.2046), ("Bar Basso", "bar", 45.4790, 9.2217), ("Luini", "restaurant", 45.4658, 9.1915)] {
            log(pal, n, k, "Italian", "Milan", "IT", la, lo, dish: n == "Ratanà" ? "Tiramisu" : nil)
        }
        for (n, k, la, lo) in [("Roscioli", "restaurant", 41.8941, 12.4740), ("Armando al Pantheon", "restaurant", 41.8991, 12.4763), ("Sant'Eustachio Il Caffè", "coffee", 41.8983, 12.4754), ("Faro", "coffee", 41.9092, 12.4977), ("Trapizzino", "restaurant", 41.8790, 12.4757), ("Da Enzo al 29", "restaurant", 41.8883, 12.4778)] {
            log(pal, n, k, "Italian", "Rome", "IT", la, lo)
        }
        app = XCUIApplication()
    }

    // MARK: With a calendar

    /// Boss's trip: into Milan, a hotel there, home from Rome. The nights between are asked about, never filled in.
    func testAGapIsAskedAbout() {
        open("gap", "I'm going to Italy next week. Make me a food trip.", dated: false)
        let q = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Where are you'")).firstMatch
        XCTAssertTrue(q.waitForExistence(timeout: 25)); shot("t3 where are you")
        XCTAssertFalse(app.buttons["Florence"].isSelected)
        row("Rome").tap()
        XCTAssertTrue(app.staticTexts["Here's your trip."].waitForExistence(timeout: 10)); shot("t4 understood")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Florence'")).firstMatch.exists)
        build(cities: "Milan and Rome")
        // A free person's trip is whole: no day is shut, and nothing on it sells Pro.
        for i in 0..<8 { app.swipeUp(); if i % 3 == 0 { shot("t8 days \(i)") } }
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS 'with Chili Pro'")).firstMatch.exists, "A day is shut")
        XCTAssertFalse(app.buttons["See every day"].exists, "The trip is selling Pro")
    }
    func testATableAlreadyBookedStaysPut() {
        open("booked", "Italy food trip", pro: true)
        XCTAssertTrue(app.staticTexts["Here's your trip."].waitForExistence(timeout: 25)); shot("t10 with a table")
        build(cities: "Milan and Rome")
        let b = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Trattoria Trippa' AND label CONTAINS 'Already booked'")).firstMatch
        scrollTo(b); shot("t11 already booked")
        XCTAssertTrue(b.exists)
        for i in 0..<5 { app.swipeUp(); if i % 2 == 0 { shot("t12 days \(i)") } }
    }
    func testOneWayAsksWhenTheyLeave() {
        open("oneway", "Italy trip")
        XCTAssertTrue(app.staticTexts["When do you leave?"].waitForExistence(timeout: 25)); shot("t13 one way")
    }
    /// Boss's calendar: an invitation from the airline, nothing typed. The trip is offered, and it isn't asked whose it is.
    func testTheCalendarsOwnTripIsOffered() {
        open("invite", nil)
        XCTAssertTrue(id("trips.offer").waitForExistence(timeout: 25), "The flight to Delhi isn't offered"); shot("t70 offered")
        XCTAssertTrue(id("trips.another").isHittable, "No way to say another trip")
        XCTAssertFalse(app.buttons["Plan my trip"].exists, "Two red buttons beside each other")
        id("trips.another").tap(); XCTAssertTrue(id("tripSentence").waitForExistence(timeout: 5)); sleep(1); shot("t70b another")
        XCTAssertTrue(app.buttons["Plan my trip"].isHittable, "The button is behind the keyboard")
        app.swipeDown(); sleep(1); scrollTo(id("trips.offer.plan"))
        XCTAssertTrue(id("trips.offer").label.contains("Delhi"), id("trips.offer").label)
        id("trips.offer.plan").tap()
        XCTAssertTrue(app.staticTexts["When do you leave?"].waitForExistence(timeout: 25)); shot("t71 leaves")
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["Here's your trip."].waitForExistence(timeout: 15)); shot("t72 understood"); XCTAssertTrue(head("Delhi").exists)
        app.navigationBars.buttons.firstMatch.tap()
        // Not now: gone, and still gone next time.
        XCTAssertTrue(app.buttons["Not now"].firstMatch.waitForExistence(timeout: 8)); app.buttons["Not now"].firstMatch.tap()
        XCTAssertTrue(id("trips.offer").waitForNonExistence(timeout: 5)); XCTAssertTrue(id("tripSentence").exists)
    }
    /// Boss's sentence, slip and all: both cities, his days, nothing asked. And going back never loses it.
    func testLooseWordsAndNothingLost() {
        let said = "I'm going to Dheli from 2nd to 14, then going to Bombay till the 18th"
        open("none", said)
        XCTAssertTrue(app.staticTexts["Is this right?"].waitForExistence(timeout: 25)); shot("t73 both cities")
        XCTAssertTrue(app.buttons["Change it"].isHittable, "Change it is behind the button")
        XCTAssertLessThan(app.buttons["Change it"].frame.maxY, app.buttons["Build my trip"].frame.minY)
        XCTAssertTrue(head("Delhi").exists); XCTAssertTrue(head("Mumbai").exists)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(id("tripSentence").waitForExistence(timeout: 8)); XCTAssertEqual(words("tripSentence"), said, "What was typed is gone")
        // A place nobody knows: their own words, ready to put right.
        let odd = "Going to Blorptonia from 2 to 5 May"
        say(odd); app.buttons["Plan my trip"].tap()
        XCTAssertTrue(app.staticTexts["Which city?"].waitForExistence(timeout: 30)); shot("t74 which city"); XCTAssertEqual(words("trip.said"), odd)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(id("tripSentence").waitForExistence(timeout: 8)); XCTAssertEqual(words("tripSentence"), odd, "What was typed is gone"); app.buttons["Plan my trip"].tap()
        XCTAssertTrue(id("trip.said").waitForExistence(timeout: 30)); app.buttons["Clear"].firstMatch.tap(); app.typeText("Rome from 2 to 5 May"); app.buttons["Plan my trip"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Is this right?"].waitForExistence(timeout: 25)); XCTAssertTrue(head("Rome").exists)
    }
    /// What's in a field of several lines.
    private func words(_ name: String) -> String {
        let f = app.descendants(matching: .any).matching(identifier: name)
        return f.allElementsBoundByIndex.compactMap { $0.value as? String }.max { $0.count < $1.count } ?? ""
    }
    func testTwoTripsAskWhich() {
        open("two", "Italy trip")
        XCTAssertTrue(app.staticTexts["Which trip?"].waitForExistence(timeout: 25)); shot("t14 which")
        row("Rome").tap()
        XCTAssertTrue(app.staticTexts["Here's your trip."].waitForExistence(timeout: 10))
    }
    func testSomeoneElsesFlight() {
        open("theirs", "Italy trip")
        XCTAssertTrue(app.staticTexts["Is this your flight?"].waitForExistence(timeout: 25)); shot("t15 whose")
        app.buttons["No, someone else's"].tap()
        XCTAssertTrue(app.staticTexts["When are you there?"].waitForExistence(timeout: 10))
    }

    // MARK: Around their day

    /// "Milan, 4 January to 7 January", from the day the made-up calendars start on.
    private func milanFrom(_ a: Int, _ b: Int, _ city: String = "Milan") -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "d MMMM"
        return "\(city), \(f.string(from: .now.addingTimeInterval(86_400 * Double(a)))) to \(f.string(from: .now.addingTimeInterval(86_400 * Double(b))))"
    }
    /// A board dinner and a conference in the calendar: a café beside each, the event on the page and on the map, and one
    /// that doesn't say where it is asked about.
    func testTheDaysFitTheCalendar() {
        open("fits", milanFrom(5, 8)); XCTAssertTrue(app.staticTexts["Is this right?"].waitForExistence(timeout: 25)); sleep(2); shot("t70 before")
        XCTAssertTrue(app.staticTexts["Board dinner"].exists && app.staticTexts["Design summit"].exists)
        let ask = id("trip.where"); scrollTo(ask); ask.tap()
        let f = app.textFields.firstMatch; XCTAssertTrue(f.waitForExistence(timeout: 8)); f.tap(); f.typeText("Duomo di Milano"); let a = id("trip.where.answer")
        XCTAssertTrue(a.waitForExistence(timeout: 15), "Nothing found to tap"); shot("t70 where"); a.tap()
        XCTAssertTrue(app.staticTexts["Is this right?"].waitForExistence(timeout: 8)); sleep(1); XCTAssertFalse(id("trip.where").exists, "Still asking")
        let drinks = id("trip.want.4"); scrollTo(drinks); XCTAssertFalse(drinks.isSelected); drinks.tap(); sleep(1); XCTAssertTrue(drinks.isSelected); shot("t70 choices")
        app.buttons["Build my trip"].tap(); XCTAssertTrue(id("trip.more").waitForExistence(timeout: 90), "The trip never finished"); sleep(3); shot("t71 page")
        let day = app.buttons.matching(identifier: "trip.day").element(boundBy: 1); scrollTo(day); day.tap(); sleep(2); shot("t71 one day")
        let near = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Coffee, ' AND label CONTAINS 'Board dinner'")).firstMatch
        scrollTo(near); shot("t71 beside the dinner")
        // What the day has instead, so a failure says why: real places, with the hours they keep that weekday.
        func rows() -> String { app.buttons.allElementsBoundByIndex.map(\.label).filter { l in ["Coffee", "Lunch", "Dinner", "Drinks"].contains { l.hasPrefix($0) } }.joined(separator: " | ") }
        // Names the dinner only when it's close enough to walk from: real cafés come and go, so an evening one is enough here.
        let evening = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Coffee, ' AND label CONTAINS 'PM'")).firstMatch
        XCTAssertTrue(near.exists || evening.exists, "No café beside the dinner. The day has: \(near.exists ? "" : rows())")
        let table = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Board dinner' AND label CONTAINS 'Already booked'")).firstMatch; XCTAssertTrue(table.exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Dinner, '")).firstMatch.exists, "A second dinner")
        for _ in 0..<4 { app.swipeDown() }
        let pin = id("trip.map.event"); XCTAssertTrue(pin.waitForExistence(timeout: 5), "The dinner isn't on the map"); pin.tap()
        XCTAssertTrue(id("trip.map.event.label").waitForExistence(timeout: 5)); shot("t71 on the map")
        app.buttons.matching(identifier: "trip.day").element(boundBy: 2).tap(); sleep(2)
        let summit = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Coffee, ' AND label CONTAINS 'Design summit'")).firstMatch; scrollTo(summit); shot("t72 conference"); XCTAssertTrue(summit.exists, "No café by the conference")
    }
    /// Made at five in the afternoon: tonight's dinner first, and no lunch that's over.
    func testMadeAtFiveItStartsTonight() {
        // A phone that's there: on Milan's clock, whatever this Mac's is.
        app.launchEnvironment["TZ"] = "Europe/Rome"
        open("none", "Milan tonight for three days", also: ["-tripNow", "17"]); XCTAssertTrue(app.staticTexts["Is this right?"].waitForExistence(timeout: 25)); app.buttons["Build my trip"].tap()
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 90), "The trip never finished"); sleep(2)
        let first = app.buttons.matching(identifier: "trip.day").firstMatch; scrollTo(first); first.tap(); sleep(2); shot("t73 tonight")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Dinner, ' OR label BEGINSWITH 'Drinks, '")).firstMatch.exists)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Coffee, ' OR label BEGINSWITH 'Lunch, '")).firstMatch.exists, "A meal that's over")
    }
    /// Two cities: a night moves from one to the other.
    func testANightMoves() {
        open("none", milanFrom(5, 9, "Milan and Rome")); XCTAssertTrue(app.staticTexts["Is this right?"].waitForExistence(timeout: 25)); sleep(1); shot("t74 nights")
        let h = id("trip.nights.handle"); XCTAssertTrue(h.waitForExistence(timeout: 5)); XCTAssertEqual(h.value as? String, "2")
        let c = h.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5)); c.press(forDuration: 0.2, thenDragTo: c.withOffset(.init(dx: 60, dy: 0))); sleep(1); shot("t74 moved")
        XCTAssertEqual(h.value as? String, "3", "The night stayed")
    }
    /// One place for another: only that one changes, it's still there after opening the trip again, and no change is used up.
    func testSwappingAPlace() {
        open("none", nil, also: ["-tripsMade", "one"]); XCTAssertTrue(id("trips.next").waitForExistence(timeout: 20)); id("trips.next").tap()
        let swap = app.buttons.matching(identifier: "trip.swap").firstMatch; XCTAssertTrue(swap.waitForExistence(timeout: 10)); scrollTo(swap); shot("t75 before"); swap.tap()
        let go = id("trip.swap.go"); XCTAssertTrue(go.waitForExistence(timeout: 10), "Nothing to swap to"); sleep(1); shot("t75 instead"); let name = go.label.replacingOccurrences(of: "Swap to ", with: ""); go.tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND (label BEGINSWITH 'Coffee' OR label BEGINSWITH 'Lunch' OR label BEGINSWITH 'Dinner' OR label BEGINSWITH 'Drinks')", name)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "\(name) isn't in the trip"); shot("t75 after")
        app.navigationBars.buttons.firstMatch.tap(); XCTAssertTrue(id("trips.next").waitForExistence(timeout: 8)); id("trips.next").tap(); XCTAssertTrue(row.waitForExistence(timeout: 8), "Gone again")
    }
    /// Never asked before: the calendar is offered on Trips itself, with a trip there already. What's in it that the trip doesn't know is said, and the trip fits itself to it.
    func testTheCalendarIsOfferedOnTrips() {
        open("fits", nil, access: "ask", also: ["-tripsMade", "one"]); XCTAssertTrue(id("trips.next").waitForExistence(timeout: 20))
        let c = id("trips.connect"); scrollTo(c); XCTAssertTrue(c.isHittable, "The calendar isn't offered"); XCTAssertEqual(c.label, "Use my calendar"); shot("t80 connect"); c.tap()
        XCTAssertTrue(c.waitForNonExistence(timeout: 8), "Still asking")
    }
    func testSaidNoBeforeThereIsAWayToSettings() {
        open(nil, nil, access: "no", also: ["-tripsMade", "one"]); XCTAssertTrue(id("trips.next").waitForExistence(timeout: 20))
        let c = id("trips.connect"); scrollTo(c); XCTAssertTrue(c.isHittable); XCTAssertEqual(c.label, "Allow it in Settings"); shot("t81 settings")
        for _ in 0..<6 { app.swipeDown() }
        id("trips.next").tap(); XCTAssertTrue(id("trip.more").waitForExistence(timeout: 8)); let d = id("trips.connect"); scrollTo(d); XCTAssertTrue(d.isHittable, "Not on the trip"); shot("t81 on the trip")
    }
    /// A dinner booked after the trip was made: said on the trip, and the trip fits itself to it without using up a change.
    func testATripFitsItselfToANewDinner() {
        open("during", nil, also: ["-tripsMade", "one"]); XCTAssertTrue(id("trips.next").waitForExistence(timeout: 20)); id("trips.next").tap()
        let around = id("trip.around"); XCTAssertTrue(around.waitForExistence(timeout: 10), "The dinner isn't said"); scrollTo(around); shot("t85 new dinner"); around.tap()
        XCTAssertTrue(around.waitForNonExistence(timeout: 15)); XCTAssertTrue(id("trip.more").waitForExistence(timeout: 90), "The trip never finished"); sleep(2); shot("t85 fitted")
        XCTAssertFalse(around.exists, "Said again")
        let table = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Board dinner' AND label CONTAINS 'Already booked'")).firstMatch; scrollTo(table); XCTAssertTrue(table.exists, "The dinner isn't in the trip")
    }
    /// The month on Trips, and a trip's days by the hour.
    func testTheMonthAndTheHours() {
        open("fits", nil, also: ["-tripsMade", "one"]); XCTAssertTrue(id("trips.next").waitForExistence(timeout: 20))
        let month = id("trips.month"); scrollTo(month); XCTAssertTrue(month.exists, "No month"); app.swipeUp(velocity: .slow); shot("t82 month")
        let was = month.label; let on = id("trips.month.on"); for _ in 0..<4 where !on.isHittable { app.swipeDown(velocity: .slow) }
        on.tap(); sleep(1); XCTAssertNotEqual(month.label, was, "The month didn't turn"); id("trips.month.back").tap(); sleep(1); XCTAssertEqual(month.label, was)
        for _ in 0..<8 where !id("trips.next").isHittable { app.swipeDown() }
        id("trips.next").tap(); XCTAssertTrue(id("trip.more").waitForExistence(timeout: 8))
        let hours = id("trip.view"); scrollTo(hours); shot("t83 the list"); hours.tap(); XCTAssertTrue(id("trip.hours").waitForExistence(timeout: 5)); sleep(1); app.swipeUp(velocity: .slow); shot("t84 by the hour")
        let spot = app.buttons.matching(identifier: "trip.hours.spot").firstMatch; scrollTo(spot); XCTAssertTrue(spot.isHittable, "No place by the hour"); app.swipeUp(velocity: .slow); shot("t84 the evening")
    }
    /// Book, from the trip: the place's page opens with its table already asked for.
    func testBookingFromATrip() {
        open("none", milanFrom(5, 7), also: ["-bookLink", "https://example.com/book"]); XCTAssertTrue(app.staticTexts["Is this right?"].waitForExistence(timeout: 25))
        // No coffee, so the next stop is one with a table.
        let coffee = id("trip.want.0"); scrollTo(coffee); if coffee.isSelected { coffee.tap() }
        app.buttons["Build my trip"].tap(); XCTAssertTrue(id("trip.more").waitForExistence(timeout: 90)); sleep(2)
        let book = id("trip.book"); scrollTo(book); shot("t76 next stop"); book.tap()
        XCTAssertTrue(id("table.title").waitForExistence(timeout: 45), "The table never opened"); sleep(1); shot("t76 table")
    }

    // MARK: Without one

    func testRefusedGoesStraightToTheDates() {
        open(nil, "Take me to Rome", access: "no")
        XCTAssertTrue(app.staticTexts["When are you there?"].waitForExistence(timeout: 25))
        XCTAssertTrue(app.staticTexts["Your calendar could fill this in. Allow it in Settings."].exists || app.buttons["Your calendar could fill this in. Allow it in Settings."].exists)
        shot("t16 refused")
    }
    /// The calendar is Pro. Without it the trip goes straight to the dates, says so in one row, and carries on.
    func testWithoutProTheDatesArePicked() {
        open("fits", "Take me to Rome", access: "ask", also: ["-calendarPro"])
        XCTAssertTrue(app.staticTexts["When are you there?"].waitForExistence(timeout: 25)); XCTAssertFalse(app.staticTexts["Anything booked already?"].exists, "It asked for the calendar")
        let row = app.buttons["trip.calendar.pro"]; scrollTo(row); XCTAssertTrue(row.isHittable, "Nothing says the calendar could help"); shot("t16 calendar is pro"); row.tap()
        XCTAssertTrue(app.buttons["pro.ask.go"].waitForExistence(timeout: 8)); sleep(1); shot("t16 the ask"); app.buttons["pro.ask.other"].tap()
        XCTAssertTrue(app.buttons["pro.ask.go"].waitForNonExistence(timeout: 8)); XCTAssertTrue(app.staticTexts["When are you there?"].exists, "The dates went")
    }
    func testAskedOnceAndSaidNo() {
        open("none", "Milan next week", access: "ask")
        XCTAssertTrue(app.staticTexts["Anything booked already?"].waitForExistence(timeout: 25)); sleep(1); XCTAssertTrue(app.buttons["Use my calendar"].isHittable && app.buttons["Not now"].isHittable); shot("t2 the calendar question")
        app.buttons["Not now"].tap()
        XCTAssertTrue(app.staticTexts["Is this right?"].waitForExistence(timeout: 15)); shot("t17 from the sentence")
        // Once is once: the same trip again, and nothing about the calendar.
        app.navigationBars.buttons.firstMatch.tap(); XCTAssertTrue(app.buttons["Plan my trip"].waitForExistence(timeout: 8)); app.buttons["Plan my trip"].tap()
        XCTAssertTrue(app.staticTexts["Is this right?"].waitForExistence(timeout: 15), "It asks about the calendar again")
        // Closed halfway: the words are still there.
        app.terminate(); app.launch()
        XCTAssertTrue(id("tripSentence").waitForExistence(timeout: 30)); XCTAssertEqual(words("tripSentence"), "Milan next week", "Closing Chili lost the sentence")
    }
    /// A country too small to draw: it opens on the city.
    func testSingapore() {
        open("none", "Singapore next week")
        XCTAssertTrue(app.staticTexts["Is this right?"].waitForExistence(timeout: 25)); shot("t19 Singapore")
        build(cities: "Singapore")
    }
    func testNothingInTheCalendar() {
        open("none", "A food trip")
        XCTAssertTrue(app.staticTexts["Which city?"].waitForExistence(timeout: 25)); shot("t18 no place")
    }

    /// Straight after a trip is made: a place opens its own page, not planning from the start, and back lands on the trip.
    func testAPlaceInATripJustMade() {
        open("none", "Milan next week"); XCTAssertTrue(app.staticTexts["Is this right?"].waitForExistence(timeout: 25)); app.buttons["Build my trip"].tap()
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 90), "The trip never finished"); sleep(3)
        for turn in 0..<2 {
            // The first time on the page the trip was made on, then once more from Trips.
            if turn == 1 { app.navigationBars.buttons.firstMatch.tap(); XCTAssertTrue(id("trips.next").waitForExistence(timeout: 8)); id("trips.next").tap(); XCTAssertTrue(id("trip.more").waitForExistence(timeout: 10)); sleep(1) }
            let place = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Coffee, ' OR label BEGINSWITH 'Lunch, ' OR label BEGINSWITH 'Dinner, '")).firstMatch
            XCTAssertTrue(place.waitForExistence(timeout: 8), "No place in the trip"); scrollTo(place); place.tap()
            let log = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Log it'")).firstMatch
            XCTAssertTrue(log.waitForExistence(timeout: 10), "The place never opened"); shot("t25 place \(turn)")
            XCTAssertFalse(app.staticTexts["Is this right?"].exists || app.staticTexts["Which city?"].exists, "Planning started again")
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(id("trip.more").waitForExistence(timeout: 8), "Back didn't land on the trip"); shot("t26 back \(turn)")
            XCTAssertFalse(app.staticTexts["Is this right?"].exists)
        }
    }

    /// The credit its licence asks for is there exactly while an outline is: that's how these tests know, since the map itself is hidden from them.
    private var outline: XCUIElement { app.staticTexts["City outline © OpenStreetMap contributors"] }
    private func build(_ sentence: String, also: [String] = []) {
        open("none", sentence, also: also); XCTAssertTrue(app.staticTexts["Is this right?"].waitForExistence(timeout: 25)); scrollTo(app.buttons["Build my trip"]); app.buttons["Build my trip"].tap()
        XCTAssertTrue(app.staticTexts["Building your trip"].waitForExistence(timeout: 5) || id("trip.more").exists)
    }
    /// Delhi in its own outline, then Mumbai in its own.
    func testEachCityHasItsOutline() {
        build("New Delhi and Mumbai, 10 to 15 January")
        XCTAssertTrue(id("trip.outline.Delhi").waitForExistence(timeout: 6), "Delhi has no outline"); shot("t70 delhi")
        XCTAssertTrue(id("trip.outline.Mumbai").waitForExistence(timeout: 40), "Mumbai has no outline"); shot("t70 mumbai")
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 60)); XCTAssertFalse(outline.exists, "An outline on the finished trip")
    }
    /// Small, wide, by the sea and with islands far off: each in its own outline, and the trip is made.
    func testOutlineDubai() { inOutline("Dubai") }
    func testOutlineSingapore() { inOutline("Singapore") }
    func testOutlineLondon() { inOutline("London") }
    func testOutlineMilan() { inOutline("Milan") }
    func testOutlineTokyo() { inOutline("Tokyo") }
    private func inOutline(_ c: String) {
        build("\(c), 10 to 12 January", also: ["-tripSlow"]); XCTAssertTrue(outline.waitForExistence(timeout: 6), "\(c) has no outline")
        for i in 0..<4 { shot("t73 \(c) \(i)"); usleep(500_000) }
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 60), "\(c) never finished")
    }
    /// No outline of this one: its streets, nothing bigger.
    func testACityWithoutAnOutline() {
        build("Jaipur, 10 to 12 January")
        let until = Date.now.addingTimeInterval(60); while Date.now < until, !id("trip.more").exists { XCTAssertFalse(outline.exists, "Jaipur has an outline"); usleep(200_000) }
        XCTAssertTrue(id("trip.more").exists || app.staticTexts["There aren't enough recommended places there yet."].exists, "It never finished"); shot("t71 jaipur")
    }
    /// The places lie elsewhere: the outline goes, for good, and the trip is made all the same.
    func testPlacesOutsideTheOutline() {
        build("Milan, 10 to 12 January", also: ["-tripOutside", "-tripSlow"])   // slow, so the outline is there before the places are
        XCTAssertTrue(outline.waitForExistence(timeout: 4), "Milan has no outline"); XCTAssertTrue(outline.waitForNonExistence(timeout: 20), "The outline stayed"); shot("t72 outside")
        while app.staticTexts["Building your trip"].exists { XCTAssertFalse(outline.exists, "The outline came back"); usleep(200_000) }
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 60))
    }
    /// The finished trip's map: a pin says what it is, its label opens the place, and full screen shows one day at a time.
    func testTheTripsMap() {
        open("none", nil, also: ["-tripsMade", "one"]); XCTAssertTrue(id("trips.next").waitForExistence(timeout: 20)); id("trips.next").tap()
        XCTAssertTrue(id("trip.map.full").waitForExistence(timeout: 10)); sleep(3); shot("t60 map")
        // A finger that starts on the map still scrolls the page.
        let full = id("trip.map.full"), was = full.frame.minY, top = app.windows.firstMatch.coordinate(withNormalizedOffset: .init(dx: 0.4, dy: 0.32))
        top.press(forDuration: 0.05, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: .init(dx: 0.4, dy: 0.2))); sleep(1)
        XCTAssertLessThan(full.frame.minY, was - 20, "The map kept the page from scrolling"); shot("t60 scrolled"); app.swipeDown(); sleep(1)
        for i in 0..<2 {
            if i == 1 { id("trip.map.full").tap(); XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 8)); sleep(2); shot("t61 full") }
            let pin = app.buttons.matching(identifier: "trip.map.pin").allElementsBoundByIndex.first { $0.isHittable }
            XCTAssertNotNil(pin, "No pin to tap"); pin?.tap()
            XCTAssertTrue(id("trip.map.label").waitForExistence(timeout: 5), "Tapping a pin said nothing"); sleep(1); shot("t62 label \(i)")
            id("trip.map.label").tap(); XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Log it'")).firstMatch.waitForExistence(timeout: 10), "The label opened nothing"); shot("t63 place \(i)")
            app.navigationBars.buttons.firstMatch.tap(); sleep(1)
        }
        app.swipeLeft(); XCTAssertTrue(id("trip.map.all").waitForExistence(timeout: 5), "No way back to all of it"); shot("t64 moved")
        id("trip.map.all").tap(); XCTAssertTrue(id("trip.map.all").waitForNonExistence(timeout: 10), "Not back to all of it")
        app.buttons["Close"].firstMatch.tap(); XCTAssertTrue(id("trip.more").waitForExistence(timeout: 8), "Close didn't land on the trip")
    }
    /// Several cities: from afar their names and the way between, a tap goes in, pinching in turns dots into pictures, and coming back from a place leaves the map where it was.
    func testTheMapOfTwoCities() {
        open("none", nil, also: ["-tripsMade", "many"]); XCTAssertTrue(id("trips.next").waitForExistence(timeout: 20)); shot("t65 card"); id("trips.next").tap()
        let milan = app.buttons["Milan"].firstMatch, pins = app.buttons.matching(identifier: "trip.map.pin")
        XCTAssertTrue(milan.waitForExistence(timeout: 10)); sleep(3); shot("t65 both"); XCTAssertEqual(pins.count, 0); XCTAssertFalse(id("trip.map.all").exists, "Moved before anyone touched it")
        milan.tap(); XCTAssertTrue(pins.firstMatch.waitForExistence(timeout: 5), "The city's name opened nothing"); sleep(2); shot("t65 milan")
        let few = pins.count, map = app.maps.firstMatch, wide = pins.allElementsBoundByIndex.map(\.frame.midX).reduce((CGFloat.infinity, -CGFloat.infinity)) { (min($0.0, $1), max($0.1, $1)) }
        map.pinch(withScale: 1.8, velocity: 1.5); sleep(2); shot("t65 pinched"); let after = pins.allElementsBoundByIndex.map(\.frame.midX).reduce((CGFloat.infinity, -CGFloat.infinity)) { (min($0.0, $1), max($0.1, $1)) }
        XCTAssertTrue(pins.count < few || after.1 - after.0 > wide.1 - wide.0 + 8, "Pinching did nothing")
        XCTAssertTrue(id("trip.map.all").waitForExistence(timeout: 5)); id("trip.map.all").tap(); sleep(2); XCTAssertTrue(milan.exists, "Not back to both"); XCTAssertFalse(id("trip.map.all").exists)
        id("trip.map.full").tap(); XCTAssertTrue(app.buttons["Close"].firstMatch.waitForExistence(timeout: 8)); sleep(3); shot("t66 full both")
        app.buttons.matching(identifier: "trip.map.day").element(boundBy: 1).tap(); sleep(2); shot("t66 one day"); XCTAssertGreaterThan(pins.count, 0); XCTAssertLessThan(pins.count, 5)
        app.windows.firstMatch.coordinate(withNormalizedOffset: .init(dx: 0.3, dy: 0.8)).doubleTap(); sleep(2); shot("t66 double tap"); XCTAssertTrue(id("trip.map.all").exists, "A double tap did nothing")
        // The double tap can land where there's no pin: back to all of them.
        id("trip.map.all").tap(); XCTAssertTrue(id("trip.map.all").waitForNonExistence(timeout: 10)); sleep(1)
        // Every one of them says its own name, however close they stand.
        for i in 0..<pins.count where pins.element(boundBy: i).isHittable {
            let p = pins.element(boundBy: i), name = p.label.components(separatedBy: ", ")[0]; if id("trip.map.label").exists, id("trip.map.label").label.contains(name) { continue }
            p.tap(); XCTAssertTrue(id("trip.map.label").waitForExistence(timeout: 4)); XCTAssertTrue(id("trip.map.label").label.contains(name), "Tapped \(name), got \(id("trip.map.label").label)")
        }
        let where_ = pins.firstMatch.frame; id("trip.map.label").tap(); sleep(3); app.navigationBars.buttons.firstMatch.tap(); sleep(2); shot("t66 back")
        XCTAssertEqual(pins.firstMatch.frame.midX, where_.midX, accuracy: 3, "The map moved while they were away"); app.buttons["Close"].firstMatch.tap(); XCTAssertTrue(id("trip.more").waitForExistence(timeout: 8))
    }
    /// Over, or called off: the same map.
    func testTheMapOfPastTrips() {
        for (kind, city) in [("done", "Rome"), ("cancelled", "Milan")] {
            open("none", nil, also: ["-tripsMade", kind]); let r = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND NOT label CONTAINS 'spot'", city)).firstMatch; scrollTo(r); r.tap()
            let pin = app.buttons.matching(identifier: "trip.map.pin").firstMatch; XCTAssertTrue(pin.waitForExistence(timeout: 10), kind); sleep(2); pin.tap()
            XCTAssertTrue(id("trip.map.label").waitForExistence(timeout: 5), kind); shot("t67 \(kind)")
        }
    }
    /// Two cities whose places all have to be found on Apple Maps: always in words what it's doing, and done without a long wait.
    func testDelhiThenMumbai() {
        open("india", "India food trip", pro: true)
        XCTAssertTrue(app.staticTexts["Here's your trip."].waitForExistence(timeout: 25)); scrollTo(app.buttons["Build my trip"]); app.buttons["Build my trip"].tap()
        XCTAssertTrue(app.staticTexts["Building your trip"].waitForExistence(timeout: 3)); let from = Date.now
        for i in 0..<14 { usleep(900_000); shot("t40 india \(i)") }
        XCTAssertTrue(app.staticTexts["New Delhi and Mumbai"].waitForExistence(timeout: 90) && id("trip.more").waitForExistence(timeout: 60), "The trip never finished")
        print("TRIPTIME \(Date.now.timeIntervalSince(from))"); XCTAssertLessThan(Date.now.timeIntervalSince(from), 40); sleep(2); shot("t40 india")
    }
    /// Every city named is in the trip, with the nights shared out in that order. "Instead of" and "from" aren't cities to go to.
    func testEveryCityNamed() {
        func reads(_ sentence: String, _ cities: [String], not: [String] = []) {
            say(sentence); (app.buttons["Change my trip"].exists ? app.buttons["Change my trip"] : app.buttons["Plan my trip"]).tap()
            XCTAssertTrue(app.staticTexts["Is this right?"].waitForExistence(timeout: 25), sentence); shot("t45 " + cities.joined(separator: " "))
            for c in cities { XCTAssertTrue(head(c).exists, "\(sentence): no \(c)") }
            for c in not { XCTAssertFalse(head(c).exists, "\(sentence): \(c) is there") }
        }
        open("none", nil)
        reads("New Delhi and Mumbai, 10 to 15 January", ["Delhi", "Mumbai"]); app.navigationBars.buttons.firstMatch.tap()
        reads("Milan, Florence and Rome, 10 to 16 March", ["Milan", "Florence", "Rome"]); app.navigationBars.buttons.firstMatch.tap()
        reads("from Dubai to Milan, 10 to 13 March", ["Milan"], not: ["Dubai"]); app.buttons["Build my trip"].tap()
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 90)); app.navigationBars.buttons.firstMatch.tap()
        say("Make it Milan and Rome"); app.buttons["Change my trip"].tap(); if app.buttons["Build my trip"].waitForExistence(timeout: 4) { app.buttons["Build my trip"].tap() }; XCTAssertTrue(app.staticTexts["Milan and Rome"].waitForExistence(timeout: 90), "Not both"); XCTAssertTrue(id("trip.more").waitForExistence(timeout: 60)); app.navigationBars.buttons.firstMatch.tap()
        say("Change it to Rome instead of Milan"); app.buttons["Change my trip"].tap(); if app.buttons["Build my trip"].waitForExistence(timeout: 4) { app.buttons["Build my trip"].tap() }; XCTAssertTrue(id("trip.more").waitForExistence(timeout: 90)); XCTAssertFalse(app.staticTexts["Milan and Rome"].exists); XCTAssertTrue(app.staticTexts["Rome"].firstMatch.exists); shot("t46 rome")
    }
    /// The way people say it: weekdays, "the 5th", a trip that has started, a region, and nothing at all.
    func testHowPeopleSayIt() {
        open("none", nil)
        for (n, (sentence, title)) in [("Mumbai Friday to Sunday", "Is this right?"), ("Goa from the 5th to the 9th", "Is this right?"), ("I am in Mumbai until Sunday", "Is this right?"), ("Rajasthan food trip for a week", ""), ("food trip please", "Which city?")].enumerated() {
            say(sentence); app.buttons["Plan my trip"].tap()
            if !title.isEmpty { XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 25), sentence) } else { sleep(6) }
            shot("t47 \(n)"); app.navigationBars.buttons.firstMatch.tap(); sleep(1)
        }
    }
    /// Out of the app in the middle and back: it goes on, and it finishes.
    func testLeavingHalfway() {
        open("india", "India food trip"); XCTAssertTrue(app.staticTexts["Here's your trip."].waitForExistence(timeout: 25)); app.buttons["Build my trip"].tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5)); sleep(3); XCUIDevice.shared.press(.home); sleep(12); app.activate(); sleep(1); shot("t48 back again")
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 60), "It never finished"); sleep(1); shot("t49 finished")
    }
    /// A slow line, three cities, and a town with little in it: each still ends in a whole trip.
    func testSlowThreeCitiesAndASmallTown() {
        let tries: [(String, [String])] = [("Milan, Florence and Rome, 10 to 16 March", []), ("Milan and Rome, 10 to 14 March", ["-tripSlow"])]
        for (n, (sentence, more)) in tries.enumerated() {
            open("none", sentence, pro: true, also: more); if app.buttons["Build my trip"].waitForExistence(timeout: 5) { app.buttons["Build my trip"].tap() }; let from = Date.now
            sleep(4); shot("t50 \(n) under way"); XCTAssertTrue(id("trip.more").waitForExistence(timeout: 90), sentence); print("TRIPTIME \(sentence) \(Date.now.timeIntervalSince(from))")
            sleep(1); shot("t50 \(n) x made"); app.swipeUp(); app.swipeUp(); shot("t50 \(n) y days"); app.terminate()
        }
        // Too little there: it says so and lets them change it. Trying again would find the same.
        open("none", "Matera, 10 to 13 March", pro: true); if app.buttons["Build my trip"].waitForExistence(timeout: 5) { app.buttons["Build my trip"].tap() }
        let change = app.buttons["Change it"]; XCTAssertTrue(change.waitForExistence(timeout: 60)); sleep(1); shot("t51 too little"); change.tap()
        XCTAssertTrue(app.staticTexts["When are you there?"].waitForExistence(timeout: 8)); XCTAssertFalse(app.staticTexts["Building your trip"].exists)
    }
    /// The signal goes in the middle: it says so, nothing half made is kept, and trying again finishes it.
    func testSignalLostHalfway() {
        open("india", "India food trip", also: ["-tripCut"])
        XCTAssertTrue(app.staticTexts["Here's your trip."].waitForExistence(timeout: 25)); scrollTo(app.buttons["Build my trip"]); app.buttons["Build my trip"].tap()
        XCTAssertTrue(app.staticTexts["That didn't finish."].waitForExistence(timeout: 60)); shot("t42 cut")
        for _ in 0..<4 where app.buttons["Try again"].exists {
            app.buttons["Try again"].tap(); if id("trip.more").waitForExistence(timeout: 30) { break }
        }
        XCTAssertTrue(id("trip.more").exists, "Trying again never finished"); sleep(1); shot("t43 made after all")
        app.navigationBars.buttons.firstMatch.tap(); let rule = id("trips.rule"); scrollTo(rule); XCTAssertTrue(rule.label.contains("two changes left"), rule.label)
    }
    /// A free person's trip from before this version, when its later days were shut: every day is open.
    func testAnEarlierFreeTripIsWhole() {
        open("none", nil, also: ["-tripsMade", "one"]); XCTAssertTrue(id("trips.next").waitForExistence(timeout: 20)); id("trips.next").tap()
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 10)); shot("t44 earlier trip")
        for i in 0..<6 { app.swipeUp(); if i % 2 == 0 { shot("t44 earlier trip \(i)") } }
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'with Chili Pro'")).firstMatch.exists, "A day is shut")
    }
    /// Cancel, early and late, goes back to what they asked for: nothing is kept, no change is used up, and it can be made again.
    func testCancelThenAgain() {
        open("none", "Milan next week", also: ["-tripSlow"])   // remembered places make a trip in three seconds, over before the test looks
        // The late one first: the places are remembered, so the next one is quicker.
        for wait in [1, 0, 0] as [UInt32] {
            XCTAssertTrue(app.staticTexts["Is this right?"].waitForExistence(timeout: 25)); app.buttons["Build my trip"].tap()
            XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5)); sleep(wait)
            if app.buttons["Cancel"].exists { app.buttons["Cancel"].tap() }
        }
        XCTAssertTrue(app.staticTexts["Is this right?"].waitForExistence(timeout: 5)); sleep(8); shot("t41 cancelled")
        XCTAssertTrue(app.staticTexts["Is this right?"].exists, "It went on after Cancel")
        app.navigationBars.buttons.firstMatch.tap(); XCTAssertTrue(app.staticTexts["Going somewhere?"].waitForExistence(timeout: 8), "A cancelled trip was kept")
        say("Milan next week"); app.buttons["Plan my trip"].tap(); XCTAssertTrue(app.staticTexts["Is this right?"].waitForExistence(timeout: 25)); app.buttons["Build my trip"].tap()
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 90), "It couldn't be made again")
        app.navigationBars.buttons.firstMatch.tap(); let rule = id("trips.rule"); scrollTo(rule); XCTAssertTrue(rule.label.contains("two changes left"), rule.label)
    }

    /// Under way, on the last night in Milan with Rome still to come: planned again, every city keeps its own days.
    func testTwoCitiesUnderWayKeepTheirDays() {
        open("full", "Italy food trip", pro: true)
        XCTAssertTrue(app.staticTexts["Here's your trip."].waitForExistence(timeout: 25)); scrollTo(app.buttons["Build my trip"]); app.buttons["Build my trip"].tap()
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 120), "The trip never finished")
        XCTAssertTrue(kept { $0.first?["trip"] is [String: Any] }, "It never reached the account"); app.terminate()
        guard let one = account().first, let tid = one["id"] as? String, let trip = one["trip"] as? [String: Any] else { return XCTFail("Nothing there") }
        // The same trip a week sooner: its third night, still Milan, is tonight.
        var cal = Calendar(identifier: .gregorian); cal.timeZone = .current
        func text(_ d: [String: Int]) -> String { String(format: "%04d-%02d-%02d", d["y"]!, d["m"]!, d["d"]!) }
        func sooner(_ v: Any) -> Any {
            if let a = v as? [Any] { return a.map(sooner) }
            guard let o = v as? [String: Any] else { return v }
            guard Set(o.keys) == ["y", "m", "d"], let d = o as? [String: Int] else { return o.mapValues(sooner) }
            let p = cal.dateComponents([.year, .month, .day], from: cal.date(byAdding: .day, value: -7, to: cal.date(from: DateComponents(year: d["y"], month: d["m"], day: d["d"], hour: 12))!)!)
            return ["y": p.year!, "m": p.month!, "d": p.day!]
        }
        func nights(_ t: [String: Any]) -> [String: String] {
            (t["days"] as? [[String: Any]] ?? []).reduce(into: [:]) { r, d in
                if let on = d["day"] as? [String: Int], let c = (d["cities"] as? [[String: Any]])?.last?["name"] as? String { r[text(on)] = c }
            }
        }
        guard let now = sooner(trip) as? [String: Any] else { return XCTFail("No trip") }
        let before = nights(now), n = cal.dateComponents([.year, .month, .day], from: .now), today = text(["y": n.year!, "m": n.month!, "d": n.day!])
        XCTAssertEqual(before[today], "Milan", "Not the day this is about: \(before)"); XCTAssertTrue(before.contains { $0.key > today && $0.value == "Rome" })
        XCTAssertTrue((200..<300).contains(raw("PUT", "/me/trips/" + tid, me, ["changedAt": Date.now.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)), "trip": now]).0))
        app.launchArguments = arguments("none", pro: true); app.launch()
        XCTAssertTrue(app.staticTexts["You're there now"].waitForExistence(timeout: 30) || id("trips.next").label.contains("You're there now"), "It isn't under way"); sleep(3); shot("t27 under way")
        say("Redo the trip"); app.buttons["Plan my trip"].tap()
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 120), "Planning it again never finished"); shot("t28 planned again")
        // Planned again it's a new trip in the old one's place: the one with a day it starts over.
        func again(_ all: [[String: Any]]) -> [String: Any]? { all.compactMap { $0["trip"] as? [String: Any] }.first { $0["again"] is [String: Any] } }
        XCTAssertTrue(kept { again($0) != nil }, "The new plan never reached the account")
        guard let new = again(account()) else { return XCTFail("The trip is gone") }
        let after = nights(new)
        XCTAssertEqual(after.keys.sorted(), before.keys.sorted(), "Days came or went")
        for (d, c) in before.sorted(by: { $0.key < $1.key }) { XCTAssertEqual(after[d], c, "\(d) moved to another city") }
    }

    /// "In February", with no day: never a date of its own, and the dates open there, not tomorrow.
    func testAMonthWithoutADay() {
        open("none", "Rome in February, three days")
        XCTAssertTrue(app.staticTexts["When are you there?"].waitForExistence(timeout: 25)); sleep(1); shot("t29 a month")
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["Is this right?"].waitForExistence(timeout: 15)); shot("t30 in February")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Feb'")).firstMatch.exists, "Not in February")
    }
    /// "In March instead", and the calendar has the flights: the trip moves there, never a second one beside it.
    func testMovedToAMonthTheCalendarKnows() {
        let there = Calendar.current.date(byAdding: .day, value: 40, to: .now)!, month = there.formatted(.dateTime.month(.wide).locale(Locale(identifier: "en")))
        app.launchArguments = arguments("later", pro: true, also: ["-tripsMade", "one"]); app.launch()
        let next = id("trips.next"); XCTAssertTrue(next.waitForExistence(timeout: 30), "No trip to move"); let before = next.label
        say("In \(month) instead"); app.buttons["Plan my trip"].tap()
        XCTAssertTrue(app.staticTexts["Here's your trip."].waitForExistence(timeout: 25), "The calendar's flights weren't found"); shot("t33 moved")
        scrollTo(app.buttons["Build my trip"]); app.buttons["Build my trip"].tap()
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 120), "The trip never finished"); shot("t34 moved and made")
        app.navigationBars.buttons.firstMatch.tap(); XCTAssertTrue(next.waitForExistence(timeout: 8)); shot("t35 one trip")
        XCTAssertNotEqual(next.label, before, "It didn't move"); XCTAssertTrue(next.label.contains("Milan"), next.label)
        XCTAssertFalse(head("Coming up").exists, "The old trip is still there beside it")
    }
    /// Cities as the phone's language says them, on the list, on the map and inside a trip.
    func testCitiesInSpanishAndPolish() {
        for (l, both, tab) in [("es", "Milán y Roma", "Viajes"), ("pl", "Mediolan i Rzym", "Podróże")] {
            app.launchArguments = arguments("none", pro: true, also: ["-tripsMade", "many", "-AppleLanguages", "(\(l))", "-AppleLocale", l]); app.launch()
            XCTAssertTrue(id("trips.next").waitForExistence(timeout: 30), "No trips in \(l)"); XCTAssertTrue(app.tabBars.buttons[tab].exists)
            XCTAssertTrue(id("trips.next").label.contains(both), id("trips.next").label); shot("t31 \(l)")
            id("trips.next").tap(); XCTAssertTrue(app.staticTexts[both].waitForExistence(timeout: 12), "English inside the trip"); sleep(2); shot("t32 \(l) inside")
            XCTAssertFalse(app.staticTexts["Milan"].exists || app.staticTexts["Rome"].exists); app.terminate()
        }
    }

    /// A week in Italy with nobody on Chili: trattorias, pizza and cafés, not a week of tasting menus.
    func testNobodyOnChili() {
        me = signIn("Solo " + String((0..<6).map { _ in "abcdefghijklmnopqrstuvwxyz".randomElement()! }))
        open("full", "Italy food trip", pro: true)
        XCTAssertTrue(app.staticTexts["Here's your trip."].waitForExistence(timeout: 25)); shot("t23 solo")
        scrollTo(app.buttons["Build my trip"]); app.buttons["Build my trip"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS ' January'")).firstMatch.waitForExistence(timeout: 150)); sleep(3)
        var seen: [String] = []
        for i in 0..<9 {
            for b in app.scrollViews.firstMatch.buttons.allElementsBoundByIndex.map(\.label) where !seen.contains(b) { seen.append(b) }
            shot("t24 solo \(i)"); app.swipeUp()
        }
        print("SOLO", seen.joined(separator: "\nSOLO "))
        let stars = seen.filter { $0.contains("MICHELIN star") }.count
        XCTAssertGreaterThan(seen.count, 8); XCTAssertLessThan(Double(stars), Double(seen.count) * 0.45, "Mostly starred: \(stars) of \(seen.count)")
    }
    /// The server goes quiet: it says so, and trying again is one tap.
    func testNoConnection() {
        open("none", "Milan next week", also: ["-tripOffline"])
        XCTAssertTrue(app.staticTexts["Is this right?"].waitForExistence(timeout: 25))
        app.buttons["Build my trip"].tap()
        XCTAssertTrue(app.staticTexts["That didn't finish."].waitForExistence(timeout: 60)); shot("t20 no connection")
        app.buttons["Try again"].tap()
        XCTAssertTrue(app.staticTexts["Milan"].firstMatch.waitForExistence(timeout: 90))
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 90), "Trying again never finished")
    }
    /// Kept, and there again after closing the app. A second trip is Pro's.
    func testTheTripIsKeptAndTheNextOneIsPro() {
        open("none", "Milan next week"); XCTAssertTrue(app.staticTexts["Is this right?"].waitForExistence(timeout: 25)); app.buttons["Build my trip"].tap()
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 90))
        app.terminate(); app.launch()
        let kept = id("trips.next"); XCTAssertTrue(kept.waitForExistence(timeout: 30), "The trip isn't in Trips"); sleep(2); shot("t21 kept"); kept.tap()
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 10)); sleep(1); shot("t22 opened again")
        app.navigationBars.buttons.firstMatch.tap()
        // The same country is the same trip. It takes the old one's place.
        say("Rome instead, 10 to 13 March"); app.buttons["Change my trip"].tap()
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 90), "The change never finished"); XCTAssertTrue(app.staticTexts["Rome"].firstMatch.exists); sleep(2); shot("t23 changed")
        app.navigationBars.buttons.firstMatch.tap(); XCTAssertTrue(kept.waitForExistence(timeout: 8)); XCTAssertTrue(kept.label.contains("Rome")); XCTAssertFalse(app.staticTexts["Milan"].exists, "The old one is still there")
        tokyo("t24")
        // Taking it away doesn't give another free one.
        app.buttons["Not now"].tap(); XCTAssertTrue(kept.waitForExistence(timeout: 8)); kept.press(forDuration: 1.2); app.buttons["Cancel trip"].tap()
        XCTAssertTrue(kept.waitForNonExistence(timeout: 6)); sleep(1); shot("t25 removed")
        tokyo("t26")
        app.buttons["See Chili Pro"].tap(); XCTAssertTrue(app.buttons["Restore"].waitForExistence(timeout: 12), "The Pro screen never came")
    }

    /// A second country, paid for with Apple's test store: the trip they asked for goes on by itself, and the first one stays.
    func testTheNextTripThenPro() throws {
        let store = try SKTestSession(configurationFileNamed: "ChiliPro"); store.resetToDefaultState(); store.clearTransactions(); store.disableDialogs = true
        defer { store.clearTransactions() }
        open("none", "Milan next week"); milan(); tokyo("b1 the second"); app.buttons["See Chili Pro"].tap()
        XCTAssertTrue(app.buttons["pro.buy"].waitForExistence(timeout: 20), "No plans"); sleep(1); app.buttons["pro.buy"].tap()
        XCTAssertTrue(app.buttons["goingPro.go"].waitForExistence(timeout: 40), "Bought, and nothing happened"); sleep(1); app.buttons["goingPro.go"].tap()
        let build = app.buttons["Build my trip"]
        if build.waitForExistence(timeout: 25) { build.tap() }
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 90), "The trip paid for never came"); shot("b2 paid for")
        XCTAssertTrue(app.staticTexts["Tokyo"].firstMatch.exists); app.navigationBars.buttons.firstMatch.tap(); sleep(2)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Milan'")).firstMatch.waitForExistence(timeout: 8), "The free trip went"); shot("b3 both")
    }

    /// The free trip can be changed twice. What's left is said before it runs out, the third is Pro's, and the trip stays.
    func testTwoChangesThenPro() {
        open("none", "Milan next week"); XCTAssertTrue(app.staticTexts["Is this right?"].waitForExistence(timeout: 25)); app.buttons["Build my trip"].tap()
        let kept = id("trips.next")
        func done(_ left: String, _ name: String) {
            XCTAssertTrue(id("trip.more").waitForExistence(timeout: 90), "\(name) never finished")
            app.navigationBars.buttons.firstMatch.tap(); XCTAssertTrue(kept.waitForExistence(timeout: 8))
            let rule = id("trips.rule"); scrollTo(rule); XCTAssertTrue(rule.label.contains(left), rule.label); sleep(1); shot(name)
        }
        done("two changes left", "c1 made")
        say("Rome instead, 10 to 13 March"); app.buttons["Change my trip"].tap(); done("one change left", "c2 changed once")
        say("Make it two days"); app.buttons["Change my trip"].tap(); done("yours to keep", "c3 changed twice")
        // Closing the app doesn't start it again.
        app.terminate(); app.launch(); XCTAssertTrue(kept.waitForExistence(timeout: 30))
        say("Make it five days"); app.buttons["Change my trip"].tap()
        XCTAssertTrue(app.staticTexts["You've already changed this trip"].waitForExistence(timeout: 15), "A third change was free"); sleep(1); shot("c4 the third")
        app.buttons["Change it with Pro"].tap(); XCTAssertTrue(app.buttons["Restore"].waitForExistence(timeout: 12), "The Pro screen never came"); shot("c5 Pro")
        app.buttons["Close"].firstMatch.tap(); XCTAssertTrue(app.buttons["Not now"].waitForExistence(timeout: 8)); app.buttons["Not now"].tap()
        XCTAssertTrue(kept.waitForExistence(timeout: 8)); XCTAssertTrue(kept.label.contains("Rome")); kept.tap()
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 10), "The trip doesn't open any more"); sleep(1); shot("c6 still theirs")
    }

    /// A trip belongs to the account that made it: put aside at sign-out, never shown to the next person, back with its owner.
    func testATripWaitsForWhoeverMadeIt() {
        // As someone who has never been on this phone, so nothing is left from the last test.
        open("none", "Milan next week"); milan(); shot("o1 made")
        signOut(); shot("o2 signed out"); app.terminate()
        let other = signIn("Uma " + String(UUID().uuidString.prefix(6)))
        app.launchArguments = arguments("none", as: other); app.launch()
        XCTAssertTrue(id("tripSentence").waitForExistence(timeout: 30)); sleep(4)
        XCTAssertFalse(id("trips.next").exists, "Someone else's trip is in Trips"); shot("o3 the next person")
        signOut(); app.terminate()
        // Signed out, that sign-in is over: a new one for the same person.
        app.launchArguments = arguments("none", as: signIn(myName)); app.launch()
        XCTAssertTrue(id("trips.next").waitForExistence(timeout: 30), "The trip didn't come back"); XCTAssertTrue(id("trips.next").label.contains("Milan")); sleep(2); shot("o4 back")
        id("trips.next").tap(); XCTAssertTrue(id("trip.more").waitForExistence(timeout: 10))
    }

    /// Kept with the account: there on a new phone, called off with no signal and sent later, changed and deleted on another phone.
    /// The table from their calendar is never sent.
    func testTripsAreKeptWithTheAccount() {
        open("booked", "Italy food trip", pro: true)
        XCTAssertTrue(app.staticTexts["Here's your trip."].waitForExistence(timeout: 25)); build(cities: "Milan and Rome")
        app.navigationBars.buttons.firstMatch.tap(); XCTAssertTrue(id("trips.next").waitForExistence(timeout: 8))
        XCTAssertTrue(kept { $0.count == 1 && $0[0]["trip"] is [String: Any] }, "It never reached the account")
        let sent = (try? JSONSerialization.data(withJSONObject: account())).map { String(decoding: $0, as: UTF8.self) } ?? ""
        XCTAssertTrue(sent.contains("Rome")); XCTAssertFalse(sent.contains("booked"), "A calendar table was sent"); app.terminate()
        // A new phone.
        app.launchArguments = arguments("none", pro: true, also: ["-tripsForget"]); app.launch()
        XCTAssertTrue(id("trips.next").waitForExistence(timeout: 40), "It isn't on the new phone"); XCTAssertTrue(id("trips.next").label.contains("Milan and Rome")); sleep(2); shot("k1 new phone")
        id("trips.next").tap(); sleep(2); shot("k2 its days"); app.terminate()
        // No signal: called off here, sent once there's a signal.
        app.launchArguments = arguments("none", pro: true).map { $0 == Self.api ? "http://localhost:9" : $0 }; app.launch()
        XCTAssertTrue(id("trips.next").waitForExistence(timeout: 30)); id("trips.next").press(forDuration: 1.2); app.buttons["Cancel trip"].tap()
        XCTAssertTrue(app.staticTexts["Cancelled"].waitForExistence(timeout: 8)); app.terminate()
        XCTAssertNil((account().first?["trip"] as? [String: Any])?["cancelled"])
        app.launchArguments = arguments("none", pro: true); app.launch()
        XCTAssertTrue(kept { ($0.first?["trip"] as? [String: Any])?["cancelled"] != nil }, "Called off with no signal, it was never sent"); shot("k3 called off")
        // Brought back on another phone, then deleted there. Coming back to Chili is enough to see it.
        guard let one = account().first, let tid = one["id"] as? String, var trip = one["trip"] as? [String: Any] else { return XCTFail("Nothing there") }
        trip["cancelled"] = nil
        let now = { Date.now.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)) }
        XCTAssertTrue((200..<300).contains(raw("PUT", "/me/trips/" + tid, me, ["changedAt": now(), "trip": trip]).0))
        XCUIDevice.shared.press(.home); sleep(2); app.activate()
        XCTAssertTrue(id("trips.next").waitForExistence(timeout: 15), "The other phone's change never came"); shot("k4 brought back")
        XCTAssertTrue((200..<300).contains(raw("DELETE", "/me/trips/" + tid + "?changedAt=" + now(), me).0))
        XCUIDevice.shared.press(.home); sleep(2); app.activate()
        XCTAssertTrue(id("trips.next").waitForNonExistence(timeout: 15), "Deleted on the other phone, still here"); shot("k5 deleted there")
        // Deleted here goes there as well.
        say("Milan next week"); app.buttons["Plan my trip"].tap(); milan()
        XCTAssertTrue(kept { $0.contains { $0["trip"] is [String: Any] } }); id("trips.next").press(forDuration: 1.2); app.buttons["Cancel trip"].tap()
        let r = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Milan'")).firstMatch; XCTAssertTrue(r.waitForExistence(timeout: 8)); r.press(forDuration: 1.2); app.buttons["Delete trip"].tap()
        XCTAssertTrue(kept { !$0.contains { $0["trip"] is [String: Any] } }, "Deleted here, still with the account")
    }
    /// Where Apple has said someone is under 16, there's no new account, and a plain reason. 16 and over sign in as ever, and
    /// so does a 13 to 15 year old who already had an account here.
    func testUnder16HasNoNewAccount() {
        open("none", nil); signOut(); app.terminate()
        app.launchArguments = arguments("none", as: nil) + ["-ageBand", "under13"]; app.launch()
        say("Milan next week"); app.buttons["Plan my trip"].tap()
        XCTAssertTrue(head("Accounts are for people aged 16 and over.").waitForExistence(timeout: 20)); shot("a1 under 13")
        XCTAssertFalse(app.buttons["Continue with Google"].exists); app.terminate()
        app.launchArguments = arguments("none", as: nil) + ["-ageBand", "from13", "-age.hadAccount", "NO"]; app.launch()
        say("Milan next week"); app.buttons["Plan my trip"].tap()
        XCTAssertTrue(head("Accounts are for people aged 16 and over.").waitForExistence(timeout: 20)); shot("a2 13 to 15, new")
        XCTAssertFalse(app.buttons["Continue with Google"].exists); app.terminate()
        for (band, had) in [("from13", "YES"), ("from16", "NO")] {
            app.launchArguments = arguments("none", as: nil) + ["-ageBand", band, "-age.hadAccount", had]; app.launch()
            say("Milan next week"); app.buttons["Plan my trip"].tap()
            XCTAssertTrue(app.buttons["Continue with Google"].waitForExistence(timeout: 20), band); XCTAssertFalse(head("Accounts are for people aged 16").exists, band)
            XCTAssertTrue(head("By continuing, you say you're 16 or older").exists); shot("a3 " + band); app.terminate()
        }
    }

    /// Made by the version before, it's there after the update and goes up. Changed on two phones, the later change stands on both.
    /// Gone with a deleted account.
    func testAnOlderTripAndTwoPhones() {
        open("none", "Milan next week", also: ["-tripsOld"]); milan(); app.terminate()
        XCTAssertTrue(account().isEmpty, "The version before sent it")
        app.launchArguments = arguments("none"); app.launch()
        XCTAssertTrue(id("trips.next").waitForExistence(timeout: 30), "The update lost it"); XCTAssertTrue(id("trips.next").label.contains("Milan")); shot("k6 after the update")
        XCTAssertTrue(kept { $0.count == 1 && $0[0]["trip"] is [String: Any] }, "It never reached the account"); app.terminate()
        // Called off here with no signal, then changed on the other phone: the other phone was later.
        let off = arguments("none").map { $0 == Self.api ? "http://localhost:9" : $0 }
        app.launchArguments = off; app.launch()
        XCTAssertTrue(id("trips.next").waitForExistence(timeout: 30)); id("trips.next").press(forDuration: 1.2); app.buttons["Cancel trip"].tap()
        XCTAssertTrue(app.staticTexts["Cancelled"].waitForExistence(timeout: 8)); app.terminate(); sleep(1)
        guard let one = account().first, let tid = one["id"] as? String, let trip = one["trip"] as? [String: Any] else { return XCTFail("Nothing there") }
        XCTAssertTrue((200..<300).contains(raw("PUT", "/me/trips/" + tid, me, ["changedAt": Date.now.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)), "trip": trip]).0))
        app.launchArguments = arguments("none"); app.launch()
        XCTAssertTrue(id("trips.next").waitForExistence(timeout: 30), "The later change lost"); sleep(3); XCTAssertTrue(id("trips.next").exists); shot("k7 the later one")
        XCTAssertNil((account().first?["trip"] as? [String: Any])?["cancelled"]); app.terminate()
        // An older change arriving late changes nothing.
        var late = trip; late["cancelled"] = 0
        _ = raw("PUT", "/me/trips/" + tid, me, ["changedAt": Date.now.addingTimeInterval(-86_400).formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)), "trip": late])
        XCTAssertNil((account().first?["trip"] as? [String: Any])?["cancelled"], "An older change won")
        XCTAssertTrue((200..<300).contains(raw("DELETE", "/me", me).0))
        me = signIn(myName); XCTAssertTrue(account().isEmpty, "The trips outlived the account")
    }
    private func account() -> [[String: Any]] { (raw("GET", "/me/trips", me).1 as? [String: Any])?["trips"] as? [[String: Any]] ?? [] }
    private func kept(_ so: ([[String: Any]]) -> Bool) -> Bool { for _ in 0..<20 { if so(account()) { return true }; sleep(1) }; return false }

    /// With no account it asks for one on the trip's own page, never says the connection failed, and carries on once they're in.
    func testATripWithNoAccountAsksThemToSignIn() {
        open("none", nil); signOut(); app.terminate()
        app.launchArguments = arguments("none", as: nil) + ["-localSignIn", "Vic " + String(UUID().uuidString.prefix(6))]; app.launch()
        XCTAssertFalse(id("trips.next").waitForExistence(timeout: 6), "The last person's trip is there")
        say("Milan next week"); app.buttons["Plan my trip"].tap()
        XCTAssertTrue(app.staticTexts["Sign in first."].waitForExistence(timeout: 20), "It never asked"); sleep(1); shot("o5 no account")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'No connection'")).firstMatch.exists)
        app.buttons["Continue with Google"].firstMatch.tap()
        // What they typed was kept: straight on to checking it.
        let right = app.buttons["Build my trip"]; if right.waitForExistence(timeout: 25) { right.tap() }
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 120), "It didn't carry on"); shot("o6 carried on")
        app.navigationBars.buttons.firstMatch.tap(); XCTAssertTrue(id("trips.next").waitForExistence(timeout: 8)); XCTAssertTrue(id("trips.next").label.contains("Milan"))
        app.terminate(); app.launch()
        XCTAssertTrue(id("trips.next").waitForExistence(timeout: 30), "It went"); shot("o7 kept")
    }

    /// Boss's flow, start to finish: asked for in Ask, the suitcase falls into Trips, the map builds it, and it's there.
    /// Then a change of mind, asked for in Ask as well, takes its place.
    func testAskMakesATripThatLandsInTrips() {
        open("none", nil); shot("f0 nothing planned")
        XCTAssertTrue(id("trips.rule").exists)
        app.tabBars.buttons["Ask"].tap()
        ask("Make me a food trip to Milan, 10 to 13 March")
        for i in 0..<10 { usleep(350_000); shot("f1 ask \(i)") }
        XCTAssertTrue(app.tabBars.buttons["Trips"].wait(for: \.isSelected, toEqual: true, timeout: 15), "Trips never opened")
        for i in 0..<8 { usleep(700_000); shot("f2 build \(i)") }
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 90), "The trip never finished"); sleep(3); shot("f3 the trip")
        app.navigationBars.buttons.firstMatch.tap(); XCTAssertTrue(id("trips.next").waitForExistence(timeout: 8)); sleep(2); shot("f4 in trips")
        app.tabBars.buttons["Ask"].tap(); sleep(1); shot("f5 ask is at rest again")
        ask("Actually no, redo the trip")
        XCTAssertTrue(app.staticTexts["Back to Milan."].waitForExistence(timeout: 12)); shot("f6 redo")
        XCTAssertTrue(app.tabBars.buttons["Trips"].wait(for: \.isSelected, toEqual: true, timeout: 15))
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 90), "Planning it again never finished"); sleep(3); shot("f7 again")
        app.navigationBars.buttons.firstMatch.tap(); XCTAssertTrue(id("trips.next").waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Coming up"].exists, "The old one is still there")
        // Half a sentence, then the rest.
        app.tabBars.buttons["Ask"].tap(); ask("Make me a food trip"); XCTAssertTrue(app.staticTexts["Where to?"].waitForExistence(timeout: 12)); shot("f8 where to")
        ask("Tokyo, 3 to 8 April"); XCTAssertTrue(app.buttons["See Chili Pro"].waitForExistence(timeout: 20), "A second country was free"); shot("f9 pro")
    }

    // MARK: Every state Trips can be in

    /// Pro, with ten to come, four been to and two called off: each in its own part, in its own order.
    func testTenTripsComingUp() {
        open("none", nil, pro: true, also: ["-tripsMade", "many"])
        XCTAssertTrue(id("trips.next").label.contains("Milan and Rome")); shot("s1 ten")
        app.swipeUp(); sleep(1); shot("s2 coming up")
        let all = app.buttons["See all 9"]; scrollTo(all); all.tap(); sleep(1); shot("s3 all of them")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mexico City'")).firstMatch.exists)
        scrollTo(head("Finished")); shot("s4 been there")
        scrollTo(head("Cancelled")); app.swipeUp(); sleep(1); shot("s5 cancelled")
        // Lisbon is changed from its own page, not the trip that comes next.
        app.terminate(); app.launch(); let l = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Lisbon'")).firstMatch
        XCTAssertTrue(id("trips.next").waitForExistence(timeout: 30)); scrollTo(l); l.tap()
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 8)); sleep(1); shot("s6 inside"); id("trip.more").tap(); sleep(1); shot("s7 what it can do")
        app.buttons["Change trip"].tap(); let f = id("tripChange"); XCTAssertTrue(f.waitForExistence(timeout: 8)); sleep(1); shot("s8 what's changing")
        f.tap(); f.typeText("make it two days"); app.buttons["Change my trip"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Lisbon"].firstMatch.waitForExistence(timeout: 90)); sleep(1); shot("s9 changing")
    }
    /// Been to: the places they logged are ticked with their verdict, counted on the trip, in the list and on Passport.
    func testAFinishedTripCountsWhereTheyWent() {
        log(me, "Roscioli", "restaurant", "Italian", "Rome", "IT", 41.8941, 12.4740); log(me, "Faro", "coffee", "Coffee", "Rome", "IT", 41.9092, 12.4977)
        open("none", nil, also: ["-tripsMade", "done"])
        let r = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Rome' AND label CONTAINS 'You went'")).firstMatch; scrollTo(r); shot("s10 finished")
        XCTAssertTrue(r.label.contains("You went to 2 of 4"), r.label)
        r.tap(); XCTAssertTrue(id("trip.went").waitForExistence(timeout: 10)); sleep(1); shot("s11 ticked")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Roscioli' AND label CONTAINS 'You went. Obsessed'")).firstMatch.exists)
        XCTAssertFalse(app.buttons["See every day"].exists, "A trip that's over is still selling")
        app.tabBars.buttons["Passport"].tap(); let p = id("passport.trips"); for _ in 0..<16 where !(p.exists && p.isHittable) { app.swipeUp() }
        XCTAssertTrue(p.exists); XCTAssertTrue(p.label.contains("2 places"), p.label); shot("s12 passport")
    }
    /// Under way: it opens on today, and only the days still to come are Pro's.
    func testATripUnderWay() {
        open("none", nil, also: ["-tripsMade", "now"])
        XCTAssertTrue(id("trips.next").label.contains("You're there now")); shot("s13 there now"); id("trips.next").tap()
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 10)); sleep(2); shot("s14 today")  // open to everyone: only the days to come are Pro's
    }
    /// Called off, brought back, called off again and deleted.
    func testCancelledAndBroughtBack() {
        open("none", nil, also: ["-tripsMade", "cancelled"])
        let r = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Milan'")).firstMatch; scrollTo(r); shot("s15 cancelled"); r.tap()
        XCTAssertTrue(app.staticTexts["You cancelled this trip."].waitForExistence(timeout: 8)); sleep(1); shot("s16 its page")
        app.buttons["Bring it back"].tap(); XCTAssertTrue(app.staticTexts["You cancelled this trip."].waitForNonExistence(timeout: 5)); sleep(1); shot("s17 back")
        id("trip.more").tap(); app.buttons["Cancel trip"].tap(); XCTAssertTrue(app.staticTexts["Cancelled"].waitForExistence(timeout: 8)); sleep(1); shot("s18 off again")
        scrollTo(r); r.press(forDuration: 1.2); app.buttons["Delete trip"].tap(); XCTAssertTrue(r.waitForNonExistence(timeout: 6)); sleep(1); shot("s19 deleted")
    }

    /// One take, no pictures taken along the way. Only for filming: TEST_RUNNER_FILM=1.
    func testFilmOfATripOutOfAsk() throws {
        guard ProcessInfo.processInfo.environment["FILM"] != nil else { throw XCTSkip("Only for filming") }
        // FILM=ask: straight into Ask, so Trips is opened for the very first time by the trip itself.
        let first = ProcessInfo.processInfo.environment["FILM"] == "ask"
        let look = ProcessInfo.processInfo.environment["LOOK"].map { ["-appearance", $0] } ?? []
        app.launchArguments = (first ? arguments("none").map { $0 == "trips" ? "ask" : $0 } : arguments("none")) + look; app.launch()
        if first { XCTAssertTrue(id("ask.field").waitForExistence(timeout: 30)); sleep(5) } else {
            XCTAssertTrue(id("tripSentence").waitForExistence(timeout: 30)); sleep(5)
            app.tabBars.buttons["Ask"].tap(); sleep(3)
        }
        ask("Make me a food trip to Milan, 10 to 13 March")
        XCTAssertTrue(app.tabBars.buttons["Trips"].wait(for: \.isSelected, toEqual: true, timeout: 20), "Trips never opened")
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 90), "The trip never finished"); sleep(4)
        app.swipeUp(velocity: .slow); sleep(1); app.swipeUp(velocity: .slow); sleep(2); app.swipeDown(velocity: .slow); app.swipeDown(velocity: .slow); sleep(1)
        app.navigationBars.buttons.firstMatch.tap(); XCTAssertTrue(id("trips.next").waitForExistence(timeout: 8)); sleep(4)
    }

    /// Planning switched off from the server: it says so instead of starting, and back is the Trips page as it was.
    func testPlanningSwitchedOff() {
        open(nil, "Milan for three days", also: ["-off", "trips"])
        XCTAssertTrue(app.staticTexts["Planning trips is off for now."].waitForExistence(timeout: 12), "It doesn't say it's off"); sleep(3)
        XCTAssertFalse(app.buttons["Build my trip"].exists); XCTAssertFalse(id("trip.more").exists, "It planned one anyway"); shot("t90 off")
        app.navigationBars.buttons.firstMatch.tap(); XCTAssertTrue(id("trips.title").waitForExistence(timeout: 8))
    }

    // MARK: Steps

    private func open(_ calendar: String?, _ sentence: String?, access: String = "yes", pro: Bool = false, dated: Bool = true, also: [String] = []) {
        app.launchArguments = arguments(calendar, access: access, pro: pro, dated: dated, also: also)
        app.launch()
        // With a trip offered from the calendar, the field waits behind "Going somewhere else?".
        let f = app.descendants(matching: .any)["tripSentence"].firstMatch, else_ = app.descendants(matching: .any)["trips.another"].firstMatch
        for _ in 0..<30 where !(f.exists || else_.exists) { sleep(1) }
        XCTAssertTrue(f.exists || else_.exists, "Trips never opened")
        sleep(1); shot("t1 trips")
        guard let sentence else { return }
        if else_.exists { scrollTo(else_); else_.tap() }
        say(sentence); app.buttons["Plan my trip"].tap()
    }
    private func milan() {
        XCTAssertTrue(app.staticTexts["Is this right?"].waitForExistence(timeout: 25)); app.buttons["Build my trip"].tap()
        XCTAssertTrue(id("trip.more").waitForExistence(timeout: 90), "The trip never finished")
        app.navigationBars.buttons.firstMatch.tap(); XCTAssertTrue(id("trips.next").waitForExistence(timeout: 8))
    }
    private func signOut() {
        app.tabBars.buttons["Home"].tap(); app.buttons["Settings"].firstMatch.tap()
        let account = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Account'")).firstMatch
        for _ in 0..<8 where !account.isHittable { app.swipeUp(velocity: .slow) }
        account.tap(); let out = app.buttons["Sign out"].firstMatch; XCTAssertTrue(out.waitForExistence(timeout: 8)); sleep(1); out.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Sign out?'")).firstMatch.waitForExistence(timeout: 12), "No confirmation"); sleep(1)
        app.buttons.matching(identifier: "Sign out").allElementsBoundByIndex.first { $0.isHittable }?.tap(); sleep(3)
    }
    private func arguments(_ calendar: String?, as who: Someone?) -> [String] {
        var a = arguments(calendar); let i = a.firstIndex(of: "-localToken")!
        if let who { a[i + 1] = who.token } else { a.removeSubrange(i...(i + 1)) }
        return a
    }
    private func arguments(_ calendar: String?, access: String = "yes", pro: Bool = false, dated: Bool = true, also: [String] = []) -> [String] {
        ["-api", Self.api, "-localToken", me.token, "-onboarded", "YES", "-whatsnew.seen", "1.3.6", "-pro.nudge", "<7b226f70656e696e6773223a312c22726174696e67223a66616c73657d>", "-asked.sharePhotos", "YES", "-asked.account", "YES", "-tripAccess", access, "-tab", "trips", "-askYes"] + (calendar.map { ["-tripCalendar", $0] } ?? []) + (pro ? ["-pro"] : []) + (also.contains("-calendarPro") ? [] : ["-calendarOpen"]) + also
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
    }
    private func head(_ s: String) -> XCUIElement { app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", s)).firstMatch }
    private func id(_ s: String) -> XCUIElement { app.descendants(matching: .any)[s].firstMatch }
    private func say(_ s: String) { let f = id("tripSentence"); XCTAssertTrue(f.waitForExistence(timeout: 8)); scrollTo(f); if app.buttons["Clear"].firstMatch.exists { app.buttons["Clear"].firstMatch.tap() } else { f.tap() }; f.typeText(s) }   // what was said before is still there
    private func ask(_ q: String) { let f = id("ask.field"); XCTAssertTrue(f.waitForExistence(timeout: 12)); f.tap(); XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5)); app.typeText(q + "\n") }   // into what has the keyboard: the name is also on the hint inside the box
    private func tokyo(_ name: String) {
        say("Tokyo, 3 to 8 April"); (app.buttons["Change my trip"].exists ? app.buttons["Change my trip"] : app.buttons["Plan my trip"]).tap()
        XCTAssertTrue(app.buttons["See Chili Pro"].waitForExistence(timeout: 15), "A second country was free"); shot(name)
    }
    private func row(_ name: String) -> XCUIElement { let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch; XCTAssertTrue(b.waitForExistence(timeout: 8), "No \(name)"); return b }
    private func build(cities: String) {
        scrollTo(app.buttons["Build my trip"]); app.buttons["Build my trip"].tap()
        for i in 0..<9 { usleep(1_100_000); shot("t5 build \(i)") }
        XCTAssertTrue(app.staticTexts[cities].waitForExistence(timeout: 90), "The trip never finished")
        shot("t6 landing"); sleep(3); shot("t7 the days")
    }
    private func scrollTo(_ e: XCUIElement) { for _ in 0..<8 where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow) } }
    private func shot(_ name: String) {
        let s = app.screenshot(), a = XCTAttachment(screenshot: s); a.name = name; a.lifetime = .keepAlways; add(a)
        if let o = ProcessInfo.processInfo.environment["LOOK_OUT"] { try? s.pngRepresentation.write(to: URL(fileURLWithPath: "\(o)/\(name.replacingOccurrences(of: " ", with: "-")).png")) }
    }

    // MARK: People

    private func signIn(_ name: String) -> Someone {
        let d = raw("POST", "/auth/dev", nil, ["name": name]).1 as? [String: Any], u = d?["user"] as? [String: Any]
        return Someone(id: u?["id"] as? String ?? "", token: d?["token"] as? String ?? "")
    }
    private func log(_ p: Someone, _ name: String, _ kind: String, _ cuisine: String, _ city: String, _ country: String, _ lat: Double, _ lng: Double, dish: String? = nil) {
        let when = Date.now.addingTimeInterval(-86_400 * 20), id = "t-" + name.lowercased().replacingOccurrences(of: " ", with: "-")
        var answers = ["_day": when.formatted(.iso8601.year().month().day())]
        if let dish { answers["dishes"] = "[{\"name\":\"\(dish)\",\"qty\":1,\"star\":true}]" }
        let r = raw("PUT", "/visits/\(UUID().uuidString.lowercased())", p, ["place": ["key": id, "name": name, "experience": kind, "cuisine": cuisine, "area": "", "city": city, "country": country, "lat": lat, "lng": lng, "applePlaceId": id],
            "visitDate": when.ISO8601Format(), "verdict": 5, "moment": "Dinner", "vibes": [String](), "answers": answers, "withNames": [String]()])
        XCTAssertTrue((200..<300).contains(r.0), "\(name): \(r)")
    }
    private func raw(_ method: String, _ path: String, _ p: Someone?, _ body: [String: Any]? = nil) -> (Int, Any?) {
        var r = URLRequest(url: URL(string: Self.api + "/api/native" + path)!, timeoutInterval: 10)
        r.httpMethod = method
        if let p { r.setValue("Bearer " + p.token, forHTTPHeaderField: "Authorization") }
        if let body { r.httpBody = try? JSONSerialization.data(withJSONObject: body); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        var out: (Int, Any?) = (0, nil)
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: r) { d, res, _ in out = ((res as? HTTPURLResponse)?.statusCode ?? 0, d.flatMap { try? JSONSerialization.jsonObject(with: $0) }); done.signal() }.resume()
        _ = done.wait(timeout: .now() + 12)
        return out
    }
}
