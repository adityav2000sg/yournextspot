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
        case log, fullLog, edit(Visit), lists, web(URL), menu, send
        var id: String {
            switch self {
            case .log: "log"
            case .fullLog: "full-log"
            case .edit(let v): "edit-" + v.id
            case .lists: "lists"
            case .web(let u): "web-" + u.absoluteString
            case .menu: "menu"
            case .send: "send"
            }
        }
    }
    @State private var sheet: Sheet? = Launch.once("-log") ? .fullLog : Launch.once("-lists") ? .lists : Launch.once("-menu") ? .menu : nil
    @State private var lookupFailed = false

    @State private var item: MKMapItem?
    /// The clock where the spot is. Until it's known the hours row offers the week, never a time read on the phone's own clock.
    @State private var clock: TimeZone?
    @State private var scene: MKLookAroundScene?
    @State private var onTheStreet = false
    @State private var placeCard: MKMapItem?
    /// What was tapped for directions: the choice of maps opens beside it.
    private enum MapsFrom { case button, map, address }
    @State private var chooseMaps: MapsFrom?
    @State private var saved = false
    @State private var deleting: Visit?
    @State private var sharing: ShareCardContent?
    @State private var info: PlaceInfo?
    /// City and area in letters this phone reads, for a spot Apple only named in its own (the names AreaRepair would give it).
    @State private var named: (city: String, area: String)?
    @State private var showWeek = false
    @ObservedObject private var coverPrefs = CoverPrefs.shared
    @ObservedObject private var closedPlaces = ClosedPlaces.shared
    @ObservedObject private var diet = Dietary.shared
    @ObservedObject private var outings = OutingStore.shared
    @State private var loadingInfo = true
    @ObservedObject private var menus = MenuStore.shared
    /// What friends ordered here, from their visits.
    @State private var friendDishes: [FriendDish] = []
    /// All of what you've had, not just the first few.
    @State private var allHad = false
    @State private var booking = false
    @State private var bookLink: BookingLink?
    #if !APPCLIP
    /// The table being booked here, or the one they have.
    @State private var table: TableTalk?
    @ObservedObject private var tables = Tables.shared
    #endif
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
            // Ember: the photo edge to edge, the name where it fades, plain round actions, then what helps you now. Before a
            // visit: who loved it, what to order, what it costs. After one: what you had and what to try next.
            TidyStack(spacing: 0) {
                hero
                status.padding(.horizontal, Theme.margin).gapAbove(onStreet ? 0 : 12)
                // The words under the map already have room below them.
                roundActions.padding(.horizontal, Theme.margin).gapAbove(onStreet && !hasHours ? 12 : 24)
                #if !APPCLIP
                tableRow.padding(.horizontal, Theme.margin).gapAbove(12)
                if !closedPlaces.isClosed(place) { PlanRow(place: enriched).padding(.horizontal, Theme.margin).gapAbove(12) }
                #endif
                if closedPlaces.isClosed(place) { closedNote.padding(.horizontal, Theme.margin).gapAbove(12).transition(.opacity) }
                if let take { friendLead(take).padding(.horizontal, Theme.margin).gapAbove(32) }
                standing.padding(.horizontal, Theme.margin).gapAbove(32)
                if history.isEmpty {
                    if take == nil, let lead { friendLead(lead).padding(.horizontal, Theme.margin).gapAbove(32) }
                    otherFriends.padding(.horizontal, Theme.margin).gapAbove(12)
                    menuSection.padding(.horizontal, Theme.margin).gapAbove(32)
                } else {
                    hadSection.padding(.horizontal, Theme.margin).gapAbove(32)
                    menuSection.padding(.horizontal, Theme.margin).gapAbove(32)
                    historySection.padding(.horizontal, Theme.margin).gapAbove(32)
                    otherFriends.padding(.horizontal, Theme.margin).gapAbove(32)
                }
                goodToKnow.padding(.horizontal, Theme.margin).gapAbove(32)
                saidRows.padding(.horizontal, Theme.margin).gapAbove(24)
                infoCard.padding(.horizontal, Theme.margin).gapAbove(32)
                OtherOutlets(place: place).padding(.horizontal, Theme.margin).gapAbove(24)
            }
            .padding(.bottom, 24)
            .environment(\.titleStep, .group)
            .readableColumn()
            .staysPut()
        }
        .ignoresSafeArea(edges: .top)
        // No frosted band behind the bar over the photo: the buttons sit straight on it in their own glass.
        .noTopEdgeEffect(!pastHero)
        // The bar comes in as the name's top reaches the buttons, however many lines it has: they were drawn over each other.
        .onPreferenceChange(NameUnderBar.self) { past in Task { @MainActor in withAnimation(Weight.fade) { pastHero = past } } }
        .background(Theme.ground)
        // The cream tint below is for the bar over the picture: on the page it made Apple Maps and Google Maps unreadable by day.
        .tint(Ember.link)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.ground, for: .navigationBar)
        .toolbarBackground(pastHero ? .visible : .hidden, for: .navigationBar)
        // Over the picture the clock and the buttons are light on dark, whatever the mode.
        .toolbarColorScheme(pastHero || onStreet ? nil : .dark, for: .navigationBar)
        // Under a sheet the picture still shows at the top, so the clock stays light.
        .lightClock(!pastHero && !onStreet, shade: heroPhoto)
        .toolbar(.hidden, for: .tabBar)
        .navigationBarBackButtonHidden()
        .background(SwipeBack())
        .toolbar {
            ToolbarItem(placement: .principal) {
                // The bar gives its title one line and shrinks it to fit; a set width makes a long name wrap onto two instead.
                Text(place.name).font(.system(.subheadline, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.87)
                    .frame(width: min(UIScreen.main.bounds.width - 215, 320))
                    .foregroundStyle(Ember.ink).multilineTextAlignment(.center).opacity(pastHero ? 1 : 0)
            }
            HeroBarItem(placement: .topBarLeading) {
                Button { dismiss() } label: { HeroBarLabel(icon: "chevron.left", quiet: quietBar, past: pastHero, street: onStreet) }
                    .accessibilityLabel("Back")
                    .offset(x: -HeroBarLabel.inset)
            }
            HeroBarItem(placement: .topBarTrailing) {
                Menu {
                    MenuItems {
                        Button("Send to a friend", systemImage: "paperplane") { sheet = .send }
                        Button("Share a card", systemImage: "rectangle.portrait.on.rectangle.portrait") {
                            sharing = ShareCardContent.make(place: enriched, visit: history.first, store: store)
                        }
                    }
                } label: { HeroBarLabel(icon: "square.and.arrow.up", quiet: quietBar, past: pastHero, street: onStreet) }
                    .accessibilityLabel("Share")
                    .offset(x: HeroBarLabel.inset)
            }
            HeroBarItem(placement: .topBarTrailing) {
                Button { sheet = .lists } label: { HeroBarLabel(icon: store.isSaved(place) ? "bookmark.fill" : "bookmark", quiet: quietBar, past: pastHero, street: onStreet) }
                    .accessibilityLabel(store.isSaved(place) ? "Saved. Change lists" : "Save to a list")
                    .sensoryFeedback(.selection, trigger: store.isSaved(place))
                    .contentTransition(.symbolEffect(.replace))
                    .offset(x: HeroBarLabel.inset)
            }
            HeroBarItem(placement: .topBarTrailing) {
                Menu {
                    MenuItems {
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
                    }
                } label: { HeroBarLabel(icon: "ellipsis", quiet: quietBar, past: pastHero, street: onStreet) }
                    .accessibilityLabel("More")
                    .offset(x: HeroBarLabel.inset)
            }
        }
        .tint(pastHero || onStreet ? Ember.ink : Ember.paper)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 12) {
                PrimaryButton(title: history.isEmpty ? String(localized: "I've been! Log it") : String(localized: "Log another visit"), icon: history.isEmpty ? "plus" : nil) { sheet = Launch.has("-fullLog") ? .fullLog : .log }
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
        #if !APPCLIP
        .sheet(item: $table) { TableSheet(talk: $0) }
        #endif
        .sheet(item: $sheet) { s in
            switch s {
            case .log: QuickLogView(place: enriched)
            case .fullLog: LogVisitView(place: enriched)
            case .edit(let v): LogVisitView(place: v.place, editing: v)
            case .lists: SaveToListSheet(place: place).presentationDetents([.medium, .large]).presentationBackground(Theme.ground).presentationCornerRadius(28)
            case .web(let url): SafariView(url: url).ignoresSafeArea()
            case .send: SendPlaceSheet(place: enriched)
            case .menu: MenuSheet(place: place, had: HadDish.of(history), friends: friendDishes).presentationBackground(Theme.ground).presentationCornerRadius(28)
            }
        }
        .fullScreenCover(item: $sharing) { c in ShareComposer(content: c) }
        .task {
            #if DEBUG
            // Screenshots: open the edit sheet on the latest visit here, optionally with an order typed before dishes were itemised.
            if Launch.once("-edit"), var v = history.first {
                if let o = Launch.value("-order") { v.answers["order"] = o; v.answers["dishes"] = nil }
                if let d = Launch.value("-dishes") { v.answers["dishes"] = d }
                if let c = Launch.value("-cost") { v.answers["cost"] = c }
                sheet = .edit(v)
            }
            #endif
            await load()
        }
        .task { await readableNames() }
        .task(id: store.friendVisits.filter { $0.place.id == place.id }.map(\.id)) {
            let d = await FriendDishes.at(place, visits: store.friendVisits)
            withAnimation(Weight.fade) { friendDishes = d }
        }
        // The app's own cap (YourNextSpotApp) doesn't reach a page opened over it, from search or Explore.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// Your own photo from a visit beats anything we can find online.
    private var ownPhoto: UIImage? {
        guard !coverPrefs.usesVenue(place.id) else { return nil }
        return history.lazy.compactMap { $0.photoFiles.first }.compactMap(PhotoCache.large).first
    }
    /// Every photo you took here, newest visit first, that's on this phone.
    private var ownPhotos: [String] { history.flatMap(\.photoFiles).filter(Photos.has) }

    /// On the light the buttons sit on a quiet dark wash; glass there comes out brighter than the name.
    private var quietBar: Bool { !heroPhoto && !pastHero }
    /// The picture is the map of its street, in the page's own light or dark.
    private var onStreet: Bool { !heroPhoto && enriched.hasStreet }

    private var hero: some View {
        SpotHero(place: enriched, item: item, detail: facts, topInset: 100, own: ownPhoto, credited: true, photos: ownPhotos, hasPhoto: $heroPhoto)
        // A photo belongs to a visit: your last one here, or the one you're about to log.
        .environment(\.addsPhoto) { sheet = history.first.map { .edit($0) } ?? .log }
        .frame(height: Self.heroHeight)
        .clipped()
        .accessibilityAddTraits(.isHeader)
    }

    /// "Café in City Walk · 400 m away": the plain facts, together under the name.
    private var facts: String {
        guard let c = Here.shared.last else { return enriched.kindLine }
        let m = CLLocation(latitude: place.lat, longitude: place.lng).distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
        let far = String(localized: "\(Measurement(value: m, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road))) away")
        return enriched.kindLine + " · " + far
    }

    /// Open until when. Tap it for the week.
    private var status: some View {
        VStack(alignment: .leading, spacing: 0) {
            hoursButton.frame(maxWidth: .infinity, alignment: .leading)
            if showWeek, let h = hours { week(h) }
        }
        .task(id: place.id) { clock = await CityClock.known(place) }
    }
    private var hasHours: Bool { info?.hours != nil }

    @ViewBuilder private var hoursButton: some View {
        if let h = hours {
            let st = (item?.timeZone ?? clock).flatMap { h.status(in: $0) }
            Button { withAnimation(Weight.settle) { showWeek.toggle() } } label: {
                HStack(spacing: 8) {
                    Text(st?.text ?? String(localized: "See the week")).font(.system(.body, weight: .semibold)).foregroundStyle(st?.open == false ? Ember.ink2 : Ember.ink)
                    Image(systemName: "chevron.down").scaledFont(12, .bold, cap: 1.35).foregroundStyle(Ember.ink3)
                        .rotationEffect(.degrees(showWeek ? 180 : 0)).accessibilityHidden(true)
                }
                .tapTarget()
            }
            .buttonStyle(.pressable)
            .accessibilityHint("Shows the week")
        } else if let raw = info?.hours {
            Text(raw.replacingOccurrences(of: "; ", with: "\n")).font(.system(.body)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func week(_ h: OpeningHours) -> some View {
        let today = (Calendar(identifier: .gregorian).dateComponents(in: item?.timeZone ?? clock ?? .current, from: .now).weekday! + 5) % 7
        return VStack(spacing: 8) {
            ForEach(Array(h.rows.enumerated()), id: \.offset) { i, row in
                HStack {
                    Text(row.day).frame(width: 48, alignment: .leading)
                    Spacer()
                    Text(loc(row.hours)).foregroundStyle(row.hours == "Closed" || row.hours == loc("Closed") ? Ember.ink2 : Ember.ink)
                }
                .font(.system(.subheadline, weight: i == today ? .semibold : .regular))
                .foregroundStyle(i == today ? Ember.mark : Ember.ink2)
            }
            Text("Hours from OpenStreetMap. Worth a check before a long trip.").scaledFont(13, cap: 1.8).foregroundStyle(Ember.ink2)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
        }
        .padding(.top, 16)
        .transition(.opacity)
    }

    /// "Obsessed", then how often and the last time in a sentence.
    @ViewBuilder private var standing: some View {
        let fits = diet.fitsClearly(enriched)
        if !history.isEmpty || fits {
            VStack(alignment: .leading, spacing: 12) {
                if let v = history.first {
                    // The one big line under the name; every other heading on the page is smaller.
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        RatingMark(rating: v.rating, size: 28).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 4 }
                        Text(v.rating.word).typo(.title).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(history.count == 1 ? String(localized: "Been once") : String(localized: "Been \(history.count) times")).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                        Text(lastTime(v)).font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                    WhoCame(visit: v)
                }
                // Only when the place says so itself (a vegan café, a halal kitchen): never a guess.
                if fits { FitsYouChip().transition(.opacity) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private static func long(_ d: Date) -> String {
        Calendar.current.isDate(d, equalTo: .now, toGranularity: .year) ? d.formatted(.dateTime.weekday(.wide).day().month(.wide)) : d.formatted(.dateTime.day().month(.wide).year())
    }
    private func lastTime(_ v: Visit) -> String {
        let with = store.shownCompany(v), day = Self.long(v.visitDate)
        let went = with.isEmpty ? String(localized: "Last went \(day).") : String(localized: "Last went \(day), with \(Outing.list(with)).")
        guard let sp = Usual(history).spend else { return went }
        return went + " " + (history.count > 1 ? String(localized: "You spend about \(sp).") : String(localized: "You spent \(sp)."))
    }

    // MARK: Friends

    /// Each friend once, with what they think now.
    private var friendVisits: [FriendVisit] { FriendVisit.latest(store.friendVisits.filter { $0.place.id == place.id }) }
    /// The friend who leads the page before you've been: the one who liked it most, and one who said why before one who didn't.
    private var lead: FriendVisit? {
        friendVisits.enumerated().max { a, b in
            (a.element.rating.rawValue, a.element.note.isEmpty ? 0 : 1, -a.offset) < (b.element.rating.rawValue, b.element.note.isEmpty ? 0 : 1, -b.offset)
        }?.element
    }

    /// Their verdict as the headline, then what they said. Tap for the whole visit.
    private func friendLead(_ v: FriendVisit) -> some View {
        let name = FirstName.of(v.friend.name)
        let line = switch v.rating {
        case .obsessed: String(localized: "\(name) is obsessed.")
        case .goBack: String(localized: "\(name) would go back.")
        case .solid: String(localized: "\(name) says it's solid.")
        case .meh: String(localized: "\(name) found it meh.")
        case .never: String(localized: "\(name) wouldn't go back.")
        }
        return ZoomLink(value: Route.friendVisit(v)) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Avatar(friend: v.friend, size: 44)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(line).typo(history.isEmpty ? .title : .section).foregroundStyle(Ember.ink)
                        Text("Went \(Self.long(v.visitDate))").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    RatingMark(rating: v.rating, size: 28)
                    EmberChevron()
                }
                if !v.note.isEmpty {
                    Text("\u{201C}\(v.note)\u{201D}").font(.system(.body)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens \(name)'s visit")
    }

    /// The friends the page hasn't already led with.
    @ViewBuilder private var otherFriends: some View {
        let led = take?.friend.id ?? (history.isEmpty ? lead?.friend.id : nil)
        let rest = friendVisits.filter { $0.friend.id != led }
        if !rest.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                if led == nil || !history.isEmpty { EmberTitle(title: String(localized: "Friends who've been")) }
                VStack(spacing: 0) {
                    ForEach(Array(rest.enumerated()), id: \.element.id) { i, f in
                        ZoomLink(value: Route.friendVisit(f)) {
                            HStack(spacing: 12) {
                                Avatar(friend: f.friend, size: 28)
                                Text(FirstName.of(f.friend.name)).font(.system(.body)).foregroundStyle(Ember.ink).frame(maxWidth: .infinity, alignment: .leading).words()
                                Text(f.rating.word).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                                RatingMark(rating: f.rating, size: 20)
                                EmberChevron()
                            }
                            .padding(.vertical, 12).frame(minHeight: 52).contentShape(Rectangle())
                        }
                        .buttonStyle(.row)
                        .lineBelow(i < rest.count - 1)
                        .accessibilityLabel("\(f.friend.name): \(f.rating.word)")
                    }
                }
            }
        }
    }

    // MARK: What to eat

    /// What you've had, your favourite first, with today's price beside it when the menu says.
    @ViewBuilder private var hadSection: some View {
        let had = HadDish.of(history)
        if !had.isEmpty {
            let m = menus.menu(place), index = m.map(MenuIndex.of), code = m?.code(in: place.country) ?? "", shown = allHad ? had : Array(had.prefix(5))
            VStack(alignment: .leading, spacing: 4) {
                EmberTitle(title: String(localized: "What you've had here"))
                VStack(spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { i, d in
                        if i > 0 { Hairline() }
                        NavigationLink(value: Route.dish(BestDish.key(d.name))) {
                            MenuDishRow(name: d.name, note: d.line, price: index?.find(d.name).flatMap { d in m.map { d.priced($0, in: place.country) } } ?? "", opens: true)
                        }
                        .buttonStyle(.row).accessibilityIdentifier("place.dish")
                    }
                }
                if had.count > shown.count {
                    Button { withAnimation(Weight.settle) { allHad = true } } label: { LinkLabel(title: String(localized: "See all \(had.count)")) }.buttonStyle(.textLink)
                }
            }
        }
    }

    /// Friends' dishes you haven't had yet, else the top of the menu; how old it is; and all of it a tap away.
    @ViewBuilder private var menuSection: some View {
        let m = menus.menu(place), code = m?.code(in: place.country) ?? "", had = HadDish.of(history)
        let tips = friendDishes.filter { f in !had.contains { MenuReading.same($0.name, f.name) } }.prefix(4)
        let index = m.map(MenuIndex.of)
        VStack(alignment: .leading, spacing: 4) {
            if !tips.isEmpty {
                EmberTitle(title: history.isEmpty ? String(localized: "What friends had") : String(localized: "Try next time"))
                VStack(spacing: 0) {
                    ForEach(Array(tips.enumerated()), id: \.offset) { i, f in
                        if i > 0 { Hairline() }
                        let d = index?.find(f.name)
                        ZoomLink(value: Route.friendVisit(f.visit)) {
                            MenuDishRow(name: d?.name ?? f.name, note: f.line, price: d.flatMap { d in m.map { d.priced($0, in: place.country) } } ?? "", opens: true)
                        }
                        .buttonStyle(.row).accessibilityHint("Opens the visit they had it on")
                    }
                }
                .padding(.bottom, 32)
            }
            EmberTitle(title: String(localized: "Menu"))
            if let m {
                VStack(alignment: .leading, spacing: 4) {
                    // Which branch's it is, when they have several.
                    if let t = m.title { Text(t).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink) }
                    Text(m.trust)
                    if m.readable, let c = m.currency { Text("Prices in \(c).") }
                }
                .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                if m.readable {
                    // With friends' dishes above, the whole menu is one tap; without them, a taste of it.
                    if tips.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(Array(m.dishes.prefix(4).enumerated()), id: \.offset) { i, d in
                                if i > 0 { Hairline() }
                                MenuDishRow(name: d.name, price: d.shown(code))
                            }
                        }
                    }
                    Button("See all \(m.dishes.count) dishes") { sheet = .menu }.buttonStyle(.quiet).padding(.top, 8)
                } else if m.asks {
                    MenuBranches(place: place, menu: m).padding(.top, 8)
                } else {
                    if let s = m.source { Button("Open their menu") { sheet = .web(s) }.buttonStyle(.quiet).padding(.top, 8) }
                    MenuPhotoButton(place: place).padding(.top, 8)
                }
            } else if menus.states[place.id] == MenuStore.State.none || menus.states[place.id] == .unreachable {
                Text(menus.states[place.id] == .unreachable ? "We couldn't check for a menu right now." : "We couldn't find one online.")
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                Button("Search the web for their menu") { sheet = .web(menuSearch) }.buttonStyle(.quiet).padding(.top, 8)
                MenuPhotoButton(place: place).padding(.top, 8)
            } else {
                Text("Looking on their website…").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Weight.fade, value: menus.states[place.id])
    }

    /// What Chili and the web say about it, when they say anything.
    private var saidRows: some View {
        VStack(spacing: 0) {
            if let loved { LovedOnChiliRow(place: place, loved: loved).transition(.opacity) }
            // What people are saying is read by AI on our server: only while that's switched on.
            if Session.shared.user?.ai == true {
                if loved != nil { Hairline() }
                WordOnTheStreet(place: place)
            }
        }
    }

    private func mapsChoice(_ from: MapsFrom) -> MapsChoice {
        MapsChoice(on: Binding(get: { chooseMaps == from }, set: { if !$0, chooseMaps == from { chooseMaps = nil } }),
                   apple: { Trips.shared.start(enriched); mapsItem.openInMaps() },
                   google: { Trips.shared.start(enriched); openGoogleMaps() })
    }

    /// Its name, where it is and "menu", for the web. The name goes out only when you tap.
    private var menuSearch: URL {
        var c = URLComponents(string: "https://www.google.com/search")!
        c.queryItems = [URLQueryItem(name: "q", value: [place.name, place.area, place.city, String(localized: "Menu")].filter { !$0.isEmpty }.joined(separator: " "))]
        // A plus sign would be read as a space ("Café + Bar").
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url!
    }

    private var roundActions: some View {
        HStack(alignment: .top, spacing: 0) {
            RoundAction(icon: "arrow.triangle.turn.up.right.diamond", label: String(localized: "Directions"), column: true) { chooseMaps = .button }
                .frame(maxWidth: .infinity)
                .modifier(mapsChoice(.button))
            RoundAction(icon: "menucard", label: String(localized: "Menu"), column: true) {
                // None we know of: the web may still have it, and there it's plain that Chili hasn't checked it.
                guard let m = menus.menu(place) else { sheet = .web(menuSearch); return }
                if !m.readable, !m.asks, let s = m.source { sheet = .web(s) } else { sheet = .menu }
            }
            .frame(maxWidth: .infinity)
            if place.experience != .coffee {
                RoundAction(icon: "calendar", label: String(localized: "Book"), column: true) {
                    #if APPCLIP
                    booking = true
                    #else
                    if Tables.isOn { openTable() } else { booking = true }
                    #endif
                }
                    .frame(maxWidth: .infinity)
                    .sheet(isPresented: $booking) {
                        BookSheet(place: place, link: bookLink, phone: item?.phoneNumber, site: item?.url,
                                  google: TableBooking.google(place, near: item?.placemark.locality ?? place.area)) { url in sheet = .web(url) }
                            .presentationDetents([.medium]).presentationBackground(Theme.ground)
                    }
            }
            RoundAction(icon: "phone", label: String(localized: "Call"), column: true) {
                if let p = item?.phoneNumber?.filter({ "+0123456789".contains($0) }), let url = URL(string: "tel:\(p)") { UIApplication.shared.open(url) }
            }
            .disabled(item?.phoneNumber == nil)
            .frame(maxWidth: .infinity)
        }
        .modifier(RoundLabels(labels: [String(localized: "Directions"), String(localized: "Menu")]
            + (place.experience != .coffee ? [String(localized: "Book")] : []) + [String(localized: "Call")]))
    }

    #if !APPCLIP
    /// Free for everyone: only asking Chili to book counts. What the page already looked up isn't looked up again.
    private func openTable(_ mine: BookedTable? = nil) {
        let site = item?.url ?? Self.site(info), chat = (info?.tags?["contact:whatsapp"] ?? info?.tags?["whatsapp"]).flatMap { BookingChat.number(typed: $0) }
        let ways = BookingWays(link: bookLink, whatsapp: TableBooking.cached(place)?.whatsapp ?? chat, phone: item?.phoneNumber ?? info?.phone, site: site,
                               google: TableBooking.google(place, near: item?.placemark.locality ?? place.area), walkIns: info?.tags?["reservation"] == "no", hours: hours, zone: item?.timeZone ?? clock)
        if let mine { table = TableTalk(mine, ways: ways, counts: false); return }
        // Their page was opened for this place and nobody has said how it went: that comes first.
        if let o = tables.waiting(place) { let t = TableTalk(o, ways: ways, counts: false, step: .details); t.ask(); table = t; return }
        table = TableTalk(place: enriched, want: tables.begun(place), ways: ways, counts: false)
    }
    /// "Your table: Friday 1 January, 7 pm": tap to tell the others, change or cancel.
    @ViewBuilder private var tableRow: some View {
        if let t = tables.at(place) {
            Button { openTable(t) } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Your table").font(Typo.secondary).foregroundStyle(Ember.ink2)
                        Text(TableTalk.when(t)).font(Typo.body.weight(.medium)).foregroundStyle(Ember.ink)
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(Ember.ink2).accessibilityHidden(true)
                }
                .padding(.vertical, 12)
            }
            .buttonStyle(.row).accessibilityElement(children: .combine).accessibilityIdentifier("place.table")
        }
    }
    #endif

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
            VStack(spacing: 0) {
                ForEach(Array(history.enumerated()), id: \.element.id) { i, v in
                    VisitRow(visit: v) {
                        Button("Edit this visit", systemImage: "pencil") { sheet = .edit(v) }
                        Button("Share", systemImage: "square.and.arrow.up") { sharing = ShareCardContent.make(place: enriched, visit: v, store: store) }
                        Button("Delete this visit", systemImage: "trash", role: .destructive) { deleting = v }.tint(.red)
                    }
                    .lineBelow(i < history.count - 1)
                }
            }
        }
    }

    private var infoCard: some View {
        VStack(alignment: .leading, spacing: Theme.inside) {
            EmberTitle(title: String(localized: "Details"))
            // With no photo the map is already at the top of the page.
            if !onStreet { Button { chooseMaps = .map } label: {
                // The map itself takes no touches, so the button needs a shape of its own.
                smallMap.contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityElement(children: .ignore).accessibilityLabel("Directions").accessibilityAddTraits(.isButton)
            .modifier(mapsChoice(.map))
            .transition(.opacity)
            }
            VStack(spacing: 0) {
                InfoRow(icon: "mappin.and.ellipse", label: String(localized: "Address"), value: address, chevron: true) {
                    if lookupFailed { Task { await lookUp() } } else { chooseMaps = .address }
                }
                .modifier(mapsChoice(.address))
                if let n = areaSpots {
                    Hairline()
                    NavigationLink(value: Route.spotsIn(SpotsScope(city: place.cityKey, area: place.areaName))) {
                        InfoLine(label: place.areaName ?? "", value: String(localized: "\(n) of your spots"), chevron: true)
                    }
                    .buttonStyle(.row)
                }
                // The street, to help you find the door. Never the picture of the place.
                if let scene {
                    // Only ever a picture here: opened and closed in place, Apple's own close button and address stayed on it. A tap
                    // opens the street over the page instead.
                    Button { onTheStreet = true } label: {
                        LookAroundPreview(initialScene: scene, allowsNavigation: false, showsRoadLabels: false, badgePosition: .bottomTrailing)
                            .allowsHitTesting(false)
                            .frame(height: 96)
                            .clipShape(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                            .contentShape(Rectangle())
                    }
                        .buttonStyle(.pressable)
                        .lookAroundViewer(isPresented: $onTheStreet, initialScene: scene)
                        .padding(.bottom, 16)
                        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
                        .accessibilityLabel("See the street")
                        .transition(.opacity)
                }
                if let site = item?.url {
                    Hairline()
                    InfoRow(icon: "globe", label: siteLabel, value: (site.host() ?? site.absoluteString).replacingOccurrences(of: "www.", with: ""), chevron: true) { UIApplication.shared.open(site) }
                }
                if !heroPhoto, let site = item?.url ?? Self.site(info), SitePhotos.isTheirs(site) {
                    Hairline()
                    InfoRow(icon: "photo", label: String(localized: "Photos"), value: String(localized: "See photos on their site"), chevron: true) { sheet = .web(site) }
                }
                if let ig = info?.instagram, siteLabel != "Instagram" {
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
                // Plain words: a pill is something you tap.
                FlowLayout(spacing: 16) {
                    ForEach(Array(facts.enumerated()), id: \.element) { i, f in
                        Label(loc(f.text), systemImage: f.icon)
                            .scaledFont(15, .medium, cap: 1.8).foregroundStyle(Ember.ink)
                            .staggerIn(i, step: 0.04)
                    }
                }
            }
            .transition(.opacity)
        }
    }

    /// How many of your spots are in this area, once there's another one to see.
    private var areaSpots: Int? {
        guard let a = place.areaName else { return nil }
        let there = Set(store.visits.filter { $0.place.areaName == a && $0.place.cityKey == place.cityKey }.map { Outlet.key($0.place) })
        return there.subtracting([Outlet.key(place)]).isEmpty ? nil : there.count
    }

    private var smallMap: some View {
        Map(initialPosition: .region(MKCoordinateRegion(center: place.coordinate, span: .init(latitudeDelta: 0.006, longitudeDelta: 0.006)))) {
            Annotation(place.name, coordinate: place.coordinate, anchor: .bottom) { StandingPin(face: .been(place.experience)) }
        }
        .mapOnPage()
        .allowsHitTesting(false)
    }

    private var address: String {
        guard let p = item?.placemark else {
            return lookupFailed ? String(localized: "Couldn't find the address. Tap to try again") : String(localized: "Finding the address…")
        }
        let line = [p.subThoroughfare, p.thoroughfare].compactMap { $0 }.joined(separator: " ")
        // "17 Keong Saik Rd, Singapore 089119": the postcode belongs to the town, no comma between.
        let town = [p.locality, p.postalCode].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        // "Mall of the Emirates, 783 Sheikh Zayed Rd, Dubai": the mall is what people look for.
        return [PlaceSearch.mall(of: place.id) ?? "", line, town].filter { !$0.isEmpty }.joined(separator: ", ")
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
              let mark = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: place.lat, longitude: place.lng), preferredLocale: .theirs).first else { return }
        let city = Place.cityState(country: place.country, lat: place.lat, lng: place.lng) ?? mark.locality ?? "", area = Place.area(from: mark, name: place.name)
        withAnimation(Weight.fade) { named = (city.isEmpty || Place.unreadable(city) ? place.city : city, Place.unreadable(area) ? "" : area) }
    }

    private func load() async {
        async let details: PlaceInfo? = PlaceInfoStore.shared.info(for: place)
        await lookUp()
        // Side by side: nothing on the page waits for somebody else's website, and a menu Apple's address leads to doesn't
        // wait for the opening hours.
        let apple = item?.url.flatMap { SitePhotos.isTheirs($0) ? $0 : nil }
        async let menu: Void = readMenu(apple)
        async let seen = LovedOnChili.check(place)
        let found = await details
        withAnimation(Weight.settle) { info = found; loadingInfo = false }
        if place.experience != .coffee { bookLink = await TableBooking.find(place, site: item?.url ?? Self.site(found)) }
        #if !APPCLIP
        if tables.wanted == place.id { tables.wanted = nil; if Tables.isOn { openTable() } }
        #endif
        let l = await seen
        withAnimation(Weight.fade) { loved = l }
        await menu
        if apple == nil { await menus.look(place, site: Self.site(found), sure: item != nil && Connectivity.shared.online) }
    }
    private func readMenu(_ site: URL?) async { if let site { await menus.look(place, site: site) } }
    /// The website its details name, when Apple has none.
    private static func site(_ found: PlaceInfo?) -> URL? {
        found?.website.flatMap { URL(string: $0.hasPrefix("http") ? $0 : "https://" + $0) }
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
        Button(action: action) { InfoLine(label: label, value: value, chevron: chevron) }
            .buttonStyle(.row)
    }
}

struct InfoLine: View {
    let label: String, value: String
    var chevron = false
    var body: some View {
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

/// One of your visits in a row: a picture, the day, and what you had. All of it opens; the dots are for changing it.
struct VisitRow<Actions: View>: View {
    let visit: Visit
    @ViewBuilder var actions: Actions

    /// What says most about it: the dishes, else what you wrote, else who came.
    private var line: String {
        let had = visit.orderItems.map(\.label), with = Store.shared.shownCompany(visit)
        if !had.isEmpty { return Outing.list(had) }
        if !visit.note.isEmpty { return "\u{201C}\(visit.note)\u{201D}" }
        return with.isEmpty ? "" : String(localized: "With \(Outing.list(with))")
    }

    var body: some View {
        ZoomLink(value: Route.visit(visit.id)) {
            HStack(spacing: 12) {
                picture
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(visit.dayAndMeal).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                        if hasPicture { RatingMark(rating: visit.rating, size: 16) }
                    }
                    if !line.isEmpty { Text(line).font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .words()
                EmberChevron()
            }
            .padding(.vertical, 12).contentShape(Rectangle())
        }
        .buttonStyle(.row)
        .accessibilityElement(children: .combine)
        .accessibilityLabel([visit.rating.word, visit.dayAndMeal, line].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityHint("Opens this visit")
        .accessibilityIdentifier("place.visit")
        .contextMenu { MenuItems { actions } }
    }

    private var hasPicture: Bool { !visit.photoFiles.isEmpty || !visit.videoFiles.isEmpty }
    @ViewBuilder private var picture: some View {
        let shape = Corner.shape(Corner.small)
        if let f = visit.photoFiles.first, let img = PhotoCache.image(f, maxSide: 240) {
            Image(uiImage: img).resizable().scaledToFill().frame(width: 56, height: 56).clipShape(shape).accessibilityHidden(true)
        } else if let clip = visit.videoFiles.first {
            MediaPicture(item: MediaItem(id: clip, kind: .video, url: Videos.url(clip)), maxSide: 240).frame(width: 56, height: 56).clipShape(shape).accessibilityHidden(true)
        } else {
            RatingMark(rating: visit.rating, size: 28).frame(width: 56, height: 56).quiet(shape)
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
    /// Over a map, light or dark as the page is.
    var street = false
    var body: some View {
        Image(systemName: icon).font(.system(size: 18, weight: .semibold))
            .foregroundStyle(past || street ? Ember.ink : Ember.paper)
            .frame(width: 44, height: 44)
            .background {
                if past { Circle().fill(Ember.wash) }
                else if street { Circle().fill(Theme.card).overlay { Circle().strokeBorder(Ember.ink.opacity(0.12)) } }
                else if quiet { Circle().fill(.black.opacity(0.17)) }
                else { GlassFill(shape: Circle(), dark: true, shadow: false).environment(\.colorScheme, .dark) }
            }
            .contentShape(Circle())
    }
}

/// A page with its own back button still goes back with a swipe.
struct SwipeBack: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Host { Host() }
    func updateUIViewController(_ vc: Host, context: Context) { vc.take() }
    final class Host: UIViewController, UIGestureRecognizerDelegate {
        private weak var was: UIGestureRecognizerDelegate?
        private var shown = false
        override func loadView() { let v = UIView(); v.isUserInteractionEnabled = false; view = v }
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            shown = true; take()
        }
        /// SwiftUI can show this before it's inside the navigation, and then the swipe was never taken over: asked again after.
        override func didMove(toParent parent: UIViewController?) { super.didMove(toParent: parent); take() }
        override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); take() }
        func take() {
            guard shown, let g = navigationController?.interactivePopGestureRecognizer, g.delegate !== self else { return }
            was = g.delegate; g.delegate = self; g.isEnabled = true
        }
        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            shown = false
            if let g = navigationController?.interactivePopGestureRecognizer, g.delegate === self { g.delegate = was }
        }
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { (navigationController?.viewControllers.count ?? 0) > 1 }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { true }
    }
}
