import SwiftUI
import MapKit

// MARK: - Home, structured: your city at a glance, one pick for right now, then your spots as pictures.

/// The map with a scoreboard across the bottom: spots here, this month, and how much of the city you've covered.
struct HomeHero: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let city = store.city
        let spots = Set(store.cityVisits.map(\.place.id)).count
        let month = store.cityVisits.filter { Calendar.current.isDate($0.visitDate, equalTo: .now, toGranularity: .month) }.count
        let index = store.indexes[city.id]?.total ?? 0
        let raw = index > 0 ? Double(spots) / Double(index) * 100 : nil
        let share = raw.map { max($0, spots > 0 ? 0.01 : 0) }
        VStack(spacing: 0) {
            Map(initialPosition: .region(MKCoordinateRegion(center: city.center, span: .init(latitudeDelta: city.span, longitudeDelta: city.span)))) {
                ForEach(store.cityVisits) { v in
                    Annotation(v.place.name, coordinate: v.place.coordinate, anchor: .center) { Pin(experience: v.place.experience) }
                        .annotationTitles(.hidden)
                }
                ForEach(store.cityWants) { p in
                    Annotation(p.name, coordinate: p.coordinate, anchor: .center) { Pin(experience: p.experience, hollow: true) }
                        .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
            .allowsHitTesting(false)
            .id(city.id)
            .frame(height: 230)
            .contentShape(Rectangle())   // the map ignores touches, so make the whole picture open the full map
            .overlay(alignment: .topTrailing) {
                Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.ink).frame(width: 34, height: 34).background(.regularMaterial, in: Circle()).padding(12)
            }

            HStack(spacing: 0) {
                HeroStat(value: Double(spots), label: spots == 1 ? "spot here" : "spots here")
                Divider().frame(height: 34)
                HeroStat(value: Double(month), label: "this month")
                Divider().frame(height: 34)
                if let share { HeroStat(value: share, label: "of the city", percent: true) }
                else { HeroStat(value: Double(store.wantToGo.count), label: "to try") }
            }
            .padding(.vertical, 14)
            .background(Theme.card)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Theme.ink.opacity(0.06), lineWidth: 1))
    }
}

private struct HeroStat: View {
    let value: Double, label: String
    var percent = false
    var body: some View {
        VStack(spacing: 2) {
            Text(percent ? value.formatted(.number.precision(.fractionLength(value < 1 ? 2 : (value < 10 ? 1 : 0)))) + "%" : Int(value).formatted())
                .font(Typo.display(26)).foregroundStyle(Theme.ink).contentTransition(.numericText())
            Text(label).font(Typo.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

/// One pick for right now, as a big picture: the weather if we have it, otherwise the time of day.
struct TonightCard: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var weather = WeatherPicks.shared
    @Environment(\.colorScheme) private var scheme

    private var timeLine: String {
        if let w = weather.now {
            if w.raining { return "Raining out. Stay dry somewhere good." }
            if w.cold { return "Cold out. Something warm, then." }
        }
        return switch Calendar.current.component(.hour, from: .now) {
        case 5..<11: "Good morning. Coffee first."
        case 11..<15: "Lunch plans?"
        case 15..<18: "Afternoon slump? Fix it."
        case 18..<23: "Where's dinner tonight?"
        default: "Still up? So are they."
        }
    }

    @State private var chosen: Place?
    private static let size = CGSize(width: 720, height: 460)

    /// Everything worth suggesting, best first: the weather pick, your hit list, then your favourites here.
    private var candidates: [(Place, String)] {
        var out: [(Place, String)] = []
        if let p = weather.pick(store: store) { out.append(p) }
        for p in store.cityWants.prefix(6) where !out.contains(where: { $0.0 == p }) { out.append((p, timeLine)) }
        for e in Experience.allCases { for p in store.ranked(e).prefix(2) where p.city == store.city.id && !out.contains(where: { $0.0 == p }) { out.append((p, timeLine)) } }
        return out
    }

    /// The first candidate we have a real picture of (not just a map); a big hero is only as good as its photo.
    private var pick: (Place, String)? {
        let all = candidates
        if let chosen, let hit = all.first(where: { $0.0 == chosen }) { return hit }
        return all.first { fitsNow($0.0) } ?? all.first
    }

    /// Bars only once it's evening; coffee only in the day.
    private func fitsNow(_ p: Place) -> Bool {
        let h = Calendar.current.component(.hour, from: .now)
        switch p.experience {
        case .bar: return h >= 17 || h < 3
        case .coffee: return (6..<18).contains(h)
        case .restaurant: return true
        }
    }

    /// Prefer the venue's own photo (website or Wikimedia), then a street view, never a bare map.
    private func choose() async {
        let all = candidates.filter { fitsNow($0.0) }.prefix(6)
        var street: Place?
        for (p, _) in all {
            _ = await PlaceImages.shared.image(for: p, size: Self.size)
            switch PlaceImages.shared.source(p, size: Self.size) {
            case .google?, .website?, .wikimedia?: chosen = p; return
            case .street?: if street == nil { street = p }
            default: break
            }
        }
        if let street { chosen = street }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let pick {
                let place = pick.0, line = pick.1
                NavigationLink(value: Route.place(place)) {
                    ZStack(alignment: .bottomLeading) {
                        if PlaceImages.shared.source(place, size: Self.size) == .map {
                            // No real photo anywhere: a branded card beats a pale map.
                            LinearGradient(colors: [place.experience.color, place.experience.color.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                .overlay(alignment: .topTrailing) {
                                    ExperienceIcon(experience: place.experience, color: .white.opacity(0.18)).frame(width: 150, height: 150).offset(x: 24, y: -10)
                                }
                        } else {
                            Color.clear.overlay(PlaceThumb(place: place, size: Self.size, corner: 0, hero: true))
                        }
                        // A solid scrim from the middle down, so the name reads even over a logo or a busy photo.
                        LinearGradient(stops: [.init(color: .black.opacity(0.05), location: 0), .init(color: .black.opacity(0.25), location: 0.4),
                                               .init(color: .black.opacity(0.78), location: 1)], startPoint: .top, endPoint: .bottom)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(line).font(Typo.secondary.weight(.medium)).foregroundStyle(.white.opacity(0.9))
                            Text(place.name).font(Typo.display(28)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
                            Text(store.visited(place) ? "One of your favourites · \(place.area.ifEmpty(place.city))" : "On your hit list · \(place.area.ifEmpty(place.city))")
                                .font(Typo.caption).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                        }
                        .padding(18)
                    }
                    .frame(height: 230)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .overlay(alignment: .topLeading) {
                        HStack(spacing: 6) {
                            if let w = weather.now {
                                Image(systemName: w.symbol).symbolRenderingMode(.multicolor)
                                Text("\(w.temp)\(w.unit)")
                            } else {
                                Image(systemName: "sparkles")
                            }
                            Text("Right now")
                        }
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(.regularMaterial, in: Capsule())
                        .padding(14)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
                .buttonStyle(.pressable)
                if let w = weather.now, let legal = w.legal {
                    // Apple requires its Weather mark and a link to the data sources wherever WeatherKit data shows.
                    Link(destination: legal) {
                        AsyncImage(url: scheme == .dark ? w.markDark : w.markLight) { $0.resizable().scaledToFit() } placeholder: { Text(" Weather").font(Typo.caption) }
                            .frame(height: 11)
                    }
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .trailing).padding(.top, 6)
                }
            }
        }
        .task(id: store.city.id) { await weather.refresh(city: store.city); await choose() }
        .animation(.snappy, value: chosen)
    }
}

/// Recent visits as tall picture cards you swipe through, not a list of rows.
struct LatelyCarousel: View {
    @EnvironmentObject var store: Store
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(Array(store.cityVisits.prefix(12).enumerated()), id: \.element.id) { i, v in
                    NavigationLink(value: Route.place(v.place)) { PosterCard(visit: v) }
                        .buttonStyle(.pressable)
                        .staggerIn(i)
                }
            }
            .padding(.horizontal, 16)
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
    }
}

struct PosterCard: View {
    let visit: Visit
    /// What's worth remembering: what you had, who with, then when. Never a generic tagline.
    private var subline: String {
        var bits: [String] = []
        if let o = visit.order, !o.isEmpty { bits.append(o.count > 22 ? String(o.prefix(21)) + "…" : o) }
        else if !visit.with.isEmpty { bits.append("With " + (visit.with.first?.components(separatedBy: " ").first ?? "") + (visit.with.count > 1 ? " +\(visit.with.count - 1)" : "")) }
        else if let c = visit.place.realCuisine { bits.append(c) }
        bits.append(visit.visitDate.formatted(.dateTime.day().month(.abbreviated)))
        return bits.joined(separator: " · ")
    }
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear.overlay(VisitPhoto(visit: visit, corner: 0)).frame(width: 168, height: 220).clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 3) {
                Text(visit.place.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).lineLimit(2)
                Text(subline).font(Typo.caption).foregroundStyle(.white.opacity(0.85)).lineLimit(2)
            }
            .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 30)   // clear of Apple's Maps mark on street views
        }
        .frame(width: 168, height: 220)
        .overlay(alignment: .topLeading) {
            HStack(spacing: 5) {
                Circle().fill(visit.rating.color).frame(width: 8, height: 8)
                Text(visit.rating.word).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink)
            }
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(.regularMaterial, in: Capsule())
            .padding(10)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// Your top three, per kind of spot.
struct BestOfCard: View {
    @EnvironmentObject var store: Store
    @State private var kind: Experience = .restaurant
    var body: some View {
        let kinds = Experience.allCases.filter { !store.ranked($0).filter { $0.city == store.city.id || store.city.id.isEmpty }.isEmpty }
        if !kinds.isEmpty {
            let current = kinds.contains(kind) ? kind : kinds[0]
            let top = Array(store.ranked(current).filter { $0.city == store.city.id || store.city.id.isEmpty }.prefix(3))
            VStack(alignment: .leading, spacing: 12) {
                if kinds.count > 1 {
                    HStack(spacing: 8) {
                        ForEach(kinds) { e in
                            Button { withAnimation(.snappy) { kind = e } } label: { TagChip(text: e.name, color: e.color, selected: e == current) }
                                .buttonStyle(.pressable)
                        }
                    }
                }
                VStack(spacing: 0) {
                    ForEach(Array(top.enumerated()), id: \.element.id) { i, p in
                        NavigationLink(value: Route.place(p)) {
                            HStack(spacing: 14) {
                                Text("\(i + 1)").font(Typo.display(26)).foregroundStyle(i == 0 ? current.color : Theme.ink.opacity(0.35))
                                    .frame(width: 26)
                                PlaceThumb(place: p, size: CGSize(width: 104, height: 104), corner: 12).frame(width: 52, height: 52)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.name).font(Typo.headline).foregroundStyle(Theme.ink).lineLimit(1)
                                    Text([p.cuisine, p.area].filter { !$0.isEmpty }.joined(separator: " · ")).font(Typo.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.pressable)
                        if i < top.count - 1 { Divider().padding(.leading, 92) }
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 4)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            }
        }
    }
}

/// The extras, as two equal tiles at the bottom instead of a stack of banners at the top.
struct HomeTools: View {
    @EnvironmentObject var sd: Showdown
    @EnvironmentObject var store: Store
    var onSurprise: () -> Void = {}
    var body: some View {
        VStack(spacing: 10) {
            // Surprise me earns its place on Home once we know your taste (10 spots).
            ToolTile(icon: "flag.checkered", title: "Can't decide? Start a Showdown", sub: "Everyone swipes, one spot wins", color: Theme.green) { sd.open() }
        }
    }
}

private struct ToolTile: View {
    let icon: String, title: String, sub: String, color: Color
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 38, height: 38).background(color, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(Typo.headline).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(sub).font(Typo.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.tertiary)
            }
            .padding(12)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
        .buttonStyle(.pressable)
    }
}


/// Home's Surprise me, in the brand red: unlocked at 10 spots.
struct SurpriseBanner: View {
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: "dice.fill").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.primaryOnWhite)
                    .frame(width: 46, height: 46).background(.white, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("Surprise me").font(Typo.display(22)).foregroundStyle(.white)
                    Text("Say how far you'll go. We'll pick where.").font(Typo.secondary).foregroundStyle(.white.opacity(0.85))
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.right").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
            }
            .padding(16)
            .background(Theme.primary, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.pressable)
    }
}
