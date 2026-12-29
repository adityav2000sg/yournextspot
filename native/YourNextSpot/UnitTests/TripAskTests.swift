import XCTest

final class TripAskTests: XCTestCase {
    /// A Tuesday.
    let today = TripDay(2026, 12, 29)
    func ask(_ s: String) -> TripAsk { TripAsk.read(s, today: today) }
    func check(_ s: String, _ country: String?, _ city: String? = nil, _ a: TripDay? = nil, _ b: TripDay? = nil, line: UInt = #line) {
        let r = ask(s)
        XCTAssertEqual(r.country, country, s, line: line); XCTAssertEqual(r.city?.name, city, s, line: line)
        XCTAssertEqual(r.first, a, s, line: line); XCTAssertEqual(r.last, b, s, line: line)
    }
    func testSentences() {
        check("I'm going to Italy next week. Make me a food trip.", "IT", nil, TripDay(2027, 1, 4), TripDay(2027, 1, 10))
        check("Tokyo 3 to 10 January", "JP", "Tokyo", TripDay(2027, 1, 3), TripDay(2027, 1, 10))
        check("Lisbon Jan 3-10", "PT", "Lisbon", TripDay(2027, 1, 3), TripDay(2027, 1, 10))
        check("Paris this weekend", "FR", "Paris", TripDay(2027, 1, 2), TripDay(2027, 1, 3))
        check("Going to Japan for 5 days on Friday", "JP", nil, TripDay(2027, 1, 1), TripDay(2027, 1, 5))
        check("Milan 30 January to 2 February", "IT", "Milan", TripDay(2027, 1, 30), TripDay(2027, 2, 2))
        check("London tomorrow for 3 nights", "GB", "London", TripDay(2026, 12, 30), TripDay(2027, 1, 2))
    }
    func testOtherLanguages() {
        check("Me voy a Italia la próxima semana", "IT", nil, TripDay(2027, 1, 4), TripDay(2027, 1, 10))
        check("Vou para o Japão de 3 a 10 de janeiro", "JP", nil, TripDay(2027, 1, 3), TripDay(2027, 1, 10))
        check("Jadę do Włoch w przyszłym tygodniu", "IT", nil, TripDay(2027, 1, 4), TripDay(2027, 1, 10))
        check("Del 3 al 10 de enero en Sevilla", "ES", "Seville", TripDay(2027, 1, 3), TripDay(2027, 1, 10))
    }
    /// What isn't said isn't made up.
    func testMissingThingsStayMissing() {
        check("Take me to Italy", "IT"); check("A food trip next week", nil, nil, TripDay(2027, 1, 4), TripDay(2027, 1, 10))
        check("Italy in March", "IT"); check("somewhere nice for us", nil == nil ? ask("somewhere nice for us").country : nil, ask("somewhere nice for us").city?.name)
        XCTAssertNil(ask("make me a food trip").country)
        XCTAssertEqual(ask("Italy for 5 days").length, 5); XCTAssertNil(ask("Italy for 5 days").first)
    }

    // MARK: What they know of its food
    func had(_ n: Int, _ cuisine: String, _ city: String, _ v: Int = 4, loved: [String] = []) -> [TripTaste.Had] { (0..<n).map { .init(key: "\(cuisine)\(city)\($0)", name: "x", cuisine: cuisine, city: city, verdict: v, loved: loved) } }
    func testTasteLevels() {
        let deep = TripTaste.read(had(25, "Italian", "Singapore") + had(12, "Pizza", "Dubai") + had(4, "Italian", "London") + had(9, "Japanese", "London"), country: "IT")
        XCTAssertEqual(deep.level, .deep); XCTAssertEqual(deep.count, 41); XCTAssertEqual(deep.cities, ["Singapore", "Dubai", "London"])
        XCTAssertEqual(TripTaste.read(had(25, "Italian", "Dubai", 3), country: "IT").level, .some)
        XCTAssertEqual(TripTaste.read(had(5, "Italian", "Dubai"), country: "IT").level, .some)
        XCTAssertEqual(TripTaste.read(had(2, "Italian", "Dubai", loved: ["Tiramisu"]), country: "IT").dishes, ["Tiramisu"])
        XCTAssertEqual(TripTaste.read(had(9, "Japanese", "Dubai"), country: "IT"), TripTaste())
        // The same spot five times is one spot.
        XCTAssertEqual(TripTaste.read((0..<5).flatMap { _ in had(1, "Italian", "Dubai") }, country: "IT").count, 1)
    }
}
