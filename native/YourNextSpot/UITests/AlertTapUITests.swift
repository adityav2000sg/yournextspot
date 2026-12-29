import XCTest

/// Taps each alert and photographs where it lands. The alerts come from the Mac (scripts outside the repo, `simctl push`),
/// so this does nothing unless TEST_RUNNER_ALERTS names them, comma separated, and TEST_RUNNER_LOG_OUT a folder.
/// A name that starts with "cold-" is tapped with Chili closed. Turn alerts on first (BecauseUITests/testAlertsAskTurnsOn).
final class AlertTapUITests: XCTestCase {
    func testEachAlertOpensItsPage() throws {
        let env = ProcessInfo.processInfo.environment
        guard let names = env["ALERTS"], let out = env["LOG_OUT"] else { throw XCTSkip("No alerts named") }
        let app = XCUIApplication(), home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launchArguments = (env["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        for name in names.split(separator: ",").map(String.init) {
            app.launch(); sleep(5)
            if name.hasPrefix("cold-") { app.terminate() } else { XCUIDevice.shared.press(.home) }
            sleep(2)
            try? "go".write(toFile: "\(out)/\(name).ready", atomically: true, encoding: .utf8)
            let banner = home.otherElements["NotificationShortLookView"].firstMatch
            guard banner.waitForExistence(timeout: 25) else { print("ALERT-NONE \(name)"); continue }
            print("ALERT-SAYS \(name): \(banner.label)")
            try? banner.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(out)/\(name)-banner.png"))
            banner.tap()
            sleep(7)
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
        }
    }
}
