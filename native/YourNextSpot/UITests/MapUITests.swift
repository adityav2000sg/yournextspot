import XCTest
import CoreLocation

/// Home with no city name on it, and the full map saying what it shows as you zoom.
/// On a Chili server running on this Mac. Never the real server.
final class MapUITests: XCTestCase {
    private var app: XCUIApplication!
    private static let api = ProcessInfo.processInfo.environment["CHILI_API"] ?? "http://localhost:8098"
    private struct Someone { let id: String, token: String }
    private var me: Someone!

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard ["localhost", "127.0.0.1"].contains(URL(string: Self.api)?.host() ?? ""), raw("GET", "/config", nil).0 != 0 else { throw XCTSkip("No Chili server on this Mac") }
        me = signIn("Mia " + String((0..<6).map { _ in "abcdefghijklmnopqrstuvwxyz".randomElement()! }))
        app = XCUIApplication()
    }

    func testTheNameFollowsTheZoom() {
        for (n, la, lo) in [("Al Safadi", 25.2170, 55.2800), ("Bait Maryam", 25.0740, 55.1440), ("Tom and Serg", 25.1440, 55.2300)] { log(me, n, "restaurant", "Lebanese", "Dubai", "AE", la, lo) }
        log(me, "Cicheti", "restaurant", "Italian", "Singapore", "SG", 1.3010, 103.8590)
        // In Dubai, whatever this simulator was last told.
        XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 25.1440, longitude: 55.2300))
        launch("home")
        let map = app.buttons["Your map"].firstMatch
        XCTAssertTrue(map.waitForExistence(timeout: 40), "Home never opened"); sleep(4); shot("m1 home")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "You're in ", "Showing Dubai")).firstMatch.exists, "The city name is still on Home")
        let search = app.buttons["Search and add"].firstMatch, face = app.buttons["Profile"].firstMatch
        XCTAssertEqual(search.frame.midY, face.frame.midY, accuracy: 2, "Search and your picture aren't on one line")
        XCTAssertLessThanOrEqual(search.frame.maxX, face.frame.minX - 8)
        map.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.72)).tap()
        let name = app.buttons["map.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 12), "The full map never opened"); sleep(4); shot("m2 full map")
        var seen = [name.where_]
        func look(_ s: String) { sleep(3); if seen.last != name.where_ { seen.append(name.where_) }; shot(s) }
        for i in 0..<4 { big().pinch(withScale: 3, velocity: 3); look("m3 in \(i)") }
        let close = name.where_
        // Two fingers tapped once is one step out. A pinch by the test slides the map instead.
        for i in 0..<12 where name.where_ != "Worldwide" { big().twoFingerTap(); usleep(700_000); big().twoFingerTap(); look("m4 out \(i)") }
        print("NAMES", seen.joined(separator: " > "))
        // Apple knows no neighbourhood here, only "Sector": one of the names people use, or between them the city's. Brooklyn is looked at below.
let areas = ["Al Quoz", "Downtown Dubai", "Business Bay", "DIFC", "City Walk", "Al Satwa", "Jumeirah", "Umm Suqeim", "Al Barsha", "Dubai Marina", "Dubai Hills"]
        XCTAssertTrue(close == "Dubai, United Arab Emirates" || areas.contains { close.contains($0) } && close.hasSuffix(", Dubai"), "Up close it said \(close)"); XCTAssertFalse(seen.contains { $0.contains("Sector") }, "\(seen)")
        for n in ["Dubai, United Arab Emirates", "United Arab Emirates", "Worldwide"] { XCTAssertTrue(seen.contains(n), "Never said \(n): \(seen)") }
        XCTAssertFalse(seen.contains("")); XCTAssertFalse(seen.contains { $0.contains("\u{2026}") })
        app.buttons["Back"].firstMatch.tap(); XCTAssertTrue(map.waitForExistence(timeout: 8)); sleep(1); shot("m5 home again")
    }

    /// The name fits what fills the screen, not the point under its middle: Boss's screenshots of 31 December, New York from street to
    /// country, and places on the way in. The camera's height in km; a phone shows about a quarter of it from side to side.
    func testTheNameFitsTheScreen() {
        log(me, "Cicheti", "restaurant", "Italian", "Singapore", "SG", 1.3010, 103.8590)
        var wrong: [String] = []
        for (at, want) in [("25.10,55.36,210", "Dubai, United Arab Emirates"), ("48.70,2.38,425", "Paris, France"), ("48.8528,2.3600,2", "4th Arr., Paris"), ("24,53.7,10000", "Middle East"), ("18.7,48.2,19900", "Middle East"),
                           ("39.5,-98.3,17000", "United States"), ("40.72,-73.98,180", "New York, United States"), ("40.72,-73.98,900", "New York, United States"), ("40.678,-73.944,8", "Crown Heights, New York"),
                           ("50,10,10500", "Europe"), ("1.29,103.85,200", "Singapore"), ("-8.45,115.15,500", "Bali, Indonesia")] {
            launch("home", also: ["-map", "-mapAt", at])
            let name = app.buttons["map.name"]
            XCTAssertTrue(name.waitForExistence(timeout: 40), "The full map never opened")
            _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", want), object: name)], timeout: 12)
            print("NAME \(at): \(name.where_)"); shot("m0 " + want + " " + at)
            if name.where_ != want { wrong.append("\(at) says \(name.where_), not \(want)") }
            XCTAssertGreaterThan(name.frame.minX, app.buttons["Back"].firstMatch.frame.maxX, "The name runs under Back")
            XCTAssertLessThanOrEqual(name.frame.maxX, app.frame.maxX - 16, "The bar runs off the screen")
            app.terminate()
        }
        XCTAssertEqual(wrong, [])
    }

    // MARK: Steps

    private func launch(_ tab: String, also: [String] = []) {
        app.launchArguments = ["-api", Self.api, "-localToken", me.token, "-onboarded", "YES", "-whatsnew.seen", "1.3.6", "-pro.nudge", "<7b226f70656e696e6773223a312c22726174696e67223a66616c73657d>", "-asked.sharePhotos", "YES", "-askYes", "-tab", tab] + also
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
    }
    /// The map on top: Home keeps its own underneath.
    private func big() -> XCUIElement { app.maps.allElementsBoundByIndex.max { $0.frame.height < $1.frame.height } ?? app.maps.firstMatch }
    private func shot(_ name: String) {
        let s = app.screenshot(), a = XCTAttachment(screenshot: s); a.name = name; a.lifetime = .keepAlways; add(a)
        if let o = ProcessInfo.processInfo.environment["LOOK_OUT"] { try? s.pngRepresentation.write(to: URL(fileURLWithPath: "\(o)/\(name.replacingOccurrences(of: " ", with: "-")).png")) }
    }

    // MARK: People

    private func signIn(_ name: String) -> Someone {
        let d = raw("POST", "/auth/dev", nil, ["name": name]).1 as? [String: Any], u = d?["user"] as? [String: Any]
        return Someone(id: u?["id"] as? String ?? "", token: d?["token"] as? String ?? "")
    }
    private func log(_ p: Someone, _ name: String, _ kind: String, _ cuisine: String, _ city: String, _ country: String, _ lat: Double, _ lng: Double, dish: String? = nil) {
        let when = Date.now.addingTimeInterval(-86_400 * 20), id = "t-" + name.lowercased().replacingOccurrences(of: " ", with: "-")
        var answers = ["_day": when.formatted(.iso8601.year().month().day())]
        if let dish { answers["dishes"] = "[{\"name\":\"\(dish)\",\"qty\":1,\"star\":true}]" }
        let r = raw("PUT", "/visits/\(UUID().uuidString.lowercased())", p, ["place": ["key": id, "name": name, "experience": kind, "cuisine": cuisine, "area": "", "city": city, "country": country, "lat": lat, "lng": lng, "applePlaceId": id],
            "visitDate": when.ISO8601Format(), "verdict": 5, "moment": "Dinner", "vibes": [String](), "answers": answers, "withNames": [String]()])
        XCTAssertTrue((200..<300).contains(r.0), "\(name): \(r)")
    }
    private func raw(_ method: String, _ path: String, _ p: Someone?, _ body: [String: Any]? = nil) -> (Int, Any?) {
        var r = URLRequest(url: URL(string: Self.api + "/api/native" + path)!, timeoutInterval: 10)
        r.httpMethod = method
        if let p { r.setValue("Bearer " + p.token, forHTTPHeaderField: "Authorization") }
        if let body { r.httpBody = try? JSONSerialization.data(withJSONObject: body); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        var out: (Int, Any?) = (0, nil)
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: r) { d, res, _ in out = ((res as? HTTPURLResponse)?.statusCode ?? 0, d.flatMap { try? JSONSerialization.jsonObject(with: $0) }); done.signal() }.resume()
        _ = done.wait(timeout: .now() + 12)
        return out
    }
}

extension XCUIElement {
    /// What the search bar over a map says it's showing: "Al Wasl, Dubai".
    var where_: String { value as? String ?? "" }
}
