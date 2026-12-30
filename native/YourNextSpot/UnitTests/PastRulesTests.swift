import XCTest

/// Which place was it? What names a place from the past, and what only gets asked. Every name and photo here is made up.
final class PastRulesTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)
    private func photo(_ id: String, _ minutes: Double, _ lat: Double?, _ lng: Double?, food: Bool = false, off: Double? = 10, _ lines: [String] = []) -> PastPhoto {
        PastPhoto(id: id, date: start + minutes * 60, lat: lat, lng: lng, accuracy: off, food: food, lines: lines)
    }

    func testAWholeNameOrNothing() {
        XCTAssertTrue(NameMatch.same("Zuma", "Zuma Dubai", area: ["Dubai"]))
        XCTAssertTrue(NameMatch.same("Burnt Ends, 7 Dempsey Road", "Burnt Ends"))
        XCTAssertTrue(NameMatch.same("Joe's Pizza", "Joes Pizza"))
        XCTAssertFalse(NameMatch.same("Marina", "Marina Social"))
        XCTAssertFalse(NameMatch.same("Joe's Pizza", "Luigi's Pizza"))
    }

    func testReadInAPhoto() {
        XCTAssertTrue(NameMatch.reads(["BURNT", "ENDS"], "Burnt Ends"))
        XCTAssertTrue(NameMatch.reads(["SMOKE"], "Smoke"))
        XCTAssertFalse(NameMatch.reads(["Smoked duck 18.50", "House salad"], "Smoke"))
        XCTAssertFalse(NameMatch.reads([], "Zuma"))
    }

    func testPhotosBecomeSittings() {
        let s = PastRules.sittings([photo("a", 0, 1.3, 103.8, food: true), photo("b", 20, 1.3001, 103.8), photo("c", 25, nil, nil),
                                    photo("d", 200, 1.3, 103.8), photo("e", 210, 1.31, 103.8, food: true), photo("f", 900, nil, nil, food: true)])
        XCTAssertEqual(s.map { $0.photos.map(\.id).joined() }, ["abc", "d", "e"])
        XCTAssertEqual(PastRules.worthAsking(s).map(\.id), ["a", "e"])
        XCTAssertTrue(PastRules.sittings([photo("v", 0, 1.3, 103.8, food: true, off: 500)])[0].vague)
        // Dinner in the same spot six days running is home.
        XCTAssertTrue(PastRules.worthAsking(PastRules.sittings((0..<6).map { photo("h\($0)", Double($0) * 1440, 1.3, 103.8, food: true) })).isEmpty)
    }

    func testBeingNearestNamesNothing() {
        func at(_ id: String, _ m: Double, _ clues: Set<PastRules.Clue> = []) -> PastRules.Candidate { .init(id: id, metres: m, clues: clues) }
        XCTAssertEqual(PastRules.offer([at("a", 5), at("b", 40), at("c", 60), at("d", 90)], vague: false), [])
        XCTAssertEqual(PastRules.offer([at("b", 40), at("a", 5), at("far", 140)], vague: false).map(\.id), ["a", "b"])
        XCTAssertEqual(PastRules.offer([at("a", 5), at("read", 70, [.read]), at("c", 60), at("d", 90)], vague: false).map(\.id), ["read"])
        XCTAssertEqual(PastRules.offer([at("a", 5)], vague: true), [])
    }

    func testUntidyCalendars() {
        for (title, place) in [("Zuma 8pm", "Zuma"), ("Lunch - Zuma", "Zuma"), ("20:30 Tim Ho Wan x4", "Tim Ho Wan"), ("Dentist", nil), ("Dinner with Priya", nil),
                               ("Dinner Mum", nil), ("Team lunch", nil), ("Dinner", nil)] as [(String, String?)] {
            XCTAssertEqual(PlainBooking.name(inTitle: title), place, title)
        }
        XCTAssertEqual(PlainBooking.names(inNotes: "Your reservation at Burnt Ends is confirmed", link: nil), ["Burnt Ends"])
        XCTAssertEqual(PlainBooking.names(inNotes: nil, link: "https://www.opentable.com/r/carbone-new-york?x=1"), ["carbone new york"])
        XCTAssertEqual(PlainBooking.names(inNotes: "Join https://zoom.us/j/1", link: nil), [])
    }
}
