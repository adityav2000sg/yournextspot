import XCTest

/// The end of setup, signed in on a Chili server running on this Mac (never the real one): the username step, who doesn't
/// get it, and where a friend's link leaves you afterwards. Skipped when nothing answers at localhost:8099.
final class WelcomeUITests: XCTestCase {
    private var app: XCUIApplication!
    private var ana: Someone!
    private static let api = ProcessInfo.processInfo.environment["CHILI_API"] ?? "http://localhost:8099"
    struct Someone { let id: String, name: String, token: String, invite: URLComponents? }

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard ["localhost", "127.0.0.1"].contains(URL(string: Self.api)?.host() ?? ""), raw("GET", "/config", nil).0 != 0 else { throw XCTSkip("No Chili server on this Mac") }
        ana = signIn("Ana " + letters())
        app = XCUIApplication()
    }

    // MARK: The step itself

    func testTheSuggestedNameIsOneTap() {
        let last = letters()
        toTheEnd("Maya " + last)
        XCTAssertTrue(app.staticTexts["Your username"].waitForExistence(timeout: 12))
        until("a suggestion") { self.typed == "maya" + last.lowercased() }
        XCTAssertTrue(app.staticTexts["Nobody else has it."].waitForExistence(timeout: 8))
        XCTAssertEqual(keep.label, "Use @maya" + last.lowercased())
        XCTAssertFalse(app.keyboards.firstMatch.exists, "The keyboard's up with nothing to type")
        shot("1 suggested")
        keep.tap()
        home()
        let me = account("Maya " + last)
        XCTAssertEqual(me["username"] as? String, "maya" + last.lowercased()); XCTAssertEqual(me["usernameLocked"] as? Bool, true)
        again(); home()
    }

    func testATakenOneSaysSo() {
        let taken = "ana" + letters().lowercased()
        XCTAssertEqual(raw("PATCH", "/me", ana, ["username": taken, "confirmUsername": true]).0, 200)
        let last = letters()
        toTheEnd("Leo " + last)
        until("a suggestion") { !self.typed.isEmpty }
        type(taken)
        XCTAssertTrue(app.staticTexts["That one's taken. Try another."].waitForExistence(timeout: 8))
        XCTAssertFalse(keep.isEnabled)
        shot("2 taken")
        type("a")
        XCTAssertTrue(app.staticTexts["3 to 20 letters, numbers, dots or underscores."].waitForExistence(timeout: 4))
        XCTAssertFalse(keep.isEnabled)
        // The longest there is, with the keyboard up: whole, and the button in reach.
        let long = String(("leo.the.hungry." + letters().lowercased()).prefix(20))
        type(long)
        XCTAssertTrue(app.staticTexts["Nobody else has it."].waitForExistence(timeout: 8))
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        XCTAssertLessThanOrEqual(keep.frame.maxY, app.keyboards.firstMatch.frame.minY, "The keyboard covers the button")
        XCTAssertEqual(keep.label, "Use @" + long)
        shot("3 the longest, keyboard up")
        keep.tap()
        home()
        XCTAssertEqual(account("Leo " + last)["username"] as? String, long)
    }

    /// No name to make one from: an empty field, ready to type in.
    func testNothingToSuggest() {
        func sign() -> String { String(UnicodeScalar(UInt32.random(in: 0x4E00...0x9FA0))!) }
        toTheEnd("李" + sign() + sign())
        XCTAssertTrue(app.staticTexts["Your username"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(keep.label, "Continue"); XCTAssertFalse(keep.isEnabled)
        shot("4 nothing to suggest")
        app.typeText("li" + letters().lowercased())
        XCTAssertTrue(app.staticTexts["Nobody else has it."].waitForExistence(timeout: 8))
        keep.tap()
        home()
    }

    func testLater() {
        let name = "Noor " + letters()
        toTheEnd(name)
        XCTAssertTrue(app.staticTexts["Your username"].waitForExistence(timeout: 12))
        app.buttons["later"].tap()
        home()
        XCTAssertNil(account(name)["username"] as? String)
        again(); home()
    }

    /// Closed on the step: setup was finished, so it's Home, once and for all.
    func testQuittingHereDoesNotRepeatSetup() {
        toTheEnd("Omar " + letters())
        XCTAssertTrue(app.staticTexts["Your username"].waitForExistence(timeout: 12))
        app.terminate()
        again(); home()
    }

    // MARK: Who isn't asked, and who's asked about the one they have

    func testAnAccountWithSpotsGoesStraightIn() {
        let name = "Vera " + letters(), v = signIn(name)
        log(v)
        toTheEnd(name)
        home()
    }

    func testAnUnfinishedNameIsOffered() {
        let name = "Kit " + letters(), k = signIn(name), old = "kit" + letters().lowercased()
        log(k)
        XCTAssertEqual(raw("PATCH", "/me", k, ["username": old]).0, 200)
        toTheEnd(name)
        until("the one they had") { self.typed == old }
        XCTAssertTrue(app.staticTexts["This one's already yours."].waitForExistence(timeout: 8))
        shot("5 unfinished from 1.3.5")
        keep.tap()
        home()
        XCTAssertEqual(account(name)["usernameLocked"] as? Bool, true)
    }

    // MARK: Sharing the places you named

    /// Three places named, a username kept, then the share: opened, closed, and on to Home. Skipping works as well.
    func testSharingThePlacesYouNamed() {
        toSharing("Nia " + letters())
        XCTAssertTrue(app.descendants(matching: .any)["sharedPlace"].firstMatch.label.contains("Dishoom"), "The places aren't in what they get")
        for id in ["shareOther", "findFriends", "shareDone"] { XCTAssertTrue(app.buttons[id].isHittable, "\(id) is off the screen") }
        shot("12 share your places")
        app.buttons["shareOther"].tap()
        let sheet = app.otherElements["ActivityListView"].firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 20), "No share sheet")
        shot("13 the share sheet")
        for _ in 0..<4 where sheet.exists {
            let x = app.buttons["header.closeButton"].firstMatch
            if x.exists { x.tap() } else { app.swipeDown(velocity: .fast) }
            sleep(1)
        }
        ready(app.buttons["shareDone"])
        home()
        again(); home()
    }

    func testSkippingTheShare() {
        toSharing("Noa " + letters())
        app.buttons["shareDone"].tap()
        home()
    }

    /// Setup from "Keep it", with three places already named.
    private func toSharing(_ name: String) {
        app.launchArguments = ["-freshStart", "-localSignIn", name, "-step", "save", "-threeNamed"] + arguments
        app.launch()
        ready(app.buttons["Continue with Google"], 20)
        keepAndGoOn()
        XCTAssertTrue(app.staticTexts["Add the people you eat with"].waitForExistence(timeout: 12), "Never asked to share")
    }

    // MARK: Links end up where they promised

    func testAFriendsLink() {
        let name = "Femi " + letters()
        toTheEnd(name, link: Self.inApp(ana.invite), start: "Join Ana")
        // Friends from the moment you're signed in: Ana sees them while they're still picking a username.
        until("friends with Ana before setup is over") { ((self.raw("GET", "/friends", self.ana).1 as? [String: Any])?["friends"] as? [[String: Any]])?.contains { $0["name"] as? String == name } == true }
        XCTAssertTrue(keep.waitForExistence(timeout: 15), "Setup was over already")
        keepAndGoOn()
        // Made friends by the button that said so, with nothing more to answer.
        until("friends with Ana") { ((self.raw("GET", "/friends", self.signIn(name)).1 as? [String: Any])?["friends"] as? [[String: Any]])?.count == 1 }
        XCTAssertTrue(app.staticTexts[ana.name].firstMatch.waitForExistence(timeout: 12), "Joined Ana and she's nowhere to be seen")
        sleep(1); shot("6 after a friend's link")
    }

    /// She has a place she'd go back to: it comes right after the username, can be saved, and then it's the map.
    func testAFriendsPlacesComeWithHerLink() {
        log(ana)
        let name = "Tess " + letters()
        toTheEnd(name, link: Self.inApp(ana.invite), start: "Join Ana")
        keepAndGoOn()
        XCTAssertTrue(app.buttons["met.0"].waitForExistence(timeout: 20), "Ana's places never came")
        XCTAssertTrue(app.staticTexts["You and Ana are friends now."].exists); shot("6b her places")
        app.buttons["met.0"].tap(); sleep(1)
        XCTAssertTrue(app.buttons["met.0"].isSelected, "It didn't save"); shot("6c one saved")
        ready(app.buttons["met.done"]); home()
    }

    /// Copied from Messages before the install.
    func testAPastedLink() throws {
        UIPasteboard.general.string = "Join me on Chili " + (ana.invite?.url?.absoluteString ?? "")
        let name = "Pia " + letters()
        app.launchArguments = ["-freshStart", "-localSignIn", name] + arguments
        app.launch()
        XCTAssertTrue(app.buttons["Add my first place"].waitForExistence(timeout: 15)); sleep(3)
        shot("10 a link on the clipboard")
        let paste = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Paste' OR label == 'Use my invite'")).firstMatch
        guard paste.exists else { throw XCTSkip("The clipboard didn't carry over to the app") }
        paste.tap()
        begin("Join Ana"); ready(app.buttons["Continue with Google"], 15)
        keepAndGoOn()
        sleep(3); shot("11 after a pasted link")
    }

    // MARK: The first days

    /// "Send me your username." "Send me your code." Both in one place on your profile, copied with a tap, and either finds you.
    func testMyNameAndCodeAreEasyToFind() {
        let last = letters(), name = "Maya " + last, mine = "maya" + last.lowercased()
        toTheEnd(name); keepAndGoOn(); home()
        app.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["@" + mine].waitForExistence(timeout: 8), "No username on the profile")
        XCTAssertTrue(app.buttons["Copy your username"].isHittable); XCTAssertTrue(app.buttons["Copy your friend code"].isHittable)
        app.buttons["Copy your username"].tap()
        XCTAssertTrue(app.buttons["Copied"].waitForExistence(timeout: 4))
        shot("12 my name and code")
        let found = ((raw("GET", "/people/search?q=" + mine, ana).1 as? [String: Any])?["people"] as? [[String: Any]])?.first
        XCTAssertEqual(found?["name"] as? String, name)
    }

    /// Someone's username, then someone's code, each also typed where the other goes.
    func testAddingByNameAndByCode() {
        let theirs = "ana" + letters().lowercased()
        XCTAssertEqual(raw("PATCH", "/me", ana, ["username": theirs, "confirmUsername": true]).0, 200)
        let bo = signIn("Bo " + letters()), code = bo.invite?.path.components(separatedBy: "/").last ?? ""
        toTheEnd("Zoe " + letters()); keepAndGoOn(); home()
        app.tabBars.buttons["Friends"].tap()
        sleep(2); shot("13 friends, nobody yet")
        ready(app.buttons["Add friends"].firstMatch)
        sleep(1); shot("14 add friends")
        // The username, typed into Enter a code.
        reach(app.buttons["Enter a code"]).tap()
        app.alerts.textFields.firstMatch.typeText("@" + theirs)
        shot("15 enter a code"); app.alerts.buttons["Send request"].tap()
        XCTAssertTrue(app.staticTexts["@" + theirs].waitForExistence(timeout: 10), "Ana isn't found")
        shot("16 found by username")
        ready(app.buttons["Add " + ana.name])
        XCTAssertTrue(app.buttons["Requested"].waitForExistence(timeout: 10))
        // The code, typed into the search.
        ready(app.buttons["Clear"])
        app.textFields.firstMatch.tap(); app.typeText(code)
        XCTAssertTrue(app.staticTexts["Nobody has that username. If it's their friend code, clear this and tap Enter a code."].waitForExistence(timeout: 10))
        shot("17 a code in the search")
        app.buttons["Clear"].tap()
        if app.keyboards.firstMatch.exists { app.swipeDown() }
        reach(app.buttons["Enter a code"]).tap()
        app.alerts.textFields.firstMatch.typeText(code); app.alerts.buttons["Send request"].tap()
        until("Bo asked") { ((self.raw("GET", "/friends", bo).1 as? [String: Any])?["incoming"] as? [[String: Any]])?.count == 1 }
        sleep(1); shot("18 asked by code")
    }

    /// Later on the last screen, then Friends: where do I sign in?
    func testLaterThenFriends() {
        app.launchArguments = ["-freshStart", "-localSignIn", "Ria " + letters()] + arguments
        app.launch()
        begin("Add my first place"); ready(app.buttons["later"], 15)
        home(); sleep(4); shot("19 home, not signed in")
        app.tabBars.buttons["Friends"].tap(); sleep(1); shot("20 friends, not signed in")
        ready(app.buttons["Sign in"]); sleep(1); shot("21 where sign in leads")
        ready(app.buttons["Continue with Google"]); sleep(4); shot("22 just signed in")
        app.buttons["Close"].firstMatch.tap(); sleep(2); shot("23 friends, signed in")
    }

    /// Nobody named, then a first place from Home.
    func testAFirstPlace() {
        toTheEnd("Tom " + letters()); keepAndGoOn(); home()
        sleep(2); shot("24 an empty Home")
        // The same two buttons as on every other day, and both in reach.
        for name in ["Log it", "Find a spot"] {
            let b = app.buttons[name].firstMatch
            XCTAssertTrue(b.waitForExistence(timeout: 8), "No \(name) on an empty Home")
            XCTAssertLessThan(b.frame.maxY, app.tabBars.firstMatch.frame.minY, "\(name) is behind the tab bar")
        }
        app.buttons["Search and add"].firstMatch.tap(); sleep(2); shot("25 the search")
        app.textFields.firstMatch.tap(); app.typeText("Arabica"); sleep(5); shot("26 looking for it")
        // No location and nothing logged: the city this Mac's clock is in comes first.
        let first = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'In ' OR label == 'Near you'")).firstMatch
        if TimeZone.current.identifier == "Asia/Dubai" { XCTAssertTrue(["In Dubai", "Near you"].contains(first.label), "\(first.label) comes first") }
    }

    func testSignOutAndBackIn() {
        let name = "Uma " + letters()
        log(signIn(name))
        toTheEnd(name)
        // An account whose username was never chosen is asked for it once, visits or not.
        if keep.waitForExistence(timeout: 8) { keepAndGoOn() }
        home()
        app.buttons["Settings"].firstMatch.tap()
        reach(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Account'")).firstMatch).tap()
        ready(app.buttons["Sign out"].firstMatch); sleep(1); shot("27 signing out")
        // The confirmation floats over the row that opened it, and only the one on top can be tapped.
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Sign out?'")).firstMatch.waitForExistence(timeout: 12), "No confirmation"); sleep(1)
        app.buttons.matching(identifier: "Sign out").allElementsBoundByIndex.first { $0.isHittable }!.tap()
        sleep(3); shot("28 signed out")
        home()
        app.buttons["Settings"].firstMatch.tap(); sleep(1); shot("29 back in, where")
        ready(app.buttons["Continue with Google"])
        until("signed in again") { !self.app.buttons["Continue with Google"].exists }
        app.buttons["Close"].firstMatch.tap(); sleep(3); shot("30 back in")
        XCTAssertTrue(app.buttons["Log it"].waitForExistence(timeout: 15))
    }

    func testACrewLink() {
        let c = raw("POST", "/crews", ana, ["name": "Thursday lot", "memberIds": [String](), "link": true])
        let d = c.1 as? [String: Any], crew = d?["crew"] as? [String: Any] ?? d ?? [:]
        let url = (raw("POST", "/crews/\(crew["id"] as? String ?? "")/link", ana, [:]).1 as? [String: Any])?["url"] as? String
        XCTAssertNotNil(url, "No crew link: \(c)")
        toTheEnd("Cara " + letters(), link: Self.inApp(url.flatMap { URLComponents(string: $0) }), start: "Join Thursday lot")
        keepAndGoOn()
        XCTAssertTrue(app.staticTexts["Thursday lot"].firstMatch.waitForExistence(timeout: 12), "Not on the crew's page")
        sleep(2); shot("7 after a crew link")
    }

    func testAGuestLink() {
        let key = log(ana)
        let u = (raw("POST", "/outings/by-visit/\(key)/guest-link", ana, ["name": "Gus"]).1 as? [String: Any])?["url"] as? String ?? ""
        XCTAssertFalse(u.isEmpty)
        toTheEnd("Gus " + letters(), link: "outing/" + (URL(string: u)?.lastPathComponent ?? ""))
        keepAndGoOn()
        XCTAssertTrue(app.staticTexts["Tanjong Beans"].firstMatch.waitForExistence(timeout: 15), "The visit didn't open")
        sleep(2); shot("8 after a guest link")
    }

    func testASharedListLink() {
        // About one code in three has a - or _ in it, and those once read as private: make lists until there's one.
        var code = ""
        for _ in 0..<40 where !code.contains("-") && !code.contains("_") {
            let d = raw("PUT", "/lists/\(UUID().uuidString.lowercased())", ana, ["name": "Ana's coffee", "shared": true, "items": [["placeKey": "test-cafe", "place": Self.cafe]]]).1 as? [String: Any]
            code = URL(string: d?["shareUrl"] as? String ?? (d?["list"] as? [String: Any])?["shareUrl"] as? String ?? "")?.lastPathComponent ?? ""
            XCTAssertFalse(code.isEmpty, "No list link")
        }
        toTheEnd("Lola " + letters(), link: "list/" + code)
        keepAndGoOn()
        XCTAssertTrue(app.staticTexts["Ana's coffee"].firstMatch.waitForExistence(timeout: 15), "The list didn't open")
        sleep(2); shot("9 after a list link")
    }

    // MARK: - Getting there

    private var keep: XCUIElement { app.buttons["keepUsername"] }
    private var field: XCUIElement { app.textFields["username"] }
    private var typed: String { let v = field.exists ? field.value as? String ?? "" : ""; return v == "yourname" ? "" : v }
    private var arguments: [String] { ["-api", Self.api, "-whatsnew.seen", "1.3.6", "-asked.account", "YES", "-asked.sharePhotos", "YES"] + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init) }

    /// https://…/invite/CODE?k=… as the app's own link, which needs no website.
    private static func inApp(_ c: URLComponents?) -> String {
        guard let c else { return "" }
        return "invite/" + (c.path.components(separatedBy: "/").last ?? "") + "?" + (c.percentEncodedQuery ?? "")
    }

    /// A new install, no places named, signed in on the last screen.
    private func toTheEnd(_ name: String, link: String? = nil, start: String = "Add my first place") {
        app.launchArguments = ["-freshStart", "-localSignIn", name] + arguments
        app.launch()
        if let link {
            XCTAssertTrue(app.buttons["Add my first place"].waitForExistence(timeout: 15))
            app.open(URL(string: "yournextspot://" + link)!)
        }
        begin(start)
        ready(app.buttons["Continue with Google"], 15)
    }

    /// The first button, once the film has brought it in, and past naming places.
    private func begin(_ start: String) {
        XCTAssertTrue(app.buttons[start].waitForExistence(timeout: 20), "\(start) never came")
        let skip = app.buttons["Skip for now"]
        for _ in 0..<8 where !skip.exists { if app.buttons[start].exists { app.buttons[start].tap() }; _ = skip.waitForExistence(timeout: 2) }
        ready(skip)
    }

    private func again() {
        app.terminate()
        app.launchArguments = arguments
        app.launch()
        sleep(3)
        XCTAssertFalse(app.staticTexts["Your username"].exists); XCTAssertFalse(app.buttons["Add my first place"].exists)
    }

    private func keepAndGoOn() {
        until("a suggestion") { !self.typed.isEmpty }
        ready(keep)
        until("the step gone") { !self.keep.exists || !self.keep.isHittable }
    }

    /// Home, past the one offer after setup.
    private func home() {
        // Nobody here has a place yet unless the test logged one, so Home's own top is what to look for.
        let top = app.buttons["Settings"].firstMatch
        for _ in 0..<20 where !(top.exists && top.isHittable) {
            for x in [app.buttons["shareDone"].firstMatch, app.buttons["met.done"].firstMatch, app.buttons["xmark"].firstMatch, app.buttons["Close"].firstMatch] where x.exists && x.isHittable { x.tap(); break }
            sleep(1)
        }
        XCTAssertTrue(top.exists && top.isHittable, "Home never came. On screen: \(app.buttons.allElementsBoundByIndex.prefix(14).map(\.label))")
        XCTAssertFalse(field.exists)
    }

    /// Scrolled to, above the tab bar.
    private func reach(_ e: XCUIElement) -> XCUIElement {
        for _ in 0..<8 where !(e.waitForExistence(timeout: 1) && e.isHittable && e.frame.maxY < app.frame.height * 0.88) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(e.exists && e.isHittable, "\(e) isn't in reach")
        return e
    }

    private func type(_ s: String) {
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 24) + s)
        until("\(s) typed") { self.typed == s }
    }

    private func ready(_ e: XCUIElement, _ t: TimeInterval = 12) {
        XCTAssertTrue(e.waitForExistence(timeout: t), "\(e) never came")
        until("\(e) in reach") { e.isHittable }
        e.tap()
    }

    private func until(_ what: String, _ t: TimeInterval = 20, _ ok: () -> Bool) {
        let end = Date.now + t
        while Date.now < end { if ok() { return }; usleep(300_000) }
        XCTFail("Waited \(Int(t)) seconds for \(what)")
    }

    private func shot(_ name: String) {
        let s = app.screenshot(), a = XCTAttachment(screenshot: s); a.name = name; a.lifetime = .keepAlways; add(a)
        if let o = ProcessInfo.processInfo.environment["LOOK_OUT"] { try? s.pngRepresentation.write(to: URL(fileURLWithPath: "\(o)/\(name.replacingOccurrences(of: " ", with: "-")).png")) }
    }

    // MARK: - The other people

    private static let cafe: [String: Any] = ["key": "test-cafe", "name": "Tanjong Beans", "experience": "coffee", "cuisine": "Café", "area": "Tanjong Pagar",
                                              "city": "Singapore", "country": "SG", "lat": 1.2768, "lng": 103.8399, "applePlaceId": "test-cafe"]
    private func letters() -> String { String((0..<6).map { _ in "abcdefghijklmnopqrstuvwxyz".randomElement()! }).capitalized }

    private func signIn(_ name: String) -> Someone {
        let d = raw("POST", "/auth/dev", nil, ["name": name]).1 as? [String: Any], u = d?["user"] as? [String: Any]
        return Someone(id: u?["id"] as? String ?? "", name: name, token: d?["token"] as? String ?? "", invite: (u?["inviteUrl"] as? String).flatMap { URLComponents(string: $0) })
    }
    private func account(_ name: String) -> [String: Any] { (raw("GET", "/me", signIn(name)).1 as? [String: Any])?["user"] as? [String: Any] ?? [:] }

    @discardableResult private func log(_ p: Someone) -> String {
        let key = UUID().uuidString.lowercased(), when = Date.now.addingTimeInterval(-3600)
        let r = raw("PUT", "/visits/\(key)", p, ["place": Self.cafe, "visitDate": when.ISO8601Format(), "verdict": 4, "moment": "Dinner", "vibes": [String](),
                                                 "answers": ["_day": when.formatted(.iso8601.year().month().day())], "withNames": [String]()])
        XCTAssertTrue((200..<300).contains(r.0), "\(r)")
        return key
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
