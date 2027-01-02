import XCTest

/// Chili for somebody new, with nobody on it yet: something good back before the first log, your verdict beside the
/// critics', and a Friends page that isn't empty. Runs on the demo; nothing reaches the server.
final class AloneUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() { continueAfterFailure = false; app = XCUIApplication() }

    private func launch(_ args: [String]) {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES"] + args
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
    }
    private func shot(_ name: String) {
        guard let out = ProcessInfo.processInfo.environment["LOG_OUT"] else { return }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }
    private func text(_ t: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", t)).firstMatch }
    private func id(_ i: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: i).firstMatch }
    /// Down until it can be tapped, clear of the tab bar.
    private func reach(_ e: XCUIElement, _ why: String) {
        for _ in 0..<10 where !(e.exists && e.isHittable && e.frame.maxY < app.frame.height - 100) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(e.exists && e.isHittable, why)
    }

    /// Nothing logged, nobody added: three places, each with who vouches for it, and one opens.
    func testDayOneGivesSomethingBack() {
        launch(["-dayOne"])
        XCTAssertTrue(text("Log your first place").waitForExistence(timeout: 20)); sleep(2); shot("day-one")
        reach(id("first.pick.0"), "No first picks on day one"); shot("day-one-picks")
        XCTAssertTrue(id("first.pick.0").label.contains("Odette") && id("first.pick.0").label.contains("50 Best"), "No vote behind it: \(id("first.pick.0").label)")
        reach(id("first.pick.2"), "Not one of each kind")
        id("first.pick.2").tap()
        XCTAssertTrue(app.buttons["Log a visit"].waitForExistence(timeout: 10) || text("The Tippling Club").waitForExistence(timeout: 5)); sleep(1); shot("day-one-place")
    }

    /// No list names Gurugram: the city beside it answers, and each row says which city and how far.
    func testACityBesideABigOne() {
        launch(["-dayOne", "-besideCity"])
        XCTAssertTrue(text("Log your first place").waitForExistence(timeout: 20))
        XCTAssertTrue(id("first.pick.0").waitForExistence(timeout: 60), "Nothing near Gurugram")
        reach(id("first.pick.0"), "The first one can't be tapped"); shot("day-one-beside")
        XCTAssertTrue(text("Good places to start near you").exists)
        XCTAssertFalse(text("Good places to start in").exists)
        for i in 0..<3 {
            reach(id("first.pick.\(i)"), "Not one of each kind")
            let l = id("first.pick.\(i)").label
            print("BESIDE \(l)")
            XCTAssertTrue(l.contains("New Delhi") && (l.contains(" km") || l.contains(" mi")), "Doesn't say where: \(l)")
        }
        shot("day-one-beside-end")
    }

    /// Friends with nobody on it: a line that asks for a first log, the invitation, and nothing made up.
    func testFriendsBeforeYouHaveAny() {
        launch(["-dayOne", "-tab", "friends"])
        XCTAssertTrue(text("Compare your ratings with the critics.").waitForExistence(timeout: 20)); sleep(1); shot("friends-none")
        XCTAssertFalse(id("critics.title").exists)
        reach(app.buttons["Send your invite"], "No way to invite anyone"); shot("friends-none-invite")
    }

    /// The same page with places logged: how you compare, and the whole list behind it.
    func testFriendsShowsYouAgainstTheCritics() {
        launch(["-noFriends", "-tab", "friends"])
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'of their'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "No score"); sleep(1); shot("friends-critics")
        row.tap()
        XCTAssertTrue(id("critics.title").waitForExistence(timeout: 8)); sleep(1); shot("critics-all")
        XCTAssertEqual(id("critics.title").label, "You against the critics")
        XCTAssertFalse(app.buttons["Share my verdict"].exists)
        reach(text("Their picks, your verdicts"), "The places behind the score aren't there"); shot("critics-places")
    }

    /// Verdict first, then what the guides said, and that page opens and closes over the finished card.
    func testAfterALogTheGuidesHaveTheirSay() {
        launch(["-dayTwo", "-place", "odette", "-log"])
        let save = app.buttons["Log it"], verdict = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Verdict'")).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 20)); XCTAssertTrue(verdict.waitForExistence(timeout: 5))
        XCTAssertFalse(text("best list").exists, "The guides spoke before the verdict")
        verdict.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: 0.76)).tap(); shot("critics-verdict")
        save.tap()
        let done = app.buttons["Done"]
        for _ in 0..<4 where !done.waitForExistence(timeout: 3) && app.staticTexts["Which one wins?"].exists { app.buttons["It's a tie"].tap(); sleep(1) }
        XCTAssertTrue(done.waitForExistence(timeout: 12), "No finished card"); sleep(3); shot("critics-moment")
        reach(id("moment.critics"), "The guides aren't on the card")
        id("moment.critics").tap()
        XCTAssertTrue(id("critics.title").waitForExistence(timeout: 8)); sleep(1); shot("critics-one")
        XCTAssertNotEqual(id("critics.title").label, "You against the critics", "It says nothing about this verdict")
        XCTAssertTrue(app.buttons["Share my verdict"].isHittable)
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(done.waitForExistence(timeout: 6) && done.isHittable, "Closing it closed the finished card too")
    }

    /// What to tap or read clears the bar or the button at the bottom, small iPhone and large.
    func testNothingHidesBehindTheBottom() {
        launch(["-dayOne"])
        let search = app.buttons["Find a spot"], bar = app.tabBars.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 20)); sleep(3); shot("home-button")
        XCTAssertTrue(bar.exists); XCTAssertLessThanOrEqual(search.frame.maxY, bar.frame.minY + 1, "Home's button is behind the tab bar")
        reach(text("Nothing yet"), "The empty Hit list doesn't say so"); XCTAssertFalse(text("0 spots").exists); shot("home-hitlist-none")
        launch(["-dayTwo", "-place", "odette", "-log"])
        let save = app.buttons["Log it"], verdict = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Verdict'")).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 20)); XCTAssertTrue(verdict.waitForExistence(timeout: 5)); sleep(1); shot("log-asking")
        XCTAssertLessThanOrEqual(verdict.frame.maxY - 20, save.frame.minY - 8, "The ends of the slider are behind Log it")
        verdict.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: 0.76)).tap(); sleep(1); shot("log-said")
        save.tap()
        let done = app.buttons["Done"]
        for _ in 0..<4 where !done.waitForExistence(timeout: 3) && app.staticTexts["Which one wins?"].exists { app.buttons["It's a tie"].tap(); sleep(1) }
        XCTAssertTrue(done.waitForExistence(timeout: 12), "No finished card"); sleep(4); shot("log-numbers")
        let count = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'suggest it again'")).firstMatch
        XCTAssertTrue(count.exists); XCTAssertLessThanOrEqual(count.frame.maxY, done.frame.minY - 8, "What it changed is behind the button")
        XCTAssertFalse(app.buttons["Share your card"].exists, "It asks you to share a bad one")
    }

    /// Surprise me is there for somebody new before anything nearby.
    func testSurpriseComesFirstForSomeoneNew() {
        launch(["-dayOne"])
        let search = app.buttons["Search and add"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 20)); sleep(1)
        search.tap()
        let surprise = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pick for me'")).firstMatch
        XCTAssertTrue(surprise.waitForExistence(timeout: 10)); sleep(4); shot("search-new")
        let near = app.staticTexts.matching(NSPredicate(format: "label == 'Near you'")).firstMatch   // the heading, not the words on the button
        if near.exists { XCTAssertLessThan(surprise.frame.minY, near.frame.minY, "Surprise me is under everything nearby") }
    }

    /// Just started, two visits in: the picks and the critics are on Home too.
    func testDayTwo() {
        launch(["-dayTwo"])
        sleep(4); shot("day-two")
        reach(id("critics.row"), "Home doesn't compare them with the critics"); shot("day-two-critics")
    }

    /// Passport two visits in: what's still to come, with what brings it, and nothing claimed too soon.
    func testPassportAfterTwoVisits() {
        launch(["-dayTwo", "-tab", "passport"])
        sleep(4); shot("passport-two-top")
        reach(text("Still to come"), "Nothing says what's coming"); shot("passport-two-coming")
        XCTAssertTrue(text("2 of 5").exists)
        for early in ["Just you", "the most", "What you order", "My year on the map", "This year and last year"] { XCTAssertFalse(text(early).exists, "Too soon: \(early)") }
    }

    /// The Hit list with nothing in it, and nothing to put in it: a way to find somewhere, not a dead end.
    func testAnEmptyHitListLeadsSomewhere() {
        launch(["-dayOne", "-hitlist"])
        XCTAssertTrue(text("Nothing here yet.").waitForExistence(timeout: 20)); XCTAssertTrue(id("first.pick.0").waitForExistence(timeout: 8), "Nowhere to start"); sleep(2); shot("hitlist-none")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add spots'")).firstMatch.tap()
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 8), "Search didn't open"); shot("hitlist-search")
    }

    /// Your spots with none: one button, straight to logging.
    func testYourSpotsWithNone() {
        launch(["-dayOne", "-spotsList"])
        let log = app.buttons["Log your first spot"]
        XCTAssertTrue(log.waitForExistence(timeout: 20)); sleep(1); shot("spots-none")
        XCTAssertFalse(app.textFields.firstMatch.exists || text("0 spots").exists, "Something to search or count when there's nothing")
        log.tap()
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 8)); shot("spots-none-search")
    }

    /// The first spot ever, logged from Your spots: the finished card stays until it's closed, and the spot is there after.
    func testFirstLogFromYourSpots() {
        launch(["-dayOne", "-spotsList"])
        let first = app.buttons["Log your first spot"]
        XCTAssertTrue(first.waitForExistence(timeout: 20)); sleep(1); first.tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8)); field.tap(); field.typeText("Maxwell Food Centre")
        let found = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Maxwell'")).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 25), "Search found nothing"); sleep(2); found.tap()
        let way = app.buttons.matching(NSPredicate(format: "label CONTAINS \"I've been!\"")).firstMatch
        XCTAssertTrue(way.waitForExistence(timeout: 15), "No way to log it"); sleep(1); shot("first-place")
        way.tap()
        XCTAssertTrue(app.asksHowItWas(12)); sleep(1); shot("first-verdict")
        app.say("Would go back")
        sleep(1); shot("first-form"); app.saveLog()
        XCTAssertTrue(app.buttons["Share your card"].firstMatch.waitForExistence(timeout: 20), "No finished card"); sleep(6); shot("first-done")
        // The form is still counted behind the card, with a Done of its own.
        let done = app.buttons.matching(identifier: "Done").allElementsBoundByIndex.last(where: \.isHittable)
        XCTAssertNotNil(done, "The finished card left by itself")
        done?.tap(); sleep(2); shot("first-after")
        for _ in 0..<3 where app.buttons["Close"].firstMatch.exists { app.buttons["Close"].firstMatch.tap(); sleep(1) }
        XCTAssertFalse(app.buttons["Log your first spot"].exists, "Your spots still says there are none")
        XCTAssertTrue(text("Maxwell").waitForExistence(timeout: 8), "The first spot isn't in Your spots")
    }

    /// Day one in Polish at the largest text: nothing cut short, and no button off the side.
    func testDayOneInTheLargestText() throws {
        continueAfterFailure = true
        for (name, args) in [("home", []), ("friends", ["-tab", "friends"]), ("passport", ["-tab", "passport"]), ("ask", ["-tab", "ask"]), ("spots", ["-spotsList"]), ("hitlist", ["-hitlist"])] {
            launch(["-dayOne", "-AppleLanguages", "(pl)", "-AppleLocale", "pl_PL", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] + args)
            XCTAssertTrue(app.buttons.firstMatch.waitForExistence(timeout: 20)); sleep(4); shot("largest-pl-" + name)
            try app.performAccessibilityAudit(for: .textClipped) { issue in
                XCTFail("\(name): \(issue.compactDescription) \(issue.element?.label ?? "?")"); return true
            }
            app.terminate()
        }
    }

    /// Surprise me on day one finds something, and an empty Activity says so.
    func testSurpriseAndActivityOnDayOne() {
        launch(["-dayOne", "-surpriseResult"])
        sleep(12); shot("surprise-day-one")
        XCTAssertFalse(text("Nothing new").exists, "Surprise me is a dead end for somebody new")
        app.terminate()
        launch(["-dayOne", "-tab", "friends"])
        XCTAssertTrue(text("Compare your ratings with the critics.").waitForExistence(timeout: 20)); XCTAssertFalse(text("Arjun").exists, "Somebody's friend on an empty account")
    }

    /// The weekly note, tapped: the card of the newest place they loved, ready to send.
    func testWorthSharingOpensTheCard() {
        launch(["-worthSharing"])
        XCTAssertTrue(text("Bar Cicheti").waitForExistence(timeout: 20)); sleep(3); shot("worth-sharing")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Share' OR label CONTAINS 'Send'")).firstMatch.waitForExistence(timeout: 12), "No way to share it")
    }

    /// It has its own switch, and Growth counts who shares.
    func testSharingHasItsSwitchAndItsCount() {
        launch(["-profile"])
        let alerts = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Notifications'")).firstMatch
        XCTAssertTrue(alerts.waitForExistence(timeout: 20)); reach(alerts, "No notifications page"); alerts.tap()
        reach(text("Worth sharing"), "No switch for the weekly note"); shot("worth-sharing-switch")
        app.terminate()
        launch(["-profile", "-growthAdmin"])
        sleep(3); reach(text("Who shares a card"), "Growth doesn't count cards"); shot("growth-shares")
    }
}
