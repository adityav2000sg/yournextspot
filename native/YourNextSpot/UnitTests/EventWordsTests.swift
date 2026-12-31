import XCTest

/// What a calendar entry was: a meal, or a study session in a library. Every entry here is made up.
final class EventWordsTests: XCTestCase {
    private func names(_ title: String, _ location: String = "", pinned: Bool = false, notes: String? = nil, link: String = "") -> [String] {
        EventWords.names(.init(title: title, location: location, pinned: pinned, notes: notes, link: link)).map(\.name)
    }

    func testNotEveryEntryIsAMeal() {
        for t in ["Study Corp Finance @ library", "Study session at The Library", "Exam revision @ Starbucks", "Gym", "Gym at Zuma", "Yoga class @ The Studio 7am", "Flight to London", "BA107 flight at 8:30am",
                  "Flight reservation", "Dentist 9am", "Haircut @ The Salon", "Call with Sam at 5pm", "Movie @ The Projector", "Cook dinner", "Meal prep", "Dinner prep at home", "Padel @ Alserkal", "Estudiar @ biblioteca",
                  "Siłownia 18:00", "Voo para Lisboa", "Meet Anna @ library", "Drinks at the office", "Lunch at school", "Pay rent", "Interview at Zuma", "Team meeting @ Zuma", "Group project @ Library",
                  "Coffee machine repair", "Wine delivery 3pm", "Dinner at home", "Meeting",
                  "Booking: Haircut", "Read ch 5 @ cafe", "Coffee at a cafe", "Corp Fin @ library", "Tuition 5pm", "Dance practice 6pm", "Table tennis 5pm", "The Library 8pm"] {
            XCTAssertEqual(names(t), [], t)
        }
        // Wherever it was, even picked on a map.
        XCTAssertEqual(names("Study Corp Finance", "The Library, 47 Keong Saik Road", pinned: true), [])
        XCTAssertEqual(names("Catch up", "Library"), [])
        XCTAssertEqual(names("Catch up", "Library, Main Street"), [])
        XCTAssertEqual(names("Catch up", "Meeting Room 4"), [])
        XCTAssertEqual(names("Lunch", "Office"), [])
    }

    func testMealsStillCount() {
        for (t, want) in [("Dinner at Burnt Ends", "Burnt Ends"), ("Drinks @ Atlas", "Atlas"), ("Dinner at The Library", "The Library"), ("Client dinner at Zuma", "Zuma"), ("Gym then lunch at Zuma", "Zuma"),
                          ("Zuma 8pm", "Zuma"), ("Reservation: The Study", "The Study"), ("Flight Club for 6", "Flight Club"), ("Birthday @ Lune Lounge", "Lune Lounge"), ("Coffee with Sam at Orto", "Orto"),
                          ("Team lunch @ Dishoom", "Dishoom"), ("Interview lunch at Zuma", "Zuma"), ("Zuma reservation", "Zuma"), ("Dinner @ Wine Bar George", "Wine Bar George"), ("Booking: Zuma", "Zuma"), ("Dinner at Office Bar", "Office Bar"), ("Lunch @ Gym Kitchen", "Gym Kitchen")] {
            XCTAssertEqual(names(t).first, want, t)
        }
        XCTAssertEqual(names("Lunch with Kunal", "Common Man Coffee Roasters"), ["Common Man Coffee Roasters"])
        XCTAssertEqual(names("Catch up", "Bacha Coffee, ION Orchard"), ["Bacha Coffee, ION Orchard"])
        XCTAssertEqual(names("Catch up", notes: "Your reservation at Zuma is confirmed"), ["Zuma"])
        // People do meet in cafés: only when the café was picked on a map.
        XCTAssertEqual(names("Meeting with Sam", "Orto Cafe"), [])
        XCTAssertEqual(names("Meeting with Sam", "Orto Cafe", pinned: true), ["Orto Cafe"])
        XCTAssertEqual(names("Study break", link: "https://www.opentable.com/r/carbone-new-york"), ["carbone new york"])
    }

    func testLunchIsLunch() {
        for (t, place, want) in [("Lunch with Kunal", "", 2), ("Breakfast @ Zuma", "", 0), ("Team dinner", "", 4), ("Dinner and drinks", "", 4), ("Lunch or dinner?", "", nil), ("Drinks @ Atlas", "", nil), ("Catch up", "", nil),
                                 ("Breakfast Club 8pm", "The Breakfast Club", nil), ("Dinner @ Breakfast Club", "Breakfast Club", 4), ("Afternoon tea with Mum", "", 3), ("Almoço com Ana", "", 2), ("Pequeno almoço", "", 0),
                                 ("Kolacja z Olą", "", 4), ("Sunday brunch", "", 1)] as [(String, String, Int?)] {
            XCTAssertEqual(EventWords.meal(t, at: place), want, t)
        }
    }

    func testTheTimeItWasThere() {
        let dubai = TimeZone(identifier: "Asia/Dubai")!
        func at(_ d: Int, _ h: Int, _ m: Int, _ z: String) -> Date {
            var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: z)!
            return c.date(from: DateComponents(year: 2026, month: 3, day: d, hour: h, minute: m))!
        }
        XCTAssertEqual(EventWords.asWritten(at(4, 12, 30, "Asia/Singapore"), zone: "Asia/Singapore", in: dubai), at(4, 12, 30, "Asia/Dubai"))
        XCTAssertEqual(EventWords.asWritten(at(4, 21, 0, "America/New_York"), zone: "America/New_York", in: dubai), at(4, 21, 0, "Asia/Dubai"))
        for z in [nil, "GMT", "Asia/Dubai", "nowhere"] { XCTAssertEqual(EventWords.asWritten(at(4, 20, 0, "Asia/Dubai"), zone: z, in: dubai), at(4, 20, 0, "Asia/Dubai")) }
    }
}
