import XCTest

/// Usernames, start to finish: picking one says taken as you type, a set one only changes when you ask and an editor says
/// yes, and nobody edits a friend code. Runs against a Chili server on this Mac, never the real one: with nothing answering
/// at localhost:8099 (or TEST_RUNNER_CHILI_API) they're skipped. Every run makes its own Ana and Ben.
///
/// The editor is the account /auth/dev makes for the name "Chilieditor", so start that server with
/// ADMIN_EMAILS=apple-dev-chilieditor@users.chili.invalid. Without it the editor's test is skipped.
final class UsernameUITests: XCTestCase {
    private var app: XCUIApplication!
    private var ana: Someone!, ben: Someone!
    /// Digits, so no made-up name ever trips the word filter.
    private let tag = "t" + String(Int.random(in: 1_000_000...9_999_999))
    private static let api = ProcessInfo.processInfo.environment["CHILI_API"] ?? "http://localhost:8099"
    private static let taken = "That one's taken. Try another.", free = "Nobody has this one yet."

    struct Someone { let id: String, name: String, token: String }

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard ["localhost", "127.0.0.1"].contains(URL(string: Self.api)?.host() ?? ""), raw("GET", "/config", nil).0 != 0 else { throw XCTSkip("No Chili server on this Mac") }
        ana = signIn("Ana " + tag); ben = signIn("Ben " + tag)
        set(tag + "ana", for: ana)
    }

    // MARK: Picking one

    func testPickingSaysTakenAsYouType() {
        open(as: ben, "-profile")
        friendCodeIsOnlyShown(for: ben)
        find(row("Set your username")).tapWhenReady()
        type(tag + "ana", into: app.textFields["username"])
        says(Self.taken)                                                    // nothing tapped
        XCTAssertFalse(goOn.isEnabled, "Continue takes a taken name")
        shot("1 picking, taken")
        type(tag + "ben", into: app.textFields["username"])
        says(Self.free)
        XCTAssertTrue(goOn.isEnabled)
        shot("2 picking, free")
        goOn.tapWhenReady()
        XCTAssertTrue(app.buttons["Confirm"].waitForExistence(timeout: 10))
        XCTAssertFalse(me(ben)["usernameLocked"] as? Bool ?? true, "Set before the confirm")
        shot("3 confirm")
        app.buttons["Confirm"].tapWhenReady()
        until("Ben's username") { self.me(self.ben)["username"] as? String == self.tag + "ben" }
        XCTAssertEqual(me(ben)["usernameLocked"] as? Bool, true)
        XCTAssertTrue(app.staticTexts["@\(tag)ben"].waitForExistence(timeout: 10))
        shot("4 profile, set")
    }

    /// The same words on the last step of setup.
    func testSetupSaysTakenAsYouType() {
        app = XCUIApplication()
        app.launchArguments = ["-freshStart", "-localSignIn", "Cleo " + tag, "-api", Self.api, "-whatsnew.seen", "9"] + extra
        app.launch()
        let start = app.buttons["Log my first place"], skip = app.buttons["Skip for now"]
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        for _ in 0..<8 where !skip.exists { if start.exists { start.tap() }; _ = skip.waitForExistence(timeout: 2) }
        skip.tapWhenReady()
        app.buttons["Continue with Google"].tapWhenReady(15)
        XCTAssertTrue(app.staticTexts["This is you on Chili."].waitForExistence(timeout: 12))
        let keep = app.buttons["keepUsername"]
        type(tag + "ana", into: app.textFields["username"])
        says(Self.taken)
        XCTAssertFalse(keep.isEnabled, "Setup keeps a taken name")
        shot("5 setup, taken")
        type(tag + "cleo", into: app.textFields["username"])
        says(Self.free)
        XCTAssertTrue(keep.isEnabled)
        shot("6 setup, free")
    }

    // MARK: Asking for another

    func testASetOneOnlyChangesByAsking() {
        set(tag + "ben", for: ben)
        askPage(as: ben)
        XCTAssertFalse(app.textFields["username"].exists, "A set username can be typed over")
        XCTAssertFalse(goOn.exists)
        XCTAssertFalse(app.buttons["@\(tag)ben"].exists); XCTAssertFalse(app.textFields["@\(tag)ben"].exists)
        shot("7 set")
        type(tag + "ana", into: app.textFields["newUsername"])
        says(Self.taken)
        XCTAssertFalse(app.buttons["askUsername"].isEnabled, "Asks for a taken name")
        shot("8 asking, taken")
        ask(for: tag + "benny", because: "I go by Benny")
        let asked = app.staticTexts["You asked for @\(tag)benny. We'll get back to you."]
        XCTAssertTrue(asked.waitForExistence(timeout: 10))
        shot("9 asked")
        XCTAssertEqual(me(ben)["username"] as? String, tag + "ben", "It changed without a yes")
        XCTAssertEqual(me(ben)["usernameLocked"] as? Bool, true)
        askPage(as: ben)
        XCTAssertTrue(asked.waitForExistence(timeout: 10), "Forgotten after opening again")
        shot("10 asked, opened again")
    }

    // MARK: The editor

    func testTheEditorSaysYesAndNo() throws {
        let editor = signIn("Chilieditor")
        guard me(editor)["admin"] as? Bool == true else { throw XCTSkip("Start the server with ADMIN_EMAILS=apple-dev-chilieditor@users.chili.invalid") }
        // Whatever an earlier run left open, so there's one row and one of each button.
        for r in requests(editor) { if let id = r["id"] as? String { XCTAssertEqual(raw("POST", "/admin/username-requests/\(id)/decline", editor, [:]).0, 200) } }
        let old = tag + "ben", new = tag + "benny", other = tag + "benno"
        set(old, for: ben)
        let code = me(ben)["inviteCode"] as? String
        askPage(as: ben)
        ask(for: new, because: "I go by Benny")
        XCTAssertTrue(app.staticTexts["You asked for @\(new). We'll get back to you."].waitForExistence(timeout: 10))

        // Yes.
        reports(as: editor)
        let first = app.staticTexts["@\(old) to @\(new)"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["\u{201C}I go by Benny\u{201D}"].exists)
        shot("11 reports")
        app.buttons["Change it"].firstMatch.tapWhenReady()
        XCTAssertTrue(app.staticTexts["Make @\(old) @\(new)?"].waitForExistence(timeout: 6))
        shot("12 sure")
        XCTAssertEqual(me(ben)["username"] as? String, old, "Changed before the confirm")
        app.buttons.matching(NSPredicate(format: "label == 'Change it'")).allElementsBoundByIndex.last { $0.isHittable }!.tapWhenReady()
        XCTAssertTrue(first.waitForNonExistence(timeout: 12), "The row stayed")
        XCTAssertEqual(me(ben)["username"] as? String, new)
        XCTAssertEqual(me(ben)["usernameLocked"] as? Bool, true)

        // His old name is nobody else's.
        askPage(as: ana)
        type(old, into: app.textFields["newUsername"])
        says(Self.taken)

        // The friend code didn't move, and is still only for showing.
        open(as: ben, "-profile")
        XCTAssertTrue(app.staticTexts["@" + new].waitForExistence(timeout: 12))
        XCTAssertEqual(me(ben)["inviteCode"] as? String, code)
        friendCodeIsOnlyShown(for: ben)
        shot("13 profile, renamed")

        // No.
        askPage(as: ben)
        ask(for: other)
        XCTAssertTrue(app.staticTexts["You asked for @\(other). We'll get back to you."].waitForExistence(timeout: 10))
        reports(as: editor)
        let second = app.staticTexts["@\(new) to @\(other)"]
        XCTAssertTrue(second.waitForExistence(timeout: 10))
        app.buttons["Say no"].firstMatch.tapWhenReady()
        XCTAssertTrue(second.waitForNonExistence(timeout: 12), "The row stayed")
        askPage(as: ben)
        XCTAssertTrue(app.staticTexts["We couldn't change it to @\(other)."].waitForExistence(timeout: 10))
        shot("14 said no")
        XCTAssertEqual(me(ben)["username"] as? String, new); XCTAssertEqual(me(ben)["usernameLocked"] as? Bool, true)
    }

    // MARK: - The phone

    private var extra: [String] { (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init) }
    /// The page's own, not the keyboard's Continue.
    private var goOn: XCUIElement { app.buttons["pickUsername"] }

    private func open(as p: Someone, _ more: String...) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-freshStart", "-onboarded", "YES", "-asked.sharePhotos", "YES", "-asked.account", "YES", "-whatsnew.seen", "9", "-api", Self.api, "-localToken", p.token] + more + extra
        app.launch()
    }

    /// Profile, then the pencil on your username.
    private func askPage(as p: Someone) {
        open(as: p, "-profile")
        find(app.buttons["Ask for a different username"]).tapWhenReady()
        XCTAssertTrue(app.staticTexts["Need a different one?"].waitForExistence(timeout: 10))
    }

    private func reports(as editor: Someone) {
        open(as: editor, "-profile")
        find(row("Reports")).tapWhenReady()
        XCTAssertTrue(app.staticTexts["Username changes"].waitForExistence(timeout: 12), "Nothing to answer")
    }

    private func ask(for name: String, because why: String? = nil) {
        type(name, into: app.textFields["newUsername"])
        says(Self.free)
        if let why {
            let f = app.descendants(matching: .any).matching(identifier: "whyUsername").firstMatch
            find(f).tapWhenReady(); f.typeText(why + "\n")   // Return closes the keyboard, off the button
        }
        let send = app.buttons["askUsername"]
        XCTAssertTrue(find(send).isEnabled)
        send.tapWhenReady()
    }

    /// The code, a copy and a share. Nothing opens from it, and the only thing to type on the page is your own name.
    private func friendCodeIsOnlyShown(for p: Someone) {
        let code = me(p)["inviteCode"] as? String ?? "none"
        XCTAssertTrue(app.staticTexts[code].waitForExistence(timeout: 12), "\(code) isn't on the profile")
        XCTAssertTrue(app.buttons["Copy your friend code"].exists); XCTAssertTrue(app.buttons["Share your invite"].exists)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", code)).count, 0, "The code opens something")
        XCTAssertEqual(app.textFields.count, 1, "More than your name can be typed here")
    }

    private func row(_ title: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch }

    private func says(_ line: String) { XCTAssertTrue(app.staticTexts[line].waitForExistence(timeout: 10), "Never said: \(line)") }

    private func type(_ s: String, into f: XCUIElement) {
        XCTAssertTrue(f.waitForExistence(timeout: 10))
        f.tapWhenReady()
        f.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 24) + s)
        until("\(s) typed") { f.value as? String == s }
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

    /// Picked and confirmed, as their own app would.
    private func set(_ username: String, for p: Someone) {
        let r = raw("PATCH", "/me", p, ["username": username, "confirmUsername": true])
        XCTAssertEqual(r.0, 200, "\(r.1 ?? "")")
    }

    private func me(_ p: Someone) -> [String: Any] { (raw("GET", "/me", p).1 as? [String: Any])?["user"] as? [String: Any] ?? [:] }
    private func requests(_ editor: Someone) -> [[String: Any]] { (raw("GET", "/admin/username-requests", editor).1 as? [String: Any])?["requests"] as? [[String: Any]] ?? [] }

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
