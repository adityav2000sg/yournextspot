import XCTest

/// A page is as wide as the phone whatever is on it. One that scrolls is only as wide as what it holds, so with a few short
/// words left it shrank to a strip down the middle: Growth, all friends and reports did on 30 Dec 2026. Here the pages that
/// open empty, and the ones that run empty while they're open.
final class PageWidthUITests: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() { continueAfterFailure = true; app = XCUIApplication() }

    private func go(_ args: [String]) {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9"] + args
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
    }
    private func shot(_ name: String) {
        guard let out = ProcessInfo.processInfo.environment["LOOK_OUT"], !out.isEmpty else { return }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out + "/" + name + ".png"))
    }
    private func text(_ t: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", t)).firstMatch }

    /// Every scrolling page on screen, the rows that slide sideways left out.
    private func wide(_ page: String) {
        sleep(1); shot("width " + page)
        let screen = app.frame
        let pages = (app.scrollViews.allElementsBoundByIndex + app.collectionViews.allElementsBoundByIndex).map(\.frame).filter { $0.height > screen.height * 0.4 }
        XCTAssertFalse(pages.isEmpty, "\(page): no page to measure")
        for f in pages { XCTAssertGreaterThanOrEqual(f.width, screen.width - 1, "\(page) is a strip: \(f) on \(screen)") }
    }

    func testPagesThatOpenEmpty() {
        let pages: [(String, [String], String)] = [
            ("hit list", ["-hitlist"], "Nothing here yet."), ("your spots", ["-spotsList"], "Your spots"), ("your visits", ["-visits"], "Your visits"),
            ("friends", ["-tab", "friends"], "Take on the critics."), ("requests", ["-tab", "friends", "-requestsPage"], "Nobody's waiting on you."),
            ("passport", ["-tab", "passport"], "Passport"), ("trips", ["-tab", "trips"], "Trips"),
        ]
        for (name, args, words) in pages {
            go(["-dayOne"] + args)
            XCTAssertTrue(text(words).waitForExistence(timeout: 25), "\(name) didn't open")
            wide(name); app.terminate()
        }
    }

    /// The last spot comes off the Hit list while you're looking at it.
    func testTheHitListRunsEmpty() {
        go(["-dayTwo", "-hitlist"])
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Odette'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 25), "Nothing on the hit list to take off"); wide("hit list with one")
        row.press(forDuration: 1.2)
        let off = app.buttons["Remove from Hit list"]
        XCTAssertTrue(off.waitForExistence(timeout: 5)); off.tap()
        XCTAssertTrue(text("Nothing here yet.").waitForExistence(timeout: 8), "The page didn't run empty"); wide("hit list run empty")
    }

    /// The last request is answered while the page is open.
    func testRequestsRunEmpty() {
        go(["-tab", "friends", "-requestsPage"])
        XCTAssertTrue(text("Want to be friends").waitForExistence(timeout: 25)); wide("requests")
        let no = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Not now, '")), cancel = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Cancel your request to'"))
        for _ in 0..<8 where no.firstMatch.exists { no.firstMatch.tap(); sleep(1) }
        for _ in 0..<8 where cancel.firstMatch.exists { cancel.firstMatch.tap(); sleep(1) }
        XCTAssertTrue(text("Nobody's waiting on you.").waitForExistence(timeout: 5), "The page didn't run empty"); wide("requests run empty")
    }

    /// A search with nothing to show, on a page of rows.
    func testASearchWithNoMatches() {
        go(["-spotsList"])
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 25)); field.tap(); field.typeText("zzqx"); wide("your spots, no match"); app.terminate()

        go(["-tab", "friends", "-friend", "f-priya", "-bothBeen"])
        let all = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'See all'"))
        XCTAssertTrue(text("You've both been").waitForExistence(timeout: 25))
        for _ in 0..<12 where !(all.firstMatch.exists && all.firstMatch.isHittable) { app.swipeUp(velocity: .slow) }
        guard all.firstMatch.exists else { return XCTFail("No way to the places you've both been") }
        all.firstMatch.tap(); sleep(1)
        let search = app.searchFields.firstMatch
        if !search.waitForExistence(timeout: 3) { app.swipeDown() }
        XCTAssertTrue(search.waitForExistence(timeout: 5), "No search on the places you've both been")
        search.tap(); search.typeText("zzqx")
        XCTAssertTrue(text("No matches.").waitForExistence(timeout: 5)); wide("both been, no match")
    }
}
