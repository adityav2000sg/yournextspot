import XCTest

/// Photographs every screen in a list, each scrolled from top to bottom, for looking at them all side by side. Only runs when
/// it's given a list (TEST_RUNNER_TOUR) and a folder (TEST_RUNNER_LOG_OUT). Demo data only; the pictures stay off the repo.
///
///     name | launch arguments | seconds to wait | most pictures | things to tap first, ; between
final class TourUITests: XCTestCase {
    func testTour() throws {
        let env = ProcessInfo.processInfo.environment
        guard let list = env["TOUR"], let out = env["LOG_OUT"], let text = try? String(contentsOfFile: list, encoding: .utf8) else {
            throw XCTSkip("Needs a list of screens")
        }
        continueAfterFailure = true
        let extra = (env["LOG_ARGS"] ?? "").split(separator: " ").map(String.init)
        let app = XCUIApplication()
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            let p = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard p.count >= 4 else { continue }
            app.terminate()
            app.launchArguments = (p[1].contains("-noDemo") ? [] : ["-demo"]) + (p[1].contains("-city") ? [] : ["-city", "singapore"]) + (p[1].contains("-onboarding") ? [] : ["-onboarded", "YES"])
                + ["-appearance", "1", "-AppleLanguages", "(en)", "-AppleLocale", "en_SG"] + p[1].split(separator: " ").map(String.init) + extra
            app.launch()
            Thread.sleep(forTimeInterval: Double(p[2]) ?? 4)
            var missed = ""
            for t in (p.count > 4 ? p[4] : "").split(separator: ";").map({ $0.trimmingCharacters(in: .whitespaces) }) {
                if t.hasPrefix("type:") { app.typeText(String(t.dropFirst(5))); Thread.sleep(forTimeInterval: 3); continue }
                if t.hasPrefix("at:") {
                    let xy = t.dropFirst(3).split(separator: ",").compactMap { Double($0) }
                    app.coordinate(withNormalizedOffset: CGVector(dx: xy[0], dy: xy[1])).tap(); Thread.sleep(forTimeInterval: 2.5); continue
                }
                let q = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH[c] %@ OR identifier == %@", t, t))
                var hit = false
                for _ in 0..<8 {
                    if let e = q.allElementsBoundByIndex.first(where: { $0.isHittable && $0.frame.midY < app.frame.height * 0.88 }) { e.tap(); hit = true; break }
                    drag(app)
                }
                if !hit { missed += " " + t }
                Thread.sleep(forTimeInterval: 2.5)
            }
            if !missed.isEmpty { print("TOUR-MISSED \(p[0]):\(missed)") }
            var last: [UInt8] = []
            for n in 1...max(1, Int(p[3]) ?? 1) {
                let image = XCUIScreen.main.screenshot().image, now = tiny(image)
                if !last.isEmpty, zip(now, last).filter({ abs(Int($0) - Int($1)) > 12 }).count < 25 { break }
                last = now
                try? save(image, "\(out)/\(p[0])\(n > 1 ? "-\(n)" : "").jpg")
                if n < Int(p[3]) ?? 1 { drag(app); Thread.sleep(forTimeInterval: 0.8) }
            }
            print("TOUR-DONE \(p[0])")
        }
    }

    private func drag(_ app: XCUIApplication) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.84)), to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.34))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: 900, thenHoldForDuration: 0.3)
    }
    private func save(_ i: UIImage, _ path: String) throws {
        let s = CGSize(width: (i.size.width * 956 / i.size.height).rounded(), height: 956), f = UIGraphicsImageRendererFormat(); f.scale = 1
        try UIGraphicsImageRenderer(size: s, format: f).jpegData(withCompressionQuality: 0.88) { _ in i.draw(in: CGRect(origin: .zero, size: s)) }
            .write(to: URL(fileURLWithPath: path))
    }
    /// A 24 by 52 grey copy, to tell whether anything moved.
    private func tiny(_ i: UIImage) -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 24 * 52)
        guard let c = CGContext(data: &b, width: 24, height: 52, bitsPerComponent: 8, bytesPerRow: 24, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0),
              let g = i.cgImage else { return b }
        c.draw(g, in: CGRect(x: 0, y: 0, width: 24, height: 52)); return b
    }
}
