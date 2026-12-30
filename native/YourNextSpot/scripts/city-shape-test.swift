// Every city's outline: real spots have to lie inside their own city's shape. From native/YourNextSpot:
//   mkdir -p /tmp/cs && cp scripts/city-shape-test.swift /tmp/cs/main.swift && swiftc -swift-version 5 -o /tmp/cs/t Sources/CityShape.swift Sources/TripCities.swift /tmp/cs/main.swift && /tmp/cs/t Resources/city-outlines.json
import Foundation

func locCity(_ s: String) -> String { s }
let shapes = CityShape.read(try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
var failed = 0
func check(_ ok: Bool, _ what: String) { if !ok { failed += 1; print("WRONG", what) } }

/// Well-known streets and buildings, by their own coordinates.
let known: [(String, Double, Double)] = [
    ("delhi|IN", 28.6315, 77.2167),
    ("delhi|IN", 28.5535, 77.1926),
    ("mumbai|IN", 18.922, 72.8347),
    ("mumbai|IN", 19.0596, 72.8295),
    ("singapore|SG", 1.2838, 103.8591),
    ("dubai|AE", 25.1972, 55.2744),
    ("dubai|AE", 25.0805, 55.1403),
    ("dubai|AE", 25.2048, 55.2561),
    ("london|GB", 51.5117, -0.124),
    ("london|GB", 51.4613, -0.1156),
    ("milan|IT", 45.4642, 9.19),
    ("milan|IT", 45.452, 9.1757),
    ("tokyo|JP", 35.6595, 139.7005),
    ("tokyo|JP", 35.6717, 139.765),
    ("new york|US", 40.7306, -73.9866),
    ("new york|US", 40.7143, -73.9614),
    ("paris|FR", 48.859, 2.36),
    ("istanbul|TR", 41.0256, 28.9744),
    ("istanbul|TR", 40.99, 29.029),
    ("seoul|KR", 37.534, 126.9947),
    ("bangkok|TH", 13.73, 100.58),
    ("hong kong|HK", 22.2816, 114.155),
    ("sydney|AU", -33.883, 151.211),
    ("melbourne|AU", -37.8136, 144.9631),
    ("lisbon|PT", 38.711, -9.143),
    ("porto|PT", 41.1408, -8.614),
    ("athens|GR", 37.976, 23.726),
    ("mexico city|MX", 19.415, -99.169),
    ("sao paulo|BR", -23.561, -46.672),
    ("santorini|GR", 36.4618, 25.3753),
    ("bali|ID", -8.6478, 115.1385),
    ("goa|IN", 15.553, 73.754),
    ("manila|PH", 14.553, 121.048),
    ("lima|PE", -12.119, -77.03),
    ("abu dhabi|AE", 24.487, 54.357),
    ("san francisco|US", 37.76, -122.42),
    ("copenhagen|DK", 55.67, 12.55),
    ("zurich|CH", 47.377, 8.525),
    ("venice|IT", 45.434, 12.339),
    ("washington|US", 38.912, -77.032),
]
for (key, lat, lng) in known { check(shapes[key]?.holds(.init(lat: lat, lng: lng)) == true, "\(key) \(lat) \(lng)") }
// Next door isn't in it.
check(shapes["delhi|IN"]?.holds(.init(lat: 28.4950, lng: 77.0890)) == false, "Gurgaon isn't Delhi")
check(shapes["mumbai|IN"]?.holds(.init(lat: 19.0330, lng: 73.0297)) == false, "Navi Mumbai isn't Mumbai")
check(shapes["dubai|AE"]?.holds(.init(lat: 25.3463, lng: 55.4209)) == false, "Sharjah isn't Dubai")
check(shapes["singapore|SG"]?.holds(.init(lat: 1.4927, lng: 103.7414)) == false, "Johor Bahru isn't Singapore")
// Every shape is a city's, not a country's, and its key is one a trip can ask for.
let table = try! JSONDecoder().decode([[String]].self, from: Data(contentsOf: URL(fileURLWithPath: "scripts/city-outlines/cities.json")))
let names = Set(table.map { TripCities.fold($0[0]) + "|" + $0[1] })
check(names.allSatisfy { k in TripCities.named(String(k.split(separator: "|")[0]))?.key != nil }, "a city the app doesn't know")
for (key, s) in shapes {
    check(s.north - s.south < 2 && s.east - s.west < 2, "\(key) is too big")
    check(s.rings.allSatisfy { $0.count >= 4 }, "\(key) has a broken ring")
}
let without = names.filter { shapes[$0] == nil }.sorted()
check(shapes.count > 290, "only \(shapes.count) shapes")
let d = shapes["delhi|IN"]!
let inside = CityShape.Point(lat: 28.6315, lng: 77.2167), out = CityShape.Point(lat: 28.4950, lng: 77.0890)
check(d.fits([out, out]), "two places are too few to tell"); check(!d.fits([inside, inside, out, out]), "half of them outside")
check(d.fits([inside, inside, inside, out]), "one over the edge")
print("\(shapes.count) outlines, \(names.count) cities, without one: \(without.joined(separator: ", "))")
print(failed == 0 ? "all right" : "\(failed) wrong"); exit(failed == 0 ? 0 : 1)
