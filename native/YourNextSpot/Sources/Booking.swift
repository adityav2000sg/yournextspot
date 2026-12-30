import SwiftUI
import SafariServices
import MapKit

// MARK: - Book a table, for free

/// Finds a place's real booking page without any paid API: we read the venue's own website (on the phone) and
/// look for the booking system it links to (SevenRooms, Resy, OpenTable, Chope, TableCheck and friends). If
/// there isn't one, you can still ring them, open their site, or let Google Maps show its Reserve button.
struct BookingLink: Codable, Hashable {
    let url: URL
    /// "SevenRooms", or "their website" when the site has its own booking page.
    let platform: String
}
/// What a place's own website says about booking: its page, and the number its WhatsApp button goes to.
struct SiteBooking: Codable, Hashable {
    var link: BookingLink?
    var whatsapp: String?
}

enum TableBooking {
    /// Booking systems, matched on the link's host.
    static let platforms: [(host: String, name: String)] = [
        ("sevenrooms.com", "SevenRooms"), ("resy.com", "Resy"), ("opentable.", "OpenTable"), ("chope.co", "Chope"),
        ("tablecheck.com", "TableCheck"), ("exploretock.com", "Tock"), ("thefork.", "TheFork"),
        ("eatapp.co", "Eat App"), ("dineout.", "Dineout"), ("eazydiner.com", "EazyDiner"), ("inline.app", "inline"),
        ("resdiary.com", "ResDiary"), ("designmynight.com", "DesignMyNight"), ("hungryhub.com", "Hungry Hub"),
        ("formitable.com", "Formitable"), ("tablein.com", "Tablein"), ("libroreserve.com", "Libro"),
        ("yelp.com/reservations", "Yelp"), ("bookenda.com", "Bookenda"), ("nowbookit.com", "NowBookIt"),
        ("obee.com.au", "Obee"), ("sevenrooms.", "SevenRooms"), ("zenchef.com", "Zenchef"), ("guestonline.", "Guestonline"),
    ]

    static func platform(for url: URL) -> String? {
        let s = url.absoluteString.lowercased()
        guard let host = url.host()?.lowercased() else { return nil }
        return platforms.first { p in p.host.contains("/") ? s.contains(p.host) : host.contains(p.host) }?.name
    }

    private static func cacheKey(_ p: Place) -> String { "book2-" + p.id }

    static func cached(_ p: Place) -> SiteBooking? {
        guard let data = UserDefaults.standard.data(forKey: cacheKey(p)),
              let c = try? JSONDecoder().decode(Cached.self, from: data),
              Date.now.timeIntervalSince(c.at) < 14 * 86400 else { return nil }
        return c.found
    }

    private struct Cached: Codable { let found: SiteBooking; let at: Date }

    /// The booking page for a place, from its website. Cached for a fortnight, misses included.
    static func find(_ p: Place, site: URL?) async -> BookingLink? { await read(p, site: site).link }
    static func read(_ p: Place, site: URL?) async -> SiteBooking {
        #if DEBUG
        // Tests: `-bookLink https://…` is every place's booking page, `-bookChat 971…` its WhatsApp, and `-bookLink none` means neither.
        if let l = Launch.value("-bookLink") { return .init(link: URL(string: l).flatMap { u in l == "none" ? nil : .init(url: u, platform: platform(for: u) ?? "their website") }, whatsapp: Launch.value("-bookChat")) }
        #endif
        if let c = cached(p) { return c }
        var found = SiteBooking(), sure = site == nil
        if let site {
            if let name = platform(for: site) { found.link = BookingLink(url: site, platform: name); sure = true }
            else if let s = await scan(site) { found = s; sure = true }
        }
        // No answer (offline, a slow site) isn't "no booking page": it's looked at again next time.
        if sure, let data = try? JSONEncoder().encode(Cached(found: found, at: .now)) { UserDefaults.standard.set(data, forKey: cacheKey(p)) }
        return found
    }

    private static func scan(_ site: URL) async -> SiteBooking? {
        var req = URLRequest(url: site, timeoutInterval: 8)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                     forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse).map({ (200..<400).contains($0.statusCode) }) ?? false,
              let html = String(data: data.prefix(1_500_000), encoding: .utf8) ?? String(data: data.prefix(1_500_000), encoding: .isoLatin1) else { return nil }
        return SiteBooking(link: links(in: html, base: resp.url ?? site), whatsapp: BookingChat.number(in: html))
    }

    /// Pure, so it can be checked on its own: a booking-system link wins, then the site's own "Book" page.
    static func links(in html: String, base: URL) -> BookingLink? {
        let skip = [".js", ".css", ".png", ".jpg", ".jpeg", ".svg", ".webp", ".gif", ".woff", ".ico"]
        var candidates: [(URL, String, Int)] = []
        let urlPattern = #"https?://[^\s"'<>()\\]+"#
        if let re = try? NSRegularExpression(pattern: urlPattern) {
            let ns = html as NSString
            for m in re.matches(in: html, range: NSRange(location: 0, length: ns.length)).prefix(4000) {
                var s = ns.substring(with: m.range).replacingOccurrences(of: "&amp;", with: "&")
                while let last = s.last, ".,;".contains(last) { s.removeLast() }
                guard let u = URL(string: s), let name = platform(for: u) else { continue }
                let lower = s.lowercased()
                if skip.contains(where: { lower.contains($0 + "?") || lower.hasSuffix($0) }) { continue }
                // Widget scripts and API calls aren't pages you can book on.
                if lower.contains("/api/") || lower.contains("widget.js") || lower.contains("/static/") { continue }
                let score = (lower.contains("reserv") || lower.contains("book") || lower.contains("/r/") || lower.contains("venue") ? 2 : 0)
                    + ((u.path().count > 1) ? 1 : 0)
                candidates.append((u, name, score))
            }
        }
        if let best = candidates.max(by: { $0.2 < $1.2 }) { return BookingLink(url: best.0, platform: best.1) }
        // No booking system: does the site have its own "Book a table" page?
        let anchor = #"<a[^>]+href=["']([^"'#]+)["'][^>]*>(?:\s|<[^>]+>)*(book a table|book now|book|reserve a table|reserve|reservations|make a reservation)\b"#
        if let re = try? NSRegularExpression(pattern: anchor, options: [.caseInsensitive]),
           let m = re.firstMatch(in: html, range: NSRange(location: 0, length: (html as NSString).length)) {
            let href = (html as NSString).substring(with: m.range(at: 1)).replacingOccurrences(of: "&amp;", with: "&")
            if !href.lowercased().hasPrefix("mailto:"), !href.lowercased().hasPrefix("tel:"), let u = URL(string: href, relativeTo: base)?.absoluteURL {
                return BookingLink(url: u, platform: platform(for: u) ?? "their website")
            }
        }
        return nil
    }

    /// Google Maps search for the place, which shows Google's own Reserve button where a venue takes bookings.
    static func google(_ p: Place, near: String) -> URL? {
        let q = "\(p.name) \(near)".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        return URL(string: "https://www.google.com/maps/search/?api=1&query=\(q)")
    }
}

/// An in-app browser, so booking feels like part of Chili.
struct SafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let c = SFSafariViewController(url: url)
        c.preferredControlTintColor = UIColor(Theme.primaryText)
        c.dismissButtonStyle = .done
        return c
    }
    func updateUIViewController(_ c: SFSafariViewController, context: Context) {}
}

/// A page to open in the in-app browser.
struct WebPage: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

/// "Book <place>": one big, readable row per way to book, only the ones that exist.
struct BookSheet: View {
    let place: Place
    let link: BookingLink?
    let phone: String?
    let site: URL?
    let google: URL?
    var openWeb: (URL) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Book \(place.name)").typo(.section).foregroundStyle(Theme.ink).lineLimit(4).minimumScaleFactor(0.7)
            Text(link == nil ? "They don't list an online booking page we can find." : "Chili never charges for this.")
                .font(Typo.secondary).foregroundStyle(Ember.ink2).padding(.bottom, 4)
            if let link { row("calendar.badge.plus", link.platform == "their website" ? String(localized: "Book on their website") : String(localized: "Book on \(link.platform)"), link.url.host() ?? "") { dismiss(); openWeb(link.url) } }
            if let phone, let url = URL(string: "tel:\(phone.filter { "+0123456789".contains($0) })") {
                row("phone.fill", String(localized: "Call to book"), phone) { dismiss(); UIApplication.shared.open(url) }
            }
            if let site, site != link?.url {
                row("safari.fill", String(localized: "Their website"), (site.host() ?? site.absoluteString).replacingOccurrences(of: "www.", with: "")) { dismiss(); openWeb(site) }
            }
            if let google { row("magnifyingglass", String(localized: "Find a table on Google"), String(localized: "See open times")) { dismiss(); UIApplication.shared.open(google) } }
            Spacer(minLength: 0)
        }
        .padding(Theme.margin).padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.ground)
    }

    private func row(_ icon: String, _ title: String, _ sub: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 16) {
                Image(systemName: icon).scaledFont(17, .semibold, cap: 1.35).foregroundStyle(Theme.onPrimary)
                    .frame(width: 40, height: 40).emberFill(Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(Typo.headline).foregroundStyle(Theme.ink)
                    if !sub.isEmpty { Text(sub).font(Typo.secondary).foregroundStyle(Theme.ink.opacity(0.75)).lineLimit(1) }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(Ember.ink3)
            }
            .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 56)
            .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
        }
        .buttonStyle(.pressable)
    }
}
