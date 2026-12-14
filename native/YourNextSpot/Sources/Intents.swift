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
            Trips.shared.logDate = b.date
            Trips.shared.logPlace = b.place
        } else {
            AppRouter.shared.logNearest()
        }
        return .result()
    }
}

struct StartShowdownIntent: AppIntent {
    static var title: LocalizedStringResource = "Start a Showdown"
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
        AppShortcut(intent: StartShowdownIntent(), phrases: ["Start a \(.applicationName) Showdown", "Where should we eat, \(.applicationName)"],
                    shortTitle: "Start a Showdown", systemImageName: "flame.fill")
    }
}

/// Small app-wide requests from intents and links.
@MainActor
final class AppRouter: ObservableObject {
    /// Log it for the restaurant, café or bar you're standing in (within about 60 m); anywhere else, search.
    func logNearest() {
        Task { @MainActor in
            if let here = await Here.shared.coordinate() {
                let req = MKLocalPointsOfInterestRequest(center: here, radius: 60)
                req.pointOfInterestFilter = MKPointOfInterestFilter(including: [.restaurant, .cafe, .bakery, .brewery, .winery, .nightlife])
                if let items = try? await MKLocalSearch(request: req).start().mapItems,
                   let nearest = items.min(by: { ($0.placemark.location?.distance(from: .init(latitude: here.latitude, longitude: here.longitude)) ?? .infinity)
                                               < ($1.placemark.location?.distance(from: .init(latitude: here.latitude, longitude: here.longitude)) ?? .infinity) }) {
                    Trips.shared.logDate = nil
                    Trips.shared.logPlace = Place(item: nearest)
                    return
                }
            }
            openSearch = true
        }
    }

    static let shared = AppRouter()
    @Published var openSearch = false
    /// A notification asked for a tab: "passport", "friends".
    @Published var tab: String?
    /// The 1 December notification: open Hot Takes itself.
    @Published var openRecap = false
    /// "3 spots from your calendar": open the calendar list.
    @Published var openCalendar = false
    /// A friend logged somewhere with you: open their invite.
    @Published var openOuting: OutingRef?
    /// A Timeline, Swarm or list file shared to Chili or opened in it.
    @Published var importFile: FileRef?
}

struct FileRef: Identifiable { let id = UUID(); let url: URL }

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
        req.pointOfInterestFilter = MKPointOfInterestFilter(including: [.restaurant, .cafe, .bakery, .nightlife, .brewery, .winery])
        if let items = try? await MKLocalSearch(request: req).start().mapItems {
            for item in items.prefix(8) {
                let p = Place(item: item)
                if !out.contains(where: { $0.id == p.id }) { out.append(SpotEntity(p)) }
            }
        }
        return Array(out.prefix(10))
    }
}
#endif
