import XCTest
import StoreKitTest

/// Ask Chili, on a Chili server running on this Mac that understands these questions. Never the real server.
final class AskUITests: XCTestCase {
    private var app: XCUIApplication!
    private static let api = ProcessInfo.processInfo.environment["CHILI_ASK_API"] ?? "http://localhost:8098"
    private struct Someone { let id: String, token: String }
    private var me: Someone!, priya: Someone!, sam: Someone!
    private var tag = ""
    private var size: [String] = []
    /// Only the tests about the yes to Claude start without one.
    private var unasked = false

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard ["localhost", "127.0.0.1"].contains(URL(string: Self.api)?.host() ?? ""), raw("GET", "/config", nil).0 != 0 else { throw XCTSkip("No Chili server on this Mac") }
        tag = String((0..<6).map { _ in "abcdefghijklmnopqrstuvwxyz".randomElement()! })
        me = signIn("Tess " + tag)
        app = XCUIApplication()
    }

    // MARK: Your own visits

    /// Nothing found is never dressed up, one is one, and the visit opens and comes back.
    func testAnOwnVisitIsFoundAndOpened() {
        diary(); open()
        XCTAssertTrue(id("ask.title").exists); shot("a1 resting")
        id("ask.field").tap(); app.typeText("That tiramisu"); sleep(2); shot("a2 typing")
        XCTAssertTrue(id("ask.field").isHittable); XCTAssertLessThan(id("ask.field").frame.maxY, app.keyboards.firstMatch.frame.minY + 1, "The keyboard covers the field")
        app.typeText(" I had\n"); XCTAssertTrue(id("ask.looking").waitForExistence(timeout: 6)); shot("a3 looking")
        found(); sleep(2); shot("a4 found")
        XCTAssertTrue(has("Cicheti")); XCTAssertTrue(has("My note about Cicheti.")); XCTAssertFalse(has("results"))
        id("ask.action").tap(); XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 12) || has("My note about Cicheti.")); sleep(1); shot("a5 the visit")
    }
    func testAPhotoComesUp() { diary(); open(["-askPhoto"]); ask("That tiramisu I had"); found(); sleep(3); shot("a6 with a photo") }
    func testTwoFitThenOneIsChosen() {
        diary(); open(); ask("The bar with Sam"); found(); sleep(2); shot("a7 which one")
        XCTAssertTrue(id("ask.choice.1").exists); XCTAssertFalse(id("ask.neither").exists, "Both fit, so neither isn't an answer")
        id("ask.choice.1").tap(); XCTAssertTrue(id("ask.action").waitForExistence(timeout: 6)); sleep(2); shot("a8 chosen")
    }
    func testADishNeverWrittenDown() {
        diary(); open(); ask("That falafel I had last year"); found(); sleep(2); shot("a9 one of these")
        id("ask.neither").tap(); XCTAssertTrue(has("I couldn't find that visit.")); shot("a10 neither")
        XCTAssertTrue(id("ask.action").waitForExistence(timeout: 5)); id("ask.action").tap(); XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 8)); sleep(1); shot("a11 logging it")
    }
    func testNothingFound() { diary(); open(); ask("That paella I had"); found(); XCTAssertTrue(has("No paella in your")); sleep(1); shot("a12 not there") }
    func testNothingLogged() {
        open(); shot("a13 resting, nothing logged"); ask("That tiramisu I had"); found(); XCTAssertTrue(has("Nothing to remember yet.")); sleep(1); shot("a14 nothing logged")
    }
    func testCountingOrderingAndCities() {
        diary(); open(); ask("How many coffees this year?"); found(); sleep(2); shot("a15 counted")
        ask("Which city do I eat in most?"); found(); sleep(2); shot("a16 cities")
        ask("What should I order at Cicheti?"); found(); XCTAssertTrue(has("Tiramisu")); sleep(1); shot("a17 to order")
    }

    /// Word for word what was typed on 31 December 2026, when the same three places came back every time.
    func testAConversation() {
        diary(); company(); open(["-pro"]); sleep(4)
        ask("Hi"); found(); XCTAssertTrue(has("Hello. What do you feel like tonight?")); XCTAssertFalse(id("ask.pick.0").exists); shot("v1 hello")
        ask("I need a place to go for New Years dinner"); found(for: 50); XCTAssertTrue(id("ask.pick.0").waitForExistence(timeout: 5)); sleep(1); shot("v2 new year")
        XCTAssertFalse(has("birthday"), "Nobody said birthday"); var seen = picked(); XCTAssertFalse(seen.isEmpty)
        for q in ["with my wife", "Cheaper", "Thanks", "Somewhere new", "Something else"] {
            if q == "Cheaper" || q == "Something else" { let b = app.buttons[q].firstMatch; XCTAssertTrue(b.waitForExistence(timeout: 5)); XCTAssertGreaterThanOrEqual(b.frame.height, 39.5); if !b.isHittable { app.scrollViews.containing(.button, identifier: q).firstMatch.swipeLeft() }; b.tap() } else { ask(q) }
            found(for: 50); XCTAssertEqual(id("ask.question").label, q); shot("v3 \(q)")
            let now = picked(); XCTAssertTrue(seen.isDisjoint(with: now), "Suggested again after \(q): \(seen.intersection(now))"); seen.formUnion(now)
            for i in 0..<3 where id("ask.pick.\(i)").exists { XCTAssertFalse(id("ask.pick.\(i)").label.contains("Coffee"), "A café for New Year's dinner, after \(q)") }
            XCTAssertFalse(has("No friend has a favourite"), "Two answers after a friend's favourite")
            // The good ones run out in a small city: it says so, and there's always a way on.
            if app.staticTexts["Those were all I'd vouch for."].firstMatch.exists {
                let b = app.buttons["Show those again"].firstMatch; XCTAssertTrue(b.waitForExistence(timeout: 5), "A dead end")
                b.tap(); found(); XCTAssertTrue(id("ask.pick.0").exists); XCTAssertTrue(picked().isSubset(of: seen)); shot("v3 those again"); break
            }
        }
        // Everything said is still there.
        app.swipeDown(velocity: .fast); app.swipeDown(velocity: .fast); XCTAssertTrue(app.staticTexts["Hi"].firstMatch.exists); shot("v4 scrolled back")
        ask("How many cafés this year?"); found(); XCTAssertTrue(id("ask.answer").label.hasSuffix("cafés"), id("ask.answer").label); XCTAssertTrue(id("ask.row.0").exists && id("ask.row.1").exists, "It doesn't say which cafés"); sleep(1); shot("v5 cafés")
        // All of them when there are many, five first.
        ask("Where have I been in Singapore?"); found(); XCTAssertTrue(id("ask.row.4").exists); XCTAssertFalse(id("ask.row.5").exists); shot("v6 many")
        let all = id("ask.rows.all"); for _ in 0..<4 where !all.isHittable { app.swipeUp(velocity: .slow) }; all.tap(); XCTAssertTrue(id("ask.row.8").waitForExistence(timeout: 4)); shot("v7 all of them")
        id("ask.row.1").tap(); XCTAssertTrue(id("ask.field").waitForNonExistence(timeout: 6) || !id("ask.field").isHittable, "A row didn't open"); shot("v8 opened")
    }
    private func picked() -> Set<String> { Set((0..<3).map { id("ask.pick.\($0)") }.filter(\.exists).map { String($0.label.split(separator: ",").first ?? "") }) }
    /// The shape is where it belongs from the first moment it can be seen: it came in from the side once.
    func testOpeningAskNothingJumps() {
        diary(); launch([], tab: "home"); sleep(6)
        for _ in 0..<3 {
            app.tabBars.buttons["Ask"].tap()
            let title = id("ask.title"); XCTAssertTrue(title.waitForExistence(timeout: 5)); let first = title.frame, box = id("ask.field").frame
            sleep(1); XCTAssertEqual(title.frame.minX, first.minX, accuracy: 0.5); XCTAssertEqual(id("ask.field").frame.minX, box.minX, accuracy: 0.5)
            app.tabBars.buttons["Home"].tap(); sleep(1)
        }
    }

    // MARK: Friends and picks

    func testFriendsAnswer() {
        // More than three questions, so with Pro.
        diary(); company(); open(["-pro"]); sleep(4)
        ask("Dinner in Singapore"); found(for: 40); XCTAssertTrue(id("ask.pick.0").waitForExistence(timeout: 5)); sleep(2); shot("a18 picks")
        // A follow-up keeps the question before it.
        app.buttons["Cheaper"].tap(); found(for: 40); sleep(2); shot("a19 cheaper")
        ask("Is Burnt Ends worth it?"); found(); XCTAssertTrue(has("They don't agree.")); sleep(2); shot("a20 they disagree")
        ask("Who knows ramen in Tokyo?"); found(); sleep(2); shot("a21 who knows"); XCTAssertTrue(has("Priya"))
        ask("Dinner in Singapore"); found(for: 40)
        // One Apple Maps doesn't have keeps its name and city, and a tap says so instead of opening a page with a pin in the sea.
        let rows = (0..<3).map { id("ask.pick.\($0)") }.filter(\.exists), lost = rows.first { $0.label.contains("Not found on Apple Maps") }
        if let lost { lost.tap(); XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 4)); shot("a41 not on the map"); app.alerts.buttons["OK"].tap(); sleep(1) }
        guard let real = rows.first(where: { !$0.label.contains("Not found on Apple Maps") }) else { return }
        real.tap(); sleep(4); shot("a22 the place")
        XCTAssertFalse(id("ask.field").exists && id("ask.field").isHittable)
    }
    /// Somewhere they've never logged: friends have, no friend has, and no friends at all.
    func testACountryNewToThem() {
        diary(); open(); ask("Dinner in Tokyo"); found(for: 50); XCTAssertTrue(id("ask.pick.0").exists); XCTAssertTrue(has("These come from")); XCTAssertFalse(has("No friend has")); shot("a37 new, no friends")
        company(tokyo: false); app.terminate(); open(); sleep(4); ask("Dinner in Tokyo"); found(for: 50); XCTAssertTrue(has("No friend has a favourite in Tokyo yet.")); shot("a38 new, friends haven't")
        ramen(); ask("Dinner in Tokyo"); found(for: 50); XCTAssertTrue(has("You haven't logged Tokyo yet, but your friends have.")); XCTAssertTrue(has("Priya")); shot("a39 new, friends have")
    }
    func testNoFriends() { diary(); open(); ask("Who knows ramen in Tokyo?"); found(); XCTAssertTrue(has("No friends on Chili yet.")); sleep(1); shot("a23 no friends") }
    func testNoVotesAndAWholeCountry() {
        diary(); open(); ask("Where to eat in Hallstatt"); found(for: 40); XCTAssertTrue(has("No recommended places in Hallstatt.")); sleep(1); shot("a24 no votes")
        // The nearest city that has an answer, one tap away, and the question says so.
        let go = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Try '")).firstMatch
        XCTAssertTrue(go.waitForExistence(timeout: 5)); let city = String(go.label.dropFirst(4)); go.tap(); found(for: 40)
        XCTAssertTrue(id("ask.pick.0").exists); XCTAssertEqual(id("ask.question").label, "Where to eat in " + city); sleep(1); shot("a40 the city next to it")
        ask("Where to eat in Spain"); found(for: 30); XCTAssertTrue(has("Where in Spain?")); sleep(1); shot("a25 which city")
    }
    func testATripOpensTheTripMaker() {
        diary(); open(); ask("I'm going to Tokyo in March")
        // Ask is on its way out by then, so nothing on it is read.
        XCTAssertTrue(app.tabBars.buttons["Trips"].wait(for: \.isSelected, toEqual: true, timeout: 30), "It never went over to Trips"); sleep(3); shot("a27 the trip maker")
    }

    // MARK: The yes to Claude

    /// How many of this person's questions were sent to be understood.
    private func read(_ p: Someone) -> Int {
        let r = raw("GET", "/test/read", p); XCTAssertEqual(r.0, 200, "These need scripts/ask-stub.mjs in front of the server")
        return (r.1 as? [String: Any])?["count"] as? Int ?? -1
    }
    /// Nothing goes before the yes, then the question already typed carries on, and it's never asked again.
    func testAYesCarriesOnWithTheQuestion() {
        unasked = true; diary(); open(); ask("That tiramisu I had")
        XCTAssertTrue(id("ask.consent").waitForExistence(timeout: 6)); sleep(1); shot("c1 before the first question")
        XCTAssertTrue(has("Claude, an AI made by Anthropic")); XCTAssertTrue(id("ask.consent.policy").exists); XCTAssertEqual(id("ask.question").label, "That tiramisu I had")
        XCTAssertGreaterThanOrEqual(id("ask.consent.no").frame.height, 43.5); XCTAssertGreaterThanOrEqual(id("ask.consent.yes").frame.height, 51.5)
        XCTAssertEqual(read(me), 0, "Something was sent before the yes")
        for b in ["ask.consent.yes", "ask.consent.no", "ask.consent.policy"] { XCTAssertTrue(id(b).isHittable, "\(b) is out of sight"); XCTAssertLessThanOrEqual(id(b).frame.maxY, app.tabBars.firstMatch.frame.minY + 1) }
        id("ask.consent.yes").tap(); found(); XCTAssertTrue(has("Cicheti")); XCTAssertEqual(read(me), 1)
        ask("The bar with Sam"); found(); XCTAssertFalse(id("ask.consent").exists); XCTAssertEqual(read(me), 2)
        app.terminate(); open(); ask("Odette"); found(); XCTAssertFalse(id("ask.consent").exists, "Asked again after opening the app again")
    }
    /// Both answers in sight at the largest text, before anything is scrolled.
    func testTheYesAndTheNoAreInSightAtTheLargestText() {
        size = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        unasked = true; diary(); open(); ask("Hi"); XCTAssertTrue(id("ask.consent").waitForExistence(timeout: 6)); sleep(1); shot("c5 largest")
        for b in ["ask.consent.yes", "ask.consent.no", "ask.consent.policy"] { XCTAssertTrue(id(b).isHittable, "\(b) is out of sight"); XCTAssertLessThanOrEqual(id(b).frame.maxY, app.tabBars.firstMatch.frame.minY + 1) }
        id("ask.consent.no").tap(); found(); XCTAssertEqual(read(me), 0)
    }
    func testANoSendsNothingAndStillAnswers() {
        unasked = true; diary(); open(); ask("Where did I have hummus")
        XCTAssertTrue(id("ask.consent.no").waitForExistence(timeout: 6)); XCTAssertTrue(id("ask.consent.policy").isHittable, "The privacy policy is cut off"); id("ask.consent.no").tap(); found(); XCTAssertTrue(has("Al Safadi")); shot("c2 after a no")
        // A real sentence, read on the phone: somewhere to go, never "I can't find that one".
        ask("I need a place to go for New Years dinner"); found(for: 50); XCTAssertTrue(id("ask.pick.0").exists); let first = picked(); ask("with my wife"); found(for: 50); XCTAssertTrue(picked().isDisjoint(with: first)); XCTAssertFalse(has("I can't find that one."))
        ask("How many coffees this year?"); found(); XCTAssertFalse(id("ask.consent").exists, "A no was asked about again"); XCTAssertTrue(has("Claude has to read your question for that.")); shot("c3 a count after a no")
        // The chips under the first screen obey it too.
        id("ask.new").tap(); XCTAssertTrue(id("ask.title").waitForExistence(timeout: 4)); let chip = id("ask.more.0"); XCTAssertTrue(chip.waitForExistence(timeout: 5)); chip.tap(); found(for: 40)
        XCTAssertFalse(id("ask.consent").exists)
        app.terminate(); open(); ask("Where did I have hummus"); found(); XCTAssertFalse(id("ask.consent").exists); XCTAssertEqual(read(me), 0, "Sent after a no")
    }
    func testTheSwitchTurnsItOffAgain() {
        unasked = true; diary(); open(); ask("That tiramisu I had"); XCTAssertTrue(id("ask.consent.yes").waitForExistence(timeout: 6)); id("ask.consent.yes").tap(); found(); XCTAssertEqual(read(me), 1)
        flip(from: "1", to: "0"); open(); ask("Where did I have hummus"); found(); XCTAssertTrue(has("Al Safadi")); XCTAssertEqual(read(me), 1, "Sent after it was switched off")
        flip(from: "0", to: "1"); open(); ask("That tiramisu I had"); found(); XCTAssertEqual(read(me), 2)
    }
    func testSomeoneElseIsAskedForThemselves() {
        unasked = true; diary(); open(); ask("That tiramisu I had"); XCTAssertTrue(id("ask.consent.yes").waitForExistence(timeout: 6)); id("ask.consent.yes").tap(); found()
        app.terminate(); let first = me!; me = signIn("Uma " + tag); open(); ask("That tiramisu I had")
        XCTAssertTrue(id("ask.consent").waitForExistence(timeout: 6), "One person's yes counted for another"); XCTAssertEqual(read(me), 0)
        app.terminate(); me = first; open(); ask("Odette"); found(); XCTAssertFalse(id("ask.consent").exists, "The first person's yes was lost")
    }
    /// Profile, Privacy, the one switch, and the app closed again.
    private func flip(from a: String, to b: String) {
        app.terminate(); launch(["-profile"], tab: "home"); let page = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Privacy'")).firstMatch
        for _ in 0..<6 where !(page.waitForExistence(timeout: 6) && page.isHittable) { app.swipeUp(velocity: .slow) }
        page.tap(); let s = app.switches["askClaude"].firstMatch
        for _ in 0..<8 where !(s.waitForExistence(timeout: 2) && s.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertEqual(s.value as? String, a); shot("c4 the switch at \(a)")
        s.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap(); sleep(1); XCTAssertEqual(s.value as? String, b); app.terminate()
    }

    // MARK: What it won't do

    func testWhatItWontAnswer() {
        diary(); open()
        ask("What's safe for a nut allergy?"); found(); XCTAssertTrue(has("Please ask them, not me.")); XCTAssertFalse(id("ask.pick.0").exists); sleep(1); shot("a28 allergy")
        ask("Will it rain tomorrow?"); found(); XCTAssertTrue(has("I can't help with that.")); sleep(1); shot("a29 not food")
        ask("Something nice"); found(); XCTAssertTrue(has("Say a little more?")); sleep(1); shot("a30 vague")
        ask("🍜🍜🍜"); found(); sleep(1); shot("a31 only emoji")
        ask(String(repeating: "that place with the red door ", count: 14)); found(); sleep(1); shot("a32 very long")
        id("ask.new").tap(); XCTAssertTrue(id("ask.title").waitForExistence(timeout: 4))
    }
    func testOffline() {
        diary(); open(); sleep(4); app.terminate(); launch(["-offline"]); sleep(3)
        ask("Tiramisu"); found(); XCTAssertTrue(has("Cicheti")); sleep(1); shot("a33 offline, still found")
        ask("Where should I eat now?"); found(); XCTAssertTrue(has("You're offline.")); sleep(1); shot("a34 offline, no picks")
        ask("I need a place to go for New Years dinner"); found(); XCTAssertTrue(has("You're offline.")); app.buttons["Try again"].firstMatch.tap(); found()
        XCTAssertEqual(id("ask.question").label, "I need a place to go for New Years dinner"); XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", "I need a place to go for New Years dinner")).count, 1, "Try again said it twice")
    }

    // MARK: Booking a table

    /// A page that is only itself: nothing here opens a real restaurant's booking.
    private let page = ["-bookLink", "https://example.com/book"]
    /// More than one place of that name: the first is theirs.
    private func ready(_ go: String = "table.go") {
        found(for: 40); if id("ask.option.0").waitForExistence(timeout: 2) { id("ask.option.0").tap(); found(for: 40) }
        XCTAssertTrue(id(go).waitForExistence(timeout: 8), "Never got to the table")
    }
    private func scrollTo(_ e: XCUIElement) { for _ in 0..<5 where !e.isHittable { app.swipeUp(velocity: .slow) } }
    private func theirPage() {
        scrollTo(id("table.go")); id("table.go").tap(); let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 15), "Their page never opened"); shot("t their page"); done.tap(); XCTAssertTrue(id("table.yes").waitForExistence(timeout: 8), "It never asked how it went")
    }
    private var tomorrow: String { let f = DateFormatter(); f.dateFormat = "EEEE"; return f.string(from: .now.addingTimeInterval(86_400)) }

    /// Asked, opened, "yes": in the list, on the place's page, there after a restart; then moved and cancelled.
    func testATableFromAskingToCancelling() {
        diary(); open(page); ask("Book Odette for 4 tomorrow at 7"); ready(); sleep(1); shot("t1 the details")
        XCTAssertTrue(has("Odette, table for four.")); XCTAssertTrue(id("table.day").label.contains(tomorrow)); XCTAssertTrue(id("table.party").label.contains("4")); XCTAssertTrue(id("table.go").isEnabled)
        XCTAssertFalse(has("booked"), "It said booked before anybody confirmed")
        // Any line opens to pick something else.
        id("table.party").tap(); sleep(1); shot("t2 how many"); app.buttons["5"].firstMatch.tap(); sleep(1); XCTAssertTrue(has("table for five."))
        theirPage(); sleep(1); shot("t3 did you get it"); id("table.yes").tap(); XCTAssertTrue(id("table.tell").waitForExistence(timeout: 6)); XCTAssertTrue(has("You have a table")); sleep(1); shot("t4 booked")
        scrollTo(id("table.calendar")); id("table.calendar").tap(); XCTAssertTrue(app.navigationBars.buttons["Add"].waitForExistence(timeout: 12) || has("New Event")); shot("t5 the calendar"); app.navigationBars.buttons["Cancel"].firstMatch.tap(); sleep(1)
        if app.buttons["Discard Changes"].waitForExistence(timeout: 2) { app.buttons["Discard Changes"].tap() }
        app.terminate(); open(page); ask("What have I booked?"); found(for: 40); XCTAssertTrue(id("table.tell").waitForExistence(timeout: 8), "The table was lost"); XCTAssertTrue(has("Odette"))
        // Said, and it's the table they have that moves. The old one stands until they say it's done.
        ask("Move my table at Odette to 9"); ready(); XCTAssertTrue(has("It stands until they change it.")); sleep(1); shot("t6 changing")
        ask("Cancel my table at Odette"); ready("table.keep"); sleep(1); shot("t7 cancelling"); id("table.keep").tap(); XCTAssertTrue(id("table.tell").waitForExistence(timeout: 6))
    }
    /// Only what's missing is asked for, and nothing goes until it's there.
    func testWhatIsMissingIsAskedFor() {
        diary(); open(page); ask("Book Odette for tomorrow"); ready(); sleep(1); shot("t8 when and how many")
        XCTAssertTrue(has("When, and how many?")); XCTAssertFalse(id("table.go").isEnabled)
        app.buttons["2"].firstMatch.tap(); sleep(1); XCTAssertTrue(has("What time?")); XCTAssertFalse(id("table.go").isEnabled); shot("t9 what time")
        // The rest can be typed.
        ask("at 8"); found(for: 20); XCTAssertTrue(has("table for two.")); XCTAssertTrue(id("table.go").isEnabled); shot("t10 all there")
        // No name at all.
        id("ask.new").tap(); ask("Book a table for 2 tomorrow at 8"); found(for: 20); XCTAssertTrue(has("Where shall I book?")); shot("t11 where")
        ask("Odette"); ready(); XCTAssertTrue(has("Odette, table for two."))
    }
    func testTheyAreFull() {
        diary(); company(); open(page); sleep(4); ask("Book Odette for 2 tomorrow at 7"); ready(); theirPage(); id("table.full").tap()
        XCTAssertTrue(id("table.option.0").waitForExistence(timeout: 8)); XCTAssertTrue(has("There's no table at")); sleep(1); shot("t12 full")
        id("table.option.0").tap(); XCTAssertTrue(id("table.go").waitForExistence(timeout: 20)); XCTAssertTrue(id("table.go").isEnabled); shot("t13 another time")
    }
    func testWhatsAppAndTheMessage() {
        diary(); open(["-bookLink", "none", "-bookChat", "6500000000"]); ask("Book Odette for 4 tomorrow at 7"); ready(); scrollTo(id("table.go"))
        XCTAssertTrue(id("table.message").label.hasPrefix("Hello, could I book a table for 4 on ")); XCTAssertTrue(id("table.message").label.contains("at 7 pm?")); XCTAssertEqual(id("table.go").label, "Open in WhatsApp"); shot("t14 whatsapp")
    }
    /// One a month is free, a full restaurant doesn't use it up, and the account remembers across a new phone.
    func testOneBookingAMonthWithoutPro() {
        diary(); let sold = page + ["-picks", "0"]; open(sold); sleep(4)
        ask("Book Odette for 2 tomorrow at 7"); ready(); XCTAssertTrue(has("One booking a month is free.")); theirPage(); id("table.full").tap(); XCTAssertTrue(id("table.option.0").waitForExistence(timeout: 8))
        id("ask.new").tap(); ask("Book Cicheti for 2 tomorrow at 8"); ready(); theirPage(); id("table.yes").tap(); XCTAssertTrue(id("table.tell").waitForExistence(timeout: 6))
        ask("Book Fortuna for 2 tomorrow at 1"); ready("table.pro"); sleep(1); shot("t15 the month's one is used"); XCTAssertFalse(id("table.go").exists)
        // The Book button on a place's page is still free.
        app.terminate(); open(sold); sleep(4); ask("Book Fortuna for 2 tomorrow at 1"); ready("table.pro")
        id("table.pro").tap(); XCTAssertTrue(app.buttons["Close"].firstMatch.waitForExistence(timeout: 12)); shot("t16 the offer"); app.buttons["Close"].firstMatch.tap(); sleep(1)
        app.terminate(); open(page + ["-pro"]); sleep(4); ask("Book Fortuna for 2 tomorrow at 1"); ready(); XCTAssertFalse(id("table.pro").exists); XCTAssertFalse(has("One booking a month is free."))
    }
    /// Other tabs, the home screen, their page swiped away, two quick taps, and Chili closed in the middle: nothing is lost or asked twice.
    func testABookingSurvivesComingAndGoing() {
        diary(); open(page); ask("Book Odette for 4 tomorrow at 7"); ready()
        for _ in 0..<3 { app.tabBars.buttons["Home"].tap(); app.tabBars.buttons["Ask"].tap() }
        sleep(1); XCTAssertTrue(has("table for four."))
        XCUIDevice.shared.press(.home); sleep(2); app.activate(); sleep(2); XCTAssertTrue(id("table.go").exists, "Coming back lost it"); XCTAssertFalse(id("table.yes").exists, "It asked before anything was opened")
        scrollTo(id("table.go")); id("table.go").doubleTap(); XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 15))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.09)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        if app.buttons["Done"].firstMatch.waitForExistence(timeout: 2) { app.buttons["Done"].firstMatch.tap() }
        XCTAssertTrue(id("table.yes").waitForExistence(timeout: 8), "Swiped away, it never asked"); sleep(2); XCTAssertFalse(app.buttons["Done"].exists, "Two taps opened it twice")
        // Not yet: the same booking, all there.
        id("table.notyet").tap(); XCTAssertTrue(id("table.go").waitForExistence(timeout: 5)); XCTAssertTrue(has("table for four."))
        // Asked again from the start, it's still the month's one, not another.
        id("ask.new").tap(); ask("Book Odette for 4 tomorrow at 7"); ready(); XCTAssertFalse(id("table.pro").exists, "The same booking was counted twice")
        scrollTo(id("table.go")); id("table.go").tap(); XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 15))
        // Closed while their page is up.
        app.terminate(); open(page); XCTAssertTrue(id("table.yes").waitForExistence(timeout: 20), "It never asked how it went"); shot("t20 asked after a restart")
        id("table.yes").tap(); XCTAssertTrue(id("table.tell").waitForExistence(timeout: 6))
        app.terminate(); open(page); sleep(3); XCTAssertFalse(id("table.yes").exists, "It asked again"); ask("What have I booked?"); found(for: 40); XCTAssertTrue(id("table.tell").waitForExistence(timeout: 8), "The table was lost")
    }
    /// The Book button on a place's own page: what was picked, the question and the table all outlast a swipe.
    func testBookingFromThePlacesPage() {
        diary(); open(page); sleep(4); app.terminate()
        let there = page + ["-place", "t-odette"]
        launch(there, tab: "home"); let book = app.buttons["Book"].firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 40), "No Book button"); sleep(3); book.tap(); XCTAssertTrue(id("table.title").waitForExistence(timeout: 8)); XCTAssertTrue(has("When, and how many?")); shot("t21 from the page")
        XCTAssertFalse(has("One booking a month is free."), "This one is free for everybody")
        app.buttons["Tomorrow"].firstMatch.tap(); app.buttons["2"].firstMatch.tap(); sleep(1); XCTAssertTrue(has("What time?"))
        swipeAway(); book.tap(); XCTAssertTrue(has("What time?"), "What was picked is gone"); XCTAssertTrue(id("table.party").label.contains("2"))
        // Times open on the evening, so one on screen is taken whatever the phone's clock looks like.
        let time = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '7' AND label CONTAINS '00'")).allElementsBoundByIndex.first { app.frame.contains($0.frame) }
        XCTAssertNotNil(time); time?.tap(); XCTAssertTrue(has("table for two.")); theirPage(); swipeAway()
        book.tap(); XCTAssertTrue(id("table.yes").waitForExistence(timeout: 8), "It forgot to ask"); id("table.yes").tap(); XCTAssertTrue(id("table.tell").waitForExistence(timeout: 6)); shot("t22 sorted from the page"); swipeAway()
        XCTAssertTrue(id("place.table").waitForExistence(timeout: 6)); app.terminate(); launch(there, tab: "home"); XCTAssertTrue(id("place.table").waitForExistence(timeout: 40), "The table was lost"); scrollTo(id("place.table")); shot("t23 your table")
        // Another account on this phone has no tables.
        app.terminate(); me = signIn("Other " + tag); diary(); open(page); ask("What have I booked?"); found(for: 40); XCTAssertTrue(has("No tables to come."), "Somebody else's table")
    }
    /// The one switch: with it off nothing of booking shows, and a place's Book button is the plain list it was.
    func testBookingSwitchedOff() {
        diary(); open(page + ["-off", "booking"]); sleep(3); ask("Book Odette for 4 tomorrow at 7"); found(for: 40); XCTAssertFalse(id("table.go").exists); XCTAssertFalse(id("table.pro").exists); XCTAssertTrue(id("ask.field").exists)
        app.terminate(); launch(page + ["-off", "booking", "-place", "t-odette"], tab: "home"); let book = app.buttons["Book"].firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 40)); sleep(3); book.tap(); XCTAssertTrue(has("Book on their website")); XCTAssertFalse(id("table.title").exists); shot("t24 switched off")
    }
    private func swipeAway() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        XCTAssertTrue(id("table.title").waitForNonExistence(timeout: 5), "It didn't close"); sleep(1)
    }

    /// Where Pro isn't on sale nobody meets a limit they can't buy past, and nothing says Pro.
    func testBookingWhereProIsNotSold() {
        diary(); open(page + ["-notSold"]); sleep(3)
        ask("Book Odette for 2 tomorrow at 7"); ready(); XCTAssertFalse(has("One booking a month is free.")); theirPage(); id("table.yes").tap(); XCTAssertTrue(id("table.tell").waitForExistence(timeout: 6))
        ask("Book Cicheti for 2 tomorrow at 1"); ready(); XCTAssertFalse(id("table.pro").exists); XCTAssertTrue(id("table.go").isEnabled); shot("t19 not on sale")
    }
    func testTableAtTheLargestText() {
        size = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        diary(); open(page); ask("Book Odette for 4 tomorrow at 7"); ready(); sleep(1); shot("t17 large"); scrollTo(id("table.go")); XCTAssertTrue(id("table.go").isHittable); shot("t18 large, the button")
    }
    /// Before the yes to Claude nothing is sent, and a no still books.
    func testBookingAfterANo() {
        unasked = true; diary(); open(page); ask("Book Odette for 4 tomorrow at 7"); XCTAssertTrue(id("ask.consent.no").waitForExistence(timeout: 6)); id("ask.consent.no").tap(); ready(); XCTAssertTrue(has("table for four.")); XCTAssertEqual(read(me), 0)
    }

    // MARK: Free, and Pro

    /// A whole conversation is one. The third is the last free one. After that the answer waits, but a place's name always finds it, and asking the
    /// same thing twice is one.
    func testOutOfFreeAsks() {
        diary(); open(["-picks", "2"]); sleep(3)
        ask("That tiramisu I had"); found(); XCTAssertTrue(id("ask.action").waitForExistence(timeout: 5))
        // The rest of the same conversation is part of it.
        ask("What should I order at Cicheti?"); found(); XCTAssertFalse(id("ask.held").exists, "Held halfway through a conversation"); XCTAssertTrue(has("Tiramisu"))
        again(); ask("The bar with Sam"); XCTAssertTrue(id("ask.held").waitForExistence(timeout: 12)); sleep(3); shot("a35 held")
        XCTAssertFalse(has("Atlas"), "A held answer says the name")
        id("ask.pro").tap(); sleep(3); shot("a36 the offer"); XCTAssertTrue(app.buttons["Close"].firstMatch.waitForExistence(timeout: 8)); app.buttons["Close"].firstMatch.tap(); sleep(1)
        ask("Odette"); found(); XCTAssertTrue(has("Odette")); XCTAssertFalse(id("ask.held").exists)
        ask("That tiramisu I had"); found(); XCTAssertFalse(id("ask.held").exists, "The same question the same day counted twice")
        ask("That paella I had"); found(); XCTAssertFalse(id("ask.held").exists, "Finding nothing was held back")
    }
    /// Held, then paid for with Apple's test store: the answer that was waiting is there.
    func testAHeldAnswerThenPro() throws {
        let store = try SKTestSession(configurationFileNamed: "ChiliPro"); store.resetToDefaultState(); store.clearTransactions(); store.disableDialogs = true
        defer { store.clearTransactions() }
        diary(); open(["-picks", "3"]); sleep(3)
        ask("The bar with Sam"); XCTAssertTrue(id("ask.held").waitForExistence(timeout: 12)); id("ask.pro").tap()
        XCTAssertTrue(id("pro.buy").waitForExistence(timeout: 20), "No plans"); sleep(1); id("pro.buy").tap()
        XCTAssertTrue(id("goingPro.go").waitForExistence(timeout: 40), "Bought, and nothing happened"); sleep(1); id("goingPro.go").tap(); sleep(3); shot("a37 paid for")
        XCTAssertFalse(id("ask.held").exists, "Still held after paying"); XCTAssertTrue(id("ask.choice.0").waitForExistence(timeout: 8) || has("Atlas"), "The answer didn't come")
    }
    /// Three used, and the month after they're back. A clock moved to the month before gives nothing.
    func testNextMonthAskingWorksAgain() {
        diary(); open(["-picks", "2"]); sleep(3)
        ask("That tiramisu I had"); found(); XCTAssertTrue(id("ask.action").waitForExistence(timeout: 5))
        again(); ask("The bar with Sam"); XCTAssertTrue(id("ask.held").waitForExistence(timeout: 12)); XCTAssertTrue(has("You've had your three free ones this month."))
        app.terminate(); open(["-monthsOn", "-1"]); sleep(3); ask("The bar with Sam"); XCTAssertTrue(id("ask.held").waitForExistence(timeout: 12), "An earlier month gave more")
        app.terminate(); open(["-monthsOn", "1"]); sleep(3); ask("The bar with Sam"); found(); XCTAssertFalse(id("ask.held").exists, "A new month gave nothing"); XCTAssertTrue(id("ask.choice.0").exists)
        again(); ask("How many coffees this year?"); found(); XCTAssertFalse(id("ask.held").exists)
        again(); ask("What should I order at Cicheti?"); found(); XCTAssertFalse(id("ask.held").exists)
        again(); ask("That tiramisu I had"); XCTAssertTrue(id("ask.held").waitForExistence(timeout: 12), "The new month never ran out")
    }
    /// Pro comes up by itself once a place has been opened from an answer and they're back: once, never over an answer they're
    /// reading, and once a day whatever else is let through.
    func testAnOfferAfterAUsefulAnswer() {
        diary(); open(["-ask.offered", "0"]); sleep(3)
        ask("That tiramisu I had"); found(); sleep(6); XCTAssertFalse(id("pro.buy").waitForExistence(timeout: 3), "It came up over the answer")
        visitAndBack(); XCTAssertTrue(id("pro.buy").waitForExistence(timeout: 3), "Nothing came up. Field \(id("ask.field").exists), on screen: \(app.staticTexts.allElementsBoundByIndex.prefix(30).map(\.label)), buttons: \(app.buttons.allElementsBoundByIndex.prefix(20).map(\.label))"); shot("a42 after a useful answer")
        app.buttons["Close"].firstMatch.tap(); XCTAssertTrue(id("ask.action").waitForExistence(timeout: 6)); XCTAssertTrue(id("ask.action").isHittable, "The answer is gone")
        app.terminate(); open(["-keepOffered"]); sleep(3); ask("That tiramisu I had"); found(); visitAndBack(); sleep(2); XCTAssertFalse(id("pro.buy").waitForExistence(timeout: 3), "Another one the same day")
    }
    /// Not in the visit where they were told the free ones are gone.
    func testNoOfferAfterTheLimit() {
        diary(); open(["-picks", "2", "-ask.offered", "0"]); sleep(3)
        ask("That tiramisu I had"); found(); again(); ask("The bar with Sam"); XCTAssertTrue(id("ask.held").waitForExistence(timeout: 12))
        ask("That tiramisu I had"); found(); visitAndBack(); sleep(2); XCTAssertFalse(id("pro.buy").waitForExistence(timeout: 3), "The limit and an offer in one visit")
    }
    /// The visit from the answer, closed, and back to the answer. Long enough there for the prices to come in.
    private func visitAndBack() {
        XCTAssertTrue(id("ask.action").waitForExistence(timeout: 6)); id("ask.action").tap(); sleep(6)
        for _ in 0..<3 where !(id("ask.field").exists && id("ask.field").isHittable) && !id("pro.buy").exists {
            // The visit's page has a Back button of its own.
            for n in ["Close", "Back"] { let b = app.buttons[n].firstMatch; if b.exists && b.isHittable { b.tap(); break } }
            sleep(2)
        }
        XCTAssertTrue(id("ask.field").exists || id("pro.buy").exists, "Never got back to Ask")
    }
    func testWithProNothingIsHeld() { diary(); open(["-picks", "3", "-pro"]); ask("The bar with Sam"); found(); XCTAssertFalse(id("ask.held").exists) }

    // MARK: Text size, motion, the other tabs

    func testVeryLargeText() {
        size = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        diary(); open(); shot("b1 large, resting"); id("ask.field").tap(); sleep(1); shot("b2 large, keyboard up")
        XCTAssertLessThan(id("ask.field").frame.maxY, app.keyboards.firstMatch.frame.minY + 1)
        app.typeText("That tiramisu I had\n"); found(); sleep(2); shot("b3 large, found")
        let go = id("ask.action"); for _ in 0..<5 where !go.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(go.isHittable); shot("b4 large, further down")
        ask("That falafel I had last year"); found(); sleep(1); shot("b5 large, one of these")
    }
    /// Switched on for the simulator before the run: `xcrun simctl spawn <id> defaults write com.apple.Accessibility ReduceMotionEnabled 1`.
    func testReduceMotion() throws {
        guard UIAccessibility.isReduceMotionEnabled else { throw XCTSkip("Reduce Motion is off") }
        diary(); open(); ask("That tiramisu I had"); found(); sleep(2); shot("b6 less motion"); XCTAssertTrue(has("Cicheti")) }
    /// The answer is still there after a look at Home, and Home is as light as it was.
    func testLeavingAndComingBack() {
        diary(); open(["-appearance", "1"]); ask("That tiramisu I had"); found(); sleep(2); shot("b7 dark in a light app")
        app.tabBars.buttons["Home"].tap(); sleep(2); shot("b8 home is light"); app.tabBars.buttons["Ask"].tap(); sleep(2); shot("b9 back")
        XCTAssertTrue(id("ask.action").exists)
        XCUIDevice.shared.press(.home); sleep(2); app.activate(); sleep(2); XCTAssertTrue(id("ask.action").exists)
    }

    // MARK: Steps

    private func launch(_ more: [String], tab: String = "ask") {
        app.launchArguments = ["-api", Self.api, "-localToken", me.token, "-onboarded", "YES", "-whatsnew.seen", "1.3.6", "-pro.nudge", "<7b226f70656e696e6773223a312c22726174696e67223a66616c73657d>", "-asked.sharePhotos", "YES", "-asked.account", "YES", "-tab", tab] + (unasked ? [] : ["-askYes"]) + size
            // The free three are counted on the phone, so the tests before this one would have used them up.
            + (more.contains("-picks") || more.contains("-monthsOn") ? [] : ["-picks", "0"])
            // The month's booking too. The account keeps its own count, and every test has a new account.
            + (more.contains("-bookings.free") ? [] : ["-bookings.free", "<7b7d>"])
            // An offer that comes by itself only in the tests about it.
            + (more.contains("-ask.offered") || more.contains("-keepOffered") ? [] : ["-ask.offered", "\(Date.now.timeIntervalSinceReferenceDate)"]) + more
        app.launch()
    }
    private func open(_ more: [String] = []) { launch(more); XCTAssertTrue(id("ask.field").waitForExistence(timeout: 40), "Ask never opened"); sleep(3) }
    private func ask(_ q: String) { let f = id("ask.field"); f.tap(); if !app.keyboards.firstMatch.waitForExistence(timeout: 5) { shot("no keyboard for \(q)") }; f.typeText(q + "\n") }
    /// A new conversation.
    private func again() { id("ask.new").tap(); XCTAssertTrue(id("ask.title").waitForExistence(timeout: 5)); sleep(1) }
    /// An answer landed: the looking line has gone.
    private func found(for s: TimeInterval = 14) {
        _ = id("ask.looking").waitForExistence(timeout: 3)
        // The first time on a phone, iOS asks about the location over the looking line, and Ask waits for the answer.
        // The made-up visits are in Singapore and the test phone stands in Dubai, so no.
        let no = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons.matching(NSPredicate(format: "label BEGINSWITH 'Don'")).firstMatch
        if id("ask.looking").exists, no.waitForExistence(timeout: 3) { no.tap() }
        XCTAssertTrue(id("ask.looking").waitForNonExistence(timeout: s), "Still looking"); sleep(1)
        XCTAssertFalse(app.staticTexts.allElementsBoundByIndex.contains { $0.label.contains("\u{2026}") }, "Something is cut short")
    }
    private func id(_ s: String) -> XCUIElement { app.descendants(matching: .any)[s].firstMatch }
    private func has(_ s: String) -> Bool { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch.waitForExistence(timeout: 3) }
    private func shot(_ name: String) {
        let s = app.screenshot(), a = XCTAttachment(screenshot: s); a.name = name; a.lifetime = .keepAlways; add(a)
        if let o = ProcessInfo.processInfo.environment["LOOK_OUT"] { try? s.pngRepresentation.write(to: URL(fileURLWithPath: "\(o)/\(name.replacingOccurrences(of: " ", with: "-")).png")) }
    }

    // MARK: People and their diaries

    private func diary() {
        log(me, "Cicheti", "restaurant", "Italian", "Kampong Glam", 1.3010, 103.8590, 5, ["Tiramisu"], days: 60)
        log(me, "Atlas", "bar", "", "Bugis", 1.3005, 103.8600, 5, ["Martini"], days: 80, with: ["Sam"])
        log(me, "Native", "bar", "", "Telok Ayer", 1.2805, 103.8465, 4, ["Antz"], days: 200, with: ["Sam"])
        log(me, "Al Safadi", "restaurant", "Lebanese", "Sheikh Zayed Road", 25.2170, 55.2800, 4, ["Hummus"], days: 170, city: "Dubai", country: "AE")
        log(me, "Bait Maryam", "restaurant", "Lebanese", "JLT", 25.0740, 55.1440, 5, ["Fatteh"], days: 290, city: "Dubai", country: "AE")
        log(me, "Nylon Coffee", "coffee", "", "Everton Park", 1.2765, 103.8390, 5, ["Coffee"], days: 20)
        log(me, "Apartment Coffee", "coffee", "", "Selegie", 1.3030, 103.8500, 4, ["Coffee"], days: 25)
        log(me, "Odette", "restaurant", "French", "City Hall", 1.2900, 103.8515, 5, ["Beetroot"], days: 100)
        log(me, "Burnt Ends", "restaurant", "Barbecue", "Dempsey", 1.3040, 103.8100, 5, ["Sanger"], days: 40)
        log(me, "Keng Eng Kee", "restaurant", "Chinese", "Bukit Merah", 1.2850, 103.8080, 4, ["Crab"], days: 50)
        log(me, "Fortuna", "restaurant", "Italian", "Craig Road", 1.2780, 103.8420, 4, ["Pizza"], days: 55)
    }
    private func company(tokyo: Bool = true) {
        priya = signIn("Priya " + tag); sam = signIn("Sam " + tag)
        for p in [priya!, sam!] { api(p, "PATCH", "/me", ["shareVisits": true]); api(me, "POST", "/friends/\(p.id)/request", [:]); api(p, "POST", "/friends/\(me.id)/accept", [:]) }
        log(priya, "Burnt Ends", "restaurant", "Barbecue", "Dempsey", 1.3040, 103.8100, 5, ["Sanger"], days: 12)
        log(sam, "Burnt Ends", "restaurant", "Barbecue", "Dempsey", 1.3040, 103.8100, 2, ["Ribs"], days: 14)
        log(priya, "Labyrinth", "restaurant", "Singaporean", "Esplanade", 1.2898, 103.8558, 5, ["Chilli crab"], days: 15)
        log(sam, "Zén", "restaurant", "Nordic", "Bukit Pasoh", 1.2790, 103.8400, 5, ["Onion"], days: 18)
        if tokyo { ramen() }
    }
    private func ramen() {
        log(priya, "Nakiryu", "restaurant", "Japanese ramen", "Otsuka", 35.7270, 139.7300, 5, ["Ramen"], days: 90, city: "Tokyo", country: "JP")
        log(priya, "Ramen Fuunji", "restaurant", "Japanese ramen", "Yoyogi", 35.6860, 139.6970, 5, ["Ramen"], days: 91, city: "Tokyo", country: "JP")
        log(sam, "Ramen Nagi", "restaurant", "Japanese ramen", "Shinjuku", 35.6940, 139.7040, 4, ["Ramen"], days: 92, city: "Tokyo", country: "JP")
    }
    private func signIn(_ name: String) -> Someone {
        let d = raw("POST", "/auth/dev", nil, ["name": name]).1 as? [String: Any], u = d?["user"] as? [String: Any]
        return Someone(id: u?["id"] as? String ?? "", token: d?["token"] as? String ?? "")
    }
    private func log(_ p: Someone, _ name: String, _ kind: String, _ cuisine: String, _ area: String, _ lat: Double, _ lng: Double, _ verdict: Int, _ dishes: [String], days: Int,
                     city: String = "Singapore", country: String = "SG", with: [String] = []) {
        let when = Date.now.addingTimeInterval(-86_400 * Double(days)), id = "t-" + name.lowercased().replacingOccurrences(of: " ", with: "-")
        let had = "[" + dishes.map { "{\"name\":\"\($0)\",\"qty\":1,\"star\":true}" }.joined(separator: ",") + "]"
        api(p, "PUT", "/visits/\(UUID().uuidString.lowercased())", ["place": ["key": id, "name": name, "experience": kind, "cuisine": cuisine, "area": area, "city": city, "country": country, "lat": lat, "lng": lng, "applePlaceId": id],
            "visitDate": when.ISO8601Format(), "verdict": verdict, "moment": "Dinner", "vibes": [String](), "answers": ["_day": when.formatted(.iso8601.year().month().day()), "dishes": had], "withNames": with, "note": "My note about \(name)."])
    }
    private func api(_ p: Someone, _ method: String, _ path: String, _ body: [String: Any]) {
        let r = raw(method, path, p, body); XCTAssertTrue((200..<300).contains(r.0), "\(method) \(path): \(r)")
    }
    private func raw(_ method: String, _ path: String, _ p: Someone?, _ body: [String: Any]? = nil) -> (Int, Any?) {
        var r = URLRequest(url: URL(string: Self.api + "/api/native" + path)!, timeoutInterval: 10)
        r.httpMethod = method
        if let p { r.setValue("Bearer " + p.token, forHTTPHeaderField: "Authorization") }
        if let body { r.httpBody = try? JSONSerialization.data(withJSONObject: body); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        var out: (Int, Any?) = (0, nil)
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: r) { d, res, _ in out = ((res as? HTTPURLResponse)?.statusCode ?? 0, d.flatMap { try? JSONSerialization.jsonObject(with: $0) }); done.signal() }.resume()
        _ = done.wait(timeout: .now() + 12)
        return out
    }
}
