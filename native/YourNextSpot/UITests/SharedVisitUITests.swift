import XCTest

/// Shared visits, between real people: the phone is one of them and the others act through a Chili server running on this
/// Mac, so what each test checks is what both sides end up with. Never the real server: with nothing answering at
/// localhost:8099 (or TEST_RUNNER_CHILI_API) they're skipped. Every run makes its own people.
final class SharedVisitUITests: XCTestCase {
    private var app: XCUIApplication!
    private var ana: Someone!, ben: Someone!
    private static let api = ProcessInfo.processInfo.environment["CHILI_API"] ?? "http://localhost:8099"

    struct Someone { let id: String, name: String, token: String; var first: String { name.components(separatedBy: " ")[0] } }

    static let cafe: [String: Any] = ["key": "test-cafe", "name": "Tanjong Beans", "experience": "coffee", "cuisine": "Café", "area": "Tanjong Pagar",
                                      "city": "Singapore", "country": "SG", "lat": 1.2768, "lng": 103.8399, "applePlaceId": "test-cafe"]
    static let bar: [String: Any] = ["key": "test-bar", "name": "Duxton Cellar", "experience": "bar", "cuisine": "Bar", "area": "Duxton",
                                     "city": "Singapore", "country": "SG", "lat": 1.2790, "lng": 103.8430, "applePlaceId": "test-bar"]
    static let tokyo: [String: Any] = ["key": "test-tokyo", "name": "Shibuya Beans", "experience": "coffee", "cuisine": "Café", "area": "Shibuya",
                                       "city": "Tokyo", "country": "JP", "lat": 35.6595, "lng": 139.7005, "applePlaceId": "test-tokyo"]

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard ["localhost", "127.0.0.1"].contains(URL(string: Self.api)?.host() ?? ""), raw("GET", "/config", nil).0 != 0 else { throw XCTSkip("No Chili server on this Mac") }
        ana = person("Ana"); ben = person("Ben")
        friends(ana, ben)
    }

    // MARK: 1 and 2: one friend, one question

    /// Ana's app saved Ben by first name as well as by tag. He's still one person, asked one thing, and she's one person to him.
    func testATagAsksOneThingAndShowsEachPersonOnce() {
        let key = log(ana, Self.cafe, with: ["Ben"], tag: [ben], guests: ["Ben"])
        open(as: ben)
        closeInvite()
        XCTAssertTrue(app.staticTexts["Waiting on you"].waitForExistence(timeout: 12), "Nobody told Ben on Home")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'I was there'")).count, 1)
        neverAStranger()
        shot("1 asked")
        app.buttons["I was there"].tapWhenReady()
        // Five verdicts, Never on the left and Obsessed on the right, and nothing about who came.
        let words = ["Never again", "Meh", "Solid", "Would go back", "Obsessed"]
        XCTAssertTrue(app.buttons["Obsessed"].waitForExistence(timeout: 6))
        XCTAssertEqual(words.map { app.buttons[$0].frame.minX }, words.map { app.buttons[$0].frame.minX }.sorted())
        XCTAssertFalse(app.staticTexts["Who came along?"].exists)
        shot("2 five verdicts")
        // Later keeps it.
        app.buttons["Later"].tapWhenReady()
        app.buttons["Rate"].tapWhenReady()
        app.buttons["Obsessed"].tapWhenReady()
        until("Ben's visit saved") { self.visits(self.ben).count == 1 }
        // Saved first, joined to Ana's a moment later.
        until("Ben's visit joined to Ana's") { self.visits(self.ben).first?["outingId"] is String }
        let mine = visits(ben)[0]
        XCTAssertEqual(mine["verdict"] as? Int, 5)
        XCTAssertEqual(mine["withNames"] as? [String], [ana.name])
        XCTAssertEqual(outings(ben).count, 1); XCTAssertEqual(invites(ben).count, 0)
        XCTAssertFalse(app.buttons["I was there"].exists)

        openVisit(as: ben, "Tanjong Beans")
        onceEach([ana.first]); neverAStranger()
        shot("3 Ben's visit")
        openVisit(as: ana, "Tanjong Beans")
        onceEach([ben.first]); neverAStranger()
        shot("4 Ana's visit")
        _ = key
    }

    /// The cross, with a way back: Undo keeps the question, and leaving it takes the tag off.
    func testTheCrossCanBeUndone() {
        log(ana, Self.cafe, with: [ben.name], tag: [ben])
        open(as: ben)
        closeInvite()
        app.buttons["I wasn't there"].tapWhenReady()
        app.buttons["Undo"].tapWhenReady()
        XCTAssertTrue(app.buttons["I was there"].waitForExistence(timeout: 5))
        sleep(8)
        XCTAssertEqual(invites(ben).count, 1, "Undone, but the tag went")
        app.buttons["I wasn't there"].tapWhenReady()
        until("the tag off") { self.invites(self.ben).isEmpty }
        XCTAssertEqual(visits(ben).count, 0)
        XCTAssertEqual(visits(ana).count, 1, "Ana's own visit has to stay")
    }

    // MARK: a name typed before they had Chili

    /// A name nobody on Chili has is never asked about, however many friends join afterwards.
    func testNobodyIsAskedAboutSomebodyElsesName() {
        log(ana, Self.cafe, with: [ben.name, "Oscar", "Aunty"], tag: [ben], guests: ["Oscar", "Aunty"])
        for n in ["Nils", "Lena", "Vera"] { friends(person(n), ana) }
        XCTAssertEqual(list(ana, "/outings", "who").count, 0)
        open(as: ana)
        sleep(8)
        for _ in 0..<4 {
            XCTAssertFalse(app.buttons["Yes, that's them"].exists, "Asked about somebody else's name")
            app.swipeUp()
        }
        shot("nobody asked about")
    }

    /// Ana typed Mia's username before Mia had Chili. Only Ana can say it's her: yes puts her on the visit and asks her.
    func testIsThisTheNameYouTyped() {
        let typed = "m" + String(UUID().uuidString.lowercased().filter(\.isLetter).prefix(9)) + "q"
        log(ana, Self.cafe, with: [ben.name, typed], tag: [ben], guests: [typed])
        let mia = person("Mia")
        XCTAssertEqual(raw("PATCH", "/me", mia, ["username": typed]).0, 200)
        friends(mia, ana)
        XCTAssertEqual(invites(mia).count, 0, "Put on the visit on a guess")
        open(as: ana)
        let question = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Is \(mia.first) \u{201C}\(typed)\u{201D}?")).firstMatch
        find(question)
        XCTAssertTrue(question.label.contains("Tanjong Beans"), question.label)
        shot("1 is it them")
        find(app.buttons["Yes, that's them"]).tapWhenReady()
        until("Mia asked") { self.invites(mia).count == 1 }
        XCTAssertEqual((invites(mia)[0]["you"] as? [String: Any])?["accepted"] as? Bool, false, "Said yes for her")
        XCTAssertFalse(app.buttons["Yes, that's them"].exists, "Still asking")
        shot("2 answered")
        XCTAssertEqual((visits(ana)[0]["withNames"] as? [String])?.sorted(), [ben.name, mia.name].sorted())
        // On Ana's own visit: a friend with a face, and none of the typed name.
        openVisit(as: ana, "Tanjong Beans")
        onceEach([ben.first, mia.first]); neverAStranger(); nobodyCalled(typed, "after the yes")
        shot("3 Ana's visit")
        // And on Mia's phone, the usual question.
        open(as: mia)
        closeInvite()
        find(app.buttons["I was there"]).tapWhenReady()
        app.buttons["Obsessed"].tapWhenReady()
        until("Mia's visit joined to Ana's") { self.visits(mia).first?["outingId"] is String }
        shot("4 Mia said yes")
    }

    /// No, with a way back; then it's never asked again. The visit nobody shared stays as it was.
    func testSomebodyElseIsNotAskedAgain() {
        let typed = "m" + String(UUID().uuidString.lowercased().filter(\.isLetter).prefix(9)) + "q"
        log(ana, Self.cafe, with: [typed], tag: [])
        let mia = person("Mia")
        XCTAssertEqual(raw("PATCH", "/me", mia, ["username": typed]).0, 200)
        friends(mia, ana)
        open(as: ana)
        find(app.buttons["Somebody else"]).tapWhenReady()
        app.buttons["Undo"].tapWhenReady()
        XCTAssertTrue(app.buttons["Yes, that's them"].waitForExistence(timeout: 5))
        sleep(6)
        XCTAssertEqual(list(ana, "/outings", "who").count, 1, "Undone, but the answer went")
        find(app.buttons["Somebody else"]).tapWhenReady()
        until("the no kept") { self.list(self.ana, "/outings", "who").isEmpty }
        open(as: ana)
        sleep(4)
        XCTAssertFalse(app.buttons["Yes, that's them"].exists, "Asked again")
        XCTAssertEqual(visits(ana)[0]["withNames"] as? [String], [typed])
        XCTAssertEqual(invites(mia).count, 0)
    }

    /// Only names on it, so it was never a shared visit: a yes makes it one.
    func testAYesSharesAVisitThatWasOnlyYours() {
        let typed = "m" + String(UUID().uuidString.lowercased().filter(\.isLetter).prefix(9)) + "q"
        log(ana, Self.cafe, with: [typed], tag: [])
        let mia = person("Mia")
        XCTAssertEqual(raw("PATCH", "/me", mia, ["username": typed]).0, 200)
        friends(mia, ana)
        open(as: ana)
        find(app.buttons["Yes, that's them"]).tapWhenReady()
        until("Mia asked") { self.invites(mia).count == 1 }
        XCTAssertEqual(visits(ana).count, 1)
        openVisit(as: ana, "Tanjong Beans")
        onceEach([mia.first]); neverAStranger()
    }

    // MARK: it turns up by itself, with Chili open and nobody touching it (no notifications on a simulator)

    /// Somebody new joins through Ana's link and logs a place: she sees both within seconds.
    func testANewFriendAndTheirVisitTurnUpByThemselves() {
        open(as: ana, "-tab", "friends")
        XCTAssertTrue(shows(ben.name, 15))
        let mia = person("Mia")
        joinByLink(mia, of: ana)
        XCTAssertTrue(shows(mia.name, 14), "Mia joined and Ana doesn't see her")
        log(mia, Self.bar, with: [], tag: [])
        XCTAssertTrue(shows("Duxton Cellar", 14), "Mia logged a bar and Ana doesn't see it")
        shot("a new friend, by herself")
        // And gone the same way.
        api(mia, "DELETE", "/friends/\(ana.id)", nil)
        until("Mia gone from Ana's friends", 14) { !self.app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", mia.name)).firstMatch.exists }
    }

    /// Tagged while Chili is open: the question opens by itself. Taken back before it's answered: it goes.
    func testATagTurnsUpByItselfAndGoesWhenItsTakenBack() {
        open(as: ben)
        sleep(6)
        let key = log(ana, Self.cafe, with: [ben.name], tag: [ben])
        XCTAssertTrue(app.staticTexts["Were you there?"].waitForExistence(timeout: 14), "The tag didn't turn up")
        app.buttons["Close"].firstMatch.tapWhenReady()
        find(app.buttons["I was there"])
        api(ana, "DELETE", "/visits/\(key)", nil)
        until("the question gone with the visit", 16) { !self.app.buttons["I was there"].exists }
        XCTAssertEqual(visits(ben).count, 0)
    }

    /// The case from 30 December: two friends at the table, a third typed in before she had Chili, joined by one friend's
    /// link and then the other's. The visit is on her phone, once, without closing anything.
    func testNamedBeforeJoiningThenInvitedByBoth() {
        let mia = person("Mia")
        log(ana, Self.cafe, with: [ben.name, "Mia"], tag: [ben], guests: ["Mia"])
        open(as: mia)
        sleep(6)
        joinByLink(mia, of: ben)
        joinByLink(mia, of: ana)
        XCTAssertTrue(app.staticTexts["Were you there?"].waitForExistence(timeout: 16), "The visit didn't turn up")
        XCTAssertEqual(invites(mia).count, 1)
        shot("named, then joined")
        app.buttons["Close"].firstMatch.tapWhenReady()
        find(app.buttons["I was there"]).tapWhenReady()
        app.buttons["Solid"].tapWhenReady()
        until("Mia's visit joined to Ana's") { self.visits(mia).first?["outingId"] is String }
        XCTAssertEqual(visits(mia).count, 1)
    }

    /// A visit's link tapped with no signal: it says so, keeps the link, and the friend and the visit are there once there's signal.
    func testAVisitsLinkOpenedWithNoSignalTurnsUpLater() {
        let mia = person("Mia"), key = log(ana, Self.cafe, with: ["Mia"], tag: [], guests: ["Mia"])
        let token = URL(string: link(from: ana, "Mia", key: key))?.lastPathComponent ?? ""
        open(as: mia, "-noSignal", "25")
        app.open(URL(string: "yournextspot://outing/" + token)!)
        XCTAssertTrue(shows("Check your connection", 12), "Nothing said there was no signal")
        XCTAssertEqual(outings(mia).count + invites(mia).count, 0)
        shot("no signal")
        until("the link gone up by itself", 50) { self.invites(mia).count + self.outings(mia).count == 1 }
        XCTAssertTrue(shows("Tanjong Beans", 15), "The visit didn't turn up on Mia's phone")
        shot("signal again")
    }

    /// Opened in a lift: friends are there soon after the signal is, not on the next launch.
    func testFriendsComeOnceTheresSignal() {
        open(as: ana, "-tab", "friends")
        XCTAssertTrue(shows(ben.name, 25))
        app.terminate()
        let mia = person("Mia")
        friends(ana, mia)
        app.launchArguments = app.launchArguments.filter { $0 != "-freshStart" } + ["-noSignal", "8"]
        app.launch()
        XCTAssertTrue(shows(ben.name, 15), "Friends she had aren't there without signal")
        XCTAssertTrue(shows(mia.name, 25), "The new one didn't come with the signal")
    }

    private func joinByLink(_ p: Someone, of inviter: Someone) {
        let me = (raw("GET", "/me", inviter).1 as? [String: Any])?["user"] as? [String: Any]
        let u = URLComponents(string: me?["inviteUrl"] as? String ?? "")
        XCTAssertNotNil(u?.queryItems?.first?.value, "No invite link: \(me ?? [:])")
        api(p, "POST", "/friends/invite", ["code": u?.path.components(separatedBy: "/").last ?? "", "key": u?.queryItems?.first { $0.name == "k" }?.value ?? ""])
    }

    private func shows(_ words: String, _ t: TimeInterval) -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.waitForExistence(timeout: t)
    }

    // MARK: 3: he'd logged it himself

    func testATickLinksTheVisitHeAlreadyLogged() {
        log(ben, Self.cafe, verdict: 3, with: [], tag: [])
        log(ana, Self.cafe, with: [ben.name], tag: [ben])
        open(as: ben)
        closeInvite()
        find(app.buttons["I was there"]).tapWhenReady()
        until("the two linked") { self.visits(self.ben).first?["outingId"] is String }
        XCTAssertEqual(visits(ben).count, 1, "A second visit was made")
        XCTAssertEqual(visits(ben)[0]["verdict"] as? Int, 3, "His rating changed")
        XCTAssertFalse(app.staticTexts["How was it?"].exists, "Asked to rate it again")
        shot("linked")
    }

    // MARK: 4: one record everywhere, and the faces

    func testOneRecordEverywhereAndTheFaces() {
        let more = ["Cleo", "Dev", "Ema", "Finn"].map(person)
        for m in more { friends(ana, m) }
        log(ana, Self.cafe, with: [ben.name], tag: [ben])
        log(ana, Self.bar, with: [ben.name] + more.prefix(2).map(\.name), tag: [ben] + more.prefix(2), daysAgo: 1)
        var five = Self.cafe; five["key"] = "test-five"; five["applePlaceId"] = "test-five"; five["name"] = "Keong Saik Room"; five["experience"] = "restaurant"; five["cuisine"] = "Bistro"
        log(ana, five, with: [ben.name] + more.map(\.name), tag: [ben] + more, daysAgo: 2)
        open(as: ana)
        let lately = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Tanjong Beans' AND label CONTAINS %@", "With \(ben.name)"))
        find(lately.firstMatch)
        XCTAssertEqual(lately.count, 1, "More than one card for one visit")
        shot("home, 1 face")
        open(as: ana, "-visits")
        for n in ["Tanjong Beans", "Duxton Cellar", "Keong Saik Room"] {
            let rows = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", n))
            XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10)); XCTAssertEqual(rows.count, 1, "\(n) is there \(rows.count) times")
        }
        shot("every visit, 1, 3 and 5 faces")
        open(as: ana, "-tab", "passport")
        sleep(3); shot("passport")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '3 spots'")).firstMatch.exists
                      || app.staticTexts["3"].firstMatch.exists, "Passport doesn't count 3")
    }

    /// As 1.3.5 saved it: typed by first name and tagged, on one visit. The place's page names him once.
    func testTypedAndTaggedIsNamedOnce() {
        log(ana, Self.cafe, with: ["Ben", ben.name], tag: [ben])
        open(as: ana, "-visits")
        toVisit("Tanjong Beans", moment: nil)
        // Its name on the visit leads to the place's page.
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Tanjong Beans'")).firstMatch.tapWhenReady()
        XCTAssertTrue(app.buttons["Directions"].waitForExistence(timeout: 10))
        // Said twice on the page: under the verdict ("Last went ..., with Ben.") and on the visit's card ("..., With Ben").
        for q in [app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Last went '")), app.buttons.matching(NSPredicate(format: "label CONTAINS ', With '"))] {
            let label = find(q.firstMatch).label
            XCTAssertEqual(label.components(separatedBy: ben.first).count - 1, 1, "Ben is named \(label)")
        }
        shot("named once on the place's page")
    }

    /// "Add a friend" is the first circle, and somebody who isn't one gets their link from the same page.
    func testSendingTheLinkWhereYouAddThem() {
        log(ana, Self.cafe, with: [ben.name], tag: [ben])
        openVisit(as: ana, "Tanjong Beans")
        app.buttons["Edit"].firstMatch.tapWhenReady()
        let add = find(app.buttons["Add a friend"].firstMatch)
        XCTAssertLessThan(add.frame.minX, app.frame.width / 3, "Not the first circle")
        shot("add a friend comes first")
        add.tapWhenReady()
        let search = app.searchFields.firstMatch
        search.tapWhenReady()
        search.typeText("Zed")
        app.buttons["Add Zed"].tapWhenReady()
        let send = app.buttons["Send Zed a link"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Send \(ben.name) a link"].exists, "Ben is a friend already")
        shot("send the link")
        send.tapWhenReady()
        XCTAssertTrue(app.otherElements["ActivityListView"].firstMatch.waitForExistence(timeout: 15), "No share sheet")
        until("the link made") { (self.outings(self.ana).first?["guests"] as? [String]) == ["Zed"] }
    }

    /// Somebody who shares a friend's first name is somebody else. "Ben Zq" used to take Ben off, or tag him by mistake.
    func testASecondBenIsSomebodyElse() {
        let key = log(ana, Self.cafe, with: [ben.name], tag: [ben])
        openVisit(as: ana, "Tanjong Beans")
        app.buttons["Edit"].firstMatch.tapWhenReady()
        find(app.buttons["Add a friend"].firstMatch)
        app.buttons["Add a friend"].firstMatch.tapWhenReady()
        let search = app.searchFields.firstMatch
        search.tapWhenReady()
        search.typeText("Ben")
        // Already there: there's nobody to add, and he stays.
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add Ben'")).firstMatch.waitForExistence(timeout: 2))
        search.typeText(" Zq")
        app.buttons["Add Ben Zq"].tapWhenReady()
        XCTAssertTrue(app.buttons["Remove Ben Zq"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Remove " + ben.name].exists, "Ben was taken off")
        shot("two Bens")
        app.buttons["Close"].firstMatch.tapWhenReady()
        // While searching, the first one closes the search.
        if !app.buttons["Remove Ben Zq"].waitForNonExistence(timeout: 3) { app.buttons["Close"].firstMatch.tapWhenReady() }
        app.buttons["Save changes"].tapWhenReady()
        until("both Bens") { Set(self.visits(self.ana).first { $0["clientKey"] as? String == key }?["withNames"] as? [String] ?? []) == [self.ben.name, "Ben Zq"] }
        until("the second Ben as a guest") { self.outings(self.ana).first?["guests"] as? [String] == ["Ben Zq"] }
        XCTAssertEqual((outings(ana).first?["people"] as? [[String: Any]])?.compactMap { $0["id"] as? String }, [ben.id])
    }

    /// Opened and saved with nothing changed: both Bens are still on it, and in the bill. It used to delete the second one
    /// for everybody.
    func testSavingUnchangedKeepsEveryone() {
        let key = log(ana, Self.cafe, with: [ben.name, "Ben Zq"], tag: [ben], guests: ["Ben Zq"], answers: ["cost": "S$30", "costTable": "S$90"])
        api(ana, "PUT", "/outings/by-visit/\(key)", ["friendIds": [ben.id], "guests": ["Ben Zq"],
            "bill": ["currency": "S$", "total": 90, "mode": "even", "parts": [["userId": ana.id], ["userId": ben.id], ["name": "Ben Zq"]]]])
        openVisit(as: ana, "Tanjong Beans")
        XCTAssertTrue(says("Ben Zq").firstMatch.waitForExistence(timeout: 8), "The visit's page left the second Ben out")
        app.buttons["Edit"].firstMatch.tapWhenReady()
        app.buttons["Save changes"].tapWhenReady()
        sleep(6)   // whatever it was going to send has gone
        XCTAssertEqual(Set(visits(ana).first?["withNames"] as? [String] ?? []), [ben.name, "Ben Zq"])
        let o = outings(ana).first
        XCTAssertEqual(o?["guests"] as? [String], ["Ben Zq"])
        let parts = ((o?["bill"] as? [String: Any])?["parts"] as? [[String: Any]]) ?? []
        XCTAssertEqual(parts.compactMap { $0["name"] as? String }, ["Ben Zq"], "\(parts)")
        XCTAssertEqual(savedShares(ana), [30, 30, 30])
        shot("everyone's still there")
    }

    /// A phone just signed in takes Cleo off a visit whose bill is only Ana's and Ben's: the bill stays theirs, and Undo
    /// brings everyone back, with the guest Ben added.
    func testEditingWhoCameLeavesTheBillAndUndoBringsEveryoneBack() {
        let cleo = person("Cleo"); friends(ana, cleo)
        let key = log(ana, Self.cafe, with: [ben.name], tag: [ben], answers: ["cost": "S$40", "costTable": "S$80"])
        api(ana, "PUT", "/outings/by-visit/\(key)", ["friendIds": [ben.id, cleo.id], "guests": ["Mei"], "takenOff": [String](), "namesOff": [String](),
            "bill": ["currency": "S$", "total": 80, "mode": "even", "parts": [["userId": ana.id], ["userId": ben.id]]] as [String: Any]] as [String: Any])
        func on() -> Set<String> { Set((outings(ana).first?["people"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }) }
        openVisit(as: ana, "Tanjong Beans")
        app.buttons["Edit"].firstMatch.tapWhenReady()
        find(app.buttons[cleo.name].firstMatch).tapWhenReady()
        shot("Cleo off, the bill still for two")
        app.buttons["Save changes"].tapWhenReady()
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "Saved with no way back")
        until("Cleo off it") { !on().contains(cleo.id) }
        XCTAssertEqual(savedShares(ana), [40, 40], "The bill changed for everyone")
        undo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        until("Cleo back on it") { on().contains(cleo.id) }
        sleep(4)
        XCTAssertTrue(on().isSuperset(of: [ben.id, cleo.id]))
        XCTAssertEqual(outings(ana).first?["guests"] as? [String], ["Mei"], "Undo took off somebody Ana never touched")
        XCTAssertEqual(savedShares(ana), [40, 40])
        XCTAssertEqual((visits(ana).first?["answers"] as? [String: Any])?["cost"] as? String, "S$40")
        shot("everyone back")
    }

    // MARK: 5: a café stays a café

    func testTheKindStaysPutThroughEveryEdit() {
        for (place, kind, name) in [(Self.cafe, "coffee", "Tanjong Beans"), (Self.bar, "bar", "Duxton Cellar")] {
            let key = log(ana, place, with: [ben.name], tag: [ben])
            let id = invites(ben).compactMap { $0["id"] as? String }.first!
            log(ben, place, verdict: 4, with: [ana.name], tag: [], joining: id)
            func same(_ after: String) {
                for p in [ana!, ben!] {
                    for v in visits(p) where (v["place"] as? [String: Any])?["name"] as? String == name {
                        XCTAssertEqual((v["place"] as? [String: Any])?["experience"] as? String, kind, "\(p.first)'s, after \(after)")
                    }
                }
            }
            same("tagging")
            log(ana, place, with: [ben.name], tag: [ben], daysAgo: 1, key: key)          // Ana changes the day
            same("the day")
            // Each edits theirs in the app.
            for (n, p) in [ana!, ben!].enumerated() {
                openVisit(as: p, name)
                app.buttons["Edit"].firstMatch.tapWhenReady()
                XCTAssertTrue(app.buttons["Save changes"].waitForExistence(timeout: 8))
                XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Kind of place: ' AND label CONTAINS %@", kind == "bar" ? "Bar" : "Café")).firstMatch.exists)
                app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Verdict'")).firstMatch.coordinate(withNormalizedOffset: CGVector(dx: n == 0 ? 0.92 : 0.08, dy: 0.76)).tap()
                app.buttons["Save changes"].tapWhenReady()
                let want = n == 0 ? 5 : 1
                until("\(p.first)'s edit") { self.visits(p).contains { $0["verdict"] as? Int == want && ($0["place"] as? [String: Any])?["name"] as? String == name } }
                same("\(p.first)'s edit")
            }
        }
    }

    // MARK: 6: splitting the bill

    func testThirtyPercentStaysThirtySeventyForBoth() {
        log(ana, Self.cafe, with: [ben.name], tag: [ben])
        let id = invites(ben).compactMap { $0["id"] as? String }.first!
        log(ben, Self.cafe, verdict: 4, with: [ana.name], tag: [], joining: id)
        openVisit(as: ana, "Tanjong Beans")
        app.buttons["Edit"].firstMatch.tapWhenReady()
        find(app.buttons["Whole table"]).tapWhenReady()
        find(app.buttons["By %"]).tapWhenReady()
        // No total: it says so and won't save.
        XCTAssertTrue(app.staticTexts["Add what the table paid to split it by %."].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Save changes"].isEnabled)
        shot("no total")
        type("80", into: app.textFields["cost"])
        type("30", into: app.textFields["share.You"])
        XCTAssertEqual(app.textFields["share.\(ben.name)"].value as? String, "70")
        shot("30 and 70")
        XCTAssertTrue(app.buttons["Save changes"].isEnabled)
        app.buttons["Save changes"].tapWhenReady()
        until("the bill") { self.outings(self.ben).first?["bill"] is [String: Any] }
        split([ana.id: 30, ben.id: 70])
        // Reopened: the same, for both.
        for (p, mine, other, theirs) in [(ana!, "30", ben!, "70"), (ben!, "70", ana!, "30")] {
            openVisit(as: p, "Tanjong Beans")
            find(app.staticTexts["The bill"])
            shot("\(p.first)'s bill")
            app.buttons["Edit"].firstMatch.tapWhenReady()
            find(app.textFields["share.You"])
            XCTAssertEqual(app.textFields["share.You"].value as? String, mine)
            XCTAssertEqual(app.textFields["share.\(other.name)"].value as? String, theirs)
            app.buttons["Save changes"].tapWhenReady()
            sleep(3)
            split([ana.id: 30, ben.id: 70])
        }
    }

    /// The other share follows while you're still typing, to the cent. A third person fits in, and someone who isn't a
    /// friend yet can be sent a link.
    func testSplitByAmountAndSomebodyNotOnChili() {
        log(ana, Self.cafe, with: [ben.name], tag: [ben])
        editBill(as: ana, "Tanjong Beans")
        XCTAssertTrue(app.staticTexts["Add what the table paid to split it by amount."].firstMatch.waitForExistence(timeout: 5))
        type("81", into: app.textFields["cost"])
        // Still in the field, nothing tapped: the friend's share is there already.
        enter("30.37", into: app.textFields["share.You"])
        XCTAssertEqual(share(ben.name), "50.63", "The other share waited for you to finish")
        XCTAssertTrue(stillTyping, "The field was left, so this didn't check typing")
        shot("30.37 while typing")
        doneTyping()
        XCTAssertEqual(share("You"), "30.37"); XCTAssertEqual(share(ben.name), "50.63")
        // One decimal typed: the other has its two at once, yours when you leave the field.
        enter("30.4", into: app.textFields["share.You"])
        XCTAssertEqual(share(ben.name), "50.60")
        XCTAssertTrue(stillTyping, "The field was left, so this didn't check typing")
        doneTyping()
        XCTAssertEqual(share("You"), "30.40", "What you typed is written like the rest once you're done")
        XCTAssertEqual(share(ben.name), "50.60")
        type("30.37", into: app.textFields["share.You"])
        addToSplit("Zed")
        let invite = reach(app.buttons.matching(identifier: "Invite Zed"))
        shot("three people, one not a friend yet")
        XCTAssertEqual(share("You"), "30.37", "Adding someone changed the share you typed")
        addsUp(["You", ben.name, "Zed"], to: 81, decimals: 2)
        invite.tapWhenReady()
        XCTAssertTrue(app.buttons["Copy link"].waitForExistence(timeout: 5)); XCTAssertTrue(app.buttons["Send link"].exists)
        shot("copy or send")
        app.buttons["Copy link"].tapWhenReady()
        let said = app.staticTexts["Invite copied. Paste it in WhatsApp or a text."].waitForExistence(timeout: 4)
        until("the link made") { (self.outings(self.ana).first?["guests"] as? [String]) == ["Zed"] }
        app.buttons["Save changes"].tapWhenReady()
        until("Zed on the visit") { (self.outings(self.ana).first?["guests"] as? [String]) == ["Zed"] }
        until("the bill") { self.outings(self.ana).first?["bill"] is [String: Any] }   // Zed's link was there before the save
        XCTAssertEqual(savedShares(ana).reduce(0, +), 81, accuracy: 0.001)
        openVisit(as: ana, "Tanjong Beans")
        find(app.staticTexts["Not in your friends yet"])
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == 'Not in your friends yet'")).count, 1)
        shot("Zed on the visit")
        XCTAssertTrue(said, "Copied without a word")
    }

    /// 120.50 isn't 120, 121 or 120.5: on the form, saved, on the bill, and on the form again, for both.
    func testATotalKeepsItsCents() {
        log(ana, Self.cafe, with: [ben.name], tag: [ben])
        let id = invites(ben).compactMap { $0["id"] as? String }.first!
        log(ben, Self.cafe, verdict: 4, with: [ana.name], tag: [], joining: id)
        editBill(as: ana, "Tanjong Beans")
        type("120.50", into: app.textFields["cost"])
        type("40.25", into: app.textFields["share.You"])
        XCTAssertEqual(share(ben.name), "80.25")
        XCTAssertEqual(app.textFields["cost"].value as? String, "120.50")
        app.buttons["Save changes"].tapWhenReady()
        until("the bill") { self.outings(self.ben).first?["bill"] is [String: Any] }
        for (p, mine, other, theirs) in [(ana!, "40.25", ben!, "80.25"), (ben!, "80.25", ana!, "40.25")] {
            XCTAssertEqual((outings(p).first?["bill"] as? [String: Any])?["total"] as? Double, 120.5, "\(p.first)'s copy")
            openVisit(as: p, "Tanjong Beans")
            find(app.staticTexts["The bill"])
            for line in ["S$120.50, split by amount", "S$" + mine, "S$" + theirs] { XCTAssertTrue(app.staticTexts[line].firstMatch.exists, "\(p.first)'s bill doesn't say \(line)") }
            shot("\(p.first)'s bill with cents")
            app.buttons["Edit"].firstMatch.tapWhenReady()
            find(app.textFields["share.You"])
            XCTAssertEqual(app.textFields["cost"].value as? String, "120.50")
            XCTAssertEqual(share("You"), mine); XCTAssertEqual(share(other.name), theirs)
        }
    }

    /// A total typed under what a friend's share already is: the split says it doesn't add up, nothing can be saved until it
    /// does, and the total typed is the one that's saved. (Build 78 showed a tick, and saved the old amount.)
    func testATotalUnderAShareIsNeverSavedQuietly() {
        log(ana, Self.cafe, with: [ben.name], tag: [ben])
        let id = invites(ben).compactMap { $0["id"] as? String }.first!
        log(ben, Self.cafe, verdict: 4, with: [ana.name], tag: [], joining: id)
        editBill(as: ana, "Tanjong Beans")
        type("1225", into: app.textFields["cost"])
        type("372.83", into: app.textFields["share.You"])
        type("852.17", into: app.textFields["share." + ben.name])
        type("120.50", into: app.textFields["cost"])
        XCTAssertTrue(says("The shares come to").firstMatch.waitForExistence(timeout: 5), "It doesn't say the shares are more than the bill")
        XCTAssertFalse(app.buttons["Save changes"].isEnabled, "A split that doesn't add up can be saved")
        XCTAssertEqual(app.textFields["cost"].value as? String, "120.50")
        shot("a total under a share")
        type("80.25", into: app.textFields["share." + ben.name])
        XCTAssertEqual(share("You"), "40.25")
        app.buttons["Save changes"].tapWhenReady()
        until("the bill") { self.outings(self.ben).first?["bill"] is [String: Any] }
        for p in [ana!, ben!] { XCTAssertEqual((outings(p).first?["bill"] as? [String: Any])?["total"] as? Double, 120.5, "\(p.first)'s copy") }
    }

    /// Ben changes the split: what Ana spent follows, on the visit, on the place's page and on the server, without her saving
    /// anything. Ben's own part is his too. An amount she typed herself, never from a bill, stays hers.
    func testAFriendsNewSplitIsWhatYouSpent() {
        let key = log(ana, Self.cafe, with: [ben.name], tag: [ben], answers: ["cost": "S$50", "costTable": "S$100"])
        let id = invites(ben).compactMap { $0["id"] as? String }.first!
        let his = log(ben, Self.cafe, verdict: 4, with: [ana.name], tag: [], joining: id)
        func bill(_ p: Someone, _ visit: String, _ friend: Someone, _ parts: [String: Double]) {
            api(p, "PUT", "/outings/by-visit/\(visit)", ["friendIds": [friend.id], "guests": [String](),
                "bill": ["currency": "S$", "total": 100, "mode": "percent", "parts": parts.map { ["userId": $0.key, "value": $0.value] as [String: Any] }]])
        }
        bill(ana, key, ben, [ana.id: 50, ben.id: 50])
        bill(ben, his, ana, [ana.id: 38, ben.id: 62])
        let typed = log(ana, Self.bar, with: [ben.name], tag: [ben], daysAgo: 1, answers: ["cost": "S$20"])
        bill(ana, typed, ben, [ana.id: 50, ben.id: 50])
        func spent(_ p: Someone, _ place: String) -> String? {
            (visits(p).first { ($0["place"] as? [String: Any])?["name"] as? String == place }?["answers"] as? [String: Any])?["cost"] as? String
        }
        for (p, now, old) in [(ana!, "S$38", "S$50"), (ben!, "S$62", "S$38")] {
            open(as: p, "-visits")
            if p.id == ben.id { closeInvite() }   // he's asked about the bar, on top of everything
            toVisit("Tanjong Beans", moment: nil)
            app.buttons.matching(NSPredicate(format: "label CONTAINS 'Tanjong Beans'")).firstMatch.tapWhenReady()
            XCTAssertTrue(app.buttons["Directions"].waitForExistence(timeout: 10))
            find(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "You spent " + now + ".")).firstMatch)
            XCTAssertFalse(says(old).firstMatch.exists, "The old amount is still there")
            shot("\(p.first) spent \(now)")
        }
        XCTAssertEqual(spent(ana, "Duxton Cellar"), "S$20", "An amount she typed herself was changed")
        XCTAssertEqual(savedShares(ana).count, 2)
    }

    /// "Just mine" on a visit a friend rated too: it starts from her part, the bill stays for him, and what she typed stays
    /// hers through his next split, on her visit and in the form.
    func testJustMineIsOnlyMine() {
        let key = log(ana, Self.cafe, with: [ben.name], tag: [ben], answers: ["cost": "S$50", "costTable": "S$100"])
        let id = invites(ben).compactMap { $0["id"] as? String }.first!
        let his = log(ben, Self.cafe, verdict: 4, with: [ana.name], tag: [], joining: id)
        func bill(_ p: Someone, _ visit: String, _ friend: Someone, _ total: Double) {
            api(p, "PUT", "/outings/by-visit/\(visit)", ["friendIds": [friend.id], "guests": [String](), "takenOff": [String](), "namesOff": [String](),
                "bill": ["currency": "S$", "total": total, "mode": "even", "parts": [["userId": ana.id], ["userId": ben.id]]] as [String: Any]])
        }
        bill(ana, key, ben, 100)
        openVisit(as: ana, "Tanjong Beans")
        app.buttons["Edit"].firstMatch.tapWhenReady()
        find(app.buttons["Just mine"]).tapWhenReady()
        let cost = find(app.textFields["cost"])
        XCTAssertEqual(Double(cost.value as? String ?? ""), 50, "The whole table's total stayed in the field")
        XCTAssertTrue(says("The bill stays for everyone else").firstMatch.exists)
        shot("just mine")
        find(app.buttons["Whole table"]).tapWhenReady()
        XCTAssertEqual(Double(app.textFields["cost"].value as? String ?? ""), 100, "The table's total was lost")
        find(app.buttons["Just mine"]).tapWhenReady()
        type("33", into: app.textFields["cost"])
        doneTyping()
        app.buttons["Save changes"].tapWhenReady()
        func hers() -> [String: Any] { visits(ana).first { $0["clientKey"] as? String == key }?["answers"] as? [String: Any] ?? [:] }
        until("her own amount") { hers()["cost"] as? String == "S$33" }
        XCTAssertNil(hers()["costTable"], "The table's total is still beside her own amount")
        sleep(3)
        XCTAssertEqual(savedShares(ben), [50, 50], "The bill came off for Ben")
        bill(ben, his, ana, 160)
        app.terminate()
        app = XCUIApplication()
        openVisit(as: ana, "Tanjong Beans")
        sleep(4)
        XCTAssertEqual(hers()["cost"] as? String, "S$33", "Ben's split went over her own amount")
        app.buttons["Edit"].firstMatch.tapWhenReady()
        XCTAssertEqual(Double(find(app.textFields["cost"]).value as? String ?? ""), 33, "The form opened on the table's bill")
        shot("still hers")
        find(app.buttons["Whole table"]).tapWhenReady()
        XCTAssertEqual(Double(app.textFields["cost"].value as? String ?? ""), 160)
        XCTAssertEqual(savedShares(ben), [80, 80])
    }

    /// One account on two phones. This one was closed when the other saved a new rating, note and bill: opening it takes
    /// those, and puts nothing of its own back.
    func testAnOlderCopyPutsNothingBack() {
        func bill(_ mine: Double) -> [String: Any] {
            ["friendIds": [ben.id], "guests": [String](), "bill": ["currency": "S$", "total": 100, "mode": "percent",
                "parts": [["userId": ana.id, "value": mine], ["userId": ben.id, "value": 100 - mine]] as [[String: Any]]] as [String: Any]]
        }
        let key = log(ana, Self.cafe, with: [ben.name], tag: [ben], answers: ["cost": "S$50", "costTable": "S$100"])
        api(ana, "PUT", "/outings/by-visit/\(key)", bill(50))
        openVisit(as: ana, "Tanjong Beans")
        let first = app.launchArguments
        app.terminate()
        var saved = visits(ana).first { $0["clientKey"] as? String == key } ?? [:]
        let kept = saved["answers"] as? [String: Any] ?? [:]
        saved["verdict"] = 1; saved["note"] = "Cold and slow"; saved["withNames"] = [ben.name, "Zoe Zq"]
        saved["answers"] = kept.merging(["cost": "S$30"]) { _, new in new }
        api(ana, "PUT", "/visits/\(key)", saved)
        api(ana, "PUT", "/outings/by-visit/\(key)", bill(30))
        app = XCUIApplication()
        app.launchArguments = first.filter { $0 != "-freshStart" }
        app.launch()
        sleep(10)   // whatever it was going to send has gone
        let now = visits(ana).first { $0["clientKey"] as? String == key }
        XCTAssertEqual(now?["verdict"] as? Int, 1, "The old rating came back")
        XCTAssertEqual(now?["note"] as? String, "Cold and slow")
        XCTAssertEqual(now?["withNames"] as? [String], [ben.name, "Zoe Zq"])
        XCTAssertEqual(savedShares(ana).sorted(), [30, 70])
        shot("the other phone's changes")
    }

    /// The same, with this phone open all along on the older copy: what's changed here goes up, and only that.
    func testAnOpenOlderCopySendsOnlyWhatChanged() {
        let key = log(ana, Self.cafe, verdict: 4, with: [ben.name], tag: [ben])
        openVisit(as: ana, "Tanjong Beans")
        var saved = visits(ana).first { $0["clientKey"] as? String == key } ?? [:]
        saved["verdict"] = 1; saved["note"] = "Cold and slow"
        api(ana, "PUT", "/visits/\(key)", saved)
        app.buttons["Edit"].firstMatch.tapWhenReady()
        find(app.buttons[ben.name].firstMatch).tapWhenReady()
        app.buttons["Save changes"].tapWhenReady()
        until("Ben off it") { (self.outings(self.ana).first?["people"] as? [[String: Any]])?.isEmpty ?? true }
        let now = visits(ana).first { $0["clientKey"] as? String == key }
        XCTAssertEqual(now?["withNames"] as? [String], [])
        XCTAssertEqual(now?["verdict"] as? Int, 1, "The older rating went over the newer one")
        XCTAssertEqual(now?["note"] as? String, "Cold and slow")
        XCTAssertTrue(says("Cold and slow").firstMatch.waitForExistence(timeout: 8), "What the other phone saved isn't shown")
        shot("only what changed")
    }

    /// Yen has no cents: a thousand between three is 333, 333 and 334.
    func testYenHasNoDecimals() {
        let cleo = person("Cleo"); friends(ana, cleo)
        let table = ["You", ben.name, cleo.name]
        log(ana, Self.tokyo, with: [ben.name, cleo.name], tag: [ben, cleo])
        editBill(as: ana, "Shibuya Beans")
        type("1000", into: app.textFields["cost"])
        find(app.textFields["share.You"])
        addsUp(table, to: 1000, decimals: 0)
        shot("yen, three ways")
        enter("500", into: app.textFields["share.You"])
        XCTAssertTrue(stillTyping, "The field was left, so this didn't check typing")
        XCTAssertEqual(share(ben.name), "250"); XCTAssertEqual(share(cleo.name), "250")
        doneTyping()
        type("333", into: app.textFields["share.You"])
        addsUp(table, to: 1000, decimals: 0)
        app.buttons["Save changes"].tapWhenReady()
        until("the bill") { self.outings(self.ana).first?["bill"] is [String: Any] }
        XCTAssertEqual(savedShares(ana).reduce(0, +), 1000, accuracy: 0.001)
        for s in savedShares(ana) { XCTAssertEqual(s, s.rounded(), "\(s) yen") }
        openVisit(as: ana, "Shibuya Beans")
        find(app.staticTexts["The bill"])
        XCTAssertTrue(app.staticTexts["¥1,000, split by amount"].exists); XCTAssertTrue(app.staticTexts["¥333"].firstMatch.exists)
        shot("the bill in yen")
    }

    // MARK: The tab

    /// Ana paid. Ben says he's paid her back, she says it arrived, and both are square; Undo takes it back for both.
    func testWhoOwesWhomIsTheSameForBoth() {
        let key = log(ana, Self.cafe, with: [ben.name], tag: [ben])
        let id = invites(ben).compactMap { $0["id"] as? String }.first!
        log(ben, Self.cafe, verdict: 4, with: [ana.name], tag: [], joining: id)
        api(ana, "PUT", "/outings/by-visit/\(key)", ["friendIds": [ben.id], "guests": [String](),
            "bill": ["currency": "S$", "total": 80, "mode": "even", "parts": [["userId": ana.id], ["userId": ben.id]]] as [String: Any]])
        openVisit(as: ana, "Tanjong Beans")
        find(app.buttons["bill.payer"]).tapWhenReady()
        app.buttons["You"].firstMatch.tapWhenReady()
        until("who paid") { self.tab(self.ben).first?["key"] as? String == "u:" + self.ana.id }
        XCTAssertEqual(owed(ana), 40); XCTAssertEqual(owed(ben), -40)
        let mine = find(app.buttons["bill.tab"]); XCTAssertTrue(mine.label.contains("S$40.00"), mine.label); shot("Ana paid")

        open(as: ben, "-tab", "friends")
        find(app.buttons["tab.row"]).tapWhenReady()
        XCTAssertTrue(app.descendants(matching: .any)["tab.sum"].waitForExistence(timeout: 8)); shot("Ben's tab")
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ana.name)).firstMatch.tapWhenReady()
        find(app.buttons["tab.settle"]).tapWhenReady()
        until("Ben's word") { self.tab(self.ana).first?["claimed"] as? Bool == true }
        XCTAssertEqual(owed(ana), 40, "His word alone settled it"); shot("Ben says he's paid")

        open(as: ana, "-tab", "friends")
        find(app.buttons["tab.row"]).tapWhenReady()
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ben.name)).firstMatch.tapWhenReady()
        let arrived = app.buttons["tab.settle"]; XCTAssertTrue(arrived.waitForExistence(timeout: 8)); XCTAssertEqual(arrived.label, "It arrived"); arrived.tapWhenReady()
        until("all square") { self.owed(self.ana) == 0 && self.owed(self.ben) == 0 }
        shot("square")
        app.buttons["Undo"].firstMatch.tapWhenReady()
        until("undone") { self.owed(self.ana) == 40 && self.owed(self.ben) == -40 }
    }
    /// Ben has paid his half, then the bill goes down: he paid too much, both phones say so, and giving it back settles it.
    func testABillLoweredAfterPayingIsOwedBack() {
        let key = log(ana, Self.cafe, with: [ben.name], tag: [ben])
        let id = invites(ben).compactMap { $0["id"] as? String }.first!
        log(ben, Self.cafe, verdict: 4, with: [ana.name], tag: [], joining: id)
        func bill(_ total: Int) {
            api(ana, "PUT", "/outings/by-visit/\(key)", ["friendIds": [ben.id], "guests": [String](),
                "bill": ["currency": "S$", "total": total, "mode": "even", "parts": [["userId": ana.id], ["userId": ben.id]]] as [String: Any]])
        }
        bill(200)
        api(ana, "PUT", "/outings/\(id)/payer", ["who": "u:" + ana.id])
        XCTAssertEqual(owed(ben), -100)
        api(ana, "POST", "/tab/settle", ["with": "u:" + ben.id])
        XCTAssertEqual(owed(ana), 0)
        bill(120)
        XCTAssertEqual(owed(ana), -40, "What he paid too much"); XCTAssertEqual(owed(ben), 40)

        open(as: ben, "-tab", "friends")
        find(app.buttons["tab.row"]).tapWhenReady()
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ana.name)).firstMatch.tapWhenReady()
        XCTAssertTrue(says("you paid too much").firstMatch.waitForExistence(timeout: 8)); shot("Ben paid too much, his phone")

        open(as: ana, "-tab", "friends")
        find(app.buttons["tab.row"]).tapWhenReady()
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ben.name)).firstMatch.tapWhenReady()
        XCTAssertTrue(says("\(ben.first) paid too much").firstMatch.waitForExistence(timeout: 8)); shot("Ben paid too much, her phone")
        app.buttons["tab.settle"].tapWhenReady()
        until("her word") { self.tab(self.ben).first?["claimed"] as? Bool == true }
        api(ben, "POST", "/tab/settle", ["with": "u:" + ana.id])
        until("all square") { self.owed(self.ana) == 0 && self.owed(self.ben) == 0 }
    }
    private func tab(_ p: Someone) -> [[String: Any]] { (raw("GET", "/tab", p).1 as? [String: Any])?["people"] as? [[String: Any]] ?? [] }
    private func owed(_ p: Someone) -> Double { ((tab(p).first?["totals"] as? [[String: Any]])?.first?["amount"] as? NSNumber)?.doubleValue ?? 0 }

    // MARK: A receipt, from the photo to the tab

    static let mumbai: [String: Any] = ["key": "test-mumbai", "name": "Bandra Table", "experience": "restaurant", "cuisine": "Indian", "area": "Bandra West",
                                        "city": "Mumbai", "country": "IN", "lat": 19.0607, "lng": 72.8362, "applePlaceId": "test-mumbai"]
    static let dubai: [String: Any] = ["key": "test-dubai", "name": "Marina Grill", "experience": "restaurant", "cuisine": "Steak", "area": "Dubai Marina",
                                       "city": "Dubai", "country": "AE", "lat": 25.0805, "lng": 55.1403, "applePlaceId": "test-dubai"]

    /// Over a thousand, money off, service and tax, and she picks her own dish: it takes its part of all three.
    func testAPickedDishTakesItsPartOfTheDiscount() {
        receipt(Self.cafe, "Steak|880.00;Lobster|420.50;Subtotal|1,300.50;Discount|-130.05;Service 10%|117.05;GST 9%|115.88;Total|S$1,403.38",
                picks: "Lobster", total: 1403.38, hers: 453.76, his: 949.62, sign: "S$")
    }

    /// What a friend says about your visit is on your own page of it, with a way to report it. The page never asked for it.
    func testAFriendsCommentIsOnYourOwnVisit() {
        let key = log(ana, Self.cafe, with: [], tag: [])
        let id = visits(ana).first { $0["clientKey"] as? String == key }?["id"] as? String ?? ""
        XCTAssertFalse(id.isEmpty)
        api(ben, "POST", "/visits/\(id)/comments", ["text": "Try the flat white"])
        openVisit(as: ana, "Tanjong Beans")
        let said = find(says("Try the flat white").firstMatch); shot("a friend's comment")
        said.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Report comment"].waitForExistence(timeout: 6), "No way to report it"); shot("report it")
    }

    /// The total a receipt put in the field is put right by hand: that's the bill. 1000 was typed over it, and 1,225 saved.
    func testAScannedTotalPutRightByHandIsTheBill() {
        log(ana, Self.cafe, with: [ben.name], tag: [ben])
        let id = invites(ben).compactMap { $0["id"] as? String }.first!
        log(ben, Self.cafe, verdict: 4, with: [ana.name], tag: [], joining: id)
        open(as: ana, "-visits", "-receiptBill", "Steak|880.00;Lobster|345.00;Total|S$1,225.00")
        toVisit("Tanjong Beans", moment: "Dinner")
        app.buttons["Edit"].firstMatch.tapWhenReady()
        find(app.buttons["Whole table"]).tapWhenReady()
        find(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Snap the receipt'")).firstMatch).tapWhenReady()
        XCTAssertTrue(app.navigationBars["Your receipt"].waitForExistence(timeout: 30), "The bill wasn't read"); sleep(1)
        app.buttons["Next: your share"].tapWhenReady()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pick what I had'")).firstMatch.tapWhenReady()
        find(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Lobster'")).firstMatch).tapWhenReady(); sleep(1)
        app.buttons["Save"].firstMatch.tapWhenReady()
        let cost = find(app.textFields["cost"])
        func figure() -> Double? { Double((cost.value as? String ?? "").filter { $0.isNumber || $0 == "." }) }
        XCTAssertEqual(figure(), 1225, "Whole table shows your share as the bill"); shot("scanned")
        find(app.buttons["Just mine"]).tapWhenReady(); sleep(1)
        XCTAssertEqual(figure(), 345, "Just mine isn't your part")
        find(app.buttons["Whole table"]).tapWhenReady(); sleep(1)
        XCTAssertEqual(figure(), 1225, "Whole table lost the bill")
        type("1000", into: app.textFields["cost"])
        find(app.textFields["share.You"])
        XCTAssertEqual(share("You").flatMap(Double.init), 345); XCTAssertEqual(share(ben.name).flatMap(Double.init), 655)
        shot("put right by hand")
        app.buttons["Save changes"].tapWhenReady()
        until("the bill") { self.outings(self.ben).first?["bill"] is [String: Any] }
        for p in [ana!, ben!] { XCTAssertEqual((outings(p).first?["bill"] as? [String: Any])?["total"] as? Double, 1000, "\(p.first)'s copy") }
    }

    /// Rupees with no sign on the bill, and a dish with "table" in its name.
    func testARupeeBillIsTheSameForBoth() {
        receipt(Self.mumbai, "Vegetable Biryani|640.00;Mutton Rogan Josh|1,250.00;Sub Total|1,890.00;CGST 2.5%|47.25;SGST 2.5%|47.25;Grand Total|1,984.50",
                picks: "Biryani", total: 1984.5, hers: 672, his: 1312.5, sign: "₹")
    }

    func testADirhamBillSplitEvenly() {
        receipt(Self.dubai, "Wagyu|1,150.00;Water|75.01;Total AED|1,225.01", picks: nil, total: 1225.01, hers: 612.51, his: 612.5, sign: "AED")
    }

    /// An odd number of yen: whole yen each, and they still make the bill.
    func testAYenBillSplitEvenly() {
        receipt(Self.tokyo, "Omakase|¥14,850;Highball|¥1,201;Total|¥16,051", picks: nil, total: 16051, hers: 8026, his: 8025, sign: "¥")
    }

    /// Ana photographs the bill of a visit Ben was on too. What she's told, what's saved, what Ben has and what the tab says
    /// he owes are the same money, and the two shares make the total exactly.
    private func receipt(_ place: [String: Any], _ bill: String, picks: String?, total: Double, hers: Double, his: Double, sign: String) {
        let name = place["name"] as! String
        let key = log(ana, place, with: [ben.name], tag: [ben])
        let id = invites(ben).compactMap { $0["id"] as? String }.first!
        log(ben, place, verdict: 4, with: [ana.name], tag: [], joining: id)
        open(as: ana, "-visits", "-receiptBill", bill)
        toVisit(name, moment: "Dinner")
        app.buttons["Edit"].firstMatch.tapWhenReady()
        find(app.buttons["Whole table"]).tapWhenReady()
        find(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Snap the receipt'")).firstMatch).tapWhenReady()
        XCTAssertTrue(app.navigationBars["Your receipt"].waitForExistence(timeout: 30), "The bill wasn't read"); sleep(1)
        XCTAssertTrue(app.staticTexts["The receipt adds up."].exists, "It says it doesn't add up"); shot("read, \(name)")
        let read = find(app.textFields["receipt.total"]).value as? String ?? ""
        XCTAssertEqual(Double(read.replacingOccurrences(of: ",", with: "")), total, "The total")
        app.buttons["Next: your share"].tapWhenReady()
        if let picks {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pick what I had'")).firstMatch.tapWhenReady()
            find(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", picks)).firstMatch).tapWhenReady(); sleep(1)
        }
        shot("share, \(name)")
        app.buttons["Save"].firstMatch.tapWhenReady()
        if picks != nil {
            find(app.textFields["share.You"])
            XCTAssertEqual(share("You").flatMap(Double.init), hers); XCTAssertEqual(share(ben.name).flatMap(Double.init), his); shot("split, \(name)")
        }
        app.buttons["Save changes"].tapWhenReady()
        until("the bill") { self.outings(self.ben).first?["bill"] is [String: Any] }
        for p in [ana!, ben!] {
            let o = outings(p).first ?? [:], b = o["bill"] as? [String: Any] ?? [:]
            XCTAssertEqual((b["total"] as? NSNumber)?.doubleValue ?? 0, total, accuracy: 0.001, "\(p.first)'s total")
            XCTAssertEqual(b["currency"] as? String, sign, "\(p.first)'s money")
            let got = Dictionary((o["shares"] as? [[String: Any]] ?? []).map { ($0["userId"] as? String ?? "?", ($0["amount"] as? NSNumber)?.doubleValue ?? -1) }, uniquingKeysWith: { a, _ in a })
            XCTAssertEqual(got[ana.id] ?? -1, hers, accuracy: 0.001, "Ana's share on \(p.first)'s copy"); XCTAssertEqual(got[ben.id] ?? -1, his, accuracy: 0.001, "Ben's share on \(p.first)'s copy")
            XCTAssertEqual(got.values.reduce(0, +), total, accuracy: 0.001, "The shares don't make the bill")
        }
        until("what Ana spent") {
            let cost = (self.visits(self.ana).first { $0["clientKey"] as? String == key }?["answers"] as? [String: Any])?["cost"] as? String ?? ""
            return Double(cost.filter { $0.isNumber || $0 == "." }) == hers
        }
        // Ana paid: he owes his share and nothing else, on both phones.
        api(ana, "PUT", "/outings/\(id)/payer", ["who": "u:" + ana.id])
        XCTAssertEqual(owed(ana), his, accuracy: 0.001); XCTAssertEqual(owed(ben), -his, accuracy: 0.001)
        open(as: ben, "-tab", "friends")
        find(app.buttons["tab.row"]).tapWhenReady()
        let sum = app.descendants(matching: .any)["tab.sum"]
        XCTAssertTrue(sum.waitForExistence(timeout: 8))
        let figure = sum.label.filter { $0.isNumber || $0 == "." }
        XCTAssertTrue(figure.hasPrefix(String(format: his == his.rounded() ? "%.0f" : "%.2f", his)), "His tab says \(sum.label)"); shot("Ben's tab, \(name)")
    }

    // MARK: Messages at the top of the screen

    /// Over an open sheet, without getting in the way: the form still takes taps while it's up, and the buttons it covered
    /// take them once it's gone.
    func testAMessageShowsOverASheetAndLetsTapsThrough() {
        log(ana, Self.cafe, with: [ben.name], tag: [ben])
        editBill(as: ana, "Tanjong Beans")
        addToSplit("Zed")
        let message = app.staticTexts["Invite copied. Paste it in WhatsApp or a text."]
        // It's only up for three and a half seconds, and on a slow Mac a tap can take longer than that. A tap that came too
        // late proves nothing, so it's copied again; one that came in time has to work.
        var inTime = false
        for (way, says) in [("By %", "Add what the table paid to split it by %."), ("By amount", "Add what the table paid to split it by amount."),
                            ("By %", "Add what the table paid to split it by %."), ("By amount", "Add what the table paid to split it by amount."),
                            ("By %", "Add what the table paid to split it by %.")] where !inTime {
            reach(app.buttons.matching(identifier: "Invite Zed")).tapWhenReady()
            XCTAssertFalse(message.exists)
            app.buttons["Copy link"].tapWhenReady()
            XCTAssertTrue(message.waitForExistence(timeout: 6), "Copied without a word")
            app.buttons[way].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            inTime = message.exists
            if inTime { shot("a message over the form") }
            XCTAssertTrue(app.staticTexts[says].firstMatch.waitForExistence(timeout: 5), "The form took no taps")
        }
        XCTAssertTrue(inTime, "Gone before every tap, so this didn't check a tap with a message up")
        XCTAssertTrue(message.waitForNonExistence(timeout: 10), "The message never left")
        sleep(1)
        app.buttons["Cancel"].firstMatch.tapWhenReady()
        XCTAssertTrue(app.buttons["Discard changes"].waitForExistence(timeout: 5), "The top of the form takes no taps after a message")
    }

    /// Undo brings a deleted visit back, here and on the server. Left alone, it goes, and the page takes taps again.
    /// The visit's own page is behind the form, with a Delete of its own: the question's is the one on top.
    private func answerDelete() {
        let asked = app.buttons.matching(identifier: "Delete"), end = Date().addingTimeInterval(12)
        var top: XCUIElement?
        repeat { top = asked.allElementsBoundByIndex.last { $0.exists && $0.isHittable } } while top == nil && Date() < end
        XCTAssertNotNil(top, "Nothing asked before deleting"); top?.tapWhenReady()
    }

    func testADeletedVisitComesBackWithUndo() {
        log(ana, Self.cafe, with: [], tag: [])
        openVisit(as: ana, "Tanjong Beans")
        func delete() {
            app.buttons["Edit"].firstMatch.tapWhenReady()
            find(app.buttons["Delete this visit"]).tapWhenReady()
            answerDelete()
        }
        delete()
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "Deleted with no way back")
        shot("deleted, with Undo")
        undo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(undo.waitForNonExistence(timeout: 3), "Undo took no tap")
        sleep(9)   // past the five seconds Undo stays, and the photos' clean-up
        XCTAssertEqual(visits(ana).count, 1, "Undone, but the visit is gone from the server")
        openVisit(as: ana, "Tanjong Beans")
        shot("back after Undo")
        delete()
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        until("the visit gone") { self.visits(self.ana).isEmpty }
        XCTAssertTrue(undo.waitForNonExistence(timeout: 10), "Undo never left")
    }

    // MARK: Verdicts wait for yours, then turn over together

    /// Ben is told Ana's rating is in and never what it is, on the invite, in Friends and on her profile. Once he's rated,
    /// both are there. Needs a server that holds verdicts back (`people[].rated`): skipped, not passed, on one that doesn't.
    func testNobodysVerdictShowsBeforeYours() throws {
        log(ana, Self.bar, verdict: 4, with: [], tag: [], daysAgo: 1)       // not shared: shows that Friends and her profile have loaded
        log(ana, Self.cafe, verdict: 1, with: [ben.name], tag: [ben])
        try XCTSkipUnless(((invites(ben).first?["people"] as? [[String: Any]])?.first?["rated"] as? Bool) == true,
                          "NOT CHECKED: this server doesn't hold verdicts back yet (no people[].rated on an invite)")
        open(as: ben)
        XCTAssertTrue(app.staticTexts["Were you there?"].waitForExistence(timeout: 15))
        sleep(1)
        XCTAssertTrue(app.buttons["I was there"].firstMatch.isHittable && app.buttons["Wasn't me"].firstMatch.isHittable, "The answers are below the edge")
        neverSays("Never again", "on the question")
        reach(app.buttons.matching(identifier: "I was there")).tapWhenReady()
        XCTAssertTrue(app.staticTexts["Ana's rating is in. Add yours to see it."].waitForExistence(timeout: 8))
        // One of the five to pick from, and nowhere else.
        neverSays("Never again", "on the invite", besidesTheButton: true)
        XCTAssertFalse(app.buttons["Never again"].firstMatch.isSelected, "Ana's verdict is picked for him")
        shot("her rating is in")

        openFeed(as: ben)
        XCTAssertTrue(says("Duxton Cellar").firstMatch.waitForExistence(timeout: 15), "The feed didn't load")
        neverSays("Never again", "in the feed"); neverSays("Tanjong Beans", "in the feed")
        shot("the feed before")
        openProfile(ana, as: ben)
        find(says("Duxton Cellar").firstMatch)
        neverSays("Never again", "on her profile")
        shot("her profile before")

        // He's said he was there, so it waits on Home for his rating and doesn't open by itself again.
        open(as: ben)
        find(app.buttons["Rate"].firstMatch).tapWhenReady()
        reach(app.buttons.matching(identifier: "Obsessed")).tapWhenReady()
        reveal(["You: Obsessed", "Ana: Never again"], "You rated it differently.")
        // The same two places, now that he's said his own.
        openFeed(as: ben)
        find(says("Never again").firstMatch).tapWhenReady()
        // Her visit's page, with both of them side by side.
        XCTAssertTrue(app.staticTexts["You rated it differently."].firstMatch.waitForExistence(timeout: 10), "Her visit doesn't have both verdicts")
        XCTAssertTrue(says("You: Obsessed").firstMatch.exists); XCTAssertTrue(says("Ana: Never again").firstMatch.exists)
        shot("both on her visit's page")
        openProfile(ana, as: ben)
        find(says("Never again").firstMatch)
        shot("her profile after")
    }

    /// Rated on the invite: both verdicts, once. Swiped away, it stays away, after a restart too.
    func testTheRevealComesOnceAfterATap() {
        log(ana, Self.cafe, verdict: 1, with: [ben.name], tag: [ben])
        open(as: ben)
        rateOnTheInvite("Obsessed")
        reveal(["You: Obsessed", "Ana: Never again"], "You rated it differently.")
        until("Ben's visit joined to Ana's") { self.visits(self.ben).first?["outingId"] is String }
        noReveal("after it was closed")
        app.terminate()
        app.launchArguments.removeAll { $0 == "-freshStart" }
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 20))
        noReveal("after a restart")
        XCTAssertEqual(visits(ben).count, 1)
    }

    /// Rated on the full form: the screen after a log has its moment first, and the reveal comes when that's closed.
    func testTheRevealWaitsForTheScreenAfterALog() {
        log(ana, Self.cafe, verdict: 4, with: [ben.name], tag: [ben])
        open(as: ben)
        XCTAssertTrue(app.staticTexts["Were you there?"].waitForExistence(timeout: 15))
        reach(app.buttons.matching(identifier: "I was there")).tapWhenReady()
        reach(app.buttons.matching(identifier: "Add photos, dishes and the bill")).tapWhenReady()
        pickVerdict()
        reach(app.buttons.matching(identifier: "Log it")).tapWhenReady()
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 15), "No screen after the log")
        until("Ben's visit joined to Ana's") { self.visits(self.ben).first?["outingId"] is String }
        noReveal("over the screen after a log")
        XCTAssertTrue(done.exists, "The screen after the log went by itself, so this didn't check waiting for it")
        shot("after the log, no reveal yet")
        done.tapWhenReady()
        reveal(["You: Would go back", "Ana: Would go back"], "You both said Would go back.")
        noReveal("a second time")
    }

    /// Ana has split the bill already. Ben says yes and opens the full form: it's on her split, not on nothing, and saving
    /// leaves it as it is.
    func testTheFormAfterYesOpensOnTheirSplit() {
        let key = log(ana, Self.cafe, with: [ben.name], tag: [ben])
        api(ana, "PUT", "/outings/by-visit/\(key)", ["friendIds": [ben.id], "guests": [String](), "bill": ["currency": "S$", "total": 180, "mode": "amount",
            "parts": [["userId": ana.id, "value": 110], ["userId": ben.id, "value": 70]] as [[String: Any]]] as [String: Any]])
        open(as: ben)
        XCTAssertTrue(app.staticTexts["Were you there?"].waitForExistence(timeout: 15))
        reach(app.buttons.matching(identifier: "I was there")).tapWhenReady()
        reach(app.buttons.matching(identifier: "Add photos, dishes and the bill")).tapWhenReady()
        pickVerdict()   // at the top of the form, so before scrolling to the bill
        find(app.textFields["share.You"])
        XCTAssertEqual(share("You"), "70.00"); XCTAssertEqual(share(ana.name), "110.00")
        XCTAssertEqual(Double(app.textFields["cost"].value as? String ?? ""), 180)
        shot("the form after yes, on Ana's split")
        reach(app.buttons.matching(identifier: "Log it")).tapWhenReady()
        until("Ben's visit joined to Ana's") { self.visits(self.ben).first?["outingId"] is String }
        sleep(3)
        XCTAssertEqual(savedShares(ana).sorted(), [70, 110])
        XCTAssertEqual((visits(ben).first?["answers"] as? [String: Any])?["cost"] as? String, "S$70")
    }

    /// Ana split it with Yan, who isn't on Chili, and the split is only on her phone. A link sent from Edit shares the visit:
    /// the split goes along, and saving without touching it leaves it there.
    func testALinkSentFromEditKeepsTheSplit() {
        log(ana, Self.cafe, with: ["Yan"], tag: [])
        editBill(as: ana, "Tanjong Beans")
        type("80", into: app.textFields["cost"])
        type("50", into: app.textFields["share.You"])
        XCTAssertEqual(share("Yan"), "30.00")
        app.buttons["Save changes"].tapWhenReady()
        XCTAssertTrue(app.buttons["Save changes"].waitForNonExistence(timeout: 15))
        sleep(2)
        app.buttons["Edit"].firstMatch.tapWhenReady()
        find(app.textFields["share.You"])
        XCTAssertEqual(outings(ana).count, 0, "Shared before the link, so this didn't check a split that's only on the phone")
        reach(app.buttons.matching(identifier: "Invite Yan")).tapWhenReady()
        app.buttons["Copy link"].tapWhenReady()
        until("the split sent along with the link") { self.savedShares(self.ana).sorted() == [30, 50] }
        app.buttons["Save changes"].tapWhenReady()
        XCTAssertTrue(app.buttons["Save changes"].waitForNonExistence(timeout: 15))
        sleep(3)
        XCTAssertEqual(savedShares(ana).sorted(), [30, 50])
        app.buttons["Edit"].firstMatch.tapWhenReady()
        find(app.textFields["share.You"])
        XCTAssertEqual(share("You"), "50.00"); XCTAssertEqual(share("Yan"), "30.00")
        shot("the split after the link")
    }

    /// Nobody else's rating to turn over: Ana deletes hers while Ben has the question open. His is saved and nothing comes up.
    func testNoRevealWhenNobodyElseHasRated() {
        let key = log(ana, Self.cafe, verdict: 1, with: [ben.name], tag: [ben])
        open(as: ben)
        XCTAssertTrue(app.staticTexts["Were you there?"].waitForExistence(timeout: 15))
        api(ana, "DELETE", "/visits/\(key)", nil)
        XCTAssertEqual(visits(ana).count, 0)
        rateOnTheInvite("Obsessed")
        until("Ben's visit saved") { self.visits(self.ben).count == 1 }
        noReveal("with nobody else's rating in")
        shot("no reveal")
    }

    /// Zed opens Ana's link in a browser and rates it there: it's on Ana's visit. Then Zed gets Chili, as Cleo, and starts
    /// from what they said. Needs a server whose link page takes a rating: skipped, not passed, on one that doesn't.
    func testARatingFromTheWebPageCountsAndCarriesOver() throws {
        let cleo = person("Cleo"), key = log(ana, Self.cafe, verdict: 1, with: ["Zed"], tag: [])
        let token = URL(string: link(from: ana, "Zed", key: key))?.lastPathComponent ?? ""
        let page = URL(string: Self.api + "/o/" + token)!
        try XCTSkipUnless(((try? String(contentsOf: page, encoding: .utf8)) ?? "").contains("Would go back"),
                          "NOT CHECKED: this server's link page doesn't take a rating yet")
        // The real page, in the real browser.
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        safari.launch()
        safari.open(page)
        let pick = safari.webViews.descendants(matching: .any).matching(NSPredicate(format: "label == 'Obsessed'")).firstMatch
        XCTAssertTrue(pick.waitForExistence(timeout: 20), "No verdicts on the page")
        // A Safari opened for the first time can swallow a tap while it settles, so each one is made until it has landed.
        let see = safari.webViews.buttons["See what Ana said"].firstMatch
        XCTAssertTrue(see.waitForExistence(timeout: 10))
        for _ in 0..<4 where !see.isEnabled { pick.tap(); sleep(2) }
        XCTAssertTrue(see.isEnabled, "Picking a verdict didn't light the button up")
        // Picked isn't sent: that takes the button, which shows Ana's too.
        XCTAssertEqual((outings(ana).first?["guestVerdicts"] as? [[String: Any]])?.count ?? 0, 0, "Sent before they said so")
        if !see.isHittable { safari.swipeUp() }
        see.tapWhenReady()
        if !see.waitForNonExistence(timeout: 10), see.isEnabled { see.tap() }
        // The five to pick from are gone, so these words are hers.
        XCTAssertTrue(see.waitForNonExistence(timeout: 10), "The page didn't take it")
        XCTAssertTrue(safari.webViews.staticTexts["Never again"].firstMatch.waitForExistence(timeout: 5), "Ana's rating never came")
        let a = XCTAttachment(screenshot: safari.screenshot()); a.name = "the page after rating"; a.lifetime = .keepAlways; add(a)
        until("Zed's rating on Ana's visit") {
            (self.outings(self.ana).first?["guestVerdicts"] as? [[String: Any]])?.contains { $0["name"] as? String == "Zed" && $0["verdict"] as? Int == 5 } == true
        }
        // The first answer stands, whatever is sent after it.
        var again = URLRequest(url: page.appendingPathComponent("rate"), timeoutInterval: 10)
        again.httpMethod = "POST"; again.httpBody = Data(#"{"verdict":1}"#.utf8); again.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let sent = expectation(description: "a second answer")
        URLSession.shared.dataTask(with: again) { _, _, _ in sent.fulfill() }.resume()
        wait(for: [sent], timeout: 12)
        XCTAssertEqual((outings(ana).first?["guestVerdicts"] as? [[String: Any]])?.compactMap { $0["verdict"] as? Int }, [5], "A second answer changed the first")
        safari.terminate()

        openVisit(as: ana, "Tanjong Beans")
        find(app.staticTexts["Zed"].firstMatch)
        XCTAssertTrue(app.staticTexts["Obsessed"].firstMatch.exists, "Zed's rating isn't on Ana's visit")
        XCTAssertFalse(app.staticTexts["Not in your friends yet"].exists)
        shot("rated on the web")

        open(as: cleo)
        app.open(URL(string: "yournextspot://outing/" + token)!)
        landed()
        XCTAssertTrue(app.staticTexts["You said Obsessed on the web. Tap it to keep it, or change your mind."].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Obsessed"].firstMatch.isSelected, "Their rating isn't filled in")
        XCTAssertEqual(visits(cleo).count, 0, "Saved before they tapped it")
        shot("starts from the web rating")
        reach(app.buttons.matching(identifier: "Obsessed")).tapWhenReady()
        until("Cleo's visit") { self.visits(cleo).first?["verdict"] as? Int == 5 }
        reveal(["You: Obsessed", "Ana: Never again"], "You rated it differently.")
        openVisit(as: ana, "Tanjong Beans")
        onceEach([cleo.first]); nobodyCalled("Zed", "once Cleo has rated")
    }

    // MARK: 6b: a link for someone who isn't a friend yet

    /// Sent from the form before the visit is saved, and opened before it is too: they're on it once it's saved, by account
    /// and not by name, with their share.
    func testALinkSentBeforeSavingPutsThemOnTheVisit() {
        let cleo = person("Cleo")
        openNewLog(as: ana)
        pickVerdict()
        find(app.buttons["Whole table"]).tapWhenReady()
        type("81", into: app.textFields["cost"])
        addToSplit("Zed")
        reach(app.buttons.matching(identifier: "Invite Zed")).tapWhenReady()
        app.buttons["Copy link"].tapWhenReady()
        sleep(3)   // it asks the server for the link first
        let token = copiedToken()
        XCTAssertEqual(visits(ana).count, 0, "Saved before Log it, so this didn't check a link that waits")

        let early = raw("POST", "/outings/claim/\(token)", cleo, [:])
        XCTAssertEqual(early.0, 409); XCTAssertEqual((early.1 as? [String: Any])?["pending"] as? Bool, true, "\(early.1 ?? "")")
        XCTAssertEqual(invites(cleo).count, 0)

        reach(app.buttons.matching(identifier: "Log it")).tapWhenReady()
        until("Cleo on the visit") { self.invites(cleo).count == 1 }
        XCTAssertEqual(visits(ana).count, 1); XCTAssertEqual(outings(ana).count, 1)
        let o = outings(ana).first ?? [:]
        XCTAssertEqual((o["people"] as? [[String: Any]])?.compactMap { $0["id"] as? String }, [cleo.id], "Not on it once")
        XCTAssertEqual(o["guests"] as? [String], [], "Zed is still a guest")
        XCTAssertEqual(o["id"] as? String, invites(cleo).first?["id"] as? String)
        let parts = (o["bill"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []
        XCTAssertEqual(Set(parts.compactMap { $0["userId"] as? String }), [ana.id, cleo.id], "Zed's share isn't Cleo's: \(parts)")
        XCTAssertEqual(savedShares(ana), [40.5, 40.5])
        // On Ana's phone it's Cleo everywhere: opened again with the copy it saved as Zed, then on a new phone.
        for fresh in [false, true] {
            let phone = fresh ? "new phone" : "same phone"
            if fresh { open(as: ana, "-visits") } else {
                app.terminate()
                app.launchArguments = app.launchArguments.filter { $0 != "-freshStart" } + ["-visits"]
                app.launch()
            }
            toVisit("Tanjong Beans", moment: nil)
            onceEach([cleo.first]); neverAStranger(); nobodyCalled("Zed", phone)
            shot("Cleo came, \(phone)")
            let bill = find(app.staticTexts["The bill"]).frame.minY
            XCTAssertEqual(app.staticTexts.matching(identifier: cleo.first).allElementsBoundByIndex.filter { $0.frame.minY > bill }.count, 1, "Cleo isn't on the bill once, \(phone)")
            XCTAssertEqual(app.staticTexts.matching(identifier: "S$40.50").allElementsBoundByIndex.filter { $0.frame.minY > bill }.count, 2)
            shot("the bill, \(phone)")
            app.buttons["Edit"].firstMatch.tapWhenReady()
            XCTAssertTrue(app.buttons["Save changes"].waitForExistence(timeout: 8)); sleep(2)
            let row = app.buttons.matching(NSPredicate(format: "label == %@", cleo.name))
            XCTAssertEqual(row.count, 1, "Cleo is on the form \(row.count) times, \(phone)")
            XCTAssertTrue(row.firstMatch.isSelected, "Cleo isn't ticked, \(phone)")
            neverAStranger(); nobodyCalled("Zed", phone)
            shot("who came on the form, \(phone)")
            find(app.buttons["Whole table"])
            XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Split between 2 people'")).firstMatch.exists, "The split isn't between the two of them, \(phone)")
            shot("the split on the form, \(phone)")
        }
        until("Cleo's name on Ana's saved visit") { self.visits(self.ana).first?["withNames"] as? [String] == [cleo.name] }
    }

    /// No Chili yet: the link pasted on the first screen, an account made, and the visit is there. Also sent before it was saved.
    func testAPastedLinkWaitsForTheAccount() {
        let key = UUID().uuidString.lowercased()
        let url = link(from: ana, "Zed", key: key)
        log(ana, Self.cafe, with: ["Zed"], tag: [], key: key)
        api(ana, "PUT", "/outings/by-visit/\(key)", ["friendIds": [String](), "guests": ["Zed"]])
        let zed = "Zed " + String((0..<6).map { _ in "abcdefghijklmnopqrstuvwxyz".randomElement()! }).capitalized

        // The whole message, as it's copied from WhatsApp.
        UIPasteboard.general.string = "I logged Tanjong Beans with you on Chili. Add your own rating here: " + url
        app = XCUIApplication()
        app.launchArguments = ["-freshStart", "-localSignIn", zed, "-api", Self.api, "-whatsnew.seen", "9", "-asked.sharePhotos", "YES", "-asked.account", "YES"] + extra
        app.launch()
        let offer = app.staticTexts["Got an invite link?"]
        XCTAssertTrue(offer.waitForExistence(timeout: 25), "Paste isn't offered (or the clipboard didn't reach the app)")
        until("the film's end") { offer.isHittable }
        sleep(4)
        shot("paste a link")
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Paste' OR label == 'Use my invite'")).firstMatch.tapWhenReady()
        XCTAssertTrue(app.staticTexts["Your invite is in. Make your account and the visit will be waiting."].waitForExistence(timeout: 8))
        shot("the invite is in")

        // Through setup, naming no places.
        let start = app.buttons["Log my first place"], skip = app.buttons["Skip for now"]
        for _ in 0..<8 where !skip.exists { if start.exists { start.tap() }; _ = skip.waitForExistence(timeout: 2) }
        skip.tapWhenReady()
        app.buttons["Continue with Google"].tapWhenReady(15)
        let keep = app.buttons["keepUsername"]
        XCTAssertTrue(keep.waitForExistence(timeout: 15))
        until("a username") { keep.isEnabled }
        keep.tapWhenReady()
        landed()
        shot("the visit, straight after signing up")
        let me = signIn(zed)
        XCTAssertEqual(invites(me).count, 1)
        XCTAssertEqual((outings(ana).first?["people"] as? [[String: Any]])?.compactMap { $0["id"] as? String }, [me.id])
        XCTAssertEqual(outings(ana).first?["guests"] as? [String], [])
    }

    /// Already signed in: the link opens that visit, the first time and again. (The app's own link: a web address on this
    /// Mac can't be tied to the app.)
    func testALinkOpensTheVisitWhenSignedIn() {
        let cleo = person("Cleo"), key = log(ana, Self.cafe, with: ["Zed"], tag: [])
        let url = URL(string: "yournextspot://outing/" + (URL(string: link(from: ana, "Zed", key: key))?.lastPathComponent ?? ""))!
        for n in 1...2 {
            open(as: cleo)
            app.open(url)
            landed()
            shot("a link, opened \(n)")
            XCTAssertEqual((outings(ana).first?["people"] as? [[String: Any]])?.compactMap { $0["id"] as? String }, [cleo.id])
            XCTAssertEqual(invites(cleo).count, 1)
        }
    }

    // MARK: 7: edits and deletes

    /// A first tag isn't a change. A new split or another person is, and says who and what.
    func testOnlyARealChangeSaysSo() {
        let key = log(ana, Self.cafe, with: [ben.name], tag: [ben])
        let id = invites(ben).compactMap { $0["id"] as? String }.first!
        log(ben, Self.cafe, verdict: 4, with: [ana.name], tag: [], joining: id)
        let changed = NSPredicate(format: "label BEGINSWITH 'Ana changed'")
        openVisit(as: ben, "Tanjong Beans")
        find(app.staticTexts["Together"])
        XCTAssertFalse(app.staticTexts.matching(changed).firstMatch.waitForExistence(timeout: 4), "A tag read as a change")
        shot("first tag, no change line")
        api(ana, "PUT", "/outings/by-visit/\(key)", ["friendIds": [ben.id], "guests": [String](),
            "bill": ["currency": "S$", "total": 80, "mode": "percent", "parts": [["userId": ana.id, "value": 30], ["userId": ben.id, "value": 70]]]])
        openVisit(as: ben, "Tanjong Beans")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Ana changed the bill'")).firstMatch.waitForExistence(timeout: 8))
        shot("changed the bill")
    }

    /// Signing out clears this phone, and the next person sees only their own. Then the first one comes back to everything.
    func testSigningOutAndBackIn() {
        log(ana, Self.cafe, with: [], tag: [])
        log(ben, Self.bar, verdict: 5, with: [], tag: [])
        open(as: ana, "-profile")
        XCTAssertTrue(app.staticTexts["1 spot across 1 city"].waitForExistence(timeout: 12))
        let account = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Account'")).firstMatch
        find(account); account.tapWhenReady()
        app.buttons["Sign out"].firstMatch.tapWhenReady()
        // The confirmation floats over the row that opened it, and only the one on top can be tapped.
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Sign out?'")).firstMatch.waitForExistence(timeout: 12), "No confirmation"); sleep(1)
        let sure = app.buttons.matching(identifier: "Sign out").allElementsBoundByIndex.first { $0.isHittable }
        XCTAssertNotNil(sure, "No confirmation"); sure?.tapWhenReady(); sleep(3); shot("signed out")
        XCTAssertFalse(app.staticTexts["Tanjong Beans"].exists)
        // Opened again with nobody signed in: still nothing of hers.
        app.terminate()
        app.launchArguments = ["-onboarded", "YES", "-visits"]; app.launch(); sleep(4); shot("nobody signed in")
        XCTAssertFalse(app.staticTexts["Tanjong Beans"].exists, "Ana's visit is still here after signing out")
        open(as: ben, "-visits")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Duxton Cellar'")).firstMatch.waitForExistence(timeout: 12)
                      || app.buttons.matching(NSPredicate(format: "label CONTAINS 'Duxton Cellar'")).firstMatch.exists)
        shot("Ben, his own only")
        XCTAssertEqual(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Tanjong Beans'")).count, 0, "Ben sees Ana's visit")
        // Signing out ended her old sign-in for good, so she signs in again: same account, new sign-in.
        let again = signIn(ana.name)
        XCTAssertEqual(again.id, ana.id)
        open(as: again, "-visits")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Tanjong Beans'")).firstMatch.waitForExistence(timeout: 12))
        shot("Ana, back to hers")
        XCTAssertEqual(visits(again).count, 1); XCTAssertEqual(visits(ben).count, 1)
    }

    /// The same place again, days later, found by searching: still a café, one spot with two visits.
    func testLoggingItAgainKeepsTheKind() {
        var place = Self.bar; place["experience"] = "coffee"; place["cuisine"] = "Café"        // a bar on the map she keeps as a café
        log(ana, place, with: [ben.name], tag: [ben], daysAgo: 3)
        open(as: ana, "-fullLog")
        app.buttons["Search and add"].firstMatch.tapWhenReady()
        let f = app.textFields.firstMatch
        f.tapWhenReady(); sleep(1); f.typeText("Duxton Cellar")
        let mine = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Duxton Cellar'"))
        XCTAssertTrue(mine.firstMatch.waitForExistence(timeout: 15)); shot("search")
        // The row, not the "add it yourself" lines that quote what was typed.
        let rows = mine.allElementsBoundByIndex.map(\.label).filter { $0.contains("Been") }
        XCTAssertEqual(rows.count, 1, "In search: \(mine.allElementsBoundByIndex.map(\.label))")
        mine.firstMatch.tapWhenReady()
        app.buttons["Log another visit"].tapWhenReady()
        XCTAssertTrue(app.buttons["Kind of place: Café. Change"].waitForExistence(timeout: 8))
        pickVerdict()
        app.buttons.matching(identifier: "Log it").allElementsBoundByIndex.first(where: \.isHittable)!.tapWhenReady()   // Home has one too, behind this
        until("two visits") { self.visits(self.ana).count == 2 }
        for v in visits(ana) { XCTAssertEqual((v["place"] as? [String: Any])?["experience"] as? String, "coffee") }
        XCTAssertEqual(Set(visits(ana).compactMap { ($0["place"] as? [String: Any])?["key"] as? String }).count, 1)
        open(as: ana, "-tab", "passport")
        XCTAssertTrue(app.staticTexts["2"].firstMatch.waitForExistence(timeout: 10)); shot("passport, 1 spot 2 visits")
    }

    func testDeletingMineLeavesTheirs() {
        log(ana, Self.cafe, with: [ben.name], tag: [ben])
        let id = invites(ben).compactMap { $0["id"] as? String }.first!
        log(ben, Self.cafe, verdict: 4, with: [ana.name], tag: [], joining: id)
        openVisit(as: ana, "Tanjong Beans")
        app.buttons["Edit"].firstMatch.tapWhenReady()
        find(app.buttons["Delete this visit"]).tapWhenReady()
        answerDelete()
        until("Ana's gone") { self.visits(self.ana).isEmpty }
        XCTAssertEqual(visits(ben).count, 1, "Ben lost his")
        openVisit(as: ben, "Tanjong Beans")
        shot("Ben still has his")
    }

    /// A photo from the library, on a visit with a bill and a friend: saved, still there after a restart, and the bill is kept.
    func testAPhotoStaysOnTheVisit() {
        let key = log(ana, Self.cafe, with: [ben.name], tag: [ben])
        api(ana, "PUT", "/outings/by-visit/\(key)", ["friendIds": [ben.id], "guests": [String](),
            "bill": ["currency": "S$", "total": 80, "mode": "percent", "parts": [["userId": ana.id, "value": 30], ["userId": ben.id, "value": 70]]]])
        openVisit(as: ana, "Tanjong Beans")
        app.buttons["Edit"].firstMatch.tapWhenReady()
        find(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Add photos or videos'")).firstMatch).tapWhenReady()
        let picture = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo,'")).firstMatch
        XCTAssertTrue(picture.waitForExistence(timeout: 20), "No photo library"); sleep(1)
        picture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(1); shot("picked")
        // The picker's tick is named differently from one iOS to the next: it sits level with Photos | Collections, at the right.
        let level = app.buttons["Collections"].firstMatch
        XCTAssertTrue(level.waitForExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.width * 0.9, dy: level.frame.midY)).tap()
        sleep(3); shot("photo on the form")
        app.buttons["Save changes"].firstMatch.tapWhenReady()
        sleep(5)
        app.terminate()
        app.launchArguments.removeAll { $0 == "-freshStart" }; app.launch()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Tanjong Beans'")).firstMatch.tapWhenReady(20)
        sleep(4); shot("after a restart")
        XCTAssertEqual(visits(ana).count, 1)
        let bill = outings(ana).first?["bill"] as? [String: Any]
        XCTAssertEqual(bill?["total"] as? Double, 80, "The photo lost the bill")
    }

    /// Just me: nothing of it reaches Ben.
    func testJustMeNeverShowsForTheOther() {
        log(ana, Self.bar, with: [ben.name], tag: [], justMe: true)
        XCTAssertEqual(invites(ben).count, 0)
        open(as: ben, "-tab", "friends")
        sleep(4)
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Duxton Cellar'")).firstMatch.exists)
        shot("Ben's Friends")
    }

    // MARK: 8: lists

    func testLoggingTicksItOffTheLists() {
        let cafe: [String: Any] = ["placeKey": "test-cafe", "place": Self.cafe], bar: [String: Any] = ["placeKey": "test-bar", "place": Self.bar]
        api(ana, "PUT", "/lists/hit-list", ["name": "Want to go", "items": [cafe, bar]])
        api(ana, "PUT", "/lists/coffee-run", ["name": "Coffee run", "items": [cafe, bar]])
        open(as: ana)
        find(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Hit list'")).firstMatch)
        shot("lists before")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Coffee run'")).firstMatch.tapWhenReady()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Tanjong Beans'")).firstMatch.tapWhenReady()
        app.buttons["I've been! Log it"].tapWhenReady()
        app.say("Would go back"); sleep(1); app.saveLog()
        XCTAssertTrue(app.buttons["Share your card"].firstMatch.waitForExistence(timeout: 20)); sleep(4)
        app.buttons["Done"].firstMatch.tapWhenReady()
        until("the visit") { self.visits(self.ana).count == 1 }
        open(as: ana)
        let hit = find(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Hit list'")).firstMatch)
        XCTAssertTrue(hit.label.contains("1 of 2"), hit.label)
        let run = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Coffee run'")).firstMatch
        XCTAssertTrue(run.label.contains("1 of 2"), run.label)
        shot("lists after a visit")
        openVisit(as: ana, "Tanjong Beans", moment: nil)
        app.buttons["Edit"].firstMatch.tapWhenReady()
        find(app.buttons["Delete this visit"]).tapWhenReady()
        answerDelete()
        until("the visit gone") { self.visits(self.ana).isEmpty }
        open(as: ana)
        let back = find(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Hit list'")).firstMatch)
        XCTAssertFalse(back.label.contains("1 of 2"), back.label)
        shot("lists after deleting it")
    }

    // MARK: A form that wasn't finished

    /// Ana's half-filled log: Ben, signed in on the same phone, opens the same place to an empty form. Hers comes back to her
    /// while nobody else has signed in, with Ben still on it, and saves one visit.
    func testAnUnfinishedLogIsOnlyForWhoWroteIt() {
        api(ben, "PUT", "/lists/coffee-run", ["name": "Coffee run", "items": [["placeKey": "test-cafe", "place": Self.cafe]]])
        openNewLog(as: ana)
        pickVerdict(); XCUIDevice.shared.press(.home); sleep(3); app.terminate()
        again(as: ben)
        XCTAssertFalse(app.staticTexts["Picked up where you left off."].waitForExistence(timeout: 4), "Ben got Ana's draft")

        openNewLog(as: ana)
        pickVerdict()
        app.buttons[ben.name].firstMatch.tapWhenReady(); sleep(1)
        XCUIDevice.shared.press(.home); sleep(3); app.terminate()
        again(as: ana)
        XCTAssertTrue(app.staticTexts["Picked up where you left off."].waitForExistence(timeout: 10), "Ana's draft is gone")
        reach(app.buttons.matching(identifier: "Log it")).tapWhenReady()
        until("one visit with Ben on it") { self.visits(self.ana).count == 1 && self.invites(self.ben).count == 1 }
    }

    /// The same phone, not wiped, with this person signed in: the log form for the café.
    private func again(as p: Someone) {
        app.launchArguments.removeAll { $0 == "-freshStart" }
        if let i = app.launchArguments.firstIndex(of: "-localToken") { app.launchArguments[i + 1] = p.token }
        app.launch()
        find(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Coffee run'")).firstMatch).tapWhenReady()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Tanjong Beans'")).firstMatch.tapWhenReady()
        app.buttons["I've been! Log it"].tapWhenReady()
    }

    // MARK: - The phone

    /// Opens the app as this person, on what they've got on the server and nothing left over from the last test.
    private func open(as p: Someone, _ more: String...) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-freshStart", "-onboarded", "YES", "-asked.sharePhotos", "YES", "-asked.account", "YES", "-whatsnew.seen", "9", "-api", Self.api, "-localToken", p.token] + more + extra
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 20) || !more.isEmpty)
    }

    private var extra: [String] { (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init) }

    /// The form for a visit that isn't saved yet, from a list the place is on.
    private func openNewLog(as p: Someone) {
        api(p, "PUT", "/lists/coffee-run", ["name": "Coffee run", "items": [["placeKey": "test-cafe", "place": Self.cafe]]])
        open(as: p, "-fullLog")
        find(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Coffee run'")).firstMatch).tapWhenReady()
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Tanjong Beans'")).firstMatch.tapWhenReady()
        app.buttons["I've been! Log it"].tapWhenReady()
    }

    /// Their visit's form, on the bill, split by amount.
    private func editBill(as p: Someone, _ place: String) {
        openVisit(as: p, place)
        app.buttons["Edit"].firstMatch.tapWhenReady()
        find(app.buttons["Whole table"]).tapWhenReady()
        find(app.buttons["By amount"]).tapWhenReady()
    }

    /// A name for whoever in the split has none, or for one more.
    private func addToSplit(_ name: String) {
        let f = app.textFields["Add their name"].firstMatch
        if !f.exists { find(app.buttons["Add someone"]).tapWhenReady() }
        find(f).tap(); f.typeText(name + "\n")
    }

    private func share(_ name: String) -> String? { app.textFields["share.\(name)"].value as? String }

    /// Every share is a number with the currency's decimals, and together they're the total exactly.
    private func addsUp(_ names: [String], to total: Double, decimals: Int) {
        let shares = names.map { share($0) ?? "nothing" }
        for s in shares {
            let after = s.firstIndex(of: ".").map { s.distance(from: $0, to: s.endIndex) - 1 } ?? 0
            XCTAssertTrue(Double(s) != nil && after == decimals, "\(s) in \(shares)")
        }
        XCTAssertEqual(shares.compactMap(Double.init).reduce(0, +), total, accuracy: 0.001, "\(shares)")
    }

    /// The visit somebody shared, open and asking for a rating: whoever used the link was there.
    private func landed() {
        XCTAssertTrue(app.staticTexts["How was it?"].waitForExistence(timeout: 20), "The visit didn't open")
        XCTAssertTrue(app.staticTexts["Tanjong Beans"].firstMatch.exists)
        sleep(1)
    }

    /// The link the app just copied. Only the app may read its clipboard without asking, so it's pasted into the note.
    private func copiedToken() -> String {
        let note = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == 'What to order, what to skip, where to sit'")).firstMatch
        find(note).tap(); sleep(1)
        note.press(forDuration: 1.2)
        let paste = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Paste' AND (elementType == %d OR elementType == %d)",
                                                                           XCUIElement.ElementType.menuItem.rawValue, XCUIElement.ElementType.button.rawValue)).firstMatch
        paste.tapWhenReady()
        // The hint it was found by is gone once there's something in it.
        let filled = app.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS '/o/'")).firstMatch
        XCTAssertTrue(filled.waitForExistence(timeout: 10), "The message isn't in the note")
        let text = filled.value as? String ?? ""
        let found = text.range(of: "/o/[A-Za-z0-9_-]{16}", options: .regularExpression).map { String(text[$0].dropFirst(3)) }
        XCTAssertNotNil(found, "No link in: \(text)")
        return found ?? ""
    }

    /// The form opens with no verdict: "Would go back", on the slider.
    private func pickVerdict() {
        let v = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Verdict'")).firstMatch
        XCTAssertTrue(v.waitForExistence(timeout: 10))
        v.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.76)).tap()
    }

    private func openVisit(as p: Someone, _ name: String, moment: String? = "Dinner") {
        open(as: p, "-visits")
        toVisit(name, moment: moment)
    }

    /// From every visit straight to this one's own page (31 December 2026: it used to open the place first).
    private func toVisit(_ name: String, moment: String?) {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch.tapWhenReady(20)
        XCTAssertTrue(app.buttons["Edit"].firstMatch.waitForExistence(timeout: 10), "The visit didn't open")
        sleep(2)
    }

    /// The sheet a new tag opens with: closed, so what's left is what waits on Home.
    private func closeInvite() {
        if app.staticTexts["Were you there?"].waitForExistence(timeout: 10) { app.buttons["Close"].firstMatch.tapWhenReady() }
    }

    private func neverAStranger() {
        XCTAssertFalse(app.staticTexts["Not in your friends yet"].exists, "A friend shown as a stranger")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Invite '")).firstMatch.exists, "An invite to a friend")
    }

    /// Not a name, a face or an invite, anywhere on the page.
    private func nobodyCalled(_ name: String, _ when: String) {
        let left = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", name)).allElementsBoundByIndex.map(\.label)
        XCTAssertEqual(left, [], "\(name) is still there, \(when)")
    }

    private func onceEach(_ names: [String]) {
        find(app.staticTexts["Together"])
        for n in names {
            let q = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND (label CONTAINS 'See their visit' OR label CONTAINS 'rated it yet')", n))
            XCTAssertTrue(q.firstMatch.waitForExistence(timeout: 8)); XCTAssertEqual(q.count, 1, "\(n) is there \(q.count) times")
        }
    }

    /// Scrolls until it's in reach, above the bar at the bottom: down the page, then back up in case it was above.
    @discardableResult private func find(_ e: XCUIElement, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        var last = CGRect.null
        for i in 0..<28 {
            let there = e.waitForExistence(timeout: i == 0 ? 8 : 1) && e.isHittable
            let now = there ? e.frame : .null
            // Low on the screen is fine when the page has no more to scroll.
            let end = there && now == last
            last = now
            if there, end || now.maxY < app.frame.height * 0.82 {
                sleep(1)
                // Scrolled too far, its middle is under the title bar, which would take the tap. A short drag, not a swipe:
                // a swipe can send it off the bottom.
                if e.frame.midY < 130 {
                    let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.4))
                    from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 150)), withVelocity: .slow, thenHoldForDuration: 0.2)
                    sleep(1)
                }
                return e
            }
            // On the page but out of sight: a drag of just that far. A swipe on a fast Mac went past it, both ways.
            let away = there || !e.exists || e.frame.height < 1 ? 0 : app.frame.height * 0.5 - e.frame.midY
            if abs(away) > 40, i % 7 != 6 {
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: away < 0 ? 0.72 : 0.3))
                let far = max(-app.frame.height * 0.45, min(app.frame.height * 0.45, away))
                from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: far)), withVelocity: .slow, thenHoldForDuration: 0.2)
            } else if i < 14 { app.swipeUp(velocity: .slow) } else { app.swipeDown(velocity: .slow) }
        }
        XCTAssertTrue(e.exists, "\(e.debugDescription.split(separator: "\n").last ?? "") isn't on the page", file: file, line: line)
        return e
    }

    /// The one of these that can be tapped: the same button can be in two places on the form, one of them out of sight.
    private func reach(_ q: XCUIElementQuery) -> XCUIElement {
        XCTAssertTrue(q.firstMatch.waitForExistence(timeout: 8), "\(q) never came")
        for i in 0..<16 {
            if let e = q.allElementsBoundByIndex.first(where: { $0.isHittable && $0.frame.midY > 130 }) { return e }
            if i < 8 { app.swipeUp(velocity: .slow) } else { app.swipeDown(velocity: .slow) }
            sleep(1)
        }
        XCTFail("\(q) isn't in reach")
        return q.firstMatch
    }

    private func type(_ s: String, into f: XCUIElement) {
        enter(s, into: f)
        doneTyping()
    }

    /// The form's Done is only there while a number is being typed.
    private var stillTyping: Bool { app.buttons["Done"].firstMatch.exists }

    private func doneTyping() {
        if app.buttons["Done"].firstMatch.waitForExistence(timeout: 3) { app.buttons["Done"].firstMatch.tapWhenReady() }
        _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 4)
    }

    /// Typed, and still in the field.
    private func enter(_ s: String, into f: XCUIElement) {
        find(f).tap()
        // A tap while the page is still settling doesn't always take.
        if !app.buttons["Done"].firstMatch.waitForExistence(timeout: 3) { find(f).tap() }
        let old = (f.value as? String) ?? ""
        sleep(1)
        // A share is replaced by what's typed. Anything else is cleared first.
        f.typeText((f.identifier.hasPrefix("share.") ? "" : String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count)) + s)
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
        if let o = ProcessInfo.processInfo.environment["LOOK_OUT"] { try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(o)/\(name.replacingOccurrences(of: " ", with: "-")).png")) }
    }

    private func until(_ what: String, _ t: TimeInterval = 20, _ ok: () -> Bool) {
        let end = Date.now + t
        while Date.now < end { if ok() { return }; usleep(400_000) }
        XCTFail("Waited \(Int(t)) seconds for \(what)")
    }

    // MARK: The reveal

    private func says(_ words: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words))
    }

    private func neverSays(_ words: String, _ place: String, besidesTheButton: Bool = false) {
        // A button's own words can be listed inside it too: those are the button.
        let button = besidesTheButton ? app.buttons[words].firstMatch.frame.insetBy(dx: -1, dy: -1) : .null
        let found = says(words).allElementsBoundByIndex.filter { !(besidesTheButton && $0.label == words && button.contains($0.frame)) }
        XCTAssertEqual(found.map(\.label), [], "\(words) is \(place)")
    }

    /// From the question the app opens on: yes, then one of the five.
    private func rateOnTheInvite(_ word: String) {
        let how = app.staticTexts["How was it?"].firstMatch
        XCTAssertTrue(app.staticTexts["Were you there?"].waitForExistence(timeout: 15) || how.exists, "The invite didn't open")
        if !how.exists { reach(app.buttons.matching(identifier: "I was there")).tapWhenReady() }
        XCTAssertTrue(how.waitForExistence(timeout: 8)); sleep(1)
        reach(app.buttons.matching(identifier: word)).tapWhenReady()
    }

    private var revealed: XCUIElement { app.staticTexts["You and Ana"].firstMatch }

    /// It comes up by itself with everyone's verdict on it, and a swipe closes it.
    private func reveal(_ takes: [String], _ line: String) {
        XCTAssertTrue(revealed.waitForExistence(timeout: 20), "No reveal")
        sleep(2)   // turned over
        for t in takes {
            XCTAssertEqual(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", t)).count, 1, "\(t) isn't on it once")
        }
        XCTAssertTrue(app.staticTexts[line].firstMatch.exists, "It doesn't say \(line)")
        shot("reveal, " + takes[0].replacingOccurrences(of: ":", with: ""))
        let title = revealed.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        title.press(forDuration: 0.05, thenDragTo: title.withOffset(CGVector(dx: 0, dy: 600)), withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(revealed.waitForNonExistence(timeout: 6), "A swipe doesn't close it")
    }

    /// Long enough for the rating to be sent, and for the reveal's own look at whether the screen is free.
    private func noReveal(_ when: String) {
        XCTAssertFalse(revealed.waitForExistence(timeout: 12), "A reveal \(when)")
    }

    private func openFeed(as p: Someone) {
        open(as: p, "-tab", "friends")
        closeInvite()
        find(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Everything from friends' OR label BEGINSWITH 'Everyone you follow'")).firstMatch).tapWhenReady()
        XCTAssertTrue(app.navigationBars.matching(NSPredicate(format: "identifier IN {'From your friends', 'People you follow'}")).firstMatch.waitForExistence(timeout: 10))
    }

    private func openProfile(_ friend: Someone, as p: Someone) {
        open(as: p, "-tab", "friends")
        closeInvite()
        find(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", friend.name)).firstMatch).tapWhenReady()
        sleep(3)
    }

    // MARK: - Everyone else, through the server

    private func person(_ first: String) -> Someone {
        let name = first + " " + String((0..<6).map { _ in "abcdefghijklmnopqrstuvwxyz".randomElement()! }).capitalized
        return signIn(name)
    }

    private func signIn(_ name: String) -> Someone {
        let d = raw("POST", "/auth/dev", nil, ["name": name]).1 as? [String: Any]
        return Someone(id: (d?["user"] as? [String: Any])?["id"] as? String ?? "", name: name, token: d?["token"] as? String ?? "")
    }

    /// The link Ana's app would make for someone who isn't a friend yet, the visit saved or not.
    private func link(from p: Someone, _ name: String, key: String) -> String {
        let r = raw("POST", "/outings/by-visit/\(key)/guest-link", p, ["name": name, "place": ["name": "Tanjong Beans"]])
        let url = (r.1 as? [String: Any])?["url"] as? String
        XCTAssertNotNil(url, "No link: \(r)")
        return url ?? ""
    }

    private func savedShares(_ p: Someone) -> [Double] { (outings(p).first?["shares"] as? [[String: Any]] ?? []).compactMap { ($0["amount"] as? NSNumber)?.doubleValue } }

    private func friends(_ a: Someone, _ b: Someone) {
        api(a, "POST", "/friends/\(b.id)/request", [:]); api(b, "POST", "/friends/\(a.id)/accept", [:])
    }

    /// What their app sends when they log it: the visit, then who was there.
    @discardableResult
    private func log(_ p: Someone, _ place: [String: Any], verdict: Int = 4, with: [String], tag: [Someone], guests: [String] = [], daysAgo: Int = 0,
                     key: String = UUID().uuidString.lowercased(), joining: String? = nil, justMe: Bool? = nil, answers: [String: String] = [:]) -> String {
        let when = Date.now.addingTimeInterval(-3600 - Double(daysAgo) * 86_400)
        let day = when.formatted(.iso8601.year().month().day())
        var v: [String: Any] = ["place": place, "visitDate": when.ISO8601Format(), "verdict": verdict, "moment": "Dinner", "vibes": [String](), "answers": answers.merging(["_day": day]) { a, _ in a }, "withNames": with]
        v["outingId"] = joining; v["justMe"] = justMe
        api(p, "PUT", "/visits/\(key)", v)
        if !tag.isEmpty { api(p, "PUT", "/outings/by-visit/\(key)", ["friendIds": tag.map(\.id), "guests": guests]) }
        return key
    }

    private func visits(_ p: Someone) -> [[String: Any]] { list(p, "/visits", "visits") }
    private func invites(_ p: Someone) -> [[String: Any]] { list(p, "/outings", "invites") }
    private func outings(_ p: Someone) -> [[String: Any]] { list(p, "/outings", "outings") }
    private func list(_ p: Someone, _ path: String, _ key: String) -> [[String: Any]] { (raw("GET", path, p).1 as? [String: Any])?[key] as? [[String: Any]] ?? [] }

    private func split(_ want: [String: Double]) {
        for p in [ana!, ben!] {
            let parts = (outings(p).first?["bill"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []
            let got = Dictionary(uniqueKeysWithValues: parts.map { ($0["userId"] as? String ?? "?", ($0["value"] as? NSNumber)?.doubleValue ?? -1) })
            XCTAssertEqual(got, want, "\(p.first)'s copy of the split")
        }
    }

    private func api(_ p: Someone, _ method: String, _ path: String, _ body: [String: Any]?) {
        let r = raw(method, path, p, body)
        XCTAssertTrue((200..<300).contains(r.0), "\(method) \(path) said \(r.0): \(r.1 ?? "")")
    }

    private func raw(_ method: String, _ path: String, _ p: Someone?, _ body: [String: Any]? = nil) -> (Int, Any?) {
        var r = URLRequest(url: URL(string: Self.api + "/api/native" + path)!, timeoutInterval: 10)
        r.httpMethod = method
        if let p { r.setValue("Bearer " + p.token, forHTTPHeaderField: "Authorization") }
        if let body { r.httpBody = try? JSONSerialization.data(withJSONObject: body); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        var out: (Int, Any?) = (0, nil)
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: r) { d, res, _ in
            out = ((res as? HTTPURLResponse)?.statusCode ?? 0, d.flatMap { try? JSONSerialization.jsonObject(with: $0) })
            done.signal()
        }.resume()
        done.wait()
        return out
    }
}

private extension XCUIElement {
    func tapWhenReady(_ t: TimeInterval = 12) {
        XCTAssertTrue(waitForExistence(timeout: t), "\(self) never came")
        let x = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: self)
        XCTAssertEqual(XCTWaiter().wait(for: [x], timeout: t), .completed, "\(self) can't be tapped")
        coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }
}
