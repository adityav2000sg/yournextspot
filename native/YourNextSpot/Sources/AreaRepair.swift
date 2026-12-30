import Foundation
import CoreLocation

/// Spots saved with a non-name for their area ("Sector", "15", "Al Barsha 1") or none at all get a proper
/// neighbourhood from Apple's map data. Runs quietly after launch, a few spots at a time, once per spot.
@MainActor
enum AreaRepair {
    private static var running = false
    private static let triedKey = "area-repair-tried"
    private static let cityTriedKey = "city-repair-tried"
    private static let cityRecheckKey = "city-recheck-tried"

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
                marks = try await geocoder.reverseGeocodeLocation(CLLocation(latitude: p.lat, longitude: p.lng), preferredLocale: .theirs)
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
        await fixLoneTowns(store)
    }

    /// A town with a single spot in it. Within 40 km of a city you've logged more in, it's that city's suburb
    /// (a spot in Garching counts as Munich). Otherwise ask Apple once where the spot really is: a chain's listing
    /// can carry its head office's town, so a Munich café could be filed under a village 200 km away.
    static func fixLoneTowns(_ store: Store) async {
        let all = store.places.filter { $0.lat != 0 || $0.lng != 0 }
        let byCity = Dictionary(grouping: all, by: \.cityKey)
        var asked = Set(UserDefaults.standard.stringArray(forKey: cityRecheckKey) ?? [])
        let geocoder = CLGeocoder()
        var lookups = 0
        for (name, ps) in byCity where ps.count == 1 {
            if Task.isCancelled { break }
            guard let p = ps.first, !p.city.isEmpty, Place.cityState(country: p.country, lat: p.lat, lng: p.lng) == nil else { continue }
            let here = CLLocation(latitude: p.lat, longitude: p.lng)
            let near = all.filter { $0.cityKey != name && (byCity[$0.cityKey]?.count ?? 0) >= 2 }
                .map { ($0, here.distance(from: CLLocation(latitude: $0.lat, longitude: $0.lng))) }
                .filter { $0.1 < 40_000 }
                .min { $0.1 < $1.1 }
            if let near {
                store.setCity(near.0.cityName, country: near.0.country.ifEmpty(p.country), forPlace: p.id)
                continue
            }
            guard !asked.contains(p.id), lookups < 10 else { continue }
            lookups += 1
            let marks: [CLPlacemark]
            do {
                marks = try await geocoder.reverseGeocodeLocation(here, preferredLocale: .theirs)
            } catch let e as CLError where e.code == .geocodeFoundNoResult || e.code == .geocodeFoundPartialResult {
                marks = []
            } catch {
                break     // offline or rate-limited: try again next launch
            }
            if let mark = marks.first {
                let city = mark.locality ?? mark.subAdministrativeArea ?? ""
                if !city.isEmpty, city.caseInsensitiveCompare(p.city) != .orderedSame {
                    store.setCity(city, country: mark.isoCountryCode ?? p.country, forPlace: p.id)
                }
            }
            asked.insert(p.id)
            UserDefaults.standard.set(Array(asked), forKey: cityRecheckKey)
            try? await Task.sleep(for: .seconds(1.2))
        }
    }

    static func run(_ store: Store) async {
        guard !AppConfig.demo || Launch.has("-wrongArea"), !running else { return }
        running = true
        defer { running = false }
        // Spots in a known precinct need no lookup: "Tanglin" becomes "Dempsey", and Apple's "Bur Dubai" becomes "Al Wasl", straight away.
        for p in store.places {
            if let precinct = Precinct.name(at: p.coordinate, street: nil), precinct != p.area {
                store.setArea(precinct, forPlace: p.id)
            } else if case let plain = Precinct.plain(p.area, country: p.country), !plain.isEmpty, plain != p.area {
                store.setArea(plain, forPlace: p.id)
            }
        }
        await fixCities(store)
        var tried = Set(UserDefaults.standard.stringArray(forKey: triedKey) ?? [])
        // Hong Kong's were saved with their building's name for an area, so each is looked at once.
        let todo = store.places.filter { ($0.areaName != $0.area || $0.country == "HK") && !tried.contains($0.id) }
        guard !todo.isEmpty else { return }
        let geocoder = CLGeocoder()
        for p in todo.prefix(40) {
            if Task.isCancelled { break }
            let found: String
            do {
                let marks = try await geocoder.reverseGeocodeLocation(CLLocation(latitude: p.lat, longitude: p.lng), preferredLocale: .theirs)
                found = marks.first.map { Place.area(from: $0, name: p.name) } ?? ""
            } catch let e as CLError where e.code == .geocodeFoundNoResult || e.code == .geocodeFoundPartialResult {
                found = ""
            } catch {
                break     // offline or rate-limited: try again next launch
            }
            let area = found.isEmpty ? (p.areaName ?? "") : found
            // Nothing better found: keep what it has rather than blank it, unless it's wrong ("Bur Dubai" across town).
            if !area.isEmpty || Precinct.tooWide(p.area, at: p.coordinate), area != p.area { store.setArea(area, forPlace: p.id) }
            tried.insert(p.id)
            UserDefaults.standard.set(Array(tried), forKey: triedKey)
            try? await Task.sleep(for: .seconds(1.2))   // Apple allows about one lookup a second
        }
    }
}
