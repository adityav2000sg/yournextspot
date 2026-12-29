import SwiftUI
import CoreLocation

// MARK: - Q7: "From Priya". Who put a spot on your Hit list, kept on this phone (the server's lists have no field for it).

@MainActor
final class WantReasons: ObservableObject {
    static let shared = WantReasons()
    private static let key = "wantReasons"
    /// Place id → the friend's first name.
    @Published private(set) var from: [String: String]

    private init() {
        from = (UserDefaults.standard.dictionary(forKey: Self.key) as? [String: String]) ?? [:]
        #if DEBUG
        // Screenshots: the first two Hit list spots came from friends.
        if Launch.has("-wantFrom"), AppConfig.demo {
            for (p, n) in zip(Store.shared.wantToGo.prefix(2), ["Priya", "Arjun"]) { from[p.id] = n }
        }
        #endif
    }

    /// "From Priya", or nil when it wasn't a friend's visit that put it there.
    func reason(_ p: Place) -> String? { from[p.id].map { String(localized: "From \($0)") } }

    func set(_ id: String, friend: String?) {
        guard from[id] != friend else { return }
        from[id] = friend
        UserDefaults.standard.set(from, forKey: Self.key)
    }

    static func first(_ name: String) -> String { name.split(separator: " ").first.map(String.init) ?? name }
}

extension Store {
    /// One tap on a friend's visit: the place goes on your Hit list (with Undo), and the row says who it's from.
    func wantFrom(_ v: FriendVisit) {
        let on = wantToGo.contains(v.place)
        undoable(on ? String(localized: "Took \(v.place.name) off your Hit list") : String(localized: "Added \(v.place.name) to your Hit list, from \(WantReasons.first(v.friend.name))")) {
            setHitList(v.place, on: !on)
        }
        if !on { WantReasons.shared.set(v.place.id, friend: WantReasons.first(v.friend.name)) }
    }
}

extension SwipeAction {
    /// A friend's visit, swiped: onto your Hit list (or off it), from them.
    @MainActor static func iWantToGo(_ v: FriendVisit, store: Store) -> SwipeAction {
        let on = store.wantToGo.contains(v.place)
        return SwipeAction(title: on ? String(localized: "Saved") : String(localized: "I want to go"), icon: on ? "bookmark.slash" : "bookmark", tint: Ember.emberLo) { store.wantFrom(v) }
    }
}

// MARK: - Q5: Open now and Nearest, for the Hit list and every list

enum WantNow {
    /// Open now, from hours already on the phone. Unknown hours aren't open as far as this filter knows.
    @MainActor static func isOpen(_ p: Place) -> Bool { RightNow.today(p) == .open }

    static func metres(_ p: Place, from here: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: p.lat, longitude: p.lng).distance(from: CLLocation(latitude: here.latitude, longitude: here.longitude))
    }

    /// Fetches hours for the spots that don't have any yet, nearest first, a few at a time; `tick` runs as they land.
    @MainActor static func loadHours(_ places: [Place], near here: CLLocationCoordinate2D?, limit: Int = 40, tick: @escaping @MainActor () -> Void) async {
        // Each spot's hours are read on its own city's clock.
        for p in Dictionary(grouping: places, by: \.cityKey).values.compactMap(\.first) { _ = await CityClock.known(p) }
        tick()
        var todo = places.filter { PlaceInfoStore.shared.cached($0) == nil }
        if let here { todo.sort { metres($0, from: here) < metres($1, from: here) } }
        todo = Array(todo.prefix(limit))
        var i = 0
        while i < todo.count, !Task.isCancelled {
            let batch = todo[i..<min(i + 4, todo.count)]
            await withTaskGroup(of: Void.self) { g in
                for p in batch { g.addTask { @MainActor in _ = await PlaceInfoStore.shared.info(for: p) } }
            }
            tick()
            i += 4
        }
    }
}

/// The two controls over a list: Open now and Nearest. Plain chips, side by side.
struct WantNowBar: View {
    @Binding var openNow: Bool
    @Binding var nearest: Bool
    /// "Where now?" in front, on the Hit list: both at once, one tap.
    var whereNow = false
    var body: some View {
        FlowLayout(spacing: 8) {
            if whereNow {
                let both = openNow && nearest
                Button { withAnimation(Weight.fade) { openNow = !both; nearest = !both } } label: { Chip(text: String(localized: "Where now?"), selected: both) }
                    .buttonStyle(.pressable)
                    .accessibilityAddTraits(both ? .isSelected : [])
                    .accessibilityHint("Shows your Hit list spots that are open now, nearest first")
            }
            Button { withAnimation(Weight.fade) { openNow.toggle() } } label: { Chip(text: String(localized: "Open now"), selected: openNow) }
                .buttonStyle(.pressable)
                .accessibilityAddTraits(openNow ? .isSelected : [])
            Button { withAnimation(Weight.fade) { nearest.toggle() } } label: { Chip(text: String(localized: "Nearest first"), selected: nearest) }
                .buttonStyle(.pressable)
                .accessibilityAddTraits(nearest ? .isSelected : [])
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sensoryFeedback(.selection, trigger: openNow)
        .sensoryFeedback(.selection, trigger: nearest)
    }
}
