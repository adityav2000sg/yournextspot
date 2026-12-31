import SwiftUI
import MapKit
import WebKit

// MARK: - Talked about: what a city's food press has been writing about lately
// The server reads food blogs and press for each city (names, a one-line note and a link back); the phone finds each
// name on Apple Maps, keeps the ones really in that city, and drops brands you've already been to.

@MainActor
final class TalkedAbout: ObservableObject {
    static let shared = TalkedAbout()

    struct Item: Decodable, Hashable {
        let name: String; let area: String?; let kind: String?; let why: String?; let signature: String?
        let aesthetic: Int?; let articles: Int?; let sources: Int?; let line: String?
        struct Top: Decodable, Hashable { let source: String; let title: String; let url: String; let publishedAt: String? }
        let top: Top?
    }
    private struct Out: Decodable { let city: String; let covered: Bool; let places: [Item] }

    struct Found: Identifiable, Hashable {
        let place: Place
        let item: Item
        let mapItem: MKMapItem
        var id: String { place.id }
        static func == (a: Found, b: Found) -> Bool { a.place.id == b.place.id }
        func hash(into h: inout Hasher) { h.combine(place.id) }
    }

    @Published private(set) var found: [String: [Found]] = [:]   // by city
    private var fetchedAt: [String: Date] = [:]
    private var loading = Set<String>()

    /// Places for a city, resolved on Apple Maps. Cached for 6 hours.
    func load(city: City, store: Store, force: Bool = false) async {
        let key = city.id
        guard !key.isEmpty, API.token != nil, !AppConfig.demo, !loading.contains(key) else { return }
        if let t = fetchedAt[key], Date.now.timeIntervalSince(t) < (force ? 60 : 6 * 3600) { return }
        loading.insert(key); defer { loading.remove(key) }
        guard let out: Out = try? await API.call("GET", "/recs/buzz", query: ["city": city.name, "limit": "20"]) else { return }
        fetchedAt[key] = .now
        guard out.covered else { found[key] = []; return }
        let region = MKCoordinateRegion(center: city.center, span: .init(latitudeDelta: max(city.span * 3, 0.3), longitudeDelta: max(city.span * 3, 0.3)))
        let been = Set(store.visits.map { Outlet.key($0.place) })
        var out2: [Found] = []
        for it in out.places {
            guard let m = await Self.resolve(it, in: region) else { continue }
            let p = Place(item: m)
            guard p.cityKey == city.id || city.id.isEmpty, !been.contains(Outlet.key(p)), !out2.contains(where: { Outlet.same($0.place, p) }) else { continue }
            out2.append(Found(place: p, item: it, mapItem: m))
        }
        found[key] = out2
    }

    func places(in city: City) -> [Found] { found[city.id] ?? [] }

    private static func resolve(_ it: Item, in region: MKCoordinateRegion) async -> MKMapItem? {
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = [it.name, it.area ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
        req.resultTypes = .pointOfInterest
        req.region = region
        guard let items = try? await MKLocalSearch(request: req).start().mapItems else { return nil }
        return items.prefix(5).first { m in
            guard let n = m.name else { return false }
            return HistoryImport.similarity(it.name, n) >= 0.6 || HistoryImport.similarity(n, it.name) >= 0.6
        }
    }

    /// "Eatbook · 3 days ago"
    static func credit(_ t: Item.Top?) -> String? {
        guard let t else { return nil }
        guard let s = t.publishedAt, let d = ISO8601DateFormatter.withFractions.date(from: s) ?? ISO8601DateFormatter().date(from: s) else { return t.source }
        return "\(t.source), \(d.formatted(.relative(presentation: .named)))"
    }
}

extension ISO8601DateFormatter {
    static let withFractions: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
}

/// Home: a shelf of places the city's food press is talking about.
struct TalkedAboutShelf: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var talked = TalkedAbout.shared
    @State private var article: URL?

    var body: some View {
        let items = talked.places(in: store.city)
        // A stack, not a Group: an empty Group isn't there, so its task never ran and this never loaded by itself.
        VStack(alignment: .leading, spacing: 0) {
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    EmberTitle(title: String(localized: "\(locCity(store.city.name))'s talking about")).padding(.bottom, 8)
                    ForEach(Array(items.prefix(5).enumerated()), id: \.element.id) { i, f in
                        if i > 0 { Hairline() }
                        row(f)
                    }
                }
                .padding(.horizontal, Theme.margin)
            }
        }
        .task(id: store.city.id) { await talked.load(city: store.city, store: store) }
        .sheet(item: Binding(get: { article.map(WebPage.init) }, set: { article = $0?.url })) { SafariView(url: $0.url).ignoresSafeArea() }
    }

    /// A headline row: who wrote it and when, the headline in Bricolage, and the spot's photo.
    private func row(_ f: TalkedAbout.Found) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                if let credit = TalkedAbout.credit(f.item.top), let s = f.item.top?.url, let url = URL(string: s) {
                    Button { article = url } label: {
                        Text(credit).scaledFont(13, .semibold, cap: 1.5).foregroundStyle(Ember.link).lineLimit(1)
                    }
                    .buttonStyle(.textLink)
                    .accessibilityHint("Opens the article")
                }
                ZoomLink(value: Route.place(f.place)) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(f.item.top?.title ?? f.place.name).typo(.group).foregroundStyle(Ember.ink)
                            .lineLimit(3).multilineTextAlignment(.leading)
                        if f.item.top != nil {
                            Text(f.place.name).font(Typo.secondary).foregroundStyle(Ember.ink2).lineLimit(4)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.row)
            }
            ZoomLink(value: Route.place(f.place)) {
                PlaceThumb(place: f.place, item: f.mapItem, size: CGSize(width: 180, height: 160), corner: 16).frame(width: 80, height: 72)
            }
            .buttonStyle(.pressable)
        }
        .padding(.vertical, 16)
    }
}

// MARK: - What people are saying (live from Google Search, for this person only, never stored)

struct WordOnTheStreet: View {
    let place: Place
    @State private var state: Phase = .idle
    @State private var open: URL?

    enum Phase { case idle, loading, done(Word), failed(String) }
    struct Word: Decodable {
        let found: Bool; let love: String; let order: String; let headsUp: String; let vibe: String
        struct Source: Decodable, Hashable { let title: String; let uri: String }
        let sources: [Source]; let searchHtml: String?
    }
    private struct Req: Encodable { let name, area, city, kind: String }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch state {
            case .idle:
                // A hairline row, like the spot page's others: tap to read what people are saying.
                Button { Task { await fetch() } } label: {
                    HStack {
                        Text("What people are saying").font(.system(.body)).foregroundStyle(Ember.ink2)
                        Spacer()
                        Text("Read").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.link)
                        Image(systemName: "chevron.right").scaledFont(12, .bold, cap: 1.35).foregroundStyle(Ember.ink3)
                    }
                    .padding(.vertical, 16)
                }
                .buttonStyle(.row)
            case .loading:
                VStack(alignment: .leading, spacing: 8) {
                    Text("Reading reviews, blogs and posts…").font(Typo.secondary).foregroundStyle(Ember.ink2)
                    ForEach([1.0, 0.8, 0.6], id: \.self) { w in
                        Shimmer().frame(height: 12).frame(maxWidth: .infinity, alignment: .leading)
                            .scaleEffect(x: w, anchor: .leading).clipShape(Capsule())
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            case .failed(let msg):
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(msg).font(Typo.secondary).foregroundStyle(Ember.ink2)
                    Spacer(minLength: 0)
                    Button("Try again") { Task { await fetch() } }
                        .font(Typo.secondary.weight(.semibold)).foregroundStyle(Ember.link)
                }
            case .done(let w):
                if !w.found {
                    Text("Couldn't find much on this one yet.").font(Typo.secondary).foregroundStyle(Ember.ink2)
                } else {
                    Text("What people are saying").typo(.group)
                    line(String(localized: "Loved for"), w.love); line(String(localized: "Order"), w.order); line(String(localized: "Heads-up"), w.headsUp); line(String(localized: "Vibe"), w.vibe)
                    if !w.sources.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(w.sources.prefix(3), id: \.self) { s in
                                if let u = URL(string: s.uri) {
                                    Button { open = u } label: {
                                        Label(s.title, systemImage: "link").font(Typo.caption).lineLimit(1).foregroundStyle(Ember.link)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                // Google's search suggestions, shown exactly as given (required with grounded results).
                if let html = w.searchHtml, !html.isEmpty { SearchSuggestions(html: html) { open = $0 } }
            }
        }
        .padding(state.isIdle ? 0 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.clear, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .sheet(item: Binding(get: { open.map(WebPage.init) }, set: { open = $0?.url })) { SafariView(url: $0.url).ignoresSafeArea() }
    }

    @ViewBuilder private func line(_ label: String, _ text: String) -> some View {
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(label).font(Typo.caption.weight(.semibold)).foregroundStyle(Ember.ink2)
                Text(text).font(Typo.body).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func fetch() async {
        if case .loading = state { return }
        state = .loading
        do {
            // A live search and a read of what it finds can take a while, so this one waits longer than most.
            let w: Word = try await API.call("POST", "/recs/word", body: Req(name: place.name, area: place.area, city: place.city, kind: place.experience.rawValue), timeout: 50)
            withAnimation(Weight.settle) { state = .done(w) }
        } catch let e as APIError {
            // A timeout reads as "offline" elsewhere; here it just means the search took too long.
            if case .server(let m) = e { state = .failed(m) } else if case .offline = e { state = .failed(String(localized: "That took too long. Try again in a moment.")) } else { state = .failed(e.errorDescription ?? String(localized: "Couldn't check right now.")) }
        } catch {
            state = .failed(String(localized: "Couldn't check right now."))
        }
    }
}

private extension WordOnTheStreet.Phase {
    var isIdle: Bool { if case .idle = self { return true }; return false }
}

/// Google's search suggestions chips, rendered as given, sized to their content, taps open in Safari.
struct SearchSuggestions: View {
    let html: String
    var onOpen: (URL) -> Void
    @State private var height: CGFloat = 44
    var body: some View {
        SuggestionsWeb(html: html, height: $height, onOpen: onOpen).frame(height: height)
    }
}

private struct SuggestionsWeb: UIViewRepresentable {
    let html: String
    @Binding var height: CGFloat
    var onOpen: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        let w = WKWebView(frame: .zero, configuration: cfg)
        w.navigationDelegate = context.coordinator
        w.scrollView.isScrollEnabled = false
        w.isOpaque = false
        w.backgroundColor = .clear
        w.loadHTMLString("<html><head><meta name='viewport' content='width=device-width, initial-scale=1'><style>body{margin:0;background:transparent}</style></head><body>\(html)</body></html>", baseURL: nil)
        return w
    }
    func updateUIView(_ w: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let parent: SuggestionsWeb
        init(_ p: SuggestionsWeb) { parent = p }
        func webView(_ w: WKWebView, didFinish navigation: WKNavigation!) {
            w.evaluateJavaScript("document.body.scrollHeight") { h, _ in
                if let h = h as? CGFloat { DispatchQueue.main.async { self.parent.height = max(20, h) } }
            }
        }
        func webView(_ w: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .linkActivated, let u = action.request.url {
                parent.onOpen(u); decisionHandler(.cancel)
            } else { decisionHandler(.allow) }
        }
    }
}
