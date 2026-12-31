import Vision
import XCTest

/// Reads the screens with the newest words in every language and prints each line that ends in "…" (CUT) or that runs
/// into the edge of the screen (EDGE). It only reports: a long place name may be cut on purpose, so a person decides.
/// Runs on the demo; the pictures stay in memory.
final class PlainWordsUITests: XCTestCase {
    private static let screens: [(name: String, args: [String], pages: Int)] = [
        ("home", [], 5), ("home-new", ["-dayOne"], 4), ("ask", ["-tab", "ask"], 1), ("trips", ["-tab", "trips", "-tripsMade", "many"], 3),
        ("trips-none", ["-tab", "trips", "-dayOne"], 2), ("friends", ["-tab", "friends"], 3), ("friends-none", ["-tab", "friends", "-dayOne"], 3),
        ("requests", ["-tab", "friends", "-requestsPage"], 1), ("passport", ["-tab", "passport"], 8), ("passport-new", ["-tab", "passport", "-dayOne"], 3),
        ("spot", ["-place", "cicheti"], 4), ("log", ["-place", "cicheti", "-log"], 3), ("logged", ["-place", "cicheti", "-log", "-moment"], 2),
        ("profile", ["-profile"], 4), ("pro", ["-profile", "-paywall"], 3), ("pro-offer", ["-proNudge", "offer", "-proPromo", "0"], 1),
        ("goal", ["-goalPage"], 2), ("surprise", ["-surpriseResult"], 1), ("showdown", ["-showdown", "start"], 1),
        ("hitlist-none", ["-hitlist", "-dayOne"], 1), ("import", ["-import"], 2), ("how", ["-how"], 3),
    ]

    func testEnglish() throws { try read("en", "en_GB") }
    func testSpanish() throws { try read("es", "es_ES") }
    func testBrazilian() throws { try read("pt-BR", "pt_BR") }
    func testPortuguese() throws { try read("pt-PT", "pt_PT") }
    func testPolish() throws { try read("pl", "pl_PL") }

    private func read(_ language: String, _ locale: String) throws {
        let app = XCUIApplication()
        for s in Self.screens {
            app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "9", "-AppleLanguages", "(\(language))", "-AppleLocale", locale] + s.args
            app.launch()
            sleep(6)
            var seen = Set<String>(), lines = 0
            for page in 0..<s.pages {
                if page > 0 { app.swipeUp(velocity: .slow); sleep(1) }
                for (text, box) in try words(language) {
                    lines += 1
                    let cut = text.hasSuffix("…") || text.hasSuffix("..")
                    guard cut || box.maxX > 0.99, seen.insert(text).inserted else { continue }
                    print("\n\(cut ? "CUT" : "EDGE") \(language) \(s.name) \(page + 1): \(text)")
                }
            }
            print("\nREAD \(language) \(s.name): \(lines) lines")
            XCTAssertGreaterThan(lines, 0, "Nothing could be read on \(s.name) in \(language)")
        }
    }

    private func words(_ language: String) throws -> [(String, CGRect)] {
        guard let picture = XCUIScreen.main.screenshot().image.cgImage else { return [] }
        let ask = VNRecognizeTextRequest()
        ask.recognitionLevel = .accurate
        ask.usesLanguageCorrection = false
        let can = try ask.supportedRecognitionLanguages()
        ask.recognitionLanguages = [language, String(language.prefix(2)), "pt-BR", "en-US"].compactMap { l in can.first { $0.hasPrefix(l) } }
        try VNImageRequestHandler(cgImage: picture).perform([ask])
        return (ask.results ?? []).compactMap { r in r.topCandidates(1).first.map { ($0.string, r.boundingBox) } }
    }
}
