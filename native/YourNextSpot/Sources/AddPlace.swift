import SwiftUI
import MapKit

/// Where a place gets added by hand from. Identifiable, so a sheet can carry the name typed and where to start.
struct PlaceToAdd: Identifiable {
    let id = UUID()
    let name: String
    let near: CLLocationCoordinate2D?
    /// `near` is where it was, from a photo: the pin starts there, not at your feet.
    var exact = false
}

/// Add a place no map has: its name, what it is, and a pin you put on the spot. Anything the map already has right
/// under the pin is offered first, which also finds a place whose name you can't type.
struct AddPlaceSheet: View {
    let start: PlaceToAdd
    var onDone: (Place) -> Void
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var kind: Experience = .restaurant
    @State private var picked = false
    @State private var camera: MapCameraPosition = .automatic
    @State private var pin: CLLocationCoordinate2D?
    @State private var beside: [Place] = []
    @State private var saving = false
    @FocusState private var naming: Bool

    private var title: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var ready: Bool { !title.isEmpty && pin != nil && !saving }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 12) {
                        EmberTitle(title: String(localized: "Name")).accessibilityAddTraits(.isHeader)
                        TextField("Name", text: $name)
                            .font(.system(.body, weight: .semibold))
                            .focused($naming).submitLabel(.done).autocorrectionDisabled()
                            .onChange(of: name) { _, n in
                                if n.count > 80 { name = String(n.prefix(80)) }
                                if !picked { kind = KindHints.experience(name: n, category: nil) }
                            }
                            .padding(.horizontal, 16).frame(minHeight: 52)
                            .quiet(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                        FlowLayout(spacing: 8) {
                            ForEach(Experience.allCases) { e in
                                Button { picked = true; kind = e } label: { Chip(text: loc(e.single), selected: kind == e).frame(minHeight: 44).contentShape(Rectangle()) }
                                    .buttonStyle(.pressable)
                                    .accessibilityAddTraits(kind == e ? .isSelected : [])
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        EmberTitle(title: String(localized: "Where is it?")).accessibilityAddTraits(.isHeader)
                        Text("Move the map until the pin sits on the spot.")
                            .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                        map
                    }
                    if !beside.isEmpty {
                        ResultGroup(title: String(localized: "Is it one of these?")) {
                            ForEach(beside) { p in
                                Button { finish(p) } label: { ResultRow(experience: p.experience, title: p.name, subtitle: p.subtitle, badge: nil) }
                                    .buttonStyle(.pressable)
                            }
                        }
                    }
                }
                .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 24)
                .readableColumn()
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.ground)
            .navigationTitle("Add a spot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.ground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .solidTopEdge()
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    Hairline()
                    EmberButton(title: String(localized: "Add"), icon: "mappin.and.ellipse") { Task { await add() } }
                        .disabled(!ready).opacity(ready ? 1 : 0.5)
                        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 12)
                }
                .background(Theme.ground)
            }
        }
        .onAppear {
            guard name.isEmpty else { return }
            name = start.name
            kind = KindHints.experience(name: start.name, category: nil)
        }
        .task {
            guard pin == nil else { return }
            // At your feet when the phone knows, else over the area being looked at.
            let here = await (start.exact ? start.near : Here.shared.coordinate())
            let centre = here ?? start.near ?? store.city.center
            pin = centre
            camera = .region(MKCoordinateRegion(center: centre, latitudinalMeters: here == nil ? 1500 : 250, longitudinalMeters: here == nil ? 1500 : 250))
        }
        // Once the map has rested a moment: what's already there, on the exact spot.
        .task(id: pin.map { String(format: "%.5f,%.5f", $0.latitude, $0.longitude) }) {
            guard let pin else { return }
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            let found = await PlaceSearch.around(pin, radius: 60)
            guard !Task.isCancelled else { return }
            withAnimation(Weight.fade) { beside = found.prefix(5).map { i in store.places.first { SearchAddView.isSame($0, i) } ?? Place(item: i) } }
        }
    }

    private var map: some View {
        Map(position: $camera) { UserAnnotation() }
            .mapStyle(.standard(pointsOfInterest: .excluding(PlaceSearch.neverFood)))
            .onMapCameraChange(frequency: .onEnd) { ctx in if pin != nil { pin = ctx.region.center } }
            .frame(height: 300)
            .overlay {
                // The tip of the pin is the centre of the map.
                Image(systemName: "mappin").font(.system(size: 34, weight: .semibold)).foregroundStyle(Ember.kicker)
                    .offset(y: -17).allowsHitTesting(false).accessibilityHidden(true)
            }
            .clipShape(Corner.shape(Corner.card))
            .accessibilityLabel("Where is it?")
    }

    private func add() async {
        guard ready, let pin else { return }
        saving = true
        defer { saving = false }
        // Offline it's still added; the area and city are blank until the phone can ask.
        let mark = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: pin.latitude, longitude: pin.longitude), preferredLocale: .theirs).first
        let code = mark?.isoCountryCode ?? ""
        finish(Place(id: "\(title)@\(String(format: "%.4f,%.4f", pin.latitude, pin.longitude))", name: title, experience: kind, cuisine: kind.single,
                     area: mark.map { Place.area(from: $0, name: title) } ?? "", lat: pin.latitude, lng: pin.longitude,
                     city: Place.cityState(country: code, lat: pin.latitude, lng: pin.longitude)
                         ?? mark?.locality ?? mark?.subAdministrativeArea ?? mark?.administrativeArea ?? "",
                     country: code))
    }

    private func finish(_ p: Place) {
        dismiss()
        onDone(p)
    }
}
