import Foundation
import CoreLocation

/// Spots saved with a non-name for their area ("Sector", "15", "Al Barsha 1") or none at all get a proper
/// neighbourhood from Apple's map data. Runs quietly after launch, a few spots at a time, once per spot.
@MainActor
enum AreaRepair {
    private static var running = false
    private static let triedKey = "area-repair-tried"

    static func run(_ store: Store) async {
        guard !AppConfig.demo, !running else { return }
        running = true
        defer { running = false }
        // Spots in a known precinct need no lookup: "Tanglin" becomes "Dempsey" straight away.
        for p in store.places {
            if let precinct = Precinct.name(at: p.coordinate, street: nil), precinct != p.area { store.setArea(precinct, forPlace: p.id) }
        }
        var tried = Set(UserDefaults.standard.stringArray(forKey: triedKey) ?? [])
        let todo = store.places.filter { $0.areaName != $0.area && !tried.contains($0.id) }
        guard !todo.isEmpty else { return }
        let geocoder = CLGeocoder()
        for p in todo.prefix(40) {
            if Task.isCancelled { break }
            let found: String
            do {
                let marks = try await geocoder.reverseGeocodeLocation(CLLocation(latitude: p.lat, longitude: p.lng))
                found = marks.first.map { Place.area(from: $0, name: p.name) } ?? ""
            } catch let e as CLError where e.code == .geocodeFoundNoResult || e.code == .geocodeFoundPartialResult {
                found = ""
            } catch {
                break     // offline or rate-limited: try again next launch
            }
            let area = found.isEmpty ? (p.areaName ?? "") : found
            // Nothing better found: keep what it has rather than blank it.
            if !area.isEmpty, area != p.area { store.setArea(area, forPlace: p.id) }
            tried.insert(p.id)
            UserDefaults.standard.set(Array(tried), forKey: triedKey)
            try? await Task.sleep(for: .seconds(1.2))   // Apple allows about one lookup a second
        }
    }
}
