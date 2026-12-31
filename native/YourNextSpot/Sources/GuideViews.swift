import SwiftUI
import MapKit

#if !APPCLIP
// MARK: - Your guide, as it's read: a map, then every place with what to order. The preview and a friend's guide are
// the same screen, so what you see before sharing is what they get.

struct GuideShown {
    var title: String
    var city: String
    var intro: String?
    var places: [GuidePlace]
    /// Photos by place, off the web page or off this phone.
    var remote: [String: URL] = [:]
    var local: [String: String] = [:]
}

extension GuidePlace {
    var experience: Experience { Experience(rawValue: kind) ?? .restaurant }
    var coordinate: CLLocationCoordinate2D? { lat.flatMap { a in lng.map { .init(latitude: a, longitude: $0) } } }
    /// "Italian, Soho"
    var whereLine: String { [cuisine.map(loc), area].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ").ifEmpty(loc(experience.single)) }
    var getLine: String? { order.map { String(localized: "Order: \($0)") } }
    func place(city: String, country: String?) -> Place {
        Place(id: key, name: name, experience: experience, cuisine: cuisine ?? experience.single, area: area ?? "", lat: lat ?? 0, lng: lng ?? 0, city: city, country: country ?? "")
    }
}

/// The city behind the title, framed on its places.
struct GuideMap: View {
    let places: [GuidePlace]
    var body: some View {
        let pins = places.filter { $0.coordinate != nil }, all = pins.compactMap(\.coordinate)
        let framed = GuideLayout.framed(all.map { ($0.latitude, $0.longitude) }).map { all[$0] }
        Map(initialPosition: .region(Self.region(framed)), interactionModes: []) {
            ForEach(pins) { p in Annotation(p.name, coordinate: p.coordinate!, anchor: .bottom) { StandingPin(face: .been(p.experience)) }.annotationTitles(.hidden) }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .accessibilityLabel("Map of \(pins.count) places")
    }
    /// Everything in view with room round the edge, never closer than a few streets.
    static func region(_ c: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        let la = c.map(\.latitude), lo = c.map(\.longitude)
        let a = la.min() ?? 0, b = la.max() ?? 0, x = lo.min() ?? 0, y = lo.max() ?? 0
        return .init(center: .init(latitude: (a + b) / 2, longitude: (x + y) / 2),
                     span: .init(latitudeDelta: max(0.012, (b - a) * 1.35), longitudeDelta: max(0.012, (y - x) * 1.35)))
    }
}

/// What can be done to a place while the guide is being made.
struct GuideEditing { let open: (GuidePlace) -> Void, move: (String, String) -> Void, nudge: (GuidePlace, Int) -> Void }

/// A guide: its city on a map, whose it is, then the places as pictures. The first three lead.
/// The person making it works on this same page: `edit` puts a pencil on every place, `head` adds what only they see.
struct GuidePage<Head: View, Foot: View>: View {
    let shown: GuideShown
    var edit: GuideEditing? = nil
    @ViewBuilder var head: Head
    @ViewBuilder var foot: Foot
    /// The title has gone under the bar.
    @State private var past = false
    @State private var over: String?
    @Environment(\.dynamicTypeSize) private var typeSize
    private static var map: CGFloat { 340 }
    private static var lap: CGFloat { 32 }

    var body: some View {
        let mapped = shown.places.contains { $0.coordinate != nil }
        let top = Array(shown.places.prefix(GuideLayout.first)), rest = Array(shown.places.dropFirst(GuideLayout.first))
        ScrollView {
            VStack(spacing: 0) {
                // Apple's name sits at the foot of the map, so the map keeps that much clear of the page laid over it.
                if mapped { GuideMap(places: shown.places).safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: Self.lap + 4) }
                    .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 96) }.frame(height: Self.map) }
                else { Color.clear.frame(height: 116) }
                VStack(alignment: .leading, spacing: 32) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(shown.title).typo(.hero).foregroundStyle(Ember.ink)
                            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                        if edit == nil {
                            Text(shown.intro.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "\(shown.places.count) places, with what to order"))
                                .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                        }
                        head
                    }
                    if !top.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            if !rest.isEmpty || edit != nil {
                                VStack(alignment: .leading, spacing: 4) {
                                    if !rest.isEmpty { EmberTitle(title: String(localized: "Top three")) }
                                    if edit != nil, shown.places.count > 1 { Text("Hold a place to move it. The first three are shown larger.").font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
                                }
                            }
                            ForEach(top) { p in entry(p) { wide(p) } }
                        }
                    }
                    if !rest.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            EmberTitle(title: String(localized: "More places"))
                            LazyVStack(spacing: 12) {
                                ForEach(Array(GuideLayout.rows(rest).enumerated()), id: \.offset) { _, r in
                                    switch r {
                                    case .wide(let p): entry(p) { wide(p, small: true) }
                                    case .pair(let a, let b):
                                        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                                        layout { entry(a) { SmallTile(place: a, given: given(a), city: shown.city) }; entry(b) { SmallTile(place: b, given: given(b), city: shown.city) } }
                                            .fixedSize(horizontal: false, vertical: true)   // two side by side are the same height
                                    }
                                }
                            }
                        }
                    }
                    foot
                }
                .padding(.horizontal, Theme.margin).padding(.top, 24).padding(.bottom, 32)
                .readableColumn()
                .frame(maxWidth: .infinity)
                .background(Theme.ground, in: UnevenRoundedRectangle(topLeadingRadius: mapped ? Self.lap : 0, topTrailingRadius: mapped ? Self.lap : 0, style: .continuous))
                .padding(.top, mapped ? -Self.lap : 0)
            }
            .frame(maxWidth: .infinity)
        }
        .ignoresSafeArea(edges: .top)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > Self.map - 120 } action: { _, new in withAnimation(Weight.fade) { past = new } }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.ground)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.ground, for: .navigationBar).toolbarBackground(past ? .visible : .hidden, for: .navigationBar)
        .solidTopEdge(past)
        .accessibilityIdentifier("guide.page")
    }

    private func given(_ p: GuidePlace) -> TilePhoto { .init(local: shown.local[p.key], remote: shown.remote[p.key]) }

    private func wide(_ p: GuidePlace, small: Bool = false) -> some View {
        SpotTile(place: p.place(city: shown.city, country: nil), line: p.whereLine, strong: p.getLine, quote: p.note, height: small ? 208 : 252, step: small ? .title : .large, given: given(p)) {
            if let r = Rating(rawValue: p.verdict) {
                VerdictPill(rating: r, more: p.vibe.map { loc($0).localizedLowercase })
            }
        }
    }

    /// One place on the page. Being made, it opens what's said about it, and can be held and dropped somewhere else.
    @ViewBuilder private func entry(_ p: GuidePlace, @ViewBuilder tile: () -> some View) -> some View {
        if let edit {
            let i = shown.places.firstIndex(of: p) ?? 0
            Button { edit.open(p) } label: {
                tile().overlay(alignment: .topTrailing) {
                    Image(systemName: "pencil").scaledFont(17, .semibold, cap: 1.2).foregroundStyle(Theme.inkOnLight)
                        .frame(width: 36, height: 36).background(Ember.paper, in: Circle()).padding(12).accessibilityHidden(true)
                }
                .opacity(over == p.key ? 0.6 : 1)
            }
            .buttonStyle(HeavyPressStyle(shrink: false))
            .draggable(p.key)
            .dropDestination(for: String.self) { keys, _ in
                guard let k = keys.first, k != p.key else { return false }
                edit.move(k, p.key); return true
            } isTargeted: { on in withAnimation(Weight.fade) { over = on ? p.key : over == p.key ? nil : over } }
            .accessibilityHint("Change what it says")
            .accessibilityActions {
                if i > 0 { Button("Move up") { edit.nudge(p, -1) } }
                if i < shown.places.count - 1 { Button("Move down") { edit.nudge(p, 1) } }
            }
        } else { tile() }
    }
}

extension GuidePage where Head == EmptyView, Foot == EmptyView {
    init(shown: GuideShown) { self.init(shown: shown) { EmptyView() } foot: { EmptyView() } }
}

/// Half as wide: its photo or its street, with its name, what to get and the verdict.
private struct SmallTile: View {
    let place: GuidePlace
    let given: TilePhoto
    let city: String
    @State private var photo: UIImage?
    /// The same on every one, so that two side by side line up. The colour under it takes the words.
    private static var map: CGFloat { 96 }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
        Color.clear.frame(height: Self.map)
        VStack(alignment: .leading, spacing: 4) {
            FullName(place.name, step: .section)
            Text(place.whereLine).font(.system(.subheadline)).opacity(0.88).fixedSize(horizontal: false, vertical: true)
            if let g = place.getLine { Text(g).font(.system(.subheadline, weight: .semibold)).fixedSize(horizontal: false, vertical: true) }
            Spacer(minLength: 0)   // the verdicts of two side by side are on one line
            if let r = Rating(rawValue: place.verdict) {
                HStack(spacing: 8) { RatingMark(rating: r, size: 26); Text(r.short).font(.system(.subheadline, weight: .semibold)) }.padding(.top, 8)
            }
        }
        .foregroundStyle(Ember.paper).multilineTextAlignment(.leading)
        .padding(16)
        }
        .frame(maxWidth: .infinity, minHeight: 208, maxHeight: .infinity, alignment: .topLeading)
        .background {
            GeometryReader { g in
                if let photo {
                    Color.clear.overlay(Image(uiImage: photo).resizable().scaledToFill()).overlay { PhotoShade(from: Self.map / max(1, g.size.height)) }
                } else if place.coordinate != nil, g.size.width >= 160 {   // narrower, Apple leaves its name off
                    VStack(spacing: 0) {
                        StreetMap(place: place.place(city: city, country: nil)).frame(height: Self.map)
                        KindLight(kind: place.experience)
                    }
                } else { KindLight(kind: place.experience) }
            }
        }
        .clipShape(Corner.shape(Corner.tile)).contentShape(Corner.shape(Corner.tile))
        .accessibilityElement(children: .combine)
        .task(id: given) {
            var img: UIImage?
            if let f = given.local { img = await Task.detached { PhotoCache.thumb(f) }.value }
            else if let u = given.remote, let (d, _) = try? await URLSession.shared.data(from: u) { img = await Task.detached { UIImage(data: d)?.preparingForDisplay() }.value }
            if !Task.isCancelled { withAnimation(Weight.fade) { photo = img } }
        }
    }
}

// MARK: - Making it

struct GuideEditor: View {
    let city: String
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @ObservedObject private var guides = GuideStore.shared
    @ObservedObject private var pro = Pro.shared
    @Environment(\.dismiss) private var dismiss
    @State private var c = GuideChoices()
    @State private var ready = false
    @State private var editing: GuidePlace?
    @State private var previewing = Launch.has("-guidePreview")
    @State private var offering = false
    @State private var stopping = false
    @State private var problem: String?
    @State private var taps = 0
    @Environment(\.dynamicTypeSize) private var typeSize

    static func title(_ name: String?, _ city: String) -> String {
        let first = name?.split(separator: " ").first.map(String.init) ?? ""
        return first.isEmpty ? String(localized: "Your guide to \(locCity(city))") : String(localized: "\(first)'s guide to \(locCity(city))")
    }
    private var out: GuideStore.Out? { guides.out(city) }
    private var live: Bool { out?.live == true }
    /// Every place and the photos: with Pro, where it isn't on sale, and in a guide made there.
    private var whole: Bool { pro.works || out?.whole == true }
    /// Without Pro there's one city; this would be the second.
    private var second: Bool { !whole && guides.out.contains { $0.city.caseInsensitiveCompare(city) != .orderedSame } }

    var body: some View {
        let all = ready ? guides.draft(city) : []
        let mine = GuideDraft.goesOut(all, pro: whole), left = all.count - mine.count
        NavigationStack {
            GuidePage(shown: GuideStore.shown(city, mine, name: session.user?.displayName), edit: .init(open: { taps += 1; editing = $0 }, move: { move(all, $0, before: $1) }, nudge: { nudge(all, $0, $1) })) {
                if let line = counted { Text(line).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.kicker).fixedSize(horizontal: false, vertical: true) }
                controls(all)
            } foot: {
                if ready && all.isEmpty {
                    Text("Log a place in \(locCity(city)) that you recommend and it will appear here.").font(.system(.body)).foregroundStyle(Ember.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if left > 0 {
                    Button { taps += 1; offering = true } label: {
                        HStack(spacing: 12) {
                            Text("The other \(left) come with Chili Pro").typo(.group).foregroundStyle(Ember.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            EmberChevron()
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.row)
                }
                if !all.isEmpty { GuidePrivacy() }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { if !all.isEmpty { GuideShare(city: city, places: mine, second: second) } }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } }
                if !all.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { taps += 1; previewing = true } label: { Image(systemName: "eye") }.tint(Ember.ink).accessibilityLabel("See what people will see")
                    }
                }
                if live {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            MenuItems {
                                if let u = out.flatMap({ URL(string: $0.url) }) { Button("Copy the link", systemImage: "link") { UIPasteboard.general.url = u; store.banner = String(localized: "Copied.") } }
                                Button("Stop sharing", systemImage: "eye.slash", role: .destructive) { stopping = true }.tint(.red)
                            }
                        } label: { Image(systemName: "ellipsis") }.tint(Ember.ink)
                        .accessibilityLabel("Guide options")
                    }
                }
            }
            .confirmationDialog("Stop sharing? The link won't open for anyone.", isPresented: $stopping, titleVisibility: .visible) {
                Button("Stop sharing", role: .destructive) {
                    Task { if await guides.stop(city) { store.banner = String(localized: "The link doesn't open it any more.") } else { problem = String(localized: "It's still shared. Check your connection and try again.") } }
                }
            }
            .alert(problem ?? "", isPresented: .init(get: { problem != nil }, set: { if !$0 { problem = nil } })) { Button("OK") {} }
            .navigationDestination(isPresented: $previewing) { GuidePreview(city: city) }
        }
        .presentationBackground(Theme.ground)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .sensoryFeedback(.selection, trigger: c.sequence)
        .task { c = guides.choices(city); ready = true; await guides.load(); if !previewing { c = guides.choices(city) } }
        .onChange(of: c) { _, new in if ready { guides.set(new, city) } }
        .fullScreenCover(isPresented: $offering) { ChiliProView(carriesOn: true, from: .guide) }
        .sheet(item: $editing) { p in
            GuidePlaceEditor(place: p, city: city, photo: p.photoId.flatMap(GuideStore.file), photos: c.photos && whole) { order, line in
                if let order { c.orders[p.key] = order }
                if let line { c.lines[p.key] = line }
            } remove: { c.out.insert(p.key) }
        }
    }

    /// How it's doing. Opens for everyone; the App Store and the saves with Pro.
    private var counted: String? {
        guard live, let o = out, o.opens > 0 else { return nil }
        var parts = [String(localized: "Opened \(o.opens) times")]
        if whole, let g = o.gets { parts.append(String(localized: "\(g) went to get Chili")) }
        if whole, let s = o.saves { parts.append(String(localized: "\(s) kept it")) }
        return parts.joined(separator: ", ")
    }
    private func waiting(_ all: [GuidePlace]) -> String? {
        guard c.photos, whole else { return nil }
        let mine = Set(all.filter { $0.photoId == nil }.map(\.key))
        let n = Set(store.visits.filter { mine.contains($0.place.id) && !$0.isJustMe && !$0.photoFiles.isEmpty }.map(\.place.id)).count
        return n == 0 ? nil : String(localized: "\(n) are still being backed up, and join when they're done")
    }
    /// What to say about the city, and whether their photos and notes are on the page.
    private func controls(_ all: [GuidePlace]) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                TextField("Add an introduction", text: $c.intro, axis: .vertical).lineLimit(1...5)
                    .font(.system(.body)).foregroundStyle(Ember.ink).accessibilityIdentifier("guideIntro")
                    .onChange(of: c.intro) { _, v in if v.count > 240 { c.intro = String(v.prefix(240)) } }
                Image(systemName: "pencil").scaledFont(17, .medium, cap: 1.2).foregroundStyle(Ember.ink2).accessibilityHidden(true)
            }
            .padding(16).background(Ember.wash, in: Corner.shape(Corner.tile))
            VStack(alignment: .leading, spacing: 8) {
                VStack(spacing: 12) {
                    Toggle("Your photos", isOn: Binding(get: { c.photos && whole }, set: { on in if on && !whole { offering = true } else { c.photos = on } }))
                    Toggle("Your notes", isOn: $c.notes)
                }
                .font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).tint(Ember.yes)
                Text(waiting(all) ?? (c.notes || (c.photos && whole) ? String(localized: "Turn these off to keep them private.") : String(localized: "Your photos and notes are private. Turn these on to show them."))).font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    /// Dropped on a place: takes its spot, and that one and the rest move along.
    private func move(_ all: [GuidePlace], _ key: String, before other: String) {
        var keys = all.map(\.key)
        guard let from = keys.firstIndex(of: key), let to = keys.firstIndex(of: other) else { return }
        keys.remove(at: from); keys.insert(key, at: min(to, keys.count))
        withAnimation(Weight.settle) { c.sequence = keys }
    }
    private func nudge(_ all: [GuidePlace], _ p: GuidePlace, _ by: Int) {
        var keys = all.map(\.key)
        guard let i = keys.firstIndex(of: p.key), keys.indices.contains(i + by) else { return }
        keys.swapAt(i, i + by); withAnimation(Weight.settle) { c.sequence = keys }
    }
}

/// What it says about one place, with the place itself on top, changing as you type.
private struct GuidePlaceEditor: View {
    let place: GuidePlace
    let city: String
    var photo: String?
    /// Photos are on in this guide.
    var photos = false
    let save: (String?, String?) -> Void
    let remove: () -> Void
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var order = ""
    @State private var line = ""
    /// Typing a dish that isn't one you've logged there.
    @State private var other = false
    @State private var visit: Visit?
    @FocusState private var typing: Bool

    private var dishes: [String] {
        let all = store.visits.filter { $0.place.id == place.key && !$0.isJustMe }.flatMap(\.orderItems).sorted { $0.star && !$1.star }.map(\.name).filter { $0.count > 1 }
        return Array(all.reduce(into: [String]()) { a, d in if !a.contains(where: { $0.caseInsensitiveCompare(d) == .orderedSame }) { a.append(d) } }.prefix(6))
    }
    private var now: GuidePlace {
        var p = place
        let o = order.trimmingCharacters(in: .whitespacesAndNewlines), l = line.trimmingCharacters(in: .whitespacesAndNewlines)
        p.order = o.isEmpty ? nil : o; p.note = l.isEmpty ? nil : l
        return p
    }
    /// The latest visit there, to add a photo to.
    private var latest: Visit? { store.visits.filter { $0.place.id == place.key && !$0.isJustMe }.max { $0.visitDate < $1.visitDate } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    SpotTile(place: now.place(city: city, country: nil), line: now.whereLine, strong: now.getLine, quote: now.note, height: 224, given: .init(local: photo)) {
                        if let r = Rating(rawValue: place.verdict) { VerdictPill(rating: r, more: place.vibe.map { loc($0).localizedLowercase }) }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("What should they order?").typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                        if !dishes.isEmpty {
                            FlowLayout(spacing: 8) {
                                ForEach(dishes, id: \.self) { d in
                                    Button { withAnimation(Weight.fade) { other = false; typing = false; order = order == d ? "" : d } } label: { Chip(text: d, selected: !other && order.caseInsensitiveCompare(d) == .orderedSame, inset: 16) }.buttonStyle(.pressable)
                                }
                                Button { withAnimation(Weight.fade) { if !other { order = "" }; other = true }; typing = true } label: { Chip(text: String(localized: "Something else"), selected: other, inset: 16) }.buttonStyle(.pressable)
                            }
                        }
                        if other || dishes.isEmpty { field(String(localized: "What to order"), $order, 120, "guideOrder").focused($typing) }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Why do you recommend it?").typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                        field(String(localized: "Write a short note"), $line, 240, "guideLine")
                    }
                    HStack(spacing: 12) {
                        if photos, photo == nil, let v = latest {
                            Button { visit = v } label: { Label("Add a photo", systemImage: "camera") }.buttonStyle(QuietButtonStyle(height: 44))
                        }
                        Button { remove(); dismiss() } label: { Label("Remove from the guide", systemImage: "minus.circle") }.buttonStyle(QuietButtonStyle(height: 44))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 24)
                .readableColumn()
            }
            .background(Theme.ground).scrollDismissesKeyboard(.interactively)
            .navigationBarTitleDisplayMode(.inline).groundBar()
            .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } } }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                EmberButton(title: String(localized: "Done")) {
                    // Only what changed is yours to keep: the rest goes on following your visits.
                    save(order == (place.order ?? "") ? nil : order, line == (place.note ?? "") ? nil : line); dismiss()
                }
                .padding(.horizontal, Theme.margin).padding(.vertical, 12).readableColumn().bottomGround()
            }
        }
        .presentationBackground(Theme.ground)
        .sheet(item: $visit) { v in LogVisitView(place: v.place, editing: v).environmentObject(store).environmentObject(session) }
        .onAppear {
            guard order.isEmpty, line.isEmpty else { return }
            order = place.order ?? ""; line = place.note ?? ""
            other = !order.isEmpty && !dishes.contains { $0.caseInsensitiveCompare(order) == .orderedSame }
        }
    }
    private func field(_ t: String, _ b: Binding<String>, _ most: Int, _ id: String) -> some View {
        TextField(t, text: b, axis: .vertical).lineLimit(1...6).font(.system(.body)).foregroundStyle(Ember.ink)
            .padding(16).background(Ember.wash, in: Corner.shape(Corner.tile)).accessibilityIdentifier(id)
            .onChange(of: b.wrappedValue) { _, v in if v.count > most { b.wrappedValue = String(v.prefix(most)) } }
    }
}

// MARK: - What people will see

private struct GuidePrivacy: View {
    var body: some View {
        Text("Anyone with the link can see this page. Dates and who you went with aren't included.")
            .font(.system(.footnote)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
    }
}

/// The same page with nothing to change on it.
private struct GuidePreview: View {
    let city: String
    @EnvironmentObject var session: Session
    @ObservedObject private var guides = GuideStore.shared
    @ObservedObject private var pro = Pro.shared
    var body: some View {
        let whole = pro.works || guides.out(city)?.whole == true
        let places = GuideDraft.goesOut(guides.draft(city), pro: whole)
        GuidePage(shown: GuideStore.shown(city, places, name: session.user?.displayName)) { EmptyView() } foot: { GuidePrivacy() }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                GuideShare(city: city, places: places, second: !whole && guides.out.contains { $0.city.caseInsensitiveCompare(city) != .orderedSame })
            }
    }
}

extension GuideStore {
    /// Your own guide as the page takes it, with its photos off this phone.
    static func shown(_ city: String, _ places: [GuidePlace], name: String?) -> GuideShown {
        GuideShown(title: GuideEditor.title(name, city), city: city, intro: shared.choices(city).intro, places: places,
                   local: Dictionary(places.compactMap { p in p.photoId.flatMap(file).map { (p.key, $0) } }, uniquingKeysWith: { a, _ in a }))
    }
}

/// The one button under a guide you're making.
private struct GuideShare: View {
    let city: String
    let places: [GuidePlace]
    /// Without Pro there's one city, and this would be another.
    let second: Bool
    @EnvironmentObject var session: Session
    @ObservedObject private var guides = GuideStore.shared
    @State private var sending = false
    @State private var problem: String?
    @State private var offering = false
    var body: some View {
        EmberButton(title: sending ? String(localized: "Getting the link…") : String(localized: "Share the link")) { if second { offering = true } else { share() } }
            .disabled(sending || places.isEmpty)
            .padding(.horizontal, Theme.margin).padding(.vertical, 12).readableColumn().bottomGround()
            .alert(problem ?? "", isPresented: .init(get: { problem != nil }, set: { if !$0 { problem = nil } })) { Button("OK") {} }
            .fullScreenCover(isPresented: $offering) { ChiliProView(carriesOn: true, from: .guide) }
    }
    private func share() {
        sending = true
        Task {
            defer { sending = false }
            switch await guides.send(city, places) {
            case .ok(let url): RichShare.present(image: nil, url: url, text: String(localized: "My guide to \(locCity(city)), on Chili"), title: GuideEditor.title(session.user?.displayName, city))
            case .needsPro: offering = true
            case .failed(let m): problem = m
            }
        }
    }
}

// MARK: - Someone's guide, opened

struct GuideOpenView: View {
    let token: String
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    private struct Reply: Decodable {
        struct P: Decodable {
            let place: GuidePlace, photo: String?
            private enum K: String, CodingKey { case photo }
            init(from d: Decoder) throws { place = try GuidePlace(from: d); photo = try d.container(keyedBy: K.self).decodeIfPresent(String.self, forKey: .photo) }
        }
        struct O: Decodable { let id: String, name: String }
        let token: String?, city: String, country: String?, intro: String?, owner: O, places: [P]
    }
    private enum Load { case loading, ready(Reply), gone, failed }
    @State private var state: Load = .loading
    @State private var kept: String?
    @State private var taps = 0

    var body: some View {
        NavigationStack {
            Group {
                if case .ready(let r) = state {
                    GuidePage(shown: GuideShown(title: GuideEditor.title(r.owner.name, r.city), city: r.city, intro: r.intro, places: r.places.map(\.place),
                                                remote: Dictionary(r.places.compactMap { p in p.photo.flatMap(URL.init).map { (p.place.key, $0) } }, uniquingKeysWith: { a, _ in a })))
                } else {
                    ScrollView {
                        Group {
                            switch state {
                            case .gone: message(String(localized: "This guide isn't shared any more."), nil)
                            case .failed: message(String(localized: "Couldn't open the guide."), String(localized: "Check your connection and try again."))
                            default: ProgressView().frame(maxWidth: .infinity, minHeight: 320)
                            }
                        }
                        .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 32).readableColumn()
                    }
                    .background(Theme.ground).navigationBarTitleDisplayMode(.inline).groundBar()
                }
            }
            .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } } }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Group {
                    switch state {
                    case .ready(let r):
                        if let kept {
                            EmberButton(title: String(localized: "Open your new list")) {
                                taps += 1; dismiss()
                                Task { try? await Task.sleep(for: .milliseconds(400)); AppRouter.shared.openList = ListRef(id: kept) }
                            }
                        } else { EmberButton(title: String(localized: "Keep all \(r.places.count)")) { keep(r) } }
                    case .failed: EmberButton(title: String(localized: "Try again"), icon: "arrow.clockwise") { taps += 1; Task { await load() } }
                    default: EmptyView()
                    }
                }
                .padding(.horizontal, Theme.margin).padding(.vertical, 12).readableColumn().bottomGround()
            }
        }
        .presentationBackground(Theme.ground)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .task { await load() }
    }
    private func message(_ t: String, _ l: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Poster(line: t)
            if let l { Text(l).font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 24)
    }
    private func keep(_ r: Reply) {
        taps += 1
        let name = GuideEditor.title(r.owner.name, r.city), places = r.places.map { $0.place.place(city: r.city, country: r.country) }
        // Kept before, from the same link: the same list, not a second one.
        let id = store.lists.first { $0.name == name && Set($0.placeIDs) == Set(places.map(\.id)) }?.id ?? store.newList(name, places: places)
        withAnimation(Weight.fade) { kept = id }
        Task { _ = try? await API.send("POST", "/guides/open/\(r.token ?? token)/saved") }
    }
    private func load() async {
        state = .loading
        do { state = .ready(try await API.call("GET", "/guides/open/\(token)", timeout: 12)) }
        catch APIError.server(let m) where m != APIError.busy { state = .gone }
        catch { state = .failed }
    }
}

/// The two guide sheets, and the watch that takes a deleted or private visit off a guide that's out.
struct GuideSheets: ViewModifier {
    @ObservedObject private var router = AppRouter.shared
    @ObservedObject private var store = Store.shared
    @ObservedObject private var session = Session.shared
    /// What the sheets show. A guide asked for before Home was there (what's new, a link) is picked up once it is:
    /// a sheet asked for in the very frame its page appears can be lost.
    @State private var opened: GuideRef?
    @State private var making: GuideRef?
    @State private var settled = false
    private func take() {
        guard settled else { return }
        if let r = router.openGuide { router.openGuide = nil; opened = r }
        if let r = router.makeGuide { router.makeGuide = nil; making = r }
    }
    func body(content: Content) -> some View {
        content
            .onChange(of: router.openGuide?.id) { take() }
            .onChange(of: router.makeGuide?.id) { take() }
            .task { try? await Task.sleep(for: .seconds(0.6)); settled = true; take() }
            .sheet(item: $opened) { r in GuideOpenView(token: r.id).environmentObject(store).environmentObject(session) }
            .sheet(item: $making) { r in GuideEditor(city: r.id).environmentObject(store).environmentObject(session) }
            .onChange(of: store.visits) { _, _ in GuideStore.shared.visitsChanged() }
            .task {
                #if DEBUG
                // -guide <city>: your guide to it, open.
                if let c = Launch.value("-guide") { try? await Task.sleep(for: .seconds(2)); router.makeGuide = GuideRef(id: c) }
                #endif
                // Anything taken back while offline, or on another phone, leaves the open page now.
                if session.user != nil { await GuideStore.shared.load() }
            }
    }
}
#endif
