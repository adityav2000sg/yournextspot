// What the map calls itself at each zoom. Run on the Mac, from native/YourNextSpot. MapName.swift has views in it, so only its
// first half is taken:
//   mkdir -p /tmp/mapname && sed '/^@MainActor/,$d' Sources/MapName.swift > /tmp/mapname/MapLevel.swift && cp scripts/map-name-test.swift /tmp/mapname/main.swift && swiftc -swift-version 5 -o /tmp/mapname/t /tmp/mapname/MapLevel.swift /tmp/mapname/main.swift && /tmp/mapname/t Resources/outlines.json
import Foundation

let o = Outlines(data: FileManager.default.contents(atPath: CommandLine.arguments[1]))
var bad = 0
func at(_ lat: Double, _ lng: Double, _ km: Double, was: MapLevel? = nil) -> MapLevel? {
    MapLevel.of(km: km, seen: MapLevel.spread(lat: lat, lng: lng, km: km).map { o.country(lat: $0.lat, lng: $0.lng) }, was: was, continent: Outlines.continent)
}
func check(_ what: String, _ got: MapLevel?, _ want: MapLevel?) {
    if got == want { print("ok   \(what): \(got?.name(Locale(identifier: "en")) ?? got.map { "\($0)" } ?? "the last name stays")") } else { bad += 1; print("BAD  \(what): got \(String(describing: got)), wanted \(String(describing: want))") }
}
// Boss's own example, zooming in on New York.
check("far out", at(40.7, -74, 30_000), .world)
check("the Americas", at(39.5, -98.3, 21_000), .continent("019"))
check("the Americas, from the Caribbean", at(15, -80, 18_000), .continent("019"))
// 17,000 km off, a phone shows about 4,500 km from side to side: coast to coast.
check("the whole of the United States", at(39.5, -98.3, 17_000), .country("US"))
check("closer over Kansas", at(39.5, -98.3, 2_000), .country("US"))
check("New York", at(40.72, -73.98, 200), .city)
check("New York, 900 km up", at(40.72, -73.98, 900), .city)
check("New York, further out", at(40.72, -73.98, 1_800), .country("US"))
check("Brooklyn", at(40.65, -73.95, 25), .area)
// Small countries, coasts and open water.
check("the Emirates", at(24.3, 54.4, 900), .country("AE"))
check("Dubai", at(25.2, 55.27, 150), .city)
check("Europe", at(48.5, 10, 9_000), .continent("150"))
check("Italy", at(42.5, 12.5, 2_500), .country("IT"))
check("Portugal, half of it sea", at(39.5, -8.6, 1_200), .country("PT"))
check("Japan", at(36.5, 138.5, 2_500), .country("JP"))
check("Africa", at(5, 20, 14_000), .continent("002"))
check("the middle of the Pacific", at(0, -140, 3_000), nil)
check("the Gulf, off Dubai", at(25.6, 54.6, 1_500), .country("AE"))
// A small pinch across a line doesn't flip the name back and forth.
check("just past the city line", at(25.2, 55.27, 360, was: .city), .city)
check("well past it", at(25.2, 55.27, 700, was: .city), .country("AE"))
check("just past the world line", at(40, -98, 27_000, was: .continent("019")), .continent("019"))
check("Fiji, on the date line", at(-17.8, 178, 500), .country("FJ"))
// Out of a country's own name, with a capital. ("Worldwide" is the app's own word, in its string table.)
for (l, want) in [("en", "France"), ("es", "Francia"), ("pl", "Francja")] {
    let got = MapLevel.country("FR").name(Locale(identifier: l)); if got != want { bad += 1; print("BAD  \(l): \(got ?? "nothing")") }
}
print(bad == 0 ? "all passed" : "\(bad) failed"); exit(bad == 0 ? 0 : 1)
