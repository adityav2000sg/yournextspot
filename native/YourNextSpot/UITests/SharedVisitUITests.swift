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
        let mine = visits(ben)[0]
        XCTAssertEqual(mine["verdict"] as? Int, 5)
        XCTAssertEqual(mine["withNames"] as? [String], [ana.name])
        XCTAssertNotNil(mine["outingId"] as? String)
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

    /// By amount with a total does the same, a third person fits in, and someone who isn't a friend yet can be sent a link.
    func testSplitByAmountAndSomebodyNotOnChili() {
        log(ana, Self.cafe, with: [ben.name], tag: [ben])
        openVisit(as: ana, "Tanjong Beans")
        app.buttons["Edit"].firstMatch.tapWhenReady()
        find(app.buttons["Whole table"]).tapWhenReady()
        find(app.buttons["By amount"]).tapWhenReady()
        XCTAssertTrue(app.staticTexts["Add what the table paid to split it by amount."].firstMatch.waitForExistence(timeout: 5))
        type("80", into: app.textFields["cost"])
        type("30", into: app.textFields["share.You"])
        XCTAssertEqual(app.textFields["share.You"].value as? String, "30.00", "What you typed is written like the rest once you're done")
        XCTAssertEqual(app.textFields["share.\(ben.name)"].value as? String, "50.00")
        type("30.37", into: app.textFields["share.You"])
        XCTAssertEqual(app.textFields["share.You"].value as? String, "30.37")
        XCTAssertEqual(app.textFields["share.\(ben.name)"].value as? String, "49.63")
        find(app.buttons["Add someone"]).tapWhenReady()
        let name = app.textFields["Add their name"].firstMatch
        find(name).tap(); name.typeText("Zed\n")
        let invite = app.buttons["Invite Zed"]
        find(invite)
        shot("three people, one not a friend yet")
        let sum = ["You", ben.name, "Zed"].compactMap { Double((app.textFields["share.\($0)"].value as? String) ?? "") }.reduce(0, +)
        XCTAssertEqual(sum, 80, accuracy: 0.05)
        invite.tapWhenReady()
        XCTAssertTrue(app.buttons["Copy link"].waitForExistence(timeout: 5)); XCTAssertTrue(app.buttons["Send link"].exists)
        shot("copy or send")
        app.buttons["Copy link"].tapWhenReady()
        app.buttons["Save changes"].tapWhenReady()
        until("Zed on the visit") { (self.outings(self.ana).first?["guests"] as? [String]) == ["Zed"] }
        openVisit(as: ana, "Tanjong Beans")
        find(app.staticTexts["Not in your friends yet"])
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == 'Not in your friends yet'")).count, 1)
        shot("Zed on the visit")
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
        sleep(1)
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
        open(as: ana)
        app.buttons["Search and add"].firstMatch.tapWhenReady()
        let f = app.textFields.firstMatch
        f.tapWhenReady(); sleep(1); f.typeText("Duxton Cellar")
        let mine = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Duxton Cellar'"))
        XCTAssertTrue(mine.firstMatch.waitForExistence(timeout: 15)); shot("search")
        // The row, not the "add it yourself" lines that quote what was typed.
        let rows = mine.allElementsBoundByIndex.map(\.label).filter { $0.contains("Been") }
        XCTAssertEqual(rows.count, 1, "In search: \(mine.allElementsBoundByIndex.map(\.label))")
        mine.firstMatch.tapWhenReady()
        app.buttons["Log round 2"].tapWhenReady()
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
        app.buttons["Delete"].firstMatch.tapWhenReady()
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
        pickVerdict()
        app.buttons["Log it"].tapWhenReady()
        app.buttons["Done"].tapWhenReady()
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
        app.buttons["Delete"].firstMatch.tapWhenReady()
        until("the visit gone") { self.visits(self.ana).isEmpty }
        open(as: ana)
        let back = find(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Hit list'")).firstMatch)
        XCTAssertFalse(back.label.contains("1 of 2"), back.label)
        shot("lists after deleting it")
    }

    // MARK: - The phone

    /// Opens the app as this person, on what they've got on the server and nothing left over from the last test.
    private func open(as p: Someone, _ more: String...) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-freshStart", "-onboarded", "YES", "-asked.sharePhotos", "YES", "-whatsnew.seen", "9", "-api", Self.api, "-localToken", p.token] + more
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 20) || !more.isEmpty)
    }

    /// The form opens with no verdict: "Would go back", on the slider.
    private func pickVerdict() {
        let v = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Verdict'")).firstMatch
        XCTAssertTrue(v.waitForExistence(timeout: 10))
        v.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.76)).tap()
    }

    private func openVisit(as p: Someone, _ name: String, moment: String? = "Dinner") {
        open(as: p, "-visits")
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch.tapWhenReady(20)
        // The place's page, then the visit's card on it.
        XCTAssertTrue(app.buttons["Directions"].waitForExistence(timeout: 10))
        find(app.buttons.matching(NSPredicate(format: moment == nil ? "label MATCHES '.* [0-9]+ [A-Z][a-z]+, .*'" : "label ENDSWITH %@", ", " + (moment ?? ""))).firstMatch).tapWhenReady()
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

    private func onceEach(_ names: [String]) {
        find(app.staticTexts["Together"])
        for n in names {
            let q = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND (label CONTAINS 'See their take' OR label CONTAINS 'rated it yet')", n))
            XCTAssertTrue(q.firstMatch.waitForExistence(timeout: 8)); XCTAssertEqual(q.count, 1, "\(n) is there \(q.count) times")
        }
    }

    /// Scrolls until it's in reach, above the bar at the bottom.
    @discardableResult private func find(_ e: XCUIElement) -> XCUIElement {
        for i in 0..<14 {
            if e.waitForExistence(timeout: i == 0 ? 8 : 1), e.isHittable, e.frame.maxY < app.frame.height * 0.82 {
                sleep(1)
                // Scrolled too far, its middle is under the title bar, which would take the tap.
                if e.frame.midY < 130 { app.swipeDown(velocity: .slow); sleep(1) }
                return e
            }
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(e.exists, "\(e) isn't on the page")
        return e
    }

    private func type(_ s: String, into f: XCUIElement) {
        find(f).tap()
        let old = (f.value as? String) ?? ""
        sleep(1)
        // A share is replaced by what's typed. Anything else is cleared first.
        f.typeText((f.identifier.hasPrefix("share.") ? "" : String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count)) + s)
        if app.buttons["Done"].firstMatch.waitForExistence(timeout: 3) { app.buttons["Done"].firstMatch.tapWhenReady() }
        _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 4)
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

    // MARK: - Everyone else, through the server

    private func person(_ first: String) -> Someone {
        let name = first + " " + String((0..<6).map { _ in "abcdefghijklmnopqrstuvwxyz".randomElement()! }).capitalized
        return signIn(name)
    }

    private func signIn(_ name: String) -> Someone {
        let d = raw("POST", "/auth/dev", nil, ["name": name]).1 as? [String: Any]
        return Someone(id: (d?["user"] as? [String: Any])?["id"] as? String ?? "", name: name, token: d?["token"] as? String ?? "")
    }

    private func friends(_ a: Someone, _ b: Someone) {
        api(a, "POST", "/friends/\(b.id)/request", [:]); api(b, "POST", "/friends/\(a.id)/accept", [:])
    }

    /// What their app sends when they log it: the visit, then who was there.
    @discardableResult
    private func log(_ p: Someone, _ place: [String: Any], verdict: Int = 4, with: [String], tag: [Someone], guests: [String] = [], daysAgo: Int = 0,
                     key: String = UUID().uuidString.lowercased(), joining: String? = nil, justMe: Bool? = nil) -> String {
        let when = Date.now.addingTimeInterval(-3600 - Double(daysAgo) * 86_400)
        let day = when.formatted(.iso8601.year().month().day())
        var v: [String: Any] = ["place": place, "visitDate": when.ISO8601Format(), "verdict": verdict, "moment": "Dinner", "vibes": [String](), "answers": ["_day": day], "withNames": with]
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
