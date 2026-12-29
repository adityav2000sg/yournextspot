// Looks each name up on Apple Maps the way the app does (GuidePicks.swift) and prints what the app would show:
//   ok|city|kind|name|what Apple calls it|its town|km from the centre|Apple's category|one in the city, when that is far away
//   none|city|kind|name|the closest thing Apple offered
import Foundation
import MapKit

func words(_ s: String) -> Set<String> {
    Set(s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).components(separatedBy: CharacterSet.alphanumerics.inverted)
        .filter { $0.count > 1 && !["the", "and", "cafe", "bar", "restaurant"].contains($0) })
}
func similarity(_ q: String, _ name: String) -> Double {
    let a = words(q), b = words(name)
    guard !a.isEmpty, !b.isEmpty else { return 0 }
    return Double(a.intersection(b).count) / Double(min(a.count, b.count))
}

setvbuf(stdout, nil, _IOLBF, 0)
let rows = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8).split(separator: "\n").map { $0.split(separator: "|", omittingEmptySubsequences: false).map(String.init) }
for r in rows {
    let (city, kind, name) = (r[0], r[3], r[4])
    let centre = CLLocationCoordinate2D(latitude: Double(r[1])!, longitude: Double(r[2])!)
    let req = MKLocalSearch.Request()
    req.naturalLanguageQuery = name
    req.resultTypes = .pointOfInterest
    req.region = MKCoordinateRegion(center: centre, span: .init(latitudeDelta: 0.45, longitudeDelta: 0.45))
    var items: [MKMapItem] = [], failure = ""
    for attempt in 1...6 {
        do { items = try await MKLocalSearch(request: req).start().mapItems; failure = ""; break }
        catch let e as MKError where e.code == .placemarkNotFound { failure = ""; break }
        catch { failure = "\((error as NSError).code)"; try? await Task.sleep(for: .seconds(8 * attempt)) }
    }
    let hit = items.prefix(5).first { m in similarity(name, m.name ?? "") >= 0.6 }
    if let m = hit {
        let km = Int(CLLocation(latitude: centre.latitude, longitude: centre.longitude).distance(from: CLLocation(latitude: m.placemark.coordinate.latitude, longitude: m.placemark.coordinate.longitude)) / 1000)
        let category = m.pointOfInterestCategory?.rawValue.replacingOccurrences(of: "MKPOICategory", with: "") ?? ""
        // Far away: is there one in the city further down the list?
        let near = km <= 25 ? nil : items.first { x in similarity(name, x.name ?? "") >= 0.6 && CLLocation(latitude: centre.latitude, longitude: centre.longitude).distance(from: CLLocation(latitude: x.placemark.coordinate.latitude, longitude: x.placemark.coordinate.longitude)) <= 25_000 }
        print("ok|\(city)|\(kind)|\(name)|\(m.name ?? "")|\(m.placemark.locality ?? "")|\(km)|\(category)|\(near?.name ?? "")")
    } else {
        print("none|\(city)|\(kind)|\(name)|\(failure.isEmpty ? (items.first?.name ?? "") : "error \(failure)")")
    }
    try? await Task.sleep(for: .seconds(1.1))
}
