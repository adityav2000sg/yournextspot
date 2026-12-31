import XCTest

/// What Chili brings up about Pro by itself when it opens (ProNudge.swift). When it may is in scripts/pro-timing-test.swift.
final class ProNudgeUITests: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() { continueAfterFailure = false; app = XCUIApplication() }

    private func launch(_ args: [String]) {
        app.launchArguments = ["-demo", "-onboarded", "YES"] + args + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
    }
    private func look(_ n: String) {
        let shot = app.screenshot(), a = XCTAttachment(screenshot: shot); a.name = n; a.lifetime = .keepAlways; add(a)
        if let o = ProcessInfo.processInfo.environment["LOOK_OUT"] { try? shot.pngRepresentation.write(to: URL(fileURLWithPath: "\(o)/\(n.replacingOccurrences(of: " ", with: "-")).png")) }
    }
    /// The brightest patch (0 to 255) between the top buttons and the words. The dark with no photo on it is about 6.
    private func brightest() -> Int {
        guard let all = app.screenshot().image.cgImage else { return 0 }
        let w = CGFloat(all.width), h = CGFloat(all.height)
        guard let part = all.cropping(to: CGRect(x: 0, y: h * 0.14, width: w, height: h * 0.2)) else { return 0 }
        var px = [UInt8](repeating: 0, count: 256)
        px.withUnsafeMutableBytes { b in
            let c = CGContext(data: b.baseAddress, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 16, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            c?.interpolationQuality = .high
            c?.draw(part, in: CGRect(x: 0, y: 0, width: 16, height: 16))
        }
        return Int(px.max() ?? 0)
    }
    private func text(_ s: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", s)).firstMatch }
    private func closesToHome() {
        let x = app.buttons["Close"].firstMatch
        XCTAssertTrue(x.isHittable, "No way out"); x.tap()
        let friends = app.tabBars.buttons["Friends"]
        XCTAssertTrue(friends.waitForExistence(timeout: 8)); sleep(1); friends.tap(); XCTAssertTrue(friends.isSelected, "Home doesn't answer")
    }

    /// The price screen comes up over Home by itself, closes, and doesn't come back when Chili is left for a moment.
    func testTheOfferOnOpening() {
        launch(["-proNudge", "offer"])
        XCTAssertTrue(app.buttons["pro.promo.go"].waitForExistence(timeout: 15), "No offer"); sleep(1); look("nudge offer")
        closesToHome()
        XCUIDevice.shared.press(.home); sleep(1); app.activate(); sleep(4)
        XCTAssertTrue(app.tabBars.buttons["Friends"].isHittable, "It came up twice")
    }
    /// Each picture, whole, and its button goes to the plans.
    func testEveryPictureLeadsToThePlans() {
        for i in 0..<3 {
            launch(["-proNudge", "offer", "-proPromo", "\(i)"])
            let go = app.buttons["pro.promo.go"]
            XCTAssertTrue(go.waitForExistence(timeout: 15), "No picture \(i)"); sleep(1); look("promo \(i)")
            XCTAssertGreaterThan(brightest(), 70, "Only the dark behind the words, no photo: \(i)")
            XCTAssertTrue(app.buttons["Close"].firstMatch.isHittable); go.tap()
            XCTAssertTrue(app.buttons["pro.buy"].waitForExistence(timeout: 8), "No plans after \(i)")
            if i == 0 { sleep(1); look("plans"); closesToHome() }
            app.terminate()
        }
    }
    /// "Been out with friends before?" never comes up over a question being typed in Ask.
    func testPastVisitsLeaveAskAlone() {
        launch(["-pastOffer", "-tab", "ask"])
        XCTAssertTrue(app.tabBars.buttons["Friends"].waitForExistence(timeout: 15)); sleep(8)
        XCTAssertFalse(text("Been out with friends before").exists, "It came up over Ask")
    }
    /// One thing at an opening: the once-only question has it, and Pro doesn't follow.
    func testPastVisitsAndProNeverMeet() {
        launch(["-pastOffer", "-proNudge", "offer"])
        XCTAssertTrue(text("Been out with friends before").waitForExistence(timeout: 15), "It never got its turn"); sleep(3)
        XCTAssertFalse(app.buttons["pro.promo.go"].exists)
        app.buttons["Not now"].firstMatch.tap(); sleep(5)
        XCTAssertFalse(app.buttons["pro.promo.go"].exists, "Pro came right after"); XCTAssertTrue(app.tabBars.buttons["Friends"].isHittable)
    }
    /// Pro's card on Home: each day's line, to the plans and back; and gone with Pro.
    func testTheBannerOnHome() {
        for i in 0..<3 {
            launch(["-proBanner", "\(i)"])
            let b = app.buttons["pro.banner"]
            XCTAssertTrue(b.waitForExistence(timeout: 15), "No banner"); XCTAssertTrue(b.isHittable, "Out of reach without scrolling"); sleep(1); look("banner \(i)")
            if i == 0 { b.tap(); XCTAssertTrue(app.buttons["pro.buy"].waitForExistence(timeout: 8)); sleep(1); closesToHome() }
            app.terminate()
        }
        // The server's say: other words, then off.
        launch(["-proBanner", "0", "-proBannerSet", #"{"on":true,"lines":{"en":[["Hungry already?","Words that came from the server, long enough to need a second line on any iPhone."]]}}"#])
        XCTAssertTrue(app.buttons["pro.banner"].waitForExistence(timeout: 15)); sleep(1); look("banner reworded")
        XCTAssertTrue(app.buttons["pro.banner"].label.contains("Hungry already?")); app.terminate()
        launch(["-proBanner", "0", "-proBannerSet", #"{"on":false}"#])
        XCTAssertTrue(app.buttons["Find a spot"].waitForExistence(timeout: 15)); sleep(5)
        XCTAssertFalse(app.buttons["pro.banner"].exists, "Switched off, and still there"); app.terminate()
        launch(["-pro", "-proBanner", "0"])
        XCTAssertTrue(app.buttons["Find a spot"].waitForExistence(timeout: 15)); sleep(3)
        XCTAssertFalse(app.buttons["pro.banner"].exists, "Still sold to someone with Pro")
    }
    /// Nothing comes up without its turn.
    func testQuietOtherwise() {
        launch([])
        XCTAssertTrue(app.tabBars.buttons["Friends"].waitForExistence(timeout: 15)); sleep(5)
        XCTAssertFalse(app.buttons["pro.promo.go"].exists)
        XCTAssertTrue(app.tabBars.buttons["Friends"].isHittable)
    }
    /// The film to its end, by tapping: each scene is there, then the price, and Give me the year just closes.
    func testAFreeWeekThatCarriesOn() {
        launch(["-pro", "-proNudge", "renewing", "-proTally", "full", "-proFilmHold"])
        for (i, says) in ["picked for you", "The ones you'd go back to", "Every day, planned", "answered", "opened your guide"].enumerated() {
            XCTAssertTrue(text(says).waitForExistence(timeout: i == 0 ? 15 : 8), "No scene with: \(says)"); usleep(1_800_000); look("film \(i + 1)")
            if app.buttons["proFilm.scene"].exists, text(says).exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).tap() }
        }
        XCTAssertTrue(text("Your free month is ending").waitForExistence(timeout: 8)); sleep(3); look("film end")
        XCTAssertTrue(text("Change your mind any time before").exists)
        XCTAssertTrue(app.buttons["No thanks"].isHittable)
        app.buttons["week.keep"].tap()
        XCTAssertTrue(app.tabBars.buttons["Friends"].waitForExistence(timeout: 8)); sleep(1); XCTAssertTrue(app.tabBars.buttons["Friends"].isHittable)
    }
    /// Left alone, it plays to the end by itself.
    func testTheFilmPlaysByItself() {
        launch(["-pro", "-proNudge", "renewing", "-proTally", "full"])
        XCTAssertTrue(app.buttons["week.keep"].waitForExistence(timeout: 60)); sleep(3); XCTAssertTrue(app.buttons["week.keep"].isHittable)
    }
    /// They've said no already, after a week with nothing in it: straight to the end, nothing to pay, and one tap out.
    func testAFreeWeekThatStops() {
        launch(["-pro", "-proNudge", "leaving", "-proTally", "none"])
        XCTAssertTrue(text("Pro ends on").waitForExistence(timeout: 15), "No reminder"); sleep(3); look("film leaving")
        XCTAssertFalse(app.buttons["proFilm.scene"].exists)
        app.buttons["Go back to free Chili"].tap()
        XCTAssertTrue(app.tabBars.buttons["Friends"].waitForExistence(timeout: 8)); sleep(1); XCTAssertTrue(app.tabBars.buttons["Friends"].isHittable)
    }
}
