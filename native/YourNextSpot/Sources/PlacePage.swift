import SwiftUI
import MapKit

/// One place: everything about it, and your history with it.
struct PlacePage: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    let place: Place
    /// Every sheet this page can show, on one modifier, so two never fight over the same view.
    private enum Sheet: Identifiable {
        case log, cover, edit(Visit), lists, web(URL)
        var id: String {
            switch self {
            case .log: "log"
            case .cover: "cover"
            case .edit(let v): "edit-" + v.id
            case .lists: "lists"
            case .web(let u): "web-" + u.absoluteString
            }
        }
    }
    @State private var sheet: Sheet? = Launch.once("-log") ? .log : Launch.once("-lists") ? .lists : nil
    @State private var lookupFailed = false
    @State private var coverVersion = 0

    @State private var item: MKMapItem?
    @State private var scene: MKLookAroundScene?
    @State private var placeCard: MKMapItem?
    @State private var chooseMaps = false
    @State private var saved = false
    @State private var deleting: Visit?
    @State private var viewing: UIImage?
    @State private var sharing: ShareCardContent?
    @State private var info: PlaceInfo?
    @State private var showWeek = false
    @State private var showStreet = false
    @ObservedObject private var coverPrefs = CoverPrefs.shared
    @State private var loadingInfo = true
    @State private var booking = false
    @State private var bookLink: BookingLink?

    /// The place, with a cuisine filled in from OpenStreetMap when Apple Maps only gave a category.
    private var enriched: Place {
        var p = place
        if p.realCuisine == nil, let c = info?.cuisineName { p.cuisine = c }
        return p
    }
    private var hours: OpeningHours? { info?.hours.flatMap(OpeningHours.init) }

    private var history: [Visit] { store.visits(at: place) }

    var body: some View {
        ScrollView {
            // Cards sit 12 apart, titled sections a little further; anything with nothing to show takes no room.
            TidyStack {
                hero
                header
                actions
                OtherOutlets(place: place)
                glance
                WordOnTheStreet(place: place)
                friendsSection.gapAbove(Theme.homeSection)
                goodToKnow.gapAbove(Theme.homeSection)
                infoCard.gapAbove(Theme.homeSection)
                if !history.isEmpty { historySection.gapAbove(Theme.homeSection) }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Theme.ground)
        .overlay(alignment: .top) {
            // A soft fade under the status bar, so scrolled content slips away instead of hitting a hard edge.
            GeometryReader { g in
                LinearGradient(stops: [.init(color: Theme.ground, location: 0), .init(color: Theme.ground, location: 0.55),
                                       .init(color: Theme.ground.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                    .frame(height: g.safeAreaInsets.top + 28)
                    .ignoresSafeArea(edges: .top)
            }
            .allowsHitTesting(false)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            if session.user?.admin == true, ownPhoto == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { sheet = .cover } label: { Image(systemName: "photo.on.rectangle.angled") }
                        .accessibilityLabel("Change cover photo")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { sharing = ShareCardContent.make(place: enriched, visit: history.first, store: store) } label: { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel("Share")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { sheet = .lists } label: { Image(systemName: store.isSaved(place) ? "bookmark.fill" : "bookmark") }
                    .accessibilityLabel(store.isSaved(place) ? "Saved. Change lists" : "Save to a list")
                    .sensoryFeedback(.selection, trigger: store.isSaved(place))
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 12) {
                PrimaryButton(title: history.isEmpty ? "I've been! Log it" : "Log round \(history.count + 1)", icon: history.isEmpty ? "plus" : "arrow.trianglehead.counterclockwise") { sheet = .log }
            }
            .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 6)
            .background {
                LinearGradient(colors: [Theme.ground.opacity(0), Theme.ground, Theme.ground], startPoint: .top, endPoint: .bottom)
                    .padding(.top, -18).ignoresSafeArea()
            }
        }
        .mapItemDetailSheet(item: $placeCard)
        .sheet(item: $sheet) { s in
            switch s {
            case .log: LogVisitView(place: enriched)
            case .cover: CoverPicker(place: place) { coverVersion += 1 }.presentationDetents([.large]).presentationCornerRadius(28)
            case .edit(let v): LogVisitView(place: v.place, editing: v)
            case .lists: SaveToListSheet(place: place).presentationDetents([.medium, .large]).presentationCornerRadius(28)
            case .web(let url): SafariView(url: url).ignoresSafeArea()
            }
        }
        .fullScreenCover(item: $sharing) { c in ShareComposer(content: c) }
        .task { await load() }
        .confirmationDialog("Delete this visit and its photos?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let d = deleting { withAnimation { store.deleteVisit(d) } } }
        }
        .fullScreenCover(item: Binding(get: { viewing.map(IdentifiedImage.init) }, set: { viewing = $0?.image })) { p in
            ZStack(alignment: .topTrailing) {
                Color.black.ignoresSafeArea()
                Image(uiImage: p.image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
                Button { viewing = nil } label: {
                    Image(systemName: "xmark").scaledFont(17, .semibold, cap: 1.35).foregroundStyle(.white)
                        .frame(width: 44, height: 44).background(.white.opacity(0.18), in: Circle())
                }
                .padding(16)
                .accessibilityLabel("Close photo")
            }
        }
    }

    /// Your own photo from a visit beats anything we can find online.
    private var ownPhoto: UIImage? {
        guard !coverPrefs.usesVenue(place.id) else { return nil }
        return history.lazy.compactMap { $0.photoFiles.first }.compactMap(PhotoCache.large).first
    }

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if showStreet, let scene { LookAroundPreview(initialScene: scene).transition(.opacity) }
                else if let mine = ownPhoto { Color.clear.overlay(Image(uiImage: mine).resizable().scaledToFill()) }
                else { PlaceThumb(place: place, item: item, size: CGSize(width: 900, height: 600), corner: 0, hero: true).id("\(item?.identifier?.rawValue ?? place.id)|\(coverVersion)") }
            }
            .frame(height: 340)
            .parallax(height: 340)
            .overlay {
                if !showStreet {
                    LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: .black.opacity(0.72), location: 1)], startPoint: .top, endPoint: .bottom)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if !showStreet {
                    VStack(alignment: .leading, spacing: 6) {
                        // One row of badges: what it is, how often you've been, and your verdict.
                        HStack(spacing: 6) {
                            HStack(spacing: 6) {
                                place.experience.glyph(color: .white).frame(width: 14, height: 14)
                                Text(place.experience.single)
                            }
                            .heroBadge(place.experience.color)
                            if !history.isEmpty {
                                Text(history.count == 1 ? "Been once" : "Been \(history.count)×").heroBadge(.black.opacity(0.45))
                                Label(history[0].rating.word, systemImage: history[0].rating.symbol).heroBadge(history[0].rating.color)
                            }
                        }
                        Text(place.name).font(Typo.display(32)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.7)
                        // Cuisine and city only: "City of Westminster" or "Tower Hamlets" is noise on a hero.
                        Text([enriched.realCuisine ?? "", place.city.ifEmpty(place.area)].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(Typo.secondary).foregroundStyle(.white.opacity(0.88)).lineLimit(1)
                    }
                    .padding(18)
                    .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topTrailing) {
                // Your photos and the street view share one row, on one line.
                HStack(spacing: 8) {
                    if !showStreet, history.contains(where: { $0.photos > 0 }) {
                        // Your photos, and the choice of cover: yours or the venue's.
                        Menu {
                            Button { coverPrefs.set(venue: false, for: place.id) } label: {
                                Label("Cover: your photo", systemImage: coverPrefs.usesVenue(place.id) ? "person.crop.square" : "checkmark")
                            }
                            Button { coverPrefs.set(venue: true, for: place.id) } label: {
                                Label("Cover: the venue's photo", systemImage: coverPrefs.usesVenue(place.id) ? "checkmark" : "building.2")
                            }
                        } label: {
                            Label("\(history.reduce(0) { $0 + $1.photos }) of your photos", systemImage: "lock.fill")
                                .font(Typo.caption.weight(.semibold))
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(.regularMaterial, in: Capsule())
                        }
                        .foregroundStyle(Theme.ink)
                    }
                    if scene != nil {
                        Button { withAnimation(.snappy) { showStreet.toggle() } } label: {
                            Label(showStreet ? "Back" : "See the street", systemImage: showStreet ? "photo" : "binoculars.fill")
                                .font(Typo.caption.weight(.semibold))
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(.regularMaterial, in: Capsule())
                        }
                        .buttonStyle(.pressable)
                    }
                }
                .padding(12)
            }
            .overlay(alignment: .bottomTrailing) {
                if !showStreet, ownPhoto == nil, let src = PlaceImages.shared.source(place, size: CGSize(width: 900, height: 600)), PlaceImages.isReal(src) {
                    Text(src == .google ? (PlaceImages.shared.credit(place, size: CGSize(width: 900, height: 600)) ?? "Google") : src == .website ? "Their website" : "Wikimedia")
                        .scaledFont(10, .medium).foregroundStyle(.white.opacity(0.75))
                        .padding(12)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var header: some View {
        HStack(spacing: 8) {
            if let st = hours?.status(in: item?.timeZone) {
                Circle().fill(st.open ? Color.green : Theme.primary).frame(width: 8, height: 8)
                Text(st.text).font(Typo.secondary.weight(.medium))
                Text("·").foregroundStyle(.secondary)
            }
            Text(history.isEmpty ? "Not been yet" : "Last went \(history[0].date)")
                .font(Typo.secondary.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            ActionTile(icon: "arrow.triangle.turn.up.right.diamond.fill", title: "Directions") { chooseMaps = true }
            .confirmationDialog("Open in", isPresented: $chooseMaps) {
                Button("Apple Maps") { Trips.shared.start(enriched); mapsItem.openInMaps() }
                Button("Google Maps") { Trips.shared.start(enriched); openGoogleMaps() }
            }
            if place.experience != .coffee {
                ActionTile(icon: "calendar.badge.plus", title: "Book") { if let l = bookLink, l.platform != "their website" { sheet = .web(l.url) } else { booking = true } }
                    .confirmationDialog("Book \(place.name)", isPresented: $booking, titleVisibility: .visible) {
                        if let l = bookLink { Button("Book on \(l.platform)") { sheet = .web(l.url) } }
                        if let p = item?.phoneNumber?.filter({ "+0123456789".contains($0) }), let url = URL(string: "tel:\(p)") {
                            Button("Call to book") { UIApplication.shared.open(url) }
                        }
                        if let site = item?.url, site != bookLink?.url { Button("Their \(siteLabel.lowercased())") { sheet = .web(site) } }
                        if let g = TableBooking.google(place, near: item?.placemark.locality ?? place.area) { Button("Find a table on Google") { UIApplication.shared.open(g) } }
                    } message: {
                        Text(bookLink == nil ? "They don't list an online booking page we can find." : "Opens their booking page. Chili never charges for this.")
                    }
            }
            ActionTile(icon: "phone.fill", title: "Call", disabled: item?.phoneNumber == nil) {
                if let p = item?.phoneNumber?.filter({ "+0123456789".contains($0) }), let url = URL(string: "tel:\(p)") { UIApplication.shared.open(url) }
            }
            ActionTile(icon: "safari.fill", title: siteLabel, disabled: item?.url == nil) { if let url = item?.url { UIApplication.shared.open(url) } }
        }
    }

    /// What you had here, from your own visits: a dish you keep coming back for is "your usual";
    /// otherwise what you had last time, all of it.
    private var usualOrder: (label: String, text: String)? {
        let u = Usual(history)
        guard let o = u.topOrder else { return nil }
        let had = u.orderCount > 1 ? o : (OrderText.summary(history.first { $0.order != nil }?.order) ?? o)
        return (u.orderCount > 1 ? "Your usual" : "You had", had)
    }

    /// Many venues list only a social page as their "website": say which.
    private var siteLabel: String {
        let host = item?.url?.host()?.lowercased() ?? ""
        if host.contains("facebook") { return "Facebook" }
        if host.contains("instagram") { return "Instagram" }
        return "Website"
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: Theme.inside) {
            SectionHeader(title: "Your visits")
            ForEach(history) { v in
                VisitPoster(visit: v, onPhoto: { viewing = $0 }) {
                    Button("Edit", systemImage: "pencil") { sheet = .edit(v) }
                    Button("Share", systemImage: "square.and.arrow.up") { sharing = ShareCardContent.make(place: enriched, visit: v, store: store) }
                    Button("Delete", systemImage: "trash", role: .destructive) { deleting = v }
                }
                .contentShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                .onTapGesture { sheet = .edit(v) }
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Opens this visit to edit")
                .contextMenu {
                    Button("Edit this visit", systemImage: "pencil") { sheet = .edit(v) }
                    Button("Share", systemImage: "square.and.arrow.up") { sharing = ShareCardContent.make(place: enriched, visit: v, store: store) }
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
                    // Tap a friend to see their profile.
                    ZoomLink(value: Route.friend(f.friend)) {
                        CardBox {
                            HStack(alignment: .top, spacing: 12) {
                                Avatar(friend: f.friend)
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(f.friend.name).font(Typo.headline).foregroundStyle(Theme.ink).lineLimit(1)
                                        Spacer()
                                        ScoreBadge(rating: f.rating).foregroundStyle(Theme.ink)
                                    }
                                    if !f.note.isEmpty { Text(f.note).font(Typo.secondary).foregroundStyle(Theme.ink) }
                                    Text(f.when).font(Typo.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .buttonStyle(.pressable)
                }
            }
        }
    }

    private var infoCard: some View {
        VStack(alignment: .leading, spacing: Theme.inside) {
            SectionHeader(title: "Details")
            VStack(spacing: 0) {
                Button { chooseMaps = true } label: { smallMap }.buttonStyle(.plain)
                InfoRow(icon: "mappin.and.ellipse", label: "Address", value: address, chevron: true) {
                    if lookupFailed { Task { await lookUp() } } else { chooseMaps = true }
                }
                Divider().padding(.leading, 52)
                hoursRow
                if let ig = info?.instagram {
                    Divider().padding(.leading, 52)
                    InfoRow(icon: "camera", label: "Instagram", value: ig.lastPathComponent.isEmpty ? "Open" : "@" + ig.lastPathComponent) { UIApplication.shared.open(ig) }
                }
            }
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
    }

    /// One card for the numbers, full width: what you had, then what you spent, hours, distance and how to pay
    /// side by side. Only what we know; nothing at all when we know none of it.
    @ViewBuilder private var glance: some View {
        let order = usualOrder
        let stats = glanceStats
        if order != nil || !stats.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                if let order {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(order.label).font(Typo.caption).foregroundStyle(.secondary)
                        Text(order.text).font(Typo.headline).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    }
                    if !stats.isEmpty { Divider() }
                }
                if !stats.isEmpty {
                    HStack(spacing: 0) {
                        ForEach(Array(stats.enumerated()), id: \.offset) { i, st in
                            if i > 0 { Rectangle().fill(Theme.ink.opacity(0.08)).frame(width: 1, height: 34) }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(st.label).font(Typo.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                                Text(st.value).font(.system(.body, weight: .semibold)).foregroundStyle(st.color)
                                    .lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, i > 0 ? 12 : 0)
                        }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .transition(.opacity)
        }
    }

    /// Up to three numbers: what you spent here first, then hours, distance, how to pay.
    private var glanceStats: [(label: String, value: String, color: Color)] {
        var out: [(String, String, Color)] = []
        if let sp = Usual(history).spend {
            out.append((history.count > 1 ? "You spend about" : "You spent", sp, Theme.ink))
        }
        if let st = hours?.status(in: item?.timeZone) {
            let short = st.text.replacingOccurrences(of: "Open · closes ", with: "Till ")
                .replacingOccurrences(of: "Closed · opens ", with: "Opens ")
                .replacingOccurrences(of: "Open 24 hours", with: "24 hours")
            out.append(("Hours", short, st.open ? Color.green : Theme.primary))
        }
        if let c = Here.shared.last {
            let m = CLLocation(latitude: place.lat, longitude: place.lng).distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
            out.append(("From you", Measurement(value: m, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road)), Theme.ink))
        }

        if out.count < 3, let pay = info?.facts.first(where: { ["Apple Pay", "Contactless", "Card only", "Cash only"].contains($0.text) }) {
            out.append(("Pay", pay.text, Theme.ink))
        }
        return out.prefix(3).map { (label: $0.0, value: $0.1, color: $0.2) }
    }

    /// Good to know: outdoor seats, Wi-Fi, diets, bookings, access. Mapped by people on OpenStreetMap.
    @ViewBuilder private var goodToKnow: some View {
        let facts = info?.facts ?? []
        if !facts.isEmpty {
            VStack(alignment: .leading, spacing: Theme.inside) {
                SectionHeader(title: "Good to know")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10, alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 14) {
                    ForEach(Array(facts.enumerated()), id: \.element) { i, f in
                        HStack(spacing: 10) {
                            Image(systemName: f.icon).scaledFont(15, .semibold, cap: 1.35)
                                .foregroundStyle(place.experience.color)
                                .frame(width: 32, height: 32)
                                .background(place.experience.color.opacity(0.12), in: Circle())
                            Text(f.text).font(Typo.secondary).lineLimit(2)
                        }
                        .staggerIn(i, step: 0.04)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            }
            .transition(.opacity)
        }
    }

    @ViewBuilder private var hoursRow: some View {
        if let h = hours {
            VStack(spacing: 0) {
                InfoRow(icon: "clock", label: "Opening hours", value: h.status(in: item?.timeZone)?.text ?? "See the week", chevron: false) {
                    withAnimation(.spring(duration: 0.4, bounce: 0.2)) { showWeek.toggle() }
                }
                .overlay(alignment: .trailing) {
                    Image(systemName: "chevron.down").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(showWeek ? 180 : 0)).padding(.trailing, 16).allowsHitTesting(false)
                }
                if showWeek {
                    let today = (Calendar.current.component(.weekday, from: .now) + 5) % 7
                    VStack(spacing: 8) {
                        ForEach(Array(h.rows.enumerated()), id: \.offset) { i, row in
                            HStack {
                                Text(row.day).frame(width: 48, alignment: .leading)
                                Text(row.hours).foregroundStyle(row.hours == "Closed" ? .secondary : .primary)
                                Spacer()
                            }
                            .font(i == today ? Typo.secondary.weight(.semibold) : Typo.secondary)
                            .foregroundStyle(i == today ? Theme.primary : .primary)
                        }
                        Text("Hours from OpenStreetMap. Worth a check before a long trip.").font(Typo.caption).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 2)
                    }
                    .padding(.leading, 52).padding(.trailing, 16).padding(.bottom, 14)
                    .transition(.opacity)
                }
            }
        } else if let raw = info?.hours {
            InfoRow(icon: "clock", label: "Opening hours", value: raw.replacingOccurrences(of: "; ", with: "\n")) {}
        } else {
            InfoRow(icon: "clock", label: "Opening hours", value: info == nil && loadingInfo ? "Checking…" : item == nil ? "Not listed" : "Not listed. Tap for Apple Maps",
                    chevron: item != nil) { if let item { placeCard = item } }
        }
    }

    private var smallMap: some View {
        Map(initialPosition: .region(MKCoordinateRegion(center: place.coordinate, span: .init(latitudeDelta: 0.006, longitudeDelta: 0.006)))) {
            Annotation(place.name, coordinate: place.coordinate, anchor: .center) { Pin(experience: place.experience) }
        }
        .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
        .frame(height: 150)
        .allowsHitTesting(false)
    }

    private var address: String {
        guard let p = item?.placemark else {
            return lookupFailed ? "Couldn't find the address. Tap to try again" : "Finding the address…"
        }
        let line = [p.subThoroughfare, p.thoroughfare].compactMap { $0 }.joined(separator: " ")
        return [line, p.locality, p.postalCode].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// Apple Maps' own entry, or a pin at the spot's coordinates when the lookup failed, so directions always work.
    private var mapsItem: MKMapItem {
        if let item { return item }
        let m = MKMapItem(placemark: MKPlacemark(coordinate: place.coordinate))
        m.name = place.name
        return m
    }

    private func load() async {
        async let details: PlaceInfo? = PlaceInfoStore.shared.info(for: place)
        await lookUp()
        let found = await details
        if place.experience != .coffee {
            let site = item?.url ?? found?.website.flatMap { URL(string: $0.hasPrefix("http") ? $0 : "https://" + $0) }
            bookLink = await TableBooking.find(place, site: site)
        }
        withAnimation(.snappy) { info = found; loadingInfo = false }
    }

    private func lookUp() async {
        withAnimation { lookupFailed = false }
        // Exact match by Apple's ID when we have one, so a chain's other outlets never get mixed up.
        if let id = MKMapItem.Identifier(rawValue: place.id), let exact = try? await MKMapItemRequest(mapItemIdentifier: id).mapItem {
            item = exact
        } else {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = place.name
            request.region = MKCoordinateRegion(center: place.coordinate, latitudinalMeters: 1500, longitudinalMeters: 1500)
            request.resultTypes = .pointOfInterest
            let here = CLLocation(latitude: place.lat, longitude: place.lng)
            item = (try? await MKLocalSearch(request: request).start().mapItems)?
                .min { CLLocation(latitude: $0.placemark.coordinate.latitude, longitude: $0.placemark.coordinate.longitude).distance(from: here)
                     < CLLocation(latitude: $1.placemark.coordinate.latitude, longitude: $1.placemark.coordinate.longitude).distance(from: here) }
        }
        if item == nil { withAnimation { lookupFailed = true } }
        if let item, let s = try? await MKLookAroundSceneRequest(mapItem: item).scene { withAnimation { scene = s } }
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
                Image(systemName: icon).scaledFont(18, cap: 1.35).frame(height: 22).foregroundStyle(Theme.primaryText)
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
                Image(systemName: icon).scaledFont(17, cap: 1.35).frame(width: 22).foregroundStyle(Theme.primaryText)
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(Typo.caption).foregroundStyle(.secondary)
                    Text(value).font(Typo.body).foregroundStyle(.primary).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                if chevron { Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(.tertiary) }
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
    @ObservedObject private var avatars = AvatarStore.shared
    var body: some View {
        Group {
            if let photo = avatars.image(for: friend.id, version: friend.avatarVersion) {
                Image(uiImage: photo).resizable().scaledToFill().frame(width: size, height: size).clipShape(Circle())
            } else {
                Text(friend.initials).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(Theme.avatar(friend.hue), in: Circle())
            }
        }
        .task(id: friend.avatarVersion) { await avatars.load(friend.id, version: friend.avatarVersion) }
    }
}

struct IdentifiedImage: Identifiable {
    let image: UIImage
    var id: ObjectIdentifier { ObjectIdentifier(image) }
}


/// Editors only: choose which of Google's photos is this place's cover, for everyone.
/// Loading the choices uses a few of the day's photo allowance, so it's kept to four.
struct CoverPicker: View {
    let place: Place
    var onPicked: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var options: PlaceImages.CoverCandidates?
    @State private var images: [Int: UIImage] = [:]
    @State private var error: String?
    @State private var saving: Int?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Pick the photo everyone sees at the top of \(place.name).")
                        .font(Typo.secondary).foregroundStyle(.secondary)
                    if let error {
                        Text(error).font(Typo.secondary).foregroundStyle(Theme.primaryText)
                    } else if let options {
                        ForEach(options.candidates) { c in
                            Button { Task { await choose(c) } } label: { tile(c, current: c.rank == options.current) }
                                .buttonStyle(.plain)
                                .disabled(images[c.rank] == nil || saving != nil)
                        }
                    } else {
                        ForEach(0..<3, id: \.self) { _ in
                            Shimmer(tint: place.experience.color).frame(height: 220).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                    }
                }
                .padding(16)
            }
            .background(Theme.ground)
            .navigationTitle("Cover photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .task { await load() }
    }

    private func tile(_ c: PlaceImages.CoverCandidate, current: Bool) -> some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let img = images[c.rank] { Image(uiImage: img).resizable().scaledToFill() }
                else { Shimmer(tint: place.experience.color) }
            }
            .frame(height: 220).frame(maxWidth: .infinity).clipped()
            HStack(spacing: 8) {
                if current { Label("Cover now", systemImage: "checkmark.circle.fill").font(Typo.caption.weight(.semibold)) }
                Spacer()
                if let a = c.attribution { Text(a).font(Typo.caption).lineLimit(1) }
            }
            .foregroundStyle(.white)
            .padding(12)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom))
            if saving == c.rank { Color.black.opacity(0.35).overlay(ProgressView().tint(.white)) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(current ? Theme.primary : .clear, lineWidth: 3))
    }

    private func load() async {
        do {
            let o = try await PlaceImages.shared.coverCandidates(place)
            options = o
            if o.candidates.isEmpty { error = "Google has no photos of this place." }
            await withTaskGroup(of: (Int, UIImage?).self) { group in
                for c in o.candidates {
                    group.addTask {
                        let data = try? await URLSession.shared.data(from: c.url).0
                        return (c.rank, data.flatMap(UIImage.init(data:)))
                    }
                }
                for await (rank, img) in group { if let img { images[rank] = img } }
            }
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't load the photos. Try again later."
        }
    }

    private func choose(_ c: PlaceImages.CoverCandidate) async {
        guard let img = images[c.rank] else { return }
        saving = c.rank
        defer { saving = nil }
        do {
            try await PlaceImages.shared.setCover(place, to: c, image: img)
            onPicked()
            dismiss()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't save the cover. Try again."
        }
    }
}


private extension View {
    /// The pill style for the badges on a place's photo: white text on a solid colour, always readable.
    func heroBadge(_ fill: Color) -> some View {
        self.font(Typo.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(fill, in: Capsule())
    }
}


/// One of your visits as a little poster: the photo across the top (swipe through them), your verdict on it,
/// then everything you had, what it cost, who came and what you said.
struct VisitPoster<Actions: View>: View {
    let visit: Visit
    var onPhoto: (UIImage) -> Void = { _ in }
    @ViewBuilder var actions: Actions
    @State private var page = 0

    private var dishes: [String] { OrderText.items(visit.order) }
    private var cost: String? { visit.answer("cost") }
    /// The experience's other questions (not the order or the bill), as label and answer.
    private var others: [(String, String)] {
        visit.answers.filter { !["order", "cost", "costTable", "The dish", "Your order", "Your poison", "The damage"].contains($0.key) }
            .filter { !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }
            .sorted { $0.key < $1.key }
            .map { (Experience.answerLabel($0.key), $0.value) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            VStack(alignment: .leading, spacing: 14) {
                if !dishes.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(dishes.count == 1 ? "You had" : "You had \(dishes.count) things").font(Typo.caption.weight(.semibold)).foregroundStyle(.secondary)
                        FlowLayout(spacing: 6) {
                            ForEach(Array(dishes.enumerated()), id: \.offset) { _, d in
                                Text(d).font(.system(.subheadline, weight: .medium))
                                    .padding(.horizontal, 11).padding(.vertical, 7)
                                    .background(visit.rating.color.opacity(0.12), in: Capsule())
                            }
                        }
                    }
                }
                if cost != nil || !visit.with.isEmpty {
                    HStack(spacing: 16) {
                        if let cost { Label(cost, systemImage: "creditcard.fill") }
                        if !visit.with.isEmpty { Label("With \(visit.with.joined(separator: ", "))", systemImage: "person.2.fill").lineLimit(2) }
                    }
                    .font(Typo.secondary).foregroundStyle(.secondary)
                }
                ForEach(others, id: \.0) { q, a in
                    (Text(q + ": ").foregroundStyle(.secondary) + Text(a)).font(Typo.secondary)
                }
                if !visit.note.isEmpty {
                    Text("\u{201C}\(visit.note)\u{201D}").font(Typo.body).italic()
                }
                if !visit.vibes.isEmpty {
                    Text(visit.vibes.joined(separator: " · ")).font(Typo.caption).foregroundStyle(visit.place.experience.color)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    private var header: some View {
        ZStack(alignment: .bottomLeading) {
            if visit.photoFiles.count > 1 {
                TabView(selection: $page) {
                    ForEach(Array(visit.photoFiles.enumerated()), id: \.offset) { i, f in
                        photo(f).tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .automatic))
            } else if let f = visit.photoFiles.first {
                photo(f)
            } else {
                PlaceThumb(place: visit.place, size: CGSize(width: 900, height: 600), corner: 0, hero: true)
            }
            LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom)
                .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    RatingMark(rating: visit.rating, size: 16)
                    Text(visit.rating.word).font(.system(.subheadline, weight: .semibold))
                }
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(.white, in: Capsule())
                .foregroundStyle(Color(uiColor: UIColor(hex: 0x1E1A16)))
                Text("\(visit.date) · \(visit.moment)").font(.system(.subheadline, weight: .semibold)).foregroundStyle(.white)
            }
            .padding(14)
            .padding(.bottom, visit.photoFiles.count > 1 ? 14 : 0)
            .allowsHitTesting(false)
        }
        .frame(height: 210)
        .frame(maxWidth: .infinity)
        .clipped()
        .overlay(alignment: .topTrailing) {
            Menu { actions } label: {
                Image(systemName: "ellipsis").scaledFont(15, .bold, cap: 1.35).foregroundStyle(.white)
                    .frame(width: 34, height: 34).background(.black.opacity(0.35), in: Circle())
            }
            .padding(10)
            .accessibilityLabel("Visit options")
        }
    }

    @ViewBuilder private func photo(_ f: String) -> some View {
        if let img = PhotoCache.large(f) {
            Color.clear.overlay(Image(uiImage: img).resizable().scaledToFill()).clipped()
                .contentShape(Rectangle())
                .onTapGesture { onPhoto(img) }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Photo")
                .accessibilityHint("Opens it full screen")
        } else {
            PlaceThumb(place: visit.place, size: CGSize(width: 900, height: 600), corner: 0, hero: true)
        }
    }
}
