import XCTest

/// A friend's photo on the alert about their visit: a good one, one that never comes, one that's gone, one that isn't a
/// picture. The words always arrive.
/// A simulator doesn't run ChiliAlerts for a test push (seen on iOS 27: no picture, and the link still there). So the photo
/// tests go through TryAlert, which runs the same AlertService inside the app, and the taps through real test pushes, sent
/// by scripts/alert-host.py on the Mac the simulator runs on. iOS starting ChiliAlerts itself needs a real iPhone.
final class AlertPhotoUITests: XCTestCase {
    private var app: XCUIApplication!
    private let phone = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func ask(_ path: String, _ q: [String: String] = [:]) -> [String: Any]? {
        var c = URLComponents(string: "http://127.0.0.1:8123" + path)!
        c.queryItems = q.map { URLQueryItem(name: $0, value: $1) }
        var out: [String: Any]?
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: c.url!) { d, _, _ in
            out = d.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }; done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + 30)
        return out
    }

    private func pictures() -> Int { ask("/kept")?["pictures"] as? Int ?? -1 }

    /// TEST_RUNNER_LOG_OUT=/some/folder keeps a picture of every step.
    private func shot(_ name: String) {
        guard let out = ProcessInfo.processInfo.environment["LOG_OUT"] else { return }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }

    private func launch(_ args: [String]) {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES"] + args
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
    }

    /// Says yes to alerts the way a person does: after logging a visit.
    private func allowAlerts() throws {
        try XCTSkipIf(ask("/kept") == nil, "scripts/alert-host.py isn't running")
        launch(["-place", "cicheti", "-log", "-nudgeAsk"])
        let save = app.buttons["Log it"], verdict = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Verdict'")).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 15))
        XCTAssertTrue(verdict.waitForExistence(timeout: 5))
        verdict.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.76)).tap()
        save.tap()
        let done = app.buttons["Done"]
        for _ in 0..<4 where !done.waitForExistence(timeout: 3) && app.staticTexts["Which one wins?"].exists { app.buttons["Too close to call"].tap(); sleep(1) }
        if !done.exists && save.exists && save.isHittable { save.tap() }
        XCTAssertTrue(done.waitForExistence(timeout: 12), "No finished card")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Hear what friends think'")).firstMatch
        // Not there when an earlier test already said yes.
        if row.waitForExistence(timeout: 12) {
            XCTAssertTrue(row.wait(for: \.isHittable, toEqual: true, timeout: 20))
            row.tap()
            let allow = phone.buttons["Allow"]
            if allow.waitForExistence(timeout: 8) { allow.tap() }
        }
    }

    /// Sends one and says how long it took to show.
    @discardableResult
    private func alert(_ kind: String, _ title: String) -> (XCUIElement, TimeInterval) {
        let sent = ask("/push", ["kind": kind, "title": title, "body": "They loved it. It's on your list."])
        XCTAssertEqual(sent?["sent"] as? Bool, true, "Not sent: \(sent?["why"] ?? "")")
        let start = Date()
        let banner = phone.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 20), "The \(kind) alert never showed")
        let took = Date().timeIntervalSince(start)
        shot("alert-\(kind)")
        return (banner, took)
    }

    /// Runs the alert through AlertService. How long it took, and whether it has a photo.
    private func made(_ link: String, _ title: String) throws -> (seconds: Double, photo: Bool) {
        launch(["-tryAlert", link, "-tryAlertTitle", title])
        let banner = phone.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS ' photo, link '", title)).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 40), "\(title): the alert never showed")
        let words = banner.label
        shot(title)
        XCTAssertTrue(words.contains("They loved it."), "The words changed")
        XCTAssertTrue(words.contains("link gone"), "The photo's link stayed with the alert")
        let found = try XCTUnwrap(words.firstMatch(of: #/([0-9.]+)s, ([0-9]) photo/#), words)
        return (try XCTUnwrap(Double(String(found.1))), found.2 == "1")
    }

    func testAGoodPhotoComesWithTheWords() throws {
        try allowAlerts()
        let before = pictures()
        let good = try made("https://images.pexels.com/photos/29707927/pexels-photo-29707927.jpeg?w=1200", "Mei went to Candlenut")
        XCTAssertTrue(good.photo, "No photo")
        XCTAssertLessThan(good.seconds, 6.5)
        XCTAssertEqual(pictures(), before + 1, "iOS didn't keep the picture")
    }

    /// Words alone, and never long after.
    func testTheWordsComeWithoutAPhoto() throws {
        try allowAlerts()
        let before = pictures()
        for (link, title) in [("https://images.pexels.com/photos/1/none.jpeg", "Arjun went to Level33"), ("https://example.com/", "Priya went to Atlas"),
                              ("http://images.pexels.com/photos/29707927/pexels-photo-29707927.jpeg?w=1200", "Priya went to Kiln")] {
            let r = try made(link, title)
            XCTAssertFalse(r.photo, "\(title): a picture from nowhere")
            XCTAssertLessThan(r.seconds, 6.5, title)
        }
        let slow = try made("https://10.255.255.1/none.jpg", "Sam went to Tiong Bahru")
        XCTAssertFalse(slow.photo)
        XCTAssertLessThan(slow.seconds, 7, "A slow photo held the words back")
        XCTAssertEqual(pictures(), before, "A picture from nowhere")
    }

    /// Chili in the background: a tap opens the friend's visit.
    func testATapOpensTheirVisit() throws {
        try allowAlerts()
        XCUIDevice.shared.press(.home)
        let (banner, _) = alert("good", "Mei is obsessed with Candlenut")
        banner.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "Chili didn't open")
        let note = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'buah keluak fried rice'")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 12), "Not on their visit")
        shot("tapped")
    }

    /// Chili closed: a tap still opens it, and it stays open.
    func testATapWhenChiliIsClosed() throws {
        try allowAlerts()
        app.terminate()
        let (banner, _) = alert("good", "Mei would go back to Candlenut")
        banner.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "Chili didn't open")
        sleep(4)
        XCTAssertEqual(app.state, .runningForeground, "Chili closed itself")
    }
}
