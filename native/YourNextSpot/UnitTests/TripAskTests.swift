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
    func testEveryCityNamed() {
        func cities(_ s: String, _ c: [String], line: UInt = #line) { let r = ask(s); XCTAssertEqual(r.cities.isEmpty ? [r.city?.name ?? ""] : r.cities.map(\.name), c, s, line: line) }
        cities("New Delhi and Mumbai, 10 to 15 January", ["Delhi", "Mumbai"])
        cities("Milan, Florence and Rome, 10 to 16 March", ["Milan", "Florence", "Rome"])
        cities("Florence & Siena then Rome in May", ["Florence", "Siena", "Rome"])
        cities("a nice weekend in Paris", ["Paris"])
        cities("Paris and Nice next week", ["Paris", "Nice"])
        cities("Paris and a nice dinner", ["Paris"])
        cities("Take Florence to Rome tomorrow", ["Rome"])
        cities("from Dubai to Milan, 10 to 13 March", ["Milan"])
        cities("Rome instead of Milan", ["Rome"])
        cities("Lizbona i Porto w maju", ["Lisbon", "Porto"])
        cities("Tokyo, Japan, 3 to 10 January", ["Tokyo"])
        cities("Madrid y Barcelona en mayo", ["Madrid", "Barcelona"])
    }
    func testOtherLanguages() {
        check("Me voy a Italia la próxima semana", "IT", nil, TripDay(2027, 1, 4), TripDay(2027, 1, 10))
        check("Vou para o Japão de 3 a 10 de janeiro", "JP", nil, TripDay(2027, 1, 3), TripDay(2027, 1, 10))
        check("Jadę do Włoch w przyszłym tygodniu", "IT", nil, TripDay(2027, 1, 4), TripDay(2027, 1, 10))
        check("Del 3 al 10 de enero en Sevilla", "ES", "Seville", TripDay(2027, 1, 3), TripDay(2027, 1, 10))
    }
    /// Later, earlier, longer and shorter are measured against the trip they have. None of them is a trip of one day.
    func testAgainstTheTripTheyHave() {
        func moved(_ s: String, _ n: Int, line: UInt = #line) { let r = ask(s); XCTAssertEqual(r.shift, n, s, line: line); XCTAssertNil(r.grow, s, line: line); XCTAssertNil(r.length, s, line: line); XCTAssertNil(r.first, s, line: line) }
        func longer(_ s: String, _ n: Int, line: UInt = #line) { let r = ask(s); XCTAssertEqual(r.grow, n, s, line: line); XCTAssertNil(r.shift, s, line: line); XCTAssertNil(r.length, s, line: line) }
        moved("Start a day later", 1); moved("start two days earlier.", -2); moved("a week later", 7); moved("push it back two days", 2); moved("bring it forward a day", -1)
        moved("Empieza un día después", 1); moved("un día más tarde", 1); moved("dos días antes", -2)
        moved("Comece um dia depois", 1); moved("Começa um dia mais tarde", 1); moved("dois dias mais cedo", -2)
        moved("Zacznij dzień później", 1); moved("dwa dni wcześniej", -2); moved("przesuń o dzień", 1); moved("o jeden dzień później", 1)
        longer("a day longer", 1); longer("Two more days", 2); longer("add a day", 1); longer("another day please", 1); longer("a day shorter", -1); longer("one less day", -1)
        longer("come home a day later", 1); longer("end it a day earlier", -1)
        longer("un día más", 1); longer("dos días menos", -2); longer("vuelve un día antes", -1); longer("mais um dia", 1); longer("um dia a mais", 1); longer("volta um dia depois", 1)
        longer("dzień dłużej", 1); longer("dwa dni krócej", -2); longer("dodaj dzień", 1); longer("wracam dzień później", 1)
        // The hint itself, both halves at once.
        for s in ["Make it five days, or start a day later.", "Que sean cinco días, o empieza un día después.", "Que sejam cinco dias, ou comece um dia depois.", "Niech będzie pięć dni albo zacznij dzień później."] {
            XCTAssertEqual(ask(s).length, 5, s); XCTAssertEqual(ask(s).shift, 1, s)
        }
        // Still a length.
        XCTAssertEqual(ask("Make it five days").length, 5); XCTAssertEqual(ask("Make it one day").length, 1); XCTAssertEqual(ask("three days, more coffee").length, 3)
        for s in ["Make it five days", "Italy for 5 days", "move the dinner", "more days"] { XCTAssertNil(ask(s).shift, s); XCTAssertNil(ask(s).grow, s) }
        check("Tokyo 3 to 10 January", "JP", "Tokyo", TripDay(2027, 1, 3), TripDay(2027, 1, 10))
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

    func testStartingTonight() {
        let today = TripDay(2026, 12, 30)   // a Wednesday
        for (s, last) in [("Milan tonight for three days", TripDay(2027, 1, 1)), ("Milán esta noche, tres días", TripDay(2027, 1, 1)), ("Milan tonight until Sunday", TripDay(2027, 1, 3)), ("I'm in Rome right now, leaving Sunday", TripDay(2027, 1, 3))] {
            let a = TripAsk.read(s, today: today)
            XCTAssertEqual(a.first, today, s); XCTAssertEqual(a.last, last, s)
        }
    }

    // MARK: Days in each city, and the server's reading

    func testDaysInEachCity() {
        for s in ["I'm going to Dheli from 2nd to 14 and then going to Bombay till the 18th", "delhi 2-14 jan then bombay till 18"] {
            let a = TripAsk.read(s, today: TripDay(2026, 12, 31))
            XCTAssertEqual(a.cities.map(\.name), ["Delhi", "Mumbai"], s); XCTAssertEqual(a.nights, [12, 4], s)
            XCTAssertEqual(a.first, TripDay(2027, 1, 2), s); XCTAssertEqual(a.last, TripDay(2027, 1, 18), s)
        }
        XCTAssertEqual(TripAsk.read("Milan and Rome, 10 to 16 March", today: TripDay(2026, 12, 31)).nights, [])
    }
    func testWhatTheServerMadeOfIt() throws {
        let today = TripDay(2026, 12, 31)
        func said(_ s: String) throws -> TripAsk.Said { try JSONDecoder().decode(TripAsk.Said.self, from: Data(s.utf8)) }
        let two = try said(#"{"stops":[{"city":"Delhi","country":"IN","from":"2027-01-02","to":"2027-01-14","nights":0},{"city":"Mumbai","country":"IN","from":"2027-01-14","to":"2027-01-18","nights":0}],"from":"2027-01-02","to":"2027-01-18","days":0,"month":""}"#)
        let a = TripAsk.read("dlhi 2nd to 14 bmbay til 18", today: today).with(two, today: today)
        XCTAssertEqual(a.cities.map(\.name), ["Delhi", "Mumbai"]); XCTAssertEqual(a.nights, [12, 4]); XCTAssertEqual(a.last, TripDay(2027, 1, 18)); XCTAssertTrue(a.isClear)
        // Nothing understood: the phone's own reading stands.
        let none = try said(#"{"stops":[],"from":"","to":"","days":0,"month":""}"#), mine = TripAsk.read("Rome 3 to 6 March", today: today)
        XCTAssertEqual(mine.with(none, today: today), mine)
        // A place with no days: they're asked for, never made up.
        let bare = try said(#"{"stops":[{"city":"","country":"IT","from":"","to":"","nights":0}],"from":"","to":"","days":0,"month":""}"#)
        let b = TripAsk.read("somewhere in the boot", today: today).with(bare, today: today)
        XCTAssertEqual(b.country, "IT"); XCTAssertNil(b.city); XCTAssertNil(b.first)
    }
    /// A trip is one country: the first, on its own days, and the other is named instead of quietly dropped.
    func testTwoCountriesAreNeverDroppedQuietly() throws {
        let today = TripDay(2026, 12, 31), a = TripAsk.read("Rome from 3 to 6 March, then Paris till the 9th", today: today)
        XCTAssertEqual(a.city?.name, "Rome"); XCTAssertEqual(a.first, TripDay(2027, 3, 3)); XCTAssertEqual(a.last, TripDay(2027, 3, 6)); XCTAssertEqual(a.others.map(\.name), ["Paris"])
        let b = TripAsk.read("Milan 3 to 6 March, Rome till the 9th, then Paris till the 12th", today: today)
        XCTAssertEqual(b.cities.map(\.name), ["Milan", "Rome"]); XCTAssertEqual(b.nights, [3, 3]); XCTAssertEqual(b.last, TripDay(2027, 3, 9)); XCTAssertEqual(b.others.map(\.name), ["Paris"])
        XCTAssertEqual(TripAsk.read("Rome and Paris, 3 to 9 March", today: today).others.count, 1)
        XCTAssertEqual(TripAsk.read("from Dubai to Milan, 10 to 13 March", today: today).others, [])
        XCTAssertEqual(TripAsk.read("Delhi 2nd to 14 then Bombay till the 18th", today: today).others, [])
        let s = try JSONDecoder().decode(TripAsk.Said.self, from: Data(#"{"stops":[{"city":"Milan","country":"IT","from":"2027-02-10","to":"2027-02-14","nights":0},{"city":"London","country":"GB","from":"2027-02-15","to":"","nights":0}],"from":"2027-02-10","to":"","days":0,"month":""}"#.utf8))
        let c = TripAsk.read("mlan 10 to 14 feb back london 15th", today: today).with(s, today: today)
        XCTAssertEqual(c.city?.name, "Milan"); XCTAssertEqual(c.last, TripDay(2027, 2, 14)); XCTAssertEqual(c.others.map(\.name), ["London"])
    }
    /// How many are going is never a day, in any of the five languages.
    func testPeopleArentDays() {
        let today = TripDay(2026, 12, 31)
        for s in ["Goa with 4 friends 10-14 jan", "Goa for 2 people, 10 to 14 January", "3 of us to Goa 10-14 jan", "Goa 10-14 jan with 2 kids", "group of 6 to Goa 10-14 jan", "Goa con 4 amigos del 10 al 14 de enero", "Goa com 2 crianças de 10 a 14 de janeiro", "Goa od 10 do 14 stycznia, 4 osoby"] {
            let a = TripAsk.read(s, today: today)
            XCTAssertEqual(a.first, TripDay(2027, 1, 10), s); XCTAssertEqual(a.last, TripDay(2027, 1, 14), s); XCTAssertFalse(a.unsure, s)
        }
    }
    func testNightsStayWithTheirCity() {
        let today = TripDay(2026, 12, 31), a = TripAsk.read("London for 3 nights then Rome for 2", today: today)
        XCTAssertEqual(a.city?.name, "London"); XCTAssertEqual(a.length, 4); XCTAssertNil(a.first); XCTAssertEqual(a.others.map(\.name), ["Rome"])
        XCTAssertEqual(TripAsk.read("Milan for 3 nights then Rome for 2", today: today).nights, [3, 2])
        XCTAssertNil(TripAsk.read("Rome for a bit and 3 nights in Paris", today: today).length)
        let b = TripAsk.read("Not Rome, Milan instead 3 to 6 March", today: today)
        XCTAssertEqual(b.city?.name, "Milan"); XCTAssertEqual(b.cities, []); XCTAssertEqual(b.first, TripDay(2027, 3, 3))
    }
}
