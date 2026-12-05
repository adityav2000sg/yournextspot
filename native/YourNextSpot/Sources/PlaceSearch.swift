import MapKit
import CoreLocation
import SwiftUI

/// Free, on-device place search through Apple Maps. No per-search cost.
@MainActor
final class PlaceSearch: NSObject, ObservableObject, MKLocalSearchCompleterDelegate, CLLocationManagerDelegate {
    @Published var query = "" { didSet { completer.queryFragment = query } }
    @Published var completions: [MKLocalSearchCompletion] = []
    @Published var locationDenied = false

    static let singapore = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 1.3521, longitude: 103.8198),
        span: MKCoordinateSpan(latitudeDelta: 0.35, longitudeDelta: 0.5))

    static let foodFilter = MKPointOfInterestFilter(including: [
        .restaurant, .cafe, .bakery, .brewery, .winery, .nightlife, .foodMarket,
    ])

    func setRegion(center: CLLocationCoordinate2D, span: Double) {
        region = MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: span * 4, longitudeDelta: span * 5))
        completer.region = region
    }
    private(set) var region = PlaceSearch.singapore

    private let completer = MKLocalSearchCompleter()
    private let location = CLLocationManager()

    override init() {
        super.init()
        completer.delegate = self
        completer.region = Self.singapore
        completer.resultTypes = .pointOfInterest
        completer.pointOfInterestFilter = Self.foodFilter
        location.delegate = self
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let results = completer.results
        Task { @MainActor in self.completions = Array(results.prefix(12)) }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {}

    @Published var items: [MKMapItem] = []
    @Published var loading = false

    /// Category or free-text search, results as full places.
    func search(_ text: String) async {
        loading = true
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.region = region
        request.resultTypes = .pointOfInterest
        request.pointOfInterestFilter = Self.foodFilter
        items = (try? await MKLocalSearch(request: request).start().mapItems) ?? []
        loading = false
    }

    /// Food and drink spots right around a point (a photo's location, a calendar booking).
    func nearby(_ c: CLLocationCoordinate2D, radius: Double = 150) async {
        loading = true
        let request = MKLocalPointsOfInterestRequest(center: c, radius: radius)
        request.pointOfInterestFilter = Self.foodFilter
        items = (try? await MKLocalSearch(request: request).start().mapItems) ?? []
        loading = false
    }

    /// Free-text search around a point.
    func search(_ text: String, near c: CLLocationCoordinate2D) async -> [MKMapItem] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.region = MKCoordinateRegion(center: c, latitudinalMeters: 2000, longitudinalMeters: 2000)
        request.resultTypes = .pointOfInterest
        return (try? await MKLocalSearch(request: request).start().mapItems) ?? []
    }

    func resolve(_ completion: MKLocalSearchCompletion) async -> MKMapItem? {
        let request = MKLocalSearch.Request(completion: completion)
        request.region = region
        return try? await MKLocalSearch(request: request).start().mapItems.first
    }

    // MARK: Near me

    func findNearby() {
        switch location.authorizationStatus {
        case .notDetermined: loading = true; location.requestWhenInUseAuthorization()
        case .denied, .restricted: locationDenied = true
        default: loading = true; location.requestLocation()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            if status == .authorizedWhenInUse || status == .authorizedAlways { self.location.requestLocation() }
            if status == .denied { self.locationDenied = true }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let here = locations.last?.coordinate else { return }
        Task { @MainActor in
            let request = MKLocalPointsOfInterestRequest(center: here, radius: 800)
            request.pointOfInterestFilter = Self.foodFilter
            self.items = (try? await MKLocalSearch(request: request).start().mapItems) ?? []
            self.loading = false
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.loading = false }
    }
}

