import XCTest

/// A half-filled form survives Chili being closed: it comes back once, saves one visit, and stays gone when it's saved or
/// thrown away. On the demo's spots; `-drafts` because the demo keeps none otherwise. Whose draft it is, is tested with two
/// accounts in SharedVisitUITests.
final class FormDraftUITests: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() { continueAfterFailure = false }

    /// The verdict, a dish on the list, one still in its field, and a photo.
    func testItComesBackOnce() {
        open(fresh: true)
        pick()
        photo()
        dishField().tap(); XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8)); sleep(1); app.typeText("Octopus\n"); sleep(1); app.typeText("Burrata"); sleep(1)
        close()

        open()
        XCTAssertTrue(app.staticTexts["Picked up where you left off."].waitForExistence(timeout: 10), "The form opened empty")
        XCTAssertTrue((verdict.value as? String ?? "").hasPrefix("Would go back"), "Got \(verdict.value ?? "nothing")")
        for d in ["Octopus", "Burrata"] { XCTAssertTrue(found(app.descendants(matching: .any).matching(NSPredicate(format: "value == %@", d)).firstMatch), "\(d) is gone") }
        XCTAssertTrue(found(app.buttons["Remove photo"].firstMatch), "The photo is gone")
        app.buttons["Log it"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 40), "It didn't save. On screen: \(app.buttons.allElementsBoundByIndex.prefix(30).map(\.label))"); sleep(4)
        close()

        open()
        empty("It came back after it was saved")
    }

    func testDiscardedStaysGone() {
        open(fresh: true)
        pick(); close()
        open()
        XCTAssertTrue(app.staticTexts["Picked up where you left off."].waitForExistence(timeout: 10))
        app.buttons["Cancel"].firstMatch.tap()
        app.buttons["Discard changes"].firstMatch.tap2()
        sleep(1); close()
        open()
        empty("It came back after it was thrown away")
    }

    /// Opened and closed without a word: nothing is kept.
    func testNothingTypedKeepsNothing() {
        open(fresh: true); close(); open()
        empty("A draft of nothing")
    }

    // MARK: -

    private func open(fresh: Bool = false) {
        app = XCUIApplication()
        app.launchArguments = (fresh ? ["-freshStart"] : []) + ["-demo", "-drafts", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9", "-place", "cicheti", "-log"]
        app.launch()
        XCTAssertTrue(app.buttons["Log it"].firstMatch.waitForExistence(timeout: 20)); XCTAssertTrue(verdict.waitForExistence(timeout: 8)); sleep(1)
    }
    /// Out to the Home Screen, then closed for good, as iOS does when it wants the memory.
    private func close() { XCUIDevice.shared.press(.home); sleep(3); app.terminate() }

    private var verdict: XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Verdict'")).firstMatch }
    private func pick() {
        verdict.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.76)).tap(); sleep(1)
        XCTAssertTrue((verdict.value as? String ?? "").hasPrefix("Would go back"))
    }
    private func empty(_ why: String) {
        XCTAssertFalse(app.staticTexts["Picked up where you left off."].waitForExistence(timeout: 3), why)
        XCTAssertEqual(verdict.value as? String, "Not picked yet", why)
    }
    private func dishField() -> XCUIElement {
        let f = app.textFields.matching(NSPredicate(format: "label IN {'Add a dish', 'The dish'} OR label CONTAINS 'dish'")).firstMatch
        for _ in 0..<8 where !(f.exists && f.isHittable && f.frame.maxY < app.frame.height * 0.8) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(f.exists, "Nowhere to put a dish")
        return f
    }
    private func photo() {
        let add = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Add photos or videos'")).firstMatch
        XCTAssertTrue(found(add)); add.tap()
        let photo = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo,' OR identifier == 'PXGGridLayout-Info'")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 75), "No photos to pick from. On screen: \(app.debugDescription.split(separator: "\n").filter { $0.contains("label:") }.suffix(25).joined(separator: " | "))"); sleep(2)
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(1)
        // The picker's tick is named differently from one iOS to the next: it sits level with Photos | Collections, at the right.
        let level = app.buttons["Collections"].firstMatch
        XCTAssertTrue(level.waitForExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.width * 0.9, dy: level.frame.midY)).tap()
        XCTAssertTrue(app.buttons["Remove photo"].firstMatch.waitForExistence(timeout: 20), "The photo never came in"); sleep(2)
        for _ in 0..<6 { app.swipeDown() }
    }
    private func found(_ e: XCUIElement) -> Bool {
        for _ in 0..<10 where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow) }
        return e.exists
    }
}

private extension XCUIElement {
    func tap2() { XCTAssertTrue(waitForExistence(timeout: 5)); tap() }
}
