#if !APPCLIP
import SwiftUI
import VisionKit
import MapKit

// MARK: - R6: the camera log. Point the camera at a shopfront or a menu; Live Text reads it, Apple Maps looks for
// that name near you, you pick the right one, and it opens the normal log. Hidden where the scanner can't run
// (older phones, the simulator, no camera permission yet is fine: the scanner asks).

enum CameraLog {
    /// The scanner runs on this phone (A12 or newer, not restricted). Checked before the entry point shows.
    @MainActor static var supported: Bool { DataScannerViewController.isSupported }
}

struct CameraLogView: View {
    /// The place you confirmed: the caller opens its log.
    var picked: (Place) -> Void
    @Environment(\.dismiss) private var dismiss
    /// What the camera reads, biggest first (a shopfront's name is the largest text on it).
    @State private var lines: [String] = []
    @State private var tapped: String?
    @State private var phase: Phase = .scanning
    @State private var choice = 0
    @State private var taps = 0

    enum Phase: Equatable { case scanning, looking, found([MKMapItem]), nothing }

    var body: some View {
        ZStack(alignment: .bottom) {
            Scanner(lines: $lines, tapped: $tapped)
                .ignoresSafeArea()
                .accessibilityLabel("Camera")
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    CloseButton { dismiss() }
                }
                .padding(.horizontal, Theme.margin).padding(.top, 8)
                Spacer()
            }
            panel
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.ground, in: RoundedRectangle(cornerRadius: Corner.hero, style: .continuous))
                .padding(.horizontal, 10).padding(.bottom, 10)
                .animation(Weight.fade, value: phase)
        }
        .background(.black)
        .onChange(of: tapped) { _, t in if let t { Task { await look([t]) } } }
        .sensoryFeedback(.selection, trigger: choice)
    }

    @ViewBuilder private var panel: some View {
        switch phase {
        case .scanning:
            VStack(alignment: .leading, spacing: 12) {
                Text("Point at the sign or the menu").font(Typo.display(22)).foregroundStyle(Ember.ink)
                Text(lines.isEmpty ? "Tap the name when it's highlighted, or let us guess." : "Reading: \(lines.prefix(2).joined(separator: " · "))")
                    .font(.subheadline).foregroundStyle(Ember.ink2).lineLimit(2)
                EmberButton(title: String(localized: "Find this place"), icon: "viewfinder") { Task { await look(lines) } }
                    .disabled(lines.isEmpty)
            }
            .transition(.opacity)
        case .looking:
            HStack(spacing: 12) {
                ProgressView().tint(Ember.ink)
                Text("Looking near you…").font(.headline).foregroundStyle(Ember.ink)
            }
            .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
            .transition(.opacity)
        case .found(let items):
            VStack(alignment: .leading, spacing: 12) {
                Text(items.count == 1 ? "Is this it?" : "Which one?").font(Typo.display(22)).foregroundStyle(Ember.ink)
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                        if i > 0 { Hairline().padding(.leading, 16) }
                        row(Place(item: item), on: i == choice) { choice = i }
                    }
                }
                .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                EmberButton(title: String(localized: "Log it"), icon: "plus") {
                    taps += 1
                    let p = Place(item: items[min(choice, items.count - 1)])
                    dismiss()
                    picked(p)
                }
                .sensoryFeedback(.impact(weight: .medium), trigger: taps)
                Button("Try again") { reset() }.buttonStyle(.textLink).frame(maxWidth: .infinity, minHeight: 44)
            }
            .transition(.opacity)
        case .nothing:
            VStack(alignment: .leading, spacing: 12) {
                Text("No spot by that name nearby.").font(Typo.display(22)).foregroundStyle(Ember.ink)
                Text("Get a little closer to the name, or search by typing it.").font(.subheadline).foregroundStyle(Ember.ink2)
                GlassButton(title: String(localized: "Try again"), height: 48, wide: true) { reset() }
            }
            .transition(.opacity)
        }
    }

    private func row(_ p: Place, on: Bool, tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.name).font(.headline).foregroundStyle(Ember.ink).lineLimit(4).minimumScaleFactor(0.75)
                    Text([loc(p.experience.single), (p.areaName ?? p.area).ifEmpty(p.city)].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(Ember.ink2).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3)
                    .foregroundStyle(on ? Ember.ember : Ember.ink3).accessibilityHidden(true)
            }
            .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 56)
        }
        .buttonStyle(.row)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func reset() { tapped = nil; choice = 0; phase = .scanning }

    /// The read words to names, then Apple Maps within a short walk of you (a little wider if nothing's that close).
    private func look(_ raw: [String]) async {
        let names = SpotFinder.names(in: raw.prefix(8).joined(separator: "\n"))
        guard !names.isEmpty else { phase = .nothing; return }
        phase = .looking
        let here = await Here.shared.coordinate()
        var items = await search(names, near: here, metres: 600)
        if items.isEmpty { items = await SpotFinder.search(names, near: here) }
        choice = 0
        phase = items.isEmpty ? .nothing : .found(items)
    }

    private func search(_ names: [String], near: CLLocationCoordinate2D?, metres: Double) async -> [MKMapItem] {
        guard let near else { return [] }
        var found: [MKMapItem] = []
        for name in names.prefix(4) {
            let r = MKLocalSearch.Request()
            r.naturalLanguageQuery = name
            r.resultTypes = .pointOfInterest
            r.pointOfInterestFilter = MKPointOfInterestFilter(including: [.restaurant, .cafe, .bakery, .nightlife, .brewery, .winery, .foodMarket])
            r.region = MKCoordinateRegion(center: near, latitudinalMeters: metres * 2, longitudinalMeters: metres * 2)
            let here = CLLocation(latitude: near.latitude, longitude: near.longitude)
            let items = ((try? await MKLocalSearch(request: r).start().mapItems) ?? [])
                .filter { ($0.placemark.location?.distance(from: here) ?? .infinity) <= metres }
                .sorted { ($0.placemark.location?.distance(from: here) ?? 0) < ($1.placemark.location?.distance(from: here) ?? 0) }
            for i in items where !found.contains(where: { PlaceSearch.sameVenue($0, i) }) { found.append(i) }
            if found.count >= 3 { break }
        }
        return Array(found.prefix(3))
    }
}

/// VisionKit's Live Text scanner: text only, highlighted, the largest lines passed up as they change.
private struct Scanner: UIViewControllerRepresentable {
    @Binding var lines: [String]
    @Binding var tapped: String?

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(recognizedDataTypes: [.text()], qualityLevel: .balanced, recognizesMultipleItems: true,
                                           isHighFrameRateTrackingEnabled: false, isHighlightingEnabled: true)
        vc.delegate = context.coordinator
        try? vc.startScanning()
        return vc
    }
    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {
        if !vc.isScanning { try? vc.startScanning() }
    }
    static func dismantleUIViewController(_ vc: DataScannerViewController, coordinator: Coordinator) { vc.stopScanning() }

    @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let parent: Scanner
        init(_ p: Scanner) { parent = p }
        private func update(_ all: [RecognizedItem]) {
            let texts = all.compactMap { item -> (String, CGFloat)? in
                guard case .text(let t) = item else { return nil }
                let b = t.bounds
                return (t.transcript, abs(b.bottomLeft.y - b.topLeft.y))
            }
            parent.lines = texts.sorted { $0.1 > $1.1 }.map(\.0)
        }
        func dataScanner(_ s: DataScannerViewController, didAdd added: [RecognizedItem], allItems: [RecognizedItem]) { update(allItems) }
        func dataScanner(_ s: DataScannerViewController, didUpdate updated: [RecognizedItem], allItems: [RecognizedItem]) { update(allItems) }
        func dataScanner(_ s: DataScannerViewController, didRemove removed: [RecognizedItem], allItems: [RecognizedItem]) { update(allItems) }
        func dataScanner(_ s: DataScannerViewController, didTapOn item: RecognizedItem) {
            if case .text(let t) = item { parent.tapped = t.transcript }
        }
    }
}
#endif
