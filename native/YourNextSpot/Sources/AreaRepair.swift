import Foundation
import CoreLocation

/// Spots saved with a non-name for their area ("Sector", "15", "Al Barsha 1") or none at all get a proper
/// neighbourhood from Apple's map data. Runs quietly after launch, a few spots at a time, once per spot.
@MainActor
enum AreaRepair {
    private static var running = false
    private static let triedKey = "area-repair-tried"
    private static let cityTriedKey = "city-repair-tried"

    /// Spots with no city (or a neighbourhood where the city should be) get one, so Passport doesn't count
    /// Dempsey and Tiong Bahru as cities. A city-state's spots take the country's name; others borrow the city of
    /// your nearest spot that has one, within 30 km; the rest ask Apple's map data, a few a launch.
    static func fixCities(_ store: Store) async {
        for p in store.places {
            guard let state = Place.cityState(country: p.country, lat: p.lat, lng: p.lng), p.city != state else { continue }
            let code = p.country.isEmpty ? (Place.cityStates.first { $0.value == state }?.key ?? "") : p.country
            store.setCity(state, country: code, forPlace: p.id)
        }
        let placed = store.places.filter { !$0.city.isEmpty && ($0.lat != 0 || $0.lng != 0) }
        var ask: [Place] = []
        for p in store.places where p.city.isEmpty && (p.lat != 0 || p.lng != 0) {
            let here = CLLocation(latitude: p.lat, longitude: p.lng)
            let nearest = placed.min { here.distance(from: CLLocation(latitude: $0.lat, longitude: $0.lng)) < here.distance(from: CLLocation(latitude: $1.lat, longitude: $1.lng)) }
            if let n = nearest, here.distance(from: CLLocation(latitude: n.lat, longitude: n.lng)) < 30_000 {
                store.setCity(n.city, country: n.country, forPlace: p.id)
            } else {
                ask.append(p)
            }
        }
        var tried = Set(UserDefaults.standard.stringArray(forKey: cityTriedKey) ?? [])
        let geocoder = CLGeocoder()
        for p in ask.filter({ !tried.contains($0.id) }).prefix(20) {
            if Task.isCancelled { break }
            let marks: [CLPlacemark]
            do {
                marks = try await geocoder.reverseGeocodeLocation(CLLocation(latitude: p.lat, longitude: p.lng))
            } catch let e as CLError where e.code == .geocodeFoundNoResult || e.code == .geocodeFoundPartialResult {
                marks = []
            } catch {
                break     // offline or rate-limited: try again next launch
            }
            if let mark = marks.first {
                let city = mark.locality ?? mark.subAdministrativeArea ?? mark.administrativeArea ?? ""
                if !city.isEmpty { store.setCity(city, country: mark.isoCountryCode ?? "", forPlace: p.id) }
            }
            tried.insert(p.id)
            UserDefaults.standard.set(Array(tried), forKey: cityTriedKey)
            try? await Task.sleep(for: .seconds(1.2))   // Apple allows about one lookup a second
        }
    }

    static func run(_ store: Store) async {
        guard !AppConfig.demo, !running else { return }
        running = true
        defer { running = false }
        // Spots in a known precinct need no lookup: "Tanglin" becomes "Dempsey" straight away.
        for p in store.places {
            if let precinct = Precinct.name(at: p.coordinate, street: nil), precinct != p.area { store.setArea(precinct, forPlace: p.id) }
        }
        await fixCities(store)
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
