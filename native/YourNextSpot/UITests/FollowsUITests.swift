import XCTest

/// Following people, start to finish, between real people: the phone is one of them and the others act through a Chili
/// server on this Mac, never the real one. With nothing answering at localhost:8099 (or TEST_RUNNER_CHILI_API) they're
/// skipped. Every run makes its own people.
final class FollowsUITests: XCTestCase {
    private var app: XCUIApplication!
    private var ana: Someone!, leila: Someone!
    /// Digits, so no made-up name ever trips the word filter.
    private let tag = "t" + String(Int.random(in: 1_000_000...9_999_999))
    private static let api = ProcessInfo.processInfo.environment["CHILI_API"] ?? "http://localhost:8099"

    struct Someone { let id: String, name: String, token: String; var first: String { name.components(separatedBy: " ")[0] } }

    private static let cafe: [String: Any] = ["key": "test-cafe", "name": "Tanjong Beans", "experience": "coffee", "cuisine": "Café", "area": "Tanjong Pagar",
                                              "city": "Singapore", "country": "SG", "lat": 1.2768, "lng": 103.8399, "applePlaceId": "test-cafe"]

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard ["localhost", "127.0.0.1"].contains(URL(string: Self.api)?.host() ?? ""), raw("GET", "/config", nil).0 != 0 else { throw XCTSkip("No Chili server on this Mac") }
        ana = person("Ana", "private"); leila = person("Leila", "public")
    }

    // MARK: Choosing

    /// Somebody new starts public, and the step says so before anything is open.
    func testSetupStartsPublic() {
        setUpAs("Cleo")
        XCTAssertTrue(says("Anyone on Chili can follow you").waitForExistence(timeout: 10), "Setup doesn't say who sees your spots")
        XCTAssertEqual(app.switches["privateAccount"].firstMatch.value as? String, "0")
        shot("setup, public")
        app.buttons["keepUsername"].tapWhenReady()
        until("Cleo's account") { self.me(self.signIn("Cleo " + self.tag))["account"] as? String == "public" }
        // Past the one offer after setup.
        let home = app.buttons["Settings"].firstMatch
        for _ in 0..<20 where !(home.exists && home.isHittable) {
            for x in [app.buttons["shareDone"].firstMatch, app.buttons["met.done"].firstMatch, app.buttons["xmark"].firstMatch, app.buttons["Close"].firstMatch] where x.exists && x.isHittable { x.tap(); break }
            sleep(1)
        }
        XCTAssertTrue(home.exists && home.isHittable, "Home never came")
    }

    /// The switch beside it, and Later is only about the name.
    func testSetupCanStartPrivate() {
        setUpAs("Dev")
        let on = app.switches["privateAccount"].firstMatch
        XCTAssertTrue(on.waitForExistence(timeout: 10))
        on.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(says("Only people you say yes to").waitForExistence(timeout: 5))
        shot("setup, private")
        app.buttons["later"].tapWhenReady()
        until("Dev's account") { self.me(self.signIn("Dev " + self.tag))["account"] as? String == "private" }
    }

    /// Someone who was here before is asked once. Not now leaves everything as it was, and it's all in Privacy.
    func testSomebodyAlreadyHereIsAskedOnce() {
        let old = person("Ema", nil)
        log(old)
        api(leila, "POST", "/friends/\(old.id)/request", [:])
        open(as: old, asked: false)
        XCTAssertTrue(app.staticTexts["You can follow people now"].waitForExistence(timeout: 30), "Never asked")
        sleep(1); shot("asked once")
        // Tapped where it is: iOS 27's simulator never calls it tappable in this sheet, though a finger closes it.
        app.buttons["Not now"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(2)
        XCTAssertNil(me(old)["account"] as? String, "Not now chose something")
        app.terminate(); app.launchArguments.removeAll { $0 == "-freshStart" }; app.launch()
        XCTAssertFalse(app.staticTexts["You can follow people now"].waitForExistence(timeout: 12), "Asked again")

        open(as: old, "-profile")
        find(row("Privacy")).tapWhenReady()
        XCTAssertTrue(says("You haven't picked one").waitForExistence(timeout: 10))
        shot("privacy, not chosen")
        app.buttons["account.public"].firstMatch.tapWhenReady()
        XCTAssertTrue(app.buttons["Go public"].waitForExistence(timeout: 6))
        XCTAssertTrue(says("Your 1 waiting request will be accepted").exists, "Going public doesn't say who it lets in")
        sleep(1); shot("going public")
        app.buttons["Go public"].tapWhenReady()
        until("Ema public") { self.me(old)["account"] as? String == "public" }
        until("Leila let in") { self.me(old)["followerCount"] as? Int == 1 }
        sleep(1); shot("privacy, public")
    }

    // MARK: Following

    /// Found by name, their page opens, and one tap follows. A stranger is told the month and never the day.
    func testFollowAPublicAccountAndTheyFollowBack() {
        log(leila)
        search(leila, as: ana)
        shot("search")
        openPerson(leila)
        XCTAssertTrue(app.staticTexts["Tanjong Beans"].firstMatch.waitForExistence(timeout: 12), "A public account shows nothing")
        noDay()
        sleep(1); shot("public, not followed")
        button("Follow", leila).tapWhenReady()
        XCTAssertTrue(button("Following", leila).waitForExistence(timeout: 10))
        until("the follow") { self.me(self.leila)["followerCount"] as? Int == 1 }
        find(app.staticTexts["Tanjong Beans"].firstMatch).tapWhenReady()
        XCTAssertTrue(app.staticTexts["Leila's visit"].waitForExistence(timeout: 10))
        sleep(2); noDay()
        XCTAssertFalse(app.staticTexts["Couldn't load the rest of Leila's visit."].exists)
        shot("a visit, month only")

        // Her visit is in what Ana's people have been up to.
        open(as: ana, "-tab", "friends")
        find(app.buttons["feed"].firstMatch).tapWhenReady()
        XCTAssertTrue(says("Tanjong Beans").waitForExistence(timeout: 12), "Not in the feed")
        noDay()
        shot("the feed")

        // Leila hears about it and follows back, which asks: Ana's account is private.
        open(as: leila, "-tab", "friends")
        app.buttons["Activity"].firstMatch.tapWhenReady()
        XCTAssertTrue(says("Ana started following you").waitForExistence(timeout: 12))
        shot("activity")
        button("Follow back", ana).tapWhenReady()
        XCTAssertTrue(button("Requested", ana).waitForExistence(timeout: 10))
        api(ana, "POST", "/followers/\(leila.id)/accept", [:])
        until("friends") { self.people(self.ana, "/friends", "friends").map { $0["id"] as? String } == [self.leila.id] }
    }

    /// Private: a name, a photo and numbers until they say yes. Yes is one way, and following back makes them friends.
    func testAPrivateAccountSaysYesFirst() {
        log(ana)
        search(ana, as: leila)
        openPerson(ana)
        XCTAssertTrue(app.staticTexts["This account is private"].waitForExistence(timeout: 12) || says("This account is private").exists)
        XCTAssertFalse(app.staticTexts["Tanjong Beans"].exists, "A private account shows a visit")
        shot("private, locked")
        button("Follow", ana).tapWhenReady()
        XCTAssertTrue(button("Requested", ana).waitForExistence(timeout: 10))
        dismissAlertsQuestion()
        sleep(1); shot("private, requested")

        open(as: ana, "-tab", "friends")
        XCTAssertTrue(says("1 follow request").waitForExistence(timeout: 12))
        sleep(1); shot("a request")
        app.buttons["Accept " + leila.name].tapWhenReady()
        until("Leila follows Ana") { self.me(self.ana)["followerCount"] as? Int == 1 }
        XCTAssertEqual(people(ana, "/friends", "friends").count, 0, "A yes made them friends")
        let back = button("Follow back", leila)
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        sleep(1); shot("follow back")
        // Somebody else asks, so the page reloads. Follow back stays where it was.
        let sam = person("Sam", "public")
        follow(sam, ana)
        XCTAssertTrue(app.buttons["Accept " + sam.name].waitForExistence(timeout: 30))
        XCTAssertTrue(back.exists, "Follow back went away on a reload")
        back.tapWhenReady()
        until("friends") { self.people(self.ana, "/friends", "friends").count == 1 }

        open(as: leila, "-tab", "friends")
        find(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ana.name)).firstMatch).tapWhenReady()
        XCTAssertTrue(button("Friends", ana).waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts["Tanjong Beans"].firstMatch.waitForExistence(timeout: 10))
        sleep(1); shot("a friend")
    }

    /// Asking to be friends, as before accounts: the row stays put, says you're friends and leads to their spots, and the page
    /// has them on it. Nobody else's row moves into the gap.
    func testAFriendRequestSettlesInPlace() {
        let sam = person("Sam", nil), mia = person("Mia", nil)
        log(sam)
        for p in [sam, mia] { api(p, "POST", "/friends/\(ana.id)/request", [:]) }
        open(as: ana, "-tab", "friends")
        let yes = app.buttons["Accept " + sam.name].firstMatch
        XCTAssertTrue(yes.waitForExistence(timeout: 15))
        sleep(1); let row = yes.frame.midY; shot("asked to be friends")
        yes.tapWhenReady()
        let spots = app.buttons["See Sam's spots"].firstMatch
        XCTAssertTrue(spots.waitForExistence(timeout: 10), "Nothing says you're friends")
        XCTAssertTrue(says("Friends now").exists)
        XCTAssertEqual(spots.frame.midY, row, accuracy: 12, "The row moved")
        XCTAssertTrue(app.buttons["Accept " + mia.name].exists, "The other request went too")
        until("friends") { self.people(self.ana, "/friends", "friends").count == 1 }
        sleep(1); shot("friends, in place")
        spots.tapWhenReady()
        XCTAssertTrue(app.staticTexts["Tanjong Beans"].firstMatch.waitForExistence(timeout: 12), "Their page came without their spots")
        sleep(1); shot("their page")
    }

    /// Their own link: one card from the question to "You're friends", then their page.
    func testALinkEndsOnTheirPage() {
        let sam = person("Sam", "public")
        log(sam)
        open(as: ana, "-tab", "friends")
        XCTAssertTrue(app.buttons["Add friends"].firstMatch.waitForExistence(timeout: 15))
        let link = (me(sam)["inviteUrl"] as? String ?? "").replacingOccurrences(of: #"^https?://[^/]+/"#, with: "yournextspot://", options: .regularExpression)
        app.open(URL(string: link)!)
        XCTAssertTrue(says("Sam wants to be friends").waitForExistence(timeout: 15), "The card doesn't say who it is")
        sleep(1); shot("a link")
        app.buttons["Accept"].firstMatch.tapWhenReady()
        XCTAssertTrue(says("You and Sam are friends now").waitForExistence(timeout: 10))
        sleep(1); shot("a link, friends")
        app.buttons["See Sam's spots"].firstMatch.tapWhenReady()
        XCTAssertTrue(app.staticTexts["Tanjong Beans"].firstMatch.waitForExistence(timeout: 15), "Their page never came")
    }

    /// Your own numbers open your lists. Remove and Unfollow each end one direction.
    func testYourOwnLists() {
        log(ana)
        for n in ["Sam", "Noor"] { let p = person(n, "public"); follow(p, ana); api(ana, "POST", "/followers/\(p.id)/accept", [:]) }
        follow(ana, leila)
        open(as: ana, "-tab", "passport")
        find(app.buttons["open.followers"].firstMatch)
        sleep(1); shot("passport")
        app.buttons["open.followers"].firstMatch.tapWhenReady()
        XCTAssertTrue(says("Sam").waitForExistence(timeout: 10))
        sleep(1); shot("your followers")
        app.buttons["Remove Sam " + tag].tapWhenReady()
        sleep(1); shot("remove a follower")
        app.buttons["Remove"].firstMatch.tapWhenReady()
        until("Sam gone") { self.me(self.ana)["followerCount"] as? Int == 1 }
        until("Sam's row gone") { !self.app.buttons["Remove Sam " + self.tag].exists }
        app.segmentedControls.buttons["Following"].tapWhenReady()
        XCTAssertTrue(button("Following", leila).waitForExistence(timeout: 10))
        sleep(1); shot("who you follow")
        button("Following", leila).tapWhenReady()
        sleep(1); shot("unfollow, the menu")
        app.buttons["Unfollow"].firstMatch.tapWhenReady()
        // The menu's one has gone by the time the question is up.
        XCTAssertTrue(app.staticTexts["Unfollow Leila?"].waitForExistence(timeout: 6), "It didn't ask first")
        sleep(1); shot("unfollow, the question")
        app.buttons["Unfollow"].firstMatch.tapWhenReady()
        until("Leila unfollowed") { self.me(self.leila)["followerCount"] as? Int == 0 }
    }

    // MARK: - The phone

    private var extra: [String] { (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init) }

    private func open(as p: Someone, _ more: String..., asked: Bool = true) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-freshStart", "-onboarded", "YES", "-asked.sharePhotos", "YES", "-whatsnew.seen", "9", "-api", Self.api, "-localToken", p.token]
            + (asked ? ["-asked.account", "YES"] : []) + more + extra
        app.launch()
    }

    /// Through setup naming no places, as far as the username.
    private func setUpAs(_ first: String) {
        app = XCUIApplication()
        app.launchArguments = ["-freshStart", "-localSignIn", first + " " + tag, "-api", Self.api, "-whatsnew.seen", "9"] + extra
        app.launch()
        let start = app.buttons["Add my first place"], skip = app.buttons["Skip for now"]
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        for _ in 0..<8 where !skip.exists { if start.exists { start.tap() }; _ = skip.waitForExistence(timeout: 2) }
        skip.tapWhenReady()
        app.buttons["Continue with Google"].tapWhenReady(15)
        XCTAssertTrue(app.staticTexts["Your username"].waitForExistence(timeout: 12))
        until("a username") { self.app.buttons["keepUsername"].isEnabled }
    }

    private func search(_ p: Someone, as who: Someone) {
        open(as: who, "-tab", "friends")
        app.buttons["Add friends"].firstMatch.tapWhenReady(20)
        let f = app.textFields.firstMatch
        XCTAssertTrue(f.waitForExistence(timeout: 10))
        f.tapWhenReady(); f.typeText(tag + p.first.lowercased() + "\n")
        XCTAssertTrue(button("Follow", p).waitForExistence(timeout: 12), "\(p.first) isn't found")
    }

    /// Their row's face and name, not its button.
    private func openPerson(_ p: Someone) {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", p.name)).firstMatch.tapWhenReady()
        XCTAssertTrue(app.buttons["open.followers"].firstMatch.waitForExistence(timeout: 12) || says("followers").exists, "No page for \(p.first)")
    }

    private func button(_ title: String, _ p: Someone) -> XCUIElement { app.buttons[title + ", " + p.name].firstMatch }
    private func row(_ title: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch }
    private func says(_ words: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch }

    /// Nothing on the page says which day.
    private func noDay() {
        let day = NSPredicate(format: "label CONTAINS 'oday' OR label CONTAINS 'esterday' OR label ENDSWITH ' ago' OR label CONTAINS 'day, '")
        let said = app.staticTexts.matching(day).allElementsBoundByIndex.map(\.label)
        XCTAssertEqual(said, [], "A stranger is told when")
    }

    /// iOS asks about notifications after a first request.
    private func dismissAlertsQuestion() {
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons.matching(NSPredicate(format: "label BEGINSWITH 'Don'")).firstMatch
        if ask.waitForExistence(timeout: 4) { ask.tap() }
    }

    /// Scrolls until it's in reach, clear of the keyboard and the bottom.
    @discardableResult private func find(_ e: XCUIElement) -> XCUIElement {
        for i in 0..<10 {
            // One look at it: a keyboard on its way out can be gone between asking and reading.
            let keys = try? app.keyboards.firstMatch.snapshot(), floor = keys.map { $0.frame.minY - 50 } ?? app.frame.height * 0.94   // 50: the row of word suggestions
            if e.waitForExistence(timeout: i == 0 ? 8 : 1), e.isHittable, e.frame.maxY < floor { return e }
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(e.exists, "\(e) isn't on the page")
        return e
    }

    private func shot(_ name: String) {
        let s = app.screenshot(), a = XCTAttachment(screenshot: s); a.name = name; a.lifetime = .keepAlways; add(a)
        if let o = ProcessInfo.processInfo.environment["LOOK_OUT"] { try? s.pngRepresentation.write(to: URL(fileURLWithPath: "\(o)/\(name.replacingOccurrences(of: " ", with: "-")).png")) }
    }

    private func until(_ what: String, _ t: TimeInterval = 20, _ ok: () -> Bool) {
        let end = Date.now + t
        while Date.now < end { if ok() { return }; usleep(400_000) }
        XCTFail("Waited \(Int(t)) seconds for \(what)")
    }

    // MARK: - Everyone, through the server

    private func signIn(_ name: String) -> Someone {
        let d = raw("POST", "/auth/dev", nil, ["name": name]).1 as? [String: Any]
        return Someone(id: (d?["user"] as? [String: Any])?["id"] as? String ?? "", name: name, token: d?["token"] as? String ?? "")
    }

    /// With a username, and an account they chose. nil: from before there was a choice.
    private func person(_ first: String, _ account: String?) -> Someone {
        let p = signIn(first + " " + tag)
        api(p, "PATCH", "/me", ["username": tag + first.lowercased(), "confirmUsername": true])
        if let account { api(p, "PATCH", "/me", ["account": account]) }
        return p
    }

    private func follow(_ a: Someone, _ b: Someone) { api(a, "POST", "/follow/\(b.id)", [:]) }

    private func log(_ p: Someone) {
        let when = Date.now.addingTimeInterval(-3600)
        api(p, "PUT", "/visits/\(UUID().uuidString.lowercased())", ["place": Self.cafe, "visitDate": when.ISO8601Format(), "verdict": 5, "moment": "Dinner", "note": "Go early.",
            "vibes": [String](), "answers": ["_day": when.formatted(.iso8601.year().month().day())], "withNames": [String]()])
    }

    private func me(_ p: Someone) -> [String: Any] { (raw("GET", "/me", p).1 as? [String: Any])?["user"] as? [String: Any] ?? [:] }
    private func people(_ p: Someone, _ path: String, _ key: String) -> [[String: Any]] { (raw("GET", path, p).1 as? [String: Any])?[key] as? [[String: Any]] ?? [] }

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
