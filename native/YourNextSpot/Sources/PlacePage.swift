import SwiftUI
import MapKit

/// One place: everything about it, and your history with it.
struct PlacePage: View {
    @EnvironmentObject var store: Store
    let place: Place

    @State private var item: MKMapItem?
    @State private var scene: MKLookAroundScene?
    @State private var placeCard: MKMapItem?
    @State private var chooseMaps = false
    @State private var logging = Launch.has("-log")
    @State private var showLists = Launch.has("-lists")
    @State private var saved = false
    @State private var deleting: Visit?
    @State private var viewing: UIImage?

    private var history: [Visit] { store.visits(at: place) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                hero
                header
                actions
                if !history.isEmpty { historySection }
                friendsSection
                infoCard
                smallMap
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 110)
        }
        .background(Theme.ground)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: "\(place.name), \(place.subtitle). Found it on YourNextSpot.") { Image(systemName: "square.and.arrow.up") }
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 12) {
                PrimaryButton(title: history.isEmpty ? "I've been! Log it" : "Back again? Log it", icon: "plus") { logging = true }
                Button { showLists = true } label: {
                    Image(systemName: store.isSaved(place) ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Theme.primary)
                        .frame(width: 52, height: 52)
                        .background(Theme.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .accessibilityLabel("Save to a list")
            }
            .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 6)
            .background(.bar)
        }
        .mapItemDetailSheet(item: $placeCard)
        .confirmationDialog("Open in", isPresented: $chooseMaps) {
            Button("Apple Maps") { item?.openInMaps() }
            Button("Google Maps") { openGoogleMaps() }
        }
        .sheet(isPresented: $logging) { LogVisitView(place: place) }
        .sheet(isPresented: $showLists) {
            SaveToListSheet(place: place).presentationDetents([.medium, .large]).presentationCornerRadius(28)
        }
        .task { await load() }
        .confirmationDialog("Delete this visit and its photos?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let d = deleting { withAnimation { store.deleteVisit(d) } } }
        }
        .fullScreenCover(item: Binding(get: { viewing.map(IdentifiedImage.init) }, set: { viewing = $0?.image })) { p in
            ZStack(alignment: .topTrailing) {
                Color.black.ignoresSafeArea()
                Image(uiImage: p.image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
                Button { viewing = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44).background(.white.opacity(0.18), in: Circle())
                }
                .padding(16)
                .accessibilityLabel("Close photo")
            }
        }
    }

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let scene { LookAroundPreview(initialScene: scene) }
                else { PhotoTile(experience: place.experience, corner: 0) }
            }
            .frame(height: 260)
            if history.contains(where: { $0.photos > 0 }) {
                Label("\(history.reduce(0) { $0 + $1.photos }) of your photos, only on this phone", systemImage: "lock.fill")
                    .font(Typo.caption.weight(.semibold))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.regularMaterial, in: Capsule())
                    .padding(12)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                place.experience.glyph().frame(width: 16, height: 16)
                Text(place.experience.single)
            }
            .font(Typo.caption.weight(.semibold))
            .foregroundStyle(place.experience.color)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(place.experience.color.opacity(0.14), in: Capsule())

            Text(place.name).font(Typo.display(30))
            Text([place.realCuisine ?? "", place.area, place.city].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(Typo.secondary).foregroundStyle(.secondary)
            Text(history.isEmpty ? "Not been yet. Go on." : "Been \(history.count == 1 ? "once" : "\(history.count) times") · last on \(history[0].date)")
                .font(Typo.secondary.weight(.medium)).foregroundStyle(Theme.primary)
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            ActionTile(icon: "arrow.triangle.turn.up.right.diamond.fill", title: "Directions") { chooseMaps = true }
            ActionTile(icon: "phone.fill", title: "Call", disabled: item?.phoneNumber == nil) {
                if let p = item?.phoneNumber?.filter({ "+0123456789".contains($0) }), let url = URL(string: "tel:\(p)") { UIApplication.shared.open(url) }
            }
            ActionTile(icon: "safari.fill", title: "Website", disabled: item?.url == nil) { if let url = item?.url { UIApplication.shared.open(url) } }
            ActionTile(icon: "clock.fill", title: "Hours", disabled: item == nil) { placeCard = item }
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: Theme.inside) {
            SectionHeader(title: "Your visits")
            ForEach(history) { v in
                CardBox {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("\(v.date) · \(v.moment)").font(Typo.secondary).foregroundStyle(.secondary)
                            Spacer()
                            ScoreBadge(rating: v.rating)
                        }
                        ForEach(v.answers.sorted(by: { $0.key < $1.key }), id: \.key) { q, a in
                            (Text(q + ": ").foregroundStyle(.secondary) + Text(a)).font(Typo.secondary)
                        }
                        if !v.note.isEmpty { Text(v.note).font(Typo.body) }
                        if !v.photoFiles.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(v.photoFiles, id: \.self) { f in
                                        if let img = Photos.load(f) {
                                            Image(uiImage: img).resizable().scaledToFill().frame(width: 88, height: 88)
                                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                                .onTapGesture { viewing = img }
                                        }
                                    }
                                }
                            }
                        }
                        if !v.with.isEmpty {
                            Label("With \(v.with.joined(separator: ", "))", systemImage: "person.2.fill").font(Typo.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .contextMenu {
                    Button("Delete this visit", systemImage: "trash", role: .destructive) { deleting = v }
                }
            }
        }
    }

    @ViewBuilder private var friendsSection: some View {
        let fv = store.friendVisits.filter { $0.place.id == place.id }
        if !fv.isEmpty {
            VStack(alignment: .leading, spacing: Theme.inside) {
                SectionHeader(title: "Friends who've been")
                ForEach(fv) { f in
                    CardBox {
                        HStack(alignment: .top, spacing: 12) {
                            Avatar(friend: f.friend)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack { Text(f.friend.name).font(Typo.headline); Spacer(); ScoreBadge(rating: f.rating) }
                                Text(f.note).font(Typo.secondary)
                            }
                        }
                    }
                }
            }
        }
    }

    private var infoCard: some View {
        VStack(alignment: .leading, spacing: Theme.inside) {
            SectionHeader(title: "Details")
            VStack(spacing: 0) {
                InfoRow(icon: "clock", label: "Opening hours", value: "See today's hours on Apple Maps", chevron: true) { placeCard = item }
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
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
    }

    private var smallMap: some View {
        Map(initialPosition: .region(MKCoordinateRegion(center: place.coordinate, span: .init(latitudeDelta: 0.006, longitudeDelta: 0.006)))) {
            Annotation(place.name, coordinate: place.coordinate, anchor: .center) { Pin(experience: place.experience) }
        }
        .mapStyle(.standard(emphasis: .muted))
        .frame(height: 180)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .allowsHitTesting(false)
    }

    private var address: String {
        guard let p = item?.placemark else { return "Finding the address…" }
        let line = [p.subThoroughfare, p.thoroughfare].compactMap { $0 }.joined(separator: " ")
        return [line, p.locality, p.postalCode].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private func load() async {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = place.name
        request.region = MKCoordinateRegion(center: place.coordinate, latitudinalMeters: 1500, longitudinalMeters: 1500)
        request.resultTypes = .pointOfInterest
        item = try? await MKLocalSearch(request: request).start().mapItems.first
        if let item { scene = try? await MKLookAroundSceneRequest(mapItem: item).scene }
    }

    private func openGoogleMaps() {
        let q = "\(place.name) \(item?.placemark.locality ?? place.area)".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "https://www.google.com/maps/search/?api=1&query=\(q)") { UIApplication.shared.open(url) }
    }
}

struct ActionTile: View {
    let icon: String, title: String
    var disabled = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 18)).frame(height: 22).foregroundStyle(Theme.primary)
                Text(title).font(Typo.caption.weight(.medium)).foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity, minHeight: 66)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
    }
}

struct InfoRow: View {
    let icon: String, label: String, value: String
    var chevron = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 17)).frame(width: 22).foregroundStyle(Theme.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(Typo.caption).foregroundStyle(.secondary)
                    Text(value).font(Typo.body).foregroundStyle(.primary).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                if chevron { Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.tertiary) }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct Avatar: View {
    let friend: Friend
    var size: CGFloat = 40
    var body: some View {
        Text(friend.initials).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color(hue: friend.hue, saturation: 0.45, brightness: 0.7), in: Circle())
    }
}

struct IdentifiedImage: Identifiable {
    let image: UIImage
    var id: ObjectIdentifier { ObjectIdentifier(image) }
}
