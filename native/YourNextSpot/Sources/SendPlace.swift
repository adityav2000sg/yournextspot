import SwiftUI

// MARK: - Sending a place to somebody

enum PlaceLink {
    /// The Reel or page it came from, or the place itself on Apple Maps, which opens on any phone.
    static func url(_ p: Place, _ link: URL?) -> URL {
        if let link { return link }
        var c = URLComponents(string: "https://maps.apple.com/")!
        c.queryItems = [URLQueryItem(name: "q", value: p.name)] + (p.lat == 0 && p.lng == 0 ? [] : [URLQueryItem(name: "ll", value: "\(p.lat),\(p.lng)")])
        return c.url ?? URL(string: "https://maps.apple.com/")!
    }
    /// "Osteria Nina, Italian restaurant in Duxton": the link alone doesn't say which place it's about.
    static func words(_ p: Place) -> String { "\(p.name), \(p.kindLine)" }
}

/// Under a place: send it on. To anybody, in any app, as a link with its name.
struct SendRow: View {
    let place: Place
    var link: URL? = nil

    var body: some View {
        ShareLink(item: PlaceLink.url(place, link), subject: Text(place.name), message: Text(PlaceLink.words(place))) {
            PlainRowLabel(title: String(localized: "Send it to someone"))
        }
        .buttonStyle(.row)
    }
}
