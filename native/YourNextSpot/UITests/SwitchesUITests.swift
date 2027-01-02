import XCTest

/// Turned off from the server without an update: what's off is gone, the rest stays, and it all comes back. Booking is in
/// AskUITests (testBookingSwitchedOff), trips in TripUITests (testPlanningSwitchedOff). CHILI_API: the chats one wants a server.
final class SwitchesUITests: ChatCase {
    private static let line = "http://localhost:8096"

    /// Photos from your past go from Bring in your places, and everything else there stays.
    func testPastPlacesOff() {
        for off in [false, true] {
            app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-asked.account", "YES", "-whatsnew.seen", "9", "-import"] + (off ? ["-off", "pastPlaces"] : [])
            app.launch()
            let timeline = says("Google Maps Timeline"), photos = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Your photos'")).firstMatch
            XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 30) || timeline.exists)
            for _ in 0..<8 where !(timeline.exists && timeline.isHittable) { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(timeline.exists, "The page isn't there. \(buttons)")
            XCTAssertEqual(photos.exists, !off, "Your photos, switched \(off ? "off" : "on")")
            app.terminate()
        }
    }

    /// Pick for me goes from Find a spot, and its picks and Pick with friends stay.
    func testPickForMeOff() {
        for off in [false, true] {
            app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-asked.account", "YES", "-whatsnew.seen", "9", "-tab", "home"] + (off ? ["-off", "pickForMe"] : [])
            app.launch(); ready(app.buttons["Find a spot"], 30); app.buttons["Find a spot"].tap()
            XCTAssertTrue(app.buttons["Another pick"].waitForExistence(timeout: 40), "No pick. \(buttons)")
            XCTAssertTrue(app.buttons["Pick with friends"].waitForExistence(timeout: 10), "Pick with friends went too")
            XCTAssertEqual(app.buttons["Pick for me"].exists, !off, "Pick for me, switched \(off ? "off" : "on")")
            app.terminate()
        }
    }

    /// The server says chats are off: Chats goes from Friends. It says they're on again: Chats is back, with what was in it.
    func testChatsOffAndOnFromTheServer() throws {
        let (ana, ben) = try started()
        defer { without(nil) }
        without(""); launch(ana, fresh: true); ready(app.buttons["chats"])
        without("chats"); launch(ana); sleep(8); launch(ana)
        XCTAssertTrue(app.tabBars.buttons["Friends"].waitForExistence(timeout: 20)); sleep(4)
        XCTAssertFalse(app.buttons["chats"].exists, "Chats are switched off and still there")
        XCTAssertEqual(places(ana, ben).count, 1, "Switching off lost the place on the server")
        without(""); launch(ana); sleep(8); launch(ana)
        ready(app.buttons["chats"]); app.buttons["chats"].tap()
        let talk = app.buttons.matching(identifier: "chats.talk").matching(NSPredicate(format: "label CONTAINS %@", ben.first)).firstMatch
        ready(talk); talk.tap(); XCTAssertTrue(says("Duxton Cellar").waitForExistence(timeout: 15), "What was in the chat is gone")
    }

    private func launch(_ p: Someone, fresh: Bool = false) {
        app.terminate()
        app.launchArguments = (fresh ? ["-freshStart", "-localToken", p.token] : []) + ["-onboarded", "YES", "-asked.sharePhotos", "YES", "-asked.account", "YES", "-whatsnew.seen", "9", "-api", Self.line, "-tab", "friends", "-store", "SGP"] + extra
        app.launch()
    }
    /// What the server's page of switches says: one thing off, "" for everything on, nil for all well.
    private func without(_ name: String?) {
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: URL(string: Self.line + "/__signal/" + (name.map { "without/" + $0 } ?? "without/"))!) { _, _, _ in done.signal() }.resume()
        _ = done.wait(timeout: .now() + 10)
    }
}
