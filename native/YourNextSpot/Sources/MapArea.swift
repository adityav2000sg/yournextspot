import CoreLocation

/// The neighbourhood in the middle of a map, up close: "Al Wasl" and "Dubai". The map's title (MapName) asks this once the
/// map is still, and picks the city itself when there is none here.
@MainActor
enum MapArea {
    private static var kept: [String: CLPlacemark] = [:]

    /// Nil when there's no answer: no signal, cancelled, or the sea.
    static func look(at c: CLLocationCoordinate2D) async -> (area: String?, city: String?)? {
        // Dubai, New York, London and Singapore's own areas are on the phone: no look-up, and no signal needed.
        if let area = Precinct.name(at: c, street: nil) { return (area, Precinct.city(at: c).map(locCity)) }
        // Kept for about 100 metres. For a kilometre, as it was until 31 Dec 2026, one district's name was given to its
        // neighbour: "12th Arr." over the middle of Paris's 4th.
        let key = "\((c.latitude * 1000).rounded())|\((c.longitude * 1000).rounded())"
        if let p = kept[key] { return words(p) }
        guard let p = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: c.latitude, longitude: c.longitude), preferredLocale: .theirs).first,
              !Task.isCancelled, p.isoCountryCode != nil else { return nil }
        if kept.count > 300 { kept = [:] }
        kept[key] = p
        return words(p)
    }

    /// As places are named everywhere else: "Wan Chai", and never "Sector" or a council's ward.
    static func words(_ p: CLPlacemark) -> (area: String?, city: String?) {
        let cc = p.isoCountryCode ?? "", c = p.location?.coordinate
        // In these, what Apple has for the city is a part of it, so the city is left to the map.
        let region = p.administrativeArea ?? "", part = p.locality ?? ""
        switch cc {
        case "AU" where Precinct.isSuburb(part, country: cc): return (part, nil)                       // "Fitzroy", "Surry Hills"
        case "AU": return (nil, part.isEmpty ? nil : part)                                             // a block of shops: "Collins Street Precinct"
        case "CZ" where part.hasPrefix(region + " ") && part.last?.isNumber == true: return (part, region)   // "Prague 1"
        case "JP" where region == "Tokyo" && !part.isEmpty: return (part, nil)                         // "Shibuya", not its blocks
        case "TW" where part.hasSuffix(" District"): return (String(part.dropLast(9)), nil)            // "Daan"
        case "VN" where (p.subLocality ?? "").isEmpty && !part.isEmpty: return (part, nil)             // "Hoan Kiem"
        case "TR" where region == "Istanbul", "MX" where region == "CDMX", "TH" where region == "Bangkok", "ID" where region == "Jakarta":
            return (Place.cleanArea(p.subLocality, country: cc, at: c) ?? (part.isEmpty ? nil : part), nil)   // "Karakoy", "Roma Norte"
        default: break
        }
        let city = Place.cityState(country: cc, lat: c?.latitude ?? 0, lng: c?.longitude ?? 0) ?? p.locality ?? p.subAdministrativeArea ?? p.administrativeArea
        // Never a street: "Tampines", not "Tampines Avenue 1".
        let road = p.subLocality != nil && p.subLocality == p.thoroughfare
        return (Place.town(p) ?? (road ? nil : Place.cleanArea(p.subLocality, country: cc, at: c)), city)
    }
}
