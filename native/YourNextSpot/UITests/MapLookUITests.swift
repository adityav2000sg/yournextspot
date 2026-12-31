import XCTest

/// The full map by hand: a pin's card, the lean coming and going, and the small maps further down their pages.
/// Demo data, so it needs no server. Pictures go to LOOK_OUT when that's set, and nowhere else.
final class MapLookUITests: XCTestCase {
    private func open(_ extra: [String]) -> XCUIApplication {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9"] + extra
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
        return app
    }
    private func shot(_ name: String) {
        guard let o = ProcessInfo.processInfo.environment["LOOK_OUT"] else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(o)/\(name).png"))
    }
    private func big(_ app: XCUIApplication) -> XCUIElement { app.maps.allElementsBoundByIndex.max { $0.frame.height < $1.frame.height } ?? app.maps.firstMatch }

    /// Tap a pin that stands on the map: its card, then close it. Then out until the map is straight, and in again.
    func testAPinAndTheLean() {
        let app = open(["-tab", "home", "-map", "-mapAt", "1.2795,103.8425,4"])
        XCTAssertTrue(app.staticTexts["map.name"].waitForExistence(timeout: 30), "The map never opened")
        sleep(8); shot("t1-flat")
        let pin = app.buttons["Bar Cicheti"].firstMatch
        XCTAssertTrue(pin.waitForExistence(timeout: 10), "Bar Cicheti isn't on the map")
        pin.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 8), "No card")
        sleep(4); shot("t2-picked")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Close"].waitForNonExistence(timeout: 4)); sleep(1); shot("t3-street")
        for i in 0..<3 { big(app).twoFingerTap(); sleep(3); shot("t4-out-\(i)") }
        big(app).pinch(withScale: 5, velocity: 5); sleep(4); shot("t5-in-by-hand")
    }

    /// Opened so a pin's head is just under the kinds, then tapped on the head.
    func testAHeadByTheHeader() {
        var lat = 1.2730
        for _ in 0..<5 {
            let app = open(["-tab", "home", "-map", "-mapAt", "\(lat),103.8425,4"])
            XCTAssertTrue(app.staticTexts["map.name"].waitForExistence(timeout: 30)); sleep(5)
            let pin = app.buttons["Bar Cicheti"].firstMatch, bars = app.buttons["Bars"].firstMatch
            let f = pin.waitForExistence(timeout: 5) ? pin.frame : .zero, gap = f.minY - bars.frame.maxY
            if gap < 1 || gap > 12 { lat += (gap - 6) * -3.2 / 111_000; app.terminate(); continue }
            shot("a4-head-by-header")
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX, dy: f.minY + 7)).tap()
            let up = app.buttons["Close"].waitForExistence(timeout: 6); sleep(3); shot("a4-head-tapped")
            return XCTAssertTrue(up, "Tapping the head didn't open the card")
        }
        XCTFail("Never got the pin next to the header")
    }

    /// Hold a pin, see its verdict bar, close it.
    func testHoldingAPin() {
        let app = open(["-tab", "home", "-map", "-mapAt", "1.2795,103.8425,4"])
        XCTAssertTrue(app.staticTexts["map.name"].waitForExistence(timeout: 30)); sleep(8)
        let pin = app.buttons["Bar Cicheti"].firstMatch
        XCTAssertTrue(pin.waitForExistence(timeout: 10), "Bar Cicheti isn't on the map")
        pin.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).press(forDuration: 1.2)
        XCTAssertTrue(app.staticTexts["How was it?"].waitForExistence(timeout: 8), "No verdict bar")
        sleep(3); shot("t8-verdict")
        app.buttons["Close"].firstMatch.tap(); sleep(2); shot("t8-verdict-closed")
    }

    func testBackSearchAndKindsAnswer() {
        let app = open(["-tab", "home", "-map", "-mapAt", "1.283,103.845,12"])
        XCTAssertTrue(app.staticTexts["map.name"].waitForExistence(timeout: 30)); sleep(5)
        for n in ["Back", "Search for a spot", "Near me"] { XCTAssertTrue(app.buttons[n].firstMatch.isHittable, "\(n) can't be tapped") }
        app.buttons["Bars"].firstMatch.tap(); sleep(2); shot("t6-bars")
        XCTAssertFalse(app.buttons["Bar Cicheti"].exists, "A restaurant is still up")
        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Log it"].waitForExistence(timeout: 8), "Back didn't go home")
    }

    func testTheSmallMaps() {
        for (name, args) in [("place", ["-place", "cicheti"]), ("friend", ["-tab", "friends", "-friend", "f-priya"]), ("crew", ["-crew"])] {
            let app = open(args)
            sleep(6)
            let map = app.maps.firstMatch
            for _ in 0..<14 where !(map.exists && map.frame.midY < app.frame.height * 0.65 && map.frame.midY > 80) { app.swipeUp(velocity: .slow); usleep(600_000) }
            sleep(4); shot("t7-\(name)-map")
            app.terminate()
        }
    }
}
