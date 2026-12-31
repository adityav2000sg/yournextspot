import XCTest
@testable import GuideCore

final class TypeFitTests: XCTestCase {
    private func w(_ kind: String = "restaurant", _ moment: String = "Dinner", _ verdict: Int = 4, city: String = "Dubai", area: String = "Al Wasl", place: String) -> TypeFit.Went {
        .init(kind: kind, moment: moment, verdict: verdict, city: city, area: area, place: place)
    }
    func testNothingBeforeFourVisits() { XCTAssertTrue(TypeFit.all((0..<3).map { w(place: "\($0)") }).isEmpty) }
    func testAnExplorer() {
        let vs = (0..<10).map { w(city: $0 < 5 ? "Dubai" : "London", area: "a\($0)", place: "p\($0)") }, f = TypeFit.all(vs)
        XCTAssertEqual(f.first?.key, "explorer"); XCTAssertEqual(f.first?.figure, 10); XCTAssertEqual(f.first?.strength ?? 0, 1.25, accuracy: 0.001)
        XCTAssertEqual(f.first { $0.key == "globetrotter" }?.strength, 0.5)
        XCTAssertEqual(TypeFit.count("explorer", vs)?.n, 10); XCTAssertNil(TypeFit.count("cocktail", vs)); XCTAssertNil(TypeFit.count("gem", vs))
    }
    func testCafesNeedThreeOfThem() {
        XCTAssertFalse(TypeFit.all((0..<6).map { w("coffee", place: "\($0 % 2)") }).contains { $0.key == "cafe" })
        XCTAssertEqual(TypeFit.all((0..<6).map { w("coffee", place: "\($0 % 3)") }).first { $0.key == "cafe" }?.strength, 2)
    }
    func testMorningsAreCoffeeOrBrunch() {
        XCTAssertTrue(TypeFit.all((0..<4).map { w("coffee", "Morning", place: "\($0)") }).contains { $0.key == "ritual" })
        XCTAssertTrue(TypeFit.all((0..<4).map { w("restaurant", "Brunch", place: "\($0)") }).contains { $0.key == "brunch" })
    }
    func testRatingsNeedEight() {
        XCTAssertFalse(TypeFit.all((0..<7).map { w(place: "\($0)") }).contains { $0.key == "critic" })
        let hard = TypeFit.all((0..<8).map { w("restaurant", "Dinner", 3, place: "\($0)") })
        XCTAssertEqual(hard.first { $0.key == "critic" }?.strength ?? 0, 1, accuracy: 0.001)
    }
}
