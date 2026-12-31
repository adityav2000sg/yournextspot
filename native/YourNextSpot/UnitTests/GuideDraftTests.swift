import XCTest
@testable import GuideCore

final class GuideDraftTests: XCTestCase {
    private func v(_ key: String, _ verdict: Int, _ days: Double = 1, justMe: Bool = false, dishes: [(String, Bool)] = [], note: String = "", photos: [String] = []) -> GuideVisit {
        GuideVisit(key: key, name: key.uppercased(), kind: "restaurant", lat: 1, lng: 103, verdict: verdict, when: Date(timeIntervalSince1970: 1_800_000_000 - days * 86_400), justMe: justMe, dishes: dishes.map { ($0.0, $0.1) }, note: note, photoIds: photos)
    }
    func testBestFirstAndNothingBelowSolid() {
        XCTAssertEqual(GuideDraft.places([v("a", 3), v("b", 5), v("c", 2), v("d", 4)], .init()).map(\.key), ["b", "d", "a"])
    }
    func testALaterBadVisitTakesItOut() { XCTAssertTrue(GuideDraft.places([v("a", 5, 90), v("a", 1, 2)], .init()).isEmpty) }
    func testJustMeNeverAppears() {
        var c = GuideChoices(); c.photos = true; c.notes = true
        XCTAssertTrue(GuideDraft.places([v("a", 5, justMe: true, note: "secret", photos: ["p"])], c).isEmpty)
        // The place also has an open visit: that one shows, and nothing of the private one does.
        let p = GuideDraft.places([v("a", 5, 1, justMe: true, dishes: [("Secret soup", true)], note: "secret", photos: ["p"]), v("a", 4, 9, dishes: [("Laksa", false)])], c)
        XCTAssertEqual(p.count, 1); XCTAssertEqual(p[0].verdict, 4); XCTAssertEqual(p[0].order, "Laksa"); XCTAssertNil(p[0].note); XCTAssertNil(p[0].photoId)
    }
    func testPhotosAndNotesAreOffUntilTurnedOn() {
        let one = [v("a", 5, note: "By the window", photos: ["p1"])]
        XCTAssertNil(GuideDraft.places(one, .init())[0].photoId); XCTAssertNil(GuideDraft.places(one, .init())[0].note)
        var c = GuideChoices(); c.photos = true; c.notes = true
        XCTAssertEqual(GuideDraft.places(one, c)[0].photoId, "p1"); XCTAssertEqual(GuideDraft.places(one, c)[0].note, "By the window")
        c.notes = false; c.lines["a"] = "Ask for the corner"
        XCTAssertEqual(GuideDraft.places(one, c)[0].note, "Ask for the corner")
        c.notes = true; c.lines["a"] = ""
        XCTAssertNil(GuideDraft.places(one, c)[0].note)
    }
    func testWhatToOrder() {
        XCTAssertEqual(GuideDraft.places([v("a", 5, 1, dishes: [("Rice", false)]), v("a", 5, 2, dishes: [("Rice", false), ("Crab", true)])], .init())[0].order, "Crab")
        XCTAssertEqual(GuideDraft.places([v("a", 5, 1, dishes: [("Tea", false)]), v("a", 5, 2, dishes: [("Rice", false)]), v("a", 5, 3, dishes: [("rice", false)])], .init())[0].order?.lowercased(), "rice")
        var c = GuideChoices(); c.orders["a"] = ""
        XCTAssertNil(GuideDraft.places([v("a", 5, dishes: [("Rice", true)])], c)[0].order)
    }
    func testYourOrderHoldsAndNewOnesFollow() {
        var c = GuideChoices(); c.sequence = ["a", "b"]
        XCTAssertEqual(GuideDraft.places([v("a", 3), v("b", 5), v("n", 5)], c).map(\.key), ["a", "b", "n"])
        c.out = ["a"]; XCTAssertEqual(GuideDraft.places([v("a", 3), v("b", 5)], c).map(\.key), ["b"])
    }
    func testFreeSendsFiveAndNoPhotos() {
        var c = GuideChoices(); c.photos = true
        let all = GuideDraft.places((0..<9).map { v("k\($0)", 5, Double($0), photos: ["p\($0)"]) }, c)
        XCTAssertEqual(GuideDraft.goesOut(all, pro: false).count, 5); XCTAssertTrue(GuideDraft.goesOut(all, pro: false).allSatisfy { $0.photoId == nil })
        XCTAssertEqual(GuideDraft.goesOut(all, pro: true).count, 9); XCTAssertEqual(GuideDraft.goesOut(all, pro: true)[0].photoId, "p0")
    }
    func testAnOpenGuideOnlyEverLoses() {
        var c = GuideChoices(); c.photos = true; c.notes = true
        let before = [v("a", 5), v("b", 4, 9, dishes: [("Laksa", true)], note: "Hi", photos: ["p"])]
        let was = GuideDraft.places(before, c), known: Set = ["a", "b", "p"]
        XCTAssertEqual(GuideDraft.trimmed(was, visits: before, c, known: known), was)
        // A newer visit to b, with its own photo, note and dish, and a new place: the page stays as it was approved.
        let more = before + [v("b", 5, 1, dishes: [("Crab", true)], note: "New", photos: ["q"]), v("new", 5)]
        let t = GuideDraft.trimmed(was, visits: more, c, known: known)
        XCTAssertEqual(Set(t.map(\.key)), ["a", "b"])
        let b = t.first { $0.key == "b" }!
        XCTAssertEqual(b.photoId, "p"); XCTAssertEqual(b.note, "Hi"); XCTAssertEqual(b.order, "Laksa"); XCTAssertEqual(b.verdict, 5)
    }
    func testDeletedOrMadePrivateLeavesThePage() {
        var c = GuideChoices(); c.photos = true; c.notes = true
        let was = GuideDraft.places([v("a", 5, dishes: [("Rice", true)], note: "Hi", photos: ["p"])], c), known: Set = ["a", "p"]
        XCTAssertTrue(GuideDraft.trimmed(was, visits: [], c, known: known).isEmpty)
        XCTAssertTrue(GuideDraft.trimmed(was, visits: [v("a", 5, justMe: true, note: "Hi", photos: ["p"])], c, known: known).isEmpty)
        XCTAssertTrue(GuideDraft.trimmed(was, visits: [v("a", 2)], c, known: known).isEmpty)
        // That visit went private and another one stays: nothing of the private one is left.
        let t = GuideDraft.trimmed(was, visits: [v("a", 5, justMe: true, dishes: [("Rice", true)], note: "Hi", photos: ["p"]), v("a", 4, 9)], c, known: known)
        XCTAssertEqual(t.count, 1); XCTAssertNil(t[0].photoId); XCTAssertNil(t[0].note); XCTAssertNil(t[0].order); XCTAssertEqual(t[0].verdict, 4)
    }
    func testANewPhoneDoesntEmptyTheGuide() {
        let was = GuideDraft.places([v("a", 5), v("b", 5)], .init())
        XCTAssertEqual(GuideDraft.trimmed(was, visits: [], .init(), known: []), was)
    }
    func testPrivateOnAPhoneThatNeverSawIt() {
        XCTAssertTrue(GuideDraft.trimmed(GuideDraft.places([v("a", 5)], .init()), visits: [v("a", 5, justMe: true)], .init(), known: []).isEmpty)
    }
    func testYourOwnWordsStay() {
        var c = GuideChoices(); c.lines["a"] = "Ask for the corner"; c.orders["a"] = "The crab"
        let was = GuideDraft.places([v("a", 5)], c)
        XCTAssertEqual(GuideDraft.trimmed(was, visits: [v("a", 5)], c, known: ["a"]), was)
    }

    func testTheRestGoTwoByTwo() {
        func p(_ k: String, _ note: String? = nil) -> GuidePlace { GuidePlace(key: k, name: k, kind: "bar", verdict: 4, note: note) }
        let a = p("a"), b = p("b"), c = p("c", "Go at five"), d = p("d")
        XCTAssertEqual(GuideLayout.rows([a, b, c, d]), [.pair(a, b), .wide(c), .wide(d)])
        XCTAssertEqual(GuideLayout.rows([a, c, b, d]), [.wide(a), .wide(c), .pair(b, d)])
        XCTAssertEqual(GuideLayout.bare("The usual"), "usual"); XCTAssertEqual(GuideLayout.bare("Thept crab"), "Thept crab")
    }
    /// A café an hour away doesn't shrink the city on the map.
    func testTheMapFramesTheCity() {
        let city = [(25.20, 55.24), (25.21, 55.25), (25.19, 55.23), (25.22, 55.27)].map { (lat: $0.0, lng: $0.1) }
        XCTAssertEqual(GuideLayout.framed(city + [(24.75, 55.80)]), [0, 1, 2, 3])
        XCTAssertEqual(GuideLayout.framed(Array(city.prefix(2)) + [(24.75, 55.80)]), [0, 1, 2])
    }
}
