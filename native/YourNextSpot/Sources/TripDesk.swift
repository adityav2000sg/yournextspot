#if !APPCLIP
import SwiftUI

// MARK: - A trip asked for, in Ask or in Trips, on its way to being built in the Trips tab

struct TripOrder: Identifiable, Hashable {
    let id = UUID()
    var sentence: String
    /// The trip this changes. Nil: a new one, unless the sentence says otherwise.
    var changes: String?
    /// Asked for in one go: built as soon as nothing is left to ask, with no "Is this right?" in between.
    var goes = false
}

@MainActor
final class TripDesk: ObservableObject {
    static let shared = TripDesk()
    /// The one being made. Back takes it away, and that stops the build.
    @Published var order: TripOrder?
    /// Goes up when Ask hands one over: Trips opens out of the shape that fell into its tab.
    @Published private(set) var arrivals = 0
    /// Ask as it looked when it handed over: the circle opens over that, not over an empty page.
    private(set) var behind: UIImage?

    /// Goes up when the page of a trip should close, so its new version can open in its place.
    @Published private(set) var closes = 0

    /// Said on the page of one trip: that one is planned again, whichever trip comes next.
    func change(_ id: String, _ sentence: String) {
        order = nil; closes += 1
        AppRouter.shared.tab = "trips"
        Task { try? await Task.sleep(for: .seconds(0.45)); order = TripOrder(sentence: sentence, changes: id, goes: true) }
    }

    /// Out of Ask.
    func take(_ sentence: String) {
        behind = Self.picture()
        Task { try? await Task.sleep(for: .seconds(1.5)); behind = nil }
        // Already open when the tab does: nothing slides in inside the circle.
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { order = TripOrder(sentence: sentence, changes: TripRules.isChange(sentence) ? BuiltTrips.shared.next?.id : nil, goes: true) }
        arrivals += 1
        AppRouter.shared.tab = "trips"
    }
    /// The page on screen, without the bar.
    private static func picture() -> UIImage? {
        func bar(_ c: UIViewController?) -> UITabBarController? {
            guard let c else { return nil }
            return c as? UITabBarController ?? c.children.lazy.compactMap { bar($0) }.first
        }
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        guard let v = bar(window?.rootViewController)?.selectedViewController?.view, v.bounds.width > 0 else { return nil }
        return UIGraphicsImageRenderer(bounds: v.bounds).image { _ in v.drawHierarchy(in: v.bounds, afterScreenUpdates: false) }
    }
}

/// Free: one country, planned again as often as they like. Another country is Chili Pro's. Deleting the trip doesn't
/// give another one, and the account remembers it, so a new phone doesn't either.
@MainActor
enum TripRules {
    private static var key: String { "trip.free." + (Session.shared.user?.id ?? "-") }
    /// The country their free trip went to.
    static var mine: String? { UserDefaults.standard.string(forKey: key) ?? Session.shared.user?.tripCountry }
    static func allows(_ country: String) -> Bool { Pro.shared.active || mine == nil || mine == country }

    static func made(_ country: String) {
        guard !Pro.shared.active, mine == nil else { return }
        UserDefaults.standard.set(country, forKey: key)
        Task { await sync() }
    }
    /// Told again whenever the account doesn't have it yet: it may have been made with no signal.
    static func sync() async {
        guard API.token != nil, let u = Session.shared.user, u.tripCountry == nil, let c = UserDefaults.standard.string(forKey: key) else { return }
        struct Body: Encodable { let country: String }; struct OK: Decodable {}
        _ = try? await API.call("POST", "/me/trip-country", body: Body(country: c)) as OK
    }

    /// "Actually no, redo the trip", "I've changed my itinerary", "make it five days instead".
    nonisolated static func isChange(_ s: String) -> Bool {
        let t = " " + TripCities.fold(s) + " "
        func has(_ w: [String]) -> Bool { w.contains { t.contains($0) } }
        if has([" redo ", " replan ", " rehaz ", " rehacer ", " refaz ", " refazer ", " przerob "]) { return true }
        return has([" change", " again ", " instead ", " different ", " make it ", " cambi", " otra vez ", " de nuevo ", " en vez ", " mud", " de novo ", " outra vez ", " em vez ", " zmien", " zmian", " jeszcze raz ", " zamiast "])
            && has([" trip ", " itinerary ", " plan ", " plans ", " dates ", " days ", " nights ", " viaje ", " itinerario ", " planes ", " fechas ", " dias ", " noches ", " viagem ", " planos ", " datas ", " noites ", " podroz", " wyjazd", " plany ", " daty ", " dni ", " nocy ", " itinerar"])
    }
    /// Other days than now, with no word for the trip.
    nonisolated static func isInstead(_ s: String) -> Bool {
        let t = " " + TripCities.fold(s) + " "
        return [" instead ", " en vez ", " en su lugar ", " em vez ", " zamiast "].contains { t.contains($0) }
    }
    /// Said without the server: only what is plainly about going somewhere.
    nonisolated static func isTrip(_ s: String) -> Bool {
        let t = " " + TripCities.fold(s) + " "
        return [" food trip", " a trip ", " the trip ", " my trip ", " going to ", " flying to ", " un viaje ", " mi viaje ", " viajo a ", " voy a ir a ", " uma viagem ", " a viagem ", " a minha viagem ", " minha viagem ", " vou para ", " vou a ", " jade do ", " lece do ", " podroz", " wyjazd"].contains { t.contains($0) }
    }
}

extension BuiltTrips {
    /// The next trip, or the one they're on.
    var next: BuiltTrip? {
        coming.first
    }
    /// Still to come or under way, soonest first.
    var coming: [BuiltTrip] { let today = TripDay(.now, .current); return all.filter { $0.cancelled == nil && $0.last >= today }.sorted { $0.first < $1.first } }
    /// Been and back, the latest first.
    var finished: [BuiltTrip] { let today = TripDay(.now, .current); return all.filter { $0.cancelled == nil && $0.last < today }.sorted { $0.first > $1.first } }
    var cancelled: [BuiltTrip] { all.filter { $0.cancelled != nil }.sorted { $0.cancelled! > $1.cancelled! } }
}
#endif
