import Foundation

// MARK: - What the Home Screen widgets show, written by the app into the app group

struct WidgetSpot: Codable, Hashable {
    let id: String
    let name: String
    /// "Bar · Bugis"
    let line: String
    /// restaurant, coffee or bar.
    let kind: String
    let lat: Double
    let lng: Double
    /// A JPEG in the group folder, when there was a photo.
    var photo: String? = nil
    /// Who the photo must be credited to ("Google"), if anyone.
    var credit: String? = nil
    /// A friend's find: who, and their verdict.
    var who: String? = nil
    var verdict: String? = nil
    /// 1 to 5, for the verdict's colour.
    var rating: Int? = nil

    var url: URL? { URL(string: "yournextspot://place/\(id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id)") }
}

struct WidgetFeed: Codable, Equatable {
    /// Where you could go next: your hit list in the city you're in, best for now first.
    var next: [WidgetSpot] = []
    /// Friends' latest, newest first, one per spot.
    var finds: [WidgetSpot] = []

    private static var url: URL? { ChiliGroup.folder?.appendingPathComponent("widget-feed.json") }
    static var current: WidgetFeed? { url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(WidgetFeed.self, from: $0) } }
    func save() {
        guard let url = Self.url, let d = try? JSONEncoder().encode(self) else { return }
        try? d.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// The widget gallery's picture.
    static let sample = WidgetFeed(
        next: [WidgetSpot(id: "s1", name: "Burnt Ends", line: "Restaurant · Dempsey", kind: "restaurant", lat: 1.3053, lng: 103.8103),
               WidgetSpot(id: "s2", name: "Atlas", line: "Bar · Bugis", kind: "bar", lat: 1.3005, lng: 103.859)],
        finds: [WidgetSpot(id: "s3", name: "Candlenut", line: "Restaurant · Dempsey", kind: "restaurant", lat: 0, lng: 0, who: "Maya", verdict: "Obsessed", rating: 5),
                WidgetSpot(id: "s4", name: "Tiong Bahru Bakery", line: "Café · Tiong Bahru", kind: "coffee", lat: 0, lng: 0, who: "Sam", verdict: "Would go back", rating: 4),
                WidgetSpot(id: "s5", name: "Native", line: "Bar · Chinatown", kind: "bar", lat: 0, lng: 0, who: "Priya", verdict: "Solid", rating: 3)])
}
