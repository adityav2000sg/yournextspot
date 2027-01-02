import XCTest

/// Chili opens on the icon you chose for the Home Screen, not always the original, and gets out of the way.
final class OpeningIconUITests: XCTestCase {
    private var app: XCUIApplication!
    private let phone = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    override func setUp() { continueAfterFailure = false; app = XCUIApplication() }

    private func launch(_ args: String...) {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-asked.account", "YES", "-whatsnew.seen", "9", "-pro"] + args
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
    }
    /// The icon's own colour, from its left edge where there's no C: red, green and blue, 0 to 255.
    private func colour(_ name: String) -> [Int] {
        let icon = app.descendants(matching: .any)["opening.icon"].firstMatch
        XCTAssertTrue(icon.waitForExistence(timeout: 20), "No icon as it opens"); sleep(1)
        let f = icon.frame, all = app.frame
        XCTAssertEqual(f.midX, all.midX, accuracy: 1); XCTAssertEqual(f.midY, all.midY, accuracy: 1)
        let shot = app.screenshot()
        if let o = ProcessInfo.processInfo.environment["LOOK_OUT"] { try? shot.pngRepresentation.write(to: URL(fileURLWithPath: "\(o)/\(name).png")) }
        guard let img = shot.image.cgImage else { return [] }
        let k = CGFloat(img.width) / all.width
        guard let c = img.cropping(to: CGRect(x: (f.minX + 6) * k, y: (f.midY - 6) * k, width: 6 * k, height: 12 * k)) else { return [] }
        var px = [UInt8](repeating: 0, count: 4)
        CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
            .draw(c, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return px.prefix(3).map(Int.init)
    }
    private func choose(_ name: String) {
        launch("-profile")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Appearance'")).firstMatch
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 30))
        for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(row.isHittable, "No Appearance in Settings"); row.tap()
        let icon = app.buttons[name].firstMatch
        XCTAssertTrue(app.staticTexts["App icon"].waitForExistence(timeout: 10) || icon.exists)
        for _ in 0..<5 where !(icon.exists && icon.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(icon.isHittable, "No \(name) to choose"); icon.tap()
        // iOS says so itself; whose alert it is differs between versions.
        for _ in 0..<20 {
            if let ok = [app.alerts.buttons.firstMatch, phone.alerts.buttons.firstMatch].first(where: { $0.exists }) { ok.tap(); break }
            usleep(500_000)
        }
        XCTAssertTrue(NSPredicate(format: "isSelected == true").evaluate(with: icon) || { sleep(2); return icon.isSelected }(), "\(name) wasn't chosen")
        app.terminate()
    }

    func testItOpensOnTheIconYouChose() {
        choose("Emerald")
        defer { choose("Chili") }
        launch("-holdOpening")
        let c = colour("opening emerald"); XCTAssertGreaterThan(c[1], c[0] + 20, "Not Emerald: \(c)")
        app.terminate()
        // What's new starts from the same icon.
        launch("-whatsNew", "-holdOpening"); XCTAssertTrue(app.buttons["Open Chili"].waitForExistence(timeout: 40))
    }
    func testTheOriginalStaysRed() {
        launch("-holdOpening")
        let c = colour("opening original"); XCTAssertGreaterThan(c[0], c[1] + 60, "Not the original: \(c)")
    }
    /// Home answers at once: nothing is left over it.
    func testItGetsOutOfTheWay() {
        launch()
        let friends = app.tabBars.buttons["Friends"]
        XCTAssertTrue(friends.waitForExistence(timeout: 20)); friends.tap(); XCTAssertTrue(friends.isSelected)
        sleep(1)
        XCTAssertFalse(app.descendants(matching: .any)["opening.icon"].exists, "The icon is still there")
    }
}
