import XCTest

/// A crew's chat: joining it, votes, trips, bills, and what happens when somebody leaves, is taken out or is in the UK.
/// The demo first; then Ana on the phone with Ben and Cleo through a Chili server on this Mac (CHILI_API).
final class ChatCrewUITests: ChatCase {
    private func crew(_ args: String...) {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-tab", "friends", "-chat", "crew:demo-crew"] + args + extra
        app.launch()
    }

    // MARK: Demo

    /// Everyone's words with their names, a vote you cast and settle, and a day everybody can say they're coming to.
    func testAVoteBecomesThePlan() {
        crew()
        let last = says("Added the steak place"); ready(last)
        XCTAssertTrue(says("Mei: Added the steak place").exists || last.label.contains(": Added"), "It doesn't say who wrote it")
        shot("crew-chat")
        let option = choice("Odette"); bring(option); shot("crew-vote")
        option.tap()
        until("your vote counted", 6) { (option.value as? String ?? "").contains("You voted for this") }
        let go = app.buttons["chat.vote.settle"]; bring(go); shot("crew-vote-all"); go.tap()
        XCTAssertTrue(app.buttons["Book a table"].waitForExistence(timeout: 8), "No plan from the vote"); sleep(1); shot("crew-plan")
        XCTAssertTrue(says("Going:").exists, "It doesn't say who's coming")
    }

    /// Asking one: two places and a day.
    func testAskingWhereToGo() {
        crew()
        let more = app.buttons["chat.more"]; ready(more); more.tap()
        ready(app.buttons["Ask where to go"]); shot("crew-more"); app.buttons["Ask where to go"].tap()
        let places = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Vote on '"))
        ready(places.firstMatch); shot("crew-ask")
        XCTAssertFalse(app.buttons["chat.vote.ask"].isEnabled, "One can be sent with no places")
        let names = [places.element(boundBy: 0).label, places.element(boundBy: 1).label]
        for n in names { let b = app.buttons[n].firstMatch; for _ in 0..<4 where !b.isHittable { app.swipeUp() }; b.tap(); sleep(1) }
        shot("crew-ask-two")
        app.buttons["chat.vote.ask"].tap()
        XCTAssertTrue(says("Where to?").waitForExistence(timeout: 8), "No vote in the chat"); sleep(1); shot("crew-asked")
    }

    /// The trip in the chat: its days, who added what, and a place of yours.
    func testATripInTheChat() {
        crew()
        let trip = app.buttons["chat.trip"].firstMatch
        XCTAssertTrue(trip.waitForExistence(timeout: 20))
        for _ in 0..<5 where !trip.isHittable { app.swipeDown() }
        sleep(1); shot("crew-trip-card"); trip.tap()
        ready(app.buttons["chat.trip.add"]); XCTAssertTrue(says("is planning it").exists); shot("crew-trip")
        app.buttons["chat.trip.add"].tap()
        let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add: ' AND NOT (label CONTAINS 'Odette' OR label CONTAINS 'Atlas Bar' OR label CONTAINS 'Tippling' OR label CONTAINS 'Candlenut' OR label CONTAINS 'Burnt Ends')")).firstMatch
        ready(first); shot("crew-trip-choose"); first.tap()
        ready(app.buttons["Any day"]); shot("crew-trip-day"); app.buttons["Any day"].tap()
        for _ in 0..<5 where !says("Added by you").exists { app.swipeUp() }
        XCTAssertTrue(says("Added by you").waitForExistence(timeout: 5), "Your place isn't in it"); shot("crew-trip-added")
    }

    /// Not in it yet: who is, what joining means, and nothing of what they say. Then in, and out again.
    func testComingInAndLeaving() {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-tab", "friends", "-crew", "-crewDoor"] + extra
        app.launch()
        let row = app.buttons["crew.chat"]; ready(row, 30); shot("crew-page"); row.tap()
        let join = app.buttons["chat.join"]; ready(join); shot("crew-door")
        XCTAssertFalse(says("steak").exists, "It shows what they say"); XCTAssertFalse(app.descendants(matching: .any)["chat.box"].exists)
        join.tap()
        XCTAssertTrue(says("You joined the chat").waitForExistence(timeout: 8)); write("Hello all"); XCTAssertTrue(says("You: Hello all").waitForExistence(timeout: 6)); shot("crew-in")
        app.buttons["More for Thursday dinner lot"].tap(); ready(app.buttons["Who's in the chat"]); shot("crew-menu"); app.buttons["Who's in the chat"].tap()
        sleep(1); shot("crew-people"); app.buttons["Close"].firstMatch.tap(); sleep(1)
        app.buttons["More for Thursday dinner lot"].tap(); ready(app.buttons["Leave the chat"]); app.buttons["Leave the chat"].tap()
        sleep(1); shot("crew-leave"); app.buttons.matching(identifier: "Leave the chat").allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(join.waitForExistence(timeout: 8), "Still in it"); XCTAssertFalse(says("Hello all").exists)
    }

    /// Your own trip goes to a crew from its page.
    func testSendingATrip() {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-tab", "trips", "-tripsMade", "one"] + extra
        app.launch()
        let trip = app.descendants(matching: .any)["trips.next"].firstMatch
        ready(trip, 30); trip.tap()
        let more = app.buttons["trip.more"]; ready(more); more.tap()
        ready(app.buttons["Send it in a chat"]); shot("trip-menu"); app.buttons["Send it in a chat"].tap()
        let to = app.buttons["Send it to Thursday dinner lot"]; ready(to); shot("trip-send"); to.tap()
        XCTAssertTrue(says("Sent to Thursday dinner lot").waitForExistence(timeout: 5))
    }

    private func choice(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == 'chat.vote.option' AND label == %@", name)).firstMatch
    }

    // MARK: Three people

    private struct Table { let ana, ben, cleo: Someone; let id: String; var at: String { "/chats/with/crew:\(id)" } }
    /// A crew of three. Ben and Cleo are in its chat, Ana isn't yet.
    private func table() throws -> Table {
        let (ana, ben) = try two(), cleo = signIn("Cleo")
        _ = raw("POST", "/friends/\(ana.id)/request", cleo, [:]); _ = raw("POST", "/friends/\(cleo.id)/accept", ana, [:])
        XCTAssertEqual(raw("GET", "/chats", cleo).0, 200)
        let made = raw("POST", "/crews", ana, ["name": "Thursday lot", "memberIds": [ben.id, cleo.id]]).1 as? [String: Any]
        let t = Table(ana: ana, ben: ben, cleo: cleo, id: made?["id"] as? String ?? "")
        for p in [ben, cleo] { XCTAssertLessThan(raw("POST", "/chats/crews/\(t.id)/join", p, [:]).0, 300) }
        return t
    }
    private func page(_ t: Table, _ p: Someone) -> [String: Any] { raw("GET", t.at, p).1 as? [String: Any] ?? [:] }
    private func texts(_ t: Table, _ p: Someone) -> [String] { (page(t, p)["messages"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String } }
    private func new() -> String { UUID().uuidString.lowercased() }
    private func comeIn(_ t: Table, _ args: String...) {
        open(t.ana, args: ["-chat", "crew:\(t.id)"] + args)
        let join = app.buttons["chat.join"]; ready(join, 30); shot("three-door"); join.tap()
        XCTAssertTrue(app.descendants(matching: .any)["chat.box"].waitForExistence(timeout: 12), "Not in")
    }

    /// Ana comes in, and all three talk: names, answers, marks, who's writing and who has read it.
    func testThreePeopleTalk() throws {
        let t = try table()
        _ = raw("POST", t.at + "/messages", t.ben, ["id": new(), "text": "Before she came"])
        comeIn(t)
        XCTAssertFalse(says("Before she came").exists, "She sees what was said before she came")
        write("Evening, both")
        until("it with Ben and Cleo") { self.texts(t, t.ben).contains("Evening, both") && self.texts(t, t.cleo).contains("Evening, both") }
        let hers = (page(t, t.ben)["messages"] as? [[String: Any]])?.first { $0["text"] as? String == "Evening, both" }?["id"] as? String ?? ""
        _ = raw("POST", t.at + "/typing", t.ben, [:])
        XCTAssertTrue(says("Ben is typing").waitForExistence(timeout: 8), "No dots")
        _ = raw("POST", t.at + "/messages", t.ben, ["id": new(), "text": "Evening", "replyTo": hers])
        _ = raw("POST", t.at + "/messages", t.cleo, ["id": new(), "text": "Starving"])
        XCTAssertTrue(says("Ben: Evening").waitForExistence(timeout: 12)); XCTAssertTrue(says("Cleo: Starving").waitForExistence(timeout: 12))
        _ = raw("PUT", "/chats/messages/\(hers)/reaction", t.ben, ["kind": "spicy"]); _ = raw("PUT", "/chats/messages/\(hers)/reaction", t.cleo, ["kind": "spicy"])
        let mark = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Ben: Spicy' AND label CONTAINS 'Cleo: Spicy'")).firstMatch
        XCTAssertTrue(mark.waitForExistence(timeout: 12), "Their marks never came"); sleep(1); shot("three-talk")
        write("Eight?")
        until("it with them") { self.texts(t, t.ben).contains("Eight?") }
        let eight = (page(t, t.ben)["messages"] as? [[String: Any]])?.first { $0["text"] as? String == "Eight?" }?["id"] as? String ?? ""
        _ = raw("POST", t.at + "/read", t.ben, ["upTo": eight])
        XCTAssertTrue(says("Seen by Ben").waitForExistence(timeout: 12))
        _ = raw("POST", t.at + "/read", t.cleo, ["upTo": eight])
        XCTAssertTrue(says("Seen by everyone").waitForExistence(timeout: 12)); shot("three-seen")
    }

    /// Ben asks, all three vote, and it becomes a plan with all of them going.
    func testAVoteBetweenThree() throws {
        let t = try table(); comeIn(t)
        var red = Self.bar; red["key"] = "test-red"; red["applePlaceId"] = "test-red"; red["name"] = "Red Frog"
        let vote = new(), day = "2027-03-04"
        XCTAssertLessThan(raw("POST", t.at + "/votes", t.ben, ["id": vote, "options": [["placeKey": "test-bar", "place": Self.bar], ["placeKey": "test-red", "place": red]], "day": day]).0, 300)
        let option = choice("Red Frog"); ready(option, 15); shot("three-vote"); option.tap()
        until("her vote on the server") { ((self.page(t, t.ben)["votes"] as? [[String: Any]])?.first?["options"] as? [[String: Any]])?.last?["voices"] as? [String] == [t.ana.id] }
        for p in [t.ben, t.cleo] { XCTAssertLessThan(raw("PUT", "/chats/votes/\(vote)", p, ["placeKey": "test-red"]).0, 300) }
        let go = app.buttons["chat.vote.settle"]; ready(go, 15); shot("three-voted"); go.tap()
        XCTAssertTrue(app.buttons["Add to calendar"].waitForExistence(timeout: 12), "No plan"); sleep(1); shot("three-plan")
        let going = says("Going:"); XCTAssertTrue(going.label.contains("Ben") && going.label.contains("Cleo") && going.label.contains("you"), going.label)
    }

    /// Ben's trip: Ana opens it and adds a place, which Ben gets.
    func testAFriendsTrip() throws {
        let t = try table(); comeIn(t)
        let stop: [String: Any] = ["placeKey": "test-bar", "name": "Duxton Cellar", "kind": "bar", "slot": 4, "city": "Singapore", "country": "SG", "lat": 1.279, "lng": 103.843]
        let plan: [String: Any] = ["title": "Lisbon in March", "first": "2027-03-04", "last": "2027-03-05", "days": [["day": "2027-03-04", "stops": [stop]], ["day": "2027-03-05", "stops": []]]]
        XCTAssertLessThan(raw("POST", t.at + "/trips", t.ben, ["id": new(), "tripId": new(), "trip": plan]).0, 300)
        let card = app.buttons["chat.trip"].firstMatch; ready(card, 15); shot("three-trip"); card.tap()
        XCTAssertTrue(says("Ben is planning it").waitForExistence(timeout: 8)); shot("three-trip-open")
        let id = ((page(t, t.ben)["trips"] as? [[String: Any]])?.first?["id"] as? String) ?? ""
        var red = Self.bar; red["key"] = "test-red"; red["applePlaceId"] = "test-red"; red["name"] = "Red Frog"
        XCTAssertLessThan(raw("POST", "/chats/trips/\(id)/stops", t.cleo, ["placeKey": "test-red", "place": red, "day": "2027-03-05"]).0, 300)
        XCTAssertTrue(says("Added by Cleo").waitForExistence(timeout: 15), "Cleo's place never came"); shot("three-trip-added")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(says("Cleo added Red Frog").waitForExistence(timeout: 8)); sleep(1); shot("three-trip-line")
    }

    /// Taken out of the crew while reading its chat: what was said goes from her phone.
    func testTakenOut() throws {
        let t = try table()
        // Ben's crew this time: only whoever started it may take somebody out.
        let made = raw("POST", "/crews", t.ben, ["name": "Ben's lot", "memberIds": [t.ana.id]]).1 as? [String: Any], id = made?["id"] as? String ?? ""
        let b = Table(ana: t.ana, ben: t.ben, cleo: t.cleo, id: id)
        _ = raw("POST", "/chats/crews/\(id)/join", t.ben, [:])
        comeIn(b)
        _ = raw("POST", b.at + "/messages", t.ben, ["id": new(), "text": "Only for us"])
        XCTAssertTrue(says("Only for us").waitForExistence(timeout: 12))
        XCTAssertLessThan(raw("PUT", "/crews/\(id)", t.ben, ["removeIds": [t.ana.id]]).0, 300)
        XCTAssertTrue(says("Only for us").waitForNonExistence(timeout: 20), "Still there after she was taken out"); sleep(1); shot("three-out")
        XCTAssertFalse(app.descendants(matching: .any)["chat.box"].exists, "She can still write")
    }

    /// The crew's page: somebody new is told apart, and reported.
    func testReportingACrew() throws {
        let t = try table(); comeIn(t)
        app.buttons["More for Thursday lot"].tap(); ready(app.buttons["Report crew"]); app.buttons["Report crew"].tap()
        ready(app.buttons["Harassment"]); shot("three-report"); app.buttons["Harassment"].tap()
        XCTAssertTrue(says("Thanks. We'll look at it").waitForExistence(timeout: 8))
    }

    /// The UK: by the App Store's country, and by the phone's clock while somebody's there. Neither the row nor the chat.
    func testACrewInTheUK() throws {
        let t = try table()
        for args in [["-store", "GBR"], ["-store", "SGP", "-clock", "Europe/London"]] {
            open(t.ana, args: ["-chat", "crew:\(t.id)"] + args)
            sleep(8); shot("crew-uk-\(args.count)")
            XCTAssertFalse(app.buttons["chat.join"].exists, "She can join"); XCTAssertFalse(app.descendants(matching: .any)["chat.box"].exists)
            until("the others see she isn't in it") { ((self.page(t, t.ben)["people"] as? [[String: Any]])?.first { $0["id"] as? String == t.ana.id })?["in"] as? Bool == false }
            app.terminate()
        }
    }
}
