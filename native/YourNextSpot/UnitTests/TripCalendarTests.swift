import XCTest

/// What a calendar says about a trip, and what it doesn't.
final class TripCalendarTests: XCTestCase {
    let dubai = TimeZone(identifier: "Asia/Dubai")!, rome = TimeZone(identifier: "Europe/Rome")!
    var now: Date { at(2026, 12, 29, 9) }

    func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0, _ z: TimeZone? = nil) -> Date {
        var c = Calendar(identifier: .gregorian); c.timeZone = z ?? dubai
        return c.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }
    var n = 0
    func ev(_ t: String, _ a: Date, _ b: Date, at place: String = "", notes: String = "", shared: Bool = false) -> TripEvent {
        n += 1; return TripEvent(id: "\(n)", title: t, location: place, notes: notes, start: a, end: b, shared: shared)
    }
    /// All day from one January day to another, ending as EventKit does: a second before midnight.
    func days(_ t: String, _ a: Int, _ b: Int, at place: String = "") -> TripEvent {
        n += 1; return TripEvent(id: "\(n)", title: t, location: place, start: at(2027, 1, a, 0), end: at(2027, 1, b, 23, 59), allDay: true)
    }
    func jan(_ d: Int) -> TripDay { TripDay(2027, 1, d) }
    func out(_ t: String = "EK 91 DXB-MXP", _ d: Int = 3) -> TripEvent { ev(t, at(2027, 1, d, 8, 55), at(2027, 1, d, 12, 40, rome)) }
    func back(_ t: String = "EK 98 FCO-DXB", _ d: Int = 10) -> TripEvent { ev(t, at(2027, 1, d, 15, 25, rome), at(2027, 1, d, 23, 55)) }
    func trips(_ e: [TripEvent], _ country: String = "IT", now: Date? = nil) -> [TripFound] {
        TripCalendar.trips(TripCalendar.read(e, home: dubai), country: country, now: now ?? self.now, home: dubai)
    }
    func names(_ t: TripFound?) -> [String] { t?.cities.map(\.name) ?? [] }

    // MARK: Boss's trip: into Milan, a hotel in Milan, home from Rome

    func testTwoCitiesWithAGapAskAndNeverInvent() {
        let t = trips([out(), days("Hotel Spadari", 3, 6, at: "Via Spadari 11, 20123 Milano MI, Italy"), back()])
        XCTAssertEqual(t.count, 1)
        XCTAssertEqual(names(t.first), ["Milan", "Rome"])
        XCTAssertEqual(t[0].first, jan(3)); XCTAssertEqual(t[0].last, jan(10))
        XCTAssertEqual(t[0].nights[jan(5)]?.name, "Milan")
        XCTAssertEqual(t[0].gaps, [[jan(6), jan(7), jan(8), jan(9)]])
        let a = TripCalendar.answer(t[0], [jan(6), jan(7)], TripCity(name: "Rome", country: "IT"))
        XCTAssertEqual(a.gaps, [[jan(8), jan(9)]])
    }
    func testOneCityInAndOut() {
        let t = trips([out(), back("EK 92 MXP-DXB")])
        XCTAssertEqual(names(t.first), ["Milan"]); XCTAssertEqual(t[0].gaps, []); XCTAssertEqual(t[0].nights.count, 7)
        XCTAssertEqual(t[0].lands, at(2027, 1, 3, 12, 40, rome)); XCTAssertEqual(t[0].leaves, at(2027, 1, 10, 15, 25, rome))
    }
    func testOpenJawWithNoHotelsAsksForEveryNight() {
        let t = trips([out(), back()])
        XCTAssertEqual(names(t.first), ["Milan", "Rome"]); XCTAssertEqual(t[0].nights, [:]); XCTAssertEqual(t[0].gaps.first?.count, 7)
    }
    func testATrainPlacesTheNights() {
        let t = trips([out(), ev("Train to Rome", at(2027, 1, 6, 10, 0, rome), at(2027, 1, 6, 13, 10, rome), at: "Milano Centrale"), back()])
        XCTAssertEqual(t.count, 1); XCTAssertEqual(t[0].gaps, [])
        XCTAssertEqual(t[0].nights[jan(5)]?.name, "Milan"); XCTAssertEqual(t[0].nights[jan(6)]?.name, "Rome")
    }
    func testNoCalendar() { XCTAssertEqual(trips([]), []) }
    func testNothingToThatCountry() { XCTAssertEqual(trips([out(), back()], "JP"), []) }

    // MARK: Which trip, and whose

    func testTwoTripsToOneCountry() {
        let t = trips([out(), back("EK 92 MXP-DXB"), ev("EK 97 DXB-FCO", at(2027, 3, 5, 9), at(2027, 3, 5, 12, 30, rome)), ev("EK 98 FCO-DXB", at(2027, 3, 9, 15, 0, rome), at(2027, 3, 9, 23, 0))])
        XCTAssertEqual(t.map { names($0) }, [["Milan"], ["Rome"]])
    }
    func testOneWay() {
        let t = trips([out()])
        XCTAssertEqual(t.count, 1); XCTAssertNil(t[0].last); XCTAssertEqual(names(t[0]), ["Milan"])
    }
    func testAlreadyThere() {
        let t = trips([out(), back("EK 92 MXP-DXB")], now: at(2027, 1, 6, 9))
        XCTAssertEqual(t.count, 1)
        XCTAssertEqual(trips([out(), back("EK 92 MXP-DXB")], now: at(2027, 1, 12, 9)), [])
    }
    func testAnotherTimeZone() {
        // Lands at 00:30 in Tokyo on the 4th, which is still the 3rd in Dubai.
        let t = trips([ev("Flight to Tokyo", at(2027, 1, 3, 9), at(2027, 1, 4, 0, 30, TimeZone(identifier: "Asia/Tokyo")!), at: "Dubai (DXB)")], "JP")
        XCTAssertEqual(t.first?.first, jan(4))
    }
    func testSomeoneElsesFlightIsAsked() {
        XCTAssertTrue(trips([ev("EK 91 DXB-MXP", at(2027, 1, 3, 9), at(2027, 1, 3, 12, 40, rome), shared: true)])[0].maybeNotYours)
        for s in ["Ana's flight to Milan", "Vuelo de Ana a Milán", "Dad flight to Milan"] {
            XCTAssertTrue(trips([ev(s, at(2027, 1, 3, 9), at(2027, 1, 3, 12))]).first?.maybeNotYours ?? false, s)
        }
        XCTAssertFalse(trips([out()])[0].maybeNotYours)
        XCTAssertFalse(trips([ev("Vuelo de Dubái a Milán", at(2027, 1, 3, 9), at(2027, 1, 3, 12))])[0].maybeNotYours)
    }

    // MARK: How flights, hotels and tables are written

    func testFlightStyles() {
        for (title, place, notes) in [("Flight to Milan", "Dubai DXB", ""), ("Flight to Milan (EK 91)", "", ""), ("EK 91 DXB-MXP", "", ""), ("DXB → MXP", "", ""), ("✈ Dubai to Milan", "", ""),
                                      ("Vuelo a Milán", "", ""), ("Vuelo Dubái - Milán", "", ""), ("Voo para Milão", "", ""), ("Lot do Mediolanu", "", "DXB MXP"), ("Emirates EK91", "Dubai DXB", "DXB 08:55 - MXP 12:40"),
                                      ("Flight from Dubai to Milan", "", ""), ("Fly to Milan", "", "")] {
            let r = TripCalendar.read([ev(title, at(2027, 1, 3, 9), at(2027, 1, 3, 13), at: place, notes: notes)], home: dubai)
            XCTAssertEqual(r.rides.first?.to.name, "Milan", title)
        }
    }
    func testNotFlights() {
        for t in ["Wine flight with Sam", "Personal training", "Train legs at the gym", "Flight club", "Nice lunch", "Meet Milan about the deck", "Call FCO legal", "Check in for flight to Milan"] {
            XCTAssertEqual(TripCalendar.read([ev(t, at(2027, 1, 3, 9), at(2027, 1, 3, 10))], home: dubai).rides, [], t)
        }
    }
    func testStays() {
        let r = TripCalendar.read([days("Airbnb Trastevere", 6, 9, at: "Via della Scala, Roma"), ev("Check-in: Hotel Danieli", at(2027, 1, 9, 15, 0, rome), at(2027, 1, 9, 16, 0, rome), at: "Riva degli Schiavoni, Venezia"),
                                   ev("Check-out Hotel Danieli", at(2027, 1, 11, 11, 0, rome), at(2027, 1, 11, 12, 0, rome), at: "Venezia"), days("Hotel Lisboa", 20, 22, at: "Lisboa")], home: dubai)
        XCTAssertEqual(r.stays.map { $0.city?.name }, ["Rome", "Venice", "Lisbon"])
        XCTAssertEqual(r.stays[0].checkOut, jan(9)); XCTAssertEqual(r.stays[1].checkOut, jan(11))
    }
    func testTablesAndMeetings() {
        let t = trips([out(), back("EK 92 MXP-DXB"), ev("Dinner at Trippa", at(2027, 1, 4, 20, 0, rome), at(2027, 1, 4, 22, 0, rome)), ev("Cena en Ratanà", at(2027, 1, 5, 20, 30, rome), at(2027, 1, 5, 22, 0, rome)),
                       ev("Board call", at(2027, 1, 6, 12, 30, rome), at(2027, 1, 6, 14, 30, rome)), ev("Dentist", at(2027, 1, 20, 12), at(2027, 1, 20, 13))])
        XCTAssertEqual(t[0].tables.map(\.name), ["Trippa", "Ratanà"]); XCTAssertEqual(t[0].busy.count, 1)
    }
    func testHotelsWithNoFlights() {
        let t = trips([days("Hotel Milano Scala", 3, 6, at: "Milano"), days("Hotel de Russie", 6, 9, at: "Roma")])
        XCTAssertEqual(t.count, 1); XCTAssertEqual(names(t[0]), ["Milan", "Rome"]); XCTAssertEqual(t[0].last, jan(9)); XCTAssertEqual(t[0].gaps, [])
    }
    func testAHotelForPartOfTheTimeStillAsksAboutTheRest() {
        let t = trips([out(), days("Hotel Spadari", 3, 6, at: "Milano"), back("EK 92 MXP-DXB")])
        XCTAssertEqual(t[0].gaps, [[jan(6), jan(7), jan(8), jan(9)]])
    }
    func testAnotherCountrysHotelIsntPartOfIt() {
        XCTAssertEqual(names(trips([out(), days("Hotel Adlon", 5, 7, at: "Berlin"), back("EK 92 MXP-DXB")]).first), ["Milan"])
    }

    // MARK: Offered before anybody asks

    /// Boss's calendar on 31 December: an invitation from the airline, and nothing typed.
    func testAFlightInTheCalendarIsATripToOffer() {
        let dubai = TimeZone(identifier: "Asia/Dubai")!, india = TimeZone(identifier: "Asia/Kolkata")!, now = at(2026, 12, 31, 16, 40, dubai)
        let there = ev("IndiGo flight from Dubai to Delhi", at(2027, 1, 2, 11, 25, dubai), at(2027, 1, 2, 16, 10, india), shared: true)
        func offers(_ e: [TripEvent], _ now: Date, _ z: TimeZone) -> [TripFound] { TripCalendar.ahead(TripCalendar.read(e, home: z), now: now, home: z) }
        let one = offers([there], now, dubai)
        XCTAssertEqual(one.map(\.country), ["IN"]); XCTAssertEqual(names(one.first), ["Delhi"]); XCTAssertEqual(one.first?.first, jan(2)); XCTAssertNil(one.first?.last)
        // On to Mumbai and home again: one trip, both cities, and every night has one. Going home isn't a trip.
        let on = ev("6E 5047 DEL-BOM", at(2027, 1, 14, 9, 0, india), at(2027, 1, 14, 11, 15, india)), home = ev("6E 1461 BOM-DXB", at(2027, 1, 18, 9, 0, india), at(2027, 1, 18, 11, 0, dubai))
        let all = offers([there, on, home], now, dubai)
        XCTAssertEqual(all.count, 1); XCTAssertEqual(names(all.first), ["Delhi", "Mumbai"]); XCTAssertEqual(all.first?.last, jan(18)); XCTAssertEqual(all.first?.gaps, [])
        XCTAssertEqual(all.first.map { TripCalendar.legs($0).map(\.nights) }, [12, 4])
        // Already in Delhi, on Delhi's clock: the way home still isn't one.
        XCTAssertEqual(offers([there, on, home], at(2027, 1, 5, 12, 0, india), india), [])
        XCTAssertEqual(offers([], now, dubai), [])
    }
    /// The last flight says where they are from then on, once it's known when they leave.
    func testTheLastCityLastsUntilTheyLeave() {
        let india = TimeZone(identifier: "Asia/Kolkata")!
        var t = trips([ev("EK 510 DXB-DEL", at(2027, 1, 2, 9), at(2027, 1, 2, 14, 0, india)), ev("6E 5047 DEL-BOM", at(2027, 1, 14, 9, 0, india), at(2027, 1, 14, 11, 0, india))], "IN")[0]
        XCTAssertNil(t.last)
        t.last = jan(18); TripCalendar.place(&t, home: dubai)
        XCTAssertEqual(t.gaps, []); XCTAssertEqual(TripCalendar.legs(t).map(\.nights), [12, 4])
    }
    /// Friday's lunch at home, every week, turned up in Lisbon as "Already booked" at nine in the morning.
    func testAWeeklyLunchAtHomeStaysHome() {
        func tables(_ change: (inout TripEvent) -> Void) -> Int {
            var e = ev("Lunch with Sam", at(2027, 1, 6, 13), at(2027, 1, 6, 14)); change(&e)
            return trips([out(), back(), e])[0].tables.count
        }
        XCTAssertEqual(tables { $0.repeats = true }, 0)
        XCTAssertEqual(tables { $0.repeats = true; $0.location = "Dubai" }, 0)
        // Once, or in a city of the trip: it's part of it.
        XCTAssertEqual(tables { _ in }, 1)
        XCTAssertEqual(tables { $0.repeats = true; $0.location = "Rome" }, 1)
    }
}
