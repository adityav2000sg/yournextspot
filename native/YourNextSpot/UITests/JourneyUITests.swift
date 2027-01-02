import XCTest

/// Walks a journey written down as steps, with a picture and a list of what can be read and tapped after each one, for judging
/// whether the app makes sense from one end to the other. Only runs when it's given steps (TEST_RUNNER_JOURNEY, a file) and a
/// folder (TEST_RUNNER_JOURNEY_OUT). Made-up people on a server on this Mac only (scripts/journey-people.mjs); pictures stay off the repo.
///
///     open <arguments>     start fresh with them          again <arguments>   close and open, keeping what's on the phone
///     tap <label>          begins with it, or its id      tap? <label>        the same, and carry on quietly if it isn't there
///     say <verdict>        on the log form's slider       type <text>         \n at the end presses return
///     into <id> = <text>   a field, emptied first         down / up           one screen, a picture each
///     at 0.5,0.4           a point                        back                the way out at the top, or a swipe from the edge
///     wait <seconds>       look <name>                    a picture with a name
final class JourneyUITests: XCTestCase {
    private var app = XCUIApplication()

    func testJourney() throws {
        let env = ProcessInfo.processInfo.environment
        guard let file = env["JOURNEY"], let out = env["JOURNEY_OUT"], let text = try? String(contentsOfFile: file, encoding: .utf8) else { throw XCTSkip("Needs steps") }
        continueAfterFailure = true
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        var n = 0, notes = ""
        for line in text.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) where !line.isEmpty && !line.hasPrefix("#") {
            let word = line.components(separatedBy: " ")[0], rest = String(line.dropFirst(word.count)).trimmingCharacters(in: .whitespaces)
            var missed = false
            switch word {
            case "open", "again":
                let args = rest.split(separator: " ").map(String.init)
                if let i = args.firstIndex(of: "-api"), !["localhost", "127.0.0.1"].contains(URL(string: args[i + 1])?.host() ?? "") { return XCTFail("Only a server on this Mac") }
                app.terminate(); app = XCUIApplication()
                app.launchArguments = (word == "open" ? ["-freshStart"] : []) + args
                app.launch(); Thread.sleep(forTimeInterval: 6)
            case "tap", "tap?": missed = !tap(rest); Thread.sleep(forTimeInterval: 2)
            case "say": app.say(rest); Thread.sleep(forTimeInterval: 1)
            case "type": app.typeText(rest.replacingOccurrences(of: "\\n", with: "\n")); Thread.sleep(forTimeInterval: 2)
            case "into":
                let p = rest.components(separatedBy: " = "), f = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ OR placeholderValue BEGINSWITH %@", p[0], p[0]))
                guard let e = reach(f) else { missed = true; break }
                e.tap(); Thread.sleep(forTimeInterval: 1)
                if let old = e.value as? String, old != e.placeholderValue { app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count)) }
                app.typeText((p.count > 1 ? p[1] : "").replacingOccurrences(of: "\\n", with: "\n")); Thread.sleep(forTimeInterval: 1)
            case "down", "up": drag(up: word == "up"); Thread.sleep(forTimeInterval: 1)
            case "at":
                let xy = rest.split(separator: ",").compactMap { Double($0) }
                app.coordinate(withNormalizedOffset: CGVector(dx: xy[0], dy: xy[1])).tap(); Thread.sleep(forTimeInterval: 2)
            case "back":
                let b = app.buttons.matching(NSPredicate(format: "label IN {'Back', 'Close', 'Cancel', 'Done'} OR identifier == 'BackButton'")).allElementsBoundByIndex.first { $0.isHittable && $0.frame.midY < 130 }
                if let b { b.tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.5)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))) }
                Thread.sleep(forTimeInterval: 2)
            case "wait": Thread.sleep(forTimeInterval: Double(rest) ?? 3)
            default: break
            }
            if missed && word == "tap?" { continue }
            n += 1
            let name = String(format: "%02d", n) + "-" + String((word == "open" ? "open" : line).lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }.prefix(32))
            try? save(XCUIScreen.main.screenshot().image, "\(out)/\(name).jpg")
            notes += "## \(name)\(missed ? "  MISSED" : "")\n\(onScreen())\n\n"
            try? notes.write(toFile: "\(out)/screens.txt", atomically: true, encoding: .utf8)
            print("JOURNEY \(name)\(missed ? " MISSED" : "")")
        }
    }

    private func tap(_ t: String) -> Bool {
        let q = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH[c] %@ OR identifier == %@", t, t))
        guard let e = reach(q) else { return false }
        e.tap(); return true
    }
    /// The first one a finger could get to, going down the page for it.
    private func reach(_ q: XCUIElementQuery) -> XCUIElement? {
        for i in 0..<9 {
            if let e = q.allElementsBoundByIndex.first(where: { $0.isHittable && ($0.frame.midY < app.frame.height * 0.88 || i == 0 && $0.elementType == .button) }) { return e }
            drag(up: false); Thread.sleep(forTimeInterval: 0.6)
        }
        return nil
    }
    private func drag(up: Bool) {
        let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.8)), b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.3))
        (up ? b : a).press(forDuration: 0.05, thenDragTo: up ? a : b, withVelocity: 900, thenHoldForDuration: 0.3)
    }
    /// What's in view: buttons and fields in brackets, words as they are, top to bottom.
    private func onScreen() -> String {
        guard let top = try? app.snapshot() else { return "" }
        var rows: [(CGFloat, String)] = []
        func walk(_ s: XCUIElementSnapshot) {
            let inView = top.frame.intersects(s.frame) && s.frame.width > 1
            if inView, !s.label.isEmpty || !s.identifier.isEmpty {
                let what = s.label.isEmpty ? "#" + s.identifier : s.label
                switch s.elementType {
                case .button, .textField, .switch, .slider, .link, .searchField: rows.append((s.frame.minY, "[\(what)\((s.value as? String).map { ": " + $0 } ?? "")]"))
                case .staticText: rows.append((s.frame.minY, what))
                default: break
                }
            }
            s.children.forEach(walk)
        }
        walk(top)
        return rows.sorted { $0.0 < $1.0 }.map { $0.1.replacingOccurrences(of: "\n", with: " ") }.joined(separator: "\n")
    }
    private func save(_ i: UIImage, _ path: String) throws {
        let s = CGSize(width: (i.size.width * 1311 / i.size.height).rounded(), height: 1311), f = UIGraphicsImageRendererFormat(); f.scale = 1
        try UIGraphicsImageRenderer(size: s, format: f).jpegData(withCompressionQuality: 0.88) { _ in i.draw(in: CGRect(origin: .zero, size: s)) }.write(to: URL(fileURLWithPath: path))
    }
}
