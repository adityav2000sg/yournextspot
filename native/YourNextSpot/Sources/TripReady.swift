import MapKit
import SwiftUI

#if !APPCLIP
// MARK: - "Is this right?": what Chili understood, and what they want out of it, before anything is looked for

struct TripReady: View {
    @ObservedObject var maker: TripMaker
    @State private var placing: TripFixed?
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        if let t = maker.found {
            let zone = t.cities.first?.zone ?? .current, told = self.told(t)
            VStack(alignment: .leading, spacing: 24) {
                if !maker.leftOut.isEmpty {
                    Text("Not in this trip: \(maker.leftOut.map(\.shown).formatted(.list(type: .and))). Chili plans one country at a time.").font(Typo.body).foregroundStyle(Ember.ink)
                        .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("trip.leftOut")
                }
                VStack(alignment: .leading, spacing: 12) {
                    let nights = TripCalendar.legs(t)
                    // Three names side by side is what fits, and only nights they gave themselves can move.
                    if !maker.fromCalendar, (2...3).contains(nights.count), nights.contains(where: { $0.nights > 1 }), !size.isAccessibilitySize { TripNightsBar(legs: nights) { maker.move(after: $0, by: $1) } }
                    ForEach(Array(legs(t).enumerated()), id: \.offset) { _, l in
                        TripCityCard(city: l.city, dates: TripWords.span(l.from, l.to), events: told.filter { e in e.at.map { near($0, l.city, 25) } ?? false }, small: nights.count > 1 && !size.isAccessibilitySize)
                    }
                }
                .accessibilityElement(children: .contain).accessibilityIdentifier("understood")
                // Right under what it's about: at the end of the page it sat behind "Build my trip".
                TextLink(title: String(localized: "Change it"), chevron: false) { maker.change() }.frame(maxWidth: .infinity, minHeight: 44).padding(.vertical, -12)
                if !told.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(told) { e in
                            row(e, zone)
                            if e.id != told.last?.id { HStack(spacing: 16) { Color.clear.frame(width: 24, height: 0); Hairline() } }
                        }
                    }
                }
                if let k = TripWords.taste(TripTaste.read(TripMaker.history(.shared), country: t.country), country: t.country) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(k.title).font(Typo.headline).foregroundStyle(Ember.ink)
                        Text(k.line).font(Typo.body).foregroundStyle(Ember.ink2)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("What are you after?").typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                    FlowLayout(spacing: 8) {
                        ForEach([TripSlot.morning, .lunch, .evening, .late], id: \.self) { s in
                            Button { toggle(s) } label: { Chip(text: TripWords.slot(s, nil), selected: maker.slots.contains(s)) }.buttonStyle(.plain).accessibilityIdentifier("trip.want.\(s.rawValue)")
                        }
                    }
                }
            }
            .sheet(item: $placing) { e in
                TripWhereSheet(event: e, city: t.nights[TripDay(e.start, zone)] ?? t.cities.first) { maker.put(e.id, at: $0) }
            }
        }
    }

    /// The last one stays: a trip of nothing isn't one.
    private func toggle(_ s: TripSlot) {
        if maker.slots.contains(s) { if maker.slots.count > 1 { maker.slots.remove(s) } } else { maker.slots.insert(s) }
    }
    /// What the days are built around: tables, and anything that fills half a day. A half-hour call isn't worth a line.
    private func told(_ t: TripFound) -> [TripFixed] {
        t.fixed.filter { !$0.stay && ($0.table || $0.days != nil || TripFit.long($0)) }.sorted { $0.start < $1.start }
    }
    private func near(_ p: TripPoint, _ c: TripCity, _ km: Double) -> Bool { c.lat.map { TripCalendar.km(p.lat, p.lng, $0, c.lng ?? 0) < km } ?? false }

    private func row(_ e: TripFixed, _ zone: TimeZone) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: "calendar").scaledFont(18, .medium, cap: 1.35).foregroundStyle(Ember.ink2).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(e.name).font(Typo.headline).foregroundStyle(Ember.ink)
                Text(line(e, zone)).font(Typo.secondary).foregroundStyle(Ember.ink2)
                if e.at == nil {
                    TextLink(title: String(localized: "Where is it?")) { placing = e }.frame(minHeight: 44, alignment: .leading).accessibilityIdentifier("trip.where")
                }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .contain)
    }
    private func line(_ e: TripFixed, _ zone: TimeZone) -> String {
        if let d = e.days { return TripWords.span(d.first ?? TripDay(e.start, zone), d.last) }
        let day = TripDay(e.start, zone).weekdayName, c = maker.found?.cities.first
        return e.table ? String(localized: "Already booked, \(day) at \(TripWords.time(e.start, c))") : String(localized: "\(day), \(TripWords.time(e.start, c)) to \(TripWords.time(e.end, c))")
    }
    private func legs(_ t: TripFound) -> [(city: TripCity, from: TripDay, to: TripDay)] {
        var out = TripCalendar.legs(t).map { (city: $0.city, from: $0.from, to: $0.from.adding($0.nights)) }
        // Flying home from a city they don't sleep in.
        if let c = t.cities.last, let l = t.last, !out.contains(where: { $0.city == c }) { out.append((c, l, l)) }
        if let l = t.last, let e = out.last, e.to > l { out[out.count - 1].to = l }
        return out
    }
}

/// Every city as wide as its nights, and a handle between two of them to move one over.
struct TripNightsBar: View {
    let legs: [(city: TripCity, from: TripDay, nights: Int)]
    var move: (Int, Int) -> Void
    @State private var moved = 0
    private let least: CGFloat = 92, gap: CGFloat = 20

    var body: some View {
        GeometryReader { g in
            let room = g.size.width - gap * CGFloat(legs.count - 1), spare = legs.reduce(0) { $0 + $1.nights - 1 }
            let one = max(0, room - least * CGFloat(legs.count)) / CGFloat(max(1, spare))
            HStack(spacing: 0) {
                ForEach(Array(legs.enumerated()), id: \.offset) { i, l in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(l.city.shown).font(Typo.headline).foregroundStyle(Ember.ink).lineLimit(2).minimumScaleFactor(0.8)
                        Text("\(l.nights) nights").font(Typo.secondary).foregroundStyle(Ember.ink2).lineLimit(1).minimumScaleFactor(0.9)
                    }
                    .padding(.horizontal, 12)
                    .frame(width: least + one * CGFloat(l.nights - 1), height: g.size.height, alignment: .leading)
                    .quiet(Corner.shape(Corner.small))
                    .accessibilityElement(children: .combine)
                    if i < legs.count - 1 { handle(i, one) }
                }
            }
        }
        .frame(height: 76)
        .animation(Weight.settle, value: legs.map(\.nights))
        .sensoryFeedback(.selection, trigger: legs.map(\.nights))
    }
    private func handle(_ i: Int, _ one: CGFloat) -> some View {
        Capsule().fill(Ember.ink).frame(width: 4, height: 28).frame(width: gap, height: 76).contentShape(Rectangle().inset(by: -12))
            .highPriorityGesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { d in
                    let n = Int((d.translation.width / max(24, one)).rounded())
                    if n != moved { move(i, n - moved); moved = n }
                }
                .onEnded { _ in moved = 0 })
            .accessibilityElement().accessibilityLabel(Text("Nights in \(legs[i].city.shown)")).accessibilityValue("\(legs[i].nights)")
            .accessibilityAdjustableAction { d in move(i, d == .increment ? 1 : -1) }
            .accessibilityIdentifier("trip.nights.handle")
    }
}

/// One city: where it is, what's waiting for them there, and who has been.
private struct TripCityCard: View {
    let city: TripCity
    let dates: String
    let events: [TripFixed]
    /// One of several: its map stands beside the words, so what they're after isn't pushed off the page.
    var small = false
    @ObservedObject private var store = Store.shared

    private func near(_ p: Place, _ km: Double) -> Bool { p.lat != 0 && city.lat.map { TripCalendar.km(p.lat, p.lng, $0, city.lng ?? 0) < km } ?? false }
    /// Friends who've eaten there, latest first. That they've been, never what they said.
    private var friends: [Friend] {
        store.friendVisits.filter { near($0.place, 25) }.sorted { $0.visitDate > $1.visitDate }.reduce(into: []) { a, v in if !a.contains(where: { $0.id == v.friend.id }) { a.append(v.friend) } }
    }

    var body: some View {
        let hits = store.wantToGo.filter { near($0, 25) }, friends = self.friends
        (small ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))) {
            if let a = city.lat, let b = city.lng { map(.init(latitude: a, longitude: b), hits.filter { near($0, 12) }).frame(width: small ? 112 : nil, height: small ? nil : 132).frame(minHeight: 96, maxHeight: small ? .infinity : nil).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 4) {
                Text(city.shown).typo(.group).foregroundStyle(Ember.ink)
                Text(dates).font(Typo.secondary).foregroundStyle(Ember.ink2)
                if let h = hits.first {
                    Text(hits.count == 1 ? String(localized: "\(h.name) is on your hit list.") : String(localized: "\(h.name) and \(hits.count - 1) more on your hit list.")).font(Typo.secondary).foregroundStyle(Ember.ink2)
                }
                if let f = friends.first {
                    HStack(spacing: 8) {
                        FaceStack(people: friends, size: 24).accessibilityHidden(true)
                        Text(friends.count == 1 ? String(localized: "\(FirstName.of(f.name)) has been.") : friends.count == 2 ? String(localized: "\(FirstName.of(f.name)) and \(FirstName.of(friends[1].name)) have been.") : String(localized: "\(friends.count) friends have been.")).font(Typo.secondary).foregroundStyle(Ember.ink2)
                    }
                    .padding(.top, 4)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .fixedSize(horizontal: false, vertical: true)   // the map as tall as the words beside it
        .clipShape(Corner.shape(Corner.card))
        .plate(Corner.shape(Corner.card))
        .accessibilityElement(children: .combine)
    }

    private func map(_ centre: CLLocationCoordinate2D, _ hits: [Place]) -> some View {
        GeometryReader { g in
            let pins = Array(hits.prefix(12)), at = pins.map(\.coordinate) + events.compactMap { $0.at?.at }
            let r = at.isEmpty ? PinFrame.rect(MKCoordinateRegion(center: centre, latitudinalMeters: 5_000, longitudinalMeters: 9_000))
                : PinFrame.rect(at, in: g.size, clear: CGRect(x: small ? 24 : 32, y: 48, width: max(40, g.size.width - (small ? 48 : 64)), height: max(20, g.size.height - 72)))
            Map(initialPosition: .rect(r), interactionModes: []) {
                ForEach(pins) { p in Annotation("", coordinate: p.coordinate, anchor: .bottom) { StandingPin(face: .want(p.experience), size: 30) } }
                ForEach(events) { e in if let p = e.at { Annotation("", coordinate: p.at, anchor: .bottom) { TripEventPin(event: e, size: 32) } } }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .mapControlVisibility(.hidden)
            .allowsHitTesting(false)
            // An answer to "Where is it?" is a new pin, and the map makes room for it.
            .id("\(events.compactMap(\.at).count)-\(pins.count)")
        }
    }
}

/// Something from their calendar on a map: paper, so it never reads as a place Chili picked.
struct TripEventPin: View {
    let event: TripFixed
    var size: CGFloat = 40
    var body: some View {
        StandingPin(face: .paper, size: size)
            .overlay(alignment: .top) {
                Image(systemName: event.stay ? "bed.double.fill" : "calendar").font(.system(size: size * 0.4, weight: .semibold)).foregroundStyle(Theme.inkOnLight)   // design-ok: a mark inside a pin
                    .frame(width: size, height: size)
            }
    }
}

/// An event that doesn't say where it is: asked once. They type it; nothing about the event itself is looked up.
private struct TripWhereSheet: View {
    let event: TripFixed
    let city: TripCity?
    var done: (TripPoint) -> Void
    @State private var query = ""
    @State private var found: [MKMapItem] = []
    @State private var none = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Where is it?").typo(.title).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                    Text("Then there can be a good café close to \(event.name).").font(Typo.body).foregroundStyle(Ember.ink2)
                }
                .fixedSize(horizontal: false, vertical: true)
                MenuSearchField(text: $query, prompt: String(localized: "A hotel, a place or a street")).accessibilityIdentifier("trip.where.field")
                VStack(spacing: 0) {
                    ForEach(Array(found.prefix(8).enumerated()), id: \.offset) { _, m in
                        Button { let c = m.placemark.coordinate; done(TripPoint(lat: c.latitude, lng: c.longitude)); dismiss() } label: {
                            VStack(spacing: 0) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(m.name ?? "").font(Typo.headline).foregroundStyle(Ember.ink)
                                    if let a = m.placemark.title, a != m.name { Text(a).font(Typo.secondary).foregroundStyle(Ember.ink2) }
                                }
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                                Hairline()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityIdentifier("trip.where.answer")
                    }
                    if none { Text("Nothing by that name there. Try its street.").font(Typo.secondary).foregroundStyle(Ember.ink2).frame(maxWidth: .infinity, alignment: .leading) }
                }
                Text("Apple Maps looks up what you type. Your calendar and your answer stay on this phone.").font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin).padding(.top, 32).padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.ground)
        .presentationDetents([.large]).presentationDragIndicator(.visible)
        .task(id: query) {
            let q = query.trimmingCharacters(in: .whitespaces)
            guard q.count > 1 else { found = []; none = false; return }
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            let r = MKLocalSearch.Request()
            r.naturalLanguageQuery = q; r.resultTypes = [.pointOfInterest, .address]
            // Around the city, never around the event.
            if let a = city?.lat, let b = city?.lng { r.region = MKCoordinateRegion(center: .init(latitude: a, longitude: b), latitudinalMeters: 40_000, longitudinalMeters: 40_000) }
            let items = (try? await MKLocalSearch(request: r).start().mapItems) ?? []
            guard !Task.isCancelled else { return }
            found = items; none = items.isEmpty
        }
    }
}
#endif
