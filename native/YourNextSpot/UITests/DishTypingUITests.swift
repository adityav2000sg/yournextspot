import XCTest

/// Dishes typed one after the other without waiting: every word is on the list, however fast the thumbs go.
/// The keys go in at a set speed, which typeText can't do, so this asks the test runner's own event writer for it.
final class DishTypingUITests: XCTestCase {
    private var app: XCUIApplication!
    private let dishes = ["Wagyu sando", "Miso corn", "Black cod rice", "Yuzu tart", "Green tea ice", "Crab on toast"]

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-api", "http://localhost:8111", "-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "1.3.6", "-place", "cicheti", "-log"]
        app.launch()
    }

    func testEightASecond() { type(8) }
    func testTwelveASecond() { type(12) }
    func testTwentyASecond() { type(20) }
    func testFortyASecond() { type(40) }

    /// The same on the keyboard's own keys, so it corrects and suggests as it does for a person: a touch every 160, 110 and 70 ms.
    func testThumbs() { thumbs(0.16) }
    func testFastThumbs() { thumbs(0.11) }
    func testTwoVeryFastThumbs() { thumbs(0.07) }
    private func thumbs(_ gap: Double) {
        field(); tap(dishes.joined(separator: "\n") + "\n", gap); sleep(2)
        // A busy Mac is still taking the last touches: a dish that's really lost never turns up.
        for _ in 0..<8 where rows().count < dishes.count { sleep(1) }
        shot("thumbs \(Int(gap * 1000))")
        let got = rows(); print("DISHES thumbs \(Int(gap * 1000)) ms:", got)
        inView("thumbs")
        XCTAssertEqual(got.count, dishes.count, "\(got), and in the field: \(app.textFields["Add a dish"].firstMatch.value ?? "nothing")")
        for (d, g) in zip(dishes, got) { XCTAssertEqual(g.split(separator: " ").count, d.split(separator: " ").count, "\(d) became \(g)") }
    }

    /// All at once, as when the phone stutters and hands over a second's letters together: a redraw never wipes them.
    func testABurstAfterReturn() {
        field()
        for d in dishes { keys(d + "\n", 500) }
        sleep(2); shot("burst"); let got = rows(); print("DISHES burst:", got)
        XCTAssertEqual(got.map { $0.lowercased() }, dishes.map { $0.lowercased() }); inView("burst")
    }
    /// The star says what it's for, and once it's on, where that dish turns up. The notes say who reads them.
    func testTheStarSaysWhatItDoes() {
        field(); app.typeText("Burrata\n"); sleep(1)
        let line = app.staticTexts["dish.star"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 5)); XCTAssertEqual(line.label, "Tap the star on a dish to make it a favourite.")
        let star = app.buttons["Favourite dish"].firstMatch
        for _ in 0..<4 where !star.isHittable { app.swipeDown(velocity: .slow) }
        star.tap(); sleep(1); shot("starred")
        XCTAssertTrue(line.label.hasPrefix("Burrata is a favourite. It's in your Passport, under What you order"), line.label)
        let who = app.staticTexts["log.notes.who"].firstMatch
        for _ in 0..<8 where !(who.exists && who.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(who.label.hasSuffix("can read this."), who.label); shot("who reads the notes")
    }
    /// Straight from typing to Log it, no Return: the last dish and your own word for the vibe are on the visit.
    func testStillTypingWhenYouLogIt() {
        XCTAssertTrue(app.buttons["Log it"].waitForExistence(timeout: 20))
        let v = app.descendants(matching: .any)["Verdict"].firstMatch; XCTAssertTrue(v.waitForExistence(timeout: 5)); v.coordinate(withNormalizedOffset: CGVector(dx: 0.89, dy: 0.72)).tap(); sleep(2)
        field(); app.typeText("Octopus\n"); sleep(1); app.typeText("Burrata")
        app.buttons["Log it"].tap(); sleep(5); shot("logged while typing")
        let said = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Burrata'")).firstMatch
        XCTAssertTrue(said.waitForExistence(timeout: 8), "The dish still in the field was lost")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Octopus'")).firstMatch.exists)
    }
    /// The next dish is typed where you can see it: above the button, below the title.
    private func inView(_ when: String) {
        let f = app.textFields["Add a dish"].firstMatch, log = app.buttons["Log it"].firstMatch
        XCTAssertTrue(f.exists, "No field, \(when)")
        XCTAssertLessThanOrEqual(f.frame.maxY, log.frame.minY, "Hidden behind the button, \(when)"); XCTAssertGreaterThan(f.frame.minY, 100, "Hidden above, \(when)")
    }

    /// A word picked from the bar over the keyboard, then straight on to the next dish.
    func testASuggestionFromTheBar() {
        field(); tap("tirami", 0.14); sleep(1); shot("bar")
        let k = app.keyboards.firstMatch.frame, q = app.keys.matching(NSPredicate(format: "label ==[c] 'q'")).firstMatch.frame
        let bar = CGPoint(x: k.midX, y: q.minY - 27)
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: bar.x, dy: bar.y)).tap()
        tap("\nmiso corn\n", 0.11); sleep(2); shot("bar after")
        let got = rows(); print("DISHES suggestion:", got)
        XCTAssertEqual(got.count, 2, "\(got)"); XCTAssertEqual(got.last?.lowercased(), "miso corn"); XCTAssertTrue((got.first ?? "").lowercased().hasPrefix("tiram"), "\(got)")
    }

    /// Misspelt, so the keyboard changes the word itself on Return or space.
    func testAutocorrect() {
        field(); tap("choclate cake\nmiso corn\nstrawbery tart\nblack cod rice\n", 0.11); sleep(2)
        // As with the thumbs: a busy Mac is still taking the last touches.
        for _ in 0..<8 where rows().count < 4 { sleep(1) }
        shot("autocorrect")
        let got = rows(); print("DISHES autocorrect:", got)
        XCTAssertEqual(got.count, 4, "\(got)")
        for (word, dish) in zip(["cake", "corn", "tart", "rice"], got) { XCTAssertTrue(dish.hasSuffix(word), "\(dish) has lost \(word)") }
    }

    private func type(_ speed: UInt64) {
        field()
        let t = Date(); keys(dishes.joined(separator: "\n") + "\n", speed); let took = Date().timeIntervalSince(t); sleep(2)
        let got = rows(); print("DISHES \(speed) a second, \(String(format: "%.1f", took)) s:", got)
        XCTAssertEqual(got, dishes)
    }

    private func field() {
        XCTAssertTrue(app.buttons["Log it"].waitForExistence(timeout: 20))
        let f = app.textFields.matching(NSPredicate(format: "label IN {'Your favourite dish', 'Add a dish', 'The dish'} OR label CONTAINS 'dish'")).firstMatch
        for _ in 0..<8 where !(f.exists && f.isHittable && f.frame.maxY < app.frame.height * 0.8) { app.swipeUp(velocity: .slow) }
        // A touch on a page that's still moving only stops it, so the field has to be still first.
        var last = CGRect.null
        for _ in 0..<12 { let now = f.frame; if now == last { break }; last = now; usleep(400_000) }
        f.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 12), "No keyboard. The field is at \(f.frame), it was touched at \(last), in reach: \(f.isHittable), Log it at \(app.buttons["Log it"].firstMatch.frame)"); sleep(1)
    }

    /// The dishes on the list, top to bottom: a row's field has no name of its own, only what's in it.
    private func rows() -> [String] {
        app.textFields.allElementsBoundByIndex.filter { $0.label.isEmpty || $0.label == "Dish" }.compactMap { $0.value as? String }
            .filter { !$0.isEmpty && Double($0) == nil && !$0.hasPrefix("What to order") }
    }

    /// One touch after another on the keyboard, the next key down before anything waits for the app.
    private func tap(_ text: String, _ gap: Double) {
        var at: [Character: CGPoint] = [:]
        let board = app.keyboards.firstMatch
        for k in board.keys.allElementsBoundByIndex + board.buttons.allElementsBoundByIndex {
            let l = k.label.lowercased(), f = k.frame, c = CGPoint(x: f.midX, y: f.midY)
            if l.count == 1, let ch = l.first { at[ch] = c } else if l == "space" { at[" "] = c } else if ["next", "return", "next:"].contains(l) { at["\n"] = c }
        }
        let missing = Set(text.lowercased()).subtracting(at.keys); XCTAssertTrue(missing.isEmpty, "No key for \(missing) in \(at.keys)")
        typealias Down = @convention(c) (NSObject, Selector, CGPoint, Double) -> Unmanaged<NSObject>
        typealias Up = @convention(c) (NSObject, Selector, Double) -> Void
        let r = record()
        for (i, ch) in text.lowercased().enumerated() {
            guard let p = at[ch] else { continue }
            let raw = make("XCPointerEventPath"), d = NSSelectorFromString("initForTouchAtPoint:offset:"), u = NSSelectorFromString("liftUpAtOffset:"), t = Double(i) * gap
            let path = unsafeBitCast(raw.method(for: d), to: Down.self)(raw, d, p, t).takeUnretainedValue()
            unsafeBitCast(path.method(for: u), to: Up.self)(path, u, t + min(0.05, gap * 0.6))
            r.perform(NSSelectorFromString("addPointerEventPath:"), with: path)
        }
        send(r)
    }
    private func shot(_ name: String) {
        guard let out = ProcessInfo.processInfo.environment["LOOK_OUT"], !out.isEmpty else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out + "/" + name + ".png"))
    }

    private func make(_ name: String) -> NSObject { (NSClassFromString(name) as AnyObject).perform(NSSelectorFromString("alloc")).takeUnretainedValue() as! NSObject }
    private func record() -> NSObject {
        typealias Init = @convention(c) (NSObject, Selector, NSString, Int) -> Unmanaged<NSObject>
        let ii = NSSelectorFromString("initWithName:interfaceOrientation:"), raw = make("XCSynthesizedEventRecord")
        return unsafeBitCast(raw.method(for: ii), to: Init.self)(raw, ii, "Dishes", 1).takeUnretainedValue()
    }
    private func send(_ record: NSObject) {
        typealias Synth = @convention(c) (NSObject, Selector, UnsafeMutablePointer<NSError?>?) -> Bool
        let ss = NSSelectorFromString("synthesizeWithError:"); var error: NSError?
        XCTAssertTrue(unsafeBitCast(record.method(for: ss), to: Synth.self)(record, ss, &error), "\(error?.localizedDescription ?? "")")
    }
    private func keys(_ text: String, _ perSecond: UInt64) {
        let path = make("XCPointerEventPath").perform(NSSelectorFromString("initForTextInput")).takeUnretainedValue() as! NSObject
        typealias TypeText = @convention(c) (NSObject, Selector, NSString, Double, UInt64, Bool) -> Void
        let tt = NSSelectorFromString("typeText:atOffset:typingSpeed:shouldRedact:")
        unsafeBitCast(path.method(for: tt), to: TypeText.self)(path, tt, text as NSString, 0, perSecond, false)
        let r = record(); r.perform(NSSelectorFromString("addPointerEventPath:"), with: path); send(r)
    }
}
