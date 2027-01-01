import XCTest

/// Logging from the first tap to the friend's phone. Every test compares three things: what was typed, what the server has, and
/// what the friend is shown. The screen can look right while the other two are wrong.
///
/// People, places and photos are made up, on a server on this Mac only (CHILI_API, as in SharedVisitUITests). Photos and the
/// signal need scripts/photo-store-stub.mjs and scripts/signal-stub.mjs beside it, which ci-server.sh starts.
final class LogWalkUITests: XCTestCase {
    private var app: XCUIApplication!
    /// Ana logs and tags Ben. Cat is Ana's friend and wasn't there. Dan is Ben's friend and nothing to Ana.
    private var ana: Someone!, ben: Someone!, cat: Someone!, dan: Someone!
    private static let api = ProcessInfo.processInfo.environment["CHILI_API"] ?? "http://localhost:8099"
    private static let line = "http://localhost:8096"

    struct Someone { let id: String, name: String, token: String; var first: String { name.components(separatedBy: " ")[0] } }

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard ["localhost", "127.0.0.1"].contains(URL(string: Self.api)?.host() ?? ""), raw("GET", "/config", nil).0 != 0 else { throw XCTSkip("No Chili server on this Mac") }
        ana = person("Ana"); ben = person("Ben"); cat = person("Cat"); dan = person("Dan")
        friends(ana, ben); friends(ana, cat); friends(ben, dan)
        // Home has Log it once there's a visit. Never counted below.
        let day = Date.now.addingTimeInterval(-8 * 86_400)
        api(ana, "PUT", "/visits/\(UUID().uuidString.lowercased())", ["place": ["key": Self.before, "name": "Duxton Cellar", "experience": "bar", "cuisine": "Bar", "area": "Duxton", "city": "Singapore", "country": "SG",
            "lat": 1.2790, "lng": 103.8430, "applePlaceId": Self.before], "visitDate": day.ISO8601Format(), "verdict": 4, "moment": "Drinks", "vibes": [String](), "answers": ["_day": day.formatted(.iso8601.year().month().day())], "withNames": [String]()])
        signal("on")
    }
    private static let before = "test-bar"
    override func tearDown() { signal("on") }

    // MARK: All of it, once

    /// Two taps, then a friend, a photo, a dish, 1,225.00 for the table and a note. Ben hears nothing until Done, then once.
    /// He says he was there, and has the photo and his half of the bill. Nobody else has either.
    func testEverythingReachesTheFriendAndNobodyElse() {
        open(ana); twoTaps("Would go back")
        until("the verdict saved") { self.visits(self.ana).count == 1 }
        tag(); photo(); dish("Burrata"); bill("1225.00"); note("Sit by the window")
        XCTAssertEqual(invites(ben).count, 0, "Ben was told before Done")
        finish()
        until("Ben told") { self.invites(self.ben).count == 1 }
        saved(verdict: 4, dish: "Burrata", note: "Sit by the window", total: 1225, with: ben, photos: 1)

        // Ben, on his phone.
        open(ben)
        let how = app.staticTexts["How was it?"].firstMatch
        XCTAssertTrue(app.staticTexts["Were you there?"].waitForExistence(timeout: 20), "Ben wasn't asked. On screen: \(words())")
        reach(app.buttons.matching(identifier: "I was there")).tapWhenReady()
        XCTAssertTrue(how.waitForExistence(timeout: 10)); sleep(1)
        reach(app.buttons.matching(identifier: "Solid")).tapWhenReady()
        until("Ben's visit joined to Ana's") { self.visits(self.ben).first?["outingId"] is String }
        let his = outings(ben).first ?? [:]
        XCTAssertEqual((his["bill"] as? [String: Any])?["total"] as? Double, 1225, "Ben's bill")
        XCTAssertEqual(his["yourShare"] as? Double, 612.5, "Ben's half")
        XCTAssertEqual(his["paidBy"] as? String, "u:" + ana.id, "Who paid, as Ben has it")
        XCTAssertTrue(text(raw("GET", "/tab", ben).1).contains("612.5"), "What Ben owes Ana isn't on his tab")
        let media = his["media"] as? [[String: Any]] ?? []
        XCTAssertEqual(media.count, 1, "Ben has \(media.count) of Ana's photos")
        XCTAssertGreaterThan(opened(media.first?["url"] as? String), 10_000, "Ben's link opens no photo")
        XCTAssertFalse(text(his).contains("Sit by the window"), "Ana's note went to Ben")

        open(ben, "-visits"); toVisit()
        let hers = app.buttons["\(ana.first)'s photo"].firstMatch
        find(hers); sleep(3)
        XCTAssertGreaterThan(colours(hers), 40, "Ben's screen has a frame and no photo in it")
        XCTAssertTrue(says("612.50").firstMatch.waitForExistence(timeout: 5) || { app.swipeUp(); return says("612.50").firstMatch.exists }(), "Ben's half isn't on his screen. On screen: \(words())")

        // Cat and Dan.
        let id = his["id"] as? String ?? "", visit = visits(ana).first?["id"] as? String ?? ""
        for p in [cat!, dan!] {
            XCTAssertEqual(outings(p).count + invites(p).count, 0, "\(p.first) is on it")
            for path in ["/outings/\(id)", "/outings", "/friends/\(ana.id)/visits/\(visit)", "/friends/\(ben.id)/visits/\(visits(ben).first?["id"] as? String ?? "")", "/friends/\(ana.id)/profile", "/feed", "/photos"] {
                let said = text(raw("GET", path, p).1)
                XCTAssertFalse(said.contains("8097") || said.contains("/media/"), "\(p.first) gets the photo from \(path.components(separatedBy: "/")[1])")
                XCTAssertFalse(said.contains("1225") || said.contains("612.5"), "\(p.first) gets the bill from \(path.components(separatedBy: "/")[1])")
            }
        }
    }

    // MARK: Who paid

    /// Nobody splitting is never asked. With Ben on the whole table's bill it says you already, and it's on the tab with nothing tapped.
    func testYouPaidWithoutATap() {
        open(ana); twoTaps("Solid")
        bill("1225.00"); XCTAssertFalse(paid.exists, "Asked with nobody on the visit")
        tag(); find(paid); XCTAssertTrue(paid.label.contains("You"), "It starts on: \(paid.label)")
        find(app.buttons["Just mine"]).tapWhenReady(); sleep(1); XCTAssertFalse(paid.exists, "Asked about your own bill")
        find(app.buttons["Whole table"]).tapWhenReady(); XCTAssertTrue(paid.waitForExistence(timeout: 5), "Not asked the second time")
        finish()
        until("Ana down as paying") { self.outings(self.ana).first?["paidBy"] as? String == "u:" + self.ana.id }
        XCTAssertTrue(text(raw("GET", "/tab", ana).1).contains("612.5"), "Ben's half isn't on Ana's tab")
        // It's on the visit now, and the form leaves it alone.
        again(); logIt(); addToIt(); find(app.textFields["cost"]); XCTAssertFalse(paid.exists, "Asked again on Edit visit")
    }

    /// Ben paid: picked, closed before Done, and still Ben when it's saved. Then "We each paid", which nobody owes anything on.
    func testTheFriendPaidAndIsStillDownAfterClosing() {
        closed { self.tag(); self.bill("1225.00"); self.choose(self.ben.name) } check: { self.find(self.paid); XCTAssertTrue(self.paid.label.contains(self.ben.name), "It says: \(self.paid.label)") }
        until("Ben down as paying") { self.outings(self.ana).first?["paidBy"] as? String == "u:" + self.ben.id }
    }
    func testEachPaidOwesNobody() {
        open(ana); twoTaps("Solid"); tag(); bill("1225.00"); choose("We each paid"); finish()
        until("the bill") { self.outings(self.ana).first?["bill"] is [String: Any] }; sleep(5)
        XCTAssertNil(outings(ana).first?["paidBy"] as? String, "Somebody's down as paying")
        XCTAssertFalse(text(raw("GET", "/tab", ana).1).contains("612.5"), "It's on the tab")
    }
    private var paid: XCUIElement { app.buttons["log.payer"].firstMatch }
    private func choose(_ who: String) {
        find(paid).tapWhenReady(); sleep(1)
        let row = app.collectionViews.buttons[who].firstMatch
        (row.waitForExistence(timeout: 3) ? row : app.buttons.matching(identifier: who).allElementsBoundByIndex.last ?? row).tapWhenReady(); sleep(1)
        XCTAssertTrue(paid.label.contains(who), "Picked \(who), and it says: \(paid.label)")
    }

    // MARK: Editing and deleting

    /// Everything changed at once on a visit that's been saved, one thing at a time on the form: all of it is on the server
    /// and the friend's copy has the new bill, once, with no second invite.
    func testEditingChangesWhatWasTypedAndNothingElse() {
        open(ana); twoTaps("Solid"); tag(); photo(); dish("Burrata"); bill("1225.00"); finish()
        until("Ben told") { self.invites(self.ben).count == 1 }
        saved(verdict: 3, dish: "Burrata", note: "", total: 1225, with: ben, photos: 1)
        join(ben)
        again(); logIt(); addToIt()
        dish("Tiramisu"); bill("980.40"); note("Ask for the corner")
        app.buttons["Save changes"].firstMatch.tapWhenReady()
        until("the new bill") { (self.outings(self.ana).first?["bill"] as? [String: Any])?["total"] as? Double == 980.4 }
        saved(verdict: 3, dish: "Burrata", note: "Ask for the corner", total: 980.4, with: ben, photos: 1)
        XCTAssertTrue(answer("dishes").contains("Tiramisu"), "The second dish: \(answer("dishes"))")
        XCTAssertEqual((outings(ben).first?["bill"] as? [String: Any])?["total"] as? Double, 980.4, "Ben still has the old bill")
        XCTAssertEqual(outings(ben).first?["yourShare"] as? Double, 490.2, "Ben's half")
        XCTAssertEqual((outings(ben).first?["media"] as? [Any])?.count, 1, "Editing lost Ben the photo")
        XCTAssertEqual(invites(ben).count, 0, "Ben was asked again")
    }

    /// A saved dish opens on one line, and the first tap on Add a dish is the one that counts.
    func testASavedDishDoesNotTakeTheNextTap() {
        open(ana); twoTaps("Solid"); dish("Burrata"); finish()
        until("the dish saved") { self.answer("dishes").contains("Burrata") }
        again(); logIt(); addToIt()
        let row = app.textFields.matching(NSPredicate(format: "value == 'Burrata'")).firstMatch
        let burrata = row.waitForExistence(timeout: 3) ? row : app.textViews.matching(NSPredicate(format: "value == 'Burrata'")).firstMatch
        find(burrata); let tall = burrata.frame.height
        XCTAssertLessThan(tall, 34, "One short dish is \(tall) points tall")
        let next = app.textFields["Add a dish"].firstMatch
        find(next).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The first tap was lost")
        XCTAssertEqual(burrata.frame.height, tall, accuracy: 1, "The row changed height under the tap")
    }

    /// Deleted: gone from the server with its photo, and an invite nobody answered goes with it.
    func testDeletingTakesTheInviteAndThePhoto() {
        open(ana); twoTaps("Solid"); tag(); photo(); bill("1225.00"); finish()
        until("Ben told") { self.invites(self.ben).count == 1 }
        until("the photo up", 60) { self.photos(self.ana).count == 1 }
        logIt(); addToIt()
        find(app.buttons["Delete this visit"]).tapWhenReady()
        app.buttons["Delete"].firstMatch.tapWhenReady()
        until("the visit gone", 30) { self.visits(self.ana).isEmpty }
        until("the invite gone") { self.invites(self.ben).isEmpty && self.outings(self.ben).isEmpty }
        until("the photo gone", 30) { self.photos(self.ana).isEmpty }
        asksBenNothing()
    }

    // MARK: Chili closed over the form, at each step

    /// Home says it's waiting, and opens it. Saved, or thrown away, it stops saying so.
    func testHomeSaysAVisitIsUnfinished() {
        open(ana); twoTaps("Solid")
        XCTAssertFalse(unfinished.exists, "It says so with nothing added")
        tag(); note("Sit by the window"); shut(); again()
        XCTAssertTrue(unfinished.waitForExistence(timeout: 15), "Home says nothing about it: \(words())")
        find(unfinished).tapWhenReady()
        XCTAssertTrue(app.staticTexts["Picked up where you left off."].waitForExistence(timeout: 10), "It opened without what was added")
        XCTAssertTrue(app.buttons[ben.name].firstMatch.isSelected, "Ben is off it")
        reach(app.buttons.matching(identifier: "Save changes")).tapWhenReady()
        XCTAssertTrue(app.navigationBars["Edit visit"].waitForNonExistence(timeout: 20), "It didn't save")
        XCTAssertTrue(unfinished.waitForNonExistence(timeout: 8), "Saved, and Home still says it isn't")
        until("Ben told") { self.invites(self.ben).count == 1 }
        saved(verdict: 3, dish: nil, note: "Sit by the window", total: nil, with: ben, photos: 0)

        // Changed again, closed, and this time thrown away.
        logIt(); addToIt(); dish("Burrata"); shut(); again()
        XCTAssertTrue(unfinished.waitForExistence(timeout: 15), "Home says nothing the second time")
        find(unfinished).tapWhenReady()
        app.buttons["Cancel"].firstMatch.tapWhenReady(); app.buttons["Discard changes"].firstMatch.tapWhenReady()
        XCTAssertTrue(unfinished.waitForNonExistence(timeout: 8), "Thrown away, and Home still offers it")
        again(); sleep(4); XCTAssertFalse(unfinished.exists, "It came back")
        XCTAssertEqual(answer("dishes"), "", "What was thrown away was saved")
    }
    private var unfinished: XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Finish your visit to'")).firstMatch }

    func testClosedAfterTheFriend() { closed { self.tag() } check: { XCTAssertTrue(self.app.buttons[self.ben.name].firstMatch.isSelected, "Ben is off it") }
        saved(verdict: 3, dish: nil, note: "", total: nil, with: ben, photos: 0) }
    func testClosedAfterThePhoto() { closed { self.photo() } check: { self.find(self.app.buttons["Remove photo"].firstMatch) }
        saved(verdict: 3, dish: nil, note: "", total: nil, with: nil, photos: 1) }
    func testClosedAfterTheDish() { closed { self.dish("Burrata") } check: { self.find(self.app.textFields.matching(NSPredicate(format: "value == 'Burrata'")).firstMatch) }
        saved(verdict: 3, dish: "Burrata", note: "", total: nil, with: nil, photos: 0) }
    /// Typed, and closed with the keyboard still up.
    func testClosedWithADishHalfTyped() { closed { self.dish("Burrata", enter: false) } check: { self.find(self.app.textFields.matching(NSPredicate(format: "value == 'Burrata'")).firstMatch) }
        saved(verdict: 3, dish: "Burrata", note: "", total: nil, with: nil, photos: 0) }
    func testClosedAfterTheNote() { closed { self.note("Sit by the window") } check: { self.find(self.typed("Sit by the window")) }
        saved(verdict: 3, dish: nil, note: "Sit by the window", total: nil, with: nil, photos: 0) }
    /// Your own cost, with nobody tagged.
    func testClosedAfterYourOwnCost() {
        closed { self.enter("120.50", into: self.app.textFields["cost"]) } check: { self.find(self.app.textFields["cost"]); XCTAssertEqual(self.app.textFields["cost"].value as? String, "120.50") }
        XCTAssertTrue(answer("cost").contains("120.50"), "Saved: \(answer("cost"))")
        XCTAssertEqual(visits(ana).count, 1)
    }
    /// The friend and an uneven split, closed before Done was tapped on the number pad.
    func testClosedAfterTheBill() {
        closed {
            self.tag(); self.bill("1225.00")
            self.find(self.app.buttons["By amount"]).tapWhenReady()
            self.enter("400.25", into: self.app.textFields["share.You"])
        } check: {
            self.find(self.app.textFields["cost"])
            XCTAssertEqual(Double((self.app.textFields["cost"].value as? String ?? "").replacingOccurrences(of: ",", with: "")), 1225, "The total")
            XCTAssertEqual(self.app.textFields["share.You"].value as? String, "400.25", "Ana's part")
            XCTAssertEqual(self.app.textFields["share." + self.ben.name].value as? String, "824.75", "Ben's part")
        }
        until("Ben told") { self.invites(self.ben).count == 1 }
        saved(verdict: 3, dish: nil, note: "", total: 1225, with: ben, photos: 0, mine: 400.25)
    }
    /// All of it, and closed twice.
    func testClosedTwiceWithEverythingOnIt() {
        open(ana); twoTaps("Solid"); tag(); photo(); dish("Burrata"); bill("1225.00"); note("Sit by the window")
        shut(); XCTAssertEqual(invites(ben).count, 0, "Ben was told before it was saved")
        again(); logIt(); addToIt(); sleep(2)
        shut(); again(); logIt(); addToIt()
        XCTAssertTrue(app.staticTexts["Picked up where you left off."].waitForExistence(timeout: 8), "Gone the second time")
        reach(app.buttons.matching(identifier: "Save changes")).tapWhenReady()
        until("Ben told") { self.invites(self.ben).count == 1 }
        saved(verdict: 3, dish: "Burrata", note: "Sit by the window", total: 1225, with: ben, photos: 1)
    }

    // MARK: No signal

    /// The signal goes before the verdict and comes back once everything's been added and Done tapped: all of it arrives, once.
    func testNoSignalAndThenBack() {
        open(ana, on: Self.line); homeKnowsBen()
        signal("off")
        twoTaps("Would go back"); tag(); photo(); dish("Burrata"); bill("1225.00"); choose(ben.name); note("Sit by the window"); finish()
        sleep(3); XCTAssertEqual(visits(ana).count, 0, "It wasn't offline")
        signal("on")
        until("Ben told", 90) { self.invites(self.ben).count == 1 }
        saved(verdict: 4, dish: "Burrata", note: "Sit by the window", total: 1225, with: ben, photos: 1, wait: 120)
        until("Ben down as paying") { self.outings(self.ana).first?["paidBy"] as? String == "u:" + self.ben.id }
    }

    /// The same, and Chili is closed while there's none.
    func testNoSignalClosedAndThenBack() {
        open(ana, on: Self.line); homeKnowsBen()
        signal("off")
        twoTaps("Would go back"); tag(); photo(); bill("1225.00"); finish()
        shut(); signal("on"); again()
        until("Ben told", 60) { self.invites(self.ben).count == 1 }
        saved(verdict: 4, dish: nil, note: "", total: 1225, with: ben, photos: 1, wait: 60)
    }

    /// The server saves it and the answer never comes back, so it's all sent again: still one visit, one invite, one photo.
    func testAnswersLostIsStillOneOfEach() {
        open(ana, on: Self.line); homeKnowsBen()
        signal("deaf")
        twoTaps("Would go back"); tag(); photo(); bill("1225.00"); finish()
        until("the server hearing it", 60) { self.visits(self.ana).count == 1 }; sleep(12)
        signal("on")
        until("Ben told", 90) { self.invites(self.ben).count == 1 }
        saved(verdict: 4, dish: nil, note: "", total: 1225, with: ben, photos: 1, wait: 120)
        until("Ana down as paying") { self.outings(self.ana).first?["paidBy"] as? String == "u:" + self.ana.id }
    }

    // MARK: Taken back

    /// Undo with a friend and a bill on the form: the visit goes, and Ben never hears of it.
    func testUndoOnTheFormTellsNobody() {
        open(ana); twoTaps("Solid"); until("the verdict saved") { self.visits(self.ana).count == 1 }
        tag(); bill("1225.00")
        app.buttons["Undo"].firstMatch.tapWhenReady()
        XCTAssertTrue(app.asksHowItWas(8), "Undo didn't go back to the question")
        until("the visit gone", 30) { self.visits(self.ana).isEmpty }
        sleep(5); asksBenNothing()
    }

    /// Kept, so Ben is told, and then Undo on the page behind: gone from his phone too.
    func testUndoAfterKeepTakesItBackFromTheFriend() {
        open(ana); twoTaps("Solid"); tag(); bill("1225.00")
        app.buttons["Close"].firstMatch.tapWhenReady()
        XCTAssertTrue(app.staticTexts["Keep what you added?"].waitForExistence(timeout: 6), "It didn't ask")
        app.buttons["Keep"].firstMatch.tapWhenReady()
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 6), "No way back after Keep")
        usleep(1_500_000); let told = invites(ben).count
        undo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        until("the visit gone", 30) { self.visits(self.ana).isEmpty }
        until("Ben's invite gone (he had \(told))") { self.invites(self.ben).isEmpty && self.outings(self.ben).isEmpty }
        sleep(4); XCTAssertEqual(invites(ben).count, 0, "It came back to Ben")
        asksBenNothing()
    }

    /// Discard: the verdict stays, what was added goes, and Ben never hears of it.
    func testDiscardKeepsTheVerdictAndTellsNobody() {
        open(ana); twoTaps("Solid"); tag(); photo(); bill("1225.00"); note("Sit by the window")
        app.buttons["Close"].firstMatch.tapWhenReady()
        XCTAssertTrue(app.staticTexts["Keep what you added?"].waitForExistence(timeout: 6), "It didn't ask")
        app.buttons["Discard"].firstMatch.tapWhenReady()
        sleep(8)
        saved(verdict: 3, dish: nil, note: "", total: nil, with: nil, photos: 0)
        XCTAssertEqual(outings(ana).count, 0, "It's still shared")
        asksBenNothing(visitGone: false)
    }

    // MARK: - What the server has

    private func saved(verdict: Int, dish: String?, note: String, total: Double?, with friend: Someone?, photos n: Int, mine: Double? = nil, wait: TimeInterval = 45, line: UInt = #line) {
        let all = visits(ana)
        XCTAssertEqual(all.count, 1, "\(all.count) visits", line: line)
        let v = all.first ?? [:]
        XCTAssertEqual(v["verdict"] as? Int, verdict, "The verdict", line: line)
        XCTAssertEqual(v["note"] as? String ?? "", note, "The note", line: line)
        XCTAssertEqual(v["withNames"] as? [String] ?? [], friend.map { [$0.name] } ?? [], "Who came", line: line)
        if let dish { XCTAssertTrue(answer("dishes").contains(dish), "The dish: \(answer("dishes"))", line: line) } else { XCTAssertTrue(["", "[]"].contains(answer("dishes")), "A dish nobody had: \(answer("dishes"))", line: line) }
        if let total {
            for p in [ana] + (outings(ben).isEmpty ? [] : [ben]) {
                let b = outings(p!).first?["bill"] as? [String: Any]
                XCTAssertEqual(b?["total"] as? Double, total, "\(p!.first)'s total", line: line)
            }
            let share = mine ?? total / 2
            XCTAssertEqual(outings(ana).first?["yourShare"] as? Double, share, "Ana's part", line: line)
            XCTAssertTrue(answer("cost").contains(String(format: "%.2f", share)), "What Ana spent: \(answer("cost"))", line: line)
        } else { XCTAssertEqual(answer("cost"), "", "A cost nobody typed", line: line) }
        if n > 0 { until("\(n) photo on the account", wait) { self.photos(self.ana).count == n } } else { sleep(3) }
        XCTAssertEqual(photos(ana).count, n, "Photos on the account", line: line)
    }
    private func answer(_ key: String) -> String {
        guard let a = (visits(ana).first?["answers"] as? [String: Any])?[key] else { return "" }
        return a as? String ?? text(a)
    }
    /// Ben, through the server: he was there too.
    private func join(_ p: Someone) {
        let o = invites(p).first ?? [:]
        let when = Date.now.addingTimeInterval(-600)
        api(p, "PUT", "/visits/\(UUID().uuidString.lowercased())", ["place": o["place"] ?? [:], "visitDate": o["visitDate"] ?? when.ISO8601Format(), "verdict": 5, "moment": "Dinner", "vibes": [String](),
                                                                    "answers": ["_day": when.formatted(.iso8601.year().month().day())], "withNames": [ana.name], "outingId": o["id"] ?? ""])
        XCTAssertEqual(outings(p).count, 1, "\(p.first) couldn't join")
    }
    /// Nothing on the server for Ben, and nothing on his phone.
    private func asksBenNothing(visitGone: Bool = true) {
        XCTAssertEqual(invites(ben).count + outings(ben).count, 0, "Ben has it")
        open(ben); sleep(6)
        XCTAssertFalse(app.staticTexts["Were you there?"].exists || app.buttons["I was there"].exists || visitGone && (says("Cicheti").firstMatch.exists || says("Via Carota").firstMatch.exists), "Ben's phone still has it: \(words())")
    }

    // MARK: - The phone

    private func open(_ p: Someone, on api: String = LogWalkUITests.api, _ more: String...) { start(p, on: api, more) }
    private func open(_ p: Someone, _ more: String) { start(p, on: Self.api, [more]) }
    private func start(_ p: Someone, on api: String, _ more: [String]) {
        app?.terminate()
        app = XCUIApplication()
        app.launchArguments = ["-freshStart", "-onboarded", "YES", "-asked.sharePhotos", "YES", "-asked.account", "YES", "-whatsnew.seen", "9", "-api", api, "-localToken", p.token,
                               "-city", "singapore", "-here", "cicheti"] + more + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 30) || !more.isEmpty, "Chili didn't open")
    }
    /// Closed from the app switcher.
    private func shut() { XCUIDevice.shared.press(.home); sleep(2); app.terminate() }
    /// Opened again by the same person, with what's on the phone.
    private func again() {
        app.terminate(); app.launchArguments.removeAll { $0 == "-freshStart" }; app.launch()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 30), "Chili didn't open")
    }
    /// Ana's friends are on the phone, before the signal goes.
    private func homeKnowsBen() {
        app.tabBars.buttons["Friends"].tapWhenReady()
        XCTAssertTrue(says(ben.first).firstMatch.waitForExistence(timeout: 25), "Ben isn't in Friends"); sleep(2)
        app.tabBars.buttons["Home"].tapWhenReady(); sleep(1)
    }
    private func logIt() {
        let b = app.buttons["Log it"].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 20), "Home never came: \(words())"); sleep(1)
        find(b).tapWhenReady()
    }
    private func twoTaps(_ word: String) {
        logIt()
        XCTAssertTrue(app.asksHowItWas(12), "It didn't ask how it was: \(words())"); sleep(1)
        app.say(word)
        XCTAssertTrue(app.staticTexts["Saved. Add anything you like, or just tap Done."].waitForExistence(timeout: 12), "The verdict didn't save it"); sleep(1)
    }
    private func addToIt() {
        app.buttons["Add to that visit"].firstMatch.tapWhenReady()
        XCTAssertTrue(app.navigationBars["Edit visit"].waitForExistence(timeout: 10)); sleep(1)
    }
    private func tag() {
        let face = app.buttons[ben.name].firstMatch
        find(face).tapWhenReady(); sleep(1)
        XCTAssertTrue(face.isSelected, "Tapping Ben didn't put him on it")
    }
    private func photo() {
        find(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Add photos or videos'")).firstMatch).tapWhenReady()
        let picture = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo,' OR identifier == 'PXGGridLayout-Info'")).firstMatch
        XCTAssertTrue(picture.waitForExistence(timeout: 25), "No photos to pick from"); sleep(2)
        picture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(1)
        let level = app.buttons["Collections"].firstMatch
        XCTAssertTrue(level.waitForExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.width * 0.9, dy: level.frame.midY)).tap()
        XCTAssertTrue(app.buttons["Remove photo"].firstMatch.waitForExistence(timeout: 25), "The photo never came in"); sleep(1)
    }
    private func dish(_ name: String, enter: Bool = true) {
        // The empty row, whatever its hint is. Filled ones are called Dish.
        let row = app.textFields.matching(NSPredicate(format: "label IN {'Add a dish', 'The dish'} OR label CONTAINS 'dish'")).firstMatch
        find(row).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8), "No keyboard for the dish"); sleep(1)
        app.typeText(name + (enter ? "\n" : "")); sleep(1)
        if enter { hideKeyboard() }
    }
    private func note(_ words: String) {
        let f = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == 'What to order, what to skip, where to sit'")).firstMatch
        find(f).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8), "No keyboard for the note"); sleep(1)
        app.typeText(words); sleep(1); hideKeyboard()
        XCTAssertTrue(typed(words).exists, "The note isn't on the form")
    }
    private func typed(_ words: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "value == %@", words)).firstMatch }
    private func bill(_ total: String) {
        if !app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Split between'")).firstMatch.exists { find(app.buttons["Whole table"]).tapWhenReady() }
        enter(total, into: app.textFields["cost"]); doneTyping()
        XCTAssertEqual(Double(app.textFields["cost"].value as? String ?? ""), Double(total), "The field doesn't say what was typed")
    }
    /// Done on the form, then Done on the card to share, and home.
    private func finish() {
        reach(app.buttons.matching(identifier: "Done")).tapWhenReady()
        XCTAssertTrue(app.buttons["Share your card"].firstMatch.waitForExistence(timeout: 30), "No card at the end: \(words())"); sleep(3)
        // The form is still counted behind the card, with a Done of its own.
        reach(app.buttons.matching(identifier: "Done")).tapWhenReady(); sleep(2)
    }
    private func closed(_ add: () -> Void, check: () -> Void) {
        open(ana); twoTaps("Solid"); add(); shut()
        XCTAssertEqual(invites(ben).count, 0, "Ben was told before it was saved")
        again(); logIt(); addToIt()
        XCTAssertTrue(app.staticTexts["Picked up where you left off."].waitForExistence(timeout: 8), "What was added is gone")
        check()
        reach(app.buttons.matching(identifier: "Save changes")).tapWhenReady()
        XCTAssertTrue(app.navigationBars["Edit visit"].waitForNonExistence(timeout: 20), "It didn't save"); sleep(4)
    }
    /// A row in the list opens the visit itself.
    private func toVisit() {
        let name = (visits(ana).first?["place"] as? [String: Any])?["name"] as? String ?? "?"
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch.tapWhenReady(20)
        XCTAssertTrue(app.buttons["Edit"].firstMatch.waitForExistence(timeout: 10), "The visit didn't open: \(words())"); sleep(2)
    }

    // MARK: Hands

    /// Scrolls until it's in reach, down the page and back up.
    @discardableResult private func find(_ e: XCUIElement, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        var last = CGRect.null
        for i in 0..<28 {
            let there = e.waitForExistence(timeout: i == 0 ? 6 : 1) && e.isHittable, now = there ? e.frame : .null, end = there && now == last
            last = now
            if there, now.minY > 110, end || now.maxY < app.frame.height * 0.82 { sleep(1); return e }
            // Short drags at the edge, never from the top of the form: that would pull the sheet down.
            let up = there ? now.minY > 110 : i < 14
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: up ? 0.7 : 0.4))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: up ? 0.35 : 0.7)), withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        XCTAssertTrue(e.exists, "\(e.debugDescription.split(separator: "\n").last ?? "") isn't on the page. On screen: \(words())", file: file, line: line)
        return e
    }
    private func reach(_ q: XCUIElementQuery, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        XCTAssertTrue(q.firstMatch.waitForExistence(timeout: 10), "It never came. On screen: \(words())", file: file, line: line)
        return q.allElementsBoundByIndex.last(where: \.isHittable) ?? find(q.firstMatch, file: file, line: line)
    }
    private func enter(_ s: String, into f: XCUIElement) {
        find(f).tap()
        if !app.buttons["Done"].firstMatch.waitForExistence(timeout: 3) || !app.keyboards.firstMatch.exists { find(f).tap() }
        sleep(1)
        let old = (f.value as? String) ?? ""
        f.typeText((f.identifier.hasPrefix("share.") ? "" : String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count)) + s); sleep(1)
    }
    private func doneTyping() {
        if app.keyboards.firstMatch.exists { app.buttons["Done"].firstMatch.tapWhenReady() }
        _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 4); sleep(1)
    }
    private func hideKeyboard() {
        for _ in 0..<4 where app.keyboards.firstMatch.exists {
            let top = app.keyboards.firstMatch.frame.minY
            let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 8, dy: top - 90))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.98)), withVelocity: .slow, thenHoldForDuration: 0); sleep(1)
        }
        XCTAssertFalse(app.keyboards.firstMatch.exists, "The keyboard stays up")
    }
    private func says(_ words: String) -> XCUIElementQuery { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)) }
    /// Made-up people and places, so what's on screen can be printed.
    private func words() -> String { (app.staticTexts.allElementsBoundByIndex.prefix(25) + app.buttons.allElementsBoundByIndex.prefix(25)).map(\.label).filter { !$0.isEmpty }.joined(separator: " | ") }
    /// How many different colours are in it: a photo has hundreds, an empty frame a handful.
    private func colours(_ e: XCUIElement) -> Int {
        guard let i = e.screenshot().image.cgImage else { return 0 }
        var px = [UInt8](repeating: 0, count: 32 * 32 * 4)
        CGContext(data: &px, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 128, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(i, in: CGRect(x: 0, y: 0, width: 32, height: 32))
        return Set(stride(from: 0, to: px.count, by: 4).map { Int(px[$0] >> 4) << 8 | Int(px[$0 + 1] >> 4) << 4 | Int(px[$0 + 2] >> 4) }).count
    }

    private func until(_ what: String, _ t: TimeInterval = 20, _ ok: () -> Bool) {
        let end = Date.now + t
        while Date.now < end { if ok() { return }; usleep(400_000) }
        XCTFail("Waited \(Int(t)) seconds for \(what)")
    }

    // MARK: - The server

    private func signal(_ s: String) { _ = fetch(URLRequest(url: URL(string: Self.line + "/__signal/" + s)!, timeoutInterval: 5)) }
    private func person(_ first: String) -> Someone {
        let name = first + " " + String((0..<6).map { _ in "abcdefghijklmnopqrstuvwxyz".randomElement()! }).capitalized
        let d = raw("POST", "/auth/dev", nil, ["name": name]).1 as? [String: Any]
        return Someone(id: (d?["user"] as? [String: Any])?["id"] as? String ?? "", name: name, token: d?["token"] as? String ?? "")
    }
    private func friends(_ a: Someone, _ b: Someone) { api(a, "POST", "/friends/\(b.id)/request", [:]); api(b, "POST", "/friends/\(a.id)/accept", [:]) }
    private func visits(_ p: Someone) -> [[String: Any]] { list(p, "/visits", "visits").filter { ($0["place"] as? [String: Any])?["key"] as? String != Self.before } }
    private func photos(_ p: Someone) -> [[String: Any]] { list(p, "/photos", "photos") }
    private func invites(_ p: Someone) -> [[String: Any]] { list(p, "/outings", "invites") }
    private func outings(_ p: Someone) -> [[String: Any]] { list(p, "/outings", "outings") }
    private func list(_ p: Someone, _ path: String, _ key: String) -> [[String: Any]] { (raw("GET", path, p).1 as? [String: Any])?[key] as? [[String: Any]] ?? [] }
    private func text(_ j: Any?) -> String { j.flatMap { try? JSONSerialization.data(withJSONObject: $0, options: [.fragmentsAllowed, .withoutEscapingSlashes]) }.map { String(decoding: $0, as: UTF8.self) } ?? "" }
    /// How big what the link opens is.
    private func opened(_ link: String?) -> Int { link.flatMap(URL.init(string:)).map { let r = fetch(URLRequest(url: $0, timeoutInterval: 10)); return r.0 == 200 ? r.1.count : 0 } ?? 0 }
    private func api(_ p: Someone, _ method: String, _ path: String, _ body: [String: Any]?) {
        let r = raw(method, path, p, body)
        XCTAssertTrue((200..<300).contains(r.0), "\(method) said \(r.0): \(r.1 ?? "")")
    }
    private func raw(_ method: String, _ path: String, _ p: Someone?, _ body: [String: Any]? = nil) -> (Int, Any?) {
        var r = URLRequest(url: URL(string: Self.api + "/api/native" + path)!, timeoutInterval: 10)
        r.httpMethod = method
        if let p { r.setValue("Bearer " + p.token, forHTTPHeaderField: "Authorization") }
        if let body { r.httpBody = try? JSONSerialization.data(withJSONObject: body); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (code, d) = fetch(r)
        return (code, try? JSONSerialization.jsonObject(with: d))
    }
    private func fetch(_ r: URLRequest) -> (Int, Data) {
        var out = (0, Data())
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: r) { d, res, _ in out = ((res as? HTTPURLResponse)?.statusCode ?? 0, d ?? Data()); done.signal() }.resume()
        done.wait()
        return out
    }
}

private extension XCUIElement {
    func tapWhenReady(_ t: TimeInterval = 12, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(waitForExistence(timeout: t), "\(self) never came", file: file, line: line)
        let x = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: self)
        XCTAssertEqual(XCTWaiter().wait(for: [x], timeout: t), .completed, "\(self) can't be tapped", file: file, line: line)
        coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }
}
