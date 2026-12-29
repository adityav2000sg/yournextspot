import SwiftUI
import MapKit

/// Apple's own food and drink spots on Chili's maps, so any place you can see when you zoom in can be tapped and logged,
/// whatever alphabet its name is in.
@MainActor
enum MapSpots {
    /// Zoomed in to a few streets (about 3 km top to bottom). Further out it's only Chili's pins.
    static func close(_ r: MKCoordinateRegion) -> Bool { r.span.latitudeDelta < 0.03 }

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
