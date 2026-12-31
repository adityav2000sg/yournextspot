import XCTest

/// Days that fit the clock and the calendar.
final class TripFitTests: XCTestCase {
    let dubai = TimeZone(identifier: "Asia/Dubai")!, india = TimeZone(identifier: "Asia/Kolkata")!
    let mumbai = TripCity(name: "Mumbai", country: "IN", lat: 19.0, lng: 72.83)
    /// A hotel in Colaba, and an office up in BKC, about 15 km apart.
    let taj = TripPoint(lat: 18.9217, lng: 72.8330), bkc = TripPoint(lat: 19.0660, lng: 72.8650)
    func jan(_ d: Int) -> TripDay { TripDay(2027, 1, d) }
    func at(_ d: Int, _ h: Double) -> Date { jan(d).at(h, india) }
    func spot(_ id: String, _ kind: String, _ p: TripPoint, _ score: Double = 5, north km: Double = 0, hit: Bool = false) -> TripSpot {
        TripSpot(id: id, name: id, kind: kind, lat: p.lat + km / 111, lng: p.lng + 0.002, votes: [.init(kind: "guide", line: "x")], score: score, onHitList: hit)
    }
    /// The city's best are in the middle of town, and there's something decent beside both.
    var pool: [TripSpot] {
        let mid = TripPoint(lat: 19.0, lng: 72.83)
        return (0..<12).flatMap { [spot("r\($0)", "restaurant", mid, 9), spot("c\($0)", "coffee", mid, 9), spot("b\($0)", "bar", mid, 9)] }
            + [spot("cafe by taj", "coffee", taj, 4, north: 0.5), spot("bar by taj", "bar", taj, 4, north: 0.4), spot("lunch by taj", "restaurant", taj, 4, north: 0.3), spot("lunch by bkc", "restaurant", bkc, 4, north: 0.6), spot("cafe by bkc", "coffee", bkc, 4, north: 0.6)]
    }
    func trip(_ a: Int, _ b: Int, tables: [TripTable] = [], busy: [TripBusy] = []) -> TripFound {
        var t = TripFound(country: "IN", first: jan(a), last: jan(b)); t.cities = [mumbai]; t.tables = tables; t.busy = busy
        for d in a..<max(b, a + 1) { t.nights[jan(d)] = mumbai }
        return t
    }
    func plan(_ t: TripFound, now: Date, here: TripPoint? = nil, _ p: [TripSpot]? = nil) -> [TripDayPlan] { TripDays.plan(t, spots: [mumbai: p ?? pool], now: now, home: dubai, here: here) }
    func dinner(_ d: Int, _ h: Double = 20, at p: TripPoint? = nil, id: String = "dinner") -> TripTable { TripTable(id: id, name: "Dinner with the board", start: at(d, h), end: at(d, h + 2), city: nil, lat: p?.lat, lng: p?.lng) }
    func meeting(_ d: Int, _ a: Double, _ b: Double, at p: TripPoint? = nil, id: String = "m") -> TripBusy { TripBusy(id: id, start: at(d, a), end: at(d, b), name: "Pitch", lat: p?.lat, lng: p?.lng) }
    func slots(_ p: TripDayPlan?) -> [TripSlot] { p?.meals.map(\.slot) ?? [] }
    func clock(_ m: TripMeal?) -> Double? { m?.at.map { var c = Calendar(identifier: .gregorian); c.timeZone = india; let p = c.dateComponents([.hour, .minute], from: $0); return Double(p.hour!) + Double(p.minute!) / 60 } }

    // MARK: The clock

    func testMadeAtFiveItStartsWithDinnerTonight() {
        let p = plan(trip(4, 6), now: at(4, 17))
        XCTAssertEqual(slots(p[0]), [.evening]); XCTAssertEqual(clock(p[0].meals[0]), 19.5)
        XCTAssertEqual(slots(p[1]), [.morning, .lunch, .evening])
    }
    func testAnyHourOfTheDay() {
        let want: [(Double, [TripSlot])] = [(0.5, [.morning, .lunch, .evening]), (7, [.morning, .lunch, .evening]), (10.25, [.morning, .lunch, .evening]), (11, [.lunch, .evening]), (13.75, [.lunch, .evening]), (14.25, [.evening]), (20.5, [.evening]), (21.75, [.evening]), (22.75, []), (23.9, [])]
        for (h, s) in want {
            let p = plan(trip(4, 6), now: at(4, h))
            XCTAssertEqual(slots(p[0]), s, "at \(h)")
            for m in p[0].meals { XCTAssertGreaterThanOrEqual(m.at!, at(4, h).addingTimeInterval(1800), "at \(h)") }
        }
    }
    func testLateTonightIsADrink() {
        let p = plan(trip(4, 6), now: at(4, 21.75))
        XCTAssertEqual(p[0].meals.first?.spot?.kind, "bar"); XCTAssertEqual(clock(p[0].meals.first), 22.25)
    }
    func testAOneDayTripMadeThatAfternoon() { XCTAssertEqual(slots(plan(trip(4, 4), now: at(4, 17)).first), [.evening]) }
    func testATripNextWeekIsWholeWhateverTheTimeNow() { XCTAssertEqual(slots(plan(trip(14, 16), now: at(4, 17))[0]), [.morning, .lunch, .evening]) }
    func testTonightStartsFromWhereTheyAre() {
        XCTAssertEqual(plan(trip(4, 6), now: at(4, 18), here: bkc)[0].meals.first?.spot?.id, "lunch by bkc")
        // Planning from another city: where they are now says nothing.
        XCTAssertNotEqual(plan(trip(4, 6), now: at(4, 18), here: TripPoint(lat: 25.2, lng: 55.27))[0].meals.first?.spot?.id, "lunch by bkc")
        // Hours away: they'll be somewhere else by then.
        XCTAssertNotEqual(plan(trip(4, 6), now: at(4, 15), here: bkc)[0].meals.first?.spot?.id, "lunch by bkc")
    }

    // MARK: The calendar

    func testABookedDinnerGetsACafeBesideItAndNoSecondDinner() {
        let p = plan(trip(4, 6, tables: [dinner(5, at: taj)]), now: at(4, 9))[1]
        XCTAssertEqual(slots(p), [.morning, .lunch, .afternoon, .evening])
        let cafe = p.meals[2]
        XCTAssertEqual(cafe.spot?.id, "cafe by taj"); XCTAssertEqual(clock(cafe), 18)
        XCTAssertEqual(cafe.near?.event, "dinner"); XCTAssertEqual(cafe.near?.before, true); XCTAssertEqual(cafe.near?.walk, 9)   // 540 m in a straight line
        XCTAssertNil(p.meals[3].spot)
    }
    func testABookedLunchGetsCoffeeAfterIt() {
        var l = dinner(5, 13, at: taj); l.end = at(5, 14.5)
        let p = plan(trip(4, 6, tables: [l]), now: at(4, 9))[1]
        XCTAssertEqual(slots(p), [.morning, .lunch, .afternoon, .evening]); XCTAssertEqual(p.meals[2].spot?.id, "cafe by taj"); XCTAssertEqual(p.meals[2].near?.before, false); XCTAssertEqual(clock(p.meals[2]), 15)
    }
    func testNoCafeNearbyMeansNoneIsClaimed() {
        let p = plan(trip(4, 6, tables: [dinner(5, at: taj)]), now: at(4, 9), pool.filter { $0.id != "cafe by taj" })[1]
        XCTAssertEqual(slots(p), [.morning, .lunch, .evening])
    }
    func testADinnerWithNoPlaceIsStillKept() {
        let p = plan(trip(4, 6, tables: [dinner(5)]), now: at(4, 9))[1]
        XCTAssertEqual(slots(p), [.morning, .lunch, .evening]); XCTAssertNil(p.meals[2].spot)
        // They say where it is, and now there's a café.
        var t = trip(4, 6, tables: [dinner(5)]); t.placed["dinner"] = taj
        XCTAssertEqual(plan(t, now: at(4, 9))[1].meals[2].spot?.id, "cafe by taj")
    }
    func testLunchIsWhereTheMeetingWas() {
        let p = plan(trip(4, 6, busy: [meeting(5, 10, 12, at: bkc)]), now: at(4, 9))[1]
        let l = p.meals.first { $0.slot == .lunch }
        XCTAssertEqual(l?.spot?.id, "lunch by bkc"); XCTAssertEqual(l?.near?.event, "m"); XCTAssertEqual(l?.near?.before, false); XCTAssertEqual(clock(l), 13)
    }
    func testDinnerBeforeAShow() {
        let p = plan(trip(4, 6, busy: [meeting(5, 19.5, 22, at: taj)]), now: at(4, 9))[1]
        let m = p.meals.first { $0.slot == .evening }
        XCTAssertEqual(m?.spot?.id, "lunch by taj"); XCTAssertEqual(clock(m), 18); XCTAssertEqual(m?.near?.before, true)
    }
    func testADrinkAfterALongEvening() {
        let p = plan(trip(4, 6, busy: [meeting(5, 17, 21, at: taj)]), now: at(4, 9))[1]
        let m = p.meals.first { $0.slot == .evening }
        XCTAssertEqual(m?.spot?.id, "bar by taj"); XCTAssertEqual(clock(m), 21.5)
    }
    func testNothingEverOverlaps() {
        // Every meeting of the day, at every hour: nothing planned is on top of it, or before now.
        for a in stride(from: 7.0, to: 22, by: 0.5) { for n in [0.5, 1, 2, 4.0] {
            let b = meeting(5, a, a + n, at: bkc), p = plan(trip(4, 6, tables: [dinner(5, at: taj)], busy: [b]), now: at(5, 9.4))[1]
            for m in p.meals { guard let s = m.at else { continue }
                XCTAssertGreaterThan(s, at(5, 9.4)); XCTAssertFalse(s < b.end && s.addingTimeInterval(TripFit.window(m.slot == .evening ? .late : m.slot).length * 3600) > b.start, "\(a) for \(n)") }
            let times = p.meals.compactMap { m -> Date? in if case .booked(_, _, let x) = m.what { x } else { m.at } }
            XCTAssertEqual(times, times.sorted(), "out of order at \(a) for \(n)")
        } }
    }
    func testTheOfficeAtHomeIsntNearby() {
        let p = plan(trip(4, 6, busy: [meeting(5, 11.5, 15, at: TripPoint(lat: 25.2, lng: 55.27))]), now: at(4, 9))[1]
        XCTAssertEqual(slots(p), [.morning, .lunch, .evening]); XCTAssertNil(p.fixed)
    }

    // MARK: Reading it

    private func ev(_ t: String, _ a: Date, _ b: Date, _ where_: String = "", free: Bool = false, shared: Bool = false) -> TripEvent { TripEvent(id: t, title: t, location: where_, start: a, end: b, shared: shared, free: free) }
    func testDatesTheySaidStillGetTheirCalendar() {
        let r = TripCalendar.read([ev("Dinner with the board", at(5, 20), at(5, 22), "Taj Mahal Palace, Mumbai"), ev("Pitch", at(5, 10), at(5, 12)), ev("Dentist", at(20, 10), at(20, 11)), ev("Hold", at(5, 13), at(5, 14), free: true),
                                   ev("Arsenal v Spurs", at(5, 13), at(5, 15), shared: true), ev("Drinks with Sam", at(4, 18), at(4, 19)), ev("Coffee with Ana", at(4, 16), at(4, 16.5)), ev("Table at Cafe Mondegar", at(4, 13), at(4, 14))], home: dubai)
        let t = TripCalendar.attach(r, to: trip(4, 6), home: dubai)
        XCTAssertEqual(Set(t.tables.map(\.id)), ["Dinner with the board", "Table at Cafe Mondegar"]); XCTAssertEqual(Set(t.busy.map(\.name)), ["Pitch", "Drinks with Sam", "Coffee with Ana"])
        // Drinks at six leave dinner to be planned.
        XCTAssertNotNil(plan(t, now: at(3, 9))[0].meals.last?.spot)
    }
    func testWhatCameInAfterwards() {
        let days = plan(trip(4, 6), now: at(4, 9)), new = dinner(5, at: taj)
        let c = TripFit.clashes(days, trip(4, 6, tables: [new]), now: at(4, 12), home: dubai)
        XCTAssertEqual(c.map(\.day), [jan(5)]); XCTAssertEqual(c.first?.event.id, "dinner")
        // Known when it was planned: nothing to say. In the past: nothing to say.
        let knew = plan(trip(4, 6, tables: [new]), now: at(4, 9))
        XCTAssertEqual(TripFit.clashes(knew, trip(4, 6, tables: [new]), now: at(4, 12), home: dubai), [])
        XCTAssertEqual(TripFit.clashes(days, trip(4, 6, tables: [new]), now: at(6, 12), home: dubai), [])
    }

    // MARK: What leaves the phone

    func testNothingOfTheCalendarIsInWhatGoesUp() throws {
        let t = trip(4, 6, tables: [dinner(5, at: taj, id: "secret-id")], busy: [meeting(5, 10, 12, at: bkc, id: "other-id"), meeting(4, 14, 15, at: bkc, id: "third-id")])
        let days = plan(t, now: at(4, 9))
        func text(_ d: [TripDayPlan]) throws -> String { String(decoding: try JSONEncoder().encode(d), as: UTF8.self) }
        let kept = try text(days), sent = try text(days.map(\.withoutCalendar))
        for w in ["secret-id", "other-id", "third-id", "Dinner with the board", "Pitch", "18.9217", "19.066", "72.865", "\"near\"", "\"fixed\"", "booked"] {
            XCTAssertFalse(sent.contains(w), w)
        }
        XCTAssertTrue(kept.contains("Dinner with the board"))
        XCTAssertEqual(days.map(\.withoutCalendar).flatMap(\.meals).compactMap(\.spot), days.flatMap(\.meals).compactMap(\.spot))
    }

    // MARK: Trips from before

    func testAnOlderTripStillOpens() throws {
        let old = #"{"day":{"y":2027,"m":1,"d":4},"cities":[],"meals":[{"slot":2,"city":{"name":"Mumbai","country":"IN"},"what":{"booked":{"id":"b","name":"Trishna","at":0}}}]}"#
        let d = try JSONDecoder().decode(TripDayPlan.self, from: Data(old.utf8))
        XCTAssertEqual(d.meals.first?.slot, .evening); XCTAssertNil(d.fixed); XCTAssertNil(d.meals.first?.near)
    }

    // MARK: A conference, a hotel, and what the person wants

    func testAConferenceFromNineGetsACafeOnTheWayIn() {
        let d = plan(trip(5, 6, busy: [meeting(5, 9, 17, at: bkc)]), now: at(1, 9)).first
        let c = d?.meals.first { $0.slot == .morning }
        XCTAssertEqual(c?.spot?.id, "cafe by bkc")
        XCTAssertEqual(clock(c), 7.75)
        XCTAssertEqual(c?.near?.before, true)
        XCTAssertFalse(slots(d).contains(.lunch))
    }
    func testAnEarlyConferenceGetsACafeOnTheWayOut() {
        let d = plan(trip(5, 6, busy: [meeting(5, 8, 15.5, at: bkc)]), now: at(1, 9)).first
        let c = d?.meals.first { $0.slot == .afternoon }
        XCTAssertEqual(c?.spot?.id, "cafe by bkc")
        XCTAssertEqual(clock(c), 16)
        XCTAssertEqual(c?.near?.before, false)
    }
    func testAConferenceAtElevenDoesNotGetTwoCoffees() {
        let d = plan(trip(5, 6, busy: [meeting(5, 11.5, 16, at: bkc)]), now: at(1, 9)).first
        XCTAssertEqual(d?.meals.filter { $0.spot?.kind == "coffee" }.map { $0.spot!.id }, ["cafe by bkc"])
    }
    func testAnAllDayConferenceDrawsCoffeeAndLunchButTakesNoTime() {
        let e = TripEvent(id: "conf", title: "Design conference", start: jan(5).at(0, dubai), end: jan(7).at(0, dubai), allDay: true, lat: bkc.lat, lng: bkc.lng, free: true)
        let r = TripCalendar.read([e], home: dubai)
        XCTAssertEqual(r.busy.first?.days, [jan(5), jan(6)])
        let t = TripCalendar.attach(r, to: trip(5, 8), home: dubai), p = plan(t, now: at(1, 9))
        XCTAssertEqual(slots(p.first), [.morning, .lunch, .evening])
        XCTAssertEqual(p.first?.meals.prefix(2).map { $0.spot!.id }, ["cafe by bkc", "lunch by bkc"])
        XCTAssertNotNil(p.first?.meals.first?.near)
        XCTAssertNil(p.first?.meals.last?.near)
        XCTAssertTrue(p.first { $0.day == jan(7) }!.meals.allSatisfy { $0.near == nil })
    }
    func testAnAllDayNoteWithNoPinIsNotAPlace() {
        let e = TripEvent(id: "b", title: "Mum's birthday", start: jan(5).at(0, dubai), end: jan(6).at(0, dubai), allDay: true)
        XCTAssertTrue(TripCalendar.read([e], home: dubai).busy.isEmpty)
    }
    func testTheFirstCoffeeIsNearTheHotel() {
        var t = trip(5, 7); t.stays = [TripStay(id: "h", title: "Hotel", city: mumbai, checkIn: jan(5), checkOut: jan(7), lat: taj.lat, lng: taj.lng)]
        let p = plan(t, now: at(1, 9))
        func coffee(_ d: Int) -> TripMeal? { p.first { $0.day == jan(d) }?.meals.first { $0.slot == .morning } }
        XCTAssertNil(coffee(5)?.near)
        XCTAssertEqual(coffee(6)?.spot?.id, "cafe by taj")
        XCTAssertEqual(coffee(6)?.near?.event, "h")
        // Dinner isn't tied to the hotel, and none of it leaves the phone.
        XCTAssertNil(p.first { $0.day == jan(6) }?.meals.last?.near)
        XCTAssertTrue(p.map(\.withoutCalendar).allSatisfy { $0.fixed == nil && $0.meals.allSatisfy { $0.near == nil } })
    }
    func testOnlyWhatTheyWant() {
        var w = TripDays.Wants(); w.slots = [.evening, .late]
        let p = TripDays.plan(trip(5, 6), spots: [mumbai: pool], wants: w, now: at(1, 9), home: dubai)
        XCTAssertEqual(slots(p.first), [.evening, .late])
        XCTAssertEqual(p.first?.meals.last?.spot?.kind, "bar")
        XCTAssertEqual(clock(p.first?.meals.last), 21.5)
    }
    func testATableStaysWhateverTheyWant() {
        var w = TripDays.Wants(); w.slots = [.lunch]
        let p = TripDays.plan(trip(5, 6, tables: [dinner(5, at: taj)]), spots: [mumbai: pool], wants: w, now: at(1, 9), home: dubai)
        XCTAssertEqual(slots(p.first), [.lunch, .evening])
    }
    func testNoSecondDrinkWhenDinnerIsAlreadyOne() {
        var w = TripDays.Wants(); w.slots = [.evening, .late]
        let p = TripDays.plan(trip(5, 6), spots: [mumbai: pool], wants: w, now: at(5, 21), home: dubai)
        XCTAssertEqual(p.first?.meals.count, 1)
        XCTAssertEqual(p.first?.meals.first?.spot?.kind, "bar")
    }
    func testTheirOwnHabitsAnswerFirst() {
        XCTAssertEqual(TripDays.usual([.evening]), Set(TripSlot.everyDay))
        XCTAssertEqual(TripDays.usual(Array(repeating: .evening, count: 10) + Array(repeating: .late, count: 5) + [.morning]), [.lunch, .evening, .late])
        XCTAssertEqual(TripDays.usual(Array(repeating: .afternoon, count: 6) + Array(repeating: .lunch, count: 6)), [.morning, .lunch, .evening])
    }

    // MARK: Swapping a place, and moving a night

    func testSwapsAreTheSameKindAndNew() {
        let p = plan(trip(5, 7), now: at(1, 9)), m = p[0].meals.last!
        let o = TripDays.swaps(m, on: p[0].day, in: p, from: TripDays.spare([mumbai: pool], p)), used = Set(p.flatMap(\.meals).compactMap { $0.spot?.id })
        XCTAssertGreaterThanOrEqual(o.count, 3)
        XCTAssertTrue(o.allSatisfy { $0.kind == "restaurant" && !used.contains($0.id) })
    }
    func testASwapBesideADinnerStaysBesideIt() {
        let p = plan(trip(5, 6, tables: [dinner(5, at: taj)]), now: at(1, 9)), m = p[0].meals.first { $0.slot == .afternoon }!
        let near = spot("second cafe by taj", "coffee", taj, 3, north: 0.6)
        let o = TripDays.swaps(m, on: p[0].day, in: p, from: pool + [near])
        XCTAssertEqual(o.first?.id, near.id)
        let q = TripDays.swapped(p, on: p[0].day, meal: m.id, for: near), n = q[0].meals.first { $0.slot == .afternoon }!
        XCTAssertEqual(n.spot?.id, near.id); XCTAssertEqual(n.at, m.at); XCTAssertEqual(n.near?.event, "dinner")
        // Across town it's no longer close to anything.
        XCTAssertNil(TripDays.swapped(p, on: p[0].day, meal: m.id, for: spot("far", "coffee", bkc))[0].meals.first { $0.slot == .afternoon }!.near)
        XCTAssertEqual(Array(q.dropFirst()), Array(p.dropFirst()))
        XCTAssertFalse(TripDays.same(p, q))
    }
    func testAPlaceShutThatDayIsNoSwap() {
        let p = plan(trip(5, 6), now: at(1, 9)); var s = spot("shut", "restaurant", TripPoint(lat: 19.0, lng: 72.83), 99); s.closed = [jan(5).weekday]
        XCTAssertFalse(TripDays.swaps(p[0].meals.last!, on: p[0].day, in: p, from: [s]).contains { $0.id == "shut" })
    }
    func testANewTimeIsNotANewPlan() {
        var p = plan(trip(5, 6), now: at(1, 9)); let was = p
        p[0].meals[0].at = p[0].meals[0].at?.addingTimeInterval(900)
        XCTAssertNotEqual(p, was); XCTAssertTrue(TripDays.same(p, was))
    }
    func testMovingANight() {
        let delhi = TripCity(name: "Delhi", country: "IN", lat: 28.6, lng: 77.2)
        var t = trip(4, 7); t.nights[jan(6)] = delhi; t.cities.append(delhi)
        XCTAssertEqual(TripCalendar.legs(t).map(\.nights), [2, 1])
        let less = TripCalendar.move(t, after: 0, by: -1)
        XCTAssertEqual(TripCalendar.legs(less).map(\.nights), [1, 2])
        // Never below a night, however far it's pulled.
        XCTAssertEqual(TripCalendar.legs(TripCalendar.move(t, after: 0, by: 5)).map(\.nights), [2, 1])
        XCTAssertEqual(TripCalendar.legs(TripCalendar.move(less, after: 0, by: 9)).map(\.nights), [2, 1])
        XCTAssertEqual(TripCalendar.legs(TripCalendar.move(t, after: 0, by: -9)).map(\.nights), [1, 2])
    }
    func testTheHotelOnTheirDatesStartsTheMornings() {
        let r = TripCalendar.Read(stays: [TripStay(id: "h", title: "The Taj", city: mumbai, checkIn: jan(5), checkOut: jan(8), lat: taj.lat, lng: taj.lng)])
        let t = TripCalendar.attach(r, to: trip(5, 8), home: dubai), p = plan(t, now: at(1, 9))
        XCTAssertEqual(p[1].meals.first?.spot?.id, "cafe by taj"); XCTAssertEqual(p[1].meals.first?.near?.event, "h")
    }

    // MARK: Seen on a small iPhone, 31 December

    /// A friend's "Trattoria Trippa" and a guide's "Trippa", next door to each other on the map: once in a trip, and no swap for itself.
    func testOnePlaceUnderTwoNamesIsThereOnce() {
        let mid = TripPoint(lat: 19.0, lng: 72.83)
        var a = spot("a", "restaurant", mid, 20), b = spot("b", "restaurant", mid, 19, north: 0.1); a.name = "Trattoria Trippa"; b.name = "Trippa"
        let p = plan(trip(5, 7), now: at(1, 9), pool + [a, b]), ids = p.flatMap(\.meals).compactMap { $0.spot?.id }
        XCTAssertTrue(ids.contains("a")); XCTAssertFalse(ids.contains("b"))
        let day = p.first { $0.meals.contains { $0.spot?.id == "a" } }!, m = day.meals.first { $0.spot?.id == "a" }!
        XCTAssertFalse(TripDays.swaps(m, on: day.day, in: p, from: [b]).contains { $0.id == "b" })
        XCTAssertFalse(TripDays.twins("Trippa", 19, 72.83, "Trippa", 19.02, 72.83), "Two branches")
        XCTAssertFalse(TripDays.twins("Bar Basso", 19, 72.83, "Bar Luce", 19, 72.83)); XCTAssertFalse(TripDays.twins("The Coffee Bar", 19, 72.83, "Restaurant", 19, 72.83))
        XCTAssertTrue(TripDays.twins("Café Loste", 19, 72.83, "Loste Cafe", 19, 72.83))
    }
    /// Five in the afternoon in Dubai is half past six in Mumbai, but nobody's there for dinner by then.
    func testAPhoneOnAnotherClockIsNotThereYet() {
        let now = at(4, 17)
        XCTAssertEqual(TripFit.there(now, home: india, city: india, lands: nil), now)
        XCTAssertEqual(TripFit.there(now, home: dubai, city: india, lands: nil).timeIntervalSince(now), 4.5 * 3600)
        XCTAssertEqual(TripFit.there(now, home: dubai, city: india, lands: now), now, "The flight says when")
        XCTAssertEqual(TripFit.there(now, home: TimeZone(secondsFromGMT: -8 * 3600)!, city: TimeZone(secondsFromGMT: 13 * 3600)!, lands: nil).timeIntervalSince(now), 6 * 3600, "Round the other way")
    }
    /// A plain café five minutes from the dinner beats a famous one an hour's walk away.
    func testTheCafeBesideADinnerIsReallyClose() {
        let p = plan(trip(5, 6, tables: [dinner(5, at: taj)]), now: at(1, 9), pool + [spot("famous", "coffee", taj, 30, north: 3.5)])
        XCTAssertEqual(p[0].meals.first { $0.slot == .afternoon }?.spot?.id, "cafe by taj")
    }

    // MARK: The calendar, once the trip is there

    func testADinnerBookedLaterIsNews() {
        let days = plan(trip(5, 7), now: at(1, 9)), r = TripCalendar.Read(tables: [dinner(6, at: taj)])
        XCTAssertEqual(TripFit.news(days, r, now: at(1, 9), home: dubai).map(\.event.id), ["dinner"])
        XCTAssertEqual(TripFit.live(days, r, home: dubai)[jan(6)]?.map(\.id), ["dinner"]); XCTAssertEqual(TripFit.live(days, r, home: dubai)[jan(5)], [])
        // Planned with it: nothing new. Over already: nothing to plan around.
        XCTAssertEqual(TripFit.news(plan(trip(5, 7, tables: [dinner(6, at: taj)]), now: at(1, 9)), r, now: at(1, 9), home: dubai).map(\.event.id), [])
        XCTAssertEqual(TripFit.news(days, r, now: at(6, 21), home: dubai).map(\.event.id), [])
    }
    func testAMeetingOverLunchIsNewsAndAnEarlyOneIsNot() {
        let days = plan(trip(5, 7), now: at(1, 9))
        XCTAssertEqual(TripFit.news(days, TripCalendar.Read(busy: [meeting(6, 12.5, 14)]), now: at(1, 9), home: dubai).map(\.event.id), ["m"])
        XCTAssertEqual(TripFit.news(days, TripCalendar.Read(busy: [meeting(6, 7, 7.5)]), now: at(1, 9), home: dubai).map(\.event.id), [])
        // In another city, on the phone's own days: not there.
        XCTAssertEqual(TripFit.news(days, TripCalendar.Read(busy: [meeting(6, 12.5, 14, at: TripPoint(lat: 25.2, lng: 55.27))]), now: at(1, 9), home: dubai).map(\.event.id), [])
    }

    func testAMonthInWeeks() {
        let jan = TripFit.weeks(TripDay(2027, 1, 9), from: 2)   // 1 January 2027 is a Friday
        XCTAssertEqual(jan.count, 5); XCTAssertTrue(jan.allSatisfy { $0.count == 7 })
        XCTAssertEqual(jan[0], [nil, nil, nil, nil, TripDay(2027, 1, 1), TripDay(2027, 1, 2), TripDay(2027, 1, 3)])
        XCTAssertEqual(jan[4][6], TripDay(2027, 1, 31))
        XCTAssertEqual(TripFit.weeks(TripDay(2027, 2, 1), from: 2).count, 4); XCTAssertEqual(TripFit.weeks(TripDay(2027, 1, 1), from: 1).count, 6)
        XCTAssertEqual(TripFit.weekdays(2), [2, 3, 4, 5, 6, 7, 1]); XCTAssertEqual(TripFit.weekdays(7).first, 7)
        XCTAssertEqual(TripFit.month(TripDay(2027, 1, 1), -1), TripDay(2026, 12, 1)); XCTAssertEqual(TripFit.month(TripDay(2026, 12, 1), 1), TripDay(2027, 1, 1))
    }

    func testThingsAtTheSameTimeStandSideBySide() {
        func l(_ a: [(Double, Double)]) -> [String] { TripFit.lanes(a).map { "\($0.lane)/\($0.of)" } }
        XCTAssertEqual(l([]), []); XCTAssertEqual(l([(9, 10), (10, 11), (13, 14)]), ["0/1", "0/1", "0/1"])
        XCTAssertEqual(l([(9, 17), (10, 11), (12, 13), (18, 19)]), ["0/2", "1/2", "1/2", "0/1"])
        XCTAssertEqual(l([(9, 12), (9, 12), (10, 11)]), ["0/3", "1/3", "2/3"])
    }

    func testOnlyTheDayWithTheNewDinnerChanges() {
        let old = plan(trip(5, 8), now: at(1, 9)), t = trip(5, 8, tables: [dinner(6, at: taj)]), r = TripCalendar.Read(tables: [dinner(6, at: taj)])
        let fresh = Set(TripFit.news(old, r, now: at(1, 9), home: dubai).map(\.day)); XCTAssertEqual(fresh, [jan(6)])
        let new = TripDays.only(plan(t, now: at(1, 9), TripDays.without(pool, fresh, old)), fresh, else: old)
        for (a, b) in zip(old, new) where a.day != jan(6) { XCTAssertEqual(a, b) }
        XCTAssertTrue(new[1].meals.contains { if case .booked = $0.what { true } else { false } })
        let ids = new.flatMap(\.meals).compactMap { $0.spot?.id }; XCTAssertEqual(ids.count, Set(ids).count, "Somewhere twice")
        XCTAssertTrue(TripFit.news(new, r, now: at(1, 9), home: dubai).isEmpty, "Said again")
    }
}
