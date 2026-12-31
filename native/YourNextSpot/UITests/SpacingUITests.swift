import XCTest

/// Measures the ordinary pages as they stand on the phone, full and empty, against docs/ember/SYSTEM.md. design-check.py reads the
/// numbers in the code; rooms that add up (a stack's, a row's own and an invisible card's) only show here.
/// It says the page, the size and where, never the words on it: anybody can read these logs.
final class SpacingUITests: XCTestCase {
    private var app: XCUIApplication!
    /// More room than this between two things that follow each other is a hole. The standard's biggest is 32, a row adds 13 of its own.
    private let most: CGFloat = 64
    override func setUp() { continueAfterFailure = true; app = XCUIApplication() }

    private func look(_ page: String, _ args: [String], screens: Int = 3, tap: String? = nil) {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9"] + args
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
        _ = app.staticTexts.firstMatch.waitForExistence(timeout: 25); sleep(4)
        if let tap {
            let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", tap)).firstMatch
            for _ in 0..<4 where !(b.exists && b.isHittable) { app.swipeUp(); sleep(1) }
            guard b.exists else { XCTFail("\(page): couldn't get there"); return }
            b.tap(); sleep(3)
        }
        var said = Set<String>()
        for n in 1...screens {
            for f in faults() where said.insert(f.kind + "\(Int(f.size))").inserted { XCTFail("\(page), screen \(n): \(f.kind) \(Int(f.size)) at \(Int(f.y))") }
            if n < screens {
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.8)), to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.3))
                from.press(forDuration: 0.05, thenDragTo: to, withVelocity: 700, thenHoldForDuration: 0.4); sleep(1)
            }
        }
        app.terminate()
    }

    private struct Fault { let kind: String, size: CGFloat, y: CGFloat }

    private func faults() -> [Fault] {
        guard let root = try? app.snapshot() else { return [Fault(kind: "nothing to measure", size: 0, y: 0)] }
        let w = root.frame.width, floor = app.tabBars.firstMatch.exists ? app.tabBars.firstMatch.frame.minY : root.frame.maxY - 34
        var leaves: [(XCUIElement.ElementType, CGRect)] = []
        var edges: [Fault] = []
        func walk(_ e: any XCUIElementSnapshot) {
            // Words against the line above their row, or the card's edge under it: a row of two lines or more leaves room for both.
            if [.button, .switch].contains(e.elementType), e.frame.width > w * 0.6, e.frame.maxY < floor {
                let words = e.children.filter { $0.elementType == .staticText && $0.frame.height > 1 }.map(\.frame)
                if words.count > 1, let a = words.map(\.minY).min(), let b = words.map(\.maxY).max(), b - a > 34, min(a - e.frame.minY, e.frame.maxY - b) < 8 {
                    edges.append(Fault(kind: "words against their row's edge, room", size: min(a - e.frame.minY, e.frame.maxY - b), y: a))
                }
            }
            if e.elementType == .tabBar || e.elementType == .statusBar || e.elementType == .scrollBar { return }
            let leaf = e.children.isEmpty || e.elementType == .map
            if leaf, e.frame.width > 1, e.frame.height > 1, e.frame.minX < w, e.frame.maxX > 0, e.frame.maxY > 50, e.frame.minY < floor,
               [.staticText, .image, .button, .textField, .textView, .switch, .map, .link].contains(e.elementType) || !e.label.isEmpty { leaves.append((e.elementType, e.frame)) }
            if e.elementType != .map { e.children.forEach(walk) }
        }
        walk(root)
        var out = edges
        // Room between what follows each other, top to bottom, only where there's something after it.
        var foot: CGFloat?
        for f in leaves.map(\.1).sorted(by: { $0.minY < $1.minY }) {
            if let b = foot, f.minY - b > most { out.append(Fault(kind: "an empty stretch of", size: f.minY - b, y: b)) }
            foot = max(foot ?? 0, f.maxY)
        }
        for (t, f) in leaves where t == .staticText {
            // One line of 13 pt is 15.5 high or more, of 11 pt it's 13.
            if f.height < 15 { out.append(Fault(kind: "words too small, line height", size: f.height, y: f.minY)) }
            if f.minX > 0.5, f.minX < 15.5, f.width > 40 { out.append(Fault(kind: "words too near the edge, at", size: f.minX, y: f.minY)) }
        }
        return out
    }

    func testTabs() {
        look("Home", [], screens: 6); look("Trips", ["-tab", "trips", "-tripsMade", "many"]); look("Friends", ["-tab", "friends"], screens: 4); look("Passport", ["-tab", "passport"], screens: 7)
    }
    func testTabsWithNothingInThem() {
        look("Home, new", ["-dayOne"]); look("Trips, none", ["-dayOne", "-tab", "trips"]); look("Friends, none", ["-dayOne", "-tab", "friends"]); look("Passport, new", ["-dayOne", "-tab", "passport"])
        look("Home, two visits", ["-dayTwo"], screens: 4)
    }
    func testPages() {
        look("A spot", ["-place", "cicheti"], screens: 4); look("A visit", ["-place", "cicheti", "-visit"]); look("Logging", ["-place", "cicheti", "-log"])
        look("Hit list", ["-hitlist"], screens: 2); look("Your spots", ["-spotsList"], screens: 2); look("Your visits", ["-visits"], screens: 2)
        look("Search", ["-search"], screens: 2); look("Profile", ["-profile"], screens: 3)
    }
    /// The four Boss found on 31 December 2026, which nothing here opened.
    func testPagesBehindATap() {
        look("Get set up", ["-profile", "-pending", "9"], screens: 1, tap: "Get set up")
        look("Year on year", ["-tab", "passport", "-habits", "-pro"], screens: 2)
        look("Hot Takes", ["-hotTakesShelf", "-pro"], screens: 2); look("Share", ["-tab", "passport", "-passportShare"], screens: 1)
        look("The type page", ["-tab", "passport"], screens: 3, tap: "What makes you one")
        look("All eating types", ["-tab", "passport", "-allTypes"], screens: 4, tap: "What makes you one")
    }

    /// Boss, 31 December 2026: once the card was in Wallet, a hole opened between "What makes you one" and "Collecting since".
    /// The demo has no pass, so the row looks the way it does once the card is added.
    func testNoHoleAtTheTopOfPassport() {
        for (size, name) in [("UICTContentSizeCategoryL", "usual text"), ("UICTContentSizeCategoryAccessibilityXXXL", "largest text")] {
            app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9", "-tab", "passport", "-UIPreferredContentSizeCategoryName", size]
            app.launch()
            let link = app.staticTexts["What makes you one"].firstMatch
            let since = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Collecting since'")).firstMatch
            XCTAssertTrue(link.waitForExistence(timeout: 25), "\(name): no way into the type page")
            XCTAssertTrue(since.waitForExistence(timeout: 5), "\(name): no date"); sleep(2)
            let room = since.frame.minY - link.frame.maxY
            XCTAssertTrue((12...48).contains(room), "\(name): \(Int(room)) between the two")
            app.terminate()
        }
    }
}
