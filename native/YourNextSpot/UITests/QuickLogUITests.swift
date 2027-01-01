import XCTest

/// Log it in two taps: Log it, then how it was. Runs on the demo's spots with `-here` standing in for where you are;
/// nothing reaches the server.
///
///     TEST_RUNNER_LOG_OUT=/some/folder keeps a picture of every step.
final class QuickLogUITests: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() { continueAfterFailure = false }

    // MARK: Naming the place

    /// At the table: it knows the place, the verdict saves it and the form carries on in the same sheet. Done, the card to share, and home.
    func testTwoTapsAtTheTable() {
        launch(here: "cicheti")
        logIt()
        XCTAssertTrue(app.asksHowItWas(8), "It didn't name the place by itself")
        sleep(1); shot("1-ask")
        let slider = app.verdictSlider
        XCTAssertNotNil(slider, "The slider isn't on the first screen")
        XCTAssertLessThanOrEqual(slider?.frame.maxY ?? 9999, app.frame.height, "The slider runs off the first screen")
        XCTAssertEqual(slider?.value as? String, "Not picked yet", "A verdict was picked for them")
        app.say("Would go back")
        saved("2-saved")
        XCTAssertTrue(app.buttons["Undo"].exists, "No way back after the verdict")
        XCTAssertFalse(app.buttons["Share your card"].exists, "The card to share came up before Done")
        app.swipeUp(velocity: .slow); sleep(1); shot("2-saved-below"); app.swipeUp(velocity: .slow); sleep(1); shot("2-saved-further")
        app.buttons["Done"].firstMatch.tap()
        shared("2-card")
        closeCard()
        XCTAssertTrue(app.buttons["Log it"].firstMatch.waitForExistence(timeout: 8)); sleep(1)
        XCTAssertTrue(app.buttons["Log it"].firstMatch.isHittable, "Done didn't go home"); shot("3-home")
    }

    /// Slid and let go: that saves it, and the form says what it was let go on. Nothing is saved while the finger is down.
    func testSlideAndLetGo() {
        launch(here: "cicheti")
        logIt()
        XCTAssertTrue(app.asksHowItWas(8)); sleep(1)
        app.verdictSpot("Never again").press(forDuration: 0.1, thenDragTo: app.verdictSpot("Obsessed"), withVelocity: .slow, thenHoldForDuration: 0.6)
        saved("slid")
        XCTAssertTrue(verdictIs("Obsessed"), "Not the one it was let go on")
        undo()
        XCTAssertEqual(app.verdictSlider?.value as? String, "Not picked yet", "Undo kept the verdict")
    }

    /// The first slide on a card that's still asking, without a pause at the end: what's saved is where the finger let go, fast or slow.
    func testEverySlideSavesWhereItLetGo() {
        launch(here: "cicheti")
        logIt()
        let slow = XCUIGestureVelocity(90)   // the whole card in over two seconds
        let slides: [(String, String, XCUIGestureVelocity)] = [
            ("Never again", "Obsessed", slow), ("Meh", "Obsessed", .fast), ("Obsessed", "Never again", slow),
            ("Would go back", "Never again", .fast), ("Never again", "Solid", slow), ("Obsessed", "Solid", .fast),
        ]
        for (from, to, speed) in slides {
            XCTAssertTrue(app.asksHowItWas(8)); sleep(1)
            XCTAssertEqual(app.verdictSlider?.value as? String, "Not picked yet")
            app.verdictSpot(from).press(forDuration: 0, thenDragTo: app.verdictSpot(to), withVelocity: speed, thenHoldForDuration: 0)
            saved("slide-\(from)-\(to)")
            XCTAssertTrue(verdictIs(to), "Slid from \(from) to \(to), and something else was saved")
            undo()
        }
    }

    /// Two on one spot: it asks which, and takes the one you say.
    func testTwoPlacesOnOneSpot() {
        launch(here: "cicheti,kiln")
        logIt()
        XCTAssertTrue(app.staticTexts["Which one are you at?"].waitForExistence(timeout: 8), "It guessed")
        XCTAssertFalse(app.asksHowItWas(0), "A verdict before there's a place"); sleep(1); shot("mall")
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Kiln'")).firstMatch.tap()
        XCTAssertTrue(app.asksHowItWas(5))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Kiln.'")).firstMatch.exists, "Not the one that was tapped")
    }

    /// On the sofa after dinner out: last night's booking is there to tap, and it's logged for last night.
    func testWhereWereYou() {
        launch(here: "none", ["-pending", "1"])
        logIt()
        XCTAssertTrue(app.staticTexts["Where were you?"].waitForExistence(timeout: 8)); sleep(1); shot("where")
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

    /// The wrong place: find another, and closing the search comes back to the question.
    func testFindAnotherAndBack() {
        launch(here: "cicheti")
        logIt()
        let other = app.buttons["Find another place"]
        XCTAssertTrue(other.waitForExistence(timeout: 8))
        for _ in 0..<3 where !other.isHittable { app.swipeUp() }
        other.tap()
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 5)); sleep(1); shot("another")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.asksHowItWas(5), "Closing the search lost the question")
    }

    // MARK: After the verdict

    /// Undo takes the visit back and asks again; the second verdict is the one that counts.
    func testUndoAsksAgain() {
        launch(here: "cicheti")
        logIt()
        app.say("Never again")
        saved(nil)
        let face = app.buttons["Priya"].firstMatch
        show(face); face.tap(); sleep(1)
        undo()
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'You logged this today'")).firstMatch.exists, "It's still logged"); sleep(1); shot("undone")
        app.say("Obsessed")
        saved(nil)
        XCTAssertTrue(verdictIs("Obsessed"))
        show(face); XCTAssertFalse(face.isSelected, "Somebody from the undone one is on it")
    }

    /// Logged already today: it says so before a verdict, and still lets you.
    func testTwiceInOneDay() {
        launch(here: "cicheti")
        logIt()
        app.say("Solid")
        saved(nil); app.buttons["Done"].firstMatch.tap(); shared(nil); closeCard(); sleep(2)
        logIt()
        XCTAssertTrue(app.staticTexts["You logged this today. Add to that visit?"].waitForExistence(timeout: 8)); sleep(1); shot("twice")
        XCTAssertFalse(app.asksHowItWas(0), "It took a second verdict without asking")
        app.buttons["Log separately"].tap()
        XCTAssertTrue(app.asksHowItWas())
    }

    /// The rest of the form, in the same sheet: a friend, a photo and a dish. Done ends on the card to share, which has nothing
    /// left to fill in, and all of it is on the visit after.
    func testTheRestOfTheForm() {
        launch(here: "cicheti")
        logIt()
        app.say("Would go back")
        saved("form")
        let face = app.buttons["Priya"].firstMatch
        show(face); face.tap()
        XCTAssertTrue(app.staticTexts["Priya will get a notification to add their own rating."].waitForExistence(timeout: 3)); XCTAssertTrue(face.isSelected); shot("friend")

        let add = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Add photos or videos'")).firstMatch
        // Apple's note about private access belongs to Apple's own window, never to our form.
        show(add); shot("photos")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'Private Access'")).firstMatch.exists, "Apple's note is on the form")
        add.tap()
        let photo = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo,' OR identifier == 'PXGGridLayout-Info'")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 20), "No photos to pick from"); sleep(2); shot("picker")
        XCTAssertFalse(app.alerts.firstMatch.exists || XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.exists, "It asked for the library")
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(1)
        let level = app.buttons["Collections"].firstMatch
        XCTAssertTrue(level.waitForExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.width * 0.9, dy: level.frame.midY)).tap()
        XCTAssertTrue(app.buttons["Remove photo"].firstMatch.waitForExistence(timeout: 20), "The photo never came in"); shot("photo")

        let dish = app.textFields.matching(NSPredicate(format: "label IN {'Add a dish', 'The dish'} OR label CONTAINS 'dish'")).firstMatch
        for _ in 0..<12 where !(dish.exists && dish.isHittable && dish.frame.maxY < app.frame.height * 0.8) { app.swipeUp(velocity: .slow) }
        dish.tap(); XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8)); sleep(1); dish.typeText("Burrata\n"); sleep(1); shot("dish")
        // Out of the next row's field, so the bar with Done is back.
        for _ in 0..<3 where app.keyboards.firstMatch.exists { app.swipeDown(velocity: .fast); sleep(1) }
        app.buttons["Done"].firstMatch.tap()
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

    /// Closed straight after the verdict: it's saved, there's no card, and Undo is on the page behind.
    func testClosedAfterTheVerdict() {
        launch(here: "cicheti")
        logIt()
        app.say("Solid")
        saved(nil)
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Undo"].firstMatch.waitForExistence(timeout: 5), "No way back once it's closed"); shot("closed")
        XCTAssertFalse(app.buttons["Share your card"].exists, "A card nobody asked for")
        XCTAssertTrue(app.buttons["Undo"].firstMatch.waitForNonExistence(timeout: 12)); logIt()
        XCTAssertTrue(app.buttons["Add to that visit"].waitForExistence(timeout: 8), "Closing it lost the visit")
    }

    /// Something added and then closed: it asks whether to keep that. Discard leaves the visit as the verdict made it; Keep,
    /// here after a pull down, saves it and goes home without the card to share.
    func testClosedWithSomethingAdded() {
        launch(here: "cicheti")
        logIt()
        app.say("Solid")
        saved(nil)
        let face = app.buttons["Priya"].firstMatch
        show(face); face.tap(); sleep(1)
        app.buttons["Close"].firstMatch.tap()
        asksToKeep("keep-x"); app.buttons["Discard"].firstMatch.tap(); sleep(7)
        logIt(); addToIt()
        XCTAssertFalse(face.isSelected, "Discard kept Priya")
        app.buttons["Cancel"].firstMatch.tap(); sleep(2)

        logIt()
        XCTAssertTrue(app.buttons["Log separately"].waitForExistence(timeout: 8)); app.buttons["Log separately"].tap()
        app.say("Would go back")
        saved(nil)
        show(face); face.tap(); sleep(1)
        for _ in 0..<3 { app.swipeDown(velocity: .fast) }
        app.navigationBars["Logged"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        asksToKeep("keep-pulled"); app.buttons["Keep"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Logged"].waitForNonExistence(timeout: 8), "Keep didn't close it"); sleep(1); shot("kept")
        XCTAssertFalse(app.buttons["Share your card"].exists, "A card nobody asked for")
        sleep(6); logIt(); addToIt()
        XCTAssertTrue(face.isSelected, "Keep lost Priya")
    }

    private func asksToKeep(_ name: String) {
        XCTAssertTrue(app.staticTexts["Keep what you added?"].waitForExistence(timeout: 6), "It didn't ask"); sleep(1); shot(name)
        XCTAssertTrue(app.staticTexts["Your visit is already saved."].exists)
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

    /// Two quick taps on a verdict are one visit: one Undo and there's none.
    func testTappedTwiceIsOneVisit() {
        launch(here: "cicheti")
        logIt()
        app.verdictSpot("Solid").doubleTap()
        saved(nil)
        undo()
        XCTAssertFalse(app.buttons["Log separately"].exists, "The second tap made a second visit")
    }

    /// Out to another app and back between the two taps: still the same question, and one visit.
    func testLeavingBetweenTheTaps() {
        launch(here: "cicheti")
        logIt()
        XCTAssertTrue(app.asksHowItWas())
        XCUIDevice.shared.press(.home); sleep(2); app.activate()
        app.say("Solid")
        XCUIDevice.shared.press(.home); sleep(2); app.activate()   // and straight after the verdict
        saved(nil)
        undo()
        XCTAssertFalse(app.buttons["Log separately"].exists, "Leaving made a second visit")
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
        for _ in 0..<4 where onScreen("Would go back") == nil { app.swipeUp(velocity: .slow) }
        app.say("Would go back")
        saved("large-saved")
        XCTAssertTrue(app.buttons["Undo"].firstMatch.isHittable)
        for i in 0..<4 { app.swipeUp(velocity: .slow); sleep(1); shot("large-\(i)") }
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

    /// The verdict saved it, and the rest of the form is there in the same sheet.
    private func saved(_ name: String?) {
        XCTAssertTrue(app.staticTexts["Saved. Add anything you like, or just tap Done."].waitForExistence(timeout: 10), "The verdict didn't save it")
        sleep(1); if let name { shot(name) }
        XCTAssertTrue(app.buttons["Done"].firstMatch.isHittable)
    }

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

    /// The card to share, after Done.
    private func shared(_ name: String?) {
        XCTAssertTrue(app.buttons["Share your card"].firstMatch.waitForExistence(timeout: 20), "No card to share at the end")
        sleep(4); if let name { shot(name) }
        // The card's buttons come in last, and a slow Mac can take its time over that.
        for _ in 0..<12 where doneOnCard == nil { sleep(1) }
        XCTAssertTrue(app.buttons["Done"].firstMatch.exists, "No Done on the card")
    }

    private func undo() {
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Saved. Add anything you like, or just tap Done."].waitForNonExistence(timeout: 8), "Undo left the form open")
        XCTAssertTrue(app.asksHowItWas(8), "Undo didn't go back to the question"); sleep(1)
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
