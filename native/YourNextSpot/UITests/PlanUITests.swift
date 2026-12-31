import XCTest

/// Making a plan stays in Chili, and a booked table shows on Trips.
final class PlanUITests: XCTestCase {
    private func open(_ more: String...) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-onboarded", "YES", "-whatsnew.seen", "1.3.6"] + more
        app.launch()
        return app
    }
    private func look(_ app: XCUIApplication, _ n: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = n; a.lifetime = .keepAlways; add(a)
    }

    /// The chat opens with the place above the box. Nothing is sent until Send, and then its card is in the chat.
    func testMakeAPlanOpensTheChat() {
        let app = open("-tab", "friends")
        let plan = app.buttons["Make a plan"].firstMatch
        for _ in 0..<12 where !(plan.exists && plan.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(plan.waitForExistence(timeout: 8), "No Make a plan on Friends"); plan.tap()
        let send = app.buttons["chat.ready.send"]
        if !send.waitForExistence(timeout: 4) {
            // Several friends want it, so it asked who.
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Priya' OR label BEGINSWITH 'Arjun' OR label BEGINSWITH 'Mei'")).firstMatch.tap()
        }
        XCTAssertTrue(send.waitForExistence(timeout: 8), "The place isn't in the chat"); look(app, "ready to send")
        send.tap()
        XCTAssertTrue(send.waitForNonExistence(timeout: 5)); sleep(2); look(app, "sent")
    }

    /// A table booked in Chili is at the top of Trips, and opens its place.
    func testATableIsOnTrips() {
        let app = open("-tab", "trips", "-outBooked", "-outTable", "7200")
        let row = app.descendants(matching: .any)["trips.tables"].buttons.firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "The table isn't on Trips"); look(app, "trips"); row.tap()
        XCTAssertTrue(app.buttons["place.table"].waitForExistence(timeout: 10) || app.descendants(matching: .any)["place.table"].exists, "It didn't open its place"); look(app, "its place")
    }

    /// Passport's one row for the past opens Your years, and a year opens its visits.
    func testYourYears() {
        let app = open("-tab", "passport")
        let row = app.buttons["yourYears"].firstMatch
        for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(row.waitForExistence(timeout: 8), "No Your years on Passport"); row.tap()
        XCTAssertTrue(app.staticTexts["Your years"].firstMatch.waitForExistence(timeout: 8)); sleep(2); look(app, "your years")
        let year = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'years.2'")).firstMatch
        XCTAssertTrue(year.waitForExistence(timeout: 5)); year.tap(); sleep(2); look(app, "a year")
        XCTAssertFalse(year.isHittable, "The year didn't open")
    }
}
