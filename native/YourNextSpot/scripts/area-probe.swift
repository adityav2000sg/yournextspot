import CoreLocation
setvbuf(stdout, nil, _IOLBF, 0)
let all: [(String, Double, Double)] = [
 ("Tampines Avenue 1", 1.3450, 103.9330), ("Tampines Mall", 1.3526, 103.9447), ("Tampines North", 1.3640, 103.9430), ("Tampines East", 1.3560, 103.9560),
 ("Punggol", 1.4052, 103.9023), ("Bedok", 1.3240, 103.9300), ("Woodlands", 1.4360, 103.7865), ("Orchard", 1.3040, 103.8318),
 ("Hatta", 24.7960, 56.1170), ("Bibury", 51.7590, -1.8330), ("Highlands", 57.3000, -4.9000), ("Liwa desert", 22.9000, 53.8000),
 ("Baarle", 51.4410, 4.9310), ("Hallstatt", 47.5620, 13.6490), ("Geneva", 46.2044, 6.1432), ("Johor Bahru", 1.4655, 103.7578),
 ("Buda", 47.4960, 19.0300), ("Pest", 47.5000, 19.0600), ("Chamonix", 45.9237, 6.8694), ("Ubud", -8.5069, 115.2625)]
let shard = Int(CommandLine.arguments.dropFirst().first ?? "0")!, g = CLGeocoder()
for (n, q) in all.enumerated() where n % 2 == shard {
  do {
    let p = try await g.reverseGeocodeLocation(CLLocation(latitude: q.1, longitude: q.2), preferredLocale: Locale(identifier: "en_US")).first
    print("\(q.0): sub=\(p?.subLocality ?? "-") | loc=\(p?.locality ?? "-") | subAdm=\(p?.subAdministrativeArea ?? "-") | adm=\(p?.administrativeArea ?? "-") | st=\(p?.thoroughfare ?? "-") | \(p?.isoCountryCode ?? "-")")
  } catch { print("\(q.0): error \((error as NSError).code)") }
  try? await Task.sleep(for: .seconds(1.5))
}
