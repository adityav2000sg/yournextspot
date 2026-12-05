import SwiftUI
import MapKit

/// One place: either somewhere you have been (history set) or a search result.
struct SpotPage: View {
    let name: String
    var subtitle: String = ""
    var history: Visit? = nil
    @State var item: MKMapItem? = nil

    @State private var scene: MKLookAroundScene?
    @State private var placeCard: MKMapItem?
    @State private var chooseMaps = false
    @State private var checkIn = Launch.has("-checkin")

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                hero

                VStack(alignment: .leading, spacing: 4) {
                    Text(name).font(.system(size: 30, weight: .semibold)).kerning(-0.5)
                    Text(subtitleText).font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4)

                actions

                if let history { historyCard(history) }

                infoCard

                if let item {
                    Map(initialPosition: .item(item)) { Marker(item: item).tint(Theme.secondary) }
                        .mapStyle(.standard(pointsOfInterest: .excludingAll))
                        .frame(height: 170)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .allowsHitTesting(false)
                        .overlay(alignment: .bottomTrailing) {
                            Button("Open in Maps") { chooseMaps = true }
                                .font(.footnote.weight(.medium))
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(.regularMaterial, in: Capsule())
                                .padding(10)
                        }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 100)
        }
        .background(Theme.ground)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: "\(name) on YourNextSpot: https://yournextspot.netlify.app") {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button { checkIn = true } label: {
                Text(history == nil ? "I've been here" : "Log a visit")
                    .font(.body.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(Theme.onPrimary)
                    .background(Theme.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(.bar)
        }
        .mapItemDetailSheet(item: $placeCard)
        .confirmationDialog("Open in", isPresented: $chooseMaps) {
            Button("Apple Maps") { item?.openInMaps() }
            Button("Google Maps") { openGoogleMaps() }
        }
        .sheet(isPresented: $checkIn) { CheckInView(spot: name) }
        .task { await load() }
    }

    private var subtitleText: String {
        if !subtitle.isEmpty { return subtitle }
        return item?.pointOfInterestCategory.map { Self.label($0) } ?? ""
    }

    // MARK: Hero: free Look Around street imagery, falling back to the map.

    @ViewBuilder private var hero: some View {
        Group {
            if let scene {
                LookAroundPreview(initialScene: scene)
            } else if let item {
                Map(initialPosition: .item(item)) { Marker(item: item).tint(Theme.secondary) }
                    .allowsHitTesting(false)
            } else {
                Rectangle().fill(Theme.fill)
            }
        }
        .frame(height: 240)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(alignment: .bottomLeading) {
            if let history, history.photos > 0 {
                Label("\(history.photos) of your photos", systemImage: "lock.fill")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.regularMaterial, in: Capsule())
                    .padding(12)
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            ActionTile(icon: "arrow.triangle.turn.up.right.diamond", title: "Directions") { chooseMaps = true }
            ActionTile(icon: "phone", title: "Call", disabled: item?.phoneNumber == nil) {
                if let p = item?.phoneNumber?.filter({ "+0123456789".contains($0) }), let url = URL(string: "tel:\(p)") {
                    UIApplication.shared.open(url)
                }
            }
            ActionTile(icon: "safari", title: "Website", disabled: item?.url == nil) {
                if let url = item?.url { UIApplication.shared.open(url) }
            }
            ActionTile(icon: "clock", title: "Hours", disabled: item == nil) { placeCard = item }
        }
    }

    private func historyCard(_ v: Visit) -> some View {
        Card(padding: 18) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 16) {
                    ScoreRing(score: 8.8, size: 64, line: 4)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Really good, on average").font(.body.weight(.medium))
                        Text("2 visits since March · you'd go back").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Divider()
                HistoryRow(date: "3 Dec", title: "Dinner with Priya", detail: "Crab spaghettini · Date night", score: 9.1)
                HistoryRow(date: "14 Mar", title: "Birthday dinner", detail: "Pappardelle · Group", score: 8.5)
            }
        }
    }

    private var infoCard: some View {
        VStack(spacing: 0) {
            InfoRow(icon: "clock", label: "Opening hours", value: "See today's hours", chevron: true) { placeCard = item }
            Divider().padding(.leading, 52)
            InfoRow(icon: "mappin.and.ellipse", label: "Address", value: address, chevron: true) { chooseMaps = true }
            if let phone = item?.phoneNumber {
                Divider().padding(.leading, 52)
                InfoRow(icon: "phone", label: "Phone", value: phone) {
                    if let url = URL(string: "tel:\(phone.filter { "+0123456789".contains($0) })") { UIApplication.shared.open(url) }
                }
            }
            if let url = item?.url {
                Divider().padding(.leading, 52)
                InfoRow(icon: "safari", label: "Website", value: url.host() ?? url.absoluteString) { UIApplication.shared.open(url) }
            }
        }
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var address: String {
        guard let p = item?.placemark else { return "Finding address…" }
        return [p.subThoroughfare, p.thoroughfare, p.postalCode].compactMap { $0 }.joined(separator: " ")
            .ifEmpty(p.title ?? "")
    }

    private func load() async {
        if item == nil {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = name
            request.region = PlaceSearch.singapore
            request.resultTypes = .pointOfInterest
            item = try? await MKLocalSearch(request: request).start().mapItems.first
        }
        if let item, scene == nil {
            scene = try? await MKLookAroundSceneRequest(mapItem: item).scene
        }
    }

    private func openGoogleMaps() {
        guard let c = item?.placemark.coordinate else { return }
        let q = "\(name)".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "https://www.google.com/maps/search/?api=1&query=\(q)&center=\(c.latitude),\(c.longitude)") {
            UIApplication.shared.open(url)
        }
    }

    static func label(_ c: MKPointOfInterestCategory) -> String {
        switch c {
        case .cafe: return "Café"
        case .bakery: return "Bakery"
        case .nightlife: return "Bar"
        case .brewery: return "Brewery"
        case .winery: return "Wine bar"
        case .foodMarket: return "Food market"
        default: return "Restaurant"
        }
    }
}

extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}

struct ActionTile: View {
    let icon: String, title: String
    var disabled = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 18, weight: .regular)).frame(height: 22)
                    .foregroundStyle(Theme.primary)
                Text(title).font(.caption.weight(.medium))
            }
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
    }
}

struct InfoRow: View {
    let icon: String, label: String, value: String
    var chevron = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.body).frame(width: 22).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(.caption).foregroundStyle(.secondary)
                    Text(value).font(.body).foregroundStyle(.primary).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                if chevron { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct HistoryRow: View {
    let date: String, title: String, detail: String
    let score: Double
    var body: some View {
        HStack(spacing: 14) {
            Text(date).font(.subheadline).foregroundStyle(.secondary).frame(width: 52, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium))
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            ScoreRing(score: score, size: 34)
        }
    }
}
