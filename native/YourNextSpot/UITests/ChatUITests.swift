import XCTest

/// The chat with a friend, about places. The first tests run on the demo; the last ones are two people on a Chili server
/// running on this Mac, one on the phone and one through the server. Never the real server.
final class ChatUITests: ChatCase {   // CHILI_API: the last ones want a server
    // MARK: Demo

    /// She's sent a place: wanting to go too, picking a day, then writing something.
    func testAPlaceFromSentToADayPicked() {
        demo("-chat", "f-priya")
        let want = app.buttons["I want to go"]
        ready(want); shot("chat-sent")
        XCTAssertTrue(says("We're going. I'm not asking.").exists)
        want.tap()
        ready(app.buttons["Pick a day"]); XCTAssertTrue(says("You both want to go").exists); shot("chat-both")
        app.buttons["Pick a day"].tap()
        ready(app.buttons["chat.day.pick"]); shot("chat-day"); app.buttons["chat.day.pick"].tap()
        ready(app.buttons["Book a table"]); XCTAssertTrue(app.buttons["Add to calendar"].isHittable); shot("chat-planned")
        write("Bring your card")
        XCTAssertTrue(says("You: Bring your card").waitForExistence(timeout: 6), "Not in the chat"); shot("chat-said")
        app.buttons["Send a place"].tap()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 6)); sleep(1); shot("chat-choose")
    }

    /// The night after: your verdict is asked for here, and the card then says what you gave it.
    func testHowItWas() {
        demo("-chat", "f-priya", "-chatAfter")
        XCTAssertTrue(says("How was").waitForExistence(timeout: 20)); sleep(1); shot("chat-after")
        XCTAssertFalse(app.buttons["Book a table"].exists, "Still offering a table for last night")
        ready(app.buttons["Would go back"]); app.buttons["Would go back"].tap()
        XCTAssertTrue(says("You, Would go back").waitForExistence(timeout: 8), "The card doesn't say it"); sleep(1); shot("chat-rated")
        XCTAssertFalse(says("We didn't go").exists, "Asked again")
    }

    /// Friends: Chats is at the top and says there's something new. Priya's chat is behind it, and it's no longer new once read.
    func testChatsAreAtTheTopOfFriends() {
        demo()
        let door = app.buttons["chats"]
        ready(door); XCTAssertTrue((door.value as? String ?? "").contains("new"), "Nothing new on Chats: \(door.value ?? "")")
        // Two chats with something new: the same number here and on the tab, though it's three messages.
        XCTAssertTrue((door.value as? String ?? "").hasPrefix("2 "), "Chats says \(door.value ?? "")")
        sleep(1); shot("friends-chats"); door.tap()
        let priya = app.buttons.matching(identifier: "chats.talk").matching(NSPredicate(format: "label CONTAINS 'Priya'")).firstMatch
        ready(priya); XCTAssertTrue((priya.value as? String ?? "").contains("new")); XCTAssertTrue(app.buttons["Message Mei"].exists, "Nobody new to write to")
        shot("chats"); priya.tap()
        ready(app.buttons["I want to go"]); app.navigationBars.buttons.firstMatch.tap()
        ready(priya); XCTAssertFalse((priya.value as? String ?? "").contains("new"), "Still new after reading it"); shot("chats-read")
        app.navigationBars.buttons.firstMatch.tap(); ready(door)
    }

    /// Somebody's name on the leaderboard is their profile, also when they've written to you.
    func testANameOpensTheirProfile() {
        demo()
        ready(app.buttons["chats"])
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Priya' AND NOT identifier BEGINSWITH 'chats' AND NOT label CONTAINS 'Thursday'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10)); for _ in 0..<6 where !row.isHittable { app.swipeUp() }
        sleep(1); row.tap()
        ready(app.buttons["More for Priya"]); XCTAssertFalse(app.descendants(matching: .any)["chat.box"].exists, "It opened the chat"); shot("friend-profile")
    }

    /// Mei's Chili is too old: Chats says so, and there's something to do about it.
    func testSomebodyWithoutChats() {
        demo("-chatOld", "-chats")
        let mei = app.buttons["Invite Mei to chat"]; ready(mei); shot("chats-old"); mei.tap()
        ready(app.buttons["chat.reach"]); XCTAssertTrue(says("Mei can't get chats yet").exists); shot("reach")
        app.buttons["Send a place as a link"].tap(); XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 6))
    }

    /// Somebody you've never written to: a place is offered, and the box is there too.
    func testANewChatStartsWithAPlace() {
        demo("-chat", "f-mei")
        let who = app.buttons["chat.start"]; ready(who); shot("chat-empty")
        // What you owe her is there before anybody has written, and she isn't half under it.
        let owed = app.buttons["chat.tab"]; XCTAssertTrue(owed.waitForExistence(timeout: 8), "Nothing about the bill")
        XCTAssertGreaterThanOrEqual(who.frame.minY, owed.frame.maxY - 1, "It opens scrolled down")
        XCTAssertTrue(app.descendants(matching: .any)["chat.box"].exists)
        XCTAssertTrue(app.buttons["Choose another place"].exists)
        let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Send ' AND label CONTAINS ' to Mei'")).firstMatch
        ready(first); first.tap()
        XCTAssertTrue(says("Waiting for Mei").waitForExistence(timeout: 8)); XCTAssertTrue(app.descendants(matching: .any)["chat.box"].waitForExistence(timeout: 5))
        sleep(1); shot("chat-started")
    }

    /// Sending a Reel's place to a friend lands in that chat.
    func testAReelSentToAFriendOpensTheChat() {
        demo("-shareIn", "one")
        let priya = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Send it to Priya'")).firstMatch
        XCTAssertTrue(priya.waitForExistence(timeout: 20)); ready(priya); shot("reel-faces"); priya.tap()
        XCTAssertTrue(says("Waiting for Priya").waitForExistence(timeout: 12), "Not in the chat"); sleep(1); shot("reel-sent")
    }

    /// Or with words, and no place at all.
    func testANewChatStartsWithWords() {
        demo("-chat", "f-mei")
        write("Are you around on Friday?")
        XCTAssertTrue(says("You: Are you around on Friday?").waitForExistence(timeout: 6)); XCTAssertFalse(app.buttons["Choose another place"].exists)
        sleep(1); shot("chat-words")
    }

    /// The bill and the card's day load after the words. The chat still opens at its end, and stays there.
    func testAChatWithABillOpensAtItsEnd() {
        demo("-chat", "f-priya", "-chatPlan")
        let last = app.buttons["Add to calendar"], box = app.descendants(matching: .any)["chat.box"].firstMatch
        XCTAssertTrue(last.waitForExistence(timeout: 20)); XCTAssertTrue(box.waitForExistence(timeout: 8))
        XCTAssertTrue(says("owes you").waitForExistence(timeout: 20), "No bill in this chat")
        sleep(3); shot("chat-opens-at-end")
        XCTAssertTrue(last.isHittable && last.frame.maxY <= box.frame.minY + 1, "The end of the chat is behind the box")
        let down = app.buttons["Go to the newest"], seen = app.descendants(matching: .any)["chat.howfar"].firstMatch
        XCTAssertFalse(down.exists, "It says there's more below")
        if seen.exists { XCTAssertLessThanOrEqual(seen.frame.maxY, box.frame.minY + 1, "The line under the last message is behind the box") }
        app.swipeDown(); app.swipeDown(); sleep(2)
        if down.exists {
            down.tap(); XCTAssertTrue(down.waitForNonExistence(timeout: 4), "The arrow stays after going to the newest")
            sleep(1); XCTAssertTrue(last.isHittable && last.frame.maxY <= box.frame.minY + 1, "The arrow stops short of the end")
            if seen.exists { XCTAssertLessThanOrEqual(seen.frame.maxY, box.frame.minY + 1, "The arrow stops short of the last line") }
        }
        shot("chat-back-at-end")
    }

    /// What you send is there to read, above the box, with the keyboard up and every time.
    func testWhatYouSendStaysInSight() {
        demo("-chat", "f-priya")
        ready(app.buttons["I want to go"])
        let box = app.descendants(matching: .any)["chat.box"].firstMatch
        for t in ["Tap tap", "Are you there?", "Eight o'clock then"] {
            write(t)
            let mine = says("You: " + t)
            until("\(t) above the box", 5) { mine.exists && mine.isHittable && mine.frame.maxY <= box.frame.minY + 1 }
        }
        shot("chat-in-sight")
    }

    /// Everything one message can do: a mark on hers, an answer by swiping, then yours changed and taken back.
    func testWhatAMessageCanDo() {
        demo("-chat", "f-priya", "-chatTyping")
        let hers = says("Priya: We're going. I'm not asking."); ready(hers)
        XCTAssertTrue(says("Priya is typing").exists, "No dots"); shot("chat-typing")
        hers.press(forDuration: 1.2); ready(app.buttons["Spicy"]); shot("chat-hold")
        XCTAssertFalse(app.buttons["Edit"].exists, "Offers to change her words"); app.buttons["Spicy"].tap()
        XCTAssertTrue(app.buttons["You: Spicy"].waitForExistence(timeout: 5), "No mark on it"); sleep(1); shot("chat-mark")
        app.buttons["You: Spicy"].tap(); XCTAssertTrue(app.buttons["You: Spicy"].waitForNonExistence(timeout: 5), "The mark stays")
        swipeRight(hers)
        XCTAssertTrue(says("Answering Priya").waitForExistence(timeout: 5), "The swipe doesn't answer"); shot("chat-answering")
        write("Fine, ten")
        let mine = says("You: Fine, ten")
        XCTAssertTrue(mine.waitForExistence(timeout: 6)); XCTAssertTrue((mine.value as? String ?? "").contains("We're going"), "It doesn't say what it answers"); sleep(1); shot("chat-answered")
        XCTAssertFalse(says("Answering Priya").exists)
        mine.press(forDuration: 1.2); ready(app.buttons["Edit"]); app.buttons["Edit"].tap()
        let box = app.descendants(matching: .any)["chat.box"].firstMatch
        until("the words in the box") { box.value as? String == "Fine, ten" }
        shot("chat-editing"); box.typeText(" o'clock"); app.buttons["Save"].tap()
        let changed = says("You: Fine, ten o'clock")
        XCTAssertTrue(changed.waitForExistence(timeout: 6)); XCTAssertTrue((changed.value as? String ?? "").contains("Edited")); sleep(1); shot("chat-edited")
        changed.press(forDuration: 1.2); ready(app.buttons["Take it back"]); app.buttons["Take it back"].tap()
        XCTAssertTrue(changed.waitForNonExistence(timeout: 6), "Still there")
    }

    // MARK: Two people

    /// Sent, delivered, read, his dots, his mark and his changed words all turn up on her screen by themselves.
    func testWhatsHappeningOnTheOtherPhone() throws {
        let (ana, ben) = try two()
        open(ana, "-chat", ben.id)
        write("Dinner tonight?")   // words first: no place in this chat
        until("it with Ben") { self.lines(ben, ana) == ["Dinner tonight?"] }
        until("delivered") { self.says("Delivered").exists }
        let hers = messages(ben, ana)[0]["id"] as? String ?? ""
        _ = raw("POST", "/chats/with/\(ana.id)/read", ben, ["upTo": hers])
        until("read") { self.says("Seen").exists }
        _ = raw("POST", "/chats/with/\(ana.id)/typing", ben, [:])
        XCTAssertTrue(says("Ben is typing").waitForExistence(timeout: 7), "No dots")
        let his = UUID().uuidString.lowercased()
        _ = raw("POST", "/chats/with/\(ana.id)/messages", ben, ["id": his, "text": "Yes. Wher", "replyTo": hers])
        XCTAssertTrue(says("Ben: Yes. Wher").waitForExistence(timeout: 10)); sleep(1); shot("live-answer")
        _ = raw("PUT", "/chats/messages/\(his)", ben, ["text": "Yes. Where?"])
        XCTAssertTrue(says("Ben: Yes. Where?").waitForExistence(timeout: 10), "His new words never came")
        _ = raw("PUT", "/chats/messages/\(hers)/reaction", ben, ["kind": "spicy"])
        XCTAssertTrue(app.buttons["Ben: Spicy"].waitForExistence(timeout: 10), "His mark never came"); sleep(1); shot("live-mark")
        until("what she's read") { ((self.raw("GET", "/chats/with/\(ana.id)", ben).1 as? [String: Any])?["read"] as? String) != nil }
        // She keeps reading to herself: neither of them is told any more.
        app.buttons["More for \(ben.name)"].tap(); ready(app.buttons["Report or block"]); shot("live-menu"); XCTAssertFalse(says("Read receipts").exists)
        app.terminate(); again(ana, "-profile", "-tab", "home")
        let privacy = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Privacy'")).firstMatch
        XCTAssertTrue(privacy.waitForExistence(timeout: 20)); for _ in 0..<8 where !privacy.isHittable { app.swipeUp() }; ready(privacy); privacy.tap()
        let told = app.switches["Show when I've read a message"].firstMatch
        XCTAssertTrue(told.waitForExistence(timeout: 10)); for _ in 0..<8 where !told.isHittable { app.swipeUp() }; ready(told); shot("privacy-chats")
        told.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        until("not told any more") { ((self.raw("GET", "/chats/with/\(ana.id)", ben).1 as? [String: Any])?["read"] as? String) == nil }
        app.terminate(); again(ana, "-chat", ben.id); XCTAssertTrue(says("Ben: Yes. Where?").waitForExistence(timeout: 20))
        until("delivered again") { !self.says("Seen").exists }
    }

    /// Ben paid for dinner. Ana sees what she owes in their chat, says she's paid, and he agrees.
    func testABillBetweenThem() throws {
        let (ana, ben) = try started()
        func visit(_ p: Someone, _ with: Someone, joining: String? = nil) -> String {
            let key = UUID().uuidString.lowercased(), when = Date.now.addingTimeInterval(-3600)
            var v: [String: Any] = ["place": Self.bar, "visitDate": when.ISO8601Format(), "verdict": 4, "moment": "Drinks", "vibes": [String](),
                                    "answers": ["_day": when.formatted(.iso8601.year().month().day())], "withNames": [with.name]]
            v["outingId"] = joining
            XCTAssertLessThan(raw("PUT", "/visits/\(key)", p, v).0, 300)
            return key
        }
        let his = visit(ben, ana)
        XCTAssertLessThan(raw("PUT", "/outings/by-visit/\(his)", ben, ["friendIds": [ana.id], "guests": [String](),
            "bill": ["currency": "S$", "total": 80, "mode": "even", "parts": [["userId": ana.id], ["userId": ben.id]]] as [String: Any]]).0, 300)
        let id = (((raw("GET", "/outings", ana).1 as? [String: Any])?["invites"] as? [[String: Any]])?.first?["id"] as? String) ?? ""
        XCTAssertFalse(id.isEmpty, "Ana wasn't asked"); _ = visit(ana, ben, joining: id)
        XCTAssertLessThan(raw("PUT", "/outings/\(id)/payer", ben, ["who": "u:" + ben.id]).0, 300)
        func hers() -> [String: Any]? { (((raw("GET", "/tab", ben).1 as? [String: Any])?["people"] as? [[String: Any]])?.first?["bills"] as? [[String: Any]])?.first }
        XCTAssertEqual(hers()?["left"] as? Double, 40)

        open(ana, "-chat", ben.id)
        XCTAssertTrue(says("You owe Ben").waitForExistence(timeout: 25), "Nothing about the bill"); XCTAssertTrue(says("S$40").exists)
        let pay = app.buttons["I've paid Ben"]; ready(pay); shot("bill-owed"); pay.tap()
        XCTAssertTrue(says("You've said you've paid").waitForExistence(timeout: 8)); shot("bill-said")
        until("Ben told") { hers()?["claimed"] as? Bool == true }
        XCTAssertLessThan(raw("PUT", "/outings/\(id)/paid", ben, ["who": "u:" + ana.id, "paid": true]).0, 300)
        until("settled on her side", 45) { self.says("You paid Ben back").exists }
        shot("bill-settled")
        XCTAssertFalse(app.buttons["chat.tab"].exists, "Still says she owes him")
    }

    /// Reported from the message itself: the editor has it, with whose words they are.
    func testReportingAMessage() throws {
        let (ana, ben) = try started()
        let editor = Someone(id: "", name: "", token: (raw("POST", "/auth/dev", nil, ["name": "Chilieditor"]).1 as? [String: Any])?["token"] as? String ?? "")
        _ = raw("POST", "/chats/with/\(ana.id)/messages", ben, ["id": UUID().uuidString.lowercased(), "text": "Something nasty"])
        open(ana, "-chat", ben.id)
        let it = says("Ben: Something nasty"); ready(it); it.press(forDuration: 1.2)
        ready(app.buttons["Report message"]); app.buttons["Report message"].tap(); ready(app.buttons["Harassment"]); shot("report"); app.buttons["Harassment"].tap()
        until("the editor to have it") {
            let all = (self.raw("GET", "/admin/reports", editor).1 as? [String: Any])?["reports"] as? [[String: Any]] ?? []
            return all.contains { $0["commentText"] as? String == "Something nasty" }
        }
        XCTAssertTrue(says("Thanks. We'll look at it").waitForExistence(timeout: 6)); shot("reported")
        until("the message gone from her screen") { !it.exists }
        app.terminate(); open(ana, "-chat", ben.id)
        XCTAssertTrue(app.descendants(matching: .any)["chat.box"].waitForExistence(timeout: 20)); sleep(3)
        XCTAssertFalse(it.exists, "What she reported came back")
    }

    /// A long chat: something said far back is found by its words and gone to.
    func testFindingSomethingFarBack() throws {
        let (ana, ben) = try two()
        _ = raw("POST", "/chats/with/\(ana.id)/messages", ben, ["id": UUID().uuidString.lowercased(), "text": "The door code is under the lantern"])
        for i in 1...28 { _ = raw("POST", "/chats/with/\(ana.id)/messages", ben, ["id": UUID().uuidString.lowercased(), "text": "Line \(i)"]) }
        for i in 1...28 { _ = raw("POST", "/chats/with/\(ben.id)/messages", ana, ["id": UUID().uuidString.lowercased(), "text": "Reply \(i)"]) }
        open(ana, "-chat", ben.id)
        XCTAssertTrue(says("You: Reply 28").waitForExistence(timeout: 25)); XCTAssertFalse(says("lantern").exists); shot("long")
        app.buttons["More for \(ben.name)"].tap(); ready(app.buttons["Search"]); app.buttons["Search"].tap()
        let field = app.searchFields.firstMatch; XCTAssertTrue(field.waitForExistence(timeout: 10)); sleep(1); ready(field); field.tap(); field.typeText("LANTERN")
        let found = app.buttons["chat.found"].firstMatch; ready(found); shot("found"); found.tap()
        let far = says("Ben: The door code is under the lantern")
        until("the old message on screen") { far.exists && far.isHittable }
        shot("gone-back")
        // He writes while she's up there: it doesn't pull her down, and there's a way back to it.
        _ = raw("POST", "/chats/with/\(ana.id)/messages", ben, ["id": UUID().uuidString.lowercased(), "text": "Found it?"])
        let down = app.buttons["New messages below"]
        ready(down); XCTAssertTrue(far.isHittable, "It moved the page away"); shot("new-below"); down.tap()
        let his = says("Ben: Found it?")
        until("his new line") { his.exists && his.isHittable }
    }

    /// Ben sends a place and a line; Ana reads both, wants to go, answers. The server has all of it, and he can take his line back.
    func testTwoPeople() throws {
        let (ana, ben) = try two()
        let card = UUID().uuidString.lowercased(), line = UUID().uuidString.lowercased()
        XCTAssertLessThan(raw("POST", "/chats/with/\(ana.id)/places", ben, ["id": card, "placeKey": "test-bar", "place": Self.bar, "want": true]).0, 300)
        XCTAssertLessThan(raw("POST", "/chats/with/\(ana.id)/messages", ben, ["id": line, "text": "Thursday?"]).0, 300)
        open(ana)
        let door = app.buttons["chats"]; ready(door, 25)
        until("something new on Chats") { (door.value as? String ?? "").contains("new") }
        shot("two-row"); door.tap()
        let row = app.buttons.matching(identifier: "chats.talk").firstMatch; ready(row); XCTAssertTrue(row.label.contains(ben.name)); shot("two-chats"); row.tap()
        ready(app.buttons["I want to go"]); XCTAssertTrue(says("Thursday?").exists); shot("two-open")
        app.buttons["I want to go"].tap(); ready(app.buttons["Pick a day"])
        until("Ana wants to go") { (self.places(ben, ana).first?["wants"] as? [String])?.contains(ana.id) == true }
        write("Eight o'clock")
        until("her answer with Ben") { self.messages(ben, ana).contains { $0["text"] as? String == "Eight o'clock" } }
        XCTAssertEqual(messages(ben, ana).filter { $0["text"] as? String == "Eight o'clock" }.count, 1, "Sent twice")
        // He writes while she's looking, then takes the first line back: both show without her doing anything.
        _ = raw("POST", "/chats/with/\(ana.id)/messages", ben, ["id": UUID().uuidString.lowercased(), "text": "Booked it"])
        XCTAssertTrue(says("Booked it").waitForExistence(timeout: 15), "Didn't turn up by itself")
        _ = raw("DELETE", "/chats/messages/\(line)", ben)
        until("his line gone") { !self.says("Thursday?").exists }
        shot("two-later")
        until("read") { ((self.raw("GET", "/chats", ana).1 as? [String: Any])?["chats"] as? [[String: Any]])?.first?["unread"] as? Int == 0 }
    }

    /// From the card over another app, without opening Chili: Ben has the place, and it's on Ana's Hit list next time.
    func testSentFromTheShareCard() throws {
        let (ana, ben) = try two()
        open(ana, "-shareCard", "one")
        ShareSheet.openChili(app)
        let face = app.buttons["Send it to \(ben.name)"].firstMatch
        ready(face, 30); shot("card-faces"); face.tap()
        XCTAssertTrue(says("Sent to Ben").waitForExistence(timeout: 15), "The card doesn't say it went"); shot("card-sent")
        until("the place with Ben") { self.places(ben, ana).first?["placeKey"] as? String == "demo-burnt" }
        XCTAssertEqual(messages(ben, ana).count, 1, "Sent twice")
        again(ana)
        sleep(6)
        XCTAssertEqual(messages(ben, ana).count, 1, "Sent again by the app")
        until("it on her Hit list") { self.chat(ben, ana, "places").first?["wants"] as? [String] == [ana.id] }
    }

    /// Words the filter won't take come back into the box with the reason, and Ben never sees them.
    func testRefusedWordsComeBack() throws {
        let (ana, ben) = try two()
        _ = raw("POST", "/chats/with/\(ana.id)/places", ben, ["id": UUID().uuidString.lowercased(), "placeKey": "test-bar", "place": Self.bar, "want": true])
        open(ana, "-chat", ben.id)
        ready(app.buttons["I want to go"])
        write("stfu")
        let box = app.descendants(matching: .any)["chat.box"].firstMatch
        until("the words back in the box") { (box.value as? String)?.contains("stfu") == true }
        shot("two-refused")
        XCTAssertFalse(messages(ben, ana).contains { ($0["text"] as? String)?.contains("stfu") == true })
    }

    /// Swiped away in the middle of a message: the words are still there, and still there after a restart. Nothing was sent.
    func testLeavingMidMessageKeepsTheWords() throws {
        let (ana, ben) = try started()
        open(ana, "-chat", ben.id)
        let box = app.descendants(matching: .any)["chat.box"].firstMatch
        ready(box); focus(box); box.typeText("Shall we go on")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.0, dy: 0.4)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.4)))
        XCTAssertTrue(box.waitForNonExistence(timeout: 6), "The swipe didn't go back"); sleep(1)
        again(ana, "-chat", ben.id)
        ready(box); XCTAssertEqual(box.value as? String, "Shall we go on", "The words are gone"); shot("draft-back")
        XCTAssertFalse(messages(ben, ana).contains { $0["kind"] as? String == "text" }, "Sent by itself")
        focus(box); sleep(1); box.typeText(" Friday")
        XCTAssertEqual(box.value as? String, "Shall we go on Friday", "The new words went in the wrong place"); app.buttons["Send"].tap()
        until("the whole line with Ben") { self.lines(ben, ana) == ["Shall we go on Friday"] }
        again(ana, "-chat", ben.id); ready(box)
        XCTAssertNotEqual(box.value as? String, "Shall we go on Friday", "Sent, and still in the box")
    }

    /// No signal: it says so and keeps both lines, through a restart, and they go in order when there is one.
    func testSentWithNoSignalGoesLater() throws {
        let (ana, ben) = try started()
        open(ana, "-chat", ben.id, "-chatPost", "none")
        write("First"); XCTAssertTrue(says("Not sent. Tap to try again.").waitForExistence(timeout: 8)); shot("no-signal")
        write("Second"); sleep(2)
        XCTAssertEqual(lines(ben, ana), [])
        again(ana, "-chat", ben.id)
        until("both, in order") { self.lines(ben, ana) == ["First", "Second"] }
        until("nothing left waiting") { !self.says("Not sent. Tap to try again.").exists }
        sleep(5); XCTAssertEqual(lines(ben, ana), ["First", "Second"], "Sent twice")
    }

    /// The server has it but its answer got lost: trying again doesn't send it twice.
    func testAnAnswerThatGotLostDoesntSendTwice() throws {
        let (ana, ben) = try started()
        open(ana, "-chat", ben.id, "-chatPost", "lost")
        write("Only once")
        let retry = says("Not sent. Tap to try again.")
        XCTAssertTrue(retry.waitForExistence(timeout: 10)); retry.tap()
        until("sent") { !retry.exists }
        sleep(5)
        XCTAssertEqual(lines(ben, ana), ["Only once"])
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == 'You: Only once'")).count + app.otherElements.matching(NSPredicate(format: "label == 'You: Only once'")).count, 1, "Twice on her screen")
    }

    /// Chili closed the moment Send was pressed: it still gets there, once.
    func testClosedTheMomentItsSent() throws {
        let (ana, ben) = try started()
        open(ana, "-chat", ben.id)
        write("On my way"); app.terminate()
        again(ana, "-chat", ben.id)
        until("it with Ben") { self.lines(ben, ana) == ["On my way"] }
        sleep(5); XCTAssertEqual(lines(ben, ana), ["On my way"], "Sent twice")
    }

    /// Something of Ana's is taken down: Chili tells her why when she opens it, once.
    func testToldWhenSomethingIsTakenDown() throws {
        let (ana, ben) = try started()
        let editor = Someone(id: "", name: "", token: (raw("POST", "/auth/dev", nil, ["name": "Chilieditor"]).1 as? [String: Any])?["token"] as? String ?? "")
        let mine = UUID().uuidString.lowercased()
        XCTAssertLessThan(raw("POST", "/chats/with/\(ben.id)/messages", ana, ["id": mine, "text": "Something rude"]).0, 300)
        XCTAssertEqual(raw("POST", "/reports", ben, ["messageId": mine, "reason": "harassment"]).0, 201)
        let all = (raw("GET", "/admin/reports", editor).1 as? [String: Any])?["reports"] as? [[String: Any]] ?? []
        guard let report = all.first(where: { $0["commentText"] as? String == "Something rude" })?["id"] as? String else { throw XCTSkip("Start the server with ADMIN_EMAILS=apple-dev-chilieditor@users.chili.invalid") }
        XCTAssertEqual(raw("POST", "/admin/reports/\(report)/hide", editor, [:]).0, 200)

        open(ana)
        let told = app.alerts["We took something of yours down on Chili"]
        XCTAssertTrue(told.waitForExistence(timeout: 15), "Nobody told her")
        XCTAssertTrue(told.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Something rude' AND label CONTAINS 'tell us why'")).firstMatch.exists)
        shot("told"); told.buttons["OK"].tap()
        XCTAssertTrue(told.waitForNonExistence(timeout: 5)); sleep(2)
        again(ana)
        XCTAssertFalse(told.waitForExistence(timeout: 8), "Told twice")
    }

    /// Blocked from the chat: gone for both.
    func testBlockingEndsIt() throws {
        let (ana, ben) = try two()
        _ = raw("POST", "/chats/with/\(ana.id)/places", ben, ["id": UUID().uuidString.lowercased(), "placeKey": "test-bar", "place": Self.bar, "want": true])
        open(ana, "-chat", ben.id)
        ready(app.buttons["I want to go"])
        app.buttons["More for \(ben.name)"].tap(); ready(app.buttons["Report or block"]); app.buttons["Report or block"].tap(); ready(app.buttons["Block"].firstMatch); app.buttons["Block"].firstMatch.tap()
        sleep(1); shot("two-block"); ready(app.buttons["Block"].firstMatch); app.buttons["Block"].firstMatch.tap()
        until("Ben can't reach her") { self.raw("GET", "/chats/with/\(ana.id)", ben).0 >= 400 }
        XCTAssertFalse(app.buttons["I want to go"].exists)
    }

    /// A UK App Store account: no way into a chat, nothing said about the one she had, and Ben is told to send a link.
    /// Not heard from Apple yet is the same. With another country's account it's all there again.
    func testNoChatsInTheUK() throws {
        let (ana, ben) = try started()
        _ = raw("POST", "/chats/with/\(ana.id)/messages", ben, ["id": UUID().uuidString.lowercased(), "text": "Before you moved"])
        open(ana, "-store", "GBR")
        noWayIn(ben); shot("uk-friends")
        until("Ben told she can't") { (self.raw("GET", "/chats/with/\(ana.id)", ben).1 as? [String: Any])?["canChat"] as? Bool == false }
        XCTAssertEqual(raw("POST", "/chats/with/\(ana.id)/messages", ben, ["id": UUID().uuidString.lowercased(), "text": "Hello?"]).0, 409)
        app.terminate(); open(ben, "-chat", ana.id)
        XCTAssertTrue(says("Before you moved").waitForExistence(timeout: 20)); XCTAssertFalse(app.descendants(matching: .any)["chat.box"].exists, "Ben can still write to her"); shot("uk-from-abroad")
        app.terminate(); open(ana, "-store", "none")
        noWayIn(ben)
        app.terminate(); open(ana, "-chat", ben.id)
        XCTAssertTrue(says("Before you moved").waitForExistence(timeout: 25), "Not back after she moved")
        write("Back"); until("her answer with Ben") { self.lines(ben, ana).contains("Back") }
    }
    private func noWayIn(_ friend: Someone) {
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", friend.name)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 25)); for _ in 0..<6 where !row.isHittable { app.swipeUp() }
        sleep(3); XCTAssertFalse(app.buttons["chats"].exists, "Chats is on the page")
        row.tap(); XCTAssertTrue(app.buttons["More for \(friend.name)"].waitForExistence(timeout: 10) || app.navigationBars.buttons.firstMatch.exists)
        sleep(1); XCTAssertFalse(app.buttons["Message \(friend.name)"].exists || app.buttons["profile.message"].exists, "A way into a chat"); XCTAssertFalse(app.descendants(matching: .any)["chat.box"].exists)
    }
}
