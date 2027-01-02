import AppIntents
import SwiftUI
import MapKit
#if canImport(VisualIntelligence)
import VisualIntelligence
#endif

// MARK: - Siri, Shortcuts, Spotlight and Visual Intelligence

struct SpotEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Spot"
    static var defaultQuery = SpotQuery()

    var id: String
    var name: String
    var subtitle: String
    var placeJSON: Data

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(subtitle)", image: .init(systemName: "fork.knife"))
    }

    init(_ p: Place) {
        id = p.id; name = p.name
        subtitle = p.subtitle
        placeJSON = (try? JSONEncoder().encode(p)) ?? Data()
    }
    var place: Place? { try? JSONDecoder().decode(Place.self, from: placeJSON) }
}

struct SpotQuery: EntityStringQuery {
    @MainActor func entities(for identifiers: [String]) async throws -> [SpotEntity] {
        identifiers.compactMap { Store.shared.place($0) }.map(SpotEntity.init)
    }
    @MainActor func entities(matching string: String) async throws -> [SpotEntity] {
        let q = string.lowercased()
        return Store.shared.places.filter { $0.name.lowercased().contains(q) || $0.cuisine.lowercased().contains(q) }.prefix(10).map(SpotEntity.init)
    }
    @MainActor func suggestedEntities() async throws -> [SpotEntity] {
        Array(Store.shared.wantToGo.prefix(5) + Store.shared.visits.map(\.place).prefix(5)).map(SpotEntity.init)
    }
}

/// Opens a spot's page in Chili.
struct OpenSpotIntent: OpenIntent {
    static var title: LocalizedStringResource = "Open spot"
    @Parameter(title: "Spot") var target: SpotEntity
    @MainActor func perform() async throws -> some IntentResult {
        Trips.shared.showPlace = target.place ?? Store.shared.place(target.id)
        return .result()
    }
}

struct LogSpotIntent: AppIntent {
    static var title: LocalizedStringResource = "Log a spot"
    static var description = IntentDescription("Open Chili ready to log where you are now, or search for where you just ate or drank.")
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        AppRouter.shared.logNearest()
        return .result()
    }
}

/// "Rate my last visit": the meal Chili spotted most recently (your calendar), straight into Log it on that day.
/// Nothing spotted: Log it for where you are, or search.
struct RateLastVisitIntent: AppIntent {
    static var title: LocalizedStringResource = "Rate my last visit"
    static var description = IntentDescription("Give the last place Chili spotted a verdict while it's fresh.")
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        if let b = CalendarWatch.shared.unlogged.max(by: { $0.date < $1.date }) {
            Trips.shared.logDate = b.when
            Trips.shared.logPlace = b.place
        } else {
            AppRouter.shared.logNearest()
        }
        return .result()
    }
}

struct StartShowdownIntent: AppIntent {
    static var title: LocalizedStringResource = "Pick with friends"
    static var description = IntentDescription("Start a quick game with friends to decide where to go: restaurants, cafés or bars.")
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        Showdown.shared.open()
        return .result()
    }
}

struct ChiliShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogSpotIntent(), phrases: ["Log a spot in \(.applicationName)", "Add a spot to \(.applicationName)"],
                    shortTitle: "Log a spot", systemImageName: "plus.circle.fill")
        AppShortcut(intent: RateLastVisitIntent(), phrases: ["Rate my last visit in \(.applicationName)", "Rate last night in \(.applicationName)"],
                    shortTitle: "Rate my last visit", systemImageName: "heart.fill")
        AppShortcut(intent: ShowBestIntent(), phrases: ["Show my best \(\.$pick) in \(.applicationName)", "My best \(\.$pick) in \(.applicationName)",
                                                       "Show my best spots in \(.applicationName)", "My \(.applicationName) ranking"],
                    shortTitle: "Show my best", systemImageName: "list.number")
        AppShortcut(intent: StartShowdownIntent(), phrases: ["Pick with friends in \(.applicationName)", "Where should we eat, \(.applicationName)"],
                    shortTitle: "Pick with friends", systemImageName: "flame.fill")
    }
}

/// Small app-wide requests from intents and links.
@MainActor
final class AppRouter: ObservableObject {
    /// Log it for where you are. It names the place when it's sure, asks which one when it isn't, and never takes the nearest
    /// on a guess.
    func logNearest() {
        // A half-filled log is finished or put away first.
        Task { @MainActor in await OpenLog.closed(); if quickLog == nil { quickLog = QuickLogStart() } }
    }

    /// The alert that asked whether you were out: the places around that stop, to pick from.
    func logStop(_ s: Stop) {
        Task { @MainActor in await OpenLog.closed(); if quickLog == nil { quickLog = QuickLogStart(stop: s) } }
    }

    /// Log it, from Home, the Lock Screen, the Action button and Siri.
    @Published var quickLog: QuickLogStart?

    static let shared = AppRouter()
    @Published var openSearch = false
    /// A notification asked for a tab: "passport", "friends".
    @Published var tab: String?
    /// The 1 December notification: open Hot Takes itself.
    @Published var openRecap = false
    /// Logged a moment ago: Home's map shows it, until you've left Home.
    @Published var justLogged: String?
    /// The 1 November notification: pick the year's top five.
    @Published var openTopFive = false
    @Published var openTab = false
    /// Whose page to go on to from there: "Ben says they've paid you".
    var openTabWith: String?
    /// Someone who followed you, or said yes: their page.
    @Published var openPerson: Friend?
    @Published var openActivity = false
    /// "3 spots from your calendar": open the calendar list.
    @Published var openCalendar = false
    /// A friend logged somewhere with you: open their invite.
    @Published var openOuting: OutingRef?
    /// The weekly "worth sharing" note: that visit's card, ready to send.
    @Published var shareVisit: ShareRef?
    /// The full card from a Waiting on you row: a friend's visit you're adding yours to, or one you rated with a tap.
    @Published var fullCard: FullCard?
    /// One of your lists, from iPhone search.
    @Published var openList: ListRef?
    /// "Show my best bars" (Siri, Shortcuts, Spotlight): the ranking of one kind or cuisine.
    @Published var openBest: BestRef?
    /// A Timeline, Swarm or list file shared to Chili or opened in it.
    @Published var importFile: FileRef?
    /// A .chili backup opened in Chili.
    @Published var restoreFile: FileRef?
    /// A chili or comment push about a friend's visit: their take, with the conversation.
    @Published var openFriendVisit: FriendVisit?
    /// "Sam just joined Chili": their card, with Add.
    @Published var openJoined: JoinedRef?
    /// Someone's shared list (yournextspot://list/<token> or …/l/<token>): read-only, with Save all to Chili.
    @Published var openSharedList: SharedListRef?
    #if !APPCLIP
    /// Someone's guide to a city (yournextspot://guide/<token> or …/g/<token>): on a map, with Keep all.
    @Published var openGuide: GuideRef?
    /// Your own guide to a city, being made.
    @Published var makeGuide: GuideRef?
    #endif
    /// A Chili web page with no screen of its own in the app (someone's Hot Takes): in-app Safari.
    @Published var openWeb: WebRef?
    /// A crew push ("Sam put you in Thursday dinner lot"): Friends, then that crew.
    @Published var openCrew: CrewRef?
    /// A message, or a place just sent: Friends, then that chat.
    @Published var openChat: Friend?
    /// A friend-request push: Friends, then Requests.
    @Published var openRequests = false
    /// A chili or comment push about your own visit: the place page opens it once it's up (by client key).
    var ownVisitToOpen: String?
}

struct JoinedRef: Identifiable { let id: String; let name: String }

struct FileRef: Identifiable { let id = UUID(); let url: URL }
struct ListRef: Identifiable { let id: String }
struct ShareRef: Identifiable { let id: String }
struct BestRef: Identifiable { let id = UUID(); var kind: Experience?; var cuisine: String? }

// MARK: - "Show my best <kind or cuisine>"

/// Restaurants, cafés, bars, or a cuisine you've logged.
struct BestPick: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Kind or cuisine"
    static var defaultQuery = BestPickQuery()
    /// "kind:bar" or "cuisine:Japanese".
    var id: String
    var title: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }

    var kind: Experience? { id.hasPrefix("kind:") ? Experience(rawValue: String(id.dropFirst(5))) : nil }
    var cuisine: String? { id.hasPrefix("cuisine:") ? String(id.dropFirst(8)) : nil }

    init(kind: Experience) { id = "kind:" + kind.rawValue; title = kind.name.lowercased() }
    init(cuisine: String) { id = "cuisine:" + cuisine; title = cuisine }
}

struct BestPickQuery: EntityStringQuery {
    /// The three kinds, then every cuisine you've logged, most logged first.
    @MainActor static func all() -> [BestPick] {
        var counts: [String: Int] = [:]
        for v in Store.shared.visits { if let c = v.place.realCuisine { counts[c, default: 0] += 1 } }
        let cuisines = counts.keys.sorted { counts[$0]! != counts[$1]! ? counts[$0]! > counts[$1]! : $0 < $1 }
        return Experience.allCases.map(BestPick.init(kind:)) + cuisines.prefix(40).map(BestPick.init(cuisine:))
    }
    @MainActor func entities(for identifiers: [String]) async throws -> [BestPick] {
        let all = Self.all()
        return identifiers.compactMap { id in
            all.first { $0.id == id } ?? (id.hasPrefix("cuisine:") ? BestPick(cuisine: String(id.dropFirst(8))) : nil)
        }
    }
    @MainActor func entities(matching string: String) async throws -> [BestPick] {
        let q = string.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).trimmingCharacters(in: .whitespaces)
        // "coffee", "cafe", "drinks", "food" say a kind in other words.
        let words: [Experience: [String]] = [.restaurant: ["restaurant", "food", "dinner", "lunch", "places to eat"],
                                             .coffee: ["cafe", "coffee", "brunch"], .bar: ["bar", "drink", "cocktail", "pub"]]
        let kinds = Experience.allCases.filter { k in words[k]!.contains { q.contains($0) } }.map(BestPick.init(kind:))
        let rest = Self.all().filter { p in
            p.cuisine.map { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).contains(q) } == true
        }
        return kinds + rest
    }
    @MainActor func suggestedEntities() async throws -> [BestPick] { Self.all() }
}

/// Opens your ranking of one kind or cuisine.
struct ShowBestIntent: AppIntent {
    static var title: LocalizedStringResource = "Show my best"
    static var description = IntentDescription("Open your ranking of restaurants, cafés or bars, or of one cuisine.")
    static var openAppWhenRun = true
    @Parameter(title: "Kind or cuisine") var pick: BestPick?

    @MainActor func perform() async throws -> some IntentResult {
        AppRouter.shared.openBest = BestRef(kind: pick?.kind, cuisine: pick?.cuisine)
        return .result()
    }
}

// MARK: Visual Intelligence: point the camera at a dish or a shopfront and see matching spots

#if canImport(VisualIntelligence)
@available(iOS 26.0, *)
struct SpotVisualSearch: IntentValueQuery {
    @MainActor
    func values(for input: SemanticContentDescriptor) async throws -> [SpotEntity] {
        let labels = input.labels.map { $0.lowercased() }
        guard !labels.isEmpty else { return [] }
        // Your own spots first: names or cuisines that match what the camera sees.
        let mine = Store.shared.places.filter { p in
            labels.contains { l in p.name.lowercased().contains(l) || p.cuisine.lowercased().contains(l) }
        }
        var out = mine.prefix(5).map(SpotEntity.init)
        // Then places nearby that fit, from Apple Maps.
        let centre = await Here.shared.coordinate() ?? Store.shared.city.center
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = labels.prefix(2).joined(separator: " ")
        req.resultTypes = .pointOfInterest
        req.region = MKCoordinateRegion(center: centre, latitudinalMeters: 3000, longitudinalMeters: 3000)
        req.pointOfInterestFilter = PlaceSearch.foodFilter
        if let items = try? await MKLocalSearch(request: req).start().mapItems {
            for item in PlaceSearch.sure(items).prefix(8) {
                let p = Place(item: item)
                if !out.contains(where: { $0.id == p.id }) { out.append(SpotEntity(p)) }
            }
        }
        return Array(out.prefix(10))
    }
}
#endif
