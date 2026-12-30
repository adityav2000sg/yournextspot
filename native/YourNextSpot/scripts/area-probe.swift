import MapKit
import CoreLocation
setvbuf(stdout, nil, _IOLBF, 0)
struct Q { let n: String; let lat: Double; let lng: Double }
let qs: [Q] = [
 Q(n:"Lune Lounge",lat:25.2,lng:55.255),Q(n:"Lune Lounge Al Wasl Dubai",lat:25.2,lng:55.255),Q(n:"Mokha 1450",lat:25.2,lng:55.255),Q(n:"Comptoir 102",lat:25.2,lng:55.245),
 Q(n:"3 Fils",lat:25.2,lng:55.24),Q(n:"Orfali Bros",lat:25.2,lng:55.24),Q(n:"Ravi Restaurant Satwa",lat:25.22,lng:55.27),Q(n:"Zuma Dubai",lat:25.21,lng:55.28),
 Q(n:"Tom & Serg",lat:25.14,lng:55.22),Q(n:"Arabian Tea House Al Fahidi",lat:25.26,lng:55.3),Q(n:"Al Ustad Special Kabab",lat:25.26,lng:55.3),Q(n:"Pierchic",lat:25.13,lng:55.18),
 Q(n:"Pai Thai",lat:25.13,lng:55.18),Q(n:"Bu Qtair",lat:25.15,lng:55.2),Q(n:"Aamara",lat:25.2,lng:55.26),Q(n:"Karachi Darbar Karama",lat:25.245,lng:55.303),
 Q(n:"Al Mallah",lat:25.23,lng:55.27),Q(n:"Common Grounds",lat:25.12,lng:55.2),Q(n:"Jun's",lat:25.19,lng:55.27),Q(n:"Tresind Studio",lat:25.11,lng:55.14),Q(n:"Moonrise",lat:25.23,lng:55.27),Q(n:"Boca DIFC",lat:25.21,lng:55.28),
 Q(n:"PS Cafe Harding Road",lat:1.3,lng:103.81),Q(n:"Burnt Ends",lat:1.3,lng:103.81),Q(n:"Tiong Bahru Bakery",lat:1.285,lng:103.83),Q(n:"Common Man Coffee Roasters",lat:1.29,lng:103.84),Q(n:"Jumbo Seafood East Coast",lat:1.305,lng:103.93),
 Q(n:"Indian Accent",lat:28.59,lng:77.24),Q(n:"Khan Chacha",lat:28.6,lng:77.227),Q(n:"Karim's Jama Masjid",lat:28.65,lng:77.233),Q(n:"Olive Bar Mehrauli",lat:28.525,lng:77.18),Q(n:"Social Hauz Khas",lat:28.553,lng:77.194),
 Q(n:"The Bombay Canteen",lat:19.0,lng:72.83),Q(n:"Candies",lat:19.06,lng:72.83),Q(n:"Leopold Cafe",lat:18.922,lng:72.832),Q(n:"Prithvi Cafe",lat:19.106,lng:72.826),Q(n:"Trishna",lat:18.929,lng:72.833),
 Q(n:"Joe's Pizza Carmine",lat:40.73,lng:-74.0),Q(n:"Lucali",lat:40.68,lng:-74.0),Q(n:"Katz's Delicatessen",lat:40.722,lng:-73.987),Q(n:"Via Carota",lat:40.733,lng:-74.003),Q(n:"Los Tacos No 1 Chelsea Market",lat:40.742,lng:-74.005),Q(n:"Peter Luger Brooklyn",lat:40.71,lng:-73.96)]
func show(_ p: CLPlacemark?) -> String {
  guard let p else { return "nil" }
  return "sub=\(p.subLocality ?? "-") | loc=\(p.locality ?? "-") | subAdm=\(p.subAdministrativeArea ?? "-") | adm=\(p.administrativeArea ?? "-") | st=\(p.thoroughfare ?? "-") | aoi=\(p.areasOfInterest ?? [])"
}
let shard = Int(CommandLine.arguments.dropFirst().first ?? "0")!, shards = 3
let g = CLGeocoder()
func rev(_ c: CLLocationCoordinate2D) async -> CLPlacemark? {
  for _ in 0..<3 {
    do { return try await g.reverseGeocodeLocation(CLLocation(latitude:c.latitude,longitude:c.longitude),preferredLocale:Locale(identifier:"en_US")).first }
    catch { print("  rev error \((error as NSError).code)"); try? await Task.sleep(for:.seconds(15)) }
  }
  return nil
}
for (n, q) in qs.enumerated() where n % shards == shard {
  let r = MKLocalSearch.Request(); r.naturalLanguageQuery = q.n
  r.region = MKCoordinateRegion(center:.init(latitude:q.lat,longitude:q.lng),latitudinalMeters:12000,longitudinalMeters:12000)
  do {
    let items = try await MKLocalSearch(request:r).start().mapItems
    for i in items.prefix(q.n.hasPrefix("Lune") ? 4 : 1) {
      let c = i.placemark.coordinate
      print("PLACE \(q.n) -> \(i.name ?? "?") @\(c.latitude),\(c.longitude) \(i.placemark.title ?? "")")
      print("  search:  \(show(i.placemark))")
      print("  reverse: \(show(await rev(c)))")
      try? await Task.sleep(for:.seconds(0.8))
    }
  } catch { print("PLACE \(q.n) error \(error.localizedDescription)") }
  try? await Task.sleep(for:.seconds(0.8))
}
var la = 25.05, cell = 0
while la <= 25.285 { var ln = 55.12
  while ln <= 55.42 {
    // the built-up strip along the coast, skipping sea and desert
    let along = (ln-55.12)*0.72+25.07
    if la > along-0.075, la < along+0.045 {
      cell += 1; if cell % shards == shard { let p = await rev(.init(latitude:la,longitude:ln)); print("GRID \(String(format:"%.3f,%.3f",la,ln)) \(show(p))"); try? await Task.sleep(for:.seconds(0.8)) } }
    ln += 0.02 }
  la += 0.02 }
