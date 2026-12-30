import MapKit
import CoreLocation
setvbuf(stdout, nil, _IOLBF, 0)
struct Q { let n: String; let lat: Double; let lng: Double }
let qs: [Q] = [
 Q(n:"Dishoom Shoreditch",lat:51.512,lng:-0.12),
 Q(n:"Padella Borough",lat:51.512,lng:-0.12),
 Q(n:"Bao Soho London",lat:51.512,lng:-0.12),
 Q(n:"Brat Restaurant",lat:51.512,lng:-0.12),
 Q(n:"Monmouth Coffee Covent Garden",lat:51.512,lng:-0.12),
 Q(n:"The Ledbury",lat:51.512,lng:-0.12),
 Q(n:"Franco Manca Brixton",lat:51.512,lng:-0.12),
 Q(n:"Septime Paris",lat:48.86,lng:2.35),
 Q(n:"L'As du Fallafel",lat:48.86,lng:2.35),
 Q(n:"Le Comptoir du Relais",lat:48.86,lng:2.35),
 Q(n:"Bouillon Pigalle",lat:48.86,lng:2.35),
 Q(n:"Clamato Paris",lat:48.86,lng:2.35),
 Q(n:"Afuri Ebisu",lat:35.67,lng:139.72),
 Q(n:"Ichiran Shibuya",lat:35.67,lng:139.72),
 Q(n:"Sushi Dai Toyosu",lat:35.67,lng:139.72),
 Q(n:"Blue Bottle Coffee Aoyama",lat:35.67,lng:139.72),
 Q(n:"Tsuta Ramen",lat:35.67,lng:139.72),
 Q(n:"Omoide Yokocho",lat:35.67,lng:139.72),
 Q(n:"Bestia Los Angeles",lat:34.06,lng:-118.32),
 Q(n:"Gjelina",lat:34.06,lng:-118.32),
 Q(n:"Howlin' Ray's",lat:34.06,lng:-118.32),
 Q(n:"Sqirl",lat:34.06,lng:-118.32),
 Q(n:"Republique Los Angeles",lat:34.06,lng:-118.32),
 Q(n:"Night + Market Song",lat:34.06,lng:-118.32),
 Q(n:"Yardbird Hong Kong",lat:22.281,lng:114.16),
 Q(n:"Tim Ho Wan Sham Shui Po",lat:22.281,lng:114.16),
 Q(n:"Mak's Noodle Central",lat:22.281,lng:114.16),
 Q(n:"Ho Lee Fook",lat:22.281,lng:114.16),
 Q(n:"Kam's Roast Goose",lat:22.281,lng:114.16),
 Q(n:"Australia Dairy Company",lat:22.281,lng:114.16),
 Q(n:"Zuma Abu Dhabi",lat:24.47,lng:54.36),
 Q(n:"LPM Abu Dhabi",lat:24.47,lng:54.36),
 Q(n:"Jay Fai",lat:13.74,lng:100.54),
 Q(n:"Nahm Bangkok",lat:13.74,lng:100.54),
 Q(n:"Thipsamai",lat:13.74,lng:100.54),
 Q(n:"Chin Chin Melbourne",lat:-37.81,lng:144.96),
 Q(n:"Lune Croissanterie Fitzroy",lat:-37.81,lng:144.96),
 Q(n:"Tipo 00",lat:-37.81,lng:144.96)]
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
