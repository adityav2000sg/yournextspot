import XCTest

/// A receipt the phone can't read is typed in by hand, and its photo never goes anywhere.
/// Needs scripts/ask-stub.mjs in front of a Chili server on this Mac: it counts what each account sends.
final class ReceiptUITests: XCTestCase {
    private static let api = ProcessInfo.processInfo.environment["CHILI_ASK_API"] ?? "http://localhost:8098"
    private var app: XCUIApplication!
    private var token = ""

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard ["localhost", "127.0.0.1"].contains(URL(string: Self.api)?.host() ?? ""), raw("GET", "/config").0 != 0 else { throw XCTSkip("No Chili server on this Mac") }
        token = raw("POST", "/auth/dev", ["name": "Rita " + String(UUID().uuidString.prefix(6))]).1["token"] as? String ?? ""
        XCTAssertFalse(token.isEmpty)
        app = XCUIApplication()
    }

    func testAnUnreadableReceiptSendsNothing() {
        let when = Date.now.addingTimeInterval(-86_400 * 9)
        let r = raw("PUT", "/visits/\(UUID().uuidString.lowercased())", ["place": ["key": "t-cicheti", "name": "Cicheti", "experience": "restaurant", "cuisine": "Italian", "area": "Kampong Glam", "city": "Singapore", "country": "SG", "lat": 1.3010, "lng": 103.8590, "applePlaceId": "t-cicheti"],
            "visitDate": when.ISO8601Format(), "verdict": 5, "moment": "Dinner", "vibes": [String](), "answers": ["_day": when.formatted(.iso8601.year().month().day())], "withNames": [String](), "note": ""])
        XCTAssertTrue((200..<300).contains(r.0), "\(r)")
        // Once to fetch the visit, then again straight onto logging there.
        let base = ["-api", Self.api, "-localToken", token, "-onboarded", "YES", "-whatsnew.seen", "1.3.6", "-pro.nudge", "<7b226f70656e696e6773223a312c22726174696e67223a66616c73657d>", "-asked.sharePhotos", "YES", "-asked.account", "YES", "-tab", "home"]
        app.launchArguments = base; app.launch(); XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 40))
        // On a slow Mac the visit can take a while to come down, and there's nothing to open until it has.
        let there = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Cicheti'")).firstMatch
        for _ in 0..<30 where !there.exists { sleep(1) }
        XCTAssertTrue(there.exists, "The visit never came down"); sleep(3); app.terminate()
        app.launchArguments = base + ["-place", "t-cicheti", "-log", "-receiptBlank"]; app.launch()
        let snap = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Snap the receipt'")).firstMatch
        let opened = app.buttons["Log it"].waitForExistence(timeout: 20)
        for _ in 0..<12 where !(snap.exists && snap.isHittable) { app.swipeUp(velocity: .slow) }
        if !(snap.exists && snap.isHittable) { XCTFail("No way to snap the receipt. Logging opened: \(opened). On screen: \(onScreen())") }
        snap.tap()
        // No wait for a server: the phone's own answer, then typing it in.
        let byHand = app.buttons["Just enter the total"]
        XCTAssertTrue(byHand.waitForExistence(timeout: 10), "It didn't say it couldn't read it"); byHand.tap()
        let add = app.buttons["Add a dish or a drink"]
        XCTAssertTrue(add.waitForExistence(timeout: 6)); add.tap()
        let what = app.textFields["What was it?"]; XCTAssertTrue(what.waitForExistence(timeout: 6)); what.tap(); what.typeText("Tiramisu")
        let price = app.textFields["0.00"].firstMatch; price.tap(); price.typeText("16"); app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(app.textFields.matching(NSPredicate(format: "value == 'Tiramisu'")).firstMatch.waitForExistence(timeout: 6), "The item typed in isn't there")
        let seen = raw("GET", "/test/read"); XCTAssertEqual(seen.0, 200); XCTAssertEqual(seen.1["receipts"] as? Int, 0, "The photo was sent")
    }

    /// What's there when something isn't: a picture and every element kept with the test, and the words in one line for a log
    /// that keeps neither. Everyone and everything here is made up.
    private func onScreen() -> String {
        let shot = app.screenshot(), tree = app.debugDescription
        let a = XCTAttachment(screenshot: shot), b = XCTAttachment(string: tree)
        a.name = "what was there"; b.name = "every element"; a.lifetime = .keepAlways; b.lifetime = .keepAlways; add(a); add(b)
        if let o = ProcessInfo.processInfo.environment["LOOK_OUT"] {
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: "\(o)/receipt-missing.png")); try? tree.write(toFile: "\(o)/receipt-missing.txt", atomically: true, encoding: .utf8)
        }
        let words = (app.buttons.allElementsBoundByIndex + app.staticTexts.allElementsBoundByIndex).filter(\.exists).map(\.label).filter { !$0.isEmpty }
        return words.prefix(40).map { String($0.prefix(40)) }.joined(separator: " | ").replacingOccurrences(of: "\n", with: " ")
    }

    private func raw(_ method: String, _ path: String, _ body: [String: Any]? = nil) -> (Int, [String: Any]) {
        var r = URLRequest(url: URL(string: Self.api + "/api/native" + path)!, timeoutInterval: 10)
        r.httpMethod = method
        if !token.isEmpty { r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let body { r.httpBody = try? JSONSerialization.data(withJSONObject: body); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        var out: (Int, [String: Any]) = (0, [:])
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: r) { d, res, _ in out = ((res as? HTTPURLResponse)?.statusCode ?? 0, d.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]); done.signal() }.resume()
        _ = done.wait(timeout: .now() + 12)
        return out
    }
}
