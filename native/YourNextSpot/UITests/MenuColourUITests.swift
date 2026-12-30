import XCTest

/// A menu's icons are the colour of its words, and what deletes is one red, word and icon: read off the screen, pixel by pixel.
/// Demo data, so it needs no server. No picture leaves the test.
final class MenuColourUITests: XCTestCase {
    private var app: XCUIApplication!
    private func open(_ args: [String]) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9"] + args
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
    }

    /// The menu under "…" on a visit.
    func testAVisitsMenu() {
        open(["-place"])
        let more = app.buttons["Visit options"].firstMatch
        XCTAssertTrue(app.buttons["Directions"].waitForExistence(timeout: 25))
        for _ in 0..<10 where !(more.exists && more.frame.maxY < app.frame.height - 130) { app.swipeUp(velocity: .slow) }
        sleep(1); more.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        plain("Edit this visit"); red("Delete this visit")
    }

    /// The menu that comes when you hold a row.
    func testAHeldRow() {
        open(["-dayTwo", "-hitlist"])
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Odette'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 25)); row.press(forDuration: 1.2)
        plain("Add to another list"); red("Remove from Hit list")
    }

    private typealias Ink = (r: Double, g: Double, b: Double)
    private func plain(_ name: String) {
        let (icon, word) = inks(name)
        XCTAssertLessThan(apart(icon, word), 0.2, "\(name): the icon is \(icon), the word \(word)")
        XCTAssertLessThan(max(icon.r, icon.g, icon.b) - min(icon.r, icon.g, icon.b), 0.2, "\(name): the icon has a colour, \(icon)")
    }
    private func red(_ name: String) {
        let (icon, word) = inks(name)
        XCTAssertLessThan(apart(icon, word), 0.12, "\(name): the icon is \(icon), the word \(word)")
        for i in [icon, word] { XCTAssertGreaterThan(i.r - max(i.g, i.b), 0.35, "\(name) isn't red: \(i)") }
    }
    private func apart(_ a: Ink, _ b: Ink) -> Double { ((a.r - b.r) * (a.r - b.r) + (a.g - b.g) * (a.g - b.g) + (a.b - b.b) * (a.b - b.b)).squareRoot() }

    /// The colour of a menu row's icon and of its word: the few pixels furthest from the row's own ground, on each side.
    private func inks(_ name: String) -> (Ink, Ink) {
        let e = app.buttons[name].firstMatch
        XCTAssertTrue(e.waitForExistence(timeout: 8), "No \(name) in the menu"); sleep(2)
        let shot = e.screenshot().image, cg = shot.cgImage!, w = cg.width, h = cg.height, scale = Double(w) / e.frame.width
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        func at(_ x: Int, _ y: Int) -> Ink { let i = (y * w + x) * 4; return (Double(px[i]) / 255, Double(px[i + 1]) / 255, Double(px[i + 2]) / 255) }
        func ink(_ xs: Range<Int>) -> Ink {
            var all: [Ink] = []
            for y in (h / 5)..<(h * 4 / 5) { for x in xs { all.append(at(x, y)) } }
            func middle(_ v: [Double]) -> Double { v.sorted()[v.count / 2] }
            let ground: Ink = (middle(all.map(\.r)), middle(all.map(\.g)), middle(all.map(\.b)))
            let far = all.sorted { apart($0, ground) > apart($1, ground) }.prefix(max(6, all.count / 200))
            return (middle(far.map(\.r)), middle(far.map(\.g)), middle(far.map(\.b)))
        }
        // The icon has the first 50 points to itself, the words start after it.
        let split = Int(50 * scale)
        let found = (ink(Int(6 * scale)..<split), ink(split..<(w - Int(12 * scale))))
        print("MENU \(name): icon \(found.0), word \(found.1)")
        return found
    }
}
