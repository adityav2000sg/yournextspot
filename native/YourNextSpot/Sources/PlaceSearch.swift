import MapKit
import CoreLocation
import SwiftUI

/// Free, on-device place search through Apple Maps. No per-search cost.
@MainActor
final class PlaceSearch: NSObject, ObservableObject, MKLocalSearchCompleterDelegate, CLLocationManagerDelegate {
    @Published var query = "" {
        didSet {
            guard query != oldValue else { return }
            completer.queryFragment = query
            scheduleLive()
        }
    }
    /// Spots around a point (near me, a photo, a link). Kept apart from typed results.
    @Published var nearbyItems: [MKMapItem] = []
    private var liveTask: Task<Void, Never>?
    @Published var completions: [MKLocalSearchCompletion] = []
    @Published var locationDenied = false

    static let singapore = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 1.3521, longitude: 103.8198),
        span: MKCoordinateSpan(latitudeDelta: 0.35, longitudeDelta: 0.5))

    static var start: MKCoordinateRegion {
        guard let c = CLLocationManager().location?.coordinate else { return singapore }
        return MKCoordinateRegion(center: c, span: MKCoordinateSpan(latitudeDelta: 0.35, longitudeDelta: 0.5))
    }

    static let foodFilter = MKPointOfInterestFilter(including: [
        .restaurant, .cafe, .bakery, .brewery, .winery, .nightlife, .foodMarket,
    ])

    /// For "near me" lists: no grocers or markets (those are what turn up mini marts).
    static let nearFilter = MKPointOfInterestFilter(including: [.restaurant, .cafe, .bakery, .brewery, .winery, .nightlife])

    private static func clean(_ items: [MKMapItem]) -> [MKMapItem] { items.filter { !Surprise.isJunk($0.name ?? "") } }

    func setRegion(center: CLLocationCoordinate2D, span: Double) {
        // "Anywhere" is a whole-world span; MapKit wants a real one (latitude under 180, longitude under 360).
        let lat = min(span * 4, 60.0), lng = min(span * 5, 80.0)
        region = MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: lat, longitudeDelta: lng))
        completer.region = region
    }
    /// Where the phone is when it already knows, else Singapore until a city is set.
    private(set) var region = PlaceSearch.start

    private let completer = MKLocalSearchCompleter()
    private let location = CLLocationManager()

    override init() {
        super.init()
        completer.delegate = self
        completer.region = Self.start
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

    /// Search as you type: wait for a pause, then ask Apple Maps.
    private func scheduleLive() {
        liveTask?.cancel()
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { items = []; loading = false; return }
        loading = true
        liveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await self?.search(q)
        }
    }

    /// Where you are right now, if location is on. Used for distances.
    var here: CLLocation? { location.location }

    /// Searches twice at once: around the city you're browsing, and wherever Apple thinks you mean
    /// (your location, or a city named in the query). So "saddle" finds every outlet, wherever you are.
    func search(_ text: String) async {
        loading = true
        async let near = run(text, region: region)
        async let wide = run(text, region: nil)
        let (a, b) = await (near, wide)
        guard text == query.trimmingCharacters(in: .whitespaces) else { return }   // the query moved on
        var seen = Set<String>(), out: [MKMapItem] = []
        for i in a + b {
            let c = i.placemark.coordinate
            let k = i.identifier?.rawValue ?? "\(i.name ?? "")@\(String(format: "%.4f,%.4f", c.latitude, c.longitude))"
            if seen.insert(k).inserted { out.append(i) }
        }
        items = out
        loading = false
    }

    private func run(_ text: String, region: MKCoordinateRegion?) async -> [MKMapItem] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        if let region { request.region = region }
        request.resultTypes = .pointOfInterest
        request.pointOfInterestFilter = Self.foodFilter
        return (try? await MKLocalSearch(request: request).start().mapItems) ?? []
    }

    /// Food and drink spots right around a point (a photo's location, a calendar booking).
    func nearby(_ c: CLLocationCoordinate2D, radius: Double = 150) async {
        loading = true
        let request = MKLocalPointsOfInterestRequest(center: c, radius: radius)
        request.pointOfInterestFilter = Self.nearFilter
        nearbyItems = Self.clean((try? await MKLocalSearch(request: request).start().mapItems) ?? [])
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
            if status == .denied || status == .restricted { self.locationDenied = true; self.loading = false }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let here = locations.last?.coordinate else { return }
        Task { @MainActor in
            let request = MKLocalPointsOfInterestRequest(center: here, radius: 800)
            request.pointOfInterestFilter = Self.nearFilter
            self.nearbyItems = Self.clean((try? await MKLocalSearch(request: request).start().mapItems) ?? [])
            self.loading = false
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.loading = false }
    }
}

