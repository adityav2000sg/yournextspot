import SwiftUI

// MARK: - Links that bring people in: your Hot Takes page (G8) and "Loved on Chili" for a venue (G4).
// Both are quiet when the server says no (404, signed out, offline): the card and page look as they did before.

/// Your Hot Takes as a public page: POST /api/native/hottakes/share -> {url}. One page per person per year; posting
/// again updates it. The last link is kept, so the share card has it straight away next time.
@MainActor
enum HotTakesLink {
    private static func key(_ year: Int) -> String { "hottakes.url.\(year)" }

    static func cached(_ year: Int) -> URL? {
        #if DEBUG
        if AppConfig.demo, Launch.has("-hotTakesLink") { return AppConfig.apiBase.appendingPathComponent("h/demo") }
        #endif
        return UserDefaults.standard.string(forKey: key(year)).flatMap(URL.init(string:))
    }

    /// Shown on the card without the scheme: "server.example.com/h/abc".
    static func short(_ url: URL) -> String {
        (url.host ?? "") + url.path
    }

    @discardableResult
    static func publish(_ d: WrappedData, store: Store) async -> URL? {
        guard !AppConfig.demo, API.token != nil, d.spots > 0 else { return cached(d.year) }
        struct Stats: Encodable { let spots, cities, countries: Int }
        struct Top: Encodable { let name: String; let city: String? }
        struct Body: Encodable { let title: String; let line: String; let typeKey: String; let stats: Stats; let top: [Top] }
        struct R: Decodable { let url: String }
        let cal = Calendar.current
        let countries = Set(store.visits.filter { !$0.isJustMe && cal.component(.year, from: $0.visitDate) == d.year }.map(\.place.country).filter { !$0.isEmpty }).count
        let type = ArchetypeStore.shared.current
        let body = Body(title: String((type?.title ?? d.critic).prefix(80)),
                        line: String(line(d).prefix(200)),
                        typeKey: String((type?.key ?? "").prefix(40)),
                        stats: Stats(spots: d.spots, cities: d.cities.count, countries: max(countries, d.cities.isEmpty ? 0 : 1)),
                        top: d.top5.prefix(5).map { Top(name: String($0.place.name.prefix(120)), city: $0.place.cityName.isEmpty ? nil : String($0.place.cityName.prefix(80))) })
        guard let r: R = try? await API.call("POST", "/hottakes/share", body: body), let url = URL(string: r.url) else { return cached(d.year) }
        UserDefaults.standard.set(url.absoluteString, forKey: key(d.year))
        return url
    }

    /// One line under the title on the page: the critic type and the year's shape.
    private static func line(_ d: WrappedData) -> String {
        var bits = ["\(d.critic)."]
        bits.append("\(d.visits) \(d.visits == 1 ? "visit" : "visits"), \(d.firstTimers) of them first times.")
        if let c = d.topCuisine { bits.append("Cuisine of the year: \(c.name).") }
        return bits.joined(separator: " ")
    }
}

/// A venue three or more people called Obsessed has its own page, with a window sticker and a story image:
/// GET /api/native/places/loved?key=<placeKey> -> {loved, obsessed, url}.
struct LovedOnChili: Decodable, Equatable {
    let loved: Bool
    let obsessed: Int
    let url: String?

    var link: URL? { loved ? url.flatMap(URL.init(string:)) : nil }

    @MainActor private static var cache: [String: (LovedOnChili?, Date)] = [:]

    /// The page's link when the place is loved, else nil. Asked at most every ten minutes per place.
    @MainActor static func check(_ place: Place) async -> LovedOnChili? {
        #if DEBUG
        if AppConfig.demo, Launch.has("-loved") {
            return LovedOnChili(loved: true, obsessed: 7, url: AppConfig.apiBase.appendingPathComponent("loved/demo").absoluteString)
        }
        #endif
        guard !AppConfig.demo, API.token != nil, !place.id.isEmpty else { return nil }
        if let hit = cache[place.id], Date.now.timeIntervalSince(hit.1) < 600 { return hit.0 }
        let r = try? await API.call("GET", "/places/loved", query: ["key": place.id], as: LovedOnChili.self)
        let shown = (r?.link != nil) ? r : nil
        cache[place.id] = (shown, .now)
        return shown
    }
}

/// The place page's one row: share the venue's Loved on Chili page (sticker, QR and story image are on it).
struct LovedOnChiliRow: View {
    let place: Place
    let loved: LovedOnChili
    var body: some View {
        Button {
            guard let url = loved.link else { return }
            RichShare.present(image: nil, url: url,
                              text: String(localized: "\(loved.obsessed) people on Chili call \(place.name) Obsessed. Your page, sticker and story are here:"),
                              title: String(localized: "\(place.name) is loved on Chili"))
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "heart.fill").scaledFont(15, .semibold, cap: 1.35).foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .emberFill(RoundedRectangle(cornerRadius: 9, style: .continuous), glow: false)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tell them they're loved on Chili").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                    Text("\(loved.obsessed) people called it Obsessed. Send the venue their sticker.")
                        .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "square.and.arrow.up").scaledFont(15, .semibold, cap: 1.35).foregroundStyle(Ember.ink3)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
        .accessibilityHint("Shares the venue's Loved on Chili page")
    }
}
