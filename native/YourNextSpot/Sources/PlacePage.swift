import SwiftUI
import MapKit

/// One place: everything about it, and your history with it.
struct PlacePage: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    let place: Place
    /// A friend's visit this page was opened from (a card at the top of Friends): their take shows first, up top.
    var take: FriendVisit? = nil
    /// Every sheet this page can show, on one modifier, so two never fight over the same view.
    private enum Sheet: Identifiable {
        case log, cover, edit(Visit), visit(Visit), lists, web(URL)
        var id: String {
            switch self {
            case .log: "log"
            case .cover: "cover"
            case .edit(let v): "edit-" + v.id
            case .visit(let v): "visit-" + v.id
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
    /// A visit's photos open full screen, swiping across all of them.
    @State private var viewing: Viewing?
    private struct Viewing: Identifiable { let items: [MediaItem]; let start: Int; var id: String { (items.first?.id ?? "") + "#\(start)" } }
    @State private var sharing: ShareCardContent?
    @State private var opened = 0
    @State private var info: PlaceInfo?
    @State private var showWeek = false
    @State private var showStreet = false
    @ObservedObject private var coverPrefs = CoverPrefs.shared
    @ObservedObject private var closedPlaces = ClosedPlaces.shared
    @ObservedObject private var diet = Dietary.shared
    @State private var loadingInfo = true
    @State private var booking = false
    @State private var bookLink: BookingLink?
    /// Three or more people called it Obsessed: the venue has a Loved on Chili page to send them (G4).
    @State private var loved: LovedOnChili?

    /// The place, with a cuisine filled in from OpenStreetMap when Apple Maps only gave a category.
    private var enriched: Place {
        var p = place
        if p.realCuisine == nil, let c = info?.cuisineName { p.cuisine = c }
        return p
    }
    private var hours: OpeningHours? { info?.hours.flatMap(OpeningHours.init) }

    private var history: [Visit] { store.visits(at: place) }

    /// Closed for good: one quiet line, and a way to say it's still going.
    private var closedNote: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            ClosedForGoodLabel()
            Text(closedPlaces.saidClosed(place) ? "You said so. It's left out of picks." : "People on Chili say so. It's left out of picks.")
                .font(.system(.footnote)).foregroundStyle(Ember.ink3).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if closedPlaces.saidClosed(place) {
                Button("Still open") { Task { await closedPlaces.unflag(place) } }
                    .buttonStyle(.textLink)
                    .frame(minHeight: 44)
            }
        }
    }

    /// The photo has scrolled away: the bar gets a char backdrop.
    @State private var pastHero = false
    static let heroHeight: CGFloat = 470

    var body: some View {
        ScrollView {
            // Ember: the photo edge to edge, the name where it fades, plain round actions, then rows, not boxes.
            TidyStack(spacing: 0) {
                hero
                actions.padding(.horizontal, Theme.margin).gapAbove(22)
                if closedPlaces.isClosed(place) { closedNote.padding(.horizontal, Theme.margin).gapAbove(18).transition(.opacity) }
                if let take { friendTake(take).padding(.horizontal, Theme.margin).gapAbove(30) }
                rows.padding(.horizontal, Theme.margin).gapAbove(26)
                OtherOutlets(place: place).padding(.horizontal, Theme.margin).gapAbove(28)
                goodToKnow.padding(.horizontal, Theme.margin).gapAbove(40)
                infoCard.padding(.horizontal, Theme.margin).gapAbove(40)
                if !history.isEmpty { historySection.padding(.horizontal, Theme.margin).gapAbove(44) }
            }
            .padding(.bottom, 24)
            .readableColumn()
        }
        .ignoresSafeArea(edges: .top)
        // No frosted band behind the bar over the photo: the buttons sit straight on it in their own glass.
        .noTopEdgeEffect(!pastHero)
        .onScrollGeometryChange(for: Bool.self) { g in g.contentOffset.y > Self.heroHeight - 140 } action: { _, past in
            withAnimation(Weight.fade) { pastHero = past }
        }
        .background(Theme.ground)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.ground, for: .navigationBar)
        .toolbarBackground(pastHero ? .visible : .hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(place.name).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(2).minimumScaleFactor(0.6).multilineTextAlignment(.center).opacity(pastHero ? 1 : 0)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Share a card", systemImage: "rectangle.portrait.on.rectangle.portrait") {
                        sharing = ShareCardContent.make(place: enriched, visit: history.first, store: store)
                    }
                    // For the venue: print it, or send it to them. It points people to Chili.
                    Button("Table card for the venue", systemImage: "qrcode") {
                        RichShare.present(image: VenueTableCard.image(enriched, rating: history.first?.rating), url: nil,
                                          text: String(localized: "\(enriched.name) on Chili"), title: String(localized: "\(enriched.name) table card"))
                    }
                    if scene != nil {
                        Button(showStreet ? "Back to the photo" : "See the street", systemImage: showStreet ? "photo" : "binoculars") {
                            withAnimation(Weight.settle) { showStreet.toggle() }
                        }
                    }
                    if history.contains(where: { $0.photos > 0 }) {
                        // Your photos, and the choice of cover: yours or the venue's.
                        Button { coverPrefs.set(venue: false, for: place.id) } label: {
                            Label("Cover: your photo", systemImage: coverPrefs.usesVenue(place.id) ? "person.crop.square" : "checkmark")
                        }
                        Button { coverPrefs.set(venue: true, for: place.id) } label: {
                            Label("Cover: the venue's photo", systemImage: coverPrefs.usesVenue(place.id) ? "checkmark" : "building.2")
                        }
                    }
                    if session.user?.admin == true, ownPhoto == nil {
                        Button("Change cover photo", systemImage: "photo.on.rectangle.angled") { sheet = .cover }
                    }
                    // Shut for good: say so (it's dimmed and left out of picks), or take it back.
                    Divider()
                    if closedPlaces.saidClosed(place) {
                        Button("It's still open", systemImage: "arrow.uturn.backward") { Task { await closedPlaces.unflag(place) } }
                    } else if !closedPlaces.isClosed(place) {
                        Button("Closed for good?", systemImage: "xmark.circle") { Task { await closedPlaces.flag(place) } }
                    }
                } label: { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel("Share and more")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { sheet = .lists } label: { Image(systemName: store.isSaved(place) ? "bookmark.fill" : "bookmark") }
                    .accessibilityLabel(store.isSaved(place) ? "Saved. Change lists" : "Save to a list")
                    .sensoryFeedback(.selection, trigger: store.isSaved(place))
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        .tint(Ember.ink)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 12) {
                PrimaryButton(title: history.isEmpty ? String(localized: "I've been! Log it") : String(localized: "Log round \(history.count + 1)"), icon: history.isEmpty ? "plus" : nil) { sheet = .log }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 10).padding(.bottom, 6)
            .readableColumn()
            .background {
                LinearGradient(colors: [Theme.ground.opacity(0), Theme.ground, Theme.ground], startPoint: .top, endPoint: .bottom)
                    .padding(.top, -18).ignoresSafeArea()
            }
        }
        .mapItemDetailSheet(item: $placeCard)
        .sheet(item: $sheet) { s in
            switch s {
            case .log: LogVisitView(place: enriched)
            case .cover: CoverPicker(place: place) { coverVersion += 1 }.presentationDetents([.large]).presentationBackground(Theme.ground).presentationCornerRadius(28)
            case .edit(let v): LogVisitView(place: v.place, editing: v)
            case .visit(let v):
                VisitDetailView(visit: store.visits.first { $0.id == v.id } ?? v,
                                onEdit: { sheet = .edit(v) },
                                onShare: { after(sheetCloses: { sharing = ShareCardContent.make(place: enriched, visit: v, store: store) }) },
                                onDelete: { after(sheetCloses: { deleting = v }) })
            case .lists: SaveToListSheet(place: place).presentationDetents([.medium, .large]).presentationBackground(Theme.ground).presentationCornerRadius(28)
            case .web(let url): SafariView(url: url).ignoresSafeArea()
            }
        }
        .fullScreenCover(item: $sharing) { c in ShareComposer(content: c) }
        .task {
            #if !APPCLIP
            OutNow.placeOpened(place)
            #endif
            #if DEBUG
            // Screenshots: open the edit sheet on the latest visit here, optionally with an order typed before dishes were itemised.
            if Launch.once("-edit"), var v = history.first {
                if let o = Launch.value("-order") { v.answers["order"] = o; v.answers["dishes"] = nil }
                if let d = Launch.value("-dishes") { v.answers["dishes"] = d }
                if let c = Launch.value("-cost") { v.answers["cost"] = c }
                sheet = .edit(v)
            }
            if Launch.once("-visit"), let v = history.first { sheet = .visit(v) }
            #endif
            // Opened from a chili or comment push about your visit here: straight to that visit and its comments.
            if let key = AppRouter.shared.ownVisitToOpen, let v = history.first(where: { $0.id == key }) {
                AppRouter.shared.ownVisitToOpen = nil
                sheet = .visit(v)
            }
            await load()
        }
        .confirmationDialog(deleting.map(Outing.deleteQuestion) ?? String(localized: "Delete this visit and its photos?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let d = deleting { withAnimation { store.undoable(String(localized: "Deleted your visit to \(d.place.name)")) { store.deleteVisit(d) } } } }
        }
        .sensoryFeedback(.selection, trigger: opened)
        .fullScreenCover(item: $viewing) { v in MediaViewer(items: v.items, start: v.start) }
    }

    /// Close the visit sheet, then do something that needs the page (a share or a delete).
    private func after(sheetCloses action: @escaping () -> Void) {
        sheet = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: action)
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
                else { PlaceThumb(place: place, item: item, size: CGSize(width: 900, height: 1000), corner: 0, hero: true, artBottom: 130).id("\(item?.identifier?.rawValue ?? place.id)|\(coverVersion)") }
            }
            .frame(height: Self.heroHeight)
            .parallax(height: Self.heroHeight)
            .clipped()
            .overlay {
                if !showStreet {
                    // A veil under the status bar; fading into char where the name sits.
                    LinearGradient(stops: [.init(color: Ember.clockVeil, location: 0), .init(color: Ember.clockVeil.opacity(0), location: 0.24),
                                           .init(color: .clear, location: 0.45), .init(color: Theme.ground.opacity(0.8), location: 0.82),
                                           .init(color: Theme.ground, location: 1)], startPoint: .top, endPoint: .bottom)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if !showStreet, ownPhoto == nil, let src = PlaceImages.shared.source(place, size: CGSize(width: 900, height: 1000)), PlaceImages.isReal(src) {
                    Text(src == .google ? (PlaceImages.shared.credit(place, size: CGSize(width: 900, height: 1000)) ?? "Google") : src == .website ? String(localized: "Their website") : "Wikimedia")
                        .scaledFont(10, .medium).foregroundStyle(Ember.ink3)
                        .padding(.horizontal, Theme.margin).padding(.bottom, 8)
                }
            }
            if !showStreet {
                VStack(alignment: .leading, spacing: 6) {
                    Text(place.name).font(Typo.display(40)).tracking(-1.2).foregroundStyle(Ember.ink).lineLimit(4).minimumScaleFactor(0.6)
                    Text([loc(place.experience.single), loc(enriched.realCuisine ?? ""), place.area.ifEmpty(place.city)].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(1)
                    // Only when the place says so itself (a vegan café, a halal kitchen): never a guess.
                    if diet.fitsClearly(enriched) { FitsYouChip().padding(.top, 2).transition(.opacity) }
                    if let v = history.first {
                        HStack(spacing: 6) {
                            RatingMark(rating: v.rating, size: 18)
                            Text(v.rating.word).foregroundStyle(Ember.ink)
                            Text("· " + (history.count == 1 ? String(localized: "been once") : String(localized: "been \(history.count) times"))).foregroundStyle(Ember.ink2)
                        }
                        .font(.system(.subheadline, weight: .medium))
                        .padding(.top, 2)
                    }
                }
                .padding(.horizontal, Theme.margin)
                .padding(.bottom, 14)
                .allowsHitTesting(false)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
        }
    }

    /// Rows with fine lines, not boxes: hours, what you had, what you spend, when you last went, how far, friends.
    private var rows: some View {
        let order = usualOrder
        // The take shown above isn't listed again here.
        let fv = store.friendVisits.filter { $0.place.id == place.id && $0.id != take?.id }
        return VStack(spacing: 0) {
            Hairline()
            hoursRow
            if let order { Hairline(); line(order.label, order.text) }
            if let sp = Usual(history).spend { Hairline(); line(history.count > 1 ? String(localized: "You spend about") : String(localized: "You spent"), sp) }
            if let v = history.first { Hairline(); line(String(localized: "Last went"), v.date) }
            if let c = Here.shared.last {
                let m = CLLocation(latitude: place.lat, longitude: place.lng).distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
                Hairline(); line(String(localized: "From you"), Measurement(value: m, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road)))
            }
            if let pay = info?.facts.first(where: { f in ["Apple Pay", "Contactless", "Card only", "Cash only"].contains { $0 == f.text || loc($0) == f.text } }) {
                Hairline(); line(String(localized: "Pay"), loc(pay.text))
            }
            ForEach(Array(fv.enumerated()), id: \.element.id) { i, f in
                Hairline()
                // Tap a friend to see their visit here.
                ZoomLink(value: Route.friendVisit(f)) {
                    HStack(spacing: 10) {
                        Text(i == 0 ? "Friends" : "").font(.system(.body)).foregroundStyle(Ember.ink2)
                        Spacer(minLength: 8)
                        Avatar(friend: f.friend, size: 28)
                        Text("\(f.friend.name.split(separator: " ").first.map(String.init) ?? f.friend.name) · \(f.rating.word)")
                            .font(.system(.body)).foregroundStyle(Ember.ink).lineLimit(1)
                    }
                    .padding(.vertical, 14)
                }
                .buttonStyle(.row)
                .accessibilityLabel("\(f.friend.name): \(f.rating.word)")
            }
            if let loved {
                Hairline()
                LovedOnChiliRow(place: place, loved: loved).transition(.opacity)
            }
            // What people are saying is read by AI on our server: only while that's switched on.
            if Session.shared.user?.ai == true {
                Hairline()
                WordOnTheStreet(place: place)
            }
            Hairline()
        }
    }

    /// One friend's visit, up top: who and when (tap for the whole visit), their verdict, then what they said.
    private func friendTake(_ v: FriendVisit) -> some View {
        let name = v.friend.name.split(separator: " ").first.map(String.init) ?? v.friend.name
        let sameYear = Calendar.current.isDate(v.visitDate, equalTo: .now, toGranularity: .year)
        let date = sameYear ? v.visitDate.formatted(.dateTime.day().month(.wide)) : v.visitDate.formatted(.dateTime.day().month(.wide).year())
        let hot = v.rating == .obsessed
        return VStack(alignment: .leading, spacing: 14) {
            ZoomLink(value: Route.friendVisit(v)) {
                HStack(spacing: 12) {
                    Avatar(friend: v.friend, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(name)'s take").font(Typo.display(24)).tracking(-0.7).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.8)
                        Text("Went \(date)").font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    EmberChevron()
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.row)
            .accessibilityHint("Opens \(name)'s visit")
            HStack(spacing: 7) {
                Circle().fill(hot ? AnyShapeStyle(Color.white) : AnyShapeStyle(v.rating.emberText)).frame(width: 8, height: 8)
                Text(v.rating.word).font(.system(.subheadline, weight: .semibold)).foregroundStyle(hot ? Color.white : Ember.ink)
            }
            .padding(.horizontal, 14).frame(minHeight: 34)
            .background {
                if hot { EmberFill(shape: Capsule(), glow: false) } else { Capsule().fill(Ember.wash) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(name)'s verdict: \(v.rating.word)")
            if !v.note.isEmpty {
                Text("\u{201C}\(v.note)\u{201D}").font(.system(.body)).foregroundStyle(Ember.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ label: String, _ value: String, color: Color = Ember.ink) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(label).font(.system(.body)).foregroundStyle(Ember.ink2)
            Spacer(minLength: 8)
            Text(value).font(.system(.body)).foregroundStyle(color).multilineTextAlignment(.trailing).lineLimit(3)
        }
        .padding(.vertical, 16)
        .accessibilityElement(children: .combine)
    }

    /// A place with a booking page gets a full-width button to it, opened inside Chili; the rest get the round Book.
    private var actions: some View {
        VStack(spacing: 18) {
            roundActions
            if let l = bookLink {
                VStack(spacing: 6) {
                    EmberButton(title: String(localized: "Book a table"), icon: "calendar") { sheet = .web(l.url) }
                        .accessibilityHint("Opens \(l.platform)")
                    Text("On \(l.platform). Chili never charges for this.").font(Typo.caption).foregroundStyle(Ember.ink2)
                }
                .transition(.opacity)
            }
        }
        .animation(Weight.fade, value: bookLink)
    }

    private var roundActions: some View {
        HStack(alignment: .top, spacing: 0) {
            RoundAction(icon: "arrow.triangle.turn.up.right.diamond", label: String(localized: "Directions")) { chooseMaps = true }
                .frame(maxWidth: .infinity)
                .confirmationDialog("Open in", isPresented: $chooseMaps) {
                    Button("Apple Maps") { Trips.shared.start(enriched); mapsItem.openInMaps() }
                    Button("Google Maps") { Trips.shared.start(enriched); openGoogleMaps() }
                }
            if place.experience != .coffee, bookLink == nil {
                RoundAction(icon: "calendar", label: String(localized: "Book")) { booking = true }
                    .frame(maxWidth: .infinity)
                    .sheet(isPresented: $booking) {
                        BookSheet(place: place, link: bookLink, phone: item?.phoneNumber, site: item?.url,
                                  google: TableBooking.google(place, near: item?.placemark.locality ?? place.area)) { url in sheet = .web(url) }
                            .presentationDetents([.medium]).presentationBackground(Theme.ground)
                    }
            }
            RoundAction(icon: "phone", label: String(localized: "Call")) {
                if let p = item?.phoneNumber?.filter({ "+0123456789".contains($0) }), let url = URL(string: "tel:\(p)") { UIApplication.shared.open(url) }
            }
            .disabled(item?.phoneNumber == nil)
            .frame(maxWidth: .infinity)
            RoundAction(icon: "globe", label: siteLabel) { if let url = item?.url { UIApplication.shared.open(url) } }
                .disabled(item?.url == nil)
                .frame(maxWidth: .infinity)
        }
    }

    /// What you had here, from your own visits: a dish you keep coming back for is "your usual";
    /// otherwise what you had last time, all of it.
    private var usualOrder: (label: String, text: String)? {
        let u = Usual(history)
        guard let o = u.topOrder else { return nil }
        let had = u.orderCount > 1 ? o : (OrderText.summary(history.first { $0.order != nil }?.order) ?? o)
        return (u.orderCount > 1 ? String(localized: "Your usual") : String(localized: "You had"), had)
    }

    /// Many venues list only a social page as their "website": say which.
    private var siteLabel: String {
        let host = item?.url?.host()?.lowercased() ?? ""
        if host.contains("facebook") { return "Facebook" }
        if host.contains("instagram") { return "Instagram" }
        return String(localized: "Website")
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: Theme.inside) {
            EmberTitle(title: String(localized: "Your visits"))
            ForEach(history) { v in
                VisitPoster(visit: v, onPhoto: { viewing = Viewing(items: MediaItem.of(v), start: $0) }) {
                    Button("Edit", systemImage: "pencil") { sheet = .edit(v) }
                    Button("Share", systemImage: "square.and.arrow.up") { sharing = ShareCardContent.make(place: enriched, visit: v, store: store) }
                    Button("Delete", systemImage: "trash", role: .destructive) { deleting = v }
                }
                .contentShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                .onTapGesture { opened += 1; sheet = .visit(v) }
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Opens this visit")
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
                SectionHeader(title: String(localized: "Friends who've been"))
                ForEach(fv) { f in
                    // Tap a friend to see their visit here.
                    ZoomLink(value: Route.friendVisit(f)) {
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
                                    Text(f.when).font(Typo.caption).foregroundStyle(Ember.ink2)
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
            EmberTitle(title: String(localized: "Details"))
            Button { chooseMaps = true } label: { smallMap.clipShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous)) }.buttonStyle(.pressable)
            VStack(spacing: 0) {
                InfoRow(icon: "mappin.and.ellipse", label: String(localized: "Address"), value: address, chevron: true) {
                    if lookupFailed { Task { await lookUp() } } else { chooseMaps = true }
                }
                if let ig = info?.instagram {
                    Hairline()
                    InfoRow(icon: "camera", label: "Instagram", value: ig.lastPathComponent.isEmpty ? String(localized: "Open") : "@" + ig.lastPathComponent) { UIApplication.shared.open(ig) }
                }
            }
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
                        Text(order.label).font(Typo.caption).foregroundStyle(Ember.ink2)
                        Text(order.text).font(Typo.headline).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    }
                    if !stats.isEmpty { Divider() }
                }
                if !stats.isEmpty {
                    HStack(spacing: 0) {
                        ForEach(Array(stats.enumerated()), id: \.offset) { i, st in
                            if i > 0 { Rectangle().fill(Theme.ink.opacity(0.08)).frame(width: 1, height: 34) }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(st.label).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1).minimumScaleFactor(0.8)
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
            .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .transition(.opacity)
        }
    }

    /// Up to three numbers: what you spent here first, then hours, distance, how to pay.
    private var glanceStats: [(label: String, value: String, color: Color)] {
        var out: [(String, String, Color)] = []
        if let sp = Usual(history).spend {
            out.append((history.count > 1 ? String(localized: "You spend about") : String(localized: "You spent"), sp, Theme.ink))
        }
        if let st = hours?.status(in: item?.timeZone) {
            var short = st.text.replacingOccurrences(of: "Open · closes ", with: "Till ")
                .replacingOccurrences(of: "Closed · opens ", with: "Opens ")
                .replacingOccurrences(of: "Open 24 hours", with: "24 hours")
            // Another language: what comes after "Open · ", on its own.
            if let dot = short.range(of: " · ") { short = short[dot.upperBound...].prefix(1).uppercased() + String(short[dot.upperBound...].dropFirst()) }
            out.append((String(localized: "Hours"), short, st.open ? Color.green : Theme.primary))
        }
        if let c = Here.shared.last {
            let m = CLLocation(latitude: place.lat, longitude: place.lng).distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
            out.append((String(localized: "From you"), Measurement(value: m, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road)), Theme.ink))
        }

        if out.count < 3, let pay = info?.facts.first(where: { f in ["Apple Pay", "Contactless", "Card only", "Cash only"].contains { $0 == f.text || loc($0) == f.text } }) {
            out.append((String(localized: "Pay"), loc(pay.text), Theme.ink))
        }
        return out.prefix(3).map { (label: $0.0, value: $0.1, color: $0.2) }
    }

    /// Good to know: outdoor seats, Wi-Fi, diets, bookings, access. Mapped by people on OpenStreetMap.
    @ViewBuilder private var goodToKnow: some View {
        let facts = info?.facts ?? []
        if !facts.isEmpty {
            VStack(alignment: .leading, spacing: Theme.inside) {
                EmberTitle(title: String(localized: "Good to know"))
                FlowLayout(spacing: 8) {
                    ForEach(Array(facts.enumerated()), id: \.element) { i, f in
                        Label(loc(f.text), systemImage: f.icon)
                            .scaledFont(14, .medium, cap: 1.8).foregroundStyle(Ember.ink)
                            .padding(.horizontal, 12).frame(minHeight: 34)
                            .glass(Capsule(), shadow: false)
                            .staggerIn(i, step: 0.04)
                    }
                }
            }
            .transition(.opacity)
        }
    }

    @ViewBuilder private var hoursRow: some View {
        if let h = hours {
            VStack(spacing: 0) {
                Button { withAnimation(Weight.settle) { showWeek.toggle() } } label: {
                    HStack(spacing: 8) {
                        Text("Hours").font(.system(.body)).foregroundStyle(Ember.ink2)
                        Spacer(minLength: 8)
                        let st = h.status(in: item?.timeZone)
                        Text(st?.text ?? String(localized: "See the week")).font(.system(.body)).foregroundStyle(st?.open == false ? Ember.link : Ember.ink)
                        Image(systemName: "chevron.down").scaledFont(12, .bold, cap: 1.35).foregroundStyle(Ember.ink3)
                            .rotationEffect(.degrees(showWeek ? 180 : 0))
                    }
                    .padding(.vertical, 16)
                }
                .buttonStyle(.row)
                if showWeek {
                    let today = (Calendar.current.component(.weekday, from: .now) + 5) % 7
                    VStack(spacing: 8) {
                        ForEach(Array(h.rows.enumerated()), id: \.offset) { i, row in
                            HStack {
                                Text(row.day).frame(width: 48, alignment: .leading)
                                Spacer()
                                Text(loc(row.hours)).foregroundStyle(row.hours == "Closed" || row.hours == loc("Closed") ? Ember.ink3 : Ember.ink)
                            }
                            .font(.system(.subheadline, weight: i == today ? .semibold : .regular))
                            .foregroundStyle(i == today ? Ember.link : Ember.ink2)
                        }
                        Text("Hours from OpenStreetMap. Worth a check before a long trip.").scaledFont(13, cap: 1.8).foregroundStyle(Ember.ink3)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 2)
                    }
                    .padding(.bottom, 14)
                    .transition(.opacity)
                }
            }
        } else if let raw = info?.hours {
            line(String(localized: "Hours"), raw.replacingOccurrences(of: "; ", with: "\n"))
        } else {
            Button { if let item { placeCard = item } } label: {
                line(String(localized: "Hours"), info == nil && loadingInfo ? String(localized: "Checking…") : item == nil ? String(localized: "Not listed") : String(localized: "Not listed. Tap for Apple Maps"))
            }
            .buttonStyle(.row)
            .disabled(item == nil)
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
            return lookupFailed ? String(localized: "Couldn't find the address. Tap to try again") : String(localized: "Finding the address…")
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
        withAnimation(Weight.settle) { info = found; loadingInfo = false }
        let l = await LovedOnChili.check(place)
        withAnimation(Weight.fade) { loved = l }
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
            // Only a match right there: the region is a hint, and the nearest one Apple finds can be in another country,
            // which would lend this page its phone number, hours and street.
            item = (try? await MKLocalSearch(request: request).start().mapItems)?
                .filter { $0.placemark.location.map { $0.distance(from: here) < 300 } ?? false }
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
            .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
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
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).scaledFont(13, cap: 1.8).foregroundStyle(Ember.ink2)
                    Text(value).font(.system(.body)).foregroundStyle(Ember.ink).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                if chevron { Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(Ember.ink3) }
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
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
                Monogram(initial: friend.initials, hue: friend.hue, size: size)
            }
        }
        .task(id: friend.avatarVersion) { await avatars.load(friend.id, version: friend.avatarVersion) }
        // A face always sits beside the name (or a line naming them), so VoiceOver skips the initials.
        .accessibilityHidden(true)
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
                        .font(Typo.secondary).foregroundStyle(Ember.ink2)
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
                            Shimmer(tint: place.experience.color).frame(height: 220).clipShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
                        }
                    }
                }
                .padding(16)
            }
            .background(Theme.ground)
            .navigationTitle("Cover photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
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
        .clipShape(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous).strokeBorder(current ? Theme.primary : .clear, lineWidth: 3))
    }

    private func load() async {
        do {
            let o = try await PlaceImages.shared.coverCandidates(place)
            options = o
            if o.candidates.isEmpty { error = String(localized: "Google has no photos of this place.") }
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
            self.error = (error as? LocalizedError)?.errorDescription ?? String(localized: "Couldn't load the photos. Try again later.")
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
            self.error = (error as? LocalizedError)?.errorDescription ?? String(localized: "Couldn't save the cover. Try again.")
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
    /// Which photo was tapped, to open them all full screen from there.
    var onPhoto: (Int) -> Void = { _ in }
    @ViewBuilder var actions: Actions
    @State private var page = 0

    private var dishes: [String] { visit.orderItems.map(\.label) }
    private var cost: String? { visit.answer("cost") }
    /// The experience's other questions (not the order or the bill), as label and answer.
    private var others: [(String, String)] {
        visit.answers.filter { !["order", "dishes", "cost", "costTable", "The dish", "Your order", "Your poison", "The damage"].contains($0.key) }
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
                        Text(dishes.count == 1 ? "You had" : "You had \(dishes.count) things").font(Typo.caption.weight(.semibold)).foregroundStyle(Ember.ink2)
                        FlowLayout(spacing: 6) {
                            ForEach(Array(dishes.enumerated()), id: \.offset) { _, d in
                                Text(d).font(.system(.subheadline, weight: .medium))
                                    .padding(.horizontal, 11).padding(.vertical, 7)
                                    .quiet(Capsule())
                            }
                        }
                    }
                }
                let company = Store.shared.companyNames(visit)
                if cost != nil || !company.isEmpty {
                    HStack(spacing: 16) {
                        if let cost { Label(cost, systemImage: "creditcard.fill") }
                        if !company.isEmpty { Label("With \(company.joined(separator: ", "))", systemImage: "person.2.fill").lineLimit(2) }
                    }
                    .font(Typo.secondary).foregroundStyle(Ember.ink2)
                }
                ForEach(others, id: \.0) { q, a in
                    (Text(q + ": ").foregroundStyle(Ember.ink2) + Text(a)).font(Typo.secondary)
                }
                if !visit.note.isEmpty {
                    Text("\u{201C}\(visit.note)\u{201D}").font(Typo.body).italic()
                }
                if !visit.vibes.isEmpty {
                    Text(visit.vibes.map(loc).joined(separator: " · ")).font(Typo.caption).foregroundStyle(Ember.ink2)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Ember.ink.opacity(0.045))
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    private var header: some View {
        ZStack(alignment: .bottomLeading) {
            if visit.photoFiles.count > 1 {
                TabView(selection: $page) {
                    ForEach(Array(visit.photoFiles.enumerated()), id: \.offset) { i, f in
                        photo(f, i).tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .sensoryFeedback(.selection, trigger: page)
            } else if let f = visit.photoFiles.first {
                photo(f, 0)
            } else if let clip = visit.videoFiles.first {
                // Only clips: the first one's opening frame stands in for a photo.
                Color.clear
                    .overlay { MediaPicture(item: MediaItem(id: clip, kind: .video, url: Videos.url(clip)), maxSide: 900) }
                    .clipped()
                    .overlay { PlayMark(size: 48) }
                    .contentShape(Rectangle())
                    .onTapGesture { onPhoto(0) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Play the video")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { onPhoto(0) }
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
                Text("\(visit.date) · \(loc(visit.moment))").font(.system(.subheadline, weight: .semibold)).foregroundStyle(.white)
            }
            .padding(14)
            .allowsHitTesting(false)
            if visit.photoFiles.count > 1 {
                PageDots(count: visit.photoFiles.count, page: page)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(14)
                    .allowsHitTesting(false)
            }
        }
        .frame(height: 210)
        .frame(maxWidth: .infinity)
        .clipped()
        .overlay(alignment: .topLeading) {
            // Clips live in the visit view: say there are some.
            if !visit.videoFiles.isEmpty {
                Label("\(visit.videoFiles.count)", systemImage: "play.fill")
                    .font(.system(.caption, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(.black.opacity(0.4), in: Capsule())
                    .padding(12)
                    .accessibilityLabel("\(visit.videoFiles.count) videos")
            }
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 8) {
                VisitFaces(visit: visit, size: 30).allowsHitTesting(false)
                Menu { actions } label: {
                    Image(systemName: "ellipsis").scaledFont(15, .bold, cap: 1.35).foregroundStyle(.white)
                        .frame(width: 34, height: 34).background(.black.opacity(0.35), in: Circle()).tapTarget()
                }
                .accessibilityLabel("Visit options")
            }
            .padding(10)
        }
    }

    @ViewBuilder private func photo(_ f: String, _ i: Int) -> some View {
        if let img = PhotoCache.large(f) {
            Color.clear.overlay(Image(uiImage: img).resizable().scaledToFill()).clipped()
                .contentShape(Rectangle())
                .onTapGesture { onPhoto(i) }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Photo")
                .accessibilityHint("Opens it full screen")
        } else {
            PlaceThumb(place: visit.place, size: CGSize(width: 900, height: 600), corner: 0, hero: true)
        }
    }
}
