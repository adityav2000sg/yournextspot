import XCTest

/// Making a plan stays in Chili, and a booked table shows on Trips.
final class PlanUITests: XCTestCase {
    private func open(_ more: String...) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-onboarded", "YES", "-whatsnew.seen", "1.3.6"] + more
        app.launch()
        return app
    }
    private func look(_ app: XCUIApplication, _ n: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = n; a.lifetime = .keepAlways; add(a)
    }

    /// The chat opens with the place above the box. Nothing is sent until Send, and then its card is in the chat.
    func testMakeAPlanOpensTheChat() {
        let app = open("-city", "singapore", "-tab", "friends", "-bothWant")
        let plan = app.buttons["Make a plan"].firstMatch
        for _ in 0..<12 where !(plan.exists && plan.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(plan.waitForExistence(timeout: 8), "No Make a plan on Friends"); plan.tap()
        let send = app.buttons["chat.ready.send"]
        if !send.waitForExistence(timeout: 4) {
            // Several friends want it, so it asked who.
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Priya' OR label BEGINSWITH 'Arjun' OR label BEGINSWITH 'Mei'")).firstMatch.tap()
        }
        XCTAssertTrue(send.waitForExistence(timeout: 8), "The place isn't in the chat"); look(app, "ready to send")
        send.tap()
        XCTAssertTrue(send.waitForNonExistence(timeout: 5)); sleep(2); look(app, "sent")
        // Friends said you both want to go, so the day is next, without asking them again.
        XCTAssertTrue(app.buttons["Pick a day"].waitForExistence(timeout: 5), "It waits for them to say it again")
        app.buttons["Pick a day"].tap()
        let day = app.buttons["chat.day.pick"]; XCTAssertTrue(day.waitForExistence(timeout: 8)); sleep(1); day.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "hasn't answered yet")).firstMatch.waitForExistence(timeout: 8), "It looks agreed"); look(app, "day picked")
    }

    /// Any place's page starts a plan: you say who with, and the chat opens with the place ready. Back is the place again.
    func testAPlaceStartsAPlan() {
        let app = open("-place", "level33")
        let row = app.buttons["place.plan"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 25), "No Make a plan on the place"); look(app, "place"); row.tap()
        let who = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mei'")).firstMatch
        XCTAssertTrue(who.waitForExistence(timeout: 8), "Mei isn't in the list"); look(app, "who with"); sleep(1); who.tap()
        XCTAssertTrue(app.buttons["chat.ready.send"].waitForExistence(timeout: 10), "The place isn't in the chat"); look(app, "ready")
    }

    /// Calling a plan off asks first, and leaves the place in the chat with a line that says so.
    func testCallingOffAsksFirst() {
        let app = open("-city", "singapore", "-store", "SGP", "-tab", "friends", "-chat", "f-priya", "-chatPlan")
        let change = app.descendants(matching: .any)["chat.plan.change"].firstMatch
        XCTAssertTrue(change.waitForExistence(timeout: 25), "No way to change the plan"); sleep(3); look(app, "a plan"); change.tap()
        let off = app.buttons["Call it off"].firstMatch
        XCTAssertTrue(off.waitForExistence(timeout: 5)); look(app, "change or call off"); off.tap()
        XCTAssertTrue(app.staticTexts["Priya will be told."].waitForExistence(timeout: 5), "It didn't ask"); look(app, "asked")
        XCTAssertTrue(app.buttons["Add to calendar"].exists, "Off before it was answered")
        app.buttons["Call it off"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Pick a day"].waitForExistence(timeout: 8), "The place left the chat"); sleep(1); look(app, "off")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'You called off'")).firstMatch.exists, "No line in the chat")
    }

    /// A day agreed in a chat is on Trips too, and opens that chat.
    func testAPlanIsOnTrips() {
        let app = open("-city", "singapore", "-store", "SGP", "-tab", "trips", "-chatPlan")
        let row = app.descendants(matching: .any)["trips.tables"].buttons.firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 25), "The plan isn't on Trips"); sleep(2); look(app, "plan on Trips")
        XCTAssertTrue(row.label.contains("Your plan with Priya"), row.label)
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["chat.plan.change"].firstMatch.waitForExistence(timeout: 10), "It didn't open the chat"); look(app, "its chat")
    }

    /// Added to a visit with a bill: it says what your part is and who paid, before and after "I was there".
    func testAnInviteSaysWhatYouOwe() {
        let app = open("-invite", "-inviteBill")
        let yes = app.buttons["I was there"].firstMatch
        XCTAssertTrue(yes.waitForExistence(timeout: 30))
        let owed = app.staticTexts["invite.owed"]
        XCTAssertTrue(owed.waitForExistence(timeout: 8), "The bill waits for the answer"); look(app, "asked"); yes.tap()
        XCTAssertTrue(owed.waitForExistence(timeout: 8), "It doesn't say what's owed"); look(app, "owed")
        XCTAssertTrue(owed.label.contains("Arjun paid the bill") && owed.label.contains("45"), owed.label)
    }

    /// Passport's numbers open what they count: every visit, and the visits on your busiest day.
    func testPassportsNumbersOpen() {
        let app = open("-tab", "passport")
        let visits = app.descendants(matching: .any)["passport.visits"].firstMatch
        XCTAssertTrue(visits.waitForExistence(timeout: 30)); sleep(2)
        for _ in 0..<4 where !(visits.isHittable && visits.frame.maxY < app.frame.height * 0.85) { app.swipeUp(velocity: .slow) }
        look(app, "numbers"); visits.tap()
        XCTAssertTrue(visits.waitForNonExistence(timeout: 8), "Visits didn't open"); sleep(2); look(app, "every visit")
        app.navigationBars.buttons.firstMatch.tap()
        let day = app.descendants(matching: .any)["passport.busiest"].firstMatch
        for _ in 0..<8 where !(day.exists && day.isHittable && day.frame.maxY < app.frame.height * 0.85) { app.swipeUp(velocity: .slow) }
        guard day.exists else { return XCTFail("The demo has no busiest day") }
        look(app, "busiest day"); day.tap()
        XCTAssertTrue(app.navigationBars["When you go out"].waitForExistence(timeout: 8), "The day didn't open"); sleep(2); look(app, "when you go out")
        // Every bar there opens its visits.
        let bar = app.buttons.matching(NSPredicate(format: "label MATCHES '(Mon|Tues|Wednes|Thurs|Fri|Satur|Sun)day, [0-9]+'")).firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 5) && bar.isHittable, "No day to tap")
        let n = bar.label.components(separatedBy: ", ").last ?? ""; bar.tap()
        XCTAssertTrue(app.navigationBars["When you go out"].waitForNonExistence(timeout: 8), "The bar doesn't open"); sleep(2); look(app, "that day's visits, \(n)")
    }

    /// Each verdict on Passport opens its visits; the full list of dishes puts what was had once under its place.
    func testPassportsVerdictsAndDishesOpen() {
        let app = open("-tab", "passport")
        let verdict = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'passport.verdict.'")).firstMatch
        for _ in 0..<8 where !(verdict.exists && verdict.isHittable && verdict.frame.maxY < app.frame.height * 0.85) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(verdict.exists, "No verdict to tap"); look(app, "verdicts"); verdict.tap()
        XCTAssertTrue(verdict.waitForNonExistence(timeout: 8), "The verdict doesn't open"); sleep(2); look(app, "its visits")
        app.navigationBars.buttons.firstMatch.tap()
        let all = app.buttons.matching(NSPredicate(format: "label MATCHES 'See all [0-9]+.*'")).firstMatch
        for _ in 0..<10 where !(all.exists && all.isHittable) { app.swipeUp() }
        all.tap()
        XCTAssertTrue(app.navigationBars["What you order"].waitForExistence(timeout: 8)); sleep(1); look(app, "what you order")
        let once = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Had once'")).firstMatch
        for _ in 0..<12 where !(once.exists && once.isHittable) { app.swipeUp() }
        XCTAssertTrue(once.exists, "Nothing had once"); app.swipeUp(velocity: .slow); look(app, "had once")
    }

    /// The verdict, and each word a visit was given, open the visits like it.
    func testAVisitsWordsOpenTheVisitsLikeIt() {
        let app = open("-place", "cicheti", "-visit")
        for id in ["visit.verdict", "visit.word"] {
            let pill = app.descendants(matching: .any)[id].firstMatch
            XCTAssertTrue(pill.waitForExistence(timeout: 30), "No \(id) on the visit"); sleep(1); look(app, id)
            pill.tap()
            XCTAssertTrue(pill.waitForNonExistence(timeout: 8), "\(id) doesn't open"); sleep(2); look(app, "\(id) opened")
            app.navigationBars.buttons.firstMatch.tap()
        }
    }

    /// A table booked in Chili is at the top of Trips, and opens its place.
    func testATableIsOnTrips() {
        let app = open("-tab", "trips", "-outBooked", "-outTable", "7200")
        let row = app.descendants(matching: .any)["trips.tables"].buttons.firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "The table isn't on Trips"); look(app, "trips"); row.tap()
        XCTAssertTrue(app.buttons["place.table"].waitForExistence(timeout: 10) || app.descendants(matching: .any)["place.table"].exists, "It didn't open its place"); look(app, "its place")
    }

    /// The trip they're on shows it too, in the list and by the hour, and it opens its place.
    func testATableIsOnTheTripsPage() {
        let app = open("-tab", "trips", "-tripsMade", "now", "-outBooked", "-outTable", "5400")
        XCTAssertTrue(app.descendants(matching: .any)["trips.tables"].waitForExistence(timeout: 20), "The table isn't on Trips")
        let trip = app.descendants(matching: .any)["trips.next"].firstMatch
        for _ in 0..<4 where !(trip.exists && trip.isHittable) { app.swipeUp(velocity: .slow) }
        trip.tap()
        let table = app.buttons["trip.table"].firstMatch
        for _ in 0..<10 where !(table.exists && table.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(table.exists, "The table isn't on the trip"); look(app, "table on the trip"); table.tap()
        XCTAssertTrue(app.descendants(matching: .any)["place.table"].waitForExistence(timeout: 10), "It didn't open its place")
    }

    /// Passport's one row for the past opens Your years, and a year opens its visits.
    func testYourYears() {
        let app = open("-tab", "passport")
        let row = app.buttons["yourYears"].firstMatch
        for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(row.waitForExistence(timeout: 8), "No Your years on Passport"); row.tap()
        XCTAssertTrue(app.staticTexts["Your years"].firstMatch.waitForExistence(timeout: 8)); sleep(2); look(app, "your years")
        let year = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'years.2'")).firstMatch
        XCTAssertTrue(year.waitForExistence(timeout: 5)); year.tap(); sleep(2); look(app, "a year")
        XCTAssertFalse(year.isHittable, "The year didn't open")
    }

    /// Your habits: the number of visits opens that many, and so does an area.
    func testAHabitOpensItsVisits() {
        let app = open("-tab", "passport")
        let row = app.buttons["yourYears"].firstMatch
        for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(row.waitForExistence(timeout: 8)); row.tap()
        let habits = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'This year and last year' OR label BEGINSWITH 'Your habits this year'")).firstMatch
        XCTAssertTrue(app.staticTexts["Your years"].firstMatch.waitForExistence(timeout: 8))
        for _ in 0..<4 where !(habits.exists && habits.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(habits.waitForExistence(timeout: 5), "No habits on Your years"); habits.tap()
        let n = app.buttons["habits.visits"].firstMatch
        XCTAssertTrue(n.waitForExistence(timeout: 10), "The visits aren't a button"); sleep(1); look(app, "habits"); n.tap()
        XCTAssertTrue(n.waitForNonExistence(timeout: 8), "The visits didn't open"); sleep(2); look(app, "the visits")
    }
}
