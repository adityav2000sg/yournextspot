import XCTest

extension XCUIApplication {
    /// Home's "Find a spot", then "Pick for me" on that page.
    func surpriseMe(file: StaticString = #filePath, line: UInt = #line) {
        let go = buttons["Find a spot"].firstMatch, surprise = buttons["Pick for me"].firstMatch
        if !surprise.exists { XCTAssertTrue(go.waitForExistence(timeout: 15), "No Find a spot", file: file, line: line); go.tap() }
        XCTAssertTrue(surprise.waitForExistence(timeout: 15), "No Pick for me", file: file, line: line); sleep(1)
        surprise.tap()
    }
    /// Closes whatever is open, down to Home: "Pick for me" closes to "Find a spot".
    func backHome(file: StaticString = #filePath, line: UInt = #line) {
        let log = buttons["Log it"].firstMatch
        for _ in 0..<4 {
            if log.waitForExistence(timeout: 4), log.isHittable { return }
            let x = buttons.matching(NSPredicate(format: "label == 'Close'")).allElementsBoundByIndex.first { $0.isHittable && $0.frame.width < 60 }
            x?.tap()
        }
        XCTAssertTrue(log.isHittable, "Home never came back", file: file, line: line)
    }
}
