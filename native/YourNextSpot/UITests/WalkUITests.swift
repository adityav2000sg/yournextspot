import XCTest

/// Two walks before a version goes to Apple, start to finish between real people: signing up, in, out and away, and who
/// sees what of an account. The others act through a Chili server on this Mac, never the real one. With nothing answering
/// at localhost:8099 (or TEST_RUNNER_CHILI_API) it's skipped. Every run makes its own people.
final class WalkUITests: XCTestCase {
    private var app: XCUIApplication!
    /// Digits, so no made-up name ever trips the word filter.
    private let tag = "w" + String(Int.random(in: 1_000_000...9_999_999))
    private static let api = ProcessInfo.processInfo.environment["CHILI_API"] ?? "http://localhost:8099"
    private static let too = NSPredicate(format: "label CONTAINS 'Accounts are for people aged 16 and over'")
    private static let cafe = place("walk-cafe", "Tanjong Beans", "coffee"), bar = place("walk-bar", "Duxton Cellar", "bar")
    private static func place(_ key: String, _ name: String, _ kind: String) -> [String: Any] {
        ["key": key, "name": name, "experience": kind, "cuisine": kind == "bar" ? "Bar" : "Café", "area": "Tanjong Pagar", "city": "Singapore", "country": "SG", "lat": 1.2768, "lng": 103.8399, "applePlaceId": key]
    }

    struct Someone { let id: String, name: String, token: String; var first: String { name.components(separatedBy: " ")[0] } }

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard ["localhost", "127.0.0.1"].contains(URL(string: Self.api)?.host() ?? ""), raw("GET", "/config", nil).0 != 0 else { throw XCTSkip("No Chili server on this Mac") }
    }

    // MARK: - Signing up, in and out

    /// Apple says 13 to 15: setup offers no account, and neither does Profile afterwards. What they log stays on the phone.
    func testTooYoungGetsNoAccount() {
        for band in ["from13", "under13"] {
            let name = "Kid " + band + " " + tag
            start(name, "-ageBand", band)
            skipPlaces()
            XCTAssertTrue(app.staticTexts.matching(Self.too).firstMatch.waitForExistence(timeout: 15), "\(band): nothing says why")
            XCTAssertFalse(app.buttons["Continue with Google"].exists, "\(band): a way to sign up")
            app.buttons["Later"].firstMatch.tapWhenReady()
            home()
            app.buttons["Settings"].firstMatch.tapWhenReady()
            XCTAssertTrue(app.staticTexts.matching(Self.too).firstMatch.waitForExistence(timeout: 12), "\(band): Profile doesn't say why")
            XCTAssertFalse(app.buttons["Continue with Google"].exists, "\(band): Profile signs them up")
            // Asked for as too young, a made-up person who has an account gets in: so nobody was made above.
            XCTAssertEqual(raw("POST", "/auth/dev", nil, ["name": name, "age": ["over16": false, "how": "apple"]]).0, 403, "\(band): there's an account")
        }
    }

    /// 16 and 17 may, and start private. An adult starts public.
    func testSixteenGetsAPrivateOne() {
        for (band, account) in [("from16", "private"), ("adult", "public")] {
            let name = "Teen " + band + " " + tag
            start(name, "-ageBand", band)
            skipPlaces()
            app.buttons["Continue with Google"].tapWhenReady(15)
            XCTAssertTrue(app.staticTexts["Your username"].waitForExistence(timeout: 15), "\(band): no account")
            XCTAssertEqual(app.switches["privateAccount"].firstMatch.value as? String, account == "private" ? "1" : "0", band)
            until("a username") { self.app.buttons["keepUsername"].isEnabled }
            app.buttons["keepUsername"].tapWhenReady()
            until("\(band)'s account") { self.me(self.signIn(name))["account"] as? String == account }
        }
    }

    /// Signed out with a change that never went up. The next person on this phone sees nothing of the first, and the first
    /// comes back to everything, that change too.
    func testASecondPersonOnThePhone() {
        let ana = person("Ana", "public"), ben = person("Ben", "public")
        log(ana, Self.cafe, note: "Go early.")
        api(ana, "PUT", "/lists/walk", ["name": "Anniversary ideas", "items": [["placeKey": "walk-bar", "place": Self.bar]]])
        log(ben, Self.bar, note: "Sit outside.")
        open(as: ana, "-visits")
        XCTAssertTrue(says("Tanjong Beans").waitForExistence(timeout: 20))
        sleep(5)   // it's written to the phone a moment after it's shown
        // From here on nothing gets through.
        relaunch("-localToken", ana.token, "-visits", "-noSignal", "3600")
        openVisit("Tanjong Beans")
        app.buttons["Edit"].firstMatch.tapWhenReady()
        let note = app.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS 'Go early.'")).firstMatch
        find(note).tap(); sleep(1)
        note.typeText(" Unsentwords")
        // Where the cursor was, and what the keyboard made of it: that's what has to come back.
        let typed = note.value as? String ?? ""
        XCTAssertTrue(typed.contains("nsent"), "Nothing was typed: \(typed)")
        app.buttons["Save changes"].firstMatch.tapWhenReady()
        sleep(4)
        XCTAssertFalse("\(visits(ana))".contains("Unsentwords"), "It went up, so this proves nothing")
        relaunch("-localToken", ana.token, "-profile", "-noSignal", "3600")
        signOut(expecting: "Some changes aren't backed up yet")

        // Ben's turn.
        relaunch("-localSignIn", ben.name, "-profile")
        XCTAssertFalse(says("Tanjong Beans").exists)
        find(app.buttons["Continue with Google"].firstMatch).tapWhenReady()
        until("Ben signed in") { !self.app.buttons["Continue with Google"].exists }
        XCTAssertTrue(says("1 spot across 1 city").waitForExistence(timeout: 20), "Not Ben's own numbers")
        XCTAssertFalse(says(ana.name).exists, "Ana's name is on Ben's profile")
        for page in ["-visits", "-tab home", "-tab friends", "-tab passport", "-tab trips"] {
            relaunch(page.components(separatedBy: " ") + ["-localSignIn", ben.name])
            sleep(6)
            for w in ["Tanjong Beans", "Unsentwords", "Go early.", "Anniversary ideas", ana.name] where says(w).exists { XCTFail("Ben sees \(w == ana.name ? "Ana's name" : w) on \(page). \(page_())") }
        }
        XCTAssertEqual(visits(ben).count, 1, "Something of Ana's went up as Ben's")
        XCTAssertFalse("\(visits(ben))".contains("Unsentwords"))
        relaunch("-localSignIn", ben.name, "-profile")
        signOut(expecting: "Your visits are backed up")

        // And Ana again.
        relaunch("-localSignIn", ana.name, "-profile")
        find(app.buttons["Continue with Google"].firstMatch).tapWhenReady()
        until("Ana signed in") { !self.app.buttons["Continue with Google"].exists }
        func sent() -> String { visits(signIn(ana.name)).first?["note"] as? String ?? "no note" }
        for _ in 0..<60 where !sent().contains("nsent") { sleep(2) }
        XCTAssertTrue(sent().contains("nsent"), "Her words never went up. Typed '\(typed)', the server has '\(sent())'. \(page_())")
        XCTAssertEqual(visits(signIn(ana.name)).count, 1)
        relaunch("-localSignIn", ana.name, "-visits")
        XCTAssertTrue(says("Tanjong Beans").waitForExistence(timeout: 20), "Her visit isn't back")
        XCTAssertFalse(says("Duxton Cellar").exists, "Ben's visit is on Ana's phone")
    }

    /// Gone for good, for everybody, and the same sign-in afterwards starts from nothing.
    func testDeletingTheAccount() {
        let ana = person("Ana", "public"), ben = person("Ben", "public")
        friends(ana, ben); log(ana, Self.cafe, note: "Go early.")
        open(as: ana, "-profile")
        find(row("Account")).tapWhenReady()
        find(app.buttons["Delete account"].firstMatch).tapWhenReady()
        XCTAssertTrue(says("Delete your account for good?").waitForExistence(timeout: 10), "It didn't ask")
        XCTAssertNotNil(me(ana)["id"], "Gone before the yes")
        app.buttons["Delete everything"].firstMatch.tapWhenReady()
        until("the account gone") { self.raw("GET", "/me", ana).0 == 401 }
        sleep(3)
        relaunch("-localSignIn", ana.name, "-visits"); sleep(4)
        XCTAssertFalse(says("Tanjong Beans").exists, "Her visit is still on the phone")
        XCTAssertEqual(raw("GET", "/people/\(ana.id)", ben).0, 404)
        XCTAssertEqual(list(ben, "/friends", "friends").count, 0)
        XCTAssertFalse("\(raw("GET", "/feed", ben).1 ?? "")".contains("Tanjong Beans"), "Ben still has her visit")
        let again = signIn(ana.name)
        XCTAssertNotEqual(again.id, ana.id); XCTAssertEqual(visits(again).count, 0)
    }

    // MARK: - Who sees what

    /// Ana is private. What a stranger, somebody who asked, a follower and a friend each find on her page and her visit.
    func testAPrivateAccountToEachOfThem() {
        let ana = person("Ana", "private")
        api(ana, "PATCH", "/me", ["shareCompany": true, "shareSpend": true])
        let key = log(ana, Self.cafe, note: "Go early.", with: ["Companyword"], answers: ["cost": "S$777"])
        photos(ana, key)
        log(ana, Self.bar, note: "Secretnote", justMe: true)

        let stranger = person("Zed", "public")
        search(ana, as: stranger); openPerson(ana); locked("a stranger")

        let asked = person("Omar", "public")
        api(asked, "POST", "/follow/\(ana.id)", [:])
        search(ana, as: asked, "Requested"); openPerson(ana); locked("somebody who asked")

        let follower = person("Fay", "public")
        api(follower, "POST", "/follow/\(ana.id)", [:]); api(ana, "POST", "/followers/\(follower.id)/accept", [:])
        search(ana, as: follower, "Following"); openPerson(ana)
        noJustMe("a follower")
        find(says("Tanjong Beans")).tapWhenReady()
        XCTAssertTrue(app.staticTexts["Ana's visit"].waitForExistence(timeout: 12)); sleep(3)
        XCTAssertTrue(says("Photo 1 of 2").exists, "A follower doesn't get her photos")
        lookThrough { self.nothing(of: ["777", "Companyword"], "a follower"); self.noDay("a follower") }

        let friend = person("Ben", "public")
        friends(ana, friend)
        open(as: friend, "-tab", "friends")
        find(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ana.name)).firstMatch).tapWhenReady()
        XCTAssertTrue(button("Friends", ana).waitForExistence(timeout: 12))
        noJustMe("a friend")
        find(says("Tanjong Beans")).tapWhenReady()
        XCTAssertTrue(app.staticTexts["Ana's visit"].waitForExistence(timeout: 12)); sleep(3)
        XCTAssertTrue(says("Photo 1 of 2").exists, "A friend doesn't get her photos")
        find(says("777")); XCTAssertTrue(says("Companyword").exists)
    }

    /// Public, then private again, while a stranger has her page open; then friends, then not, then blocked, on Ben's phone.
    func testClosingTheDoorAgain() {
        let ana = person("Ana", "public"), zed = person("Zed", "public"), ben = person("Ben", "public")
        log(ana, Self.cafe, note: "Go early.")
        search(ana, as: zed); openPerson(ana)
        XCTAssertTrue(find(says("Tanjong Beans")).exists, "Public, and a stranger sees nothing")
        api(ana, "PATCH", "/me", ["account": "private"])
        back(); openPerson(ana); locked("a stranger, after going private again")

        friends(ana, ben)
        open(as: ben, "-tab", "friends")
        find(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Everything from friends' OR label BEGINSWITH 'Everyone you follow'")).firstMatch).tapWhenReady()
        XCTAssertTrue(says("Tanjong Beans").waitForExistence(timeout: 15), "A friend's feed doesn't have it")
        api(ana, "DELETE", "/friends/\(ben.id)", nil)
        // The page is open and nobody touches it: it goes by itself.
        XCTAssertTrue(says("Tanjong Beans").waitForNonExistence(timeout: 30), "Unfriended, and her visit is still in his feed")
        for more in [[], ["-noSignal", "3600"]] {
            relaunch(["-localToken", ben.token, "-tab", "friends"] + more); sleep(6)
            nothing(of: ["Tanjong Beans", "Go early."], "unfriended, opened again \(more)")
        }
        search(ana, as: ben); openPerson(ana); locked("somebody she unfriended")

        api(ana, "POST", "/blocks/\(ben.id)", [:])
        back()
        // His search may have dropped her by now. If she's still in it, her page has nothing.
        let left = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", ana.name)).firstMatch
        if left.waitForExistence(timeout: 8) { left.tapWhenReady(); sleep(4) }
        nothing(of: ["Tanjong Beans", "Go early."], "somebody she blocked")
        open(as: ben, "-tab", "friends")
        app.buttons["Add friends"].firstMatch.tapWhenReady(20)
        let f = app.textFields.firstMatch
        f.tapWhenReady(); f.typeText(tag + "ana\n"); sleep(5)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", ana.name)).firstMatch.exists, "Blocked, and she's still found")
    }

    /// Ana blocks somebody from their page. Neither finds the other, and Privacy has the way back.
    func testBlockingFromTheirPage() {
        let ana = person("Ana", "public"), ben = person("Ben", "public")
        friends(ana, ben); log(ana, Self.cafe, note: "Go early."); log(ben, Self.bar, note: "Sit outside.")
        open(as: ana, "-tab", "friends")
        find(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ben.name)).firstMatch).tapWhenReady()
        app.buttons["More for " + ben.name].firstMatch.tapWhenReady()
        app.buttons["Block"].firstMatch.tapWhenReady()
        XCTAssertTrue(says("Block \(ben.name)?").waitForExistence(timeout: 8), "It didn't ask"); sleep(1)
        app.buttons.matching(identifier: "Block").allElementsBoundByIndex.last { $0.isHittable }!.tap()
        until("the block") { self.raw("GET", "/people/\(ana.id)", ben).0 == 404 }
        sleep(4)
        nothing(of: ["Duxton Cellar", ben.name], "Ana, after blocking")
        XCTAssertFalse("\(raw("GET", "/feed", ben).1 ?? "")".contains("Tanjong Beans"))
        relaunch("-localToken", ana.token, "-profile")
        find(row("Privacy")).tapWhenReady()
        find(row("Blocked people (1)")).tapWhenReady()
        app.buttons["Unblock"].firstMatch.tapWhenReady()
        until("unblocked") { self.raw("GET", "/people/\(ana.id)", ben).0 == 200 }
        XCTAssertEqual(list(ben, "/friends", "friends").count, 0, "Unblocking made them friends again")
    }

    /// Shared with Ben, who said yes and rated it; then Ana makes it Just me. Nothing of hers is left on his phone, his own stays.
    func testJustMeAfterSharing() {
        let ana = person("Ana", "private"), ben = person("Ben", "public")
        friends(ana, ben)
        let key = log(ana, Self.cafe, note: "Go early."); photos(ana, key)
        api(ana, "PUT", "/outings/by-visit/\(key)", ["friendIds": [ben.id], "guests": [String]()])
        let id = list(ben, "/outings", "invites").first?["id"] as? String ?? ""
        api(ben, "POST", "/outings/\(id)/accept", [:])
        log(ben, Self.cafe, note: "Bens own words", joining: id)
        open(as: ben, "-visits")
        openVisit("Tanjong Beans")
        // Her note is one tap away, on her own take.
        find(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS 'See their visit'", ana.first)).firstMatch).tapWhenReady()
        XCTAssertTrue(find(says("Go early.")).exists, "They were there together, and he doesn't see her note")
        log(ana, Self.cafe, note: "Go early.", justMe: true, key: key)
        relaunch("-localToken", ben.token, "-visits")
        openVisit("Tanjong Beans"); sleep(5)
        lookThrough { self.nothing(of: ["Go early.", "See their visit"], "Ben, on the visit they shared") }
        XCTAssertEqual(visits(ben).count, 1, "Ben lost his own")
        relaunch("-localToken", ben.token, "-tab", "friends")
        // His own place is on the board here. With nothing of hers left there's no feed to open either.
        let feed = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Everything from friends' OR label BEGINSWITH 'Everyone you follow'")).firstMatch
        if feed.waitForExistence(timeout: 8) {
            find(feed).tapWhenReady(); sleep(4)
            nothing(of: ["Tanjong Beans", "Go early."], "Ben's feed")
            back()
        }
        find(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ana.name)).firstMatch).tapWhenReady(); sleep(4)
        lookThrough { self.nothing(of: ["Go early."], "Ana's page, for Ben") }
    }

    // MARK: - What to look for

    private func locked(_ who: String) {
        XCTAssertTrue(says("This account is private").waitForExistence(timeout: 12), "Not locked for \(who)")
        sleep(2)
        lookThrough { self.nothing(of: ["Tanjong Beans", "Duxton Cellar", "Go early.", "Secretnote", "777", "Companyword", "Photo 1 of"], who) }
    }
    private func noJustMe(_ who: String) {
        XCTAssertTrue(says("Tanjong Beans").waitForExistence(timeout: 12) || find(says("Tanjong Beans")).exists)
        lookThrough { self.nothing(of: ["Duxton Cellar", "Secretnote"], who) }
        for _ in 0..<4 { app.swipeDown(velocity: .fast) }
    }
    private func nothing(of words: [String], _ who: String) {
        for w in words where says(w).exists { XCTFail("Seen by \(who): \(w)") }
    }
    /// Nothing on the page says which day.
    private func noDay(_ who: String) {
        let day = NSPredicate(format: "label CONTAINS 'oday' OR label CONTAINS 'esterday' OR label ENDSWITH ' ago' OR label CONTAINS 'day, '")
        XCTAssertEqual(app.staticTexts.matching(day).allElementsBoundByIndex.map(\.label), [], "\(who) is told when")
    }
    /// The same look at the top, and after each of three swipes down the page.
    private func lookThrough(_ look: () -> Void) {
        look()
        for _ in 0..<3 { app.swipeUp(velocity: .slow); look() }
    }

    // MARK: - The phone

    private var extra: [String] { (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init) }
    private static let settled = ["-onboarded", "YES", "-asked.sharePhotos", "YES", "-asked.account", "YES", "-whatsnew.seen", "9", "-api", api]

    private func open(as p: Someone, _ more: String...) { launch(["-freshStart"] + Self.settled + ["-localToken", p.token] + more) }
    /// The same phone, not wiped.
    private func relaunch(_ more: String...) { launch(Self.settled + more) }
    private func relaunch(_ more: [String]) { launch(Self.settled + more) }
    private func start(_ name: String, _ more: String...) { launch(["-freshStart", "-localSignIn", name, "-api", Self.api, "-whatsnew.seen", "9"] + more) }
    private func launch(_ arguments: [String]) {
        app?.terminate()
        app = XCUIApplication(); app.launchArguments = arguments + extra; app.launch()
    }

    /// Setup, naming no places, as far as the way to sign in.
    private func skipPlaces() {
        let start = app.buttons["Add my first place"], skip = app.buttons["Skip for now"]
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        for _ in 0..<8 where !skip.exists { if start.exists { start.tap() }; _ = skip.waitForExistence(timeout: 2) }
        skip.tapWhenReady()
    }
    /// Past the one offer after setup.
    private func home() {
        let home = app.buttons["Settings"].firstMatch
        for _ in 0..<20 where !(home.exists && home.isHittable) {
            for x in [app.buttons["shareDone"].firstMatch, app.buttons["met.done"].firstMatch, app.buttons["xmark"].firstMatch, app.buttons["Close"].firstMatch] where x.exists && x.isHittable { x.tap(); break }
            sleep(1)
        }
        XCTAssertTrue(home.exists && home.isHittable, "Home never came")
    }
    private func signOut(expecting words: String) {
        find(row("Account")).tapWhenReady()
        app.buttons["Sign out"].firstMatch.tapWhenReady()
        // The confirmation floats over the row that opened it, and only the one on top can be tapped.
        XCTAssertTrue(says(words).waitForExistence(timeout: 12), "The question doesn't say: \(words)"); sleep(1)
        let sure = app.buttons.matching(identifier: "Sign out").allElementsBoundByIndex.first { $0.isHittable }
        XCTAssertNotNil(sure, "No confirmation"); sure?.tap(); sleep(3)
    }
    private func search(_ p: Someone, as who: Someone, _ said: String = "Follow") {
        open(as: who, "-tab", "friends")
        app.buttons["Add friends"].firstMatch.tapWhenReady(20)
        let f = app.textFields.firstMatch
        f.tapWhenReady(); f.typeText(tag + p.first.lowercased() + "\n")
        XCTAssertTrue(button(said, p).waitForExistence(timeout: 12), "\(p.first) isn't found, or it doesn't say \(said)")
    }
    /// Their row's face and name, not its button.
    private func openPerson(_ p: Someone) {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", p.name)).firstMatch.tapWhenReady()
        XCTAssertTrue(app.buttons["open.followers"].firstMatch.waitForExistence(timeout: 12) || says("followers").exists, "No page for \(p.first)")
    }
    private func back() { app.navigationBars.buttons.firstMatch.tapWhenReady(); sleep(1) }
    /// From every visit straight to this one's own page.
    private func openVisit(_ name: String) {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch.tapWhenReady(20)
        XCTAssertTrue(app.buttons["Edit"].firstMatch.waitForExistence(timeout: 10), "The visit didn't open"); sleep(2)
    }
    private func button(_ title: String, _ p: Someone) -> XCUIElement { app.buttons[title + ", " + p.name].firstMatch }
    private func row(_ title: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch }
    private func says(_ words: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch }
    /// Scrolls until it's in reach, clear of the keyboard and the bottom.
    @discardableResult private func find(_ e: XCUIElement, line: UInt = #line) -> XCUIElement {
        for i in 0..<10 {
            let keys = try? app.keyboards.firstMatch.snapshot(), floor = keys.map { $0.frame.minY - 50 } ?? app.frame.height * 0.94
            if e.waitForExistence(timeout: i == 0 ? 8 : 1), e.isHittable, e.frame.maxY < floor { return e }
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(e.exists, "Line \(line): it isn't on the page. \(page_())")
        return e
    }
    /// What's on the screen, for a failure nobody can look at. Only made-up people are in here.
    private func page_() -> String {
        "On screen: " + app.descendants(matching: .any).allElementsBoundByIndex.prefix(400).map(\.label).filter { !$0.isEmpty }
            .reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }.prefix(80).joined(separator: " | ")
    }
    private func until(_ what: String, _ t: TimeInterval = 20, _ ok: () -> Bool) {
        let end = Date.now + t
        while Date.now < end { if ok() { return }; usleep(400_000) }
        XCTFail("Waited \(Int(t)) seconds for \(what). \(page_())")
    }

    // MARK: - Everyone, through the server

    private func signIn(_ name: String) -> Someone {
        let d = raw("POST", "/auth/dev", nil, ["name": name]).1 as? [String: Any]
        return Someone(id: (d?["user"] as? [String: Any])?["id"] as? String ?? "", name: name, token: d?["token"] as? String ?? "")
    }
    private func person(_ first: String, _ account: String) -> Someone {
        let p = signIn(first + " " + tag)
        api(p, "PATCH", "/me", ["username": tag + first.lowercased(), "confirmUsername": true])
        api(p, "PATCH", "/me", ["account": account])
        return p
    }
    private func friends(_ a: Someone, _ b: Someone) { api(a, "POST", "/friends/\(b.id)/request", [:]); api(b, "POST", "/friends/\(a.id)/accept", [:]) }

    @discardableResult
    private func log(_ p: Someone, _ place: [String: Any], note: String, with: [String] = [], justMe: Bool? = nil, answers: [String: String] = [:],
                     key: String = UUID().uuidString.lowercased(), joining: String? = nil) -> String {
        let when = Date.now.addingTimeInterval(-3600), day = when.formatted(.iso8601.year().month().day())
        var v: [String: Any] = ["place": place, "visitDate": when.ISO8601Format(), "verdict": 5, "moment": "Dinner", "note": note, "vibes": [String](),
                                "answers": answers.merging(["_day": day]) { a, _ in a }, "withNames": with]
        v["justMe"] = justMe; v["outingId"] = joining
        api(p, "PUT", "/visits/\(key)", v)
        return key
    }
    /// Two photos on a visit. What's in them is the server's stand-in (scripts/r2-stub.mjs).
    private func photos(_ p: Someone, _ key: String) {
        for i in 0..<2 {
            let r = raw("POST", "/visits/\(key)/photos", p, ["contentType": "image/jpeg", "bytes": 1000, "position": i])
            let id = ((r.1 as? [String: Any])?["photo"] as? [String: Any])?["id"] as? String
            XCTAssertNotNil(id, "No photo: \(r)")
            api(p, "POST", "/photos/\(id ?? "")/done", [:])
        }
    }
    private func me(_ p: Someone) -> [String: Any] { (raw("GET", "/me", p).1 as? [String: Any])?["user"] as? [String: Any] ?? [:] }
    private func visits(_ p: Someone) -> [[String: Any]] { list(p, "/visits", "visits") }
    private func list(_ p: Someone, _ path: String, _ key: String) -> [[String: Any]] { (raw("GET", path, p).1 as? [String: Any])?[key] as? [[String: Any]] ?? [] }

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
    func tapWhenReady(_ t: TimeInterval = 12, line: UInt = #line) {
        XCTAssertTrue(waitForExistence(timeout: t), "Line \(line): never came")
        let x = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: self)
        XCTAssertEqual(XCTWaiter().wait(for: [x], timeout: t), .completed, "Line \(line): \(self) can't be tapped")
        coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }
}
