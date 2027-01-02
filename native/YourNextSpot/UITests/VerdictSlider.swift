import XCTest

/// Log it asks with the slider: five stops, Never again on the left and Obsessed on the right. At the largest text it's a
/// button for each instead, so both ways are tried.
extension XCUIApplication {
    static let verdictWords = ["Never again", "Meh", "Solid", "Would go back", "Obsessed"]

    /// The slider in front, if there's one that can be touched.
    var verdictSlider: XCUIElement? {
        descendants(matching: .any).matching(NSPredicate(format: "label == 'Verdict'")).allElementsBoundByIndex.last(where: \.isHittable)
    }

    /// The question is up.
    @discardableResult func asksHowItWas(_ seconds: TimeInterval = 10) -> Bool {
        let end = Date.now.addingTimeInterval(seconds)
        repeat { if verdictSlider != nil || staticTexts["So, how was it?"].exists { return true }; usleep(300_000) } while Date.now < end
        return false
    }

    /// The one button that saves the form. Home and the place's page have one of a like name behind it.
    func saveLog(file: StaticString = #filePath, line: UInt = #line) {
        let all = buttons.matching(identifier: "Log it")
        XCTAssertTrue(all.firstMatch.waitForExistence(timeout: 10), "No Log it on the form", file: file, line: line)
        (all.allElementsBoundByIndex.last(where: \.isHittable) ?? all.firstMatch).tap()
    }

    /// Where that verdict sits on the slider, or its button.
    func verdictSpot(_ word: String, wait seconds: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line) -> XCUICoordinate {
        let end = Date.now.addingTimeInterval(seconds)
        repeat {
            if let s = verdictSlider, let i = Self.verdictWords.firstIndex(of: word) {
                // The first and last stops are half a mark in from the card's own 20 points.
                let edge = 42 / s.frame.width
                return s.coordinate(withNormalizedOffset: CGVector(dx: edge + (1 - 2 * edge) * CGFloat(i) / 4, dy: 0.74))
            }
            if let b = buttons.matching(NSPredicate(format: "label == %@", word)).allElementsBoundByIndex.last(where: \.isHittable) {
                return b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            }
            usleep(400_000)
        } while Date.now < end
        XCTFail("\(word) never came", file: file, line: line)
        return coordinate(withNormalizedOffset: .zero)
    }

    func say(_ word: String, file: StaticString = #filePath, line: UInt = #line) { verdictSpot(word, file: file, line: line).tap() }
}
