import SwiftUI
import MapKit

/// Search our own index first, then Apple Maps. Every way to add a place lives here.
struct SearchAddView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var apple = PlaceSearch()
    @FocusState private var focused: Bool
    @State private var filter: Experience? = nil
    @State private var path: [Route] = []
    private var recent: [String] { store.cityID == "ldn" ? ["Brat", "flat white Soho", "natural wine bars"] : ["Candlenut", "flat white Tiong Bahru", "rooftop bars"] }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    field
                    filters
                    if !apple.items.isEmpty && apple.query.isEmpty {
                        ResultGroup(title: "Near you") {
                            ForEach(apple.items, id: \.self) { item in
                                NavigationLink(value: Route.place(Place(item: item))) {
                                    ResultRow(experience: Place(item: item).experience, title: item.name ?? "", subtitle: item.placemark.thoroughfare ?? "", badge: nil)
                                }
                                .buttonStyle(.plain)
                            }
                        }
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
        if !apple.completions.isEmpty {
            ResultGroup(title: "Everywhere else") {
                ForEach(apple.completions, id: \.self) { c in
                    Button {
                        Task {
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
            VStack(alignment: .leading, spacing: Theme.inside) {
                Text("You were after").font(Typo.headline)
                ForEach(recent, id: \.self) { r in
                    Button { apple.query = r } label: {
                        Label(r, systemImage: "clock.arrow.circlepath").font(Typo.body).foregroundStyle(.primary)
                    }
                }
            }
            VStack(alignment: .leading, spacing: Theme.inside) {
                Text("Or try").font(Typo.headline)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                    WayTile(icon: "link", title: "Paste a link", sub: "That TikTok you saved")
                    WayTile(icon: "photo.on.rectangle", title: "From a photo", sub: "We'll work out where")
                    WayTile(icon: "calendar", title: "From calendar", sub: "We'll find your bookings")
                    WayTile(icon: "dice", title: "Surprise me", sub: "Somewhere new, nearby")
                }
            }
        }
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
        self.init(id: item.identifier?.rawValue ?? (item.name ?? UUID().uuidString), name: item.name ?? "Place",
                  experience: exp, cuisine: exp.single, area: item.placemark.subLocality ?? item.placemark.locality ?? "",
                  price: "", lat: c.latitude, lng: c.longitude)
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
