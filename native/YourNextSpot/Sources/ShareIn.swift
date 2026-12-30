#if !APPCLIP
import SwiftUI
import MapKit
import Vision
import ImageIO

// MARK: - Finding the place in what was shared

/// POST /links/read: the server reads a TikTok, Instagram or web page and pulls out what look like place names.
struct LinkRead: Decodable {
    var kind: String?
    var caption: String
    var author: String?
    var thumbnail: String?
    var names: [String]
    var city: String?
}

enum SpotFinder {
    /// "From TikTok", "From Instagram", "From eater.com", "From a screenshot".
    static func source(url: URL?, kind: String? = nil, image: Bool = false) -> String {
        if let kind { if kind == "tiktok" { return "From TikTok" }; if kind == "instagram" { return "From Instagram" } }
        guard let host = url?.host()?.lowercased() else { return image ? "From a screenshot" : "From a note" }
        if host.contains("tiktok") { return "From TikTok" }
        if host.contains("instagram") || host == "instagr.am" { return "From Instagram" }
        if host.contains("google") || host.contains("goo.gl") { return "From Google Maps" }
        if host.contains("maps.apple") { return "From Apple Maps" }
        let bare = host.replacingOccurrences(of: "www.", with: "").replacingOccurrences(of: "m.", with: "", options: .anchored)
        return "From \(bare)"
    }

    /// A source as it's shown. `source` itself stays in English: it's kept with the spot.
    static func shown(_ source: String) -> String {
        if source == "From a screenshot" { return String(localized: "From a screenshot") }
        if source == "From a note" { return String(localized: "From a note") }
        return source.hasPrefix("From ") ? String(localized: "From \(String(source.dropFirst(5)))") : loc(source)
    }

    /// Instagram, Facebook and Threads don't let apps read their pages, so Chili never opens one: from there, it goes by the
    /// words that came with the link, a screenshot, or the name you type.
    static func isMeta(_ url: URL) -> Bool {
        let h = url.host()?.lowercased() ?? ""
        return ["instagram.com", "instagr.am", "ig.me", "facebook.com", "fb.com", "fb.watch", "fb.me", "threads.net", "threads.com"]
            .contains { h == $0 || h.hasSuffix("." + $0) }
    }

    /// Words a caption uses that are never a place's name.
    private static let stop: Set<String> = ["the", "a", "best", "top", "my", "new", "this", "food", "foodie", "eats", "date night", "must try",
        "hidden gem", "brunch", "coffee", "cafe", "café", "bar", "bars", "restaurant", "restaurants", "spot", "spots", "fyp", "foryou",
        "viral", "tiktok", "reels", "instagram", "menu", "open", "hours", "follow", "like", "share", "comment", "save", "link in bio",
        "delivery", "order", "book", "reservations", "today", "tonight", "welcome", "thank you", "thanks"]

    private static func tidy(_ s: some StringProtocol) -> String? {
        var t = String(s)
        t = t.unicodeScalars.filter { !($0.properties.isEmoji && $0.value > 0x2000) }.map(String.init).joined()
        t = t.replacingOccurrences(of: "#", with: " ").replacingOccurrences(of: "_", with: " ")
        t = t.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        t = t.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespaces).subtracting(CharacterSet(charactersIn: "&'")))
        guard (2...48).contains(t.count), t.rangeOfCharacter(from: .letters) != nil, !stop.contains(t.lowercased()) else { return nil }
        // A sentence isn't a name.
        guard t.split(separator: " ").count <= 6 else { return nil }
        return t
    }

    /// Likely place names in a caption or a page title, best first: after a pin, after "at", @handles, then short lines.
    static func names(in raw: String) -> [String] {
        var out: [String] = []
        func add(_ s: some StringProtocol) {
            guard let t = tidy(s), !out.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) else { return }
            out.append(t)
        }
        let breaks = CharacterSet(charactersIn: "\n|•·,;!?()[]")
        // "📍 Burnt Ends, Dempsey"
        for part in raw.components(separatedBy: "📍").dropFirst() {
            if let first = part.components(separatedBy: breaks).first { add(first) }
        }
        // "dinner at Candlenut in Dempsey": the capitalised words after "at" or "@ ".
        if let re = try? NSRegularExpression(pattern: "(?:\\bat|@)\\s+((?:[A-Z0-9][\\w'&.-]*\\s?){1,5})") {
            for m in re.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)) {
                if let r = Range(m.range(at: 1), in: raw) { add(raw[r]) }
            }
        }
        // @burntends.sg
        if let re = try? NSRegularExpression(pattern: "@([A-Za-z0-9_.]{3,30})") {
            for m in re.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)) {
                if let r = Range(m.range(at: 1), in: raw) {
                    var h = String(raw[r]).replacingOccurrences(of: ".", with: " ")
                    for tail in [" sg", " ldn", " nyc", " official", " restaurant", " bar", " cafe"] where h.lowercased().hasSuffix(tail) { h = String(h.dropLast(tail.count)) }
                    add(h)
                }
            }
        }
        // Short lines (a page title, a screenshot's lines), each on its own.
        for line in raw.components(separatedBy: breaks) { add(line) }
        return Array(out.prefix(6))
    }

    /// The lines in a screenshot, biggest text first: a shopfront's or a post's name is usually the largest thing on it.
    static func read(image url: URL) async -> [String] {
        await Task.detached(priority: .userInitiated) {
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return [] }
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = true
            try? VNImageRequestHandler(cgImage: cg).perform([req])
            let lines = (req.results ?? []).compactMap { o -> (String, CGFloat)? in
                guard let t = o.topCandidates(1).first, t.confidence > 0.4 else { return nil }
                return (t.string, o.boundingBox.height)
            }
            return lines.sorted { $0.1 > $1.1 }.map(\.0)
        }.value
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

    /// When the server's reader can't help: the page's own title (og:title, then <title>).
    static func pageTitle(_ url: URL) async -> String? {
        guard !isMeta(url) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 6)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: req), let html = String(data: data.prefix(300_000), encoding: .utf8) else { return nil }
        func grab(_ pattern: String) -> String? {
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let m = re.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)), let r = Range(m.range(at: 1), in: html) else { return nil }
            return String(html[r])
        }
        var t = grab("<meta[^>]+property=\"og:title\"[^>]+content=\"([^\"]+)\"") ?? grab("<title>([^<]+)</title>")
        for cut in [" • Instagram", " | TikTok", " on Instagram", " - Google Maps", " | "] {
            if let r = t?.range(of: cut) { t = String(t![..<r.lowerBound]) }
        }
        return t.map { $0.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&quot;", with: "\"") }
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
        queue += ShareInbox.drain().filter { t in t.id != current?.id && !queue.contains(t) }
        if current == nil { next() }
    }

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
        if !queue.isEmpty { Task { try? await Task.sleep(for: .seconds(0.6)); next() } }
    }

    /// "I've been": the log card for it, once this sheet is out of the way.
    func log(_ p: Place) { logNext = p }
    /// Sent to them: their chat, once this sheet is out of the way.
    func talk(to f: Friend) { talkNext = f }

    private func find(_ t: SharedThing) async {
        phase = .reading; caption = nil; city = nil; linkOnly = false
        let url = t.url.flatMap(URL.init(string:))
        source = SpotFinder.source(url: url, image: t.image != nil)
        var names: [String] = []
        var near: CLLocationCoordinate2D?
        if let url {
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
                city = r.city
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
                asking(title: model.linkOnly ? String(localized: "Which place is it?") : String(localized: "Couldn't spot a place in that."),
                       text: model.linkOnly ? String(localized: "Only the link came across, not the words. Type the name here, or share a screenshot of the post and Chili reads it off that.")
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
                } else {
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
        dismiss()
    }
}
#endif
