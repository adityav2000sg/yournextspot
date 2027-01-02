import XCTest

/// A friend adding to your visit, the tab sent inside Chili, and places you both want to try: what each of two people sees.
/// One is this phone, the other acts through a Chili server on this Mac (CHILI_API), never the real one.
final class AddedAndSentUITests: ChatCase {
    private let largest = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    private func key() -> String { UUID().uuidString.lowercased() }

    private func log(_ p: Someone, _ key: String, verdict: Int = 4, joining: String? = nil) {
        var v: [String: Any] = ["place": Self.bar, "visitDate": Date.now.addingTimeInterval(-7200).ISO8601Format(), "verdict": verdict, "moment": "Dinner", "vibes": [String](), "answers": [String: String](), "withNames": [String]()]
        v["outingId"] = joining
        XCTAssertEqual(raw("PUT", "/visits/\(key)", p, v).0, 200)
    }
    /// Ana logs the bar with Ben on it, and a bill of 80 she paid if there's one. The shared visit's id.
    private func shared(_ ana: Someone, _ ben: Someone, bill: Bool = false) -> String {
        let k = key(); log(ana, k)
        var t: [String: Any] = ["friendIds": [ben.id], "guests": [String](), "takenOff": [String](), "namesOff": [String]()]
        if bill { t["bill"] = ["currency": "S$", "total": 80, "mode": "even", "parts": [["userId": ana.id], ["userId": ben.id]]] as [String: Any] }
        let o = (raw("PUT", "/outings/by-visit/\(k)", ana, t).1 as? [String: Any])?["outing"] as? [String: Any]
        let id = o?["id"] as? String ?? ""
        XCTAssertFalse(id.isEmpty)
        if bill { XCTAssertEqual(raw("PUT", "/outings/\(id)/payer", ana, ["who": "u:\(ana.id)"]).0, 200) }
        return id
    }
    /// Ben's phone, as 1.3.6 and later tell the server about it.
    private func phone(_ p: Someone, tab: Bool = true) {
        XCTAssertEqual(raw("PUT", "/me/push", p, ["token": String((0..<64).map { _ in "0123456789abcdef".randomElement()! }), "sandbox": true, "friends": true, "friendNews": true, "kinds": ["tab": tab]]).0, 200)
    }
    private func activity() { let heart = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Activity'")).firstMatch; ready(heart, 40); heart.tap() }
    private func row(_ words: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch }
    private func down(to e: XCUIElement, line: UInt = #line) {
        for _ in 0..<14 where !(e.waitForExistence(timeout: 2) && e.isHittable && e.frame.maxY < app.frame.height - 100) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(e.exists && e.isHittable, "Not on the page. \(buttons)", line: line); sleep(1)
    }
    private func id(_ i: String) -> XCUIElement { app.descendants(matching: .any)[i].firstMatch }

    /// Ben rates it: Ana finds it in Activity, without what he thought, and it opens her own visit with him on it.
    func testAFriendAddsToYourVisit() throws {
        let (ana, ben) = try two(), o = shared(ana, ben)
        open(ana); activity()
        XCTAssertTrue(app.navigationBars["Activity"].waitForExistence(timeout: 10)); sleep(3)
        XCTAssertFalse(row("added to your visit").exists, "He hasn't added anything")
        log(ben, key(), verdict: 1, joining: o)
        again(ana); activity()
        let r = row("\(ben.first) added to your visit to Duxton Cellar")
        ready(r); XCTAssertFalse(r.label.contains("Never again"), r.label); shot("added activity")
        r.tap()
        ready(app.buttons["Edit"].firstMatch, 25); shot("added visit")
        down(to: app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", ben.first)).firstMatch)
    }

    /// The alert itself, tapped on the Home Screen. Sent by scripts/alert-host.py, which ci-test.sh starts for this class.
    func testTheAlertOpensYourVisit() throws {
        let (ana, ben) = try two(), o = shared(ana, ben); log(ben, key(), joining: o)
        let ios = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        demo("-nudgeShow", "near")
        let allow = ios.buttons["Allow"]; if allow.waitForExistence(timeout: 60) { allow.tap() }
        app.terminate(); open(ana); ready(app.tabBars.buttons["Friends"], 40); sleep(6)
        XCUIDevice.shared.press(.home); sleep(2)
        let title = "\(ben.first) added to your visit to Duxton Cellar"
        let note = ios.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        var c = URLComponents(string: "http://127.0.0.1:8123/alert")!
        c.queryItems = ["title": title, "body": "Open the visit to see it.", "kind": "outing", "event": "added", "outingId": o].map { .init(name: $0, value: $1) }
        // A new simulator can take minutes to show its first one.
        let end = Date.now + 420
        while Date.now < end, !note.exists {
            let sent = expectation(description: "sent"); URLSession.shared.dataTask(with: c.url!) { _, _, e in XCTAssertNil(e, "scripts/alert-host.py isn't running"); sent.fulfill() }.resume(); wait(for: [sent], timeout: 30)
            _ = note.waitForExistence(timeout: 15)
        }
        XCTAssertTrue(note.exists, "The alert never came"); shot("added alert"); note.tap()
        ready(app.buttons["Edit"].firstMatch, 30); shot("added from alert")
        XCTAssertFalse(app.navigationBars["Added by a friend"].exists, "It opened the question, not her visit")
    }

    /// Ana sends Ben the tab: once, and the page says when. Ben finds it in Activity, and it opens his.
    func testTheTabIsSentInside() throws {
        let (ana, ben) = try two(), o = shared(ana, ben, bill: true); log(ben, key(), joining: o); phone(ben)
        open(ana); down(to: id("tab.row")); id("tab.row").tap()
        let him = row(ben.first); ready(him); him.tap()
        let send = app.buttons["tab.tell"].firstMatch
        ready(send); XCTAssertEqual(send.label, "Send \(ben.first) the tab"); shot("tab to send")
        XCTAssertFalse(app.buttons["tab.send"].exists, "And a link beside it"); send.tap()
        XCTAssertTrue(id("tab.sent").waitForExistence(timeout: 15), "It doesn't say it was sent. \(buttons)")
        XCTAssertEqual(id("tab.sent").label, "Sent today"); XCTAssertFalse(send.exists, "Can be sent again"); shot("tab sent")
        // Opened again, it still knows.
        again(ana); down(to: id("tab.row")); id("tab.row").tap(); ready(row(ben.first)); row(ben.first).tap()
        XCTAssertTrue(id("tab.sent").waitForExistence(timeout: 15), "Forgot it was sent")
        app.terminate()
        open(ben); activity()
        let r = row("\(ana.first) sent you the tab"); ready(r); shot("tab activity"); r.tap()
        XCTAssertTrue(app.navigationBars["The tab"].waitForExistence(timeout: 15) || says("You owe").waitForExistence(timeout: 5), "His tab didn't open. \(buttons)")
        ready(row(ana.first)); shot("tab his")
    }

    /// Ben turned these off: Ana has the link to send, as for somebody without Chili. And the switch is in Notifications.
    func testSwitchedOffItsTheLink() throws {
        let (ana, ben) = try two(), o = shared(ana, ben, bill: true); log(ben, key(), joining: o); phone(ben, tab: false)
        open(ana); down(to: id("tab.row")); id("tab.row").tap(); ready(row(ben.first)); row(ben.first).tap()
        XCTAssertTrue(app.buttons["tab.send"].firstMatch.waitForExistence(timeout: 15), "No link to send. \(buttons)")
        XCTAssertFalse(app.buttons["tab.tell"].exists)
        app.terminate()
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-asked.account", "YES", "-whatsnew.seen", "9", "-profile"] + extra; app.launch()
        let page = row("Notifications"); down(to: page); page.tap()
        let s = app.switches["The tab"].firstMatch
        for _ in 0..<8 where !s.exists { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(s.exists, "No switch for it"); shot("tab switch")
    }

    /// Ana's yes alone shows nobody anything. Once Ben says yes too, it's on both their phones.
    func testOnlyWhenBothSayYes() throws {
        let (ana, ben) = try two()
        for p in [ana, ben] { XCTAssertEqual(raw("PUT", "/lists/hit-list", p, ["name": "Hit list", "items": [["placeKey": "test-bar", "place": Self.bar]]]).0, 200) }
        func both(_ p: Someone) -> Int { ((raw("GET", "/friends/matches", p).1 as? [String: Any])?["bothWant"] as? [Any])?.count ?? -1 }
        open(ana); let yes = app.buttons["matches.yes"].firstMatch
        ready(yes, 40)
        XCTAssertTrue(says("your hit list and your own lists").exists, "It doesn't say what it looks at")
        XCTAssertTrue(says("only if you've both said yes").exists); shot("matches question")
        XCTAssertFalse(says("both want to try").exists && row("Make a plan").exists)
        yes.tap(); XCTAssertTrue(yes.waitForNonExistence(timeout: 10), "Still asking after a yes")
        until("her yes saved") { ((self.raw("GET", "/me", ana).1 as? [String: Any])?["user"] as? [String: Any])?["tellMatches"] as? Bool == true }
        XCTAssertEqual([both(ana), both(ben)], [0, 0], "Told before Ben answered")
        again(ana); sleep(8); XCTAssertFalse(yes.exists, "Asked twice"); XCTAssertFalse(row("Make a plan").exists)
        app.terminate()
        // Ben answers on his own phone.
        open(ben); ready(yes, 40); yes.tap(); XCTAssertTrue(yes.waitForNonExistence(timeout: 10))
        until("both told") { both(ana) == 1 && both(ben) == 1 }
        down(to: says("You and \(ana.first) both want to try")); shot("matches his"); app.terminate()
        open(ana); down(to: says("You and \(ben.first) both want to try")); shot("matches hers")
        // Taken back: gone for both.
        XCTAssertEqual(raw("PATCH", "/me", ben, ["tellMatches": false]).0, 200); XCTAssertEqual([both(ana), both(ben)], [0, 0])
    }

    /// The question and the tab's buttons in the largest text and the longest languages: nothing off the edge.
    func testItFits() {
        for (n, more) in [("largest", largest), ("pl", ["-AppleLanguages", "(pl)", "-AppleLocale", "pl"]), ("pt", ["-AppleLanguages", "(pt-BR)", "-AppleLocale", "pt-BR"])] {
            app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-asked.account", "YES", "-whatsnew.seen", "9", "-tab", "friends", "-askMatches"] + more + extra
            app.launch()
            let yes = app.buttons["matches.yes"].firstMatch; down(to: yes)
            for e in [yes, app.buttons["matches.no"].firstMatch] { XCTAssertGreaterThanOrEqual(e.frame.minX, 16, n); XCTAssertLessThanOrEqual(e.frame.maxX, app.frame.maxX - 16, n) }
            shot("question \(n)")
            down(to: id("tab.row")); id("tab.row").tap(); let p = row("Priya"); ready(p); p.tap()
            let send = app.buttons["tab.tell"].firstMatch; down(to: send)
            XCTAssertLessThanOrEqual(send.frame.maxX, app.frame.maxX - 12, n); shot("tab \(n)"); send.tap()
            XCTAssertTrue(id("tab.sent").waitForExistence(timeout: 6), n); app.terminate()
        }
    }
}
