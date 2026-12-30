import SwiftUI
import MapKit

#if !APPCLIP
// MARK: - Your guide, as it's read: a map, then every place with what to order. The preview and a friend's guide are
// the same screen, so what you see before sharing is what they get.

struct GuideShown {
    var title: String
    var intro: String?
    var places: [GuidePlace]
    /// Photos by place, off the web page or off this phone.
    var remote: [String: URL] = [:]
    var local: [String: String] = [:]
}

extension GuidePlace {
    var experience: Experience { Experience(rawValue: kind) ?? .restaurant }
    var coordinate: CLLocationCoordinate2D? { lat.flatMap { a in lng.map { .init(latitude: a, longitude: $0) } } }
    /// "Italian, Soho, $$"
    var line: String { [cuisine.map(loc), area, price.map { String(repeating: "$", count: $0) }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ").ifEmpty(loc(experience.single)) }
    func place(city: String, country: String?) -> Place {
        Place(id: key, name: name, experience: experience, cuisine: cuisine ?? experience.single, area: area ?? "", lat: lat ?? 0, lng: lng ?? 0, city: city, country: country ?? "")
    }
}

struct GuideMap: View {
    let places: [GuidePlace]
    var body: some View {
        let pins = places.filter { $0.coordinate != nil }
        if !pins.isEmpty {
            Map(initialPosition: .region(Self.region(pins.compactMap(\.coordinate))), interactionModes: [.pan, .zoom]) {
                ForEach(pins) { p in
                    Annotation(p.name, coordinate: p.coordinate!, anchor: .bottom) { StandingPin(face: .been(p.experience), size: 28) }
                        .annotationTitles(pins.count > 12 ? .hidden : .automatic)
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .frame(height: 240)
            .clipShape(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous))
            .accessibilityLabel("Map of \(pins.count) places")
        }
    }
    /// Everything in view with room round the edge, never closer than a few streets.
    static func region(_ c: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        let la = c.map(\.latitude), lo = c.map(\.longitude)
        let a = la.min() ?? 0, b = la.max() ?? 0, x = lo.min() ?? 0, y = lo.max() ?? 0
        return .init(center: .init(latitude: (a + b) / 2, longitude: (x + y) / 2),
                     span: .init(latitudeDelta: max(0.012, (b - a) * 1.45), longitudeDelta: max(0.012, (y - x) * 1.45)))
    }
}

struct GuidePage: View {
    let shown: GuideShown
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                Text(shown.title).typo(.title).foregroundStyle(Ember.ink)
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                if let i = shown.intro, !i.isEmpty {
                    Text(i).font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            GuideMap(places: shown.places)
            LazyVStack(alignment: .leading, spacing: 32) {
                ForEach(shown.places) { p in GuideEntry(place: p, remote: shown.remote[p.key], local: shown.local[p.key]) }
            }
        }
    }
}

private struct GuideEntry: View {
    let place: GuidePlace
    var remote: URL?, local: String?
    @State private var photo: UIImage?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if remote != nil || local != nil {
                Color.clear.aspectRatio(4 / 3, contentMode: .fit)
                    .overlay {
                        if let photo { Image(uiImage: photo).resizable().scaledToFill() }
                        else if let remote { AsyncImage(url: remote, transaction: .init(animation: Weight.fade)) { ph in if let i = ph.image { i.resizable().scaledToFill() } else { Ember.line } } }
                        else { Ember.line }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(place.name).typo(.section).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                Text(place.line).font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                Text([Rating(rawValue: place.verdict)?.word, place.vibe.map(loc)].compactMap { $0 }.joined(separator: ", "))
                    .font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.kicker).fixedSize(horizontal: false, vertical: true)
            }
            if let o = place.order {
                Text("Order: \(Text(o).fontWeight(.semibold).foregroundStyle(Ember.ink))").font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            if let n = place.note { Text(n).font(.system(.body)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .task(id: local) { if let local { photo = await Task.detached { PhotoCache.large(local) }.value } }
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

    static func title(_ name: String?, _ city: String) -> String {
        let first = name?.split(separator: " ").first.map(String.init) ?? ""
        return first.isEmpty ? String(localized: "Your guide to \(locCity(city))") : String(localized: "\(first)'s \(locCity(city))")
    }
    private var out: GuideStore.Out? { guides.out(city) }
    /// The same margin as every other screen; the rows bring their own height.
    private static let inset = EdgeInsets(top: 4, leading: Theme.margin, bottom: 4, trailing: Theme.margin)
    private var live: Bool { out?.live == true }
    /// Every place and the photos: with Pro, where it isn't on sale, and in a guide made there.
    private var whole: Bool { pro.works || out?.whole == true }
    /// Without Pro there's one city; this would be the second.
    private var second: Bool { !whole && guides.out.contains { $0.city.caseInsensitiveCompare(city) != .orderedSame } }

    var body: some View {
        let all = ready ? guides.draft(city) : []
        let cut = whole ? all.count : min(all.count, GuideDraft.freePlaces)
        NavigationStack {
            List {
                Group {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(Self.title(session.user?.displayName, city)).typo(.title).foregroundStyle(Ember.ink)
                            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                        TextField("Say something about it", text: $c.intro, axis: .vertical).lineLimit(1...5)
                            .font(.system(.body)).foregroundStyle(Ember.ink).accessibilityIdentifier("guideIntro")
                            .onChange(of: c.intro) { _, v in if v.count > 240 { c.intro = String(v.prefix(240)) } }
                        if let line = counted { Text(line).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.kicker).fixedSize(horizontal: false, vertical: true) }
                    }
                    .padding(.vertical, 8).listRowSeparator(.hidden, edges: .top)
                    Toggle(isOn: Binding(get: { c.photos && whole }, set: { on in if on && !whole { offering = true } else { c.photos = on } })) {
                        label(String(localized: "Your photos"), waiting(all) ?? String(localized: "One from each place"))
                    }
                    Toggle(isOn: $c.notes) { label(String(localized: "Your notes"), String(localized: "What you wrote after each visit")) }
                }
                .tint(Ember.yes)
                .listRowInsets(Self.inset).listRowBackground(Color.clear).listRowSeparatorTint(Ember.line)
                if ready && all.isEmpty {
                    Text("Log a place in \(locCity(city)) you'd send a friend to, and it starts here.").font(.system(.body)).foregroundStyle(Ember.ink2)
                        .fixedSize(horizontal: false, vertical: true).padding(.vertical, 8)
                        .listRowInsets(Self.inset).listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
                Section {
                    ForEach(Array(all.prefix(cut).enumerated()), id: \.element.id) { i, p in row(p, i, all) }
                        .onMove { from, to in move(all, from, to) }
                }
                .listRowInsets(Self.inset).listRowBackground(Color.clear).listRowSeparatorTint(Ember.line)
                if cut < all.count {
                    Section {
                        Button { taps += 1; offering = true } label: {
                            HStack {
                                Text("The other \(all.count - cut) come with Chili Pro").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.link).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 8)
                                EmberChevron()
                            }
                            .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        ForEach(all.dropFirst(cut)) { p in lines(p).opacity(0.45).accessibilityHidden(true) }
                    }
                    .listRowInsets(Self.inset).listRowBackground(Color.clear).listRowSeparatorTint(Ember.line)
                }
            }
            .listStyle(.plain).scrollContentBackground(.hidden).background(Theme.ground)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !all.isEmpty {
                    EmberButton(title: String(localized: "See what people will see")) { taps += 1; if second { offering = true } else { previewing = true } }
                        .padding(.horizontal, Theme.margin).padding(.vertical, 12)
                        .background(Theme.ground)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.ground, for: .navigationBar).toolbarBackground(.visible, for: .navigationBar)   // Rows never run under the buttons.
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } }
                if live {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            MenuItems {
                                if let u = out.flatMap({ URL(string: $0.url) }) { Button("Copy the link", systemImage: "link") { UIPasteboard.general.url = u; store.banner = String(localized: "Copied.") } }
                                Button("Stop sharing", systemImage: "eye.slash", role: .destructive) { stopping = true }.tint(.red)
                            }
                        } label: { Image(systemName: "ellipsis.circle") }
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
            GuidePlaceEditor(place: p) { order, line in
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
    private func label(_ t: String, _ s: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t).font(Typo.headline).foregroundStyle(Ember.ink)
            Text(s).font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 8)
    }
    private func lines(_ p: GuidePlace) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(p.name).font(Typo.headline).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
            Text(p.line).font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            if let o = p.order { Text("Order: \(o)").font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true) }
            if let n = p.note { Text(n).font(.system(.subheadline)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func row(_ p: GuidePlace, _ i: Int, _ all: [GuidePlace]) -> some View {
        Button { taps += 1; editing = p } label: { lines(p).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .swipeActions { Button("Remove", role: .destructive) { c.out.insert(p.key) }.tint(.red) }
            .accessibilityHint("Change what it says")
            .accessibilityActions {
                if i > 0 { Button("Move up") { move(all, IndexSet(integer: i), i - 1) } }
                if i < all.count - 1 { Button("Move down") { move(all, IndexSet(integer: i), i + 2) } }
            }
    }
    private func move(_ all: [GuidePlace], _ from: IndexSet, _ to: Int) {
        var keys = all.map(\.key); keys.move(fromOffsets: from, toOffset: to); c.sequence = keys
    }
}

/// What it says about one place, and taking it out.
private struct GuidePlaceEditor: View {
    let place: GuidePlace
    let save: (String?, String?) -> Void
    let remove: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var order = ""
    @State private var line = ""
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(place.name).typo(.title).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    field(String(localized: "What to order"), $order, 120, "guideOrder")
                    field(String(localized: "Your line about it"), $line, 240, "guideLine")
                    Button("Leave it out of the guide", role: .destructive) { remove(); dismiss() }
                        .font(.system(.body, weight: .semibold)).foregroundStyle(.red).frame(minHeight: 44)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 32)
            }
            .background(Theme.ground).scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        // Only what changed is yours to keep: the rest goes on following your visits.
                        save(order == (place.order ?? "") ? nil : order, line == (place.note ?? "") ? nil : line); dismiss()
                    }.fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.height(420), .large]).presentationBackground(Theme.ground)
        .onAppear { order = place.order ?? ""; line = place.note ?? "" }
    }
    private func field(_ t: String, _ b: Binding<String>, _ most: Int, _ id: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink2)
            TextField(t, text: b, axis: .vertical).lineLimit(1...6).font(.system(.body)).foregroundStyle(Ember.ink)
                .padding(16).plate(Corner.shape(Corner.tile)).accessibilityIdentifier(id)
                .onChange(of: b.wrappedValue) { _, v in if v.count > most { b.wrappedValue = String(v.prefix(most)) } }
        }
    }
}

// MARK: - What people will see

private struct GuidePreview: View {
    let city: String
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @ObservedObject private var guides = GuideStore.shared
    @ObservedObject private var pro = Pro.shared
    @State private var sending = false
    @State private var problem: String?
    @State private var offering = false

    var body: some View {
        let places = GuideDraft.goesOut(guides.draft(city), pro: pro.works || guides.out(city)?.whole == true)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                GuidePage(shown: GuideShown(title: GuideEditor.title(session.user?.displayName, city), intro: guides.choices(city).intro, places: places,
                                            local: Dictionary(places.compactMap { p in p.photoId.flatMap(GuideStore.file).map { (p.key, $0) } }, uniquingKeysWith: { a, _ in a })))
                Text("Anyone with the link sees this page and nothing else. When you went and who with are never on it.")
                    .font(.system(.footnote)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 32).readableColumn()
        }
        .background(Theme.ground)
        .navigationTitle("What people see").navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            EmberButton(title: sending ? String(localized: "Getting the link…") : String(localized: "Share the link")) { share(places) }
                .disabled(sending || places.isEmpty)
                .padding(.horizontal, Theme.margin).padding(.vertical, 12).background(Theme.ground)
        }
        .alert(problem ?? "", isPresented: .init(get: { problem != nil }, set: { if !$0 { problem = nil } })) { Button("OK") {} }
        .fullScreenCover(isPresented: $offering) { ChiliProView(carriesOn: true, from: .guide) }
    }
    private func share(_ places: [GuidePlace]) {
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
            ScrollView {
                Group {
                    switch state {
                    case .loading: ProgressView().frame(maxWidth: .infinity, minHeight: 320)
                    case .gone: message(String(localized: "This guide isn't shared any more."), nil)
                    case .failed: message(String(localized: "Couldn't open the guide."), String(localized: "Check your connection and try again."))
                    case .ready(let r):
                        GuidePage(shown: GuideShown(title: GuideEditor.title(r.owner.name, r.city), intro: r.intro, places: r.places.map(\.place),
                                                    remote: Dictionary(r.places.compactMap { p in p.photo.flatMap(URL.init).map { (p.place.key, $0) } }, uniquingKeysWith: { a, _ in a })))
                    }
                }
                .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 32).readableColumn()
            }
            .background(Theme.ground).navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.ground, for: .navigationBar).toolbarBackground(.visible, for: .navigationBar)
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
                .padding(.horizontal, Theme.margin).padding(.vertical, 12).background(Theme.ground)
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
