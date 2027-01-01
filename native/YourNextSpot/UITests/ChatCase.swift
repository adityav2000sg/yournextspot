import XCTest

/// What every chat test needs: the demo, or two and three people on a Chili server running on this Mac. Never the real server.
/// (scripts/ci-plan.py reads "CHILI_API" in a test's own file to know that it wants that server.)
class ChatCase: XCTestCase {
    var app: XCUIApplication!
    static let api = ProcessInfo.processInfo.environment["CHILI_API"] ?? "http://localhost:8099"
    struct Someone { let id: String, name: String, token: String; var first: String { name.components(separatedBy: " ")[0] } }
    static let bar: [String: Any] = ["key": "test-bar", "name": "Duxton Cellar", "experience": "bar", "cuisine": "Bar", "area": "Duxton",
                                             "city": "Singapore", "country": "SG", "lat": 1.2790, "lng": 103.8430, "applePlaceId": "test-bar"]

    override func setUp() { continueAfterFailure = false; app = XCUIApplication() }

    // MARK: Hands

    /// The App Store account's country, which a simulator doesn't have.
    func there(_ args: [String]) -> [String] { args.contains("-store") ? args : args + ["-store", "SGP"] }

    var extra: [String] { (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init) }
    func demo(_ args: String...) {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-asked.account", "YES", "-whatsnew.seen", "9", "-tab", "friends"] + args + extra
        app.launch()
    }
    func open(_ p: Someone, _ args: String...) { open(p, args: args) }
    func open(_ p: Someone, args: [String]) {
        app.launchArguments = ["-freshStart", "-onboarded", "YES", "-asked.sharePhotos", "YES", "-asked.account", "YES", "-whatsnew.seen", "9", "-api", Self.api, "-localToken", p.token, "-tab", "friends"] + there(args) + extra
        app.launch()
    }
    /// Closed and opened again, still signed in, with everything it had.
    func again(_ p: Someone, _ args: String...) {
        app.terminate()
        app.launchArguments = ["-onboarded", "YES", "-asked.sharePhotos", "YES", "-asked.account", "YES", "-whatsnew.seen", "9", "-api", Self.api] + there(args) + ["-tab", "friends"] + extra   // the first -tab counts
        app.launch()
    }
    /// Ben has sent Ana a place, so the two can talk.
    func started() throws -> (Someone, Someone) {
        let (ana, ben) = try two()
        XCTAssertLessThan(raw("POST", "/chats/with/\(ana.id)/places", ben, ["id": UUID().uuidString.lowercased(), "placeKey": "test-bar", "place": Self.bar, "want": true]).0, 300)
        return (ana, ben)
    }
    func lines(_ p: Someone, _ with: Someone) -> [String] { messages(p, with).filter { $0["kind"] as? String == "text" }.compactMap { $0["text"] as? String } }
    func says(_ t: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", t)).firstMatch }
    func ready(_ e: XCUIElement, _ t: TimeInterval = 20, line: UInt = #line) {
        XCTAssertTrue(e.waitForExistence(timeout: t), "\(e) never came", line: line)
        let x = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: e)
        XCTAssertEqual(XCTWaiter().wait(for: [x], timeout: 8), .completed, "\(e) can't be tapped. At \(e.frame). On screen: \(app.descendants(matching: .any).allElementsBoundByIndex.prefix(300).map(\.label).filter { !$0.isEmpty }.prefix(60).joined(separator: " | "))", line: line)
        sleep(1)
    }
    func swipeRight(_ e: XCUIElement) {
        let from = e.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        from.press(forDuration: 0.02, thenDragTo: from.withOffset(CGVector(dx: 140, dy: 0)))
    }
    func write(_ t: String) {
        let box = app.descendants(matching: .any)["chat.box"].firstMatch
        ready(box); focus(box); box.typeText(t); app.buttons["Send"].tap()
    }
    /// A tap that came while the page was still moving opens no keyboard, so it's tapped again until there is one.
    func focus(_ box: XCUIElement) {
        for _ in 0..<4 { box.tap(); if app.keyboards.firstMatch.waitForExistence(timeout: 3) { return } }
        XCTFail("No keyboard")
    }
    func until(_ what: String, _ t: TimeInterval = 20, line: UInt = #line, _ ok: () -> Bool) {
        let end = Date.now + t
        while Date.now < end { if ok() { return }; usleep(400_000) }
        XCTFail("Waited \(Int(t)) seconds for \(what). \(buttons)", line: line)
    }
    /// What can be tapped and where, for when a test fails: the demo's or made-up people's words, never a real person's.
    var buttons: String {
        app.buttons.allElementsBoundByIndex.suffix(24).filter(\.exists).map { e in
            let f = e.frame.integral
            return "[\(e.label.prefix(30))|\((e.value as? String ?? "").prefix(30))|\(e.identifier)|\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height)) \(e.isHittable ? "ok" : "no")]"
        }.joined(separator: " ")
    }
    /// Drags the chat, without a flick, until this is clear of the bar above and the box below.
    func bring(_ e: XCUIElement, line: UInt = #line) {
        XCTAssertTrue(e.waitForExistence(timeout: 20), "\(e) never came", line: line)
        let h = app.windows.firstMatch.frame.height, mid = h * 0.42
        for _ in 0..<8 {
            let off = mid - e.frame.midY
            if abs(off) < h * 0.15 { break }
            let step = max(-h * 0.3, min(h * 0.3, off))
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.45))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: step)), withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        sleep(1)
        XCTAssertTrue(e.isHittable, "Can't be tapped. \(buttons)", line: line)
    }
    func shot(_ name: String) {
        guard let out = ProcessInfo.processInfo.environment["LOG_OUT"] else { return }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }

    /// Two friends whose Chili both know chats.
    func two() throws -> (Someone, Someone) {
        guard ["localhost", "127.0.0.1"].contains(URL(string: Self.api)?.host() ?? ""), raw("GET", "/config", nil).0 != 0 else { throw XCTSkip("No Chili server on this Mac") }
        let a = signIn("Ana"), b = signIn("Ben")
        _ = raw("POST", "/friends/\(b.id)/request", a, [:]); _ = raw("POST", "/friends/\(a.id)/accept", b, [:])
        for p in [a, b] { XCTAssertEqual(raw("GET", "/chats", p).0, 200) }
        return (a, b)
    }
    func signIn(_ first: String) -> Someone {
        let name = first + " " + String((0..<6).map { _ in "abcdefghijklmnopqrstuvwxyz".randomElement()! }).capitalized
        let d = raw("POST", "/auth/dev", nil, ["name": name]).1 as? [String: Any]
        return Someone(id: (d?["user"] as? [String: Any])?["id"] as? String ?? "", name: name, token: d?["token"] as? String ?? "")
    }
    func chat(_ p: Someone, _ with: Someone, _ key: String) -> [[String: Any]] {
        ((raw("GET", "/chats/with/\(with.id)", p).1 as? [String: Any])?[key] as? [[String: Any]]) ?? []
    }
    func messages(_ p: Someone, _ with: Someone) -> [[String: Any]] { chat(p, with, "messages") }
    func places(_ p: Someone, _ with: Someone) -> [[String: Any]] { chat(p, with, "places") }
    func raw(_ method: String, _ path: String, _ p: Someone?, _ body: [String: Any]? = nil) -> (Int, Any?) {
        var r = URLRequest(url: URL(string: Self.api + "/api/native" + path)!, timeoutInterval: 10)
        r.httpMethod = method
        if let p {
            r.setValue("Bearer " + p.token, forHTTPHeaderField: "Authorization")
            // As their phones would say it: somewhere chats are open.
            r.setValue("SGP", forHTTPHeaderField: "X-Store-Country"); r.setValue("Asia/Singapore", forHTTPHeaderField: "X-Time-Zone")
        }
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
