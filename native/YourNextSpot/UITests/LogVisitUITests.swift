import XCTest

/// A visit logged by hand, start to finish: Save asks for a verdict, the verdict you tap is the one saved, and a photo added
/// on the form is on the visit afterwards. Runs on the demo's spots; nothing reaches the server.
///
///     TEST_RUNNER_LOG_OUT=/some/folder keeps a picture of every step.
final class LogVisitUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-place", "cicheti", "-log"]
            + (ProcessInfo.processInfo.environment["LOG_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
    }

    func testLogWithAPhoto() {
        let save = app.buttons["Log it"], verdict = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Verdict'")).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 15))
        XCTAssertTrue(verdict.waitForExistence(timeout: 5))
        XCTAssertEqual(verdict.value as? String, "Not picked yet")
        shot("1-open")

        save.tap()
        XCTAssertTrue(app.staticTexts["Say how it was first."].waitForExistence(timeout: 3), "Save didn't ask for a verdict")
        XCTAssertFalse(app.buttons["Done"].exists, "Saved a verdict nobody gave")
        sleep(1); shot("2-asked")

        verdict.coordinate(withNormalizedOffset: CGVector(dx: 0.72, dy: 0.76)).tap()
        XCTAssertTrue((verdict.value as? String ?? "").hasPrefix("Would go back"), "Got \(verdict.value ?? "nothing")")
        XCTAssertFalse(app.staticTexts["Say how it was first."].exists)
        sleep(1); shot("3-verdict")

        // Which one wins? Ours, as often as it asks.
        for _ in 0..<4 where app.staticTexts["Which one wins?"].exists { app.buttons["It's a tie"].tap(); sleep(1) }
        let add = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Add photos or videos'")).firstMatch
        for _ in 0..<12 where !(add.exists && add.isHittable) { app.swipeUp(velocity: .slow) }
        add.tap()
        let photo = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo,' OR identifier == 'PXGGridLayout-Info'")).firstMatch
        if !photo.waitForExistence(timeout: 75) {
            shot("picker")
            if let out = ProcessInfo.processInfo.environment["LOG_OUT"] { try? app.debugDescription.write(toFile: out + "/picker.txt", atomically: true, encoding: .utf8) }
            return XCTFail("No photos to pick from. On screen: \(app.debugDescription.split(separator: "\n").filter { $0.contains("label:") }.suffix(25).joined(separator: " | "))")
        }
        // Apple's picker runs in a process of its own, so its pictures never count as hittable: tap the spot instead.
        sleep(2); shot("4-picker")
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); sleep(1)
        let level = app.buttons["Collections"].firstMatch
        XCTAssertTrue(level.waitForExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.width * 0.9, dy: level.frame.midY)).tap()
        XCTAssertTrue(app.buttons["Remove photo"].firstMatch.waitForExistence(timeout: 20), "The photo never came in")
        save.tap()
        XCTAssertTrue(app.buttons["Share your card"].firstMatch.waitForExistence(timeout: 20), "No finished card")
        sleep(4); shot("5-photo")

        XCTAssertFalse(app.buttons["Undo"].exists, "Undo sits over the headline")
        app.buttons["Done"].tap()
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "No way back once the screen closes")
        XCTAssertTrue(undo.waitForNonExistence(timeout: 10), "Undo never left")
        XCTAssertTrue(app.buttons["Directions"].waitForExistence(timeout: 10), "Not back on the spot's page")
        sleep(2); shot("6-page")
        for i in 0..<4 { app.swipeUp(velocity: .slow); sleep(1); shot("7-visits\(i)") }
    }

    private func shot(_ name: String) {
        guard let out = ProcessInfo.processInfo.environment["LOG_OUT"] else { return }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }
}
