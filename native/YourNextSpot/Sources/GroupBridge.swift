#if !APPCLIP
import SwiftUI
import MapKit
import WidgetKit

/// The app's side of the app group: keeps the widgets' feed fresh, takes in spots shared from other apps, and
/// answers the Log a spot control.
@MainActor
final class GroupBridge {
    static let shared = GroupBridge()
    private var pending: Task<Void, Never>?

    /// Called whenever your spots change, and on every return to the app. Waits a moment so a burst of changes
    /// writes once.
    func refreshSoon(_ store: Store) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await self?.writeFeed(store)
        }
    }

    private func spot(_ p: Place, line: String, verdict: Rating?, photo: String?) -> WidgetSpot {
        WidgetSpot(id: p.id, name: p.name, line: line, kind: p.experience.rawValue, verdict: verdict?.word,
                   lat: p.lat, lng: p.lng, photo: photo)
    }

    private func detail(_ p: Place) -> String {
        [p.experience.single, p.areaName ?? p.city].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// A small JPEG of the spot's cover in the group folder, for the widgets.
    private func photo(_ p: Place, _ name: String) async -> String? {
        guard let folder = ChiliGroup.folder,
              let img = await PlaceImages.shared.image(for: p, size: CGSize(width: 400, height: 400)),
              let data = img.preparingThumbnail(of: CGSize(width: 360, height: 360))?.jpegData(compressionQuality: 0.75) else { return nil }
        try? data.write(to: folder.appendingPathComponent(name), options: .atomic)
        return name
    }

    private func writeFeed(_ store: Store) async {
        guard ChiliGroup.folder != nil, !AppConfig.demo else { return }
        let best = store.bestRatings
        let h = RightNow.hour
        // Tonight's pick, as Home makes it: the weather's own pick, your hit list here, then your favourites here.
        var pool: [Place] = []
        if let p = WeatherPicks.shared.pick(store: store)?.0 { pool.append(p) }
        for p in store.cityWants.prefix(6) where !pool.contains(p) { pool.append(p) }
        for e in Experience.allCases { for p in store.ranked(e).prefix(2) where p.cityKey == store.city.id && !pool.contains(p) { pool.append(p) } }
        let pick = pool.compactMap { p in RightNow.rank(p, hour: h).map { (p, $0) } }.min { $0.1 < $1.1 }?.0 ?? pool.first
        // Your top three: Obsessed first, then by your rankings.
        let ranked = Experience.allCases.flatMap { store.ranked($0).prefix(3) }
            .sorted { (best[$0.id]?.rawValue ?? 0) > (best[$1.id]?.rawValue ?? 0) }
        let top3 = Array(ranked.prefix(3))
        var top: [WidgetSpot] = []
        for (i, p) in top3.enumerated() { top.append(spot(p, line: detail(p), verdict: best[p.id], photo: await photo(p, "top-\(i).jpg"))) }
        var tonight: WidgetSpot?
        if let pick {
            tonight = spot(pick, line: RightNow.line(for: pick, hour: h, weather: WeatherPicks.shared.now), verdict: best[pick.id],
                           photo: await photo(pick, "tonight.jpg"))
        }
        // The whole hit list with its coordinates: the widget finds the nearest one to wherever you are.
        let hits = store.wantToGo.prefix(60).map { spot($0, line: detail($0), verdict: nil, photo: nil) }
        let kicker = h < 11 ? "This morning's pick" : h < 17 ? "Today's pick" : "Tonight's pick"
        WidgetFeed(tonight: tonight, tonightKicker: kicker, top: top, hitList: Array(hits), city: store.city.name, updated: .now).save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Spots shared into Chili from Maps, Instagram, TikTok or Safari: onto the Hit list, with Undo.
    func takeShared(_ store: Store) async {
        let waiting = ShareInbox.drain()
        guard !waiting.isEmpty else { return }
        var places: [Place] = []
        for s in waiting {
            var item: MKMapItem?
            if let raw = s.mapItemID, let id = MKMapItem.Identifier(rawValue: raw) {
                item = try? await MKMapItemRequest(mapItemIdentifier: id).mapItem
            }
            if item == nil {
                let r = MKLocalSearch.Request()
                r.naturalLanguageQuery = s.name
                r.region = MKCoordinateRegion(center: .init(latitude: s.lat, longitude: s.lng), latitudinalMeters: 600, longitudinalMeters: 600)
                r.resultTypes = .pointOfInterest
                item = try? await MKLocalSearch(request: r).start().mapItems.first
            }
            if let item { places.append(Place(item: item)) }
        }
        let new = places.filter { !store.isSaved($0) }
        guard !new.isEmpty else { return }
        store.undoable(new.count == 1 ? "Added \(new[0].name) to your Hit list" : "Added \(new.count) spots to your Hit list") {
            for p in new.reversed() { store.setHitList(p, on: true) }
        }
    }

    /// The Log a spot control ran: open search.
    func answerControl() {
        guard let d = ChiliGroup.defaults, let t = d.object(forKey: "open.log") as? Double else { return }
        d.removeObject(forKey: "open.log")
        if Date.now.timeIntervalSince1970 - t < 60 { AppRouter.shared.openSearch = true }
    }
}
#endif
