import SwiftUI
import Photos
import Vision
import MapKit

// MARK: - Fill your map from your camera roll
//
// Looks at where your photos were taken (on this phone, nothing is uploaded), groups them by place
// and day, and asks Apple Maps what food or drink spot was there. You rate the ones you want and
// they land on your map, each with its best photo.

struct PhotoFind: Identifiable, Hashable, Codable {
    let id: String
    var place: Place
    let date: Date
    let assetIDs: [String]
    /// The photo that actually shows food or drink, used as the cover.
    var coverID: String?
    /// Other spots right next to it, in case we guessed wrong.
    var alternatives: [Place] = []
    /// False when several spots share the spot: we ask instead of guessing.
    var confirmed: Bool = true
    var rating: Rating? = nil
    static func == (a: PhotoFind, b: PhotoFind) -> Bool { a.id == b.id && a.rating == b.rating && a.place == b.place }
    func hash(into h: inout Hasher) { h.combine(id) }
}

/// Fill your map from your camera roll, done carefully:
/// 1. Group photos by place and day (on the phone; nothing is uploaded).
/// 2. Skip places you photograph on lots of different days (home, the office, your condo).
/// 3. Keep only groups where on-device image recognition (Apple's Vision) sees food or drink in at least one photo.
///    A choir, a wedding or a shopping trip has no plate in it, so it never becomes a "café".
/// 4. Only then ask Apple Maps what's there, accept it only if it's within ~40 m, and offer the neighbours as alternatives.
/// Results, and every group already checked, are saved, so closing and reopening never starts over.
@MainActor
final class PhotoImporter: ObservableObject {
    static let shared = PhotoImporter()
    enum Stage: Equatable { case idle, asking, denied, scanning(done: Int, of: Int), done }
    @Published var stage: Stage = .idle
    @Published var finds: [PhotoFind] = []
    @Published var photosLooked = 0

    private var task: Task<Void, Never>?

    private struct Saved: Codable {
        var finds: [PhotoFind] = []
        var checked: Set<String> = []     // place+day groups already looked at, whatever the outcome
        var dismissed: Set<String> = []   // finds you said weren't a visit
        var photosLooked = 0
    }
    private var saved = Saved()
    private static var file: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("photo-import.json")
    }

    private init() {
        if let d = try? Data(contentsOf: Self.file), let s = try? JSONDecoder().decode(Saved.self, from: d) {
            saved = s; finds = s.finds; photosLooked = s.photosLooked
        }
    }

    private func persist() {
        guard !AppConfig.demo else { return }
        saved.finds = finds
        saved.photosLooked = photosLooked
        if let d = try? JSONEncoder().encode(saved) { try? d.write(to: Self.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
    }

    /// Opening the screen: show what we found last time straight away, then look only at what's new.
    func start(store: Store) {
        if AppConfig.demo { demo(store); return }
        if task != nil { return }                       // already scanning in the background
        finds.removeAll { f in store.visits.contains { $0.place.id == f.place.id && Calendar.current.isDate($0.visitDate, inSameDayAs: f.date) } }
        stage = .asking
        task = Task {
            let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            guard status == .authorized || status == .limited else { stage = .denied; task = nil; return }
            await scan(store: store)
            task = nil
        }
    }

    /// Closing the screen keeps going quietly; results are saved as they come in.
    func cancel() {}

    func dismiss(_ f: PhotoFind) {
        saved.dismissed.insert(f.id)
        withAnimation(.snappy) { finds.removeAll { $0.id == f.id } }
        persist()
    }

    func confirm(_ f: PhotoFind, as p: Place) {
        guard let i = finds.firstIndex(of: f) else { return }
        if p != finds[i].place { finds[i].alternatives = [finds[i].place] + finds[i].alternatives.filter { $0 != p }; finds[i].place = p }
        finds[i].confirmed = true
        persist()
    }

    func swap(_ f: PhotoFind, to p: Place) {
        guard let i = finds.firstIndex(of: f) else { return }
        let old = finds[i].place
        finds[i].place = p
        finds[i].alternatives = [old] + finds[i].alternatives.filter { $0 != p }
        persist()
    }

    private struct Cluster { var lat: Double; var lng: Double; var day: Date; var ids: [String]; var first: Date
        var key: String { "\(Int(day.timeIntervalSince1970))|\(String(format: "%.3f,%.3f", lat, lng))" }
        var cell: String { String(format: "%.3f,%.3f", lat, lng) }
    }

    private func scan(store: Store) async {
        // The last two years of photos with a good location fix.
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let since = Calendar.current.date(byAdding: .year, value: -2, to: .now)!
        opts.predicate = NSPredicate(format: "mediaType == %d AND creationDate > %@", PHAssetMediaType.image.rawValue, since as NSDate)
        let assets = PHAsset.fetchAssets(with: opts)

        var clusters: [Cluster] = []
        let cal = Calendar.current
        assets.enumerateObjects { a, _, _ in
            guard let loc = a.location, let d = a.creationDate, loc.horizontalAccuracy < 65,
                  a.mediaSubtypes.contains(.photoScreenshot) == false else { return }
            let day = cal.startOfDay(for: d)
            let c = loc.coordinate
            if let i = clusters.lastIndex(where: { $0.day == day && abs($0.lat - c.latitude) < 0.0005 && abs($0.lng - c.longitude) < 0.0005 }) {
                clusters[i].ids.append(a.localIdentifier)
                clusters[i].first = min(clusters[i].first, d)
            } else {
                clusters.append(Cluster(lat: c.latitude, lng: c.longitude, day: day, ids: [a.localIdentifier], first: d))
            }
        }
        photosLooked = assets.count

        // Places you photograph on many different days are home, work or your building, not a night out.
        var daysAt: [String: Set<Date>] = [:]
        for c in clusters { daysAt[c.cell, default: []].insert(c.day) }
        let regular = Set(daysAt.filter { $0.value.count >= 8 }.keys)

        let logged = store.visits
        let todo = clusters.filter { c in
            !saved.checked.contains(c.key) && !regular.contains(c.cell) &&
            !logged.contains { v in cal.isDate(v.visitDate, inSameDayAs: c.day) && abs(v.place.lat - c.lat) < 0.001 && abs(v.place.lng - c.lng) < 0.001 }
        }.prefix(600)

        // Apple Maps allows about 50 lookups a minute; Vision is free and on the phone, so it goes first.
        var lookups = 0
        for (i, c) in todo.enumerated() {
            if Task.isCancelled || lookups >= 45 { break }
            stage = .scanning(done: i, of: todo.count)
            guard let cover = await Self.foodPhoto(in: c.ids) else { saved.checked.insert(c.key); continue }
            lookups += 1
            if let (place, others) = await Self.spot(at: CLLocationCoordinate2D(latitude: c.lat, longitude: c.lng)) {
                let id = place.id + "@\(Int(c.day.timeIntervalSince1970))"
                if !saved.dismissed.contains(id) && !finds.contains(where: { $0.id == id }) {
                    withAnimation(.snappy) {
                        finds.append(PhotoFind(id: id, place: place, date: c.first, assetIDs: c.ids, coverID: cover, alternatives: others, confirmed: others.isEmpty))
                    }
                }
            }
            saved.checked.insert(c.key)
            persist()
            try? await Task.sleep(for: .milliseconds(250))
        }
        stage = .done
        persist()
    }

    /// The first photo in the group that shows food or drink, judged on the phone by Vision. Looks at up to 8.
    nonisolated static func foodPhoto(in ids: [String]) async -> String? {
        let step = max(1, ids.count / 8)
        for id in stride(from: 0, to: ids.count, by: step).map({ ids[$0] }).prefix(8) {
            guard let img = await image(id, size: CGSize(width: 360, height: 360)), let cg = img.cgImage else { continue }
            let req = VNClassifyImageRequest()
            try? VNImageRequestHandler(cgImage: cg).perform([req])
            let hits = (req.results ?? []).filter { $0.confidence > 0.35 && foodLabels.contains($0.identifier) }
            if !hits.isEmpty { return id }
        }
        return nil
    }

    private nonisolated static let foodLabels: Set<String> = [
        "food", "drink", "beverage", "meal", "dish", "dessert", "baked_goods", "bread", "cake", "pastry", "cookie", "croissant",
        "coffee", "latte", "cappuccino", "espresso", "tea", "wine", "beer", "cocktail", "liquor", "juice", "smoothie", "milkshake",
        "pizza", "sushi", "sashimi", "burger", "sandwich", "salad", "soup", "pasta", "noodles", "ramen", "rice", "curry", "dumpling",
        "meat", "steak", "seafood", "fish", "shellfish", "chicken", "fries", "taco", "burrito", "ice_cream", "chocolate", "cheese",
        "egg", "breakfast", "brunch", "pancake", "waffle", "fruit", "barbecue", "kebab", "dim_sum", "tableware", "wine_glass",
        "wine_bottle", "cup", "mug", "plate", "bowl", "chopsticks", "cutlery", "restaurant", "cafe", "bar"]

    /// The food or drink spot right where a photo was taken: the nearest within ~40 m, plus the neighbours.
    static func spot(at c: CLLocationCoordinate2D) async -> (Place, [Place])? {
        let req = MKLocalPointsOfInterestRequest(center: c, radius: 60)
        req.pointOfInterestFilter = MKPointOfInterestFilter(including: [.restaurant, .cafe, .bakery, .nightlife, .brewery, .winery])
        guard let items = try? await MKLocalSearch(request: req).start().mapItems else { return nil }
        let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
        let ranked = items.filter { !Surprise.isJunk($0.name ?? "") }
            .map { ($0, $0.placemark.location?.distance(from: here) ?? 999) }
            .sorted { $0.1 < $1.1 }
        guard let best = ranked.first, best.1 <= 40 else { return nil }
        let others = ranked.dropFirst().filter { $0.1 <= best.1 + 30 }.prefix(3).map { Place(item: $0.0) }
        return (Place(item: best.0), Array(others))
    }

    func rate(_ f: PhotoFind, _ r: Rating?) {
        guard let i = finds.firstIndex(of: f) else { return }
        finds[i].rating = finds[i].rating == r ? nil : r
        persist()
    }

    var chosen: [PhotoFind] { finds.filter { $0.rating != nil } }

    /// Logs every rated find, with its first photo copied into Chili's private photo store.
    func importChosen(into store: Store) async -> Int {
        var n = 0
        for f in chosen {
            var files: [String] = []
            if let id = f.coverID ?? f.assetIDs.first, let img = await Self.image(id) { if let name = Photos.save(img) { files.append(name) } }
            let v = Visit(id: UUID().uuidString.lowercased(), place: f.place, visitDate: f.date, moment: f.place.experience.moment(at: f.date),
                          rating: f.rating ?? .solid, rank: nil, vibes: [], answers: [:], note: "", with: [], photoFiles: files)
            store.log(v, rankPosition: nil)
            n += 1
        }
        finds.removeAll { $0.rating != nil }
        persist()
        return n
    }

    static func image(_ id: String, size: CGSize = CGSize(width: 1600, height: 1600)) async -> UIImage? {
        guard let a = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        let o = PHImageRequestOptions()
        o.deliveryMode = .highQualityFormat
        o.isNetworkAccessAllowed = true
        o.resizeMode = .fast
        return await withCheckedContinuation { c in
            var resumed = false
            PHImageManager.default().requestImage(for: a, targetSize: size, contentMode: .aspectFill, options: o) { img, _ in
                guard !resumed else { return }
                resumed = true
                c.resume(returning: img)
            }
        }
    }

    private func demo(_ store: Store) {
        guard finds.isEmpty else { stage = .done; return }
        stage = .scanning(done: 0, of: 6)
        photosLooked = 4_318
        let picks = store.places.filter { !store.visited($0) } + store.places.prefix(4)
        task = Task {
            for (i, p) in picks.prefix(6).enumerated() {
                try? await Task.sleep(for: .milliseconds(Launch.has("-instant") ? 0 : 450))
                stage = .scanning(done: i + 1, of: 6)
                let d = Calendar.current.date(byAdding: .day, value: -(i * 23 + 9), to: .now)!
                withAnimation(.snappy) {
                    finds.append(PhotoFind(id: p.id + "-\(i)", place: p, date: d, assetIDs: [], rating: i == 0 ? .obsessed : i == 2 ? .goBack : nil))
                }
            }
            stage = .done
        }
    }
}

/// A photo from the library, loaded lazily.
struct LibraryPhoto: View {
    let id: String?
    let place: Place
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            if let image { Color.clear.overlay(Image(uiImage: image).resizable().scaledToFill()) }
            else { PlaceThumb(place: place, size: CGSize(width: 120, height: 120), corner: 0) }
        }
        .clipped()
        .task(id: id) {
            guard let id else { return }
            image = await PhotoImporter.image(id, size: CGSize(width: 300, height: 300))
        }
    }
}

struct PhotoImportView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var importer = PhotoImporter.shared
    @State private var importing = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    if importer.stage == .denied { denied }
                    ForEach(Array(importer.finds.enumerated()), id: \.element.id) { i, f in
                        findRow(f).staggerIn(i)
                    }
                    if importer.stage == .done && importer.finds.isEmpty {
                        Text("No new spots this time. Either you've logged everything, or you've been eating without taking photos. Respect.")
                            .font(Typo.body).foregroundStyle(.secondary)
                            .padding(18).background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 120)
            }
            .background(Theme.ground)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { importer.cancel(); dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                if !importer.chosen.isEmpty {
                    PrimaryButton(title: importing ? "Adding…" : "Add \(importer.chosen.count) to my map", icon: "plus") {
                        importing = true
                        Task {
                            let n = await importer.importChosen(into: store)
                            importing = false
                            store.banner = "\(n) \(n == 1 ? "spot" : "spots") added from your photos."
                            if importer.finds.isEmpty { dismiss() }
                        }
                    }
                    .disabled(importing)
                    .padding(.horizontal, 16).padding(.vertical, 8).background(Theme.ground)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.snappy, value: importer.chosen.count)
        }
        .onAppear { if importer.stage != .denied { importer.start(store: store) } }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your camera roll remembers.").font(Typo.display(32)).fixedSize(horizontal: false, vertical: true)
            switch importer.stage {
            case .idle, .asking:
                Text("We look at where your photos were taken, on this phone, and find the spots you ate and drank at. Nothing gets uploaded.")
                    .font(Typo.body).foregroundStyle(.secondary)
            case .scanning(let done, let of):
                HStack(spacing: 10) {
                    SDDots()
                    Text("Checking place \(done) of \(of)… \(importer.finds.count) found").font(Typo.body).foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
            case .done:
                Text("Found \(importer.finds.count) \(importer.finds.count == 1 ? "spot" : "spots") in \(importer.photosLooked.formatted()) photos. Give the ones you remember a verdict and they're on your map.")
                    .font(Typo.body).foregroundStyle(.secondary)
            case .denied:
                EmptyView()
            }
        }
        .padding(.top, 8)
    }

    private var denied: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Chili needs to see your photos for this. They stay on your phone.").font(Typo.body)
            SecondaryButton(title: "Open Settings", icon: "gear") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
        }
        .padding(18).background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func findRow(_ f: PhotoFind) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                LibraryPhoto(id: f.coverID ?? f.assetIDs.first, place: f.place)
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(f.confirmed ? f.place.name : "Somewhere around here").font(Typo.headline).lineLimit(1)
                    Text([f.date.formatted(.dateTime.day().month(.abbreviated).year()), f.place.subtitle].joined(separator: " · "))
                        .font(Typo.caption).foregroundStyle(.secondary).lineLimit(2)
                    if f.assetIDs.count > 1 { Text("\(f.assetIDs.count) photos").font(Typo.caption).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
                Menu {
                    if !f.alternatives.isEmpty {
                        Section("It was actually") {
                            ForEach(f.alternatives) { p in Button(p.name) { withAnimation(.snappy) { importer.swap(f, to: p) } } }
                        }
                    }
                    Button("Not a visit", systemImage: "xmark", role: .destructive) { importer.dismiss(f) }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold)).foregroundStyle(.secondary)
                        .frame(width: 36, height: 36).background(Theme.fill, in: Circle())
                }
                .accessibilityLabel("Wrong spot")
            }
            if !f.confirmed {
                // Several spots share this address (a mall, a hotel, a food street): ask, don't guess.
                VStack(alignment: .leading, spacing: 8) {
                    Text("A few spots are right there. Which one?").font(Typo.secondary.weight(.medium))
                    FlowLayout(spacing: 8) {
                        ForEach([f.place] + f.alternatives) { p in
                            Button { withAnimation(.snappy) { importer.confirm(f, as: p) } } label: {
                                Text(p.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .background(Theme.fill, in: Capsule()).foregroundStyle(Theme.ink)
                            }
                            .buttonStyle(.pressable)
                        }
                        Button { importer.dismiss(f) } label: {
                            Text("None, not a food visit").font(.system(size: 14, weight: .medium))
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .overlay(Capsule().strokeBorder(Theme.ink.opacity(0.15))).foregroundStyle(.secondary)
                        }
                        .buttonStyle(.pressable)
                    }
                }
            } else {
            HStack(spacing: 6) {
                ForEach(Rating.allCases) { r in
                    let on = f.rating == r
                    Button { importer.rate(f, r) } label: {
                        Text(r.short).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                            .padding(.horizontal, 4)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .foregroundStyle(on ? .white : Theme.ink)
                            .background(on ? r.color : Theme.fill, in: Capsule())
                    }
                    .buttonStyle(.pressable)
                    .sensoryFeedback(.selection, trigger: on)
                }
            }
            }
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(f.rating?.color ?? .clear, lineWidth: 2))
    }
}

/// The way in from Home.
struct PhotoImportCard: View {
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: "photo.stack.fill").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 48, height: 48).background(Theme.coffee, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("Fill your map from your photos").font(Typo.headline).foregroundStyle(Theme.ink)
                    Text("Find spots you've been, in seconds").font(Typo.secondary).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.primary)
            }
            .padding(14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        }
        .buttonStyle(.pressable)
    }
}
