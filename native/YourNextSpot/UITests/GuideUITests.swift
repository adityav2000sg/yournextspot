import XCTest

/// Your guide, on a Chili server running on this Mac. Never the real server.
final class GuideUITests: XCTestCase {
    private var app: XCUIApplication!
    private static let api = ProcessInfo.processInfo.environment["CHILI_API"] ?? "http://localhost:8099"
    private struct Someone { let id: String, token: String }
    private var me: Someone!, friend: Someone!
    private var keys: [String: String] = [:]
    private static let spots = [("Lyle's", "British", "Shoreditch", 51.5237, -0.0763, 5, "Brown crab"), ("Padella", "Italian", "Borough", 51.5055, -0.0910, 5, "Pici cacio e pepe"), ("Bao Soho", "Taiwanese", "Soho", 51.5131, -0.1343, 5, "Classic bao"),
        ("Barrafina", "Spanish", "Soho", 51.5123, -0.1310, 4, "Tortilla"), ("St. John", "British", "Smithfield", 51.5203, -0.1015, 4, "Bone marrow"), ("Dishoom Shoreditch", "Indian", "Shoreditch", 51.5245, -0.0770, 4, "Bacon naan roll"),
        ("Koya", "Japanese", "Soho", 51.5134, -0.1310, 3, "Udon"), ("Bad Meal", "British", "Mayfair", 51.5100, -0.1470, 1, "Soup")]

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard ["localhost", "127.0.0.1"].contains(URL(string: Self.api)?.host() ?? ""), raw("GET", "/config", nil).0 != 0 else { throw XCTSkip("No Chili server on this Mac") }
        let tag = String((0..<6).map { _ in "abcdefghijklmnopqrstuvwxyz".randomElement()! })
        me = signIn("Tess " + tag); friend = signIn("Remy " + tag)
        for (i, s) in Self.spots.enumerated() { log(s.0, s.1, s.2, s.3, s.4, s.5, s.6, days: i + 3) }
        log("Secret Dinner", "French", "Soho", 51.5120, -0.1330, 5, "Soufflé", days: 1, justMe: true)
        app = XCUIApplication()
    }

    /// Drafted, first five free, photos and notes off, shared, and nothing private anywhere on the page.
    func testFreeGuideFromTheDraftToTheLink() {
        open(); XCTAssertTrue(text("Tess's London").waitForExistence(timeout: 30)); sleep(1); shot("g1 the draft")
        XCTAssertEqual(app.switches.matching(NSPredicate(format: "value == '1'")).count, 0, "Something is on before being asked for")
        for no in ["Secret Dinner", "Bad Meal"] { XCTAssertFalse(guide.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", no)).firstMatch.exists, "\(no) is in the guide") }
        scrollTo(app.buttons["The other 2 come with Chili Pro"]); shot("g2 the rest is Pro")
        app.buttons["See what people will see"].tap()
        XCTAssertTrue(app.buttons["Share the link"].waitForExistence(timeout: 8)); sleep(2); shot("g3 the preview")
        for i in 0..<4 { app.swipeUp(); shot("g4 preview \(i)") }
        XCTAssertEqual(mine().count, 0, "It went out before Share was tapped")
        share()
        let g = mine()[0]; XCTAssertEqual((g["places"] as? [Any])?.count, 5); XCTAssertEqual(g["live"] as? Bool, true)
        let page = String(describing: openedBy(friend, g)); print("GUIDE", page.prefix(1500))
        for no in ["Secret", "Soufflé", "note about", "Bad Meal", "2026-"] { XCTAssertFalse(page.contains(no), "\(no) is on the page") }
        XCTAssertTrue(page.contains("Brown crab"))
    }
    /// Pro: every place, one's own photos and notes when switched on, a line rewritten, one taken out, stop sharing.
    func testProGuideEditedThenStopped() {
        open(["-pro", "-guidePhotos"]); XCTAssertTrue(text("Tess's London").waitForExistence(timeout: 30))
        sleep(4)
        app.switches.element(boundBy: 0).switches.firstMatch.tap(); app.switches.element(boundBy: 1).switches.firstMatch.tap(); sleep(1); shot("g5 both on")
        // On a small phone its notes push the row under the button at the bottom, which would take the tap.
        let padella = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Padella' AND label CONTAINS 'Order:'")).firstMatch, below = app.buttons["See what people will see"]
        for _ in 0..<4 where !padella.exists || padella.frame.maxY > below.frame.minY {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.7))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -110)), withVelocity: .slow, thenHoldForDuration: 0.2); sleep(1)
        }
        padella.tap()
        let line = app.descendants(matching: .any)["guideLine"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 8)); sleep(1); shot("g6 one place")
        line.tap(); line.typeText(" Go at five."); app.buttons["Save"].tap(); sleep(1)
        let bao = guide.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Bao Soho'")).firstMatch
        bao.tap(); app.buttons["Leave it out of the guide"].tap(); sleep(1); XCTAssertFalse(bao.exists)
        app.buttons["See what people will see"].tap(); XCTAssertTrue(app.buttons["Share the link"].waitForExistence(timeout: 8)); sleep(2); shot("g7 with photos")
        share()
        let g = mine()[0], ps = g["places"] as? [[String: Any]] ?? []
        XCTAssertEqual(ps.count, 6); XCTAssertFalse(ps.contains { $0["name"] as? String == "Bao Soho" })
        XCTAssertTrue((ps.first { $0["name"] as? String == "Padella" }?["note"] as? String ?? "").contains("Go at five."))
        XCTAssertFalse(String(describing: openedBy(friend, g)).contains("Secret"))
        back(); app.buttons["Guide options"].tap(); shot("g8 options"); app.buttons["Stop sharing"].firstMatch.tap(); sleep(1); app.buttons["Stop sharing"].firstMatch.tap(); sleep(3)
        XCTAssertEqual(raw("GET", path(g), friend).0, 404, "Still open after Stop sharing")
    }
    /// A visit deleted or turned to Just me leaves the open guide by itself.
    func testAPrivateVisitLeavesTheOpenGuide() {
        open(); app.buttons["See what people will see"].tap(); share()
        let g = mine()[0]; XCTAssertTrue(String(describing: openedBy(friend, g)).contains("Padella"))
        log("Padella", "Italian", "Borough", 51.5055, -0.0910, 5, "Pici cacio e pepe", days: 4, justMe: true)
        _ = raw("DELETE", "/visits/\(keys["Lyle's"]!)", me)
        app.terminate(); app.launch(); sleep(22)
        let now = String(describing: openedBy(friend, g)); XCTAssertFalse(now.contains("Padella"), "Still public"); XCTAssertFalse(now.contains("Lyle"), "Deleted and still public"); XCTAssertTrue(now.contains("Barrafina"))
    }
    /// A friend's guide on a map, kept in one tap, from both kinds of link.
    func testAFriendsGuideIsOpenedAndKept() {
        open(); app.buttons["See what people will see"].tap(); share()
        let g = mine()[0], owner = me!; app.terminate(); me = friend
        launch([]); sleep(6)
        app.open(URL(string: "yournextspot://guide/\(token(g))")!)
        XCTAssertTrue(app.buttons["Keep all 5"].waitForExistence(timeout: 25)); sleep(3); shot("g9 opened"); app.swipeUp(); shot("g10 opened, further")
        app.buttons["Keep all 5"].tap(); XCTAssertTrue(app.buttons["Open your new list"].waitForExistence(timeout: 8)); app.buttons["Open your new list"].tap(); sleep(3); shot("g11 kept")
        XCTAssertTrue(has("Barrafina"))
        me = owner; sleep(1); print("COUNTS", mine()[0]["opens"] ?? "-")
    }
    func testAGuideNobodySharesAnyMore() {
        me = friend; launch([]); sleep(6); app.open(URL(string: "yournextspot://guide/0123456789abcdef")!)
        XCTAssertTrue(text("This guide isn't shared any more.").waitForExistence(timeout: 25)); shot("g12 gone")
    }

    // MARK: Steps

    private func launch(_ more: [String]) {
        app.launchArguments = ["-api", Self.api, "-localToken", me.token, "-onboarded", "YES", "-whatsnew.seen", "1.3.6", "-pro.nudge", "<7b226f70656e696e6773223a312c22726174696e67223a66616c73657d>", "-asked.sharePhotos", "YES", "-asked.account", "YES"] + more + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
    }
    private func open(_ more: [String] = []) {
        launch(["-guide", "London"] + more)
        XCTAssertTrue(app.buttons["See what people will see"].waitForExistence(timeout: 40), "The guide never opened"); sleep(2)
    }
    private func share() {
        XCTAssertTrue(app.buttons["Share the link"].waitForExistence(timeout: 8)); app.buttons["Share the link"].tap()
        for _ in 0..<20 where mine().isEmpty { sleep(1) }
        sleep(3); shot("g13 the share sheet")
        XCTAssertEqual(mine().count, 1, "Nothing went out")
        let close = app.navigationBars["UIActivityContentView"].buttons["Close"]
        if close.exists { close.tap() } else { app.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.06)).tap() }
        sleep(1)
    }
    private func back() { app.navigationBars.buttons.firstMatch.tap(); sleep(1) }
    private func mine() -> [[String: Any]] { (raw("GET", "/my-guides", me).1 as? [String: Any])?["guides"] as? [[String: Any]] ?? [] }
    private func path(_ g: [String: Any]) -> String {
        let u = URL(string: g["url"] as? String ?? "")!; let p = u.pathComponents.filter { $0 != "/" }
        return p.first == "g" ? "/guides/open/\(p[1])" : "/guides/open/" + p.joined(separator: "/")
    }
    private func openedBy(_ p: Someone, _ g: [String: Any]) -> Any { let r = raw("GET", path(g), p); XCTAssertEqual(r.0, 200); return r.1 ?? "" }
    private func token(_ g: [String: Any]) -> String { (openedBy(friend, g) as? [String: Any])?["token"] as? String ?? "" }
    private func text(_ s: String) -> XCUIElement { app.staticTexts[s].firstMatch }
    /// The guide being edited. Home is behind it, with your own map and every place on it.
    private var guide: XCUIElement { app.collectionViews.containing(NSPredicate(format: "label BEGINSWITH 'Your notes'")).firstMatch }
    private func has(_ s: String) -> Bool { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch.exists }
    private func scrollTo(_ e: XCUIElement) { for _ in 0..<8 where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow) } }
    private func shot(_ name: String) {
        let s = app.screenshot(), a = XCTAttachment(screenshot: s); a.name = name; a.lifetime = .keepAlways; add(a)
        if let o = ProcessInfo.processInfo.environment["LOOK_OUT"] { try? s.pngRepresentation.write(to: URL(fileURLWithPath: "\(o)/\(name.replacingOccurrences(of: " ", with: "-")).png")) }
    }

    // MARK: People

    private func signIn(_ name: String) -> Someone {
        let d = raw("POST", "/auth/dev", nil, ["name": name]).1 as? [String: Any], u = d?["user"] as? [String: Any]
        return Someone(id: u?["id"] as? String ?? "", token: d?["token"] as? String ?? "")
    }
    private func log(_ name: String, _ cuisine: String, _ area: String, _ lat: Double, _ lng: Double, _ verdict: Int, _ dish: String, days: Int, justMe: Bool = false) {
        let when = Date.now.addingTimeInterval(-86_400 * Double(days)), id = "t-" + name.lowercased().replacingOccurrences(of: " ", with: "-")
        let key = keys[name] ?? UUID().uuidString.lowercased(); keys[name] = key
        var body: [String: Any] = ["place": ["key": id, "name": name, "experience": "restaurant", "cuisine": cuisine, "area": area, "city": "London", "country": "GB", "lat": lat, "lng": lng, "applePlaceId": id],
            "visitDate": when.ISO8601Format(), "verdict": verdict, "moment": "Dinner", "vibes": ["Date night"], "answers": ["_day": when.formatted(.iso8601.year().month().day()), "dishes": "[{\"name\":\"\(dish)\",\"qty\":1,\"star\":true}]"], "withNames": ["Sam"], "note": "My note about \(name)."]
        if justMe { body["justMe"] = true }
        let r = raw("PUT", "/visits/\(key)", me, body)
        XCTAssertTrue((200..<300).contains(r.0), "\(name): \(r)")
    }
    private func raw(_ method: String, _ path: String, _ p: Someone?, _ body: [String: Any]? = nil) -> (Int, Any?) {
        var r = URLRequest(url: URL(string: Self.api + "/api/native" + path)!, timeoutInterval: 10)
        r.cachePolicy = .reloadIgnoringLocalCacheData   // What the server says now, not a minute ago.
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
