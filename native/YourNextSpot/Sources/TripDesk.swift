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
    /// The calendar changed, not their mind: the same trip, fitted to it.
    var around = false
    /// Planned from what the calendar has, before they said anything.
    var offer: TripOffer?
}
/// A trip the calendar has and Chili doesn't.
struct TripOffer: Hashable { let country: String, first: TripDay, last: TripDay? }

@MainActor
final class TripDesk: ObservableObject {
    static let shared = TripDesk()
    /// The one being made. Back takes it away, and that stops the build.
    @Published var order: TripOrder?
    /// What's in the field on Trips. It's there until a trip has been made of it: going back never loses it.
    @Published var draft = "" { didSet { if draft != oldValue { UserDefaults.standard.set(draft, forKey: Self.draftKey) } } }
    private static let kept = "trip.draft."
    private static var draftKey: String { kept + (Session.shared.user?.id ?? "-") }
    /// Still there after iOS has closed Chili, for whoever is signed in.
    func recall() { if draft.isEmpty, let s = UserDefaults.standard.string(forKey: Self.draftKey), !s.isEmpty { draft = s } }
    /// "Not now" to the calendar: said once while planning. Trips itself still has the way to it.
    private static var noKey: String { kept + "noCalendar." + (Session.shared.user?.id ?? "-") }
    var noCalendar: Bool { get { UserDefaults.standard.bool(forKey: Self.noKey) } set { UserDefaults.standard.set(newValue, forKey: Self.noKey) } }
    /// The same for "What's changing?", by trip.
    var changes: [String: String] = [:]
    /// The trip is there, so what it was made of can go.
    func made(_ o: TripOrder) {
        if draft.trimmingCharacters(in: .whitespacesAndNewlines) == o.sentence { draft = "" }
        if let id = o.changes { changes[id] = nil }
    }
    /// Signed out: none of it stays on the phone.
    func reset() {
        draft = ""; changes = [:]
        for k in UserDefaults.standard.dictionaryRepresentation().keys where k.hasPrefix(Self.kept) { UserDefaults.standard.removeObject(forKey: k) }
    }

    /// Goes up when Ask hands one over: Trips opens out of the shape that fell into its tab.
    @Published private(set) var arrivals = 0
    /// Ask as it looked when it handed over: the circle opens over that, not over an empty page.
    private(set) var behind: UIImage?

    /// Goes up when the page of a trip should close, so its new version can open in its place.
    @Published private(set) var closes = 0

    /// Said on the page of one trip: that one is planned again, whichever trip comes next.
    func change(_ id: String, _ sentence: String, around: Bool = false) {
        order = nil; closes += 1
        AppRouter.shared.tab = "trips"
        Task { try? await Task.sleep(for: .seconds(0.45)); order = TripOrder(sentence: sentence, changes: id, goes: true, around: around) }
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

/// Free: one country, planned once and changed twice. More changes, and another country, are Chili Pro's: every plan costs
/// new searches. Deleting the trip doesn't give another one, and the account remembers both, so a new phone doesn't either.
/// The trip itself always stays theirs.
@MainActor
enum TripRules {
    static let changes = 2
    private static var key: String { "trip.free." + (Session.shared.user?.id ?? "-") }
    private static var redoneKey: String { "trip.redone." + (Session.shared.user?.id ?? "-") }
    /// The country their free trip went to.
    static var mine: String? { UserDefaults.standard.string(forKey: key) ?? Session.shared.user?.tripCountry }
    /// Changes made without Pro, wherever the most are known: this phone, the account, or a trip that came down from it.
    static var redone: Int {
        max(UserDefaults.standard.integer(forKey: redoneKey), Session.shared.user?.tripChanges ?? 0, BuiltTrips.shared.all.compactMap(\.redone).max() ?? 0)
    }
    static var left: Int { max(0, changes - redone) }
    static func allows(_ country: String) -> Bool { Pro.shared.works || mine == nil || (mine == country && left > 0) }

    /// A plan is finished. Says how many changes that makes, or nil with Pro (or where it isn't on sale), when nothing is counted.
    static func made(_ country: String, new: Bool) -> Int? {
        guard !Pro.shared.works else { return nil }
        if mine == nil { UserDefaults.standard.set(country, forKey: key) }
        else if new { UserDefaults.standard.set(redone + 1, forKey: redoneKey) }
        Task { await sync() }
        return redone
    }
    /// Told again whenever the account doesn't have it yet: it may have been made with no signal.
    static func sync() async {
        guard API.token != nil, let u = Session.shared.user, let c = mine else { return }
        let n = redone
        guard u.tripCountry == nil || n > (u.tripChanges ?? 0) else { return }
        struct Body: Encodable { let country: String; let changes: Int }; struct OK: Decodable {}
        _ = try? await API.call("POST", "/me/trip-country", body: Body(country: c, changes: n)) as OK
    }

    /// Under the field on Trips: what's free, and how much of it is left.
    static var line: String {
        guard let c = mine.map({ TripWords.country($0) }) else { return String(localized: "Your first trip is free, with two changes if you want them.") }
        switch left {
        case 0: return String(localized: "\(c) is yours to keep. More changes, and other trips, come with Chili Pro.")
        case 1: return String(localized: "Your free trip is \(c), with one change left. Other trips come with Chili Pro.")
        default: return String(localized: "Your free trip is \(c), with two changes left. Other trips come with Chili Pro.")
        }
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
