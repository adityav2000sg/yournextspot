import SwiftUI
import CoreLocation
import MapKit
import UserNotifications

// MARK: - Walk-past nudges

/// "Burnt Ends is right here": a heads-up when you walk near a spot on your hit list.
///
/// The phone does all the watching. iOS lets an app watch 20 places at a time, so we watch the 19 saved spots
/// nearest to you and swap them as you move (significant location changes wake us for that, and also tell
/// travel mode when you've landed somewhere new). Nothing about where you are is sent to our server.
///
/// Manners: at most one nudge every 3 hours, the same place at most once a fortnight, only at sensible hours for
/// the kind of place, and "Not today" quiets that place for a week.
@MainActor
final class WalkPast: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = WalkPast()

    private let manager = CLLocationManager()
    @Published private(set) var enabled = UserDefaults.standard.bool(forKey: "walkPast")
    @Published private(set) var status: CLAuthorizationStatus = .notDetermined
    private var wantsAlways = false

    private static let prefix = "walk:"
    private static let radius: CLLocationDistance = 150

    override init() {
        super.init()
        manager.delegate = self
        status = manager.authorizationStatus
    }

    /// At launch (including when iOS relaunches us in the background for a region or a big move).
    func wake() {
        #if APPCLIP
        return
        #endif
        if enabled, manager.authorizationStatus == .authorizedAlways {
            manager.startMonitoringSignificantLocationChanges()
            manager.startMonitoringVisits()
        }
    }

    var needsSettings: Bool { enabled && (status == .denied || status == .restricted || status == .authorizedWhenInUse) }

    func setEnabled(_ on: Bool) {
        #if APPCLIP
        return   // the App Clip plays a Showdown and nothing else: no background location
        #else
        enabled = on
        UserDefaults.standard.set(on, forKey: "walkPast")
        if on {
            Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) }
            switch manager.authorizationStatus {
            case .notDetermined: wantsAlways = true; manager.requestWhenInUseAuthorization()
            case .authorizedWhenInUse: wantsAlways = true; manager.requestAlwaysAuthorization()
            case .authorizedAlways: start()
            default: break
            }
        } else {
            manager.stopMonitoringSignificantLocationChanges()
            manager.stopMonitoringVisits()
            for r in manager.monitoredRegions where r.identifier.hasPrefix(Self.prefix) { manager.stopMonitoring(for: r) }
        }
        #endif
    }

    private func start() {
        #if !APPCLIP
        manager.startMonitoringSignificantLocationChanges()
        // iOS tells us when you've settled somewhere: if it's a restaurant, café or bar, "How was it?" follows.
        manager.startMonitoringVisits()
        refreshRegions(around: manager.location)
        #endif
    }

    func snooze(_ placeID: String) {
        UserDefaults.standard.set(Date.now.addingTimeInterval(7 * 86400), forKey: "walk-snooze-" + placeID)
    }

    // MARK: What to watch

    private static var file: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d.appendingPathComponent("walk-places.json")
    }

    private var cache: [Place]?
    private func saved() -> [Place] {
        if let cache { return cache }
        let list = (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode([Place].self, from: $0) } ?? []
        cache = list
        return list
    }

    /// Keeps what we watch in step with your hit list and lists (minus anywhere you've already been), plus your
    /// old favourites in other cities, which only matter when you're back there.
    func sync(_ store: Store) {
        let saved = store.places.filter { store.isSaved($0) && !store.visited($0) }
        var favourites: [Place] = []
        if let home = Social.home(store) {
            let centre = CLLocation(latitude: home.lat, longitude: home.lng)
            var seen = Set<String>()
            for v in store.visits where seen.insert(v.place.id).inserted && v.rating.rawValue >= Rating.goBack.rawValue {
                if CLLocation(latitude: v.place.lat, longitude: v.place.lng).distance(from: centre) > 50_000 { favourites.append(v.place) }
            }
        }
        let places = (saved + favourites).filter { $0.lat != 0 || $0.lng != 0 }
        cache = places
        if let data = try? JSONEncoder().encode(places) { try? data.write(to: Self.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
        refreshRegions(around: manager.location)
    }

    private func refreshRegions(around here: CLLocation?) {
        #if APPCLIP
        return
        #else
        guard enabled, manager.authorizationStatus == .authorizedAlways,
              CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        var all = saved()
        if let here {
            all = all.map { ($0, here.distance(from: CLLocation(latitude: $0.lat, longitude: $0.lng))) }
                .filter { $0.1 < 40_000 }.sorted { $0.1 < $1.1 }.map(\.0)
        }
        let chosen = Array(all.prefix(19))
        let want = Set(chosen.map { Self.prefix + $0.id })
        for r in manager.monitoredRegions where r.identifier.hasPrefix(Self.prefix) && !want.contains(r.identifier) {
            manager.stopMonitoring(for: r)
        }
        // Regions from older builds didn't watch for leaving: set those up again.
        let have = Set(manager.monitoredRegions.filter { $0.notifyOnExit }.map(\.identifier))
        for p in chosen where !have.contains(Self.prefix + p.id) {
            let r = CLCircularRegion(center: p.coordinate, radius: Self.radius, identifier: Self.prefix + p.id)
            r.notifyOnEntry = true
            r.notifyOnExit = true
            manager.startMonitoring(for: r)
        }
        #endif
    }

    // MARK: When you walk past

    /// Hours that make sense for each kind of place.
    private static func sensibleHour(_ e: Experience, _ h: Int) -> Bool {
        switch e {
        case .coffee: h >= 7 && h < 17
        case .restaurant: h >= 10 && h < 22
        case .bar: h >= 16 && h < 24
        }
    }

    private func entered(_ id: String) async {
        guard enabled, id.hasPrefix(Self.prefix) else { return }
        let pid = String(id.dropFirst(Self.prefix.count))
        guard let p = saved().first(where: { $0.id == pid }) else { return }
        let store = Store.shared
        let d = UserDefaults.standard, now = Date.now
        let goodHour = Self.sensibleHour(p.experience, Calendar.current.component(.hour, from: now))
        let bg = UIApplication.shared.beginBackgroundTask(withName: "walk-past")
        defer { UIApplication.shared.endBackgroundTask(bg) }

        // Still here in 45 minutes? Then you went in: ask how it was (once a fortnight per place).
        if goodHour, Notify.enabled(.howWasIt) {
            let lastDwell = d.object(forKey: "dwell-last-" + pid) as? Date
            if lastDwell.map({ now.timeIntervalSince($0) > 14 * 86400 }) ?? true {
                d.set(now, forKey: "dwell-last-" + pid)
                NotificationArt.scheduleDwell(p)
            }
        }

        if let until = d.object(forKey: "walk-snooze-" + pid) as? Date, until > now { return }
        if let any = d.object(forKey: "walk-last") as? Date, now.timeIntervalSince(any) < 3 * 3600 { return }
        guard goodHour else { return }
        let metres = manager.location.map { $0.distance(from: CLLocation(latitude: p.lat, longitude: p.lng)) }

        let history = store.visits(at: p)
        if let latest = history.first {
            // An old favourite: only away from home, only if it's been 60+ days, once a month.
            guard Notify.mayPost(.favourites), latest.rating.rawValue >= Rating.goBack.rawValue,
                  now.timeIntervalSince(latest.visitDate) > 60 * 86400 else { return }
            if let last = d.object(forKey: "walk-last-" + pid) as? Date, now.timeIntervalSince(last) < 30 * 86400 { return }
            if let home = Social.home(store), let here = manager.location,
               here.distance(from: CLLocation(latitude: home.lat, longitude: home.lng)) < 50_000 { return }
            d.set(now, forKey: "walk-last-" + pid)
            d.set(now, forKey: "walk-last")
            await NotificationArt.postFavourite(p, rating: latest.rating, lastVisit: latest.visitDate, metres: metres)
            Notify.didPost(.favourites)
        } else {
            guard Notify.mayPost(.walkPast) else { return }
            if let last = d.object(forKey: "walk-last-" + pid) as? Date, now.timeIntervalSince(last) < 14 * 86400 { return }
            d.set(now, forKey: "walk-last-" + pid)
            d.set(now, forKey: "walk-last")
            await NotificationArt.postWalkPast(p, metres: metres, savedOn: nil)
            Notify.didPost(.walkPast)
        }
    }

    // MARK: Settled somewhere: "How was it?"

    /// iOS says you arrived somewhere. If it's a restaurant, café or bar (within 50 m), ask how it was 45 minutes
    /// after you got there. Leaving within 20 minutes takes the question back (you walked through, or it was full).
    private func arrived(at visit: CLVisit) async {
        guard enabled, Notify.enabled(.howWasIt), visit.horizontalAccuracy < 120 else { return }
        let d = UserDefaults.standard
        if visit.departureDate != .distantFuture {
            if let id = d.string(forKey: "visit-dwell-place"), visit.departureDate.timeIntervalSince(visit.arrivalDate) < 20 * 60 {
                NotificationArt.cancelDwell(id)
            }
            return
        }
        let here = CLLocation(latitude: visit.coordinate.latitude, longitude: visit.coordinate.longitude)
        let req = MKLocalPointsOfInterestRequest(center: visit.coordinate, radius: 60)
        req.pointOfInterestFilter = PlaceSearch.nearFilter
        guard let items = try? await MKLocalSearch(request: req).start().mapItems,
              let item = items.compactMap({ i -> (MKMapItem, Double)? in
                  guard let l = i.placemark.location else { return nil }
                  return (i, l.distance(from: here))
              }).filter({ $0.1 <= 50 }).min(by: { $0.1 < $1.1 })?.0 else { return }
        let p = Place(item: item)
        guard Self.sensibleHour(p.experience, Calendar.current.component(.hour, from: visit.arrivalDate)) else { return }
        // Already logged today, or asked about this spot in the last fortnight: leave it.
        if Store.shared.visits.contains(where: { $0.place.id == p.id && Calendar.current.isDateInToday($0.visitDate) }) { return }
        if let last = d.object(forKey: "dwell-last-" + p.id) as? Date, Date.now.timeIntervalSince(last) < 14 * 86400 { return }
        d.set(Date.now, forKey: "dwell-last-" + p.id)
        d.set(p.id, forKey: "visit-dwell-place")
        let wait = max(60, visit.arrivalDate.addingTimeInterval(45 * 60).timeIntervalSinceNow)
        NotificationArt.scheduleDwell(p, after: wait)
        // This one names the place, so today's plain evening check-in stands down.
        CheckIn.standDown(today: Date.now.addingTimeInterval(wait))
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManager(_ m: CLLocationManager, didVisit visit: CLVisit) {
        Task { @MainActor in
            let bg = UIApplication.shared.beginBackgroundTask(withName: "visit")
            await self.arrived(at: visit)
            UIApplication.shared.endBackgroundTask(bg)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        let s = m.authorizationStatus
        Task { @MainActor in
            self.status = s
            guard self.enabled else { return }
            #if !APPCLIP
            if s == .authorizedWhenInUse, self.wantsAlways {
                self.wantsAlways = false
                self.manager.requestAlwaysAuthorization()
                return
            }
            #endif
            if s == .authorizedAlways {
                self.start()
            }
        }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last else { return }
        Task { @MainActor in
            self.refreshRegions(around: l)
            await Social.shared.checkCity(l, notify: true)
        }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didEnterRegion region: CLRegion) {
        let id = region.identifier
        Task { @MainActor in await self.entered(id) }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didExitRegion region: CLRegion) {
        let id = region.identifier
        guard id.hasPrefix("walk:") else { return }
        Task { @MainActor in NotificationArt.cancelDwell(String(id.dropFirst(5))) }
    }

    nonisolated func locationManager(_ m: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error) {}
    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {}
}

// MARK: - Settings row and Home primer

struct WalkPastSettings: View {
    @ObservedObject private var walk = WalkPast.shared
    var body: some View {
        Section {
            Toggle("Smart nudges", isOn: Binding(get: { walk.enabled }, set: { walk.setEnabled($0) }))
                .tint(Theme.primary)
            if walk.needsSettings {
                Button("Allow location “Always” in Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .foregroundStyle(Theme.primaryText)
            }
        } header: { Text("Nudges") } footer: {
            Text("How was it? after you've settled into a restaurant, café or bar. A heads-up when you're steps from a spot on your hit list or an old favourite in another city, and a hello when you land somewhere new. Your phone does the watching; where you are never leaves it.")
        }
    }
}

/// A one-time invitation on Home, once you have a few saved spots.
struct WalkPastPrimer: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var walk = WalkPast.shared
    @AppStorage("walkPastPrimerDismissed") private var dismissed = false
    @State private var leaving = false
    var body: some View {
        if !walk.enabled && !dismissed && !leaving && (store.spotCount >= 1 || store.wantToGo.count >= 3) && !AppConfig.demo {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "location.north.circle.fill").scaledFont(26, cap: 1.35).foregroundStyle(Theme.primaryText)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Let Chili do the remembering").font(Typo.headline)
                    Text("After you've been somewhere, a nudge to rate it. Near a hit-list spot, a heads-up. Your location stays on your phone.")
                        .font(Typo.secondary).foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Button { walk.setEnabled(true) } label: {
                            Text("Turn on").font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.onPrimary)
                                .padding(.horizontal, 16).frame(height: 34).emberFill(Capsule())
                        }
                        Button("Not now") { withAnimation(.smooth(duration: 0.35)) { leaving = true } completion: { dismissed = true } }
                            .font(Typo.secondary).foregroundStyle(.secondary)
                    }
                    .padding(.top, 4)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .glass(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
        }
    }
}
