import SwiftUI
import MapKit

// MARK: - Guide progress: "6 of Asia's 50 Best Bars". The server matches your visits against each published list
// (GET /guides/progress); one list in full, in its own order, comes from GET /guides/progress/:id.
// In demo mode both are made up from the sample spots.

@MainActor
final class GuideProgress: ObservableObject {
    static let shared = GuideProgress()

    struct Book: Decodable, Identifiable, Hashable {
        let id: String
        let title: String
        let kind: String
        let year: Int?
        let url: String?
        let total: Int
        let been: Int
        let cities: [String]
        let cityCount: Int
        let yours: Bool
        let lastTick: Date?

        init(id: String, title: String, kind: String, year: Int?, total: Int, been: Int, cities: [String], yours: Bool, lastTick: Date? = nil) {
            self.id = id; self.title = title; self.kind = kind; self.year = year; url = nil
            self.total = total; self.been = been; self.cities = cities; cityCount = cities.count; self.yours = yours; self.lastTick = lastTick
        }

        private enum K: String, CodingKey { case id, title, kind, year, url, total, been, cities, cityCount, yours, lastTick }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            id = try c.decode(String.self, forKey: .id)
            title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? "Guide"
            kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? "restaurant"
            year = try? c.decodeIfPresent(Int.self, forKey: .year)
            url = try? c.decodeIfPresent(String.self, forKey: .url)
            total = max(0, (try? c.decodeIfPresent(Int.self, forKey: .total)) ?? 0)
            been = max(0, (try? c.decodeIfPresent(Int.self, forKey: .been)) ?? 0)
            cities = (try? c.decodeIfPresent([String].self, forKey: .cities)) ?? []
            cityCount = (try? c.decodeIfPresent(Int.self, forKey: .cityCount)) ?? cities.count
            yours = (try? c.decodeIfPresent(Bool.self, forKey: .yours)) ?? false
            lastTick = try? c.decodeIfPresent(Date.self, forKey: .lastTick)
        }

        var experience: Experience { Experience(rawValue: kind) ?? .restaurant }
        var share: Double { total > 0 ? min(1, Double(been) / Double(total)) : 0 }
        /// "Singapore, Tokyo and 12 more"
        var reach: String {
            guard !cities.isEmpty else { return experience.name }
            let more = cityCount - cities.count
            if more > 0 { return cities.joined(separator: ", ") + " and \(more) more" }
            return cities.count > 1 ? cities.dropLast().joined(separator: ", ") + " and " + cities.last! : cities[0]
        }
    }

    struct Row: Decodable, Identifiable, Hashable {
        let name: String
        let city: String
        let rank: Int?
        let kind: String
        let been: Bool
        let firstAt: Date?
        var id: String { "\(rank ?? 0)|\(name)|\(city)" }

        init(_ name: String, _ city: String, _ rank: Int?, _ kind: String, been: Bool = false) {
            self.name = name; self.city = city; self.rank = rank; self.kind = kind; self.been = been
            firstAt = been ? Calendar.current.date(byAdding: .day, value: -(name.count * 7), to: .now) : nil
        }
        private enum K: String, CodingKey { case name, city, rank, kind, been, firstAt }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
            city = (try? c.decodeIfPresent(String.self, forKey: .city)) ?? ""
            rank = try? c.decodeIfPresent(Int.self, forKey: .rank)
            kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? "restaurant"
            been = (try? c.decodeIfPresent(Bool.self, forKey: .been)) ?? false
            firstAt = try? c.decodeIfPresent(Date.self, forKey: .firstAt)
        }
        var experience: Experience { Experience(rawValue: kind) ?? .restaurant }
    }

    struct Detail: Decodable {
        let book: Book
        let places: [Row]
        private enum K: String, CodingKey { case book, places }
        init(book: Book, places: [Row]) { self.book = book; self.places = places }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            book = try c.decode(Book.self, forKey: .book)
            places = ((try? c.decodeIfPresent([Lossy<Row>].self, forKey: .places)) ?? []).compactMap(\.value).filter { !$0.name.isEmpty }
        }
    }

    /// One bad entry doesn't sink the list.
    private struct Lossy<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    @Published private(set) var books: [Book] = []
    @Published private(set) var loaded = false
    private var details: [String: Detail] = [:]
    private var fetchedAt: Date = .distantPast

    /// Sign-out: these were the last person's ticks.
    func reset() { books = []; loaded = false; details = [:]; fetchedAt = .distantPast }

    func load(force: Bool = false) async {
        if AppConfig.demo { books = Self.demoBooks; loaded = true; return }
        guard API.token != nil else { return }
        if !force, loaded, Date.now.timeIntervalSince(fetchedAt) < 300 { return }
        struct R: Decodable {
            let guides: [Book]
            private enum K: String, CodingKey { case guides }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: K.self)
                guides = ((try? c.decodeIfPresent([Lossy<Book>].self, forKey: .guides)) ?? []).compactMap(\.value)
            }
        }
        let who = Store.shared.owner
        guard let r: R = try? await API.call("GET", "/guides/progress"), Store.shared.owner == who else { return }
        books = r.guides
        loaded = true
        fetchedAt = .now
        details = [:]
    }

    func detail(_ id: String) async throws -> Detail {
        if AppConfig.demo { return Self.demoDetail(id) }
        if let d = details[id] { return d }
        let path = "/guides/progress/" + (id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)
        let d: Detail = try await API.call("GET", path)
        details[id] = d
        return d
    }

    /// The guides worth a card: ones you've started, then ones in your cities. Optionally one kind only.
    func featured(_ kind: Experience?) -> [Book] {
        books.filter { (kind == nil || $0.experience == kind) && ($0.been > 0 || $0.yours) }
    }
    func rest(_ kind: Experience?) -> [Book] {
        books.filter { (kind == nil || $0.experience == kind) && !($0.been > 0 || $0.yours) }
    }

    /// Apple Maps for a guide place by name and city: the spot page needs a real place.
    static func find(_ row: Row) async -> Place? {
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = row.city.isEmpty ? row.name : "\(row.name), \(row.city)"
        req.resultTypes = .pointOfInterest
        guard let items = try? await MKLocalSearch(request: req).start().mapItems, !items.isEmpty else { return nil }
        let best = items.prefix(5).max { a, b in
            HistoryImport.similarity(row.name, a.name ?? "") < HistoryImport.similarity(row.name, b.name ?? "")
        }
        guard let m = best, HistoryImport.similarity(row.name, m.name ?? "") >= 0.5 || HistoryImport.similarity(m.name ?? "", row.name) >= 0.5 else { return nil }
        var p = Place(item: m)
        p.experience = row.experience
        return p
    }

    // MARK: Demo

    private static let demoBars: [(String, String)] = [
        ("Bar Leone", "Hong Kong"), ("Zest", "Seoul"), ("Jigger & Pony", "Singapore"), ("Coa", "Hong Kong"),
        ("Sago House", "Singapore"), ("Mostly Harmless", "Hong Kong"), ("Atlas", "Singapore"), ("BKK Social Club", "Bangkok"),
        ("Argo", "Hong Kong"), ("Bar Benfiddich", "Tokyo"), ("Analogue Initiative", "Singapore"), ("Penicillin", "Hong Kong"),
        ("The Cocktail Club", "Jakarta"), ("Mahaniyom", "Bangkok"), ("Nutmeg & Clove", "Singapore"), ("The SG Club", "Tokyo"),
        ("Bar Trigona", "Kuala Lumpur"), ("Caretaker", "Seoul"), ("Hope & Sesame", "Guangzhou"), ("Virtù", "Tokyo"),
    ]
    private static let demoRestaurants: [(String, String)] = [
        ("Sézanne", "Tokyo"), ("Gaggan", "Bangkok"), ("Odette", "Singapore"), ("Florilège", "Tokyo"), ("Burnt Ends", "Singapore"),
        ("Den", "Tokyo"), ("Le Du", "Bangkok"), ("Mingles", "Seoul"), ("Nusara", "Bangkok"), ("Potong", "Bangkok"),
        ("The Chairman", "Hong Kong"), ("Labyrinth", "Singapore"), ("Meta", "Singapore"), ("Wing", "Hong Kong"),
        ("Sorn", "Bangkok"), ("La Cime", "Osaka"), ("Born", "Singapore"), ("Narisawa", "Tokyo"),
    ]
    private static let demoCoffee: [(String, String)] = [
        ("Common Man Coffee Roasters", "Singapore"), ("Tiong Bahru Bakery", "Singapore"), ("Nylon Coffee Roasters", "Singapore"),
        ("Glyph Supply Co", "Singapore"), ("Apartment Coffee", "Singapore"), ("Chye Seng Huat Hardware", "Singapore"),
        ("Atlas Coffeehouse", "Singapore"), ("Homeground Coffee Roasters", "Singapore"), ("Alchemist", "Singapore"), ("Tanamera", "Singapore"),
    ]

    /// Outside Singapore's demo, a coffee guide for its London, New York and Tokyo spots.
    private static let demoWorldCoffee: [(String, String)] = [
        ("Koffee Mameya", "Tokyo"), ("Fuglen Tokyo", "Tokyo"), ("Onibus Coffee", "Tokyo"), ("Glitch Coffee", "Tokyo"),
        ("Prufrock Coffee", "London"), ("Monmouth Coffee", "London"), ("Origin Coffee", "London"),
        ("Devoción", "New York"), ("Sey Coffee", "New York"), ("Abraço", "New York"),
    ]

    private static let demoBooks: [Book] = [
        Book(id: "asia-bars-2026", title: "Asia's 50 Best Bars 2026", kind: "bar", year: 2026, total: 50, been: DemoSpots.singapore ? 2 : 1,
             cities: ["Hong Kong", "Singapore", "Tokyo"], yours: true, lastTick: Calendar.current.date(byAdding: .day, value: -4, to: .now)),
        DemoSpots.singapore
            ? Book(id: "sg-coffee-2026", title: "Singapore's best coffee 2026", kind: "coffee", year: 2026, total: 10, been: 2,
                   cities: ["Singapore"], yours: true, lastTick: Calendar.current.date(byAdding: .day, value: -6, to: .now))
            : Book(id: "world-coffee-2026", title: "Coffee worth the trip 2026", kind: "coffee", year: 2026, total: 10, been: 2,
                   cities: ["Tokyo", "London", "New York"], yours: true, lastTick: Calendar.current.date(byAdding: .day, value: -6, to: .now)),
        Book(id: "asia-restaurants-2026", title: "Asia's 50 Best Restaurants 2026", kind: "restaurant", year: 2026, total: 50, been: 0,
             cities: ["Tokyo", "Bangkok", "Singapore"], yours: true),
        Book(id: "world-restaurants-2026", title: "The World's 50 Best Restaurants 2026", kind: "restaurant", year: 2026, total: 50, been: 0,
             cities: ["Lima", "Copenhagen", "Paris"], yours: false),
        Book(id: "world-bars-2026", title: "The World's 50 Best Bars 2026", kind: "bar", year: 2026, total: 50, been: 0,
             cities: ["Barcelona", "London", "Mexico City"], yours: false),
        Book(id: "north-america-bars-2026", title: "North America's 50 Best Bars 2026", kind: "bar", year: 2026, total: 50, been: 0,
             cities: ["New York", "Mexico City", "Toronto"], yours: false),
    ]

    private static func demoDetail(_ id: String) -> Detail {
        let book = demoBooks.first { $0.id == id } ?? demoBooks[0]
        let names: [(String, String)], been: Set<String>
        switch book.kind {
        case "bar": names = book.id == "asia-bars-2026" ? demoBars : []; been = DemoSpots.singapore ? ["Jigger & Pony", "Atlas"] : ["Bar Benfiddich"]
        case "coffee":
            names = DemoSpots.singapore ? demoCoffee : demoWorldCoffee
            been = DemoSpots.singapore ? ["Common Man Coffee Roasters", "Atlas Coffeehouse"] : ["Fuglen Tokyo", "Koffee Mameya"]
        default: names = book.id == "asia-restaurants-2026" ? demoRestaurants : []; been = []
        }
        let rows = names.enumerated().map { i, n in Row(n.0, n.1, book.kind == "coffee" ? nil : i + 1, book.kind, been: been.contains(n.0)) }
        return Detail(book: book, places: rows)
    }
}

// MARK: - On the Passport

/// "Guides": a card per guide you've started or that covers your cities, then a row for all the others.
struct PassportGuides: View {
    let filter: Experience?
    @ObservedObject private var guides = GuideProgress.shared
    @State private var taps = 0

    var body: some View {
        let cards = guides.featured(filter)
        let rest = guides.rest(filter)
        if !cards.isEmpty || !rest.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                EmberTitle(title: "Guides")
                    .accessibilityAddTraits(.isHeader)
                Text("The lists critics swear by, and how many you've ticked off.")
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 10) {
                    ForEach(cards) { b in
                        NavigationLink(value: Route.guide(b)) { GuideCard(book: b) }
                            .buttonStyle(.pressable)
                            .simultaneousGesture(TapGesture().onEnded { taps += 1 })
                            .accessibilityHint("Shows every place on the list")
                    }
                }
                if !rest.isEmpty {
                    NavigationLink(value: Route.guides(filter)) {
                        EmberRowLabel(icon: "books.vertical.fill", title: "All guides",
                                      subtitle: "\(rest.count) more \(rest.count == 1 ? "list" : "lists") from around the world")
                    }
                    .buttonStyle(.row)
                }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: taps)
        }
    }
}

/// One guide: "6 of 50", its title, where it covers, and how far along you are.
struct GuideCard: View {
    let book: GuideProgress.Book
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(book.been)").font(Typo.display(40)).tracking(-1.2)
                    .foregroundStyle(book.been > 0 ? AnyShapeStyle(Ember.hot) : AnyShapeStyle(Ember.ink))
                Text("of \(book.total)").font(Typo.display(22)).tracking(-0.5).foregroundStyle(Ember.ink2)
                Spacer(minLength: 8)
                Image(systemName: book.experience.icon).scaledFont(15, .semibold, cap: 1.4).foregroundStyle(Ember.ink3)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(book.title).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(book.yours && book.been == 0 ? "Covers \(book.reach), where you go" : book.reach)
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(2)
            }
            GuideBar(share: book.share)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .emberSurface(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(book.been) of \(book.total), \(book.title)")
    }
}

/// The Ember track: honey to ember, glowing.
struct GuideBar: View {
    let share: Double
    @State private var lit = false
    var body: some View {
        GeometryReader { g in
            Capsule().fill(Ember.ink.opacity(0.1))
                .overlay(alignment: .leading) {
                    Capsule().fill(LinearGradient(colors: [Ember.c(0xFFC46B), Ember.ember], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(6, g.size.width * (lit ? share : 0)))
                        .shadow(color: Ember.glow.opacity(0.5), radius: 6)
                        .opacity(share > 0 ? 1 : 0)
                }
        }
        .frame(height: 5)
        .animation(.easeOut(duration: 0.7), value: lit)
        .onAppear { lit = true }
        .accessibilityHidden(true)
    }
}

// MARK: - All guides

struct AllGuidesView: View {
    let filter: Experience?
    @ObservedObject private var guides = GuideProgress.shared
    @State private var taps = 0
    var body: some View {
        let rest = guides.rest(filter)
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(rest) { b in
                    NavigationLink(value: Route.guide(b)) { GuideCard(book: b) }
                        .buttonStyle(.pressable)
                        .simultaneousGesture(TapGesture().onEnded { taps += 1 })
                }
                if rest.isEmpty {
                    Text("You're on every guide already.").font(.system(.body)).foregroundStyle(Ember.ink2).padding(.top, 40)
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.top, 12)
            .padding(.bottom, 120)
        }
        .background(Theme.ground)
        .navigationTitle("All guides")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.ground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .solidTopEdge()
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .task { await guides.load() }
    }
}

// MARK: - One guide, in its own order

struct GuideBookView: View {
    let book: GuideProgress.Book
    @State private var detail: GuideProgress.Detail?
    @State private var failed = false
    @State private var opening: String?
    @State private var opened: Place?
    @State private var missing: String?
    @State private var taps = 0

    var body: some View {
        let b = detail?.book ?? book
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(b.title).font(Typo.display(30)).tracking(-0.8).foregroundStyle(Ember.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(b.been)").font(Typo.display(56)).tracking(-2).hotText()
                        Text("of \(b.total) \(b.total == 1 ? "place" : "places") been").font(Typo.display(20)).tracking(-0.4).foregroundStyle(Ember.ink2)
                    }
                    .accessibilityElement(children: .combine)
                    GuideBar(share: b.share)
                }
                if let detail {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(detail.places.enumerated()), id: \.element.id) { i, r in
                            if i > 0 { Hairline() }
                            row(r)
                        }
                    }
                    if detail.places.isEmpty {
                        Text("This guide's places aren't here yet.").font(.system(.body)).foregroundStyle(Ember.ink2)
                    }
                } else if failed {
                    Text("Couldn't load this guide. Check your connection and come back.")
                        .font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.top, 12)
            .padding(.bottom, 120)
        }
        .background(Theme.ground)
        .navigationTitle(b.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.ground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .solidTopEdge()
        .navigationDestination(item: $opened) { PlacePage(place: $0) }
        .sensoryFeedback(.selection, trigger: taps)
        .alert("Couldn't find it on Maps", isPresented: Binding(get: { missing != nil }, set: { if !$0 { missing = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("\(missing ?? "That place") didn't turn up on Apple Maps. Try searching for it yourself.")
        }
        .task {
            do { detail = try await GuideProgress.shared.detail(book.id) } catch { failed = true }
        }
    }

    private func row(_ r: GuideProgress.Row) -> some View {
        Button {
            taps += 1
            guard opening == nil else { return }
            opening = r.id
            Task {
                let p = await GuideProgress.find(r)
                opening = nil
                if let p { opened = p } else { missing = r.name }
            }
        } label: {
            HStack(spacing: 14) {
                Text(r.rank.map { "\($0)" } ?? "")
                    .font(Typo.display(18)).monospacedDigit().foregroundStyle(Ember.ink3)
                    .frame(minWidth: 28, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                    Text(subtitle(r)).font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if opening == r.id {
                    ProgressView()
                } else if r.been {
                    Image(systemName: "checkmark.circle.fill").scaledFont(22, .semibold, cap: 1.4)
                        .foregroundStyle(.white, Ember.ember)
                        .accessibilityLabel("Been")
                } else {
                    Image(systemName: "circle").scaledFont(22, .regular, cap: 1.4).foregroundStyle(Ember.ink3)
                        .accessibilityLabel("Not yet")
                }
            }
            .padding(.vertical, 12)
            .frame(minHeight: 60)
        }
        .buttonStyle(.row)
        .accessibilityElement(children: .combine)
        .accessibilityHint(r.been ? "Opens its spot page" : "Finds it, so you can add it to your hit list")
    }

    private func subtitle(_ r: GuideProgress.Row) -> String {
        if r.been, let d = r.firstAt { return "\(r.city) · first went \(d.formatted(.dateTime.month(.abbreviated).year()))" }
        return r.city
    }
}
