#if !APPCLIP
import SwiftUI
import MapKit
import Vision
import ImageIO

// MARK: - Where a Hit list spot came from ("From TikTok")

/// Kept on this phone by place id: the server's list items have no room for it. Shown on Hit list rows.
enum SavedFrom {
    private static let key = "savedFrom"
    static func text(_ placeID: String) -> String? { (UserDefaults.standard.dictionary(forKey: key) as? [String: String])?[placeID] }
    static func set(_ placeID: String, _ text: String) {
        var all = UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
        all[placeID] = text
        // A few hundred at most: the oldest reasons matter least, and nobody misses them.
        if all.count > 400 { all.removeValue(forKey: all.keys.first { $0 != placeID }!) }
        UserDefaults.standard.set(all, forKey: key)
    }
}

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
            let items = ((try? await MKLocalSearch(request: r).start().mapItems) ?? []).filter { !Surprise.isJunk($0.name ?? "") }
            // The one that carries the name, then Apple's order.
            let sorted = items.filter { PlaceSearch.sameName($0.name, name) } + items.filter { !PlaceSearch.sameName($0.name, name) }.prefix(1)
            for i in sorted where !found.contains(where: { PlaceSearch.sameVenue($0, i) }) { found.append(i) }
            if found.count >= 3 { break }
        }
        return Array(found.prefix(3))
    }

    // Google Maps and Apple Maps links carry the name (and often the spot) in the link itself.
    struct MapsHint { var name: String; var near: CLLocationCoordinate2D? }
    static func mapsHint(_ url: URL) async -> MapsHint? {
        var url = url
        let host0 = url.host()?.lowercased() ?? ""
        if ["maps.app.goo.gl", "goo.gl"].contains(where: { host0.contains($0) }) {
            var req = URLRequest(url: url, timeoutInterval: 6)
            req.httpMethod = "HEAD"
            if let (_, resp) = try? await URLSession.shared.data(for: req), let u = resp.url { url = u }
        }
        let host = url.host()?.lowercased() ?? ""
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func item(_ n: String) -> String? { q.first { $0.name == n }?.value }
        func coord(_ s: String) -> CLLocationCoordinate2D? {
            let n = s.split(separator: ",").prefix(2).compactMap { Double($0) }
            guard n.count == 2, abs(n[0]) <= 90, abs(n[1]) <= 180 else { return nil }
            return .init(latitude: n[0], longitude: n[1])
        }
        if host.contains("maps.apple") {
            guard let name = item("q") ?? item("name") else { return nil }
            return MapsHint(name: name, near: item("ll").flatMap(coord) ?? item("coordinate").flatMap(coord))
        }
        if host.contains("google") {
            let parts = url.pathComponents
            var name = ""
            if let i = parts.firstIndex(of: "place"), parts.count > i + 1 { name = parts[i + 1].replacingOccurrences(of: "+", with: " ") }
            if name.isEmpty { name = item("q") ?? item("query") ?? "" }
            guard !name.isEmpty else { return nil }
            let at = parts.first { $0.hasPrefix("@") }.map { String($0.dropFirst()) }
            return MapsHint(name: name.removingPercentEncoding ?? name, near: at.flatMap(coord) ?? item("ll").flatMap(coord))
        }
        return nil
    }

    /// When the server's reader can't help: the page's own title (og:title, then <title>).
    static func pageTitle(_ url: URL) async -> String? {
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
        // The next one after the sheet has gone.
        if !queue.isEmpty { Task { try? await Task.sleep(for: .seconds(0.6)); next() } }
    }

    private func find(_ t: SharedThing) async {
        phase = .reading; caption = nil; city = nil
        let url = t.url.flatMap(URL.init(string:))
        source = SpotFinder.source(url: url, image: t.image != nil)
        var names: [String] = []
        var near: CLLocationCoordinate2D?
        if let url {
            if let hint = await SpotFinder.mapsHint(url) {
                names = [hint.name]; near = hint.near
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
        guard !names.isEmpty else { phase = .nothing; return }
        if near == nil { near = await SpotFinder.centre(city: city, store: Store.shared) }
        let items = await SpotFinder.search(names, near: near)
        guard current?.id == t.id else { return }
        phase = items.isEmpty ? .nothing : .found(items)
    }

    /// A name typed by hand when nothing matched.
    func search(_ name: String) async {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        phase = .reading
        let near = await SpotFinder.centre(city: city, store: Store.shared)
        let items = await SpotFinder.search([n], near: near)
        phase = items.isEmpty ? .nothing : .found(items)
    }

    #if DEBUG
    /// -shareIn demo: the confirm sheet with three made-up matches, no network. -shareIn <link or text>: the real thing.
    func seedDemo(_ value: String) {
        if value == "demo" {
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
        } else {
            let isURL = URL(string: value)?.scheme?.hasPrefix("http") == true
            queue.append(SharedThing(url: isURL ? value : nil, text: isURL ? nil : value))
            next()
        }
    }
    #endif
}

struct ShareInSheet: View {
    @EnvironmentObject var store: Store
    @ObservedObject var model = ShareIn.shared
    @Environment(\.dismiss) private var dismiss
    @State private var picked = 0
    @State private var typed = ""
    @State private var searching = false
    @FocusState private var typing: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    Text(model.source).font(.subheadline.weight(.semibold)).foregroundStyle(Ember.kicker)
                    Spacer()
                    CloseButton { dismiss() }
                }
                content.transition(.opacity)
            }
            .padding(.horizontal, Theme.margin).padding(.top, 20).padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.ground)
        .animation(.easeOut(duration: 0.25), value: model.phase)
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.ground)
        .onChange(of: model.phase) { _, _ in picked = 0; searching = false }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .reading:
            VStack(alignment: .leading, spacing: 14) {
                Text("Finding the spot…").font(Typo.display(28)).foregroundStyle(Ember.ink)
                captionLine
                ProgressView().tint(Ember.ink)
            }
        case .found(let items):
            VStack(alignment: .leading, spacing: 16) {
                Text(items.count == 1 ? "Is this the one?" : "Which one is it?").font(Typo.display(28)).foregroundStyle(Ember.ink)
                captionLine
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                        if i > 0 { Hairline().padding(.leading, 16) }
                        matchRow(item, on: i == picked) { picked = i }
                    }
                }
                .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                .sensoryFeedback(.selection, trigger: picked)
                let p = Place(item: items[min(picked, items.count - 1)])
                let saved = store.wantToGo.contains(p)
                EmberButton(title: saved ? "Already on your Hit list" : "I want to go", icon: saved ? "checkmark" : "plus") { add(p) }
                    .disabled(saved)
                    .padding(.top, 4)
                Button("None of these") { withAnimation(.easeOut(duration: 0.2)) { searching = true }; typing = true }
                    .buttonStyle(.textLink).frame(maxWidth: .infinity, minHeight: 44)
                if searching { searchField }
            }
        case .nothing:
            VStack(alignment: .leading, spacing: 14) {
                Text("Couldn't spot a place in that.").font(Typo.display(28)).foregroundStyle(Ember.ink)
                captionLine
                Text("Type the name and we'll look it up.").font(.body).foregroundStyle(Ember.ink2)
                searchField
            }
        }
    }

    @ViewBuilder private var captionLine: some View {
        if let c = model.caption, !c.isEmpty {
            Text(c).font(.subheadline).foregroundStyle(Ember.ink2).lineLimit(3)
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            TextField("Restaurant, café or bar", text: $typed)
                .focused($typing).submitLabel(.search).autocorrectionDisabled()
                .padding(.horizontal, 16).frame(minHeight: 48)
                .emberSurface(Capsule())
                .onSubmit { Task { await model.search(typed) } }
            GlassButton(title: "Search", height: 48) { Task { await model.search(typed) } }
                .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func matchRow(_ item: MKMapItem, on: Bool, tap: @escaping () -> Void) -> some View {
        let p = Place(item: item)
        return Button(action: tap) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.name).font(.headline).foregroundStyle(Ember.ink).lineLimit(2)
                    Text([p.experience.single, (p.areaName ?? p.area).ifEmpty(p.city)].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(Ember.ink2).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(on ? Ember.ember : Ember.ink3)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(minHeight: 56)
        }
        .buttonStyle(.row)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func add(_ p: Place) {
        SavedFrom.set(p.id, model.source)
        store.undoable("Added \(p.name) to your Hit list") { store.setHitList(p, on: true) }
        dismiss()
    }
}
#endif
