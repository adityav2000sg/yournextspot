import SwiftUI
import MapKit
import PhotosUI
import ImageIO
import EventKit

/// Search our own index first, then Apple Maps. Every way to add a place lives here.
struct SearchAddView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var apple = PlaceSearch()
    @FocusState private var focused: Bool
    @State private var filter: Experience? = nil
    /// Nothing logged and no location: the city the phone's clock is in, so its places come first.
    @State private var home: CLLocation?
    @State private var path: [Route] = []
    @AppStorage("recentSearches") private var recentRaw = ""
    @State private var photoItem: PhotosPickerItem?
    /// Surprise me: the full-screen reveal.
    @State private var surprise = false
    @State private var note: String?
    /// A copied link is being opened.
    @State private var readingLink = false
    @State private var askedNear = false
    @State private var nearTitle = String(localized: "Near you")
    @State private var expanded: Set<String> = []
    /// "Your visits" shows five until you ask for the rest; a new search starts at five again.
    @State private var allVisits = false
    /// The camera log: Live Text on a shopfront or menu, then the normal log for the spot you confirm.
    @State private var scanning = false
    @State private var logging: Place?
    /// The way out when nothing here is the place: add it by hand.
    @State private var adding: PlaceToAdd?
    var startFilter: Experience? = nil
    /// Set when it's opened to say where you were: a place you tap comes back here, and its page stays shut.
    var pick: ((Place) -> Void)? = nil
    var onClose: (() -> Void)? = nil
    private func go(_ p: Place) { if let pick { pick(p) } else { path.append(.place(p)) } }
    private var recent: [String] { recentRaw.split(separator: "\n").map(String.init) }
    private func remember(_ q: String) {
        let q = q.trimmingCharacters(in: .whitespaces)
        guard q.count > 1 else { return }
        recentRaw = ([q] + recent.filter { $0.caseInsensitiveCompare(q) != .orderedSame }).prefix(5).joined(separator: "\n")
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    field
                    filters
                    if let note {
                        Label(note, systemImage: "info.circle").font(Typo.secondary).foregroundStyle(Ember.ink2)
                            .transition(.opacity)
                    }
                    if apple.query.isEmpty {
                        // With nothing logged yet, Surprise me is the way in: under everything nearby, nobody new would find it.
                        let surpriseFirst = store.visits.isEmpty && !askedNear && nearTitle == String(localized: "Near you")
                        if surpriseFirst { emptyState }
                        // What the pin finds comes first: under everything else it was behind the keyboard, and the pin seemed dead.
                        if readingLink || (apple.loading && apple.nearbyItems.isEmpty) { SearchingPulse(city: nil) }
                        let near = apple.nearbyItems.filter { filter == nil || Place(item: $0).experience == filter }
                        if !near.isEmpty {
                            ResultGroup(title: nearTitle) {
                                ForEach(Array(near.enumerated()), id: \.element) { i, item in
                                    SpotLink(place: Place(item: item), pick: pick) {
                                        PlaceResultRow(item: item, here: apple.here, badge: badge(Place(item: item)))
                                    }
                                    .buttonStyle(.pressable)
                                    .staggerIn(i)
                                }
                            }
                        }
                        if askedNear, apple.locationDenied {
                            Text("Location is off for Chili. Turn it on in Settings to find spots near you.")
                                .font(Typo.secondary).foregroundStyle(Ember.ink2)
                            TextLink(title: String(localized: "Open Settings")) { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
                        }
                        if !surpriseFirst { emptyState }
                        if !store.cityWants.isEmpty && near.isEmpty {
                            ResultGroup(title: String(localized: "On your hit list")) {
                                ForEach(Array(store.cityWants.prefix(4).enumerated()), id: \.element.id) { i, p in
                                    SpotLink(place: p, pick: pick) { PlaceResultRow(place: p, here: apple.here, badge: nil) }
                                        .buttonStyle(.pressable).staggerIn(i)
                                }
                            }
                        }
                    } else {
                        results
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin)
                .padding(.bottom, 32)
                .animation(Weight.settle, value: apple.loading)
                .animation(Weight.settle, value: filter)
                .readableColumn()
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.ground)
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .groundBar()
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { if let onClose { onClose() } else { dismiss() } } } }
            .appDestinations()
            .onSubmit(of: .text) { remember(apple.query); Task { await apple.search(apple.query.trimmingCharacters(in: .whitespaces)) } }
            .onChange(of: apple.query) { _, _ in if allVisits { allVisits = false } }
            .onChange(of: photoItem) { _, item in if let item { Task { await fromPhoto(item) } } }
            #if !APPCLIP
            .fullScreenCover(isPresented: $scanning) {
                CameraLogView { p in Task { try? await Task.sleep(for: .milliseconds(450)); if let pick { pick(p) } else { logging = p } } }
            }
            .sheet(item: $logging) { p in QuickLogView(place: p).environmentObject(store) }
            // Screenshots on a phone: -cameraLog opens the scanner with the search.
            .task { if Launch.once("-cameraLog"), CameraLog.supported { scanning = true } }
            #endif
            .sheet(item: $adding) { a in
                AddPlaceSheet(start: a) { p in
                    remember(p.name)
                    Task { try? await Task.sleep(for: .milliseconds(450)); go(p) }
                }
                .environmentObject(store)
            }
            .fullScreenCover(isPresented: $surprise) {
                SurpriseReveal(onOpen: { p in go(p) }, onSearch: { focused = true })
            }
            .task {
                guard store.city.id.isEmpty, apple.here == nil, let c = await StarterModel.whereabouts(store).centre else { return }
                home = CLLocation(latitude: c.latitude, longitude: c.longitude)
                apple.setRegion(center: c, span: 0.3)
            }
            .onAppear {
                if filter == nil { filter = startFilter }
                apple.setRegion(center: store.city.center, span: store.city.span)
                // Checks on a simulator: -searchAt 40.73,-73.99 searches from there, whatever cities the demo has been to.
                if let at = Launch.value("-searchAt")?.split(separator: ",").compactMap({ Double($0) }), at.count == 2 {
                    apple.setRegion(center: CLLocationCoordinate2D(latitude: at[0], longitude: at[1]), span: 0.1)
                }
                if let q = Launch.value("-q") { apple.query = q } else { focused = true }
                // Checks on a simulator: -pasteLink <link> does what Paste a link does, without the clipboard.
                if Launch.once("-pasteLink"), let l = Launch.value("-pasteLink") { open(link: l) }
            }
        }
        .sessionErrors()
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)   // it opens over the app, where the app's own cap doesn't reach
        .chosenAppearance()   // the after-log screen is dark, and closing it with the form left this one dark too
    }

    private func badge(_ p: Place) -> String? {
        store.visited(p) ? String(localized: "Been") : (store.wantToGo.contains(p) ? String(localized: "Hit list") : nil)
    }

    private var field: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").scaledFont(17, .medium, cap: 1.35)
                .foregroundStyle(focused ? Ember.ink : Ember.ink2)
                .symbolEffect(.pulse, options: .repeating, isActive: apple.loading)   // design-ok: searching
            TextField("", text: $apple.query).hint("A spot, a city, or a dish you had", empty: apple.query.isEmpty)
                .font(Typo.body).focused($focused).submitLabel(.search).autocorrectionDisabled()
            if !apple.query.isEmpty {
                Button { withAnimation(Weight.settle) { apple.query = "" } } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Ember.ink3) }
                    .accessibilityLabel("Clear search")
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 54)
        .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous).strokeBorder(focused ? Ember.ink : .clear, lineWidth: 1.5))
        .animation(Weight.fade, value: focused)
        .padding(.top, 8)
    }

    /// "Near me" is the pin at the end. Every word is written out in full: when they don't all fit (a small phone, big
    /// text, a longer language) the row wraps instead of cutting one short.
    private var filters: some View {
        HStack(alignment: .top, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                kinds(spacing: 8, inset: 14)
                kinds(spacing: 8, inset: 11)
                kinds(spacing: 4, inset: 9)
                FlowLayout(spacing: 8) { kindButtons(inset: 14) }
            }
            .padding(.vertical, 4)   // level with the pin, whose touch area is taller
            Spacer(minLength: 0)
            Button { focused = false; askedNear = true; note = nil; nearTitle = String(localized: "Near you"); apple.query = ""; apple.findNearby() } label: {
                Image(systemName: "location.fill").scaledFont(15, .semibold, cap: 1.35).foregroundStyle(Ember.link)
                    .frame(width: 40, height: 38).glass(Capsule(), shadow: false)
                    .frame(height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Near me")
        }
        .buttonStyle(.pressable)
        .lineLimit(1)
    }

    private func kinds(spacing: CGFloat, inset: CGFloat) -> some View {
        HStack(spacing: spacing) { kindButtons(inset: inset) }.fixedSize()
    }

    private func kindButtons(inset: CGFloat) -> some View {
        Group {
            Button { filter = nil } label: { Chip(text: String(localized: "All"), selected: filter == nil, inset: inset) }
            ForEach(Experience.allCases) { e in
                Button { filter = e } label: { Chip(text: e.name, selected: filter == e, inset: inset) }
            }
        }
    }

    private var indexMatches: [Place] {
        let raw = apple.query.trimmingCharacters(in: .whitespaces)
        let q = raw.lowercased()
        guard !q.isEmpty else { return [] }
        let expanded = SearchWords.expand(raw)
        let found = SearchWords.area(in: expanded)
        // Yours, then friends' spots (so "baker cook dempsey" finds the Dempsey outlet a friend saved).
        var seen = Set<String>()
        let pool = (store.places + store.friendVisits.map(\.place)).filter { seen.insert($0.id).inserted }
        let hits = pool.filter { p in
            guard filter == nil || p.experience == filter else { return false }
            if let f = found {
                let c = CLLocation(latitude: f.area.center.latitude, longitude: f.area.center.longitude)
                let inArea = CLLocation(latitude: p.lat, longitude: p.lng).distance(from: c) <= f.area.radius * 1.5
                    || (p.areaName ?? p.area).lowercased() == f.area.name.lowercased()
                return inArea && SearchWords.nameMatches(p.name, f.rest)
            }
            if let w = apple.somewhere, !w.wish, w.holds(p.coordinate), SearchWords.nameMatches(p.name, w.rest) { return true }
            let mine = store.places.contains { $0.id == p.id }
            return SearchWords.nameMatches(p.name, expanded) || p.name.lowercased().contains(q)
                || (mine && (p.cuisine.lowercased().contains(q) || p.area.lowercased().contains(q) || p.city.lowercased().contains(q)))
        }
        // A friend's copy of a spot you have (another ID, the same venue) is listed once: yours comes first.
        var out: [Place] = []
        for p in hits where !out.contains(where: { o in PlaceSearch.sameName(o.name, p.name)
            && CLLocation(latitude: o.lat, longitude: o.lng).distance(from: CLLocation(latitude: p.lat, longitude: p.lng)) < 200 }) { out.append(p) }
        return out
    }

    /// Apple's results, sorted into places you can actually get to first: near you, then the city
    /// you're browsing, then every other city Apple found (each with its outlets grouped).
    private var sections: [(title: String, groups: [OutletGroup])] {
        // A spot already under Your spots isn't listed a second time below it.
        let mine = indexMatches
        let items = apple.items.filter { i in
            (filter == nil || Place(item: i).experience == filter) && !mine.contains { Self.isSame($0, i) }
        }
        var near: [MKMapItem] = [], byCity: [String: [MKMapItem]] = [:], cityOrder: [String] = []
        // "Nala, Mall of Emirates": the one there stands on its own, first, under the mall's name.
        var there: [MKMapItem] = []
        func mall(_ i: MKMapItem) -> String? { PlaceSearch.mall(of: Place(item: i).id) }
        // When some are in the mall itself, only those: the branch down the road goes with the others.
        func isIn(_ w: PlaceSearch.Somewhere, _ i: MKMapItem) -> Bool { w.holds(i) && mall(i).map { SearchWhere.match(w.name, name: $0) > 1 } == true }
        let inside = apple.somewhere.map { w in items.contains { isIn(w, $0) } } ?? false
        for i in items {
            if let w = apple.somewhere, inside && !w.wish ? isIn(w, i) : w.holds(i) { there.append(i); continue }
            if let here = apple.here, let loc = i.placemark.location, loc.distance(from: here) < 30_000 { near.append(i); continue }
            let c = Place(item: i).city
            let key = c.isEmpty ? (i.placemark.country ?? "") : c
            if byCity[key] == nil { cityOrder.append(key) }
            byCity[key, default: []].append(i)
        }
        let browsing = store.city.id
        cityOrder.sort { a, b in
            if (a == browsing) != (b == browsing) { return a == browsing }
            if let home {
                func close(_ c: String) -> Bool { byCity[c]?.contains { ($0.placemark.location?.distance(from: home) ?? .infinity) < 60_000 } ?? false }
                if close(a) != close(b) { return close(a) }
            }
            return (byCity[a]?.count ?? 0) > (byCity[b]?.count ?? 0)
        }
        var out: [(String, [OutletGroup])] = []
        if let w = apple.somewhere, !there.isEmpty {
            let title = inside && !w.wish ? String(localized: "In \(mall(there[0]) ?? w.name)") : w.closest ? String(localized: "Closest to \(w.name)") : String(localized: "Near \(w.name)")
            // Nearest the landmark first: that's what was asked.
            let c = CLLocation(latitude: w.center.latitude, longitude: w.center.longitude)
            func off(_ i: MKMapItem) -> Double { i.placemark.location?.distance(from: c) ?? .infinity }
            there.sort { off($0) < off($1) }
            out.append((title, there.map { OutletGroup(id: "there " + Place(item: $0).id, items: [$0]) }))
        }
        if !near.isEmpty { out.append((String(localized: "Near you"), groups(near))) }
        // A city, or the country when Apple gives no city.
        for c in cityOrder { out.append((c.isEmpty ? String(localized: "Elsewhere") : String(localized: "In \(loc(locCity(c)))"), groups(byCity[c]!))) }
        return out
    }

    private var groups: [OutletGroup] { sections.flatMap(\.groups) }

    /// One of your spots that Apple found too: the same Apple ID, or the same name (give or take a branch
    /// suffix) close by. Saved spots can sit a little off Apple's pin, so "close" is 200 m.
    static func isSame(_ p: Place, _ i: MKMapItem) -> Bool {
        if let id = i.identifier?.rawValue, id == p.id { return true }
        // Two that Apple tells apart are two branches or two counters, unless they're one name on one spot.
        let apart = i.identifier != nil && PlaceSearch.fromApple(p.id)
        guard apart ? PlaceSearch.fold(p.name) == PlaceSearch.fold(i.name) : PlaceSearch.sameName(p.name, i.name) else { return false }
        let c = i.placemark.coordinate
        return CLLocation(latitude: c.latitude, longitude: c.longitude).distance(from: CLLocation(latitude: p.lat, longitude: p.lng)) < (apart ? 50 : 200)
    }

    /// Every outlet of a chain gathered under one name.
    private func groups(_ items: [MKMapItem]) -> [OutletGroup] {
        var order: [String] = [], byKey: [String: [MKMapItem]] = [:]
        // "Saddle Cafe - Grove Mall", "Saddle Al Wasl" and "Saddle" are one brand: group on the name before
        // any branch suffix, then fold "Saddle <something>" into "Saddle" when that plain name is in the results.
        func base(_ name: String) -> String {
            var n = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            for sep in [" - ", " – ", " — ", " | ", " (", " @ "] { if let r = n.range(of: sep) { n = String(n[..<r.lowerBound]) } }
            return n.trimmingCharacters(in: .whitespaces)
        }
        let keys = items.map { base($0.name ?? "") }
        let plain = Set(keys)
        // "din tai fung paragon": the branch with Paragon in its name isn't put away inside "2 spots in Singapore".
        let q = SearchWords.expand(apple.query)
        func asked(_ i: Int) -> Bool { SearchWords.nameMatches(items[i].name ?? "", q) && !SearchWords.nameMatches(keys[i], q) }
        for (i, item) in items.enumerated() {
            if asked(i) { let k = "asked \(i) " + keys[i]; order.append(k); byKey[k] = [item]; continue }
            var k = keys[i]
            if let root = plain.filter({ $0 != k && k.hasPrefix($0 + " ") && $0.count >= 3 }).min(by: { $0.count < $1.count }) { k = root }
            if byKey[k] == nil { order.append(k) }
            byKey[k, default: []].append(item)
        }
        order = order.filter { $0.hasPrefix("asked ") } + order.filter { !$0.hasPrefix("asked ") }
        return order.map { k in
            var list = byKey[k]!
            // Outlets in the area you named first, then nearest you.
            let zone = apple.zone
            func inZone(_ i: MKMapItem) -> Bool {
                guard let zone, let l = i.placemark.location else { return false }
                return l.distance(from: CLLocation(latitude: zone.center.latitude, longitude: zone.center.longitude)) <= zone.radius
            }
            if let here = apple.here {
                list.sort { CLLocation(latitude: $0.placemark.coordinate.latitude, longitude: $0.placemark.coordinate.longitude).distance(from: here)
                    < CLLocation(latitude: $1.placemark.coordinate.latitude, longitude: $1.placemark.coordinate.longitude).distance(from: here) }
            }
            if zone != nil { list = list.filter(inZone) + list.filter { !inZone($0) } }
            return OutletGroup(id: k, items: list)
        }
    }

    @ViewBuilder private func knownGroup(_ title: String, _ places: [Place]) -> some View {
        if !places.isEmpty {
            ResultGroup(title: title) {
                ForEach(Array(places.enumerated()), id: \.element.id) { i, p in
                    SpotLink(place: p, pick: pick) {
                        PlaceResultRow(place: p, here: apple.here, badge: badge(p))
                    }
                    .buttonStyle(.pressable)
                    .staggerIn(i)
                }
            }
        }
    }

    @ViewBuilder private var results: some View {
        let known = indexMatches
        let own = Set(store.places.map(\.id))
        knownGroup(String(localized: "Your spots"), known.filter { own.contains($0.id) })
        // Only a friend has been: not yours, so it doesn't sit under your heading.
        knownGroup(String(localized: "From your friends"), known.filter { !own.contains($0.id) })
        // Your own history: a dish, a note, who came, the city or a vibe. A spot already above isn't repeated here.
        let history = HistorySearch.find(apple.query, in: store, kind: filter, skipping: Set(known.map(\.id)))
        if !history.isEmpty {
            ResultGroup(title: String(localized: "Your visits")) {
                ForEach(Array(history.prefix(allVisits ? history.count : 5).enumerated()), id: \.element.id) { i, h in
                    SpotLink(place: h.visit.place, pick: pick) { HistoryHitRow(hit: h) }
                        .buttonStyle(.pressable)
                        .simultaneousGesture(TapGesture().onEnded { remember(apple.query) })
                        .staggerIn(i)
                }
                if history.count > 5 && !allVisits {
                    Button { withAnimation(Weight.fade) { allVisits = true } } label: {
                        Text("Show all \(history.count)").font(Typo.secondary.weight(.semibold)).foregroundStyle(Ember.link)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.pressable)
                }
            }
            .transition(.opacity)
        }
        let sections = self.sections
        let groups = sections.flatMap(\.groups)
        if apple.loading && groups.isEmpty {
            SearchingPulse(city: store.city.id.isEmpty ? nil : locCity(store.city.name))
        } else if !groups.isEmpty {
          ForEach(sections, id: \.title) { section in
            ResultGroup(title: section.title) {
                ForEach(Array(section.groups.enumerated()), id: \.element.id) { i, g in
                    if g.items.count == 1 {
                        SpotLink(place: Place(item: g.items[0]), pick: pick) {
                            PlaceResultRow(item: g.items[0], here: apple.here, badge: badge(Place(item: g.items[0])),
                                           landmark: g.id.hasPrefix("there ") && apple.somewhere?.wish == true ? apple.somewhere : nil)
                        }
                        .buttonStyle(.pressable)
                        .simultaneousGesture(TapGesture().onEnded { remember(apple.query) })
                        .staggerIn(i)
                    } else {
                        OutletGroupRow(group: g, here: apple.here, open: expanded.contains(g.id)) {
                            withAnimation(Weight.settle) {
                                if expanded.contains(g.id) { expanded.remove(g.id) } else { expanded.insert(g.id) }
                            }
                        }
                        .staggerIn(i)
                        if expanded.contains(g.id) {
                            ForEach(Array(g.items.enumerated()), id: \.element) { j, item in
                                SpotLink(place: Place(item: item), pick: pick) {
                                    PlaceResultRow(item: item, here: apple.here, badge: badge(Place(item: item)), outlet: true)
                                }
                                .buttonStyle(.pressable)
                                .simultaneousGesture(TapGesture().onEnded { remember(apple.query) })
                                .transition(.opacity)
                                .staggerIn(j, step: 0.03)
                            }
                        }
                    }
                }
            }
          }
            if !namesCity, apple.somewhere == nil {
                Text("Somewhere else? Add the city: \u{201C}\(apple.query) \(store.city.name == "London" ? "Paris" : "London")\u{201D}.")
                    .font(Typo.caption).foregroundStyle(Ember.ink2)
            }
        } else if !apple.loading && apple.query.count >= 2 && apple.completions.isEmpty && known.isEmpty && history.isEmpty && apple.items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                if !Connectivity.shared.online || apple.unheard {
                    // Offline, Apple Maps can't search: don't pretend the place doesn't exist.
                    Text("You're offline").typo(.section)
                    Text("Until you're back, only your own spots show here.").font(Typo.secondary).foregroundStyle(Ember.ink2)
                } else {
                    Text("We couldn't find a place with that name.").typo(.section)
                    Text("Try the name plus the city, like \u{201C}\(apple.query) Dubai\u{201D}.").font(Typo.secondary).foregroundStyle(Ember.ink2)
                }
            }
            .padding(.top, 8)
            .transition(.opacity)
            if Connectivity.shared.online, !apple.unheard { HStack(spacing: 12) { linkAndPhoto }.fixedSize(horizontal: false, vertical: true).padding(.top, 8).transition(.opacity) }
        }
        // A filter shouldn't make a spot vanish: "Dishoom" with Coffee on still finds it, just flagged as not a café.
        if let filter, !apple.loading {
            let q = apple.query.lowercased().trimmingCharacters(in: .whitespaces)
            let hidden = apple.items.filter { Place(item: $0).experience != filter }
            let strong = hidden.filter { ($0.name ?? "").lowercased().contains(q) || SearchWords.nameMatches($0.name ?? "", q) }
            let show = groups.isEmpty ? hidden : strong
            let mine = store.places.filter { $0.experience != filter && ($0.name.lowercased().contains(q) || SearchWords.nameMatches($0.name, q)) }
            if !show.isEmpty || !mine.isEmpty {
                ResultGroup(title: filter.notThese) {
                    ForEach(mine) { p in
                        SpotLink(place: p, pick: pick) {
                            PlaceResultRow(place: p, here: apple.here, badge: badge(p))
                        }
                        .buttonStyle(.pressable)
                    }
                    ForEach(Array(show.prefix(5).enumerated()), id: \.element) { i, item in
                        SpotLink(place: Place(item: item), pick: pick) {
                            PlaceResultRow(item: item, here: apple.here, badge: nil)
                        }
                        .buttonStyle(.pressable)
                        .staggerIn(i)
                    }
                }
            }
        }
        let others = apple.completions.filter { c in
            !groups.contains { $0.id == c.title.lowercased() } && !known.contains { $0.name.caseInsensitiveCompare(c.title) == .orderedSame }
                && !apple.items.contains { ($0.name ?? "").caseInsensitiveCompare(c.title) == .orderedSame }
                && !store.places.contains { $0.name.caseInsensitiveCompare(c.title) == .orderedSame }
        }
        // Also when there are results but none is called that: the place meant is often among Apple's suggestions.
        let named = apple.somewhere != nil || apple.items.contains { SearchWords.nameMatches($0.name ?? "", SearchWords.expand(apple.query)) }
        if !others.isEmpty && !apple.loading && (apple.items.count < 3 || !named) {
            ResultGroup(title: String(localized: "Did you mean")) {
                ForEach(Array(others.prefix(6).enumerated()), id: \.element) { i, c in
                    Button {
                        Task {
                            remember(c.title)
                            if let item = await apple.resolve(c) { go(Place(item: item)) }
                        }
                    } label: { ResultRow(experience: .restaurant, title: c.title, subtitle: c.subtitle, badge: nil, neutral: true) }
                    .buttonStyle(.pressable)
                    .staggerIn(i)
                }
            }
        }
        // Always there once a search is done, or takes too long: whatever the maps are missing can still be logged.
        if !apple.loading || apple.slow, apple.query.trimmingCharacters(in: .whitespaces).count >= 2 {
            ResultGroup(title: String(localized: "Can't find it?")) {
                Button {
                    focused = false
                    adding = PlaceToAdd(name: nameTyped, near: store.city.id.isEmpty ? home?.coordinate : nil)
                } label: { AddPlaceRow() }
                    .buttonStyle(.pressable)
            }
        }
    }

    /// "Nala" out of "Nala, Mall of Emirates".
    private var nameTyped: String {
        if let w = apple.somewhere, !w.wish { return w.rest }
        let q = apple.query.trimmingCharacters(in: .whitespaces)
        return q.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) }.flatMap { $0.count >= 2 ? $0 : nil } ?? q
    }

    /// "Zuma Dubai" says where already.
    private var namesCity: Bool {
        #if APPCLIP
        false
        #else
        !TripCities.find(in: apple.query).isEmpty
        #endif
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 24) {
            waysIn
            if !recent.isEmpty {
                VStack(alignment: .leading, spacing: Theme.inside) {
                    HStack {
                        Text("Recent searches").typo(.group)
                        Spacer()
                        Button("Clear") { withAnimation { recentRaw = "" } }.font(Typo.secondary).foregroundStyle(Ember.ink2)
                    }
                    FlowLayout(spacing: 8) {
                        ForEach(recent, id: \.self) { r in
                            Button { apple.query = r } label: {
                                Label(r, systemImage: "arrow.counterclockwise")
                                    .scaledFont(15, .medium)
                                    .padding(.horizontal, 16).padding(.vertical, 8)
                                    .glass(Capsule(), shadow: false)
                            }
                            .buttonStyle(.pressable)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var linkAndPhoto: some View {
        Button(action: pasteLink) { WayTile(icon: "link", title: String(localized: "Paste a link"), sub: String(localized: "Maps, Google")) }.staggerIn(1)
        PhotosPicker(selection: $photoItem, matching: .images) { WayTile(icon: "photo.on.rectangle", title: String(localized: "From a photo"), sub: String(localized: "We'll find it")) }.staggerIn(2)
    }

    /// Surprise me is the big one; a link or a photo are the quieter ways in. (Bookings come in from your calendar on their own.)
    private var waysIn: some View {
        VStack(spacing: 12) {
            if pick == nil, Switches.pickForMe.isOn { Button {
                note = nil; focused = false
                // The reveal fades in over this screen: no slide.
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { surprise = true }
            } label: {
                HStack(spacing: 16) {
                    Image(systemName: "dice.fill").scaledFont(20, .semibold, cap: 1.35)
                        .foregroundStyle(Ember.ember)
                        .frame(width: 46, height: 46).background(.white, in: Circle())
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Pick for me").typo(.group).foregroundStyle(.white)
                        Text("A recommended place near you").font(Typo.secondary).foregroundStyle(.white.opacity(0.85))
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.right").scaledFont(17, .bold, cap: 1.35).foregroundStyle(.white)
                }
                .padding(16)
                .emberFill(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
            }
            .staggerIn(0) }
            HStack(spacing: 12) {
                linkAndPhoto
                #if !APPCLIP
                if CameraLog.supported {
                    Button { note = nil; focused = false; scanning = true } label: { WayTile(icon: "camera.viewfinder", title: String(localized: "Camera"), sub: String(localized: "Read the sign")) }
                        .staggerIn(3)
                        .accessibilityHint("Point the camera at a shopfront or menu to find the spot and log it")
                }
                #endif
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(.pressable)
    }

    // MARK: Ways in

    private func pasteLink() {
        note = nil
        let board = UIPasteboard.general
        guard let text = (board.string ?? board.url?.absoluteString)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            note = String(localized: "Copy a link first, then tap Paste a link."); return
        }
        open(link: text)
    }

    private func open(link text: String) {
        guard !readingLink else { return }
        focused = false
        readingLink = true
        Task {
            defer { readingLink = false }
            let found = await MapsLink.read(text)
            if let item = await apple.spot(found) {
                go(Place(item: item))
            } else if let name = found.name, !found.isAddress || found.coord == nil {
                apple.query = [name, found.city].compactMap { $0 }.joined(separator: " ")
            } else if let coord = found.coord {
                nearTitle = String(localized: "Around that link"); await apple.nearby(coord)
                // A pin with nothing to eat or drink around it: say so instead of showing an empty page.
                if apple.nearbyItems.isEmpty { note = String(localized: "Couldn't read a place from that link. Type the name instead.") }
            } else {
                note = String(localized: "Couldn't read a place from that link. Type the name instead.")
            }
        }
    }

    private func fromPhoto(_ item: PhotosPickerItem) async {
        note = nil
        photoItem = nil
        // Read the photo's location off the main thread: a big HEIC can take a beat to open.
        let gps: [String: Any]? = await {
            guard let data = try? await item.loadTransferable(type: Data.self) else { return nil }
            return await Task.detached {
                guard let src = CGImageSourceCreateWithData(data as CFData, nil),
                      let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
                      let g = props[kCGImagePropertyGPSDictionary] as? [CFString: Any] else { return nil }
                return Dictionary(uniqueKeysWithValues: g.map { ($0.key as String, $0.value) })
            }.value
        }()
        guard let gps, var lat = gps[kCGImagePropertyGPSLatitude as String] as? Double, var lng = gps[kCGImagePropertyGPSLongitude as String] as? Double else {
            note = String(localized: "That photo has no location saved. Try another, or search by name.")
            return
        }
        if (gps[kCGImagePropertyGPSLatitudeRef as String] as? String) == "S" { lat = -lat }
        if (gps[kCGImagePropertyGPSLongitudeRef as String] as? String) == "W" { lng = -lng }
        nearTitle = String(localized: "Where that photo was taken")
        await apple.nearby(CLLocationCoordinate2D(latitude: lat, longitude: lng))
        if apple.nearbyItems.isEmpty { note = String(localized: "Nothing to eat or drink right where that was taken.") }
    }
}

/// A place in the results: opens its page, or hands it back when the search was opened to pick one.
private struct SpotLink<Label: View>: View {
    let place: Place
    let pick: ((Place) -> Void)?
    @ViewBuilder var label: Label
    var body: some View {
        if let pick { Button { pick(place) } label: { label } } else { ZoomLink(value: Route.place(place)) { label } }
    }
}

extension Place {
    private static let notAName: Set<String> = ["sector", "zone", "block", "district", "area", "ward", "phase", "plot", "community",
                                                "unnamed", "section", "subdistrict", "street", "st", "road", "rd", "lane", "ln",
                                                "avenue", "ave", "way", "drive", "dr", "no", "number",
                                                // Rome's "II Municipio", Naples' "Municipalità 1" and Buenos Aires' "Comuna 14".
                                                "municipio", "municipalità", "municipalita", "circoscrizione", "comuna", "ii", "iii", "iv", "vi", "vii", "viii", "ix", "xi", "xii", "xiii", "xiv", "xv"]

    /// A neighbourhood name people would actually say, or nil. Apple's map data sometimes calls a district
    /// "Sector", "Zone 3" or just "15", and Dubai splits one area into "Al Barsha 1", "Al Barsha 2".
    /// India is the exception: "Sector 29" is a real place there (Gurugram, Noida, Chandigarh).
    private static let countries: Set<String> = {
        let english = Locale(identifier: "en_US")
        return Set(Locale.Region.isoRegions.filter { $0.identifier.count == 2 }.compactMap { english.localizedString(forRegionCode: $0.identifier)?.lowercased() })
    }()
    static func cleanArea(_ raw: String?, country: String = "", at spot: CLLocationCoordinate2D? = nil) -> String? {
        guard let s = raw.map({ Precinct.plain($0, country: country).trimmingCharacters(in: .whitespacesAndNewlines) }), !s.isEmpty else { return nil }
        if let spot, Precinct.tooWide(s, at: spot) { return nil }
        // An island off Dubai shaped like Australia is called that on the map: "Australia, Dubai" only puzzles people.
        if countries.contains(s.lowercased()) { return nil }
        // Indonesia's regencies are as wide as a county.
        if country.uppercased() == "ID", s.hasPrefix("Kabupaten ") { return nil }
        if country.uppercased() == "ID", s.hasPrefix("Kecamatan ") { return cleanArea(String(s.dropFirst(10)), country: country, at: spot) }
        let words = s.split(whereSeparator: \.isWhitespace).map(String.init)
        func isName(_ w: String) -> Bool {
            let l = w.lowercased().trimmingCharacters(in: .punctuationCharacters)
            return l.count >= 2 && !l.contains(where: \.isNumber) && !notAName.contains(l)
        }
        if country.uppercased() == "IN", words.count == 2, ["sector", "phase", "block"].contains(words[0].lowercased()),
           words[1].first?.isNumber == true { return s }
        // Budapest's are said by their number: "District VII".
        if country.uppercased() == "HU", words.count == 2, words[0] == "District" { return s }
        guard words.contains(where: isName) else { return nil }
        // "Al Barsha 1" is Al Barsha; "DLF Phase 2" stays as it is.
        if words.count >= 2, let last = words.last, last.allSatisfy(\.isNumber), isName(words[words.count - 2]) {
            return words.dropLast().joined(separator: " ")
        }
        return s
    }

    /// The best neighbourhood for a spot on the map: its district, then a named area it sits in, then its street.
    /// Empty when Apple has nothing better than a number.
    static func area(from pm: CLPlacemark, name: String? = nil) -> String {
        // A precinct people know ("Dempsey") beats the district Apple files it under ("Tanglin").
        if let c = pm.location?.coordinate, let p = Precinct.name(at: c, street: pm.thoroughfare) { return p }
        let country = pm.isoCountryCode ?? ""
        let skip = Set([pm.locality, name].compactMap { $0?.lowercased() })
        if let t = town(pm) { return t }
        // The spot's city says "Fitzroy" by itself. A street or a ward for an area would only hide that.
        if Precinct.isSuburb(pm.locality, country: country) { return "" }
        let options: [String?] = [pm.subLocality] + (pm.areasOfInterest ?? []).map { Optional($0) } + [pm.thoroughfare, pm.subAdministrativeArea]
        for o in options {
            if let a = cleanArea(o, country: country, at: pm.location?.coordinate), !skip.contains(a.lowercased()) { return a }
        }
        return ""
    }

    /// Hong Kong's towns are what Apple has as the city ("Wan Chai"), and the city is Hong Kong itself.
    static func town(_ pm: CLPlacemark) -> String? {
        let c = pm.location?.coordinate, country = pm.isoCountryCode ?? ""
        guard let state = cityState(country: country, lat: c?.latitude ?? 0, lng: c?.longitude ?? 0), (pm.subLocality ?? "").isEmpty,
              let t = cleanArea(pm.locality, country: country, at: c), !t.lowercased().hasPrefix(state.lowercased()), !unreadable(t) else { return nil }
        return t
    }

    /// This spot's neighbourhood, tidied (also fixes names saved before the rules above).
    var areaName: String? { Precinct.name(at: coordinate, street: nil) ?? Place.cleanArea(area, country: country, at: coordinate) }

    /// A place found on Apple Maps that isn't in our index yet.
    init(item: MKMapItem) {
        let exp = KindHints.experience(name: item.name ?? "", category: item.pointOfInterestCategory)
        let c = item.placemark.coordinate
        let pm = item.placemark
        self.init(id: item.identifier?.rawValue ?? "\(item.name ?? "place")@\(String(format: "%.4f,%.4f", c.latitude, c.longitude))",
                  name: item.name ?? "Place",
                  experience: exp, cuisine: exp.single, area: Place.area(from: pm, name: item.name),
                  lat: c.latitude, lng: c.longitude,
                  // A city-state's spots belong to the country: Apple often gives Singapore spots no city at all,
                  // which kept Cé La Vi off Singapore's Home.
                  city: Place.cityState(country: pm.isoCountryCode ?? "", lat: c.latitude, lng: c.longitude)
                      ?? pm.locality ?? pm.subAdministrativeArea ?? pm.administrativeArea ?? "",
                  country: pm.isoCountryCode ?? "")
        // "Hello, 渋谷区." on an English phone: "Tokyo" until PlacePage has asked for the names it can read.
        if Place.unreadable(area) { area = "" }
        if Place.unreadable(city) {
            #if APPCLIP
            city = ""
            #else
            city = [pm.locality, pm.subAdministrativeArea, pm.administrativeArea].compactMap { $0.flatMap(AskDiary.english) }.first ?? ""
            #endif
        }
    }

    /// Letters a phone set to English, Polish and so on doesn't use. Phones set to Japanese, Korean, Arabic… read them as they are.
    static func unreadable(_ s: String) -> Bool {
        Locale.current.language.script == .latin && s.unicodeScalars.contains { $0.properties.isAlphabetic && $0.value >= 0x370 && !(0x1E00...0x1EFF).contains($0.value) }
    }
}

struct ResultGroup<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.inside) {
            Text(title).typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { content }
                .padding(.bottom, -1)   // design-ok: hides a line
                .clipShape(Corner.shape(Corner.card))
                .emberSurface(Corner.shape(Corner.card))
        }
    }
}

struct AddPlaceRow: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "mappin.and.ellipse").scaledFont(15, .semibold, cap: 1.35).foregroundStyle(Ember.ink)
                .frame(width: 38, height: 38).quiet(Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text("Add a spot").font(Typo.headline).foregroundStyle(.primary)
                Text("Put it on the map yourself.").font(Typo.secondary).foregroundStyle(Ember.ink2)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

struct ResultRow: View {
    let experience: Experience
    let title: String, subtitle: String
    let badge: String?
    var neutral = false
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Group {
                    if neutral {
                        Image(systemName: "magnifyingglass").scaledFont(15, .semibold, cap: 1.35).foregroundStyle(Color.secondary)
                    } else {
                        experience.glyph(color: Ember.ink).frame(width: 18, height: 18)
                    }
                }
                .frame(width: 38, height: 38)
                .quiet(Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(Typo.headline).foregroundStyle(.primary).lineLimit(3)
                    Text(subtitle).font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if let badge { BadgePill(text: badge) }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Hairline().padding(.leading, 16)
        }
        .contentShape(Rectangle())
    }
}

/// "Been", "Hit list": a quiet word at the end of a row.
struct BadgePill: View {
    let text: String
    var body: some View { Text(text).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1).fixedSize() }
}

/// Every outlet of one name, e.g. five Saddles across Dubai.
struct OutletGroup: Identifiable {
    let id: String
    let items: [MKMapItem]
    var name: String {
        let n = items.first?.name ?? ""
        for sep in [" - ", " – ", " — ", " | ", " (", " @ "] { if let r = n.range(of: sep) { return String(n[..<r.lowerBound]) } }
        return items.count > 1 ? (items.map { $0.name ?? "" }.min { $0.count < $1.count } ?? n) : n
    }
    var cities: String {
        var seen = Set<String>(), out: [String] = []
        for i in items { if let c = i.placemark.locality ?? i.placemark.administrativeArea, seen.insert(c).inserted { out.append(c) } }
        return out.prefix(3).joined(separator: ", ")
    }
}

/// A search result with a real picture: Apple's street view where it exists, a map where it doesn't.
struct PlaceResultRow: View {
    let place: Place
    var item: MKMapItem? = nil
    var here: CLLocation? = nil
    var badge: String? = nil
    var outlet = false
    /// The landmark the search named: its distance counts then, not yours.
    var landmark: PlaceSearch.Somewhere? = nil
    /// Found a moment after the row: it's here so that SwiftUI draws the row again.
    private let mall: String?

    init(item: MKMapItem, here: CLLocation?, badge: String?, outlet: Bool = false, landmark: PlaceSearch.Somewhere? = nil) {
        self.landmark = landmark
        self.place = Place(item: item); self.item = item; self.here = here; self.badge = badge; self.outlet = outlet
        mall = PlaceSearch.mall(of: place.id)
    }
    init(place: Place, here: CLLocation?, badge: String?) {
        self.place = place; self.here = here; self.badge = badge
        mall = PlaceSearch.mall(of: place.id)
    }

    private var line: String {
        let pm = item?.placemark
        let street = [pm?.subThoroughfare, pm?.thoroughfare].compactMap { $0 }.joined(separator: " ")
        // The area people say ("Dempsey", not Apple's "Tanglin"), then the street so the right outlet is clear.
        let area = (pm.flatMap { Precinct.name(at: $0.coordinate, street: $0.thoroughfare) }) ?? place.areaName ?? place.area
        // Nobody knows a mall by its street number.
        if let mall { return area.isEmpty || mall.localizedCaseInsensitiveContains(area) ? mall : "\(mall), \(area)" }
        let bits = street.isEmpty ? [area.isEmpty ? nil : area, place.city] : [area.isEmpty ? place.city : area, street]
        var seen = Set<String>()
        return bits.compactMap { $0 }.filter { !$0.isEmpty && seen.insert($0).inserted }.joined(separator: ", ")
    }

    private var distance: String? {
        let me = CLLocation(latitude: place.lat, longitude: place.lng)
        if let l = landmark { return String(localized: "\(Self.metres(me.distance(from: CLLocation(latitude: l.center.latitude, longitude: l.center.longitude)))) from \(l.name)") }
        return here.map { Self.metres(me.distance(from: $0)) }
    }
    private static func metres(_ m: Double) -> String {
        // Straight-line distance from where you are, to the nearest 10 m (no road-style rounding that makes
        // a whole street read "30 m").
        if m < 995 { return String(localized: "\(max(10, Int((m / 10).rounded()) * 10)) m") }
        return String(localized: "\((m / 1000).formatted(.number.precision(.fractionLength(1)).grouping(.never))) km")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                PlaceThumb(place: place, item: item, size: CGSize(width: 120, height: 120), corner: 12, badge: true)
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text(place.name).font(Typo.headline).foregroundStyle(.primary).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Text(line.ifEmpty(loc(place.experience.single))).font(Typo.secondary).foregroundStyle(Ember.ink2).lineLimit(2)
                    if let distance { Text(distance).font(Typo.caption.weight(.medium)).foregroundStyle(Ember.ink2) }
                }
                Spacer(minLength: 0)
                if let badge { BadgePill(text: badge) }
            }
            .padding(.leading, outlet ? 24 : 16).padding(.trailing, 16).padding(.vertical, 12)
            Hairline().padding(.leading, outlet ? 96 : 88)   // design-ok: where the words start
        }
        .contentShape(Rectangle())
    }
}

struct OutletGroupRow: View {
    let group: OutletGroup
    var here: CLLocation?
    var open: Bool
    var onTap: () -> Void
    /// "4 spots in Singapore".
    private var where_: String {
        group.cities.isEmpty ? String(localized: "\(group.items.count) spots") : String(localized: "\(group.items.count) spots in \(group.cities)")
    }
    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 0) {
                HStack(spacing: 16) {
                    PlaceThumb(place: Place(item: group.items[0]), item: group.items[0], size: CGSize(width: 120, height: 120), corner: 12)
                        .frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(group.name).font(Typo.headline).foregroundStyle(.primary)
                        Text(where_).font(Typo.secondary).foregroundStyle(Ember.ink2)
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").scaledFont(14, .semibold, cap: 1.35).foregroundStyle(Ember.ink2)
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                Hairline().padding(.leading, 88)   // design-ok: where the words start
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
    }
}

/// The searching state: rings that breathe in and out while Apple Maps looks.
struct SearchingPulse: View {
    @Environment(\.accessibilityReduceMotion) private var still
    let city: String?
    @State private var breathe = false
    private var lines: [String] {
        [String(localized: "Looking for places nearby…"), city.map { String(localized: "Looking for places in \($0)…") } ?? String(localized: "Looking for places…"), String(localized: "Looking for places…"), String(localized: "Reading the menus…")]
    }
    var body: some View {
        VStack(spacing: 16) {
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .strokeBorder(Ember.ember.opacity(0.32 - Double(i) * 0.09), lineWidth: 2)
                        .frame(width: 64 + CGFloat(i) * 38, height: 64 + CGFloat(i) * 38)
                        .scaleEffect(breathe ? 1.1 : 0.86)
                        .animation(.easeInOut(duration: 1.3).repeatForever().delay(Double(i) * 0.16), value: breathe)   // design-ok: searching
                }
                EmberFill(shape: Circle()).frame(width: 56, height: 56)
                    .overlay(Image(systemName: "magnifyingglass").scaledFont(22, .semibold, cap: 1.35).foregroundStyle(.white))
                    .scaleEffect(breathe ? 1.05 : 0.95)
                    .animation(.easeInOut(duration: 1.3).repeatForever(), value: breathe)   // design-ok: searching
            }
            .frame(height: 150)
            TimelineView(.periodic(from: .now, by: 1.5)) { t in
                let i = Int(t.date.timeIntervalSinceReferenceDate / 1.5) % lines.count
                Text(lines[i]).font(Typo.secondary.weight(.medium)).foregroundStyle(Ember.ink2)
                    .id(i).transition(still ? .opacity : .push(from: .bottom))
                    .animation(Weight.settle, value: i)
            }
            .frame(height: 22)
            .clipped()
            VStack(spacing: 12) {
                ForEach(0..<3, id: \.self) { i in
                    HStack(spacing: 16) {
                        Shimmer().frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
                        VStack(alignment: .leading, spacing: 8) {
                            Shimmer().frame(width: 150 - CGFloat(i) * 20, height: 12).clipShape(Capsule())
                            Shimmer().frame(width: 100, height: 10).clipShape(Capsule())
                        }
                        Spacer()
                    }
                    .opacity(1 - Double(i) * 0.25)
                }
            }
            .padding(16)
            .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
        .frame(maxWidth: .infinity)
        .onAppear { breathe = !still }
        .transition(.opacity)
    }
}

struct WayTile: View {
    let icon: String, title: String, sub: String
    var hero = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: icon).scaledFont(16, .semibold, cap: 1.35)
                .foregroundStyle(hero ? Ember.yes : Ember.ink)
                .frame(width: 34, height: 34)
                .background { if hero { Circle().fill(.white) } else { Circle().fill(Ember.wash) } }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(.subheadline, weight: .semibold)).foregroundStyle(hero ? .white : Theme.ink)
                Text(sub).font(Typo.secondary).foregroundStyle(hero ? .white.opacity(0.85) : .secondary)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)   // tiles side by side end level
        .background { if hero { EmberFill(shape: RoundedRectangle(cornerRadius: Corner.card, style: .continuous)) } else { RoundedRectangle(cornerRadius: Corner.card, style: .continuous).fill(Ember.solidGlass) } }
    }
}
