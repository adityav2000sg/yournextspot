import XCTest

/// Who can have an account, what can be reported, and what an editor can do with it. Runs against a Chili server on this
/// Mac, never the real one: with nothing answering at localhost:8099 (or TEST_RUNNER_CHILI_API) it's skipped. The editor is
/// the account /auth/dev makes for "Chilieditor" (see UsernameUITests).
final class SafetyUITests: XCTestCase {
    private var app: XCUIApplication!
    private let tag = "s" + String(Int.random(in: 1_000_000...9_999_999))
    private static let api = ProcessInfo.processInfo.environment["CHILI_API"] ?? "http://localhost:8099"
    private static let too = NSPredicate(format: "label CONTAINS 'Accounts are for people aged 16 and over'")

    struct Someone { let id: String, name: String, token: String }

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard ["localhost", "127.0.0.1"].contains(URL(string: Self.api)?.host() ?? ""), raw("GET", "/config", nil).0 != 0 else { throw XCTSkip("No Chili server on this Mac") }
        app = XCUIApplication()
    }

    /// "Sign in" on the first screen shows the buttons to a 13 to 15 year old, who may have one. With none, nothing is made.
    func testSayingYouHaveAnAccountDoesntMakeOne() {
        let name = "Kit " + tag
        let start = ["-freshStart", "-localSignIn", name, "-api", Self.api, "-whatsnew.seen", "9", "-age.hadAccount", "NO"]
        app.launchArguments = start + ["-ageBand", "from13"]; app.launch()
        app.buttons["hook.signIn"].tapWhenReady(20)
        app.buttons["Continue with Google"].tapWhenReady()
        XCTAssertTrue(app.staticTexts.matching(Self.too).firstMatch.waitForExistence(timeout: 12), "Nothing says why")
        shot("1 no new account")
        XCTAssertTrue(app.buttons["Continue with Google"].exists, "Theirs may be with the other button")
        app.terminate()
        // The same person with an account gets in.
        let r = raw("POST", "/auth/dev", nil, ["name": name, "age": ["over16": false, "how": "apple"]])
        XCTAssertEqual(r.0, 403, "The server had made one: \(r.1 ?? "")")
        XCTAssertEqual(raw("POST", "/auth/dev", nil, ["name": name]).0, 200)
        app.launchArguments = start + ["-ageBand", "from13"]; app.launch()
        app.buttons["hook.signIn"].tapWhenReady(20)
        app.buttons["Continue with Google"].tapWhenReady()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 25), "Locked out of their own account")
        XCTAssertFalse(app.staticTexts.matching(Self.too).firstMatch.exists)
    }

    /// Reported from the feed, with the words for it; kept by the editor, hidden from everyone, and let go again.
    func testAChildInDangerIsLookedAtFirstAndCanBeKept() throws {
        let editor = signIn("Chilieditor")
        guard (raw("GET", "/me", editor).1 as? [String: Any]).flatMap({ $0["user"] as? [String: Any] })?["admin"] as? Bool == true else { throw XCTSkip("Start the server with ADMIN_EMAILS=apple-dev-chilieditor@users.chili.invalid") }
        clear(editor)
        let ana = signIn("Ana " + tag), ben = signIn("Ben " + tag), place = "Safe Diner " + tag
        friends(ana, ben); log(ana, place, daysAgo: 1)
        feed(as: ben)
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", place)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 12)); row.press(forDuration: 1.2)
        app.buttons["Report visit"].tapWhenReady()
        for w in ["Shows me without my permission", "They're under 16", "This is illegal", "Something else"] { XCTAssertTrue(app.buttons[w].waitForExistence(timeout: 6), w) }
        shot("2 reasons")
        app.buttons["A child is being harmed"].tapWhenReady()
        XCTAssertTrue(says("call the police").waitForExistence(timeout: 10)); shot("3 thanks")
        XCTAssertTrue(row.waitForNonExistence(timeout: 10), "Still there after reporting it")

        open(as: editor, "-profile")
        find(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reports'")).firstMatch).tapWhenReady()
        XCTAssertTrue(says("A child may be in danger, look now").waitForExistence(timeout: 12)); shot("4 the editor's list")
        find(app.buttons["Keep for the police"].firstMatch).tapWhenReady()
        app.buttons["Keep it"].tapWhenReady()
        XCTAssertTrue(app.buttons["Stop keeping"].waitForExistence(timeout: 12)); shot("5 kept")
        XCTAssertFalse(app.buttons["Keep for the police"].exists, "Still in the list")
        // Ana sees nothing, and still has it.
        let told = ((raw("GET", "/me", ana).1 as? [String: Any])?["user"] as? [String: Any])?["notices"] as? [[String: Any]]
        XCTAssertEqual(told?.count, 0, "Ana was told")
        XCTAssertFalse("\(raw("GET", "/feed", ben).1 ?? "")".contains(place), "Ben sees it again")
        app.buttons["Stop keeping"].tapWhenReady(); app.buttons["Stop keeping it"].tapWhenReady()
        XCTAssertTrue(app.buttons["Keep for the police"].waitForExistence(timeout: 12), "The report didn't open again")

        // Taken down by mistake, and put back.
        app.buttons["Delete"].firstMatch.tapWhenReady(); app.buttons["Delete and tell them"].tapWhenReady()
        find(app.buttons["Put back"].firstMatch).tapWhenReady(); app.buttons["Put it back"].tapWhenReady()
        until("Ben sees it") { "\(self.raw("GET", "/feed", ben).1 ?? "")".contains(place) }
        shot("6 put back")
    }

    /// The feed brings older visits when asked, never by itself, and ends.
    func testOlderVisitsComeWhenAsked() {
        let ana = signIn("Ana " + tag), ben = signIn("Ben " + tag)
        friends(ana, ben)
        for i in 0..<95 { log(ana, "Spot \(i) \(tag)", daysAgo: i) }
        feed(as: ben)
        let more = app.buttons["show-more"], last = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Spot 0 \(tag)")).firstMatch   // logged first, so last in a feed that goes by when it was logged
        for _ in 0..<40 where !(more.exists && more.isHittable) { app.swipeUp(velocity: .fast) }
        XCTAssertTrue(more.isHittable, "No Show more"); shot("7 show more")
        sleep(3); XCTAssertTrue(more.exists, "It loaded by itself")
        XCTAssertFalse(last.exists)
        for _ in 0..<60 where !last.exists { if more.exists && more.isHittable { more.tap() } else { app.swipeUp(velocity: .fast) } }
        XCTAssertTrue(last.exists, "The first one never came")
        for _ in 0..<4 { app.swipeUp(velocity: .fast) }
        XCTAssertTrue(more.waitForNonExistence(timeout: 10), "Show more with nothing left"); shot("8 the end")
    }

    // MARK: - The phone

    private func open(as p: Someone, _ more: String...) {
        app.terminate()
        app.launchArguments = ["-freshStart", "-onboarded", "YES", "-asked.sharePhotos", "YES", "-whatsnew.seen", "9", "-api", Self.api, "-localToken", p.token] + more
        app.launch()
    }
    private func feed(as p: Someone) {
        open(as: p, "-tab", "friends")
        find(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Everything from friends' OR label BEGINSWITH 'Everyone you follow'")).firstMatch).tapWhenReady()
        XCTAssertTrue(app.navigationBars.matching(NSPredicate(format: "identifier IN {'From your friends', 'People you follow'}")).firstMatch.waitForExistence(timeout: 10))
    }
    private func says(_ t: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", t)).firstMatch }
    @discardableResult private func find(_ e: XCUIElement) -> XCUIElement {
        for i in 0..<10 {
            if e.waitForExistence(timeout: i == 0 ? 10 : 1), e.isHittable, e.frame.maxY < app.frame.height * 0.9 { return e }
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(e.exists, "\(e) isn't on the page")
        return e
    }
    private func shot(_ name: String) {
        guard let o = ProcessInfo.processInfo.environment["LOOK_OUT"] else { return }
        try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(o)/safety-\(name.replacingOccurrences(of: " ", with: "-")).png"))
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
    private func friends(_ a: Someone, _ b: Someone) {
        XCTAssertTrue((200..<300).contains(raw("POST", "/friends/\(b.id)/request", a, [:]).0)); XCTAssertTrue((200..<300).contains(raw("POST", "/friends/\(a.id)/accept", b, [:]).0))
    }
    private func log(_ p: Someone, _ name: String, daysAgo: Int) {
        let when = Date.now.addingTimeInterval(-3600 - Double(daysAgo) * 86_400)
        let r = raw("PUT", "/visits/\(UUID().uuidString.lowercased())", p, [
            "place": ["key": name, "name": name, "lat": 1.28, "lng": 103.84, "city": "Singapore", "country": "SG", "experience": "restaurant", "applePlaceId": name],
            "visitDate": when.ISO8601Format(), "verdict": 4, "moment": "Dinner", "vibes": [String](), "answers": ["_day": when.formatted(.iso8601.year().month().day())], "withNames": [String]()])
        XCTAssertTrue((200..<300).contains(r.0), "\(r)")
    }
    /// What an earlier run left, so there's one of each button.
    private func clear(_ editor: Someone) {
        for r in list("/admin/kept", "kept", editor) where r["police"] as? Bool == true { _ = raw("POST", "/admin/kept/\(r["id"] ?? "")/release", editor, [:]) }
        for r in list("/admin/reports", "reports", editor) { _ = raw("POST", "/admin/reports/\(r["id"] ?? "")/dismiss", editor, [:]) }
    }
    private func list(_ path: String, _ key: String, _ p: Someone) -> [[String: Any]] { (raw("GET", path, p).1 as? [String: Any])?[key] as? [[String: Any]] ?? [] }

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
