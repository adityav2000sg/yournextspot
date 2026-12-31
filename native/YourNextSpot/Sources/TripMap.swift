import MapKit
import SwiftUI

#if !APPCLIP
// MARK: - A finished trip's map, to move and tap

/// Every chosen place of the trip where it is. Close in, the places stand as pins; from far away a city is its name, with the
/// dotted line to the next. On the page it's pinched and tapped, so a finger still scrolls the page; full screen, it does everything.
struct TripMap: View {
    let trip: BuiltTrip
    /// Where they've been on this trip, by place.
    var went: [String: Visit] = [:]
    var full = false
    /// The day picked on the page around it. Full screen it has its own buttons.
    var showing: Binding<TripDay?>? = nil
    var start: TripDay? = nil

    fileprivate struct Stop: Identifiable {
        let spot: TripSpot, city: TripCity, day: TripDay, slot: TripSlot
        /// What it's close to, when that's why it's there.
        var why: String? = nil
        var id: String { "\(day)-\(slot.rawValue)-\(spot.id)" }
        /// "Monday, 4 January, Lunch"
        var when: String { String(localized: "\(day.heading), \(TripWords.slot(slot, spot.kind))") }
    }
    @State private var camera: MapCameraPosition = .automatic
    /// Map points in one point of the screen: how far out it is. 0 until the map has settled once.
    @State private var scale = 0.0
    @State private var strayed = false
    /// What's on the map now, and whether it has ever stood right: the page is still opening the first time, and Apple's map lands a little low.
    @State private var seen = MKMapRect.null
    @State private var settled = false
    @State private var picked: String?
    @State private var own: TripDay?
    private var day: TripDay? { showing?.wrappedValue ?? own }
    @State private var opened = false
    @Environment(\.accessibilityReduceMotion) private var still
    @AccessibilityFocusState private var onLabel: Bool
    private let pin: CGFloat = 40

    private var stops: [Stop] { trip.days.flatMap { d in d.meals.compactMap { m in m.spot.map { Stop(spot: $0, city: m.city, day: d.day, slot: m.slot, why: TripWords.near(m.near, d.fixed)) } } } }
    /// Their own plans that something was planned around: a dinner, a conference, the hotel.
    private var events: [(e: TripFixed, day: TripDay)] {
        var had = Set<String>()
        return trip.days.filter { day == nil || $0.day == day }.flatMap { d in
            let used = Set(d.meals.compactMap { $0.near?.event })
            return (d.fixed ?? []).filter { $0.at != nil && ($0.table || used.contains($0.id)) && had.insert($0.id).inserted }.map { ($0, d.day) }
        }
    }
    private var days: [TripDay] { trip.days.filter { $0.meals.contains { $0.spot != nil } }.map(\.day) }

    var body: some View {
        GeometryReader { g in
            let every = stops, shown = day.map { d in every.filter { $0.day == d } } ?? once(every)
            let cities = trip.cities.filter { c in day == nil || shown.contains { $0.city == c } }
            let home = whole(shown, cities, every, g.size)
            let k = scale > 0 ? scale : home.width / max(1, g.size.width)
            // A city too small on the map for its pins is its name.
            let far = cities.count < 2 ? [] : cities.filter { width(of: $0, every) / k < 72 }
            let near = shown.filter { !far.contains($0.city) }, mine = events.filter { x in !far.contains { c in c.lat.map { TripCalendar.km(x.e.at!.lat, x.e.at!.lng, $0, c.lng ?? 0) < 25 } ?? false } }
            let heads = pictured(near, k, mine.compactMap { $0.e.at.map { MKMapPoint($0.at) } })
            let points = cities.compactMap { c in point(c, every).map { (c, $0) } }
            Map(position: $camera, interactionModes: full ? [.pan, .zoom] : .zoom) {
                if !far.isEmpty {
                    ForEach(Array(zip(points, points.dropFirst()).enumerated()), id: \.offset) { _, w in
                        MapPolyline(points: TripBuildMap.way(w.0.1, w.1.1)).stroke(Ember.ink, style: full ? TripBuildMap.dotted : StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))   // small, Apple blows the dots up to blobs
                    }
                }
                ForEach(Array(points.enumerated()).filter { far.contains($0.element.0) }, id: \.offset) { _, p in
                    Annotation("", coordinate: p.1.coordinate, anchor: .center) {
                        Button { go(frame(shown.filter { $0.city == p.0 }, p.1, g.size)) } label: { TripStop(name: p.0.shown).frame(width: 44, height: 44).contentShape(Rectangle()) }
                            .buttonStyle(.plain).accessibilityLabel(p.0.shown)
                    }
                }
                ForEach(near.filter { !heads.contains($0.id) }) { s in
                    Annotation("", coordinate: s.spot.at, anchor: .center) {
                        mark(s, g.size) { Circle().fill(Ember.ember).overlay(Circle().strokeBorder(.white, lineWidth: 1.5)).frame(width: 12, height: 12).frame(width: 44, height: 44) }
                    }
                }
                // Back to front, so a nearer head sits over a further one, and the tapped one over them all.
                ForEach(near.filter { heads.contains($0.id) }.sorted { a, b in (a.id == picked) == (b.id == picked) ? a.spot.lat > b.spot.lat : b.id == picked }) { s in
                    Annotation("", coordinate: s.spot.at, anchor: .bottom) {
                        mark(s, g.size) { TripPin(spot: s.spot, size: pin).scaleEffect(s.id == picked ? 1.2 : 1, anchor: .bottom).frame(minWidth: 44, minHeight: 44, alignment: .bottom) }
                    }
                }
                // Last, so over everything: it's what the others are planned around, and a place close to it stands aside as a dot.
                ForEach(mine, id: \.e.id) { x in
                    Annotation("", coordinate: x.e.at!.at, anchor: .bottom) {
                        Button { withAnimation(Weight.fade) { picked = picked == "e-" + x.e.id ? nil : "e-" + x.e.id }; if picked != nil { clear(x.e.at!.at, g.size) } } label: { TripEventPin(event: x.e, size: 32).frame(minWidth: 44, minHeight: 44, alignment: .bottom).contentShape(Rectangle()) }
                            .buttonStyle(.plain).accessibilityLabel(x.e.name).accessibilityIdentifier("trip.map.event")
                    }
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .mapControlVisibility(.hidden)
            .onMapCameraChange(frequency: .onEnd) { c in
                guard g.size.width > 0 else { return }
                let now = c.rect.width / g.size.width, then = home.width / g.size.width
                if scale == 0 || abs(now / scale - 1) > 0.02 { withAnimation(Weight.fade) { scale = now } }
                let off = abs(now / then - 1) > 0.15 || abs(c.rect.midX - home.midX) > home.width * 0.12 || abs(c.rect.midY - home.midY) > home.height * 0.12
                seen = c.rect
                if !settled { if off { settled = true; camera = .rect(home); return }; settled = true }
                // Moved away from what was tapped: its label goes too.
                if let p = shown.first(where: { $0.id == picked })?.spot.at ?? mine.first(where: { "e-" + $0.e.id == picked })?.e.at?.at, !c.rect.contains(MKMapPoint(p)) { withAnimation(Weight.fade) { picked = nil } }
                if off != strayed { withAnimation(Weight.fade) { strayed = off } }
            }
            .onChange(of: g.size, initial: true) { _, size in
                guard size.width > 0, !strayed else { return }
                camera = .rect(home)
            }
            .onChange(of: day) { picked = nil; go(home) }
            .overlay(alignment: .topTrailing) {
                VStack(spacing: 8) {
                    if !full { IconCircle(icon: "arrow.up.left.and.arrow.down.right", label: String(localized: "Full screen"), size: 44, overImagery: true) { opened = true }.accessibilityIdentifier("trip.map.full") }
                    if strayed {
                        IconCircle(icon: "dot.viewfinder", label: String(localized: "Show everything"), size: 44, overImagery: true) { picked = nil; go(home) }
                            .accessibilityIdentifier("trip.map.all").transition(.opacity)
                    }
                }
                .padding(12)
            }
            // Never over the pin it's about: across from it, clear of Apple's mark and of the buttons.
            .overlay {
                if let s = shown.first(where: { $0.id == picked }) {
                    let low = seen.isNull || MKMapPoint(s.spot.at).y > seen.midY
                    label(s).frame(maxWidth: g.size.width - (low ? 80 : 24), alignment: .leading).padding(12).padding(.bottom, low ? 0 : 24)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: low ? .topLeading : .bottomLeading).transition(.opacity).id(s.id)
                } else if let x = mine.first(where: { "e-" + $0.e.id == picked }) {
                    let low = seen.isNull || MKMapPoint(x.e.at!.at).y > seen.midY
                    words(x.e.name, x.e.stay ? String(localized: "Your hotel") : "\(x.day.heading), \(TripWords.span(x.e, trip.cities.first))", nil)
                        .padding(.horizontal, 16).padding(.vertical, 12).background(Theme.ground, in: Corner.shape(Corner.tile)).accessibilityElement(children: .combine).accessibilityIdentifier("trip.map.event.label")
                        .frame(maxWidth: g.size.width - (low ? 80 : 24), alignment: .leading).padding(12).padding(.bottom, low ? 0 : 24)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: low ? .topLeading : .bottomLeading).transition(.opacity)
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { if full, days.count > 1 { chips } }
        .accessibilityElement(children: .contain)
        .fullScreenCover(isPresented: $opened) { TripMapPage(trip: trip, went: went, day: day) }
        .onAppear { if own == nil, let start { own = start } }
    }

    // MARK: Parts

    private func mark<V: View>(_ s: Stop, _ size: CGSize, @ViewBuilder _ look: () -> V) -> some View {
        Button { withAnimation(Weight.fade) { picked = picked == s.id ? nil : s.id }; onLabel = picked != nil; if picked != nil { clear(s.spot.at, size) } } label: { look().contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "\(s.spot.name), \(s.when)")).accessibilityIdentifier("trip.map.pin")
            .accessibilityAddTraits(picked == s.id ? .isSelected : [])
    }
    /// What was tapped, and the way to its page.
    private func label(_ s: Stop) -> some View {
        NavigationLink(value: Route.place(went[s.spot.id]?.place ?? s.spot.place(in: s.city))) {
            HStack(spacing: 12) {
                words(s.spot.name, s.when, s.why)
                EmberChevron()
            }
            .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 48)
            .background(Theme.ground, in: Corner.shape(Corner.tile)).contentShape(Corner.shape(Corner.tile))
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine).accessibilityFocused($onLabel).accessibilityIdentifier("trip.map.label")
    }
    private func words(_ name: String, _ when: String, _ why: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(Typo.headline).foregroundStyle(Ember.ink).lineLimit(2)
            Text(when).font(Typo.secondary).foregroundStyle(Ember.ink2).lineLimit(2)
            if let why { Text(why).font(Typo.secondary).foregroundStyle(Ember.ink).lineLimit(2) }
        }
        .multilineTextAlignment(.leading)
    }
    private var chips: some View {
        ScrollViewReader { row in
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button { own = nil } label: { Chip(text: String(localized: "All"), selected: day == nil) }
                ForEach(days, id: \.self) { d in Button { own = d } label: { Chip(text: d.chip, selected: day == d) }.accessibilityLabel(d.heading).accessibilityIdentifier("trip.map.day").id(d) }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Theme.margin).padding(.vertical, 8)
        }
        .onChange(of: day) { _, d in if let d { withAnimation(Weight.fade) { row.scrollTo(d, anchor: .center) } } }
        }
        .background(Theme.ground)
    }

    // MARK: Where to look

    /// A place on two days is one pin.
    private func once(_ s: [Stop]) -> [Stop] { var had = Set<String>(); return s.filter { had.insert($0.spot.id).inserted } }

    private func go(_ r: MKMapRect) { if still { camera = .rect(r) } else { withAnimation(.smooth(duration: 0.6)) { camera = .rect(r) } } }
    /// On a small map the label has nowhere to go but over the pin it's about: the map moves down, and the label sits above it.
    private func clear(_ at: CLLocationCoordinate2D, _ size: CGSize) {
        guard !seen.isNull, seen.width > 0, size.width > 0 else { return }
        let k = seen.width / size.width, y = (MKMapPoint(at).y - seen.minY) / k, tall = seen.height / k
        let low = y > tall / 2, label: CGFloat = 112, head = StandingPin.height(pin) * 1.2
        guard low ? y - head < label : y > tall - label - 24 else { return }
        go(MKMapRect(x: seen.minX, y: MKMapPoint(at).y - min(tall - 24, label + head + 4) * k, width: seen.width, height: seen.height))
    }
    /// All of it: the cities with the way between them, or one city's places.
    private func whole(_ shown: [Stop], _ cities: [TripCity], _ every: [Stop], _ size: CGSize) -> MKMapRect {
        let points = cities.compactMap { point($0, every) }
        guard points.count > 1 else { return frame(shown, points.first, size) }
        let way = zip(points, points.dropFirst()).flatMap { TripBuildMap.way($0, $1) }.map(\.coordinate)
        // The names hang under the cities, clear of Apple's mark.
        return PinFrame.rect(way, in: size, clear: CGRect(x: 60, y: 28, width: max(80, size.width - 120), height: max(40, size.height - 28 - 64)))
    }
    private func frame(_ s: [Stop], _ centre: MKMapPoint?, _ size: CGSize) -> MKMapRect {
        let top = StandingPin.height(pin) + 12, side = pin / 2 + 16, buttons: CGFloat = 12 + 44 + pin / 2 + 4   // clear of the round buttons on the right
        // With what they're close to, so the map shows why they're there.
        let at = s.isEmpty ? centre.map { [$0.coordinate] } ?? [] : s.map(\.spot.at) + events.compactMap { x in x.e.at.flatMap { p in s.contains { TripCalendar.km(p.lat, p.lng, $0.spot.lat, $0.spot.lng) < 8 } ? p.at : nil } }
        return PinFrame.rect(at, in: size, clear: CGRect(x: side, y: top, width: max(40, size.width - side - buttons), height: max(40, size.height - top - 32)))
    }
    private func box(_ c: TripCity, _ every: [Stop]) -> MKMapRect {
        every.filter { $0.city == c }.map { MKMapRect(origin: MKMapPoint($0.spot.at), size: MKMapSize(width: 0, height: 0)) }.reduce(.null) { $0.union($1) }
    }
    private func point(_ c: TripCity, _ every: [Stop]) -> MKMapPoint? {
        if let p = c.point { return p }
        let b = box(c, every)
        return b.isNull ? nil : MKMapPoint(x: b.midX, y: b.midY)
    }
    /// How wide a city's places lie, in map points: never less than its middle.
    private func width(of c: TripCity, _ every: [Stop]) -> Double {
        let b = box(c, every), least = 4_000 * MKMapPointsPerMeterAtLatitude(point(c, every)?.coordinate.latitude ?? 0)
        return b.isNull ? least : max(b.width, b.height, least)
    }
    /// The ones with room for their picture at this distance, the tapped one first, then in the order of the trip.
    private func pictured(_ s: [Stop], _ k: Double, _ events: [MKMapPoint]) -> Set<String> {
        var taken = events, ids: Set<String> = []
        for x in s.filter({ $0.id == picked }) + s.filter({ $0.id != picked }) {
            let p = MKMapPoint(x.spot.at)
            if x.id != picked, taken.contains(where: { abs($0.x - p.x) < pin * k && abs($0.y - p.y) < StandingPin.height(pin) * 0.9 * k }) { continue }
            taken.append(p); ids.insert(x.id)
        }
        return ids
    }
}

/// The same map over the whole screen.
private struct TripMapPage: View {
    let trip: BuiltTrip
    let went: [String: Visit]
    var day: TripDay?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            TripMap(trip: trip, went: went, full: true, start: day)
                .background(Theme.ground)
                .navigationTitle(trip.title).navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(Theme.ground, for: .navigationBar).toolbarBackground(.visible, for: .navigationBar)
                .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } } }
                .appDestinations()
        }
    }
}

extension TripSpot {
    func place(in c: TripCity) -> Place {
        let e = Experience(rawValue: kind) ?? .restaurant
        return Place(id: id, name: name, experience: e, cuisine: e.single, area: "", lat: lat, lng: lng, city: c.name, country: c.country)
    }
}
#endif
