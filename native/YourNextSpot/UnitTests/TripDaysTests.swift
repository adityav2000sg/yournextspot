import XCTest

final class TripDaysTests: XCTestCase {
    let dubai = TimeZone(identifier: "Asia/Dubai")!, rome = TimeZone(identifier: "Europe/Rome")!
    let milan = TripCity(name: "Milan", country: "IT")
    var now: Date { jan(1).at(9, dubai) }
    func jan(_ d: Int) -> TripDay { TripDay(2027, 1, d) }
    func spot(_ n: Int, _ kind: String, _ score: Double = 5, dish: String? = nil, hit: Bool = false, mine: Int? = nil, closed: Set<Int> = [], vote: String = "guide", km: Double = 0) -> TripSpot {
        TripSpot(id: "\(kind)\(n)", name: "\(kind) \(n)", kind: kind, lat: 45.46 + km / 111, lng: 9.19, votes: [.init(kind: vote, line: "x")], score: score, dish: dish, onHitList: hit, verdict: mine, closed: closed)
    }
    var plenty: [TripSpot] { (0..<20).flatMap { [spot($0, "restaurant", 5 - Double($0) / 10), spot($0, "coffee"), spot($0, "bar")] } }
    func trip(_ a: Int = 3, _ b: Int = 6, lands: Double? = nil, leaves: Double? = nil) -> TripFound {
        var t = TripFound(country: "IT", first: jan(a), last: jan(b), lands: lands.map { jan(a).at($0, rome) }, leaves: leaves.map { jan(b).at($0, rome) })
        for d in a..<b { t.nights[jan(d)] = milan }
        t.cities = [milan]; return t
    }
    func plan(_ t: TripFound, _ s: [TripSpot]? = nil, loved: [String] = [], _ w: TripDays.Wants = .init()) -> [TripDayPlan] { TripDays.plan(t, spots: [milan: s ?? plenty], loved: loved, wants: w, now: now, home: dubai) }
    func slots(_ p: TripDayPlan?) -> [TripSlot] { p?.meals.map(\.slot) ?? [] }
    func ids(_ p: [TripDayPlan]) -> [String] { p.flatMap(\.meals).compactMap { $0.spot?.id } }

    func testFullDaysAndNoRepeats() {
        let p = plan(trip())
        XCTAssertEqual(p.count, 4); XCTAssertEqual(slots(p[1]), [.morning, .lunch, .evening]); XCTAssertEqual(Set(ids(p)).count, ids(p).count)
    }
    func testLandingAndLeaving() {
        // Lands 12:40: sits down from 14:40, too late for lunch. Leaves 15:25: at the airport by 12:25, so coffee only.
        let p = plan(trip(lands: 12.67, leaves: 15.42))
        XCTAssertEqual(slots(p.first), [.evening]); XCTAssertEqual(slots(p.last), [.morning])
    }
    func testInLateIsABar() { XCTAssertEqual(plan(trip(lands: 19.25)).first?.meals.first?.spot?.kind, "bar") }
    func testABookedTableIsKept() {
        var t = trip(); t.tables = [TripTable(id: "b", name: "Trippa", start: jan(4).at(20, rome), end: jan(4).at(22, rome))]
        let e = plan(t, plenty + [TripSpot(id: "t", name: "Trippa", kind: "restaurant", lat: 45.46, lng: 9.19, score: 99)])
        XCTAssertEqual(e[1].meals.last?.what, .booked(id: "b", name: "Trippa", at: jan(4).at(20, rome))); XCTAssertFalse(ids(e).contains("t"))
    }
    func testNothingOverAMeeting() {
        var t = trip(); t.busy = [TripBusy(id: "m", start: jan(4).at(12, rome), end: jan(4).at(15, rome))]
        XCTAssertEqual(slots(plan(t)[1]), [.morning, .evening])
        t.busy = [TripBusy(id: "m", start: jan(4).at(12, rome), end: jan(4).at(13, rome))]
        XCTAssertEqual(slots(plan(t)[1]), [.morning, .lunch, .evening])
    }
    func testNeverAgainNeverComesUp() { XCTAssertFalse(ids(plan(trip(), plenty + [spot(99, "restaurant", 50, mine: 1)])).contains("restaurant99")) }
    func testAnOldFavouriteOnce() { XCTAssertEqual(ids(plan(trip(), plenty + (90..<95).map { spot($0, "restaurant", 50, mine: 5) })).filter { $0.hasPrefix("restaurant9") && $0.count > 11 }.count, 1) }
    func testHitListFirst() { XCTAssertTrue(ids([plan(trip(), plenty + [spot(99, "restaurant", 0, hit: true)])[0]]).contains("restaurant99")) }
    func testClosedDays() {
        // The 3rd is a Sunday, the 4th a Monday.
        let p = plan(trip(3, 4), [spot(1, "restaurant", 9, closed: [1]), spot(2, "restaurant", 1)])
        XCTAssertEqual(ids([p[0]]), ["restaurant2"])
    }
    func testADishOnceAtDinner() {
        let p = plan(trip(), plenty + (90..<94).map { spot($0, "restaurant", 4, dish: "Tiramisu") }, loved: ["Tiramisu"])
        let with = p.flatMap { d in d.meals.filter { $0.spot?.dish != nil } }
        XCTAssertEqual(with.count, 1); XCTAssertEqual(with.first?.slot, .evening)
    }
    func testKnowingTheFoodChangesThePicks() {
        let s = [spot(1, "restaurant", 6, vote: "guide"), spot(2, "restaurant", 4, vote: "friend")]
        var t = trip(3, 3, lands: 15); t.nights[jan(3)] = milan
        XCTAssertEqual(ids(plan(t, s, .init(taste: .taste))), ["restaurant1"]); XCTAssertEqual(ids(plan(t, s, .init(taste: .deep))), ["restaurant2"])
    }
    func testNotATastingMenuEveryNight() {
        let dear = (50..<60).map { n in var s = spot(n, "restaurant", 30); s.pricey = true; return s }
        let days = plan(trip(), plenty + dear).map { d in d.meals.contains { $0.spot?.pricey == true } }
        XCTAssertTrue(days.contains(true))
        for (a, b) in zip(days, days.dropFirst()) { XCTAssertFalse(a && b) }
    }
    func testOneSplurgeADay() {
        let dear = (50..<60).map { n in var s = spot(n, "restaurant", 9); s.pricey = true; return s }
        for d in plan(trip(), plenty + dear) { XCTAssertLessThanOrEqual(d.meals.filter { $0.spot?.pricey == true }.count, 1) }
        XCTAssertEqual(ids([plan(trip(), dear)[1]]).count, 1)   // nothing else there: one tasting menu, never two
    }
    func testNotEnoughPlacesLeavesAMealEmpty() { XCTAssertEqual(ids(plan(trip(), [spot(1, "restaurant")])).count, 1) }
}
