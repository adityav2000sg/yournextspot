import MapKit
import CoreLocation
import SwiftUI

/// Free, on-device place search through Apple Maps. No per-search cost.
@MainActor
final class PlaceSearch: NSObject, ObservableObject, MKLocalSearchCompleterDelegate, CLLocationManagerDelegate {
    @Published var query = "" { didSet { completer.queryFragment = query } }
    @Published var completions: [MKLocalSearchCompletion] = []
    @Published var nearby: [MKMapItem] = []
    @Published var locationDenied = false

    static let singapore = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 1.3521, longitude: 103.8198),
        span: MKCoordinateSpan(latitudeDelta: 0.35, longitudeDelta: 0.5))

    static let foodFilter = MKPointOfInterestFilter(including: [
        .restaurant, .cafe, .bakery, .brewery, .winery, .nightlife, .foodMarket,
    ])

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

    func resolve(_ completion: MKLocalSearchCompletion) async -> MKMapItem? {
        let request = MKLocalSearch.Request(completion: completion)
        request.region = Self.singapore
        return try? await MKLocalSearch(request: request).start().mapItems.first
    }

    // MARK: Near me

    func findNearby() {
        switch location.authorizationStatus {
        case .notDetermined: location.requestWhenInUseAuthorization()
        case .denied, .restricted: locationDenied = true
        default: location.requestLocation()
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
            self.nearby = (try? await MKLocalSearch(request: request).start().mapItems) ?? []
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

struct AddSpotView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var search = PlaceSearch()
    @State private var mode = "Name"
    @State private var path: [MKMapItem] = []
    private let modes = ["Name", "Near me"]

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    Picker("Search by", selection: $mode) {
                        ForEach(modes, id: \.self) { Text($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                if mode == "Near me" {
                    if search.locationDenied {
                        Text("Location is off for YourNextSpot. Turn it on in Settings to see spots around you.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(search.nearby, id: \.self) { item in
                        NavigationLink(value: item) { PlaceRow(title: item.name ?? "", subtitle: item.placemark.title ?? "") }
                    }
                } else {
                    ForEach(search.completions, id: \.self) { c in
                        Button {
                            Task { if let item = await search.resolve(c) { path.append(item) } }
                        } label: {
                            HStack {
                                PlaceRow(title: c.title, subtitle: c.subtitle)
                                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if search.query.isEmpty {
                        Section {
                            WayRow(icon: "link", title: "Paste a link", sub: "Google Maps, Instagram or a booking")
                            WayRow(icon: "calendar", title: "From your calendar", sub: "Finds restaurant bookings")
                            WayRow(icon: "photo", title: "From a photo", sub: "Uses where and when it was taken")
                            WayRow(icon: "shuffle", title: "Surprise me", sub: "Somewhere near you that you haven't been")
                        } header: { Eyebrow(text: "Other ways") }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Add a spot")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Restaurant, café or bar")
            .onChange(of: mode) { _, m in if m == "Near me" { search.findNearby() } }
            .onAppear { if let q = Launch.value("-q") { search.query = q } }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .navigationDestination(for: MKMapItem.self) { PlaceView(item: $0) }
        }
    }
}

struct PlaceRow: View {
    let title: String, subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.body)
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct WayRow: View {
    let icon: String, title: String, sub: String
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.body).frame(width: 24).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(sub).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

/// A place found through search, before you have been.
struct PlaceView: View {
    let item: MKMapItem
    @State private var showCard: MKMapItem?
    @State private var checkIn = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Map(initialPosition: .item(item)) { Marker(item: item) }
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name ?? "").font(.system(size: 30, weight: .regular)).kerning(-0.4)
                    Text(item.placemark.title ?? "").font(.subheadline).foregroundStyle(.secondary)
                }

                VStack(spacing: 10) {
                    Button { checkIn = true } label: {
                        Text("I've been here").frame(maxWidth: .infinity, minHeight: 50)
                            .foregroundStyle(Color(uiColor: .systemBackground))
                            .background(Color.primary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    HStack(spacing: 10) {
                        OutlineButton(title: "Save for later")
                        Button { showCard = item } label: { OutlineLabel(title: "Hours and info") }
                    }
                }
                Text("Hours and info open Apple Maps' own place card, which is free to show.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(20)
        }
        .navigationBarTitleDisplayMode(.inline)
        .mapItemDetailSheet(item: $showCard)
        .sheet(isPresented: $checkIn) { CheckInView(spot: item.name ?? "this spot") }
    }
}

struct OutlineLabel: View {
    let title: String
    var body: some View {
        Text(title).frame(maxWidth: .infinity, minHeight: 50)
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline))
    }
}

struct OutlineButton: View {
    let title: String
    var body: some View { Button {} label: { OutlineLabel(title: title) } }
}
