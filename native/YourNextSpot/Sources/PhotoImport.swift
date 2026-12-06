import SwiftUI
import Photos
import MapKit

// MARK: - Fill your map from your camera roll
//
// Looks at where your photos were taken (on this phone, nothing is uploaded), groups them by place
// and day, and asks Apple Maps what food or drink spot was there. You rate the ones you want and
// they land on your map, each with its best photo.

struct PhotoFind: Identifiable, Hashable {
    let id: String
    var place: Place
    let date: Date
    let assetIDs: [String]
    var rating: Rating? = nil
    static func == (a: PhotoFind, b: PhotoFind) -> Bool { a.id == b.id && a.rating == b.rating }
    func hash(into h: inout Hasher) { h.combine(id) }
}

@MainActor
final class PhotoImporter: ObservableObject {
    enum Stage: Equatable { case idle, asking, denied, scanning(done: Int, of: Int), done }
    @Published var stage: Stage = .idle
    @Published var finds: [PhotoFind] = []
    @Published var photosLooked = 0

    private var task: Task<Void, Never>?

    func start(store: Store) {
        if AppConfig.demo { demo(store); return }
        stage = .asking
        task = Task {
            let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            guard status == .authorized || status == .limited else { stage = .denied; return }
            await scan(store: store)
        }
    }

    func cancel() { task?.cancel() }

    private struct Cluster { var lat: Double; var lng: Double; var day: Date; var ids: [String]; var first: Date }

    private func scan(store: Store) async {
        // The last two years of photos with a location.
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let since = Calendar.current.date(byAdding: .year, value: -2, to: .now)!
        opts.predicate = NSPredicate(format: "mediaType == %d AND creationDate > %@", PHAssetMediaType.image.rawValue, since as NSDate)
        let assets = PHAsset.fetchAssets(with: opts)

        var clusters: [Cluster] = []
        let cal = Calendar.current
        assets.enumerateObjects { a, _, _ in
            guard let loc = a.location, let d = a.creationDate, loc.horizontalAccuracy < 120 else { return }
            let day = cal.startOfDay(for: d)
            let c = loc.coordinate
            if let i = clusters.lastIndex(where: { $0.day == day && abs($0.lat - c.latitude) < 0.0006 && abs($0.lng - c.longitude) < 0.0006 }) {
                clusters[i].ids.append(a.localIdentifier)
                clusters[i].first = min(clusters[i].first, d)
            } else {
                clusters.append(Cluster(lat: c.latitude, lng: c.longitude, day: day, ids: [a.localIdentifier], first: d))
            }
        }
        photosLooked = assets.count

        // Skip spots you've already logged that day.
        let logged = store.visits
        let fresh = clusters.filter { c in
            !logged.contains { v in cal.isDate(v.visitDate, inSameDayAs: c.day) && abs(v.place.lat - c.lat) < 0.001 && abs(v.place.lng - c.lng) < 0.001 }
        }
        // Apple Maps allows about 50 lookups a minute, so look at the most recent 45 places.
        let todo = Array(fresh.prefix(45))
        var seen = Set<String>()
        for (i, c) in todo.enumerated() {
            if Task.isCancelled { return }
            stage = .scanning(done: i, of: todo.count)
            if let place = await Self.spot(at: CLLocationCoordinate2D(latitude: c.lat, longitude: c.lng)),
               seen.insert(place.id + "|\(c.day.timeIntervalSince1970)").inserted {
                withAnimation(.snappy) {
                    finds.append(PhotoFind(id: place.id + "@\(Int(c.day.timeIntervalSince1970))", place: place, date: c.first, assetIDs: c.ids))
                }
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        stage = .done
    }

    /// The food or drink spot right where a photo was taken, if there is one.
    static func spot(at c: CLLocationCoordinate2D) async -> Place? {
        let req = MKLocalPointsOfInterestRequest(center: c, radius: 45)
        req.pointOfInterestFilter = MKPointOfInterestFilter(including: [.restaurant, .cafe, .bakery, .nightlife, .brewery, .winery])
        guard let items = try? await MKLocalSearch(request: req).start().mapItems, !items.isEmpty else { return nil }
        let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
        let best = items.min { ($0.placemark.location?.distance(from: here) ?? 999) < ($1.placemark.location?.distance(from: here) ?? 999) }
        return best.map(Place.init(item:))
    }

    func rate(_ f: PhotoFind, _ r: Rating?) {
        guard let i = finds.firstIndex(of: f) else { return }
        finds[i].rating = finds[i].rating == r ? nil : r
    }

    var chosen: [PhotoFind] { finds.filter { $0.rating != nil } }

    /// Logs every rated find, with its first photo copied into Chili's private photo store.
    func importChosen(into store: Store) async -> Int {
        var n = 0
        for f in chosen {
            var files: [String] = []
            if let id = f.assetIDs.first, let img = await Self.image(id) { if let name = Photos.save(img) { files.append(name) } }
            let v = Visit(id: UUID().uuidString.lowercased(), place: f.place, visitDate: f.date, moment: f.place.experience.moment(at: f.date),
                          rating: f.rating ?? .solid, rank: nil, vibes: [], answers: [:], note: "", with: [], photoFiles: files)
            store.log(v, rankPosition: nil)
            n += 1
        }
        finds.removeAll { $0.rating != nil }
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
    @StateObject private var importer = PhotoImporter()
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
        .onAppear { if importer.stage == .idle { importer.start(store: store) } }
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
                LibraryPhoto(id: f.assetIDs.first, place: f.place)
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(f.place.name).font(Typo.headline).lineLimit(1)
                    Text([f.date.formatted(.dateTime.day().month(.abbreviated).year()), f.place.subtitle].joined(separator: " · "))
                        .font(Typo.caption).foregroundStyle(.secondary).lineLimit(1)
                    if f.assetIDs.count > 1 { Text("\(f.assetIDs.count) photos").font(Typo.caption).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 6) {
                ForEach(Rating.allCases) { r in
                    let on = f.rating == r
                    Button { importer.rate(f, r) } label: {
                        Text(r.short).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .foregroundStyle(on ? .white : Theme.ink)
                            .background(on ? r.color : Theme.fill, in: Capsule())
                    }
                    .buttonStyle(.pressable)
                    .sensoryFeedback(.selection, trigger: on)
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
