import XCTest

/// Taps everything it can see on a screen, one thing at a time, and writes down what doesn't answer, what can't be left again
/// and what is slow. Not part of a normal run: it needs somewhere to put its notes and pictures.
///
///     TEST_RUNNER_SWEEP_OUT=/some/folder TEST_RUNNER_SWEEP_ARGS="-demo" xcodebuild test … -only-testing:ChiliUITests/SweepUITests
final class SweepUITests: XCTestCase {
    private var app: XCUIApplication!
    private var out = ""
    private var n = 0
    private var args: [String] = []

    /// Leaves the app, or changes something outside it.
    private let skip = ["Directions", "Call", "Website", "Share", "Legal", "Maps", "Book", "Delete", "Sign in with", "Continue with", "Rate Chili", "Terms", "Privacy policy", "Restore", "Manage"]

    func testSweep() throws {
        let env = ProcessInfo.processInfo.environment
        guard let o = env["SWEEP_OUT"] else { throw XCTSkip("Only run by hand") }
        out = o
        args = (env["SWEEP_ARGS"] ?? "-demo").split(separator: " ").map(String.init)
        continueAfterFailure = true
        for start in (env["SWEEP_FROM"] ?? "home,friends,passport").split(separator: ",").map(String.init) {
            var seen = Set<String>()
            open(start)
            shot("\(start)")
            for page in 0..<(Int(env["SWEEP_PAGES"] ?? "") ?? 4) {
                let labels = visible().filter { seen.insert($0).inserted }
                for l in labels { try_(l, from: start, page: page) }
                app.swipeUp(velocity: .slow)
                shot("\(start)-page\(page + 1)")
            }
        }
    }

    private func open(_ start: String) {
        app = XCUIApplication()
        app.launchArguments = args + (start.hasPrefix("-") ? [start] : ["-tab", start])
        app.launch()
        _ = app.buttons.firstMatch.waitForExistence(timeout: 15)
        sleep(3)
    }

    private func visible() -> [String] { frames().map(\.0) }

    /// Read from one snapshot: asking each element whether it can be hit is slow, and fails for a tile that is half off screen.
    private func frames() -> [(String, CGRect)] {
        guard let root = try? app.snapshot() else { note("NO SNAPSHOT"); return [] }
        let screen = root.frame
        var r: [(String, CGRect)] = []
        let floor = app.tabBars.firstMatch.exists ? app.tabBars.firstMatch.frame.minY - 6 : screen.maxY - 6
        func walk(_ e: XCUIElementSnapshot) {
            if [.button, .switch, .cell].contains(e.elementType), !e.label.isEmpty, e.isEnabled, e.frame.width > 8,
               e.frame.midX > 4, e.frame.midX < screen.maxX - 4, e.frame.midY > 24, e.frame.midY < floor,
               !skip.contains(where: { e.label.localizedCaseInsensitiveContains($0) }), !r.contains(where: { $0.0 == e.label }) { r.append((e.label, e.frame)) }
            e.children.forEach(walk)
        }
        walk(root)
        return r
    }

    private func signature() -> String {
        guard let root = try? app.snapshot() else { return "none" }
        var r = ""
        func walk(_ e: XCUIElementSnapshot) { r += "\(e.elementType.rawValue)\(e.label)\(e.value ?? "")\(Int(e.frame.minY))\(e.isSelected);"; e.children.forEach(walk) }
        walk(root)
        return r
    }

    private func try_(_ label: String, from start: String, page: Int) {
        guard let frame = frames().first(where: { $0.0 == label })?.1 else { return }
        let before = signature()
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY)).tap()
        let t = Date()
        usleep(900_000)
        var after = signature()
        if after == before { sleep(2); after = signature() }
        let took = Date().timeIntervalSince(t)
        n += 1
        if app.state != .runningForeground { note("LEFT OR CRASHED (\(app.state.rawValue)) | \(start) | \(label)"); open(start); restore(page); return }
        if after == before { note("NO ANSWER | \(start) p\(page) | \(label)") }
        if took > 7 { note("SLOW \(Int(took)) s | \(start) p\(page) | \(label)") }
        let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if alert.exists { note("SYSTEM QUESTION | \(start) | \(label) | \(alert.label)"); alert.buttons.element(boundBy: alert.buttons.count - 1).tap() }
        shot(String(format: "%@-%03d-%@", start, n, String(label.prefix(28)).components(separatedBy: CharacterSet.alphanumerics.inverted).joined(separator: "_")))
        if after != before { leave(before, label, start, page) }
    }

    private func isBack(_ start: String) -> Bool { !start.hasPrefix("-") && app.tabBars.buttons.firstMatch.exists && app.tabBars.buttons.firstMatch.isHittable && !app.navigationBars.buttons["Back"].exists && !app.buttons["Close"].exists }

    /// Out again the way a person would. If none of those work it's written down, and the app starts over.
    private func leave(_ before: String, _ label: String, _ start: String, _ page: Int) {
        for way in ["Close", "Cancel", "Done", "Not now", "Back"] {
            let b = app.buttons[way].firstMatch
            if b.exists, b.isHittable { b.tap(); usleep(900_000); break }
        }
        if isBack(start) || signature() == before { if tabMoved(start) { app.tabBars.buttons[start.capitalized].tap(); sleep(1) }; return }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        usleep(900_000)
        if isBack(start) || signature() == before { return }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        usleep(900_000)
        if isBack(start) || signature() == before { return }
        if !start.hasPrefix("-") { note("NO WAY BACK | \(start) p\(page) | \(label)") }
        open(start); restore(page)
    }

    private func tabMoved(_ start: String) -> Bool { let b = app.tabBars.buttons[start.capitalized]; return b.exists && !b.isSelected && start.count < 12 }
    private func restore(_ page: Int) { for _ in 0..<page { app.swipeUp(velocity: .slow) } }

    private func shot(_ name: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(out)/\(name).png")) }
    private func note(_ s: String) {
        let u = URL(fileURLWithPath: "\(out)/notes.txt")
        let old = (try? String(contentsOf: u, encoding: .utf8)) ?? ""
        try? (old + s + "\n").write(to: u, atomically: true, encoding: .utf8)
    }
}
