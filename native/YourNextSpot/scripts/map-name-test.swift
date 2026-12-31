// What the map calls itself, from the street to the world, over 65 places. Run it with scripts/map-name-test.sh.
import Foundation

func f(_ p: String) -> Data? { FileManager.default.contents(atPath: "Resources/" + p + ".json") }
let sense = MapSense(outlines: Outlines(data: f("outlines")), towns: Town.read(f("map-towns")), shapes: CityShape.read(f("city-outlines")!))
let words = ["ME": "Middle East", "035": "Southeast Asia", "030": "East Asia", "034": "South Asia", "013": "Central America", "029": "Caribbean", "002": "Africa", "142": "Asia", "150": "Europe",
             "009": "Oceania", "003": "North America", "005": "South America", "019": "Americas"]
func say(_ m: MapSpot?) -> String {
    switch m {
    case nil: "water"
    case .world: "Worldwide"
    case .region(let r): words[r] ?? r
    case .regions(let a, let b): (words[a] ?? a) + " and " + (words[b] ?? b)
    case .country(let c): c
    case .city(let t): t.names[0] + ", " + t.country
    case .near(let t): "in " + (t?.names[0] ?? "a small place")
    }
}
/// How far up each is: the name may only go up as the map goes out.
func rank(_ m: MapSpot?) -> Int { switch m { case nil: 0; case .near: 1; case .city: 2; case .country: 3; case .region(let r): ["ME", "035", "030", "034", "013", "029"].contains(r) ? 4 : 5; case .regions: 6; case .world: 7 } }
var bad = 0
func at(_ la: Double, _ lo: Double, _ w: Double, turned: Double = 0, was: MapSpot? = nil) -> MapSpot? { sense.spot(MapView2D(lat: la, lng: lo, width: w, height: w * 2.17, heading: turned), was: was) }
func check(_ what: String, _ got: MapSpot?, _ want: String) { if say(got) != want { bad += 1; print("BAD  \(what): \(say(got)), wanted \(want)") } }

// Boss's screenshots, 31 December 2026: the middle of each and how wide it was.
check("Dubai with a corner of Sharjah", at(25.10, 55.36, 52), "Dubai, AE")
check("all of greater Paris (it said Paray-Vieille-Poste)", at(48.70, 2.38, 105), "Paris, FR")
check("the 4th in Paris (it said 12th)", at(48.8515, 2.3625, 1.1), "in Paris")
check("the whole Gulf (it said Saudi Arabia)", at(24, 53.7, 2_470), "Middle East")
check("Arabia, Iran and East Africa (it said Africa)", at(18.7, 48.2, 4_930), "Middle East")
check("Home over Dubai", at(25.05, 55.2, 75), "Dubai, AE")
check("greater Paris, turned a quarter", at(48.70, 2.38, 105, turned: 90), "Paris, FR")

// Countries, coasts and parts of the world.
for (n, la, lo, w, want) in [("the United States, coast to coast", 39.5, -98.3, 4_300.0, "US"), ("the Emirates", 24.3, 54.4, 330, "AE"), ("Italy", 42.5, 12.5, 900, "IT"), ("Portugal, half of it sea", 39.5, -8.2, 330, "PT"),
                             ("Japan", 36.5, 138.5, 900, "JP"), ("Fiji, on the date line", -17.8, 178, 300, "FJ"), ("India", 22, 79, 2_600, "IN"), ("Europe", 50, 10, 2_600, "Europe"), ("Africa", 3, 20, 4_500, "Africa"),
                             ("Southeast Asia", 5, 110, 3_000, "Southeast Asia"), ("South America", -20, -60, 4_300, "South America"), ("Brazil", -13, -53, 3_300, "BR"), ("Australia", -26, 134, 4_000, "AU"),
                             ("the middle of the Pacific", 0, -140, 900, "water"), ("nearly the whole earth", 20, 10, 9_000, "Worldwide"), ("Bali", -8.45, 115.15, 130, "Bali, ID"), ("Kansas, no town near", 38.4, -99.6, 60, "US")] {
    check(n, at(la, lo, w), want)
}
// A small pinch across a line doesn't flip the name back and forth.
let paris = at(48.85, 2.35, 200)
check("just past the city's line", at(48.85, 2.35, 270, was: paris), "Paris, FR"); check("well past it", at(48.85, 2.35, 330, was: paris), "FR")
check("in and out of a neighbourhood", at(48.85, 2.35, 5.2, was: at(48.85, 2.35, 4)), "in Paris")

// Straight out from the street, over each of these. `city` is what 12 km across must say.
let places: [(String, Double, Double, String)] = [
    ("Downtown Dubai", 25.197, 55.274, "Dubai"), ("Dubai Marina", 25.08, 55.14, "Dubai"), ("Sharjah", 25.346, 55.42, "Sharjah"), ("Ajman", 25.41, 55.45, "Ajman"), ("Abu Dhabi", 24.46, 54.37, "Abu Dhabi"), ("Doha", 25.29, 51.53, "Doha"),
    ("Paris", 48.853, 2.358, "Paris"), ("Boulogne", 48.835, 2.24, "Paris"), ("Westminster", 51.5, -0.13, "London"), ("Canary Wharf", 51.505, -0.02, "London"), ("Bath", 51.38, -2.36, "Bath"),
    ("Manhattan", 40.75, -73.98, "New York"), ("Brooklyn", 40.678, -73.944, "New York"), ("Queens", 40.72, -73.8, "New York"), ("San Francisco", 37.77, -122.42, "San Francisco"), ("Oakland", 37.80, -122.27, "Oakland"),
    ("Los Angeles", 34.05, -118.25, "Los Angeles"), ("Santa Monica", 34.02, -118.49, "Los Angeles"), ("Chicago", 41.88, -87.63, "Chicago"), ("Miami", 25.77, -80.19, "Miami"), ("Toronto", 43.65, -79.38, "Toronto"), ("Mexico City", 19.43, -99.13, "Mexico City"),
    ("Rio", -22.95, -43.2, "Rio de Janeiro"), ("São Paulo", -23.55, -46.64, "São Paulo"), ("Buenos Aires", -34.6, -58.4, "Buenos Aires"), ("Singapore", 1.29, 103.85, "Singapore"), ("Delhi", 28.61, 77.21, "Delhi"), ("Mumbai", 19.02, 72.85, "Mumbai"),
    ("Tokyo", 35.68, 139.76, "Tokyo"), ("Osaka", 34.69, 135.5, "Osaka"), ("Seoul", 37.56, 126.98, "Seoul"), ("Bangkok", 13.75, 100.5, "Bangkok"), ("Phuket", 7.9, 98.35, "Phuket"), ("Kuta", -8.72, 115.17, "Bali"), ("Hong Kong", 22.28, 114.16, "Hong Kong"),
    ("Fitzroy", -37.8, 144.98, "Melbourne"), ("Sydney", -33.87, 151.21, "Sydney"), ("Rome", 41.9, 12.49, "Rome"), ("Milan", 45.46, 9.19, "Milan"), ("Lisbon", 38.72, -9.14, "Lisbon"), ("Porto", 41.15, -8.61, "Porto"), ("Madrid", 40.42, -3.7, "Madrid"),
    ("Barcelona", 41.39, 2.17, "Barcelona"), ("Warsaw", 52.23, 21.01, "Warsaw"), ("Istanbul", 41.02, 28.97, "Istanbul"), ("Geneva", 46.2, 6.15, "Geneva"), ("Cairo", 30.04, 31.24, "Cairo"),
    // Boss, 31 December 2026: "make sure it works at a global scale". Home, and cities cut by a river or a border.
    ("Tampines", 1.3526, 103.9447, "Singapore"), ("Tampines Avenue 1", 1.3450, 103.9330, "Singapore"), ("Tampines North", 1.3640, 103.9430, "Singapore"), ("Jurong West", 1.3404, 103.7090, "Singapore"), ("Woodlands, by the causeway", 1.4382, 103.7890, "Singapore"),
    ("Buda", 47.4960, 19.0300, "Budapest"), ("Pest", 47.5000, 19.0600, "Budapest"), ("Prague, on the bridge", 50.0865, 14.4114, "Prague"), ("Detroit, on the river", 42.3290, -83.0450, "Detroit"), ("El Paso, on the border", 31.7600, -106.4870, "El Paso"),
    ("Basel, by three countries", 47.5670, 7.5950, "Basel"), ("Johor Bahru", 1.4655, 103.7578, "Johor Bahru")]
// Places too small to be on the phone: asked of Apple once the map stops, close in and at a town's width, then the country.
for (n, la, lo) in [("Hatta", 24.7960, 56.1170), ("Bibury, a village", 51.7590, -1.8330), ("the Highlands, nothing for miles", 57.3000, -4.9000), ("the desert south of Liwa", 22.9000, 53.8000),
                        ("Baarle, two countries in one village", 51.4410, 4.9310), ("Hallstatt", 47.5620, 13.6490)] {
    let near = at(la, lo, 3), town = at(la, lo, 12), far = at(la, lo, 90)
    print("\(n): \(say(near)) > \(say(town)) > \(say(far))")
    if rank(near) != 1 { bad += 1; print("BAD  \(n) close in: \(say(near))") }
    if say(far).hasPrefix("in ") { bad += 1; print("BAD  \(n) at 90 km: \(say(far))") }
}
for (n, la, lo, city) in places {
    var was: MapSpot?, said: [String] = [], top = 0
    for i in 0...60 {
        let w = 0.8 * pow(12_000 / 0.8, Double(i) / 60)
        let now = at(la, lo, w, was: was)
        if say(now) != said.last { said.append(say(now)); if rank(now) < top { bad += 1; print("BAD  \(n): went back in to \(say(now)) at \(Int(w)) km") } }
        top = max(top, rank(now)); was = now
        if w < 5, rank(now) != 1 { bad += 1; print("BAD  \(n): \(say(now)) at \(Int(w)) km") }
    }
    let mid = at(la, lo, 12); if !say(mid).hasPrefix(city + ", ") { bad += 1; print("BAD  \(n): 12 km across is \(say(mid)), wanted \(city)") }
    if said.last != "Worldwide" { bad += 1; print("BAD  \(n) ends at \(said.last ?? "")") }
    print("\(n): \(said.joined(separator: " > "))")
}
print(bad == 0 ? "all passed" : "\(bad) failed"); exit(bad == 0 ? 0 : 1)
