import XCTest

/// Surprise me's door: shut and red with its brass handle, then open onto the spot's page, which fits both iPhones.
final class SurpriseDoorUITests: XCTestCase {
    private let app = XCUIApplication()
    private var another: XCUIElement { app.buttons["Another"] }

    override func setUp() { continueAfterFailure = false }

    private func open(_ more: [String] = []) {
        app.launchArguments = ["-demo", "-onboarded", "YES", "-whatsnew.seen", "1.3.6", "-picks", "0", "-surprise.recent", "none", "-surprise.mix", "none"] + more
        app.launch()
        XCTAssertTrue(app.buttons["Surprise"].waitForExistence(timeout: 25)); sleep(2)
    }
    private func keep(_ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    private struct Colour { let r, g, b: Int }
    /// The colour of one point of the screen, in points from the top left; negative x is from the right.
    private func colour(_ shot: UIImage, _ x: CGFloat, _ y: CGFloat) -> Colour {
        guard let all = shot.cgImage else { return Colour(r: 0, g: 0, b: 0) }
        let k = CGFloat(all.width) / app.frame.width
        let at = CGRect(x: (x < 0 ? app.frame.width + x : x) * k, y: y * app.frame.height * k, width: 4, height: 4)
        guard let bit = all.cropping(to: at) else { return Colour(r: 0, g: 0, b: 0) }
        var px = [UInt8](repeating: 0, count: 4)
        CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
            .draw(bit, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Colour(r: Int(px[0]), g: Int(px[1]), b: Int(px[2]))
    }
    /// Whether the shut door is on screen: red lacquer at the left, the handle's brass at the right.
    private func door(_ s: UIImage) -> Bool {
        let wood = colour(s, 22, 0.515), brass = colour(s, -52, 0.47)
        return wood.r > 40 && wood.r > wood.g * 2 && wood.r > wood.b * 2 && brass.r > 120 && brass.g > 70 && brass.r > brass.b + 40
    }
    private func seesDoor(for seconds: Double) -> Bool {
        let end = Date.now + seconds
        while Date.now < end {
            let s = XCUIScreen.main.screenshot().image
            if door(s) { return true }
            let w = colour(s, 22, 0.515), b = colour(s, -52, 0.47)
            print("STREET surprise no door yet, \(String(format: "%.1f", end.timeIntervalSinceNow)) s left: \(w.r),\(w.g),\(w.b) and \(b.r),\(b.g),\(b.b)")
        }
        return false
    }

    func testTheDoorOpensOntoTheSpot() {
        // Shut for a few seconds: a busy test Mac takes a screenshot too rarely to catch it otherwise.
        open(["-surpriseHold", "8"])
        app.buttons["Surprise"].tap()
        XCTAssertTrue(seesDoor(for: 14), "The door never showed")
        // The page is ready behind it, and not there for VoiceOver yet. Only counts if the door is still shut after looking.
        let early = another.exists || app.buttons["surprise.go"].exists
        if door(app.screenshot().image) { XCTAssertFalse(early, "VoiceOver can reach the page behind the shut door") }
        XCTAssertTrue(another.waitForExistence(timeout: 30), "It never opened")
        sleep(4); keep("page")
        XCTAssertFalse(door(app.screenshot().image), "The door is still there")
        page()
        another.tap()
        XCTAssertTrue(seesDoor(for: 14), "Another has no door")
        XCTAssertTrue(another.waitForExistence(timeout: 30)); sleep(3); keep("another")
        XCTAssertTrue(another.isHittable && app.buttons["surprise.go"].isHittable)
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Log it"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Log it"].isHittable, "Home doesn't answer after the door")
    }

    /// Full, and nothing under anything else.
    private func page() {
        let head = app.descendants(matching: .any).matching(identifier: "surprise.headline").firstMatch
        XCTAssertTrue(head.waitForExistence(timeout: 5), "No headline")
        XCTAssertTrue(head.label.hasPrefix("Nobody you know has been"), "It says '\(head.label)' instead of nobody you know has been")
        let map = app.buttons["surprise.map"], go = app.buttons["surprise.go"]
        XCTAssertTrue(map.waitForExistence(timeout: 5), "No map")
        print("STREET surprise screen \(app.frame.size) head \(head.frame) map \(map.frame) '\(map.label)' go \(go.frame)")
        XCTAssertGreaterThan(head.frame.minY, app.frame.height * 0.3, "The picture is squashed")
        // With no photo the map is the picture at the top, and only how far it is stays under the words.
        let oneMap = map.frame.height < 80
        XCTAssertLessThan(head.frame.minY, app.frame.height * (oneMap ? 0.72 : 0.55), "The words start too low")
        XCTAssertGreaterThanOrEqual(map.frame.minY, head.frame.maxY, "The map is over the words")
        XCTAssertLessThanOrEqual(map.frame.maxY, go.frame.minY + 1, "The map runs under Go")
        if oneMap { XCTAssertGreaterThanOrEqual(map.frame.height, 40, "How far it is can't be read") } else { XCTAssertGreaterThan(map.frame.height, 115, "The map is squashed") }
        XCTAssertLessThan(go.frame.minY - map.frame.maxY, 60, "There's an empty stretch above Go")
        XCTAssertLessThanOrEqual(another.frame.maxY, app.frame.height)
        for b in [go, another, app.buttons["surprise.save"]] { XCTAssertTrue(b.isHittable) }
        // Just under the clock's line and right of the X, where nothing of the phone's own is drawn: picture, or the map's land.
        let sky = colour(app.screenshot().image, app.frame.width * 0.3, 0.055)
        print("STREET surprise under the clock \(sky.r),\(sky.g),\(sky.b)")
        XCTAssertGreaterThan(sky.r + sky.g + sky.b, 60, "The picture doesn't reach the top of the screen")
    }

    /// Tapping the door hurries it along.
    func testATapSkips() {
        open(["-surpriseHold", "12"])
        app.buttons["Surprise"].tap()
        XCTAssertTrue(seesDoor(for: 14), "The door never showed")
        // Between Go and the two under it, where the page has nothing to press, in case it has opened by the time the tap lands.
        let up: CGFloat = app.frame.height > 700 ? 92 : 58
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1)).withOffset(CGVector(dx: 0, dy: -up)).tap()
        XCTAssertTrue(another.waitForExistence(timeout: 10))
        for _ in 0..<10 where !another.isHittable { usleep(500_000) }
        XCTAssertTrue(another.isHittable, "It opened, but Another can't be pressed")
    }

    /// The largest text: the page scrolls, and the buttons stay in reach.
    func testLargestText() {
        open(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        app.buttons["Surprise"].tap()
        XCTAssertTrue(another.waitForExistence(timeout: 30)); sleep(3); keep("largest text")
        for b in [app.buttons["surprise.go"], another, app.buttons["surprise.save"]] {
            XCTAssertTrue(b.isHittable)
            XCTAssertLessThanOrEqual(b.frame.maxX, app.frame.width + 1); XCTAssertLessThanOrEqual(b.frame.maxY, app.frame.height + 1)
        }
        app.swipeUp(); sleep(1); keep("largest text, scrolled")
        XCTAssertTrue(app.buttons["surprise.map"].isHittable, "The map can't be reached")
    }
}
