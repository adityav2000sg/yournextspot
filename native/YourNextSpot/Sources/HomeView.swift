import SwiftUI
import MapKit

struct HomeView: View {
    @EnvironmentObject var store: Store
    @State private var path: [Route] = Launch.has("-place") ? (Store.shared.place("cicheti").map { [.place($0)] } ?? []) : (Launch.has("-map") ? [.map] : [])
    @State private var showSearch = Launch.has("-search")
    @State private var showProfile = Launch.has("-profile")
    @State private var showAll = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.section) {
                    TopBar(title: store.city.name, subtitle: Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)), cityMenu: store.cities.first?.id.isEmpty == false, showSearch: $showSearch, showProfile: $showProfile)
                        .padding(.horizontal, Theme.margin)

                    if store.visits.isEmpty && store.wantToGo.isEmpty {
                        HomeEmpty { showSearch = true }.padding(.horizontal, 16)
                    } else {
                    VStack(alignment: .leading, spacing: Theme.inside) {
                        NavigationLink(value: Route.map) { MiniMap(city: store.city, visits: store.cityVisits, wants: store.cityWants) }
                            .buttonStyle(.plain)
                        if !store.visits.isEmpty { MonthLine() }
                    }
                    .padding(.horizontal, 16)

                    if let next = store.cityWants.first {
                        VStack(alignment: .leading, spacing: Theme.inside) {
                            SectionHeader(title: "Coming up")
                            NavigationLink(value: Route.place(next)) { UpNextCard(place: next) }
                                .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 16)
                    }

                    if !store.cityVisits.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.inside) {
                        SectionHeader(title: "Lately", action: store.cityVisits.count > 4 ? "\(store.cityVisits.count) visits" : nil)
                        ForEach(store.cityVisits.prefix(showAll ? 200 : 4)) { v in
                            NavigationLink(value: Route.place(v.place)) { VisitCard(visit: v) }
                                .buttonStyle(.plain)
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
                                    NavigationLink(value: Route.place(p)) { WantCard(place: p) }.buttonStyle(.plain)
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
            .sheet(isPresented: $showSearch) { SearchAddView() }
            .sheet(isPresented: $showProfile) { ProfileView() }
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

struct Pin: View {
    let experience: Experience
    var hollow = false
    var body: some View {
        experience.glyph(color: hollow ? experience.color : .white, paper: hollow ? Theme.card : experience.color)
            .frame(width: 16, height: 16)
            .frame(width: 28, height: 28)
            .background(hollow ? Color(uiColor: .systemBackground) : experience.color, in: Circle())
            .overlay(Circle().strokeBorder(experience.color, lineWidth: hollow ? 2 : 0))
            .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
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
                MonthStat(value: "\(month.count)", label: month.count == 1 ? "visit" : "visits")
                MonthStat(value: "\(firsts.count)", label: firsts.count == 1 ? "first-timer" : "first-timers")
                MonthStat(value: "\(stamps)", label: stamps == 1 ? "new area" : "new areas")
            }
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

struct MonthStat: View {
    let value: String, label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(Typo.stat)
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

/// First launch: nothing logged, nothing saved.
struct HomeEmpty: View {
    var onSearch: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                ForEach(Experience.allCases) { e in
                    e.glyph(color: .white, paper: e.color).frame(width: 26, height: 26)
                        .frame(width: 52, height: 52).background(e.color, in: Circle())
                }
            }
            Text("Where did you eat last?").font(Typo.display(34)).fixedSize(horizontal: false, vertical: true)
            Text("Restaurants, coffee, bars. Any city. Log the last great one and your map starts filling in.")
                .font(Typo.body).foregroundStyle(.secondary)
            PrimaryButton(title: "Find a spot", icon: "magnifyingglass", action: onSearch)
        }
        .padding(22)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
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
            PhotoTile(experience: place.experience, seed: place.name.count).frame(width: 150, height: 100)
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
            PhotoTile(experience: visit.place.experience, seed: visit.place.name.count, corner: corner)
        }
    }
}
