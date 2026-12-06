import SwiftUI
import MapKit

struct HomeView: View {
    @EnvironmentObject var store: Store
    @State private var path: [Route] = Launch.has("-place") ? (Store.shared.place("cicheti").map { [.place($0)] } ?? []) : (Launch.has("-map") ? [.map] : [])
    @State private var showSearch = Launch.has("-search")
    @State private var showProfile = Launch.has("-profile")
    @State private var showAll = false
    @State private var searchFilter: Experience? = nil
    @State private var showImport = Launch.has("-import")
    @ObservedObject private var router = AppRouter.shared

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.section) {
                    TopBar(title: store.city.id.isEmpty ? "Your spots" : store.city.name, subtitle: Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)), cityMenu: store.cities.first?.id.isEmpty == false, showSearch: $showSearch, showProfile: $showProfile)
                        .padding(.horizontal, Theme.margin)

                    if store.visits.isEmpty && store.wantToGo.isEmpty {
                        HomeEmpty(onSearch: { e in searchFilter = e; showSearch = true }, onPhotos: { showImport = true }).padding(.horizontal, 16)
                    } else {
                    VStack(alignment: .leading, spacing: Theme.inside) {
                        NavigationLink(value: Route.map) { MiniMap(city: store.city, visits: store.cityVisits, wants: store.cityWants) }
                            .buttonStyle(.pressable)
                            .staggerIn(0)
                        if !store.visits.isEmpty { MonthLine() }
                        WeatherPickCard()
                        ShowdownEntryCard().staggerIn(1)
                        if store.visits.count < 40 { PhotoImportCard { showImport = true }.staggerIn(2) }
                    }
                    .padding(.horizontal, 16)

                    if let next = store.cityWants.first {
                        VStack(alignment: .leading, spacing: Theme.inside) {
                            SectionHeader(title: "Coming up")
                            NavigationLink(value: Route.place(next)) { UpNextCard(place: next) }
                                .buttonStyle(.pressable)
                                .staggerIn(1)
                        }
                        .padding(.horizontal, 16)
                    }

                    if !store.cityVisits.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.inside) {
                        SectionHeader(title: "Lately", action: store.cityVisits.count > 4 ? "\(store.cityVisits.count) visits" : nil)
                        ForEach(Array(store.cityVisits.prefix(showAll ? 200 : 4).enumerated()), id: \.element.id) { i, v in
                            NavigationLink(value: Route.place(v.place)) { VisitCard(visit: v) }
                                .buttonStyle(.pressable)
                                .staggerIn(i)
                                .scrollReveal()
                        }
                        if store.cityVisits.count > 4 {
                            Button(showAll ? "Show fewer" : "Show all \(store.cityVisits.count)") { withAnimation(.snappy) { showAll.toggle() } }
                                .font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.primary).frame(maxWidth: .infinity, minHeight: 44)
                        }
                    }
                    .padding(.horizontal, 16)
                    }

                    if !store.cityWants.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.inside) {
                        SectionHeader(title: "Hit list", action: "\(store.cityWants.count) to try").padding(.horizontal, 16)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(store.cityWants) { p in
                                    NavigationLink(value: Route.place(p)) { WantCard(place: p) }.buttonStyle(.pressable)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }

                    }

                    if !store.lists.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.inside) {
                        SectionHeader(title: "Your lists", action: "\(store.lists.count) lists").padding(.horizontal, 16)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(store.lists) { l in NavigationLink(value: Route.list(l.id)) { ListCard(list: l) }.buttonStyle(.plain) }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                    }
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .background(Theme.ground)
            .statusBarScrim()
            .toolbar(.hidden, for: .navigationBar)
            .appDestinations()
            .sheet(isPresented: $showSearch, onDismiss: { searchFilter = nil }) { SearchAddView(startFilter: searchFilter) }
            .sheet(isPresented: $showProfile) { ProfileView() }
            .sheet(isPresented: $showImport) { PhotoImportView() }
            .onChange(of: router.openSearch) { _, open in if open { showSearch = true; router.openSearch = false } }
        }
    }
}

struct MiniMap: View {
    let city: City
    let visits: [Visit]
    let wants: [Place]
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Map(initialPosition: .region(MKCoordinateRegion(center: city.center, span: .init(latitudeDelta: city.span, longitudeDelta: city.span)))) {
                ForEach(visits) { v in
                    Annotation(v.place.name, coordinate: v.place.coordinate, anchor: .center) { Pin(experience: v.place.experience) }
                        .annotationTitles(.hidden)
                }
                ForEach(wants) { p in
                    Annotation(p.name, coordinate: p.coordinate, anchor: .center) { Pin(experience: p.experience, hollow: true) }
                        .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
            .allowsHitTesting(false)
            .id(city.id)

            HStack(spacing: 14) {
                ForEach(Experience.allCases) { e in
                    HStack(spacing: 5) {
                        Circle().fill(e.color).frame(width: 9, height: 9)
                        Text(e.name).font(Typo.caption)
                    }
                }
                Spacer()
                Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 13, weight: .semibold))
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(.regularMaterial)
        }
        .frame(height: 300)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// A map marker: the category icon in a solid colour disc with a white rim. Hollow = on your hit list.
struct Pin: View {
    let experience: Experience
    var hollow = false
    var body: some View {
        ExperienceIcon(experience: experience, color: hollow ? experience.color : .white)
            .frame(width: 14, height: 14)
            .frame(width: 30, height: 30)
            .background(hollow ? Theme.card : experience.color, in: Circle())
            .overlay(Circle().strokeBorder(hollow ? experience.color : .white, lineWidth: 2))
            .shadow(color: .black.opacity(0.22), radius: 4, y: 2)
    }
}

struct MonthLine: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let cal = Calendar.current
        let month = store.visits.filter { cal.isDate($0.visitDate, equalTo: .now, toGranularity: .month) }
        let firsts = Set(month.map(\.place.id)).filter { id in !store.visits.contains { $0.place.id == id && !cal.isDate($0.visitDate, equalTo: .now, toGranularity: .month) } }
        let stamps = store.stamps.filter { cal.isDate($0.earned, equalTo: .now, toGranularity: .month) }.count
        VStack(alignment: .leading, spacing: 8) {
            Text("This \(Date.now.formatted(.dateTime.month(.wide)))").font(Typo.caption).foregroundStyle(.secondary)
            HStack(spacing: 0) {
                MonthStat(value: month.count, label: month.count == 1 ? "visit" : "visits")
                MonthStat(value: firsts.count, label: firsts.count == 1 ? "first-timer" : "first-timers")
                MonthStat(value: stamps, label: stamps == 1 ? "new area" : "new areas")
            }
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

struct MonthStat: View {
    let value: Int, label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            CountUp(value: value, font: Typo.stat)
            Text(label).font(Typo.secondary).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct UpNextCard: View {
    let place: Place
    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "bookmark.fill").font(.system(size: 13, weight: .semibold))
                    Text("Top of your hit list").font(Typo.caption)
                }
                .foregroundStyle(Theme.primary)
                Text(place.name).font(Typo.title)
                Text(place.subtitle).font(Typo.secondary).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .overlay(alignment: .topTrailing) {
            place.experience.glyph(color: .white, paper: place.experience.color)
                .frame(width: 22, height: 22)
                .frame(width: 38, height: 38).background(place.experience.color, in: Circle())
                .padding(16)
        }
    }
}

/// First launch: nothing logged, nothing saved. A map waiting for its first pins.
struct HomeEmpty: View {
    var onSearch: (Experience?) -> Void
    var onPhotos: () -> Void = {}
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            EmptyMapHero().frame(height: 220).staggerIn(0)
            VStack(alignment: .leading, spacing: 8) {
                Text("Your map's looking hungry.").font(Typo.display(32)).fixedSize(horizontal: false, vertical: true)
                Text("Log the last great place you ate or drank at. Any city, any hour. Takes about 20 seconds.")
                    .font(Typo.body).foregroundStyle(.secondary)
            }
            .staggerIn(1)
            HStack(spacing: 10) {
                QuickStart(experience: .restaurant, title: "Last meal", sub: "Restaurants") { onSearch(.restaurant) }
                QuickStart(experience: .coffee, title: "Last coffee", sub: "Cafés") { onSearch(.coffee) }
                QuickStart(experience: .bar, title: "Last drink", sub: "Bars") { onSearch(.bar) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .staggerIn(2)
            PrimaryButton(title: "Search any spot", icon: "magnifyingglass") { onSearch(nil) }.staggerIn(3)
            SecondaryButton(title: "Find spots in my photos", icon: "photo.stack") { onPhotos() }.staggerIn(4)
        }
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
    }
}

/// Three identical tiles: same size, same rhythm, whatever the label length.
struct QuickStart: View {
    let experience: Experience
    let title: String
    let sub: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                experience.glyph(color: .white).frame(width: 18, height: 18)
                    .frame(width: 40, height: 40).background(experience.color, in: Circle())
                Spacer(minLength: 14)
                // One fixed size for all three so their baselines line up (no per-tile shrinking).
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(.primary)
                    .lineLimit(1).fixedSize()
                Text(sub).font(Typo.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .frame(minHeight: 118)
            .padding(14)
            .background(experience.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(experience.color.opacity(0.15), lineWidth: 1))
        }
        .buttonStyle(.pressable)
    }
}

/// A little city of blocks; pins drop in one by one and the first one keeps pulsing.
struct EmptyMapHero: View {
    @State private var dropped = 0
    @State private var pulse = false
    private let pins: [(x: CGFloat, y: CGFloat, e: Experience)] = [(0.30, 0.42, .restaurant), (0.62, 0.30, .coffee), (0.74, 0.66, .bar), (0.44, 0.74, .coffee)]
    var body: some View {
        GeometryReader { g in
            ZStack {
                Canvas { ctx, size in
                    let cols = 6, rows = 4
                    let gap: CGFloat = 10
                    let w = (size.width - gap * CGFloat(cols + 1)) / CGFloat(cols)
                    let h = (size.height - gap * CGFloat(rows + 1)) / CGFloat(rows)
                    for r in 0..<rows {
                        for c in 0..<cols {
                            let rect = CGRect(x: gap + CGFloat(c) * (w + gap), y: gap + CGFloat(r) * (h + gap), width: w, height: h)
                            let park = (r == 1 && c == 4) || (r == 3 && c == 1)
                            ctx.fill(Path(roundedRect: rect, cornerRadius: 8), with: .color(park ? Color.green.opacity(0.12) : Theme.peach.opacity(0.45)))
                        }
                    }
                }
                ForEach(pins.indices, id: \.self) { i in
                    let p = pins[i]
                    ZStack {
                        if i == 0 {
                            Circle().stroke(p.e.color.opacity(0.5), lineWidth: 2)
                                .frame(width: 30, height: 30)
                                .scaleEffect(pulse ? 2.4 : 1).opacity(pulse ? 0 : 1)
                        }
                        Pin(experience: p.e, hollow: i != 0)
                    }
                    .position(x: g.size.width * p.x, y: g.size.height * p.y)
                    .offset(y: dropped > i ? 0 : -g.size.height)
                    .opacity(dropped > i ? 1 : 0)
                }
            }
        }
        .background(Theme.ground)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .task {
            for i in 1...pins.count {
                try? await Task.sleep(for: .milliseconds(i == 1 ? 250 : 220))
                withAnimation(.spring(duration: 0.55, bounce: 0.45)) { dropped = i }
            }
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { pulse = true }
        }
    }
}

struct VisitCard: View {
    let visit: Visit
    var body: some View {
        HStack(spacing: 14) {
            VisitPhoto(visit: visit)
                .frame(width: 76, height: 76)
                .overlay(alignment: .bottomTrailing) {
                    if visit.photos > 1 {
                        Text("\(visit.photos)").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.black.opacity(0.35), in: Capsule()).padding(5)
                    }
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(visit.place.name).font(Typo.headline).lineLimit(1)
                Text([visit.date, visit.moment, visit.place.area].filter { !$0.isEmpty }.joined(separator: " · ")).font(Typo.caption).foregroundStyle(.secondary).lineLimit(1)
                ScoreBadge(rating: visit.rating)
                if let v = visit.vibes.first {
                    Text(visit.vibes.joined(separator: " · ")).font(Typo.caption).foregroundStyle(visit.place.experience.color).lineLimit(1)
                        .accessibilityLabel("Vibe: \(v)")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

struct WantCard: View {
    let place: Place
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PlaceThumb(place: place, size: CGSize(width: 300, height: 200), corner: 14).frame(width: 150, height: 100)
            Text(place.name).font(Typo.headline).lineLimit(1)
            Text(place.area.ifEmpty(place.city)).font(Typo.caption).foregroundStyle(.secondary)
        }
        .frame(width: 150, alignment: .leading)
    }
}

/// Full-screen map with experience filters.
struct FullMapView: View {
    @EnvironmentObject var store: Store
    @State private var filter: Experience? = nil
    var body: some View {
        Map(initialPosition: .region(MKCoordinateRegion(center: store.city.center, span: .init(latitudeDelta: store.city.span * 1.6, longitudeDelta: store.city.span * 1.6)))) {
            ForEach(store.cityVisits.filter { filter == nil || $0.place.experience == filter }) { v in
                Annotation(v.place.name, coordinate: v.place.coordinate, anchor: .center) { Pin(experience: v.place.experience) }
            }
            ForEach(store.cityWants.filter { filter == nil || $0.experience == filter }) { p in
                Annotation(p.name, coordinate: p.coordinate, anchor: .center) { Pin(experience: p.experience, hollow: true) }
            }
        }
        .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
        .safeAreaInset(edge: .top) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button { filter = nil } label: { TagChip(text: "All", selected: filter == nil) }
                    ForEach(Experience.allCases) { e in
                        Button { filter = e } label: { TagChip(text: e.name, color: e.color, selected: filter == e) }
                    }
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16).padding(.vertical, 8)
            }
            .background(.bar)
        }
        .navigationTitle(store.city.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }
}

/// Your own photo for a visit if you added one, otherwise the experience tile.
struct VisitPhoto: View {
    let visit: Visit
    var corner: CGFloat = 16
    var body: some View {
        if let f = visit.photoFiles.first, let img = Photos.load(f) {
            Color.clear.overlay(Image(uiImage: img).resizable().scaledToFill())
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        } else {
            PlaceThumb(place: visit.place, size: CGSize(width: 200, height: 200), corner: corner)
        }
    }
}
