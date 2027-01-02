import SwiftUI

/// "Download my spots": a CSV for spreadsheets and a JSON with everything, written as
/// chili-spots-<date>.csv and chili-<date>.json and handed to the share sheet.
/// Signed in, the server builds them (GET /api/native/me/export); signed out, or if the server can't, we build the
/// same files from what's on this phone.
enum SpotsExport {
    static let headers = ["Date", "Place", "Kind", "Cuisine", "Area", "City", "Country", "Verdict", "Rank", "When",
                          "Vibes", "With", "You had", "Note", "Latitude", "Longitude"]

    @MainActor static func files(store: Store, session: Session) async -> [URL] {
        let day = Date.now.formatted(.iso8601.year().month().day())
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("chili-export", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let csvURL = dir.appendingPathComponent("chili-spots-\(day).csv")
        let jsonURL = dir.appendingPathComponent("chili-\(day).json")

        var csv: Data?, json: Data?
        if session.user != nil {
            csv = await fetch(["format": "csv"])
            json = await fetch([:])
        }
        if csv == nil { csv = Data(localCSV(store.visits).utf8) }
        if json == nil { json = localJSON(store: store, session: session) }
        try? csv?.write(to: csvURL)
        try? json?.write(to: jsonURL)
        return [csvURL, jsonURL].filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// GET /api/native/me/export. Nil on anything but a 200 (offline, the 10-a-day limit's 429, or a 500),
    /// and we build it here instead.
    private static func fetch(_ query: [String: String]) async -> Data? {
        guard let token = API.token,
              var comps = URLComponents(url: AppConfig.apiBase.appendingPathComponent("api/native/me/export"), resolvingAgainstBaseURL: false)
        else { return nil }
        if !query.isEmpty { comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        guard let url = comps.url else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200, http.url?.host == AppConfig.apiBase.host, !data.isEmpty
        else { return nil }
        return data
    }

    // MARK: Built on the phone

    static func row(_ v: Visit) -> [String] {
        let p = v.place
        return [v.isUndated ? "" : v.visitDate.formatted(.iso8601.year().month().day()), p.name, p.experience.single, p.cuisine, p.area, p.city, p.country,
                v.rating.exported, v.rank.map(String.init) ?? "", v.moment, v.vibes.joined(separator: "; "), v.with.joined(separator: "; "),
                v.answers.values.sorted().joined(separator: "; "), v.note, String(format: "%.6f", p.lat), String(format: "%.6f", p.lng)]
    }

    /// With a byte-order mark so Excel reads it as UTF-8.
    static func localCSV(_ visits: [Visit]) -> String {
        let lines = [headers] + visits.sorted { $0.visitDate > $1.visitDate }.map(row)
        return "\u{FEFF}" + lines.map { $0.map(cell).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    /// Cells that start with = + - @ get an apostrophe so a spreadsheet never runs them; cells with commas,
    /// quotes or line breaks are quoted.
    static func cell(_ raw: String) -> String {
        var s = raw
        if let f = s.first, "=+-@".contains(f) { s = "'" + s }
        if s.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) {
            s = "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return s
    }

    private struct Out: Encodable {
        struct Profile: Encodable { let name: String?; let email: String?; let friendCode: String?; let homeCity: String?; let joined: String? }
        struct V: Encodable {
            let date, place, kind, cuisine, area, city, country, verdict: String
            let rank: Int?
            let when: String; let vibes: [String]; let with: [String]; let had: [String: String]; let note: String
            let lat, lng: Double
        }
        struct L: Encodable { let name: String; let places: [String] }
        let app = "Chili"
        let exportedAt: String
        let profile: Profile
        let visits: [V]
        let lists: [L]
    }

    @MainActor static func localJSON(store: Store, session: Session) -> Data? {
        let u = session.user
        let out = Out(exportedAt: Date.now.formatted(.iso8601),
                      profile: .init(name: u?.displayName, email: u?.email, friendCode: u?.inviteCode, homeCity: u?.homeCity, joined: nil),
                      visits: store.visits.sorted { $0.visitDate > $1.visitDate }.map { v in
                          let p = v.place
                          return .init(date: v.isUndated ? "" : v.visitDate.formatted(.iso8601.year().month().day()), place: p.name, kind: p.experience.single,
                                       cuisine: p.cuisine, area: p.area, city: p.city, country: p.country, verdict: v.rating.exported, rank: v.rank,
                                       when: v.moment, vibes: v.vibes, with: v.with, had: v.answers, note: v.note, lat: p.lat, lng: p.lng)
                      },
                      lists: [Out.L(name: "Hit list", places: store.wantToGo.map(\.name))] + store.lists.map { .init(name: $0.name, places: $0.places.map(\.name)) })
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try? e.encode(out)
    }
}

/// The row in Profile › Your data.
struct DownloadSpotsButton: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @State private var files: [URL] = []
    @State private var busy = false
    var body: some View {
        Button {
            guard !busy else { return }
            busy = true
            Task {
                files = await SpotsExport.files(store: store, session: session)
                busy = false
            }
        } label: {
            HStack {
                Label("Download my spots", systemImage: "arrow.down.doc")
                Spacer()
                if busy { ProgressView() }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: busy) { _, new in new }
        .sheet(isPresented: Binding(get: { !files.isEmpty }, set: { if !$0 { files = [] } })) {
            ActivitySheet(items: files).presentationDetents([.medium, .large])
        }
    }
}

struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
