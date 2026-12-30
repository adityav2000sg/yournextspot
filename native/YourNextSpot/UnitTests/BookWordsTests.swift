import XCTest

/// "Book Zuma for 4 tomorrow at 7", read on the phone, and what's put in each booking page's address.
final class BookWordsTests: XCTestCase {
    /// Tuesday 29 December 2026.
    private let today = TripDay(2026, 12, 29)
    private func check(_ q: String, _ what: BookingAsk.What, _ place: String, _ day: String?, _ clock: String?, _ party: Int, line: UInt = #line) {
        guard let a = BookingAsk.read(q, today: today) else { return XCTFail("Not read as a booking: \(q)", line: line) }
        XCTAssertEqual(a.what, what, q, line: line); XCTAssertEqual(a.place, place, q, line: line)
        XCTAssertEqual(a.want.day?.description, day, q, line: line); XCTAssertEqual(a.want.clock, clock, q, line: line); XCTAssertEqual(a.want.party, party, q, line: line)
    }
    func testBookingsInEnglish() {
        check("Book Zuma for 4 tomorrow at 7", .new, "Zuma", "2026-12-30", "19:00", 4)
        check("hey Chili, book this restaurant for me for like 7 p.m. for 4 people tomorrow", .new, "", "2026-12-30", "19:00", 4)
        check("Book Bar Cicheti for 4 tomorrow at 7", .new, "Bar Cicheti", "2026-12-30", "19:00", 4)
        check("table for two at Burnt Ends tonight 8:30", .new, "Burnt Ends", "2026-12-29", "20:30", 2)
        check("get us a table at Orfali Bros on Friday", .new, "Orfali Bros", "2027-01-01", nil, 0)
        check("Reserve Tom & Serg for 5 people, Sunday 10am", .new, "Tom & Serg", "2027-01-03", "10:00", 5)
        check("book zuma for 4 on 3 January at 7", .new, "zuma", "2027-01-03", "19:00", 4)
        check("Book The Coconut Club for me and three friends at half past eight", .new, "The Coconut Club", nil, "20:30", 4)
        check("book breakfast at Clinton St for 2 at 9", .new, "Clinton St", nil, "09:00", 2)
        check("Book lunch at Cicheti at noon", .new, "Cicheti", nil, "12:00", 0)
        check("book a table", .new, "", nil, nil, 0)
        check("move my table at Zuma to 9", .change, "Zuma", nil, "21:00", 0)
        check("Cancel my table at Orfali Bros", .cancel, "Orfali Bros", nil, nil, 0)
        check("cancel the reservation tomorrow", .cancel, "", "2026-12-30", nil, 0)
        check("When is my table at Odette?", .show, "Odette", nil, nil, 0)
        check("What have I booked?", .show, "", nil, nil, 0)
    }
    func testBookingsInTheOtherLanguages() {
        check("Resérvame Ichiran para 3 mañana a las 9 de la noche", .new, "Ichiran", "2026-12-30", "21:00", 3)
        check("Reserva una mesa en Casa Lucio para dos el viernes", .new, "Casa Lucio", "2027-01-01", nil, 2)
        check("Cancela mi reserva en Casa Lucio", .cancel, "Casa Lucio", nil, nil, 0)
        check("Reserva uma mesa no Ramiro para 4 hoje às 20h", .new, "Ramiro", "2026-12-29", "20:00", 4)
        check("Zarezerwuj stolik w Soul Kitchen dla 2 osób jutro o 19", .new, "Soul Kitchen", "2026-12-30", "19:00", 2)
        check("Odwołaj moją rezerwację w Soul Kitchen", .cancel, "Soul Kitchen", nil, nil, 0)
    }
    func testNotABooking() {
        for q in ["dinner for four tonight at 8", "do I need to book for Dishoom?", "book me a hotel in Rome", "book me a flight to Tokyo", "the last place I booked with Priya", "where can I get coffee", "that hummus I had last year", "reserva un hotel en Roma"] {
            XCTAssertNil(BookingAsk.read(q, today: today), q)
        }
    }

    private let want = TableWant(day: TripDay(2027, 1, 8), minutes: 19 * 60, party: 4)
    private func filled(_ s: String) -> String { BookingPage.filled(URL(string: s)!, want).absoluteString }
    func testPagesThatTakeTheDetails() {
        XCTAssertEqual(filled("https://www.opentable.com/restref/client?rid=123&restref=123&partysize=2"), "https://www.opentable.com/restref/client?rid=123&restref=123&partysize=4&datetime=2027-01-08T19:00")
        XCTAssertEqual(filled("https://www.opentable.ae/r/zuma-dubai"), "https://www.opentable.ae/r/zuma-dubai?covers=4&dateTime=2027-01-08T19:00")
        XCTAssertEqual(filled("https://www.opentable.com/widget/reservation/loader?rid=77&type=standard"), "https://www.opentable.com/restref/client?rid=77&restref=77&partysize=4&datetime=2027-01-08T19:00")
        XCTAssertEqual(filled("https://resy.com/cities/sg/venues/x?date=2026-01-01&seats=2"), "https://resy.com/cities/sg/venues/x?seats=4&date=2027-01-08")
        XCTAssertEqual(filled("https://www.sevenrooms.com/explore/zuma/reservations/create/search"), "https://www.sevenrooms.com/explore/zuma/reservations/create/search?party_size=4&date=2027-01-08&start_time=19:00")
        let search = "https://www.sevenrooms.com/explore/lpmdubai/reservations/create/search/?party_size=4&date=2027-01-08&start_time=19:00"
        for s in ["lpmdubai", "lpmdubai/ig", "lpmdubai/", "lpmdubai?venues=lpmdubai%2Clpmabudhabi", "lpmdubai?tracking=site"] { XCTAssertEqual(filled("https://www.sevenrooms.com/reservations/" + s), search) }
        XCTAssertTrue(filled("https://www.sevenrooms.com/reservations/lpmgroup?venues=lpmdubai%2Clpmabudhabi").hasPrefix("https://www.sevenrooms.com/reservations/lpmgroup?"))
        XCTAssertFalse(BookingPage.takesTime(URL(string: "https://resy.com/x")!)); XCTAssertTrue(BookingPage.takesTime(URL(string: "https://www.opentable.com/r/x")!))
        XCTAssertEqual(filled("https://bookings.zenchef.com/results?rid=9"), "https://bookings.zenchef.com/results?rid=9&pax=4&day=2027-01-08&slot=19:00")
        XCTAssertEqual(filled("https://booking.resdiary.com/widget/Standard/Place/1"), "https://booking.resdiary.com/widget/Standard/Place/1?partySize=4&date=2027-01-08&time=19:00")
    }
    func testPagesThatDoNotStayAsTheyWere() {
        for s in ["https://www.tablecheck.com/en/shops/odette/reserve", "https://their-own-site.com/book?x=1", "https://notresy.com/x"] {
            XCTAssertEqual(filled(s), s); XCTAssertFalse(BookingPage.fills(URL(string: s)!), s)
        }
        // Nothing half said is put in.
        XCTAssertEqual(BookingPage.filled(URL(string: "https://resy.com/x")!, TableWant(day: nil, minutes: 60, party: 2)).absoluteString, "https://resy.com/x")
    }

    func testWhatsAppNumbers() {
        XCTAssertEqual(BookingChat.number(in: #"<a href="https://wa.me/971501234567?text=Hi">"#), "971501234567")
        XCTAssertEqual(BookingChat.number(in: #"<a href="https://api.whatsapp.com/send?text=x&amp;phone=+6591234567">"#), "6591234567")
        XCTAssertEqual(BookingChat.number(in: #"{"u":"https:\/\/wa.me\/6591234567"}"#), "6591234567")
        // Share buttons.
        XCTAssertNil(BookingChat.number(in: #"<a href="https://wa.me/?text=Look">"#))
        XCTAssertNil(BookingChat.number(in: #"<a href="https://api.whatsapp.com/send?text=https://x.com/12345678901">"#))
        XCTAssertEqual(BookingChat.number(typed: "+971 50 123 4567"), "971501234567")
        XCTAssertNil(BookingChat.number(typed: "050 123 4567"))
    }
    func testTheMessage() {
        XCTAssertEqual(BookingChat.message(want, name: "Aditya", language: "en"), "Hello, could I book a table for 4 on Friday 8 January at 7 pm? The name is Aditya. Thank you.")
        XCTAssertEqual(BookingChat.message(TableWant(day: want.day, minutes: 1230, party: 2), name: " ", also: "vegan", language: "en"), "Hello, could I book a table for 2 on Friday 8 January at 8:30 pm? Please note: vegan. Thank you.")
        XCTAssertEqual(BookingChat.language(country: "AE", theirs: "pl"), "en"); XCTAssertEqual(BookingChat.language(country: "ES", theirs: "es-MX"), "es"); XCTAssertEqual(BookingChat.language(country: "ES", theirs: "en"), "en")
        XCTAssertEqual(BookingChat.url("971501234567", "A & B + 2")?.absoluteString, "https://wa.me/971501234567?text=A%20%26%20B%20%2B%202")
    }
    func testPast() {
        let dubai = TimeZone(identifier: "Asia/Dubai")!, now = TripDay(2027, 1, 8).at(18.9, dubai)
        XCTAssertTrue(want.isPast(now, dubai)); XCTAssertFalse(want.isPast(now, TimeZone(identifier: "Europe/London")!))
        XCTAssertTrue(TableWant(day: TripDay(2027, 1, 7)).isPast(now, dubai)); XCTAssertFalse(TableWant(day: TripDay(2027, 1, 8)).isPast(now, dubai))
    }
}
