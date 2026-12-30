#if !APPCLIP
import SwiftUI
import MapKit

// MARK: - Finding the place in what was shared

/// The rest of it, shared with the card inside other apps, is in SpotWords.swift.
extension SpotFinder {
    /// A source as it's shown. `source` itself stays in English: it's kept with the spot.
    static func shown(_ source: String) -> String {
        if source == "From a screenshot" { return String(localized: "From a screenshot") }
        if source == "From a note" { return String(localized: "From a note") }
        return source.hasPrefix("From ") ? String(localized: "From \(String(source.dropFirst(5)))") : loc(source)
    }

    /// Where to look: the city the post names, else where you are, else the city Home shows.
    @MainActor static func centre(city: String?, store: Store) async -> CLLocationCoordinate2D? {
        if let city, !city.isEmpty, let loc = try? await CLGeocoder().geocodeAddressString(city).first?.location { return loc.coordinate }
        if let here = await Here.shared.coordinate() { return here }
        let home = store.city.name
        guard !home.isEmpty else { return nil }
        return try? await CLGeocoder().geocodeAddressString(home).first?.location?.coordinate
    }

    /// Up to three restaurants, cafés or bars on Apple Maps for the names, near the centre. Names that match well first.
    @MainActor static func search(_ names: [String], near centre: CLLocationCoordinate2D?) async -> [MKMapItem] {
        var found: [MKMapItem] = []
        for name in names.prefix(4) {
            let r = MKLocalSearch.Request()
            r.naturalLanguageQuery = String(name.prefix(80))
            r.resultTypes = .pointOfInterest
            r.pointOfInterestFilter = MKPointOfInterestFilter(including: [.restaurant, .cafe, .bakery, .nightlife, .brewery, .winery, .foodMarket])
            if let centre { r.region = MKCoordinateRegion(center: centre, latitudinalMeters: 30_000, longitudinalMeters: 30_000) }
            let items = ((try? await MKLocalSearch(request: r).start().mapItems) ?? [])
            // The one that carries the name, then Apple's order.
            let sorted = items.filter { PlaceSearch.sameName($0.name, name) } + items.filter { !PlaceSearch.sameName($0.name, name) }.prefix(1)
            for i in sorted where !found.contains(where: { PlaceSearch.sameVenue($0, i) }) { found.append(i) }
            if found.count >= 3 { break }
        }
        return Array(found.prefix(3))
    }
}

// MARK: - Which place a post is about

/// Instagram hands over the link and nothing else, so the first person types the name; the server keeps which place it was,
/// and the next one who shares that post has it filled in. Only the id is used: Apple Maps says the rest.
enum LinkPlaces {
    struct Found: Decodable { struct Spot: Decodable { let key: String }; let place: Spot? }

    static func find(_ url: URL) async -> MKMapItem? {
        guard API.token != nil, !AppConfig.demo, let r: Found = try? await API.call("POST", "/links/place/find", body: ["url": url.absoluteString], timeout: 6),
              let key = r.place?.key, let id = MKMapItem.Identifier(rawValue: key) else { return nil }
        return try? await MKMapItemRequest(mapItemIdentifier: id).mapItem
    }

    static func say(_ url: URL?, _ p: Place) {
        guard let url, API.token != nil, !AppConfig.demo, MKMapItem.Identifier(rawValue: p.id) != nil else { return }
        struct Spot: Encodable { let key: String, name: String, lat: Double, lng: Double }
        struct Body: Encodable { let url: String, place: Spot }
        Task { _ = try? await API.send("POST", "/links/place", body: Body(url: url.absoluteString, place: Spot(key: p.id, name: p.name, lat: p.lat, lng: p.lng))) }
    }
}

// MARK: - What the card inside other apps needs to know

/// Leaves the share card your friends and what you've logged, and nothing else, each time either may have changed.
@MainActor
enum ShareCard {
    static var me: String { Session.shared.user?.id ?? "me" }
    private static var last: ShareCardFeed?

    static func refresh() {
        let store = Store.shared
        guard AppConfig.demo || API.token != nil, !store.loadBlocked else { return }
        #if !DEBUG
        guard !AppConfig.demo else { return }
        #endif
        if !AppConfig.demo { ShareAccess.set(API.token) }   // signed in before this version
        var feed = ShareCardFeed(owner: me)
        let rows = Chats.shared.rows
        feed.friends = store.friends.filter { Chats.shared.canChat?.contains($0.id) == true }
            .sorted { a, b in
                let x = rows[a.id]?.last.createdAt ?? .distantPast, y = rows[b.id]?.last.createdAt ?? .distantPast
                return x != y ? x > y : a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
            .prefix(30).map { f in
                let face = AvatarStore.shared.image(for: f.id, version: f.avatarVersion)?.preparingThumbnail(of: CGSize(width: 180, height: 180))
                return .init(id: f.id, name: f.name, first: FirstName.of(f.name), disc: min(4, max(0, Int(f.hue * 5))), face: face?.jpegData(compressionQuality: 0.7))
            }
        feed.been = Array(Set(store.visits.map(\.place.id))).sorted()
        feed.wants = store.wantToGo.map(\.id)
        if !store.city.id.isEmpty { feed.lat = store.city.lat; feed.lng = store.city.lng }
        #if DEBUG
        if AppConfig.demo { feed.demo = true } else if let v = Launch.value("-api") { feed.local = v }
        #endif
        guard feed != last else { return }
        last = feed
        feed.save()
    }

    static func wipe() { last = nil; ShareCardFeed.wipe() }
}

extension Place {
    /// As the share card found it, which files places the same way.
    init(_ s: SharedPlace) {
        let e = Experience(rawValue: s.kind) ?? .restaurant
        self.init(id: s.id, name: s.name, experience: e, cuisine: e.single, area: s.area, lat: s.lat, lng: s.lng, city: s.city, country: s.country)
    }
}

// MARK: - The app's side: take what was shared, find the spot, confirm

@MainActor
final class ShareIn: ObservableObject {
    static let shared = ShareIn()
    enum Phase: Equatable { case reading, found([MKMapItem]), nothing }

    /// What's on screen now.
    @Published var current: SharedThing?
    @Published var phase: Phase = .reading
    @Published var source = "Shared with Chili"
    /// The caption or the screenshot's best line, shown small under the title.
    @Published var caption: String?
    /// Only a link came, from an app that keeps the words to itself: the name has to come from you.
    @Published var linkOnly = false
    /// The Reel, post or page itself, sent along with the place.
    var link: URL? { current?.url.flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil } }
    /// What opens once this has closed: the log card, for "I've been".
    private var logNext: Place?
    /// Or the chat, after sending it to a friend.
    private var talkNext: Friend?
    /// Who it's for, when their face was tapped in the iPhone's share row.
    var to: Friend? { current?.to.flatMap { id in Store.shared.friends.first { $0.id == id } }.flatMap { Chats.shared.canChat?.contains($0.id) == true ? $0 : nil } }
    private var queue: [SharedThing] = []
    private var city: String?

    /// On every return to the app: anything shared since, one at a time.
    func check() {
        // Your spots can't be read yet (the phone has just restarted): leave it all where it is.
        guard !Store.shared.loadBlocked else { return }
        let all = ShareInbox.drain()
        queue += all.filter { t in t.choice == nil && t.id != current?.id && !queue.contains(t) }
        settle(all.filter { $0.choice != nil })
        if current == nil, Trips.shared.logPlace == nil { next() }
    }

    /// Chosen on the card inside another app already: do it, without asking again.
    private func settle(_ things: [SharedThing]) {
        let store = Store.shared
        for t in things {
            guard let s = t.place, t.owner == ShareCard.me else { continue }   // somebody else was signed in then
            let p = Place(s)
            if t.choice != .sent { LinkPlaces.say(t.url.flatMap(URL.init(string:)), p) }   // a sent one tells the server itself
            switch t.choice {
            case .want, .sent:
                if !store.wantToGo.contains(p), t.choice == .want || !store.visited(p) {
                    if let from = t.source { WantReasons.shared.set(p.id, friend: from.hasPrefix("From ") ? String(from.dropFirst(5)) : from) }
                    store.setHitList(p, on: true)
                    if t.choice == .want { store.banner = String(localized: "Added \(p.name) to your Hit list") }
                }
                if t.choice == .sent, let to = t.to {
                    if t.went != true { Chats.shared.finish(t.message ?? t.id.lowercased(), p, link: t.url, to: to) }
                    if let f = store.friends.first(where: { $0.id == to }) { ShareRowFaces.offer(f) }
                }
            case .been:
                // One log card at a time. The rest go back until it has closed (RootView checks again then).
                if current == nil, Trips.shared.logPlace == nil { Trips.shared.logDate = nil; Trips.shared.logPlace = p } else { ShareInbox.put(t) }
            case nil: break
            }
        }
        if !things.isEmpty { ShareCard.refresh() }
    }

    /// Reels sent to @chili.app, on the same sheet.
    func take(_ things: [SharedThing]) {
        queue += things.filter { t in t.reel != current?.reel && !queue.contains { $0.reel == t.reel } }
        if current == nil, Trips.shared.logPlace == nil { next() }
    }
    /// Its place is settled: it stops waiting.
    func settled() { if let r = current?.reel { ReelInbox.shared.done(r) } }

    func next() {
        guard !queue.isEmpty else { return }
        let t = queue.removeFirst()
        current = t
        Task { await find(t) }
    }

    func finished() {
        if let t = current { ShareInbox.remove(imageOf: t) }
        current = nil
        if let p = logNext {
            // The rest of the queue waits until the log card has closed (RootView checks again then).
            logNext = nil
            Task { try? await Task.sleep(for: .seconds(0.45)); Trips.shared.logDate = nil; Trips.shared.logPlace = p }
            return
        }
        if let f = talkNext {
            talkNext = nil
            // Any page or sheet that was open stays under it: the chat is on Friends.
            Task { try? await Task.sleep(for: .seconds(0.3)); AppRouter.shared.tab = "friends"; AppRouter.shared.openChat = f }
            guard !queue.isEmpty else { return }
        }
        // The next one after the sheet has gone.
        Task { try? await Task.sleep(for: .seconds(0.6)); if queue.isEmpty { check() } else if current == nil { next() } }
    }

    /// "I've been": the log card for it, once this sheet is out of the way.
    func log(_ p: Place) { logNext = p; LinkPlaces.say(link, p); settled() }
    /// Sent to them: their chat, once this sheet is out of the way.
    func talk(to f: Friend) { talkNext = f; settled() }

    private func find(_ t: SharedThing) async {
        phase = .reading; caption = nil; city = t.city; linkOnly = false
        let url = t.url.flatMap(URL.init(string:))
        source = t.reel != nil ? "From Instagram" : SpotFinder.source(url: url, image: t.image != nil)
        var names: [String] = []
        var near: CLLocationCoordinate2D?
        if let url {
            if !MapsLink.isMaps(url), let item = await LinkPlaces.find(url) {
                guard current?.id == t.id else { return }
                phase = .found([item]); return
            }
            if MapsLink.isMaps(url), case let found = await MapsLink.read(url.absoluteString), let name = found.name {
                // The same way Paste a link does it, so a shared link opens whatever a pasted one would.
                if let item = await PlaceSearch().spot(found) {
                    guard current?.id == t.id else { return }
                    phase = .found([item]); return
                }
                names = [name]; near = found.coord
            } else if API.token != nil, !AppConfig.demo,
                      let r: LinkRead = try? await API.call("POST", "/links/read", body: ["url": url.absoluteString], timeout: 15) {
                // The server's reader, when it answers with JSON. Anything else (an older server, a web page) falls through.
                source = SpotFinder.source(url: url, kind: r.kind)
                caption = r.caption.isEmpty ? nil : r.caption
                names = r.names + SpotFinder.names(in: r.caption)
                city = r.city ?? t.city
            }
        }
        if names.isEmpty {
            // No reader: the words that came with the link, the page's title, or the screenshot's lines.
            var text = t.text ?? ""
            if let url { text = text.replacingOccurrences(of: url.absoluteString, with: " ") }
            if let url, text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let title = await SpotFinder.pageTitle(url) { text = title }
            if let img = ShareInbox.imageURL(t) { text += "\n" + (await SpotFinder.read(image: img)).prefix(12).joined(separator: "\n") }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if caption == nil, !trimmed.isEmpty, t.image == nil { caption = trimmed }
            names = SpotFinder.names(in: text)
        }
        names = names.reduce(into: [String]()) { acc, n in if !acc.contains(where: { $0.caseInsensitiveCompare(n) == .orderedSame }) { acc.append(n) } }
        guard !names.isEmpty else {
            linkOnly = t.image == nil && (caption ?? "").isEmpty && url.map(SpotFinder.isMeta) == true
            phase = .nothing; return
        }
        if near == nil { near = await SpotFinder.centre(city: city, store: Store.shared) }
        let items = await SpotFinder.search(names, near: near)
        guard current?.id == t.id else { return }
        phase = items.isEmpty ? .nothing : .found(items)
    }

    #if DEBUG
    /// -shareIn demo: the confirm sheet with three made-up matches, no network; -shareIn one: just one, so it's sure;
    /// -shareIn reel: an Instagram link with nothing else. -shareIn <link or text>: the real thing.
    func seedDemo(_ value: String) {
        if value == "reel" {
            current = SharedThing(url: "https://www.instagram.com/reel/abc/")
            source = "From Instagram"; caption = nil; linkOnly = true; phase = .nothing
        } else if value == "demo" || value == "one" {
            func item(_ name: String, _ lat: Double, _ lng: Double, _ cat: MKPointOfInterestCategory) -> MKMapItem {
                let i = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: lat, longitude: lng),
                                                         addressDictionary: ["City": "Singapore", "SubLocality": "Dempsey"]))
                i.name = name; i.pointOfInterestCategory = cat
                return i
            }
            current = SharedThing(url: "https://www.tiktok.com/@eats/video/1")
            source = "From TikTok"
            caption = "The smoked pulled pork brioche at 📍Burnt Ends is worth the queue. Then drinks at Atlas."
            phase = .found([item("Burnt Ends", 1.3053, 103.8103, .restaurant), item("Atlas", 1.3005, 103.8590, .nightlife),
                            item("Burnt Ends Bakery", 1.3049, 103.8099, .bakery)])
            if value == "one", case .found(let all) = phase { phase = .found([all[0]]) }
        } else {
            let isURL = URL(string: value)?.scheme?.hasPrefix("http") == true
            queue.append(SharedThing(url: isURL ? value : nil, text: isURL ? nil : value))
            next()
        }
    }
    #endif
}

/// What was shared, turned into a place: keep it, log it or send it on. Sure of it, it says so; not sure, it asks.
struct ShareInSheet: View {
    @EnvironmentObject var store: Store
    @ObservedObject var model = ShareIn.shared
    @StateObject private var search = PlaceSearch()
    @ObservedObject private var net = Connectivity.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Chosen from the list, or found by typing.
    @State private var chosen: Place?
    /// "Another place": the box to type its name.
    @State private var searching = false
    @FocusState private var typing: Bool

    private var sure: Place? {
        if searching { return nil }
        if let chosen { return chosen }
        if case .found(let items) = model.phase, items.count == 1 { return Place(item: items[0]) }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    IconCircle(icon: "xmark", label: String(localized: "Close"), size: 44) { dismiss() }
                    Text(SpotFinder.shown(model.source)).font(.subheadline.weight(.semibold)).foregroundStyle(Ember.kicker)
                    Spacer(minLength: 0)
                }
                content.transition(.opacity)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin).padding(.top, 20).padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.ground)
        .animation(Weight.fade, value: model.phase)
        .animation(Weight.fade, value: chosen)
        .animation(Weight.fade, value: searching)
        .presentationDetents([.medium, .large])
        .padSheet()   // iPad: a centred form, not a page-wide sheet
        .presentationBackground(Theme.ground)
        .onChange(of: model.phase) { _, _ in chosen = nil; searching = false; search.query = "" }
    }

    @ViewBuilder private var content: some View {
        if let p = sure {
            found(p)
        } else if searching {
            asking(title: String(localized: "Which place is it?"), text: nil)
        } else {
            switch model.phase {
            case .reading:
                VStack(alignment: .leading, spacing: 16) {
                    Text("Finding the spot…").typo(.title).foregroundStyle(Ember.ink)
                    captionLine
                    ProgressView().tint(Ember.ink)
                }
            case .found(let items):
                VStack(alignment: .leading, spacing: 16) {
                    Text("Which one is it?").typo(.title).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                    captionLine
                    rows(items.map { Place(item: $0) })
                    anotherPlace
                }
            case .nothing:
                asking(title: model.linkOnly || !net.online ? String(localized: "Which place is it?") : String(localized: "Couldn't spot a place in that."),
                       text: !net.online ? String(localized: "You're offline, and looking it up needs a signal.")
                       : model.linkOnly ? String(localized: "Only the link came across, not the words. Type the name here, or share a screenshot of the post and Chili reads it off that.")
                                            : String(localized: "Type the name and we'll look it up."))
            }
        }
    }

    /// Sure of the place: its name, and the three things to do with it.
    private func found(_ p: Place) -> some View {
        let saved = store.wantToGo.contains(p)
        // Side by side, or one under the other when the words are large.
        let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                FullName(p.name, step: .large).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                Text(p.kindLine).font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                captionLine
            }
            // Their face was tapped in the iPhone's share row: sending it to them comes first.
            if let f = model.to {
                EmberButton(title: String(localized: "Send it to \(FirstName.of(f.name))"), icon: "paperplane.fill") {
                    Chats.shared.send(p, link: model.link, to: f); model.talk(to: f); dismiss()
                }
            }
            layout {
                EmberButton(title: saved ? String(localized: "On your Hit list") : String(localized: "I want to go"), icon: saved ? "checkmark" : nil) { add(p) }
                    .disabled(saved)
                Button("I've been") { model.log(p); dismiss() }.buttonStyle(.quiet)
            }
            SendRow(place: p, link: model.link) { f in model.talk(to: f); dismiss() }
            anotherPlace
        }
    }

    private var anotherPlace: some View {
        Button("Another place") { chosen = nil; searching = true; typing = true }
            .buttonStyle(.textLink).frame(maxWidth: .infinity, minHeight: 44)
    }

    @ViewBuilder private var captionLine: some View {
        if let c = model.caption, !c.isEmpty {
            Text(c).font(.subheadline).foregroundStyle(Ember.ink2).lineLimit(3)
        }
    }

    /// The name, typed. Places turn up as you type.
    private func asking(title: String, text: String?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).typo(.title).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            captionLine
            if let text { Text(text).font(.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true) }
            TextField("", text: $search.query).hint("Restaurant, café or bar", empty: search.query.isEmpty)
                .focused($typing).submitLabel(.search).autocorrectionDisabled()
                .padding(.horizontal, 16).frame(minHeight: 48)
                .quiet(Capsule())
                .accessibilityIdentifier("sharein.name")
            if search.query.trimmingCharacters(in: .whitespaces).count >= 2 {
                if !search.items.isEmpty {
                    rows(search.items.prefix(6).map { Place(item: $0) })
                } else if search.loading {
                    ProgressView().tint(Ember.ink)
                } else if net.online ? search.unheard : text == nil {   // offline, the words above the field have said it
                    Text("You're offline, and looking it up needs a signal.").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                } else if net.online {
                    Text("No restaurants, cafés or bars by that name. Try fewer words.").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func rows(_ places: [Place]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(places.enumerated()), id: \.offset) { i, p in
                Button { typing = false; searching = false; chosen = p } label: {
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(p.name).font(.headline).foregroundStyle(Ember.ink).lineLimit(4)
                            Text(p.kindLine).font(.subheadline).foregroundStyle(Ember.ink2)
                        }
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        EmberChevron()
                    }
                    .padding(.vertical, 12).frame(minHeight: 56).contentShape(Rectangle())
                }
                .buttonStyle(.row)
                .lineAbove(i > 0)
            }
        }
        .padding(.horizontal, 16)
        .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .sensoryFeedback(.selection, trigger: chosen)
    }

    private func add(_ p: Place) {
        // The row says where it came from, like a friend's: "From TikTok".
        WantReasons.shared.set(p.id, friend: model.source.hasPrefix("From ") ? String(model.source.dropFirst(5)) : model.source)
        store.undoable(String(localized: "Added \(p.name) to your Hit list")) { store.setHitList(p, on: true) }
        LinkPlaces.say(model.link, p)
        model.settled()
        dismiss()
    }
}
#endif
