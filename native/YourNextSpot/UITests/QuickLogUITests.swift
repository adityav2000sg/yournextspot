import XCTest

/// Log it: the place and the day filled in, the whole form open from the start, one button that saves it. Runs on the demo's
/// spots with `-here` standing in for where you are; nothing reaches the server.
///
///     TEST_RUNNER_LOG_OUT=/some/folder keeps a picture of every step.
final class QuickLogUITests: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() { continueAfterFailure = false }

    // MARK: Naming the place

    /// At the table: it knows the place, and everything there is to say is on the page before a word is said. Only how it was is needed.
    func testTheWholeFormIsThere() {
        launch(here: "cicheti")
        logIt()
        XCTAssertTrue(app.asksHowItWas(8), "It didn't name the place by itself")
        sleep(1); shot("1-form")
        let slider = app.verdictSlider
        XCTAssertNotNil(slider, "The slider isn't on the first screen")
        XCTAssertLessThanOrEqual(slider?.frame.maxY ?? 9999, app.frame.height, "The slider runs off the first screen")
        XCTAssertEqual(slider?.value as? String, "Not picked yet", "A verdict was picked for them")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Today'")).firstMatch.exists, "It doesn't say when")
        for part in ["Who came along?", "Add photos", "What did you order?", "The bill", "Your notes", "What was the occasion?", "The vibe"] {
            let t = app.staticTexts[part].firstMatch
            for _ in 0..<8 where !(t.exists && t.isHittable) { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(t.exists, "\(part) isn't on the form before a verdict"); sleep(1); shot("1-" + part)
        }
        XCTAssertTrue(save.isHittable, "Log it isn't in reach at the end of the form")
        for _ in 0..<10 where app.verdictSlider == nil { app.swipeDown(velocity: .fast) }
        app.say("Would go back"); sleep(1); shot("2-rated")
        XCTAssertTrue(app.staticTexts["Your notes"].exists || app.staticTexts["Who came along?"].exists, "The form changed under the verdict")
        save.tap()
        shared("3-card")
        closeCard()
        XCTAssertTrue(app.buttons["Log it"].firstMatch.waitForExistence(timeout: 8)); sleep(1)
        XCTAssertTrue(app.buttons["Log it"].firstMatch.isHittable, "Done didn't go home"); shot("4-home")
    }

    /// Slid and let go: the form says what it was let go on, and it can still be changed.
    func testSlideAndChangeYourMind() {
        launch(here: "cicheti")
        logIt()
        XCTAssertTrue(app.asksHowItWas(8)); sleep(1)
        app.verdictSpot("Never again").press(forDuration: 0.1, thenDragTo: app.verdictSpot("Obsessed"), withVelocity: .slow, thenHoldForDuration: 0.6)
        sleep(1); XCTAssertTrue(verdictIs("Obsessed"), "Not the one it was let go on")
        app.say("Meh"); sleep(1); XCTAssertTrue(verdictIs("Meh"), "It can't be changed before it's saved")
    }

    /// The day is one line at the top, and Change opens the calendar and the time of day.
    func testAnotherDay() {
        launch(here: "cicheti")
        logIt()
        let change = app.buttons["Change the day"].firstMatch
        XCTAssertTrue(change.waitForExistence(timeout: 8)); change.tap()
        XCTAssertTrue(app.datePickers.firstMatch.waitForExistence(timeout: 5), "No calendar"); sleep(1); shot("day")
    }

    /// Two on one spot: it asks which, and takes the one you say.
    func testTwoPlacesOnOneSpot() {
        launch(here: "cicheti,kiln")
        logIt()
        XCTAssertTrue(app.staticTexts["Which place?"].waitForExistence(timeout: 8) && app.staticTexts["Near you now"].waitForExistence(timeout: 8), "It guessed")
        XCTAssertLessThan(app.buttons["Search for a place"].frame.minY, app.staticTexts["Near you now"].frame.minY, "The search isn't first")
        XCTAssertFalse(app.asksHowItWas(0), "A verdict before there's a place"); sleep(1); shot("mall")
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Kiln'")).firstMatch.tap()
        XCTAssertTrue(app.asksHowItWas(5))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Kiln'")).firstMatch.exists, "Not the one that was tapped")
    }

    /// On the sofa after dinner out: last night's booking is there to tap, and it's logged for last night.
    func testWhereWereYou() {
        launch(here: "none", ["-pending", "1"])
        logIt()
        XCTAssertTrue(app.staticTexts["Where were you?"].waitForExistence(timeout: 8)); sleep(1); shot("where")
        XCTAssertTrue(app.staticTexts["On your Hit list"].exists, "Nothing but one place on the page")
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Last night'")).firstMatch.tap()
        XCTAssertTrue(app.asksHowItWas(5))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Yesterday'")).firstMatch.exists, "Not on the day it was"); shot("where-ask")
    }

    /// Nothing to go on: straight to the search, and closing that closes Log it.
    func testNothingToGoOn() {
        launch(here: "none")
        logIt()
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 8), "No search"); shot("search")
        app.buttons["Close"].firstMatch.tap(); sleep(1)
        XCTAssertTrue(app.buttons["Log it"].firstMatch.isHittable)
    }

    /// The wrong place: find another, and closing the search comes back to the form, with what was said still on it.
    func testFindAnotherAndBack() {
        launch(here: "cicheti")
        logIt()
        app.say("Solid"); sleep(1)
        let other = app.buttons["Change place"].firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 8)); other.tap()
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 5)); sleep(1); shot("another")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.asksHowItWas(5), "Closing the search lost the form"); sleep(1)
        XCTAssertTrue(verdictIs("Solid"), "Closing the search lost the verdict")
    }

    // MARK: Saved

    /// Logged already today: it says so before a verdict, and still lets you.
    func testTwiceInOneDay() {
        launch(here: "cicheti")
        logIt()
        app.say("Solid"); sleep(1)
        save.tap(); shared(nil); closeCard(); sleep(8)
        logIt()
        XCTAssertTrue(app.staticTexts["You logged this today. Add to that visit?"].waitForExistence(timeout: 8)); sleep(1); shot("twice")
        XCTAssertFalse(app.asksHowItWas(0), "It took a second verdict without asking")
        app.buttons["Log separately"].tap()
        XCTAssertTrue(app.asksHowItWas())
    }

    /// A friend, a photo and a dish on the form. Log it ends on the card to share, which has nothing
    /// left to fill in, and all of it is on the visit after.
    func testTheRestOfTheForm() {
        launch(here: "cicheti")
        logIt()
        app.say("Would go back"); sleep(1)
        let face = app.buttons["Priya"].firstMatch
        show(face); face.tap()
        XCTAssertTrue(app.staticTexts["Priya will get a notification to add their own rating."].waitForExistence(timeout: 3)); XCTAssertTrue(face.isSelected); shot("friend")

        let add = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Add photos or videos'")).firstMatch
        // Apple's note about private access belongs to Apple's own window, never to our form.
        show(add); shot("photos")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'Private Access'")).firstMatch.exists, "Apple's note is on the form")
        add.tap()
        let photo = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo,' OR identifier == 'PXGGridLayout-Info'")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 75), "No photos to pick from. On screen: \(app.debugDescription.split(separator: "\n").filter { $0.contains("label:") }.suffix(25).joined(separator: " | "))"); sleep(2); shot("picker")
        XCTAssertFalse(app.alerts.firstMatch.exists || XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.exists, "It asked for the library")
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(1)
        let level = app.buttons["Collections"].firstMatch
        XCTAssertTrue(level.waitForExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.width * 0.9, dy: level.frame.midY)).tap()
        XCTAssertTrue(app.buttons["Remove photo"].firstMatch.waitForExistence(timeout: 20), "The photo never came in"); shot("photo")

        let dish = app.textFields.matching(NSPredicate(format: "label IN {'Add a dish', 'The dish'} OR label CONTAINS 'dish'")).firstMatch
        for _ in 0..<12 where !(dish.exists && dish.isHittable && dish.frame.maxY < app.frame.height * 0.8) { app.swipeUp(velocity: .slow) }
        dish.tap(); XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8)); sleep(1); dish.typeText("Burrata\n"); sleep(1); shot("dish")
        // Out of the next row's field, so the bar with Log it is back.
        for _ in 0..<3 where app.keyboards.firstMatch.exists { app.swipeDown(velocity: .fast); sleep(1) }
        save.tap()
        shared("card")
        let asks = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Add one' OR label CONTAINS 'Add photos'")).allElementsBoundByIndex.filter(\.isHittable)
        XCTAssertTrue(asks.isEmpty, "The card to share still asks for something: \(asks.map(\.label))")
        closeCard(); sleep(2)

        logIt()
        let again = app.buttons["Add to that visit"]
        XCTAssertTrue(again.waitForExistence(timeout: 10), "It wasn't saved"); again.tap()
        XCTAssertTrue(app.navigationBars["Edit visit"].waitForExistence(timeout: 8)); sleep(1)
        XCTAssertTrue(app.buttons["Priya"].firstMatch.isSelected, "Priya isn't on the visit")
        let kept = app.textFields.matching(NSPredicate(format: "value == 'Burrata'")).firstMatch
        for _ in 0..<10 where !kept.exists { app.swipeUp() }
        XCTAssertTrue(kept.exists, "The dish isn't on the visit")
        for _ in 0..<6 where !app.buttons["Remove photo"].firstMatch.exists { app.swipeUp() }
        XCTAssertTrue(app.buttons["Remove photo"].firstMatch.exists, "The photo isn't on the visit")
    }

    /// Closed with something on it: it asks, and Discard saves nothing. Saved, Undo is on the page behind and takes it back.
    func testDiscardAndUndo() {
        launch(here: "cicheti")
        logIt()
        app.say("Solid"); sleep(1)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Discard your changes?"].waitForExistence(timeout: 6), "It didn't ask"); sleep(1); shot("discard")
        app.buttons["Discard changes"].firstMatch.tap(); sleep(2)
        logIt()
        XCTAssertTrue(app.asksHowItWas(8)); XCTAssertFalse(app.buttons["Log separately"].exists, "Discard saved it")
        app.say("Solid"); sleep(1); save.tap(); shared(nil); closeCard()
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 8), "No way back once it's closed"); shot("closed"); undo.tap(); sleep(2)
        logIt()
        XCTAssertTrue(app.asksHowItWas(8)); XCTAssertFalse(app.buttons["Log separately"].exists, "Undo left the visit")
    }

    /// Logged here already today: into that visit, with everything on it.
    private func addToIt() {
        let add = app.buttons["Add to that visit"]
        XCTAssertTrue(add.waitForExistence(timeout: 8), "The visit is gone"); add.tap()
        XCTAssertTrue(app.navigationBars["Edit visit"].waitForExistence(timeout: 8)); sleep(1)
    }

    // MARK: Half-way, twice, and no signal

    /// Swiped away before a verdict: nothing is saved, and Log it opens on the question again.
    func testSwipedAwaySavesNothing() {
        launch(here: "cicheti")
        logIt()
        XCTAssertTrue(app.asksHowItWas()); sleep(1)
        let bar = app.navigationBars["Log it"].firstMatch
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        sleep(2); XCTAssertFalse(app.asksHowItWas(0), "It didn't swipe away")
        logIt()
        XCTAssertTrue(app.asksHowItWas(), "Something was saved")
        XCTAssertFalse(app.buttons["Log separately"].exists, "Something was saved")
    }

    /// Two quick taps on Log it are one visit: one Undo and there's none.
    func testTappedTwiceIsOneVisit() {
        launch(here: "cicheti")
        logIt()
        app.say("Solid"); sleep(1); save.doubleTap()
        shared(nil); closeCard()
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 8)); undo.tap(); sleep(2)
        logIt(); XCTAssertTrue(app.asksHowItWas(8))
        XCTAssertFalse(app.buttons["Log separately"].exists, "The second tap made a second visit")
    }

    /// Out to another app and back with the form half filled: still there.
    func testLeavingHalfWay() {
        launch(here: "cicheti")
        logIt()
        XCTAssertTrue(app.asksHowItWas()); app.say("Solid"); sleep(1)
        XCUIDevice.shared.press(.home); sleep(2); app.activate(); sleep(2)
        XCTAssertTrue(verdictIs("Solid"), "Leaving lost the verdict")
    }

    /// No signal and nothing of yours around: the verdict is kept, and its name is asked for once you're back online.
    func testNoSignal() {
        launch(here: "nowhere", ["-offline"])
        logIt()
        XCTAssertTrue(app.staticTexts["You're offline, but you can still log"].waitForExistence(timeout: 8)); sleep(1); shot("offline")
        app.say("Would go back")
        XCTAssertTrue(app.staticTexts["You're offline, but you can still log"].waitForNonExistence(timeout: 5), "It didn't close")
        app.terminate()
        launch(here: "nowhere")
        let ask = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Which place was it?'")).firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 20), "The verdict was lost")
        show(ask); ask.tap()
        let forget = app.buttons["Forget it"]
        XCTAssertTrue(app.staticTexts["Which one was it?"].waitForExistence(timeout: 20)); sleep(1); shot("named-later")
        show(forget); forget.tap()
        XCTAssertTrue(ask.waitForNonExistence(timeout: 8), "It's still asking")
    }

    /// Bars on the phone and nothing getting through: the same way on as with no signal, not a search that can't find anything.
    func testBarsButNothingGetsThrough() {
        launch(here: "nowhere", ["-deadLine"])
        logIt()
        XCTAssertTrue(app.staticTexts["You're offline, but you can still log"].waitForExistence(timeout: 8)); sleep(1); shot("dead-line")
        app.say("Would go back")
        XCTAssertTrue(app.staticTexts["You're offline, but you can still log"].waitForNonExistence(timeout: 5), "It didn't close")
        app.terminate()
        launch(here: "nowhere")
        let ask = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Which place was it?'")).firstMatch
        XCTAssertTrue(ask.waitForExistence(timeout: 20), "The verdict was lost")
        show(ask); ask.tap()
        let forget = app.buttons["Forget it"]
        XCTAssertTrue(app.staticTexts["Which one was it?"].waitForExistence(timeout: 20))
        show(forget); forget.tap()
        XCTAssertTrue(ask.waitForNonExistence(timeout: 8), "It's still asking")
    }

    /// The search on a line like that: another way on while it's still looking, and never "nothing called that".
    func testSearchWithBarsButNothingGetsThrough() {
        launch(here: "nowhere", ["-deadLine", "-search", "-q", "Qwistleby"])
        XCTAssertTrue(app.staticTexts["Can't find it?"].waitForExistence(timeout: 30)); shot("dead-search-slow")
        XCTAssertTrue(app.staticTexts["You're offline"].waitForExistence(timeout: 60)); shot("dead-search")
        XCTAssertFalse(app.staticTexts["We couldn't find a place with that name."].exists)
    }

    // MARK: Large text

    /// The largest text Chili shows: the verdicts stack, and both taps are still there.
    func testLargestText() {
        launch(here: "cicheti", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        logIt()
        XCTAssertTrue(app.asksHowItWas(8)); sleep(1); shot("large-ask")
        for _ in 0..<4 where app.verdictSlider == nil && onScreen("Would go back") == nil { app.swipeUp(velocity: .slow) }
        app.say("Would go back"); sleep(1); shot("large-said")
        XCTAssertTrue(save.isHittable)
        for i in 0..<4 { app.swipeUp(velocity: .slow); sleep(1); shot("large-\(i)") }
    }

    /// The same form at the very largest text iOS has, opened again and again: on 30 December 2026 a test lost touch with Chili
    /// here for six minutes, once. Up, down and a verdict each time, and no round may take long.
    func testLargestTextNeverFreezes() {
        launch(here: "cicheti", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        var took: [Int] = []
        for round in 1...8 {
            let from = Date.now
            logIt()
            XCTAssertTrue(app.asksHowItWas(20), "Round \(round): the form never came")
            for _ in 0..<4 { app.swipeUp() }
            for _ in 0..<4 { app.swipeDown() }
            took.append(Int(Date.now.timeIntervalSince(from)))
            app.terminate(); app.launch()
        }
        print("LARGEST TEXT, seconds a round: \(took)")
        XCTAssertLessThan(took.max() ?? 0, 90, "It stood still: \(took)")
    }

    // MARK: -

    private func launch(here: String, _ more: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-here", here] + more
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
    }

    private func logIt() {
        let b = app.buttons["Log it"].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 20), "Home never came"); sleep(1)
        show(b); b.tap()
    }

    /// The verdict in front: Home can have a question of its own behind the sheet, with the same five.
    private func onScreen(_ name: String) -> XCUIElement? {
        app.buttons.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex.last(where: \.isHittable)
    }

    /// The one button that saves it, at the foot of the sheet. Home has one of the same name behind it.
    private var save: XCUIElement { let all = app.buttons.matching(identifier: "Log it"); return all.allElementsBoundByIndex.last(where: \.isHittable) ?? all.firstMatch }

    /// The form is still counted behind the card, with a Done of its own: this is the one that can be tapped.
    private var doneOnCard: XCUIElement? { app.buttons.matching(identifier: "Done").allElementsBoundByIndex.last(where: \.isHittable) }
    /// Taps where the card's Done is, as a finger would, and the card has to go. When it doesn't, it says what's in the way.
    private func closeCard() {
        let all = app.buttons.matching(identifier: "Done").allElementsBoundByIndex
        let done = doneOnCard ?? all.last
        let seen = all.map { "\($0.frame) \($0.isHittable)" }.joined(separator: "; ") + " of \(app.frame), alerts \(app.alerts.count + XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.count), " + app.buttons.allElementsBoundByIndex.map { "\($0.label) \(Int($0.frame.minY)) \($0.isHittable)" }.joined(separator: " | ")
        done?.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Share your card"].firstMatch.waitForNonExistence(timeout: 8), "Done on the card did nothing. Before the tap: \(seen)")
    }

    /// The card to share, after Log it.
    private func shared(_ name: String?) {
        XCTAssertTrue(app.buttons["Share your card"].firstMatch.waitForExistence(timeout: 20), "No card to share at the end. Can be tapped: \(app.buttons.allElementsBoundByIndex.filter(\.isHittable).map(\.label).joined(separator: " | ")). Said: \(app.staticTexts.allElementsBoundByIndex.filter(\.isHittable).map(\.label).joined(separator: " | ")). Keyboard: \(app.keyboards.count)")
        sleep(4); if let name { shot(name) }
        // The card's buttons come in last, and a slow Mac can take its time over that.
        for _ in 0..<12 where doneOnCard == nil { sleep(1) }
        XCTAssertTrue(app.buttons["Done"].firstMatch.exists, "No Done on the card")
    }

    private func verdictIs(_ word: String) -> Bool { (app.verdictSlider?.value as? String ?? "").hasPrefix(word) }

    private func show(_ e: XCUIElement) {
        for _ in 0..<8 where !(e.exists && e.isHittable && e.frame.maxY < app.frame.height - 130) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(e.exists, "\(e) isn't there")
    }

    private func shot(_ name: String) {
        guard let out = ProcessInfo.processInfo.environment["LOG_OUT"] else { return }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }
}
