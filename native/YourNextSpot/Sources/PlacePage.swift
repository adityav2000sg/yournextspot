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
        case log, edit(Visit), visit(Visit), lists, web(URL)
        var id: String {
            switch self {
            case .log: "log"
            case .edit(let v): "edit-" + v.id
            case .visit(let v): "visit-" + v.id
            case .lists: "lists"
            case .web(let u): "web-" + u.absoluteString
            }
        }
    }
    @State private var sheet: Sheet? = Launch.once("-log") ? .log : Launch.once("-lists") ? .lists : nil
    @State private var lookupFailed = false

    @State private var item: MKMapItem?
    /// The clock where the spot is. Until it's known the hours row offers the week, never a time read on the phone's own clock.
    @State private var clock: TimeZone?
    @State private var scene: MKLookAroundScene?
    @State private var placeCard: MKMapItem?
    /// What was tapped for directions: the choice of maps opens beside it.
    private enum MapsFrom { case button, map, address }
    @State private var chooseMaps: MapsFrom?
    @State private var saved = false
    @State private var deleting: Visit?
    /// A visit's photos open full screen, swiping across all of them.
    @State private var viewing: Viewing?
    private struct Viewing: Identifiable { let items: [MediaItem]; let start: Int; var id: String { (items.first?.id ?? "") + "#\(start)" } }
    @State private var sharing: ShareCardContent?
    @State private var opened = 0
    @State private var info: PlaceInfo?
    /// City and area in letters this phone reads, for a spot Apple only named in its own (the names AreaRepair would give it).
    @State private var named: (city: String, area: String)?
    @State private var showWeek = false
    @ObservedObject private var coverPrefs = CoverPrefs.shared
    @ObservedObject private var closedPlaces = ClosedPlaces.shared
    @ObservedObject private var diet = Dietary.shared
    @ObservedObject private var outings = OutingStore.shared
    @State private var loadingInfo = true
    @State private var booking = false
    @State private var bookLink: BookingLink?
    /// Three or more people called it Obsessed: the venue has a Loved on Chili page to send them (G4).
    @State private var loved: LovedOnChili?

    /// The place, with a cuisine filled in from OpenStreetMap when Apple Maps only gave a category.
    private var enriched: Place {
        var p = place
        if p.realCuisine == nil, let c = info?.cuisineName { p.cuisine = c }
        if let named { p.city = named.city; p.area = named.area }
        return p
    }
    private var hours: OpeningHours? { info?.hours.flatMap(OpeningHours.init) }

    private var history: [Visit] { store.visits(at: place) }

    /// Closed for good: one quiet line, and a way to say it's still going.
    private var closedNote: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            ClosedForGoodLabel()
            Text(closedPlaces.saidClosed(place) ? "You said so. It's left out of picks." : "People on Chili say so. It's left out of picks.")
                .font(.system(.footnote)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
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
    @State private var heroPhoto = false
    @Environment(\.dismiss) private var dismiss
    static var heroHeight: CGFloat { UIScreen.main.bounds.height < 700 ? 348 : 412 }

    var body: some View {
        ScrollView {
            // Ember: the photo edge to edge, the name where it fades, plain round actions, then rows, not boxes.
            TidyStack(spacing: 0) {
                hero
                actions.padding(.horizontal, Theme.margin).gapAbove(20)
                if closedPlaces.isClosed(place) { closedNote.padding(.horizontal, Theme.margin).gapAbove(16).transition(.opacity) }
                if let take { friendTake(take).padding(.horizontal, Theme.margin).gapAbove(32) }
                standing.padding(.horizontal, Theme.margin).gapAbove(32)
                rows.padding(.horizontal, Theme.margin).gapAbove(history.isEmpty ? 24 : 12)
                OtherOutlets(place: place).padding(.horizontal, Theme.margin).gapAbove(24)
                goodToKnow.padding(.horizontal, Theme.margin).gapAbove(48)
                infoCard.padding(.horizontal, Theme.margin).gapAbove(48)
                if !history.isEmpty { historySection.padding(.horizontal, Theme.margin).gapAbove(48) }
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
        // The cream tint below is for the bar over the picture: on the page it made Apple Maps and Google Maps unreadable by day.
        .tint(Theme.primaryText)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.ground, for: .navigationBar)
        .toolbarBackground(pastHero ? .visible : .hidden, for: .navigationBar)
        // Over the picture the clock and the buttons are light on dark, whatever the mode.
        .toolbarColorScheme(pastHero ? nil : .dark, for: .navigationBar)
        // Under a sheet the picture still shows at the top, so the clock stays light.
        .lightClock(!pastHero, shade: heroPhoto)
        .toolbar(.hidden, for: .tabBar)
        .navigationBarBackButtonHidden()
        .background(SwipeBack())
        .toolbar {
            ToolbarItem(placement: .principal) {
                // The bar gives its title one line and shrinks it to fit; a set width makes a long name wrap onto two instead.
                Text(place.name).font(.system(.subheadline, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.75)
                    .frame(width: min(UIScreen.main.bounds.width - 215, 320))
                    .foregroundStyle(Ember.ink).multilineTextAlignment(.center).opacity(pastHero ? 1 : 0)
            }
            HeroBarItem(placement: .topBarLeading) {
                Button { dismiss() } label: { HeroBarLabel(icon: "chevron.left", quiet: quietBar, past: pastHero) }
                    .accessibilityLabel("Back")
                    .offset(x: -HeroBarLabel.inset)
            }
            HeroBarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Share a card", systemImage: "rectangle.portrait.on.rectangle.portrait") {
                        sharing = ShareCardContent.make(place: enriched, visit: history.first, store: store)
                    }
                    // For the venue: print it, or send it to them. It points people to Chili.
                    Button("Table card for the venue", systemImage: "qrcode") {
                        RichShare.present(image: VenueTableCard.image(enriched, rating: history.first?.rating), url: nil,
                                          text: String(localized: "\(enriched.name) on Chili"), title: String(localized: "\(enriched.name) table card"))
                    }
                    if let item, !loadingInfo, info?.hours == nil {
                        Button("Hours in Apple Maps", systemImage: "clock") { placeCard = item }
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
                    // Shut for good: say so (it's dimmed and left out of picks), or take it back.
                    Divider()
                    if closedPlaces.saidClosed(place) {
                        Button("It's still open", systemImage: "arrow.uturn.backward") { Task { await closedPlaces.unflag(place) } }
                    } else if !closedPlaces.isClosed(place) {
                        Button("Closed for good?", systemImage: "xmark.circle") { Task { await closedPlaces.flag(place) } }
                    }
                } label: { HeroBarLabel(icon: "square.and.arrow.up", quiet: quietBar, past: pastHero) }
                    .accessibilityLabel("Share and more")
                    .offset(x: HeroBarLabel.inset)
            }
            HeroBarItem(placement: .topBarTrailing) {
                Button { show(.lists) } label: { HeroBarLabel(icon: store.isSaved(place) ? "bookmark.fill" : "bookmark", quiet: quietBar, past: pastHero) }
                    .accessibilityLabel(store.isSaved(place) ? "Saved. Change lists" : "Save to a list")
                    .sensoryFeedback(.selection, trigger: store.isSaved(place))
                    .contentTransition(.symbolEffect(.replace))
                    .offset(x: HeroBarLabel.inset)
            }
        }
        .tint(pastHero ? Ember.ink : Ember.paper)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 12) {
                PrimaryButton(title: history.isEmpty ? String(localized: "I've been! Log it") : String(localized: "Log round \(history.count + 1)"), icon: history.isEmpty ? "plus" : nil) { show(.log) }
                    // On the button, so the question opens by your thumb and not over the photo.
                    .confirmationDialog(deleting.map(Outing.deleteQuestion) ?? String(localized: "Delete this visit and its photos?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                        Button("Delete", role: .destructive) { if let d = deleting { withAnimation { store.undoable(String(localized: "Deleted your visit to \(d.place.name)")) { store.deleteVisit(d) } } } }
                    }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 8)
            .readableColumn()
            .bottomGround()
        }
        .mapItemDetailSheet(item: $placeCard)
        .sheet(item: $sheet) { s in
            switch s {
            case .log: LogVisitView(place: enriched)
            case .edit(let v): LogVisitView(place: v.place, editing: v)
            case .visit(let v):
                VisitDetailView(visit: store.visits.first { $0.id == v.id } ?? v,
                                onEdit: { sheet = .edit(v) },
                                onShare: { after(sheetCloses: { sharing = ShareCardContent.make(place: enriched, visit: v, store: store) }) },
                                onDelete: { after(sheetCloses: { withAnimation { store.undoable(String(localized: "Deleted your visit to \(v.place.name)")) { store.deleteVisit(v) } } }) })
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
        .task { await readableNames() }
        .sensoryFeedback(.selection, trigger: opened)
        .fullScreenCover(item: $viewing) { v in MediaViewer(items: v.items, start: v.start) }
        // The app's own cap (YourNextSpotApp) doesn't reach a page opened over it, from search or Explore.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// Set, but nothing is open: it lost to a sheet that opened in the same moment (an invitation, by itself). Setting it
    /// again would change nothing, and the card stayed dead. A second tap while it's opening is left alone.
    private func show(_ s: Sheet) {
        guard sheet != nil else { sheet = s; return }
        let open = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            .contains { $0.rootViewController?.presentedViewController != nil }
        guard !open else { return }
        sheet = nil
        DispatchQueue.main.async { sheet = s }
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

    /// On the light the buttons sit on a quiet dark wash; glass there comes out brighter than the name.
    private var quietBar: Bool { !heroPhoto && !pastHero }

    private var hero: some View {
        SpotHero(place: enriched, item: item, detail: enriched.kindLine, topInset: 100, own: ownPhoto, credited: true, hasPhoto: $heroPhoto) {
            // A photo belongs to a visit: your last one here, or the one you're about to log.
            sheet = history.first.map { .edit($0) } ?? .log
        }
        .frame(height: Self.heroHeight)
        .parallax(height: Self.heroHeight)
        .clipped()
        .accessibilityAddTraits(.isHeader)
    }

    /// "Obsessed. Been once.": where you stand with it, in one line.
    @ViewBuilder private var standing: some View {
        let fits = diet.fitsClearly(enriched)
        if !history.isEmpty || fits {
            VStack(alignment: .leading, spacing: 12) {
                if let v = history.first {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        RatingMark(rating: v.rating, size: 24).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 5 }
                        Text(history.count == 1 ? "\(v.rating.word). Been once." : "\(v.rating.word). Been \(history.count) times.")
                            .typo(.section).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                }
                // Only when the place says so itself (a vegan café, a halal kitchen): never a guess.
                if fits { FitsYouChip().transition(.opacity) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Rows with fine lines, not boxes: hours, what you had, what you spend, when you last went, how far, friends.
    private var rows: some View {
        let order = usualOrder
        // The take shown above isn't listed again here.
        let fv = store.friendVisits.filter { $0.place.id == place.id && $0.id != take?.id }
        return VStack(spacing: 0) {
            if history.isEmpty { Hairline() }
            hoursRow
            if let order { dishes(order.label, order.items); Hairline() }
            if let sp = Usual(history).spend { line(history.count > 1 ? String(localized: "You spend about") : String(localized: "You spent"), sp); Hairline() }
            if let w = history.first.map({ store.shownCompany($0) }), !w.isEmpty { line(String(localized: "With"), Outing.list(w)); Hairline() }
            if let v = history.first { line(String(localized: "Last went"), v.date); Hairline() }
            if let c = Here.shared.last {
                let m = CLLocation(latitude: place.lat, longitude: place.lng).distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
                line(String(localized: "From you"), Measurement(value: m, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road))); Hairline()
            }
            if let pay = info?.facts.first(where: { f in ["Apple Pay", "Contactless", "Card only", "Cash only"].contains { $0 == f.text || loc($0) == f.text } }) {
                line(String(localized: "Pay"), loc(pay.text)); Hairline()
            }
            ForEach(Array(fv.enumerated()), id: \.element.id) { i, f in
                // Tap a friend to see their visit here.
                ZoomLink(value: Route.friendVisit(f)) {
                    HStack(spacing: 12) {
                        Text(i == 0 ? "Friends" : "").font(.system(.body)).foregroundStyle(Ember.ink2)
                        Spacer(minLength: 8)
                        Avatar(friend: f.friend, size: 28)
                        Text(FirstName.of(f.friend.name))
                            .font(.system(.body)).foregroundStyle(Ember.ink).lineLimit(1)
                        RatingMark(rating: f.rating, size: 20)
                    }
                    .padding(.vertical, 16)
                }
                .buttonStyle(.row)
                .accessibilityLabel("\(f.friend.name): \(f.rating.word)")
                Hairline()
            }
            if let loved {
                LovedOnChiliRow(place: place, loved: loved).transition(.opacity)
                Hairline()
            }
            // What people are saying is read by AI on our server: only while that's switched on.
            if Session.shared.user?.ai == true {
                WordOnTheStreet(place: place)
                Hairline()
            }
        }
    }

    /// One friend's visit, up top: who and when (tap for the whole visit), their verdict, then what they said.
    private func friendTake(_ v: FriendVisit) -> some View {
        let name = FirstName.of(v.friend.name)
        let sameYear = Calendar.current.isDate(v.visitDate, equalTo: .now, toGranularity: .year)
        let date = sameYear ? v.visitDate.formatted(.dateTime.day().month(.wide)) : v.visitDate.formatted(.dateTime.day().month(.wide).year())
        return VStack(alignment: .leading, spacing: 16) {
            ZoomLink(value: Route.friendVisit(v)) {
                HStack(spacing: 12) {
                    Avatar(friend: v.friend, size: 44)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(name)'s take").typo(.section).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.8)
                        Text("Went \(date)").font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    EmberChevron()
                }
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.row)
            .accessibilityHint("Opens \(name)'s visit")
            HStack(spacing: 8) {
                RatingMark(rating: v.rating, size: 20)
                Text(v.rating.word).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink)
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

    /// Everything you had, on two lines at most, then "and 2 more".
    private func dishes(_ label: String, _ items: [String]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(label).font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize()
            TwoLines(items: items)
        }
        .padding(.vertical, 16)
        .accessibilityElement(children: .combine)
    }

    private var actions: some View {
        VStack(spacing: 16) {
            roundActions
        }
    }

    private func mapsChoice(_ from: MapsFrom) -> MapsChoice {
        MapsChoice(on: Binding(get: { chooseMaps == from }, set: { if !$0, chooseMaps == from { chooseMaps = nil } }),
                   apple: { Trips.shared.start(enriched); mapsItem.openInMaps() },
                   google: { Trips.shared.start(enriched); openGoogleMaps() })
    }

    private var roundActions: some View {
        HStack(alignment: .top, spacing: 0) {
            RoundAction(icon: "arrow.triangle.turn.up.right.diamond", label: String(localized: "Directions")) { chooseMaps = .button }
                .frame(maxWidth: .infinity)
                .modifier(mapsChoice(.button))
            if place.experience != .coffee {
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
        .modifier(RoundLabels(labels: [String(localized: "Directions")]
            + (place.experience != .coffee ? [String(localized: "Book")] : []) + [String(localized: "Call"), siteLabel]))
    }

    /// What you had here, from your own visits: a dish you keep coming back for is "your usual";
    /// otherwise what you had last time, all of it.
    private var usualOrder: (label: String, items: [String])? {
        let u = Usual(history)
        guard let o = u.topOrder else { return nil }
        let had = OrderText.items(history.first { $0.order != nil }?.order)
        return u.orderCount > 1 || had.isEmpty ? (u.orderCount > 1 ? String(localized: "Your usual") : String(localized: "You had"), [o]) : (String(localized: "You had"), had)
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
                .onTapGesture { opened += 1; show(.visit(v)) }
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
            Button { chooseMaps = .map } label: {
                // The map itself takes no touches, so the button needs a shape of its own.
                smallMap.clipShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous)).contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityElement(children: .ignore).accessibilityLabel("Directions").accessibilityAddTraits(.isButton)
            .modifier(mapsChoice(.map))
            VStack(spacing: 0) {
                InfoRow(icon: "mappin.and.ellipse", label: String(localized: "Address"), value: address, chevron: true) {
                    if lookupFailed { Task { await lookUp() } } else { chooseMaps = .address }
                }
                .modifier(mapsChoice(.address))
                // The street, to help you find the door. Never the picture of the place.
                if let scene {
                    LookAroundPreview(initialScene: scene, allowsNavigation: true, showsRoadLabels: true, badgePosition: .bottomTrailing)
                        .frame(height: 96)
                        .clipShape(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                        .padding(.bottom, 16)
                        .accessibilityLabel("See the street")
                        .transition(.opacity)
                }
                if let ig = info?.instagram {
                    Hairline()
                    InfoRow(icon: "camera", label: "Instagram", value: ig.lastPathComponent.isEmpty ? String(localized: "Open") : "@" + ig.lastPathComponent) { UIApplication.shared.open(ig) }
                }
            }
        }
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
                            .scaledFont(15, .medium, cap: 1.8).foregroundStyle(Ember.ink)
                            .padding(.horizontal, 12).frame(minHeight: 34)
                            .quiet(Capsule())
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
                        let st = (item?.timeZone ?? clock).flatMap { h.status(in: $0) }
                        Text(st?.text ?? String(localized: "See the week")).font(.system(.body)).foregroundStyle(st?.open == false ? Ember.ink2 : Ember.ink)
                        Image(systemName: "chevron.down").scaledFont(12, .bold, cap: 1.35).foregroundStyle(Ember.ink3)
                            .rotationEffect(.degrees(showWeek ? 180 : 0))
                    }
                    .padding(.vertical, 16)
                }
                .buttonStyle(.row)
                if showWeek {
                    let today = (Calendar(identifier: .gregorian).dateComponents(in: item?.timeZone ?? clock ?? .current, from: .now).weekday! + 5) % 7
                    VStack(spacing: 8) {
                        ForEach(Array(h.rows.enumerated()), id: \.offset) { i, row in
                            HStack {
                                Text(row.day).frame(width: 48, alignment: .leading)
                                Spacer()
                                Text(loc(row.hours)).foregroundStyle(row.hours == "Closed" || row.hours == loc("Closed") ? Ember.ink2 : Ember.ink)
                            }
                            .font(.system(.subheadline, weight: i == today ? .semibold : .regular))
                            .foregroundStyle(i == today ? Ember.link : Ember.ink2)
                        }
                        Text("Hours from OpenStreetMap. Worth a check before a long trip.").scaledFont(13, cap: 1.8).foregroundStyle(Ember.ink2)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
                    }
                    .padding(.bottom, 16)
                    .transition(.opacity)
                }
            }
            .task(id: place.id) { clock = await CityClock.known(place) }
            Hairline()
        } else if let raw = info?.hours {
            line(String(localized: "Hours"), raw.replacingOccurrences(of: "; ", with: "\n"))
            Hairline()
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
        // "17 Keong Saik Rd, Singapore 089119": the postcode belongs to the town, no comma between.
        let town = [p.locality, p.postalCode].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        return [line, town].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// Apple Maps' own entry, or a pin at the spot's coordinates when the lookup failed, so directions always work.
    private var mapsItem: MKMapItem {
        if let item { return item }
        let m = MKMapItem(placemark: MKPlacemark(coordinate: place.coordinate))
        m.name = place.name
        return m
    }

    private func readableNames() async {
        guard place.area.isEmpty, !place.country.isEmpty, Locale.current.language.script == .latin,
              Locale.Language(identifier: "und-\(place.country)").script != .latin,
              let mark = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: place.lat, longitude: place.lng)).first else { return }
        let city = Place.cityState(country: place.country, lat: place.lat, lng: place.lng) ?? mark.locality ?? "", area = Place.area(from: mark, name: place.name)
        withAnimation(Weight.fade) { named = (city.isEmpty || Place.unreadable(city) ? place.city : city, Place.unreadable(area) ? "" : area) }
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

/// Apple Maps or Google Maps, asked beside what was tapped.
private struct MapsChoice: ViewModifier {
    @Binding var on: Bool
    let apple: () -> Void, google: () -> Void
    func body(content: Content) -> some View {
        content.confirmationDialog("Open in", isPresented: $on) {
            Button("Apple Maps", action: apple)
            Button("Google Maps", action: google)
        }
    }
}

struct InfoRow: View {
    let icon: String, label: String, value: String
    var chevron = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(label).scaledFont(13, cap: 1.8).foregroundStyle(Ember.ink2)
                    Text(value).font(.system(.body)).foregroundStyle(Ember.ink).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                if chevron { Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(Ember.ink3) }
            }
            .padding(.vertical, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
    }
}

/// A list of dishes that never runs past two lines: as many as fit, then how many more.
private struct TwoLines: View {
    let items: [String]
    @State private var width: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var type

    private var words: String {
        guard width > 0 else { return Outing.list(items) }
        let font = UIFont.preferredFont(forTextStyle: .body, compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(type)))
        for n in stride(from: items.count, through: 1, by: -1) {
            let s = n == items.count ? Outing.list(items) : String(localized: "\(items.prefix(n).joined(separator: ", ")) and \(items.count - n) more")
            let h = (s as NSString).boundingRect(with: CGSize(width: width - 2, height: .infinity), options: .usesLineFragmentOrigin, attributes: [.font: font], context: nil).height
            if h <= font.lineHeight * 2.4 || n == 1 { return s }
        }
        return ""
    }
    var body: some View {
        Text(words).font(.system(.body)).foregroundStyle(Ember.ink).multilineTextAlignment(.trailing)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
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


private extension View {
    /// The pill style for the badges on a place's photo: white text on a solid colour, always readable.
    func heroBadge(_ fill: Color) -> some View {
        self.font(Typo.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
            .padding(.horizontal, 12).padding(.vertical, 4)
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
    @ObservedObject private var outings = OutingStore.shared

    private var dishes: [String] { visit.orderItems.map(\.label) }
    private var cost: String? { visit.answer("cost") }
    /// The experience's other questions (not the order or the bill), as label and answer.
    private var others: [(String, String)] {
        visit.answers.filter { !["order", "dishes", "cost", "costTable", "The dish", "Your order", "Your poison", "The damage"].contains($0.key) }
            .filter { !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }
            .sorted { $0.key < $1.key }
            .map { (Experience.answerLabel($0.key), $0.value) }
    }

    private var hasDetails: Bool {
        !dishes.isEmpty || cost != nil || !Store.shared.shownCompany(visit).isEmpty || !others.isEmpty || !visit.note.isEmpty || !visit.vibes.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if visit.photoFiles.isEmpty && visit.videoFiles.isEmpty { plainHeader } else { header }
            // Nothing written down: the picture is the whole card.
            if hasDetails { VStack(alignment: .leading, spacing: 16) {
                if !dishes.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(dishes.count == 1 ? "You had" : "You had \(dishes.count) things").font(Typo.caption.weight(.semibold)).foregroundStyle(Ember.ink2)
                        FlowLayout(spacing: 8) {
                            ForEach(Array(dishes.enumerated()), id: \.offset) { _, d in
                                Text(d).font(.system(.subheadline, weight: .medium))
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .quiet(Capsule())
                            }
                        }
                    }
                }
                let company = Store.shared.shownCompany(visit)
                if cost != nil || !company.isEmpty {
                    HStack(spacing: 16) {
                        if let cost { Label(cost, systemImage: "creditcard.fill") }
                        if !company.isEmpty { Label("With \(Outing.list(company))", systemImage: "person.2.fill").fixedSize(horizontal: false, vertical: true) }
                    }
                    .font(Typo.secondary).foregroundStyle(Ember.ink2)
                }
                ForEach(others, id: \.0) { q, a in
                    (Text(q + ": ").foregroundStyle(Ember.ink2) + Text(a)).font(Typo.secondary)
                }
                if !visit.note.isEmpty {
                    Text("\u{201C}\(visit.note)\u{201D}").font(Typo.body)
                }
                if !visit.vibes.isEmpty {
                    Text(visit.vibes.map(loc).joined(separator: ", ")).font(Typo.caption).foregroundStyle(Ember.ink2)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading) }
        }
        .background(Ember.ink.opacity(0.045))
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    /// No photo of that night: the verdict, the day and who came, on the card itself.
    private var plainHeader: some View {
        HStack(spacing: 12) {
            RatingMark(rating: visit.rating, size: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(visit.rating.word).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                Text("\(visit.date), \(loc(visit.moment))").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            VisitFaces(visit: visit, size: 30)
            Menu { actions } label: {
                Image(systemName: "ellipsis").scaledFont(15, .bold, cap: 1.35).foregroundStyle(Ember.ink).frame(width: 34, height: 34).tapTarget()
            }
            .accessibilityLabel("Visit options")
        }
        .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, hasDetails ? 0 : 16)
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
            }
            PhotoShade(from: 0.6)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    RatingMark(rating: visit.rating, size: 16)
                    Text(visit.rating.word).font(.system(.subheadline, weight: .semibold))
                }
                .padding(.horizontal, 12).padding(.vertical, 4)
                .background(.white, in: Capsule())
                .foregroundStyle(Theme.inkOnLight)
                Text("\(visit.date), \(loc(visit.moment))").font(.system(.subheadline, weight: .semibold)).foregroundStyle(.white)
            }
            .padding(16)
            .allowsHitTesting(false)
            if visit.photoFiles.count > 1 {
                PageDots(count: visit.photoFiles.count, page: page)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(16)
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
                    .font(.system(.footnote, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 4)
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
            .padding(12)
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
            PlaceThumb(place: visit.place, size: CGSize(width: 900, height: 600), corner: 0, hero: true, words: 0.6)
        }
    }
}

/// A bar button with no backing of the system's own, because the page gives it one.
struct HeroBarItem<Content: View>: ToolbarContent {
    let placement: ToolbarItemPlacement
    @ViewBuilder var content: Content
    var body: some ToolbarContent {
        if #available(iOS 26, *) {
            ToolbarItem(placement: placement) { content }.sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: placement) { content }
        }
    }
}

struct HeroBarLabel: View {
    /// The system's bar sets its buttons this much further in than the page's margin.
    static var inset: CGFloat { if #available(iOS 26, *) { 6 } else { 0 } }
    let icon: String
    let quiet: Bool
    let past: Bool
    var body: some View {
        Image(systemName: icon).font(.system(size: 18, weight: .semibold))
            .foregroundStyle(past ? Ember.ink : Ember.paper)
            .frame(width: 44, height: 44)
            .background {
                if past { Circle().fill(Ember.wash) }
                else if quiet { Circle().fill(.black.opacity(0.17)) }
                else { GlassFill(shape: Circle(), dark: true, shadow: false).environment(\.colorScheme, .dark) }
            }
            .contentShape(Circle())
    }
}

/// A page with its own back button still goes back with a swipe.
struct SwipeBack: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Host { Host() }
    func updateUIViewController(_ vc: Host, context: Context) {}
    final class Host: UIViewController, UIGestureRecognizerDelegate {
        private weak var was: UIGestureRecognizerDelegate?
        override func loadView() { let v = UIView(); v.isUserInteractionEnabled = false; view = v }
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let g = navigationController?.interactivePopGestureRecognizer, g.delegate !== self else { return }
            was = g.delegate; g.delegate = self; g.isEnabled = true
        }
        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            if let g = navigationController?.interactivePopGestureRecognizer, g.delegate === self { g.delegate = was }
        }
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { (navigationController?.viewControllers.count ?? 0) > 1 }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { true }
    }
}
