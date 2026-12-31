import CoreText
import XCTest

/// Names in Arabic, in the title font. It carries its own Arabic letters: without them iOS picked a calligraphic font far
/// taller than the line, and the name ran over the faces above it and the date below.
final class ArabicNameUITests: XCTestCase {
    private let names = ["محمخة شاي", "مطعم البيت القديم للمأكولات البحرية", "Makhmakha محمخة شاي", "مقهى ومحمصة ٢٤ - Al Barsha", "چائے خانہ لاہور"]

    /// iOS itself lays the names out with each cut, on a phone that reads English, Arabic or Urdu.
    func testTheTitleFontDrawsArabicItself() throws {
        let fonts = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Fonts")
        for size in [20, 24, 30, 40, 56, 76] {
            let file = fonts.appendingPathComponent("BricolageChili\(size)-SemiBold.ttf")
            let d = try XCTUnwrap((CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as? [CTFontDescriptor])?.first, "iOS can't read \(size)")
            let font = CTFontCreateWithFontDescriptor(d, CGFloat(size), nil)
            let line = CTFontGetAscent(font) + CTFontGetDescent(font)
            XCTAssertEqual(line, CGFloat(size) * 1.2, accuracy: 0.5, "the line is as tall as it was")
            for name in names + ["Were you there?"] {
                for language in ["en", "ar", "ur"] {
                    let text = NSAttributedString(string: name, attributes: [
                        NSAttributedString.Key(kCTFontAttributeName as String): font,
                        NSAttributedString.Key(kCTLanguageAttributeName as String): language])
                    let set = CTLineCreateWithAttributedString(text)
                    for run in (CTLineGetGlyphRuns(set) as? [CTRun]) ?? [] {
                        let used = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String]
                        let ps = CTFontCopyPostScriptName(used as! CTFont) as String
                        XCTAssertEqual(ps, "BricolageChili\(size)-SemiBold", "\(name) in \(language)")
                    }
                    let ink = CTLineGetBoundsWithOptions(set, .useGlyphPathBounds)
                    XCTAssertLessThan(ink.maxY, CTFontGetAscent(font), "\(name) at \(size) runs into what's above it")
                    XCTAssertGreaterThan(ink.minY, -CGFloat(size) * 0.38, "\(name) at \(size) runs into what's below it")
                }
            }
        }
    }

    /// The question a friend sees, with an Arabic name on the card, and its answers in reach.
    func testBeingAddedAtAPlaceWithAnArabicName() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-invite", "-arabicName"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Were you there?"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "محمخة شاي")).firstMatch.exists)
        // Home behind the sheet asks the same thing with a button of the same name: the one in reach is the sheet's.
        let yes = app.buttons.matching(NSPredicate(format: "label == 'I was there'")).allElementsBoundByIndex.last { $0.isHittable }
        XCTAssertNotNil(yes, "The answer is out of reach")
        yes?.tap()
        XCTAssertTrue(app.staticTexts["How was it?"].waitForExistence(timeout: 5))
    }
}
