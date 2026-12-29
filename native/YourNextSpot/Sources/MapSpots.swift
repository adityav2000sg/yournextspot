import SwiftUI
import MapKit

/// Apple's own food and drink spots on Chili's maps, so any place you can see when you zoom in can be tapped and logged,
/// whatever alphabet its name is in.
@MainActor
enum MapSpots {
    /// Zoomed in to a few streets (about 3 km top to bottom). Further out it's only Chili's pins.
    static func level(_ r: MKCoordinateRegion) -> Level {
        r.span.latitudeDelta < 0.004 ? .closest : r.span.latitudeDelta < 0.03 ? .close : .far
    }
    enum Level { case far, close, closest }

    /// Right up close there's room for everything, so nothing Apple has is held back: a café it files as a shop, a hotel
    /// or nothing at all shows as well. Only what is never somewhere to eat or drink stays out.
    static func points(_ level: Level, _ kind: Experience?) -> PointOfInterestCategories {
        switch level {
        case .far: .excludingAll
        case .close: shown(kind)
        case .closest: kind == nil ? .excluding(PlaceSearch.neverFood) : shown(kind)
        }
    }

    /// Where Apple's map leaves out the places its own search has. Seoul's is all but empty: 28 places to eat within
    /// 150 m, one label or none.
    static func unlabelled(_ c: CLLocationCoordinate2D) -> Bool {
        (33.0...38.6).contains(c.latitude) && (124.5...131.0).contains(c.longitude) && !(c.latitude < 34.8 && c.longitude > 129.1)
    }

    /// Food markets too: Apple files some cafés there.
    static func shown(_ kind: Experience?) -> PointOfInterestCategories {
        switch kind {
        case nil: .including([.restaurant, .cafe, .bakery, .brewery, .winery, .distillery, .nightlife, .foodMarket])
        case .restaurant: .including([.restaurant, .foodMarket])
        case .coffee: .including([.cafe, .bakery, .foodMarket])
        case .bar: .including([.nightlife, .brewery, .winery, .distillery])
        }
    }

    /// The place behind a tapped label: your own copy when you have it, else Apple's entry.
    static func place(_ f: MapFeature, store: Store) async -> Place? {
        guard f.kind == .pointOfInterest else { return nil }
        if let item = try? await MKMapItemRequest(feature: f).mapItem {
            return store.places.first { SearchAddView.isSame($0, item) } ?? Place(item: item)
        }
        // Offline or refused: the label still knows its name, kind and spot.
        guard let name = f.title, !name.isEmpty else { return nil }
        let item = MKMapItem(placemark: MKPlacemark(coordinate: f.coordinate))
        item.name = name
        item.pointOfInterestCategory = f.pointOfInterestCategory
        return store.places.first { SearchAddView.isSame($0, item) } ?? Place(item: item)
    }
}

/// Chili's own marks for the places Apple has but doesn't write on its map, so that zooming in finds them there too,
/// whatever alphabet their name is in.
@MainActor
final class StreetPins: ObservableObject {
    @Published private(set) var places: [Place] = []
    private var task: Task<Void, Never>?

    /// The ones to draw: not those already on the map as one of yours.
    func beside(_ mine: [Place], _ kind: Experience? = nil) -> [Place] {
        places.filter { p in
            (kind == nil || p.experience == kind) && !mine.contains { m in
                m.id == p.id || PlaceSearch.sameName(m.name, p.name) && CLLocation(latitude: m.lat, longitude: m.lng).distance(from: CLLocation(latitude: p.lat, longitude: p.lng)) < 200
            }
        }
    }

    /// The map came to rest here.
    func look(at r: MKCoordinateRegion) {
        task?.cancel()
        guard r.span.latitudeDelta < 0.015, MapSpots.unlabelled(r.center) else {
            if !places.isEmpty { places = [] }
            return
        }
        task = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            // Up close, only what's in sight, so nothing gets cut from the answer.
            let radius = min(600, max(150, (r.span.latitudeDelta * 111_000 / 2 / 50).rounded(.up) * 50))
            let found = await PlaceSearch.around(r.center, radius: radius)
            guard !Task.isCancelled else { return }
            places = found.prefix(80).map { Place(item: $0) }
        }
    }
}

/// Quieter than a place you've been to or saved: ink on paper, no colour.
struct StreetPin: View {
    let place: Place
    var body: some View {
        ExperienceIcon(experience: place.experience, color: Ember.ink2)
            .frame(width: 12, height: 12)
            .frame(width: 24, height: 24)
            .background(Circle().fill(Ember.paper))
            .overlay(Circle().strokeBorder(Ember.line, lineWidth: 1))
            .tapTarget()
    }
}
