import XCTest

/// Questions read on the phone, without Claude.
final class AskGuessTests: XCTestCase {
    func testTheCityTheyNamed() {
        for (q, city) in ["Where should I eat in Rome": "Rome", "where should i eat in rome tonight": "Rome", "Where to eat in Nice": "Nice", "Where can I eat in Hallstatt": "Hallstatt",
                          "Where should I eat in Italy": "Italy", "Where should we eat on Friday in Singapore": "Singapore", "¿Dónde como en Roma?": "Rome", "Onde comer em Lisboa": "Lisbon", "Gdzie zjeść w Rzymie": "Rome"] {
            XCTAssertEqual(AskGuess.places(q).where, city, q)
        }
    }
    func testNoCityMeansAroundThem() {
        for q in ["Where should I eat now?", "Somewhere nice for dinner", "Best coffee near me", "Best Hong Kong milk tea near me", "Where should I eat in May", "Best turkey sandwich", "Best place in town"] {
            XCTAssertEqual(AskGuess.places(q).where, "", q)
        }
    }
    func testWhatTheyWant() {
        XCTAssertEqual(AskGuess.places("Best ramen in Tokyo").dishes, ["ramen"])
        XCTAssertEqual(AskGuess.places("Best bar in New York").kind, "bar")
        XCTAssertEqual(AskGuess.places("Best coffee near me").kind, "cafe")
    }
}
