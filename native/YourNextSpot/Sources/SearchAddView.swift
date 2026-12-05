import SwiftUI
import MapKit
import PhotosUI
import ImageIO
import EventKit

/// Search our own index first, then Apple Maps. Every way to add a place lives here.
struct SearchAddView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var apple = PlaceSearch()
    @FocusState private var focused: Bool
    @State private var filter: Experience? = nil
    @State private var path: [Route] = []
    @AppStorage("recentSearches") private var recentRaw = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var showCalendar = false
    @State private var surprise = false
    @State private var note: String?
    @State private var nearTitle = "Near you"
    private var recent: [String] { recentRaw.split(separator: "\n").map(String.init) }
    private func remember(_ q: String) {
        let q = q.trimmingCharacters(in: .whitespaces)
        guard q.count > 1 else { return }
        recentRaw = ([q] + recent.filter { $0.caseInsensitiveCompare(q) != .orderedSame }).prefix(5).joined(separator: "\n")
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    field
                    filters
                    if let note {
                        Label(note, systemImage: "info.circle").font(Typo.secondary).foregroundStyle(.secondary)
                    }
                    if apple.loading { ProgressView().frame(maxWidth: .infinity) }
                    if !apple.items.isEmpty && apple.query.isEmpty {
                        ResultGroup(title: nearTitle) {
                            ForEach(apple.items.filter { filter == nil || Place(item: $0).experience == filter }, id: \.self) { item in
                                let p = Place(item: item)
                                NavigationLink(value: Route.place(p)) {
                                    ResultRow(experience: p.experience, title: item.name ?? "", subtitle: item.placemark.thoroughfare ?? p.area,
                                              badge: store.visited(p) ? "Been" : nil)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    if apple.locationDenied {
                        Text("Location is off for YourNextSpot. Turn it on in Settings to find spots near you.")
                            .font(Typo.secondary).foregroundStyle(.secondary)
                    }
                    if apple.query.isEmpty { emptyState } else { results }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.ground)
            .navigationTitle("Find a spot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .appDestinations()
            .onSubmit(of: .text) { remember(apple.query); Task { await apple.search(apple.query) } }
            .onChange(of: photoItem) { _, item in if let item { Task { await fromPhoto(item) } } }
            .onChange(of: apple.items) { _, items in
                guard surprise else { return }
                surprise = false
                let fresh = items.map(Place.init(item:)).filter { !store.visited($0) }
                if let pick = fresh.randomElement() { path.append(.place(pick)) } else { note = "You've been everywhere near here. Impressive." }
            }
            .sheet(isPresented: $showCalendar) {
                CalendarPicks { name, coord in
                    showCalendar = false
                    Task {
                        if let coord, let hit = await apple.search(name, near: coord).first { path.append(.place(Place(item: hit))) }
                        else { apple.query = name }
                    }
                }
            }
            .onAppear {
                apple.setRegion(center: store.city.center, span: store.city.span)
                if let q = Launch.value("-q") { apple.query = q } else { focused = true }
            }
        }
    }

    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .medium)).foregroundStyle(.secondary)
            TextField("Any spot, any city, that one dish…", text: $apple.query)
                .font(Typo.body).focused($focused).submitLabel(.search).autocorrectionDisabled()
            if !apple.query.isEmpty {
                Button { apple.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(focused ? Theme.primary : .clear, lineWidth: 1.5))
        .padding(.top, 8)
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button { filter = nil } label: { TagChip(text: "All", selected: filter == nil) }
                ForEach(Experience.allCases) { e in
                    Button { filter = e } label: { TagChip(text: e.name, color: e.color, selected: filter == e) }
                }
                Button { apple.findNearby() } label: { TagChip(text: "Near me") }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
        }
        .padding(.horizontal, -16)
    }

    private var indexMatches: [Place] {
        let q = apple.query.lowercased()
        return store.places.filter {
            (filter == nil || $0.experience == filter) &&
            ($0.name.lowercased().contains(q) || $0.cuisine.lowercased().contains(q) || $0.area.lowercased().contains(q))
        }
    }

    @ViewBuilder private var results: some View {
        if !indexMatches.isEmpty {
            ResultGroup(title: "Spots we know") {
                ForEach(indexMatches) { p in
                    NavigationLink(value: Route.place(p)) {
                        ResultRow(experience: p.experience, title: p.name,
                                  subtitle: "\(p.cuisine) · \(p.area)",
                                  badge: store.visited(p) ? "Been" : (store.wantToGo.contains(p) ? "Hit list" : nil))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        if !apple.items.isEmpty && !apple.loading {
            ResultGroup(title: "Results") {
                ForEach(apple.items.filter { filter == nil || Place(item: $0).experience == filter }, id: \.self) { item in
                    let p = Place(item: item)
                    NavigationLink(value: Route.place(p)) {
                        ResultRow(experience: p.experience, title: p.name, subtitle: p.subtitle, badge: store.visited(p) ? "Been" : nil)
                    }
                    .buttonStyle(.plain)
                    .simultaneousGesture(TapGesture().onEnded { remember(apple.query) })
                }
            }
        }
        if !apple.completions.isEmpty {
            ResultGroup(title: "Everywhere else") {
                ForEach(apple.completions, id: \.self) { c in
                    Button {
                        Task {
                            remember(c.title)
                            if let item = await apple.resolve(c) { path.append(.place(Place(item: item))) }
                        }
                    } label: { ResultRow(experience: .restaurant, title: c.title, subtitle: c.subtitle, badge: nil, neutral: true) }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 24) {
            if !recent.isEmpty {
            VStack(alignment: .leading, spacing: Theme.inside) {
                HStack {
                    Text("You were after").font(Typo.headline)
                    Spacer()
                    Button("Clear") { recentRaw = "" }.font(Typo.secondary).foregroundStyle(.secondary)
                }
                ForEach(recent, id: \.self) { r in
                    Button { apple.query = r } label: {
                        Label(r, systemImage: "clock.arrow.circlepath").font(Typo.body).foregroundStyle(.primary)
                    }
                }
            }
            }
            VStack(alignment: .leading, spacing: Theme.inside) {
                Text("Or try").font(Typo.headline)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                    Button(action: pasteLink) { WayTile(icon: "link", title: "Paste a link", sub: "Apple or Google Maps link") }
                    PhotosPicker(selection: $photoItem, matching: .images) { WayTile(icon: "photo.on.rectangle", title: "From a photo", sub: "We'll work out where") }
                    Button { showCalendar = true } label: { WayTile(icon: "calendar", title: "From calendar", sub: "We'll find your bookings") }
                    Button { note = nil; surprise = true; nearTitle = "Near you"; apple.findNearby() } label: { WayTile(icon: "dice", title: "Surprise me", sub: "Somewhere new, nearby") }
                }
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Ways in

    private func pasteLink() {
        note = nil
        guard let text = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            note = "Copy a link first, then tap Paste a link."; return
        }
        let found = LinkParser.parse(text)
        if let coord = found.coord {
            Task {
                if let name = found.name, let hit = await apple.search(name, near: coord).first { path.append(.place(Place(item: hit))) }
                else { nearTitle = "Around that link"; await apple.nearby(coord) }
            }
        } else if let name = found.name {
            apple.query = name
        } else {
            note = "Couldn't read a place from that link. Type the name instead."
        }
    }

    private func fromPhoto(_ item: PhotosPickerItem) async {
        note = nil
        photoItem = nil
        guard let data = try? await item.loadTransferable(type: Data.self),
              let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any],
              var lat = gps[kCGImagePropertyGPSLatitude] as? Double, var lng = gps[kCGImagePropertyGPSLongitude] as? Double else {
            note = "That photo has no location saved. Try another, or search by name."
            return
        }
        if (gps[kCGImagePropertyGPSLatitudeRef] as? String) == "S" { lat = -lat }
        if (gps[kCGImagePropertyGPSLongitudeRef] as? String) == "W" { lng = -lng }
        nearTitle = "Where that photo was taken"
        await apple.nearby(CLLocationCoordinate2D(latitude: lat, longitude: lng))
        if apple.items.isEmpty { note = "Nothing to eat or drink right where that was taken." }
    }
}

/// Pulls a place name and/or coordinates out of a shared Apple Maps or Google Maps link.
enum LinkParser {
    static func parse(_ text: String) -> (name: String?, coord: CLLocationCoordinate2D?) {
        guard let url = URL(string: text), url.scheme?.hasPrefix("http") == true,
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return (text.count < 80 ? text : nil, nil)
        }
        let q = Dictionary((comps.queryItems ?? []).compactMap { i in i.value.map { (i.name, $0) } }, uniquingKeysWith: { a, _ in a })
        var name = q["q"] ?? q["query"] ?? q["name"]
        var coord: CLLocationCoordinate2D?
        func pair(_ s: String) -> CLLocationCoordinate2D? {
            let n = s.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            return n.count >= 2 ? CLLocationCoordinate2D(latitude: n[0], longitude: n[1]) : nil
        }
        if let ll = q["ll"] ?? q["sll"] ?? q["coordinate"] { coord = pair(ll) }
        // Google: /maps/place/Name+Here/@1.28,103.84,17z
        let parts = url.path.split(separator: "/").map(String.init)
        if let i = parts.firstIndex(of: "place"), i + 1 < parts.count {
            name = name ?? parts[i + 1].replacingOccurrences(of: "+", with: " ").removingPercentEncoding
        }
        if let at = parts.first(where: { $0.hasPrefix("@") }) { coord = coord ?? pair(String(at.dropFirst())) }
        if let n = name, let c = pair(n) { coord = coord ?? c; name = nil }
        return (name, coord)
    }
}

extension Place {
    /// A place found on Apple Maps that isn't in our index yet.
    init(item: MKMapItem) {
        let exp: Experience
        switch item.pointOfInterestCategory {
        case .some(.cafe), .some(.bakery): exp = .coffee
        case .some(.nightlife), .some(.brewery), .some(.winery): exp = .bar
        default: exp = .restaurant
        }
        let c = item.placemark.coordinate
        let pm = item.placemark
        self.init(id: item.identifier?.rawValue ?? "\(item.name ?? "place")@\(String(format: "%.4f,%.4f", c.latitude, c.longitude))",
                  name: item.name ?? "Place",
                  experience: exp, cuisine: exp.single, area: pm.subLocality ?? pm.thoroughfare ?? "",
                  lat: c.latitude, lng: c.longitude,
                  city: pm.locality ?? pm.subAdministrativeArea ?? pm.administrativeArea ?? "", country: pm.isoCountryCode ?? "")
    }
}

struct ResultGroup<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.inside) {
            Text(title).font(Typo.headline)
            VStack(spacing: 0) { content }
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
    }
}

struct ResultRow: View {
    let experience: Experience
    let title: String, subtitle: String
    let badge: String?
    var neutral = false
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Group {
                    if neutral {
                        Image(systemName: "mappin").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.secondary)
                    } else {
                        experience.glyph(paper: .clear).frame(width: 20, height: 20)
                    }
                }
                .frame(width: 38, height: 38)
                    .background((neutral ? Color.gray : experience.color).opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Typo.headline).foregroundStyle(.primary).lineLimit(1)
                    Text(subtitle).font(Typo.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if let badge {
                    Text(badge).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.primary)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Theme.primary.opacity(0.12), in: Capsule())
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            Divider().padding(.leading, 66)
        }
        .contentShape(Rectangle())
    }
}

struct WayTile: View {
    let icon: String, title: String, sub: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.primary)
            Text(title).font(Typo.headline)
            Text(sub).font(Typo.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

// MARK: - Bookings from your calendar


struct CalendarPicks: View {
    var onPick: (String, CLLocationCoordinate2D?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var events: [EKEvent] = []
    @State private var state = "loading"
    private let store = EKEventStore()

    var body: some View {
        NavigationStack {
            List {
                if state == "denied" {
                    Text("Calendar access is off. Turn it on in Settings to pull in your bookings.").foregroundStyle(.secondary)
                } else if state == "ready" && events.isEmpty {
                    Text("No bookings with a place in the last three months. Search by name instead.").foregroundStyle(.secondary)
                }
                ForEach(events, id: \.eventIdentifier) { e in
                    Button {
                        let name = e.structuredLocation?.title ?? e.location ?? e.title ?? ""
                        onPick(name.components(separatedBy: "\n").first ?? name, e.structuredLocation?.geoLocation?.coordinate)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(e.structuredLocation?.title ?? e.location ?? e.title).font(Typo.headline).foregroundStyle(.primary)
                            Text("\(e.title ?? "") · \(e.startDate.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))")
                                .font(Typo.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .overlay { if state == "loading" { ProgressView() } }
            .scrollContentBackground(.hidden)
            .background(Theme.ground)
            .navigationTitle("From your calendar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .task { await load() }
        }
    }

    private func load() async {
        guard (try? await store.requestFullAccessToEvents()) == true else { state = "denied"; return }
        let start = Calendar.current.date(byAdding: .month, value: -3, to: .now)!
        let end = Calendar.current.date(byAdding: .day, value: 14, to: .now)!
        let pred = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        events = store.events(matching: pred)
            .filter { !($0.location ?? "").isEmpty && !$0.isAllDay }
            .sorted { $0.startDate > $1.startDate }
        state = "ready"
    }
}
