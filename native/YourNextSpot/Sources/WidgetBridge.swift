#if !APPCLIP
import Combine
import SwiftUI
import WidgetKit

/// Keeps the Home Screen widgets' feed in step with your hit list and your friends' visits.
@MainActor
final class WidgetBridge {
    static let shared = WidgetBridge()
    private var watching: Set<AnyCancellable> = []
    private var last: WidgetFeed?
    private var writing: Task<Void, Never>?

    func start() {
        guard watching.isEmpty else { return }
        Publishers.Merge(Store.shared.objectWillChange.map { _ in () },
                         NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification).map { _ in () })
            .debounce(for: .seconds(3), scheduler: RunLoop.main)
            .sink { [weak self] in self?.refresh() }
            .store(in: &watching)
    }

    private func refresh() {
        writing?.cancel()
        writing = Task { await write() }
    }

    /// Sign-out: the last person's spots and friends leave the Home Screen at once.
    func wipe() {
        writing?.cancel()
        last = nil
        WidgetFeed().save()
        if let dir = ChiliGroup.folder {
            for i in 0..<3 { for n in ["next", "find"] { try? FileManager.default.removeItem(at: dir.appendingPathComponent("widget-\(n)-\(i).jpg")) } }
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func line(_ p: Place) -> String { [loc(p.realCuisine ?? p.experience.single), p.areaName ?? p.cityName].filter { !$0.isEmpty }.joined(separator: " · ") }

    private func write() async {
        guard ChiliGroup.folder != nil else { return }
        let store = Store.shared, h = RightNow.hour
        // The right kind for the hour first, shut ones out; the widget itself puts the nearest first.
        let open = store.cityWants.filter { !ClosedPlaces.shared.isClosed($0) }
        let wants = (open.isEmpty ? store.wantToGo : open).enumerated()
            .sorted { (RightNow.rank($0.element, hour: h) ?? 99, $0.offset) < (RightNow.rank($1.element, hour: h) ?? 99, $1.offset) }.map(\.element)
        var seen = Set<String>()
        let finds = store.friendVisits.sorted { $0.createdAt > $1.createdAt }
            .filter { $0.rating.rawValue >= Rating.solid.rawValue && seen.insert(Outlet.key($0.place)).inserted }
        var feed = WidgetFeed()
        feed.next = wants.prefix(12).map { WidgetSpot(id: $0.id, name: $0.name, line: line($0), kind: $0.experience.rawValue, lat: $0.lat, lng: $0.lng) }
        feed.finds = finds.prefix(3).map { v in
            WidgetSpot(id: v.place.id, name: v.place.name, line: line(v.place), kind: v.place.experience.rawValue, lat: v.place.lat, lng: v.place.lng,
                       who: v.friend.name.split(separator: " ").first.map(String.init) ?? v.friend.name, verdict: v.rating.word, rating: v.rating.rawValue)
        }
        guard feed != last else { return }
        last = feed
        for (i, p) in wants.prefix(3).enumerated() { (feed.next[i].photo, feed.next[i].credit) = await photo(p, "widget-next-\(i).jpg") }
        for (i, v) in finds.prefix(3).enumerated() { (feed.finds[i].photo, feed.finds[i].credit) = await photo(v.place, "widget-find-\(i).jpg") }
        guard !Task.isCancelled else { last = nil; return }
        feed.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// A small copy of the spot's picture for the widget. A street view or a map isn't worth the space.
    private func photo(_ p: Place, _ name: String) async -> (String?, String?) {
        let size = CGSize(width: 160, height: 160)
        guard let dir = ChiliGroup.folder, let img = await PlaceImages.shared.image(for: p, size: size) else { return (nil, nil) }
        let from = PlaceImages.shared.source(p, size: size)
        guard PlaceImages.isReal(from), let d = img.preparingThumbnail(of: CGSize(width: 480, height: 480 * img.size.height / max(1, img.size.width)))?.jpegData(compressionQuality: 0.8),
              (try? d.write(to: dir.appendingPathComponent(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil else { return (nil, nil) }
        return (name, from == .google ? "Google" : nil)
    }
}
#endif
