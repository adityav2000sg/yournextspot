import SwiftUI
import MapKit

struct HomeView: View {
    @EnvironmentObject var store: Store
    @State private var path: [Route] = Launch.has("-place") ? [.place(Store.shared.place("cicheti"))] : (Launch.has("-map") ? [.map] : [])
    @State private var showSearch = Launch.has("-search")
    @State private var showProfile = Launch.has("-profile")

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.section) {
                    TopBar(title: store.city.name, subtitle: "Saturday, 5 December", cityMenu: true, showSearch: $showSearch, showProfile: $showProfile)
                        .padding(.horizontal, Theme.margin)

                    VStack(alignment: .leading, spacing: Theme.inside) {
                        NavigationLink(value: Route.map) { MiniMap(city: store.city, visits: store.cityVisits, wants: store.cityWants) }
                            .buttonStyle(.plain)
                        MonthLine()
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

                    VStack(alignment: .leading, spacing: Theme.inside) {
                        SectionHeader(title: "Lately", action: "See all")
                        ForEach(store.cityVisits.prefix(4)) { v in
                            NavigationLink(value: Route.place(v.place)) { VisitCard(visit: v) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)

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

                    VStack(alignment: .leading, spacing: Theme.inside) {
                        SectionHeader(title: "Your lists", action: "\(store.lists.count) lists").padding(.horizontal, 16)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(store.lists) { l in ListCard(list: l) }
                            }
                            .padding(.horizontal, 16)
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
        Image(systemName: experience.icon)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(hollow ? experience.color : .white)
            .frame(width: 26, height: 26)
            .background(hollow ? Color(uiColor: .systemBackground) : experience.color, in: Circle())
            .overlay(Circle().strokeBorder(experience.color, lineWidth: hollow ? 2 : 0))
            .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
    }
}

struct MonthLine: View {
    var body: some View {
        HStack(spacing: 0) {
            MonthStat(value: "9", label: "visits")
            MonthStat(value: "3", label: "first-timers")
            MonthStat(value: "1", label: "new stamp")
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .overlay(alignment: .topTrailing) {
            Text("This month").font(Typo.caption).foregroundStyle(.secondary).padding(16)
        }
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
                    Image(systemName: "calendar").font(.system(size: 13, weight: .semibold))
                    Text("Tonight, 8:00 pm · spotted in your calendar").font(Typo.caption)
                }
                .foregroundStyle(Theme.primary)
                Text(place.name).font(Typo.title)
                Text("\(place.cuisine) · \(place.area)").font(Typo.secondary).foregroundStyle(.secondary)
                HStack(spacing: 18) {
                    Label("Leave by 7:35", systemImage: "car.fill")
                    Label("With Mum, Arjun", systemImage: "person.2.fill")
                }
                .font(Typo.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .overlay(alignment: .topTrailing) {
            Image(systemName: place.experience.icon)
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 34, height: 34).background(place.experience.color, in: Circle())
                .padding(16)
        }
    }
}

struct VisitCard: View {
    let visit: Visit
    var body: some View {
        HStack(spacing: 14) {
            PhotoTile(experience: visit.place.experience, seed: visit.photos)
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
                Text("\(visit.date) · \(visit.moment) · \(visit.place.area)").font(Typo.caption).foregroundStyle(.secondary).lineLimit(1)
                ScoreBadge(score: visit.score)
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
            Text(place.area).font(Typo.caption).foregroundStyle(.secondary)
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
        .navigationTitle("Your \(store.city.name)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }
}
