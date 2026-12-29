import SwiftUI
import WeatherKit
import CoreLocation

// MARK: - Right now: a pick for the weather outside, from your own hit list and favourites

struct WeatherNow: Equatable {
    var temp: Int
    var unit: String
    var symbol: String
    var condition: String
    var raining: Bool
    var hot: Bool
    var cold: Bool
    var markLight: URL?
    var markDark: URL?
    var legal: URL?
}

@MainActor
final class WeatherPicks: ObservableObject {
    static let shared = WeatherPicks()
    @Published private(set) var now: WeatherNow?
    private var fetchedAt: Date?
    /// Which city the weather is for, so switching city never shows the last one's sky.
    private var fetchedFor: String?

    /// `force` is a pull to refresh: it still skips a fetch from the last minute.
    func refresh(city: City, force: Bool = false) async {
        if fetchedFor != city.id { now = nil; fetchedAt = nil }
        if let fetchedAt, fetchedAt.timeIntervalSinceNow > (force ? -60 : -1800), now != nil { return }
        if AppConfig.demo {
            now = DemoSpots.singapore
                ? WeatherNow(temp: 31, unit: "°", symbol: "cloud.bolt.rain.fill", condition: "Thunderstorms", raining: true, hot: true, cold: false)
                : WeatherNow(temp: 18, unit: "°", symbol: "cloud.sun.fill", condition: "Partly cloudy", raining: false, hot: false, cold: false)
            return
        }
        // The weather where Home is looking: yours when you're there, the city's when you're browsing it from afar.
        let c = await CityClock.focus(city)
        guard !(c.latitude == 25 && c.longitude == 10) else { return }   // "Anywhere": no real place to ask about
        do {
            let w = try await WeatherService.shared.weather(for: CLLocation(latitude: c.latitude, longitude: c.longitude), including: .current)
            let attr = try? await WeatherService.shared.attribution
            let t = w.temperature.converted(to: Locale.current.measurementSystem == .us ? .fahrenheit : .celsius)
            let celsius = w.temperature.converted(to: .celsius).value
            let rainy: Set<WeatherCondition> = [.rain, .heavyRain, .drizzle, .thunderstorms, .isolatedThunderstorms, .scatteredThunderstorms,
                                                .strongStorms, .sunShowers, .freezingRain, .sleet, .hail, .snow, .heavySnow, .flurries, .blizzard]
            now = WeatherNow(temp: Int(t.value.rounded()), unit: "°", symbol: w.symbolName, condition: w.condition.description,
                             raining: rainy.contains(w.condition), hot: celsius >= 29, cold: celsius <= 10,
                             markLight: attr?.combinedMarkLightURL, markDark: attr?.combinedMarkDarkURL, legal: attr?.legalPageURL)
            fetchedAt = .now
            fetchedFor = city.id
        } catch {
            now = nil   // no WeatherKit (or offline): the card just doesn't show
        }
    }

    /// The pick and the line that sells it.
    func pick(store: Store) -> (Place, String)? {
        guard let w = now else { return nil }
        let wants = store.cityWants
        let loved = Experience.allCases.flatMap { store.ranked($0).filter { $0.cityKey == store.city.id }.prefix(3) }
        let hour = RightNow.hour
        let suits = RightNow.order(hour)
        // Only kinds of place that suit the hour (no bar at breakfast), and nowhere shut for the rest of today.
        let pool = (wants + loved.filter { !wants.contains($0) }).filter { suits.contains($0.experience) && RightNow.today($0) != .shut }
        guard !pool.isEmpty else { return nil }
        let evening = hour >= 17 || hour < 2
        func vibes(_ p: Place) -> Set<String> { Set(store.visits(at: p).flatMap(\.vibes)) }
        let place: Place?
        let line: String
        // Each line is written for the kind of place it lands on, so iced coffee never sells a dumpling house.
        if w.raining {
            place = pool.first
            line = String(localized: "Stay dry somewhere good.")
        } else if w.hot && evening {
            place = pool.first { $0.experience == .bar } ?? pool.first
            line = place?.experience == .bar ? String(localized: "Too hot to cook. Cold drinks, then.") : String(localized: "Too hot to cook. Let them do it.")
        } else if w.hot {
            place = pool.first { $0.experience == .coffee } ?? pool.first
            line = place?.experience == .coffee ? String(localized: "Iced drink weather.") : String(localized: "Too hot out. Somewhere with proper aircon.")
        } else if w.cold {
            place = pool.first { $0.experience == .restaurant } ?? pool.first
            line = place?.experience == .restaurant ? String(localized: "Something warm and very carby.") : String(localized: "Cold out. Somewhere cosy, then.")
        } else if evening {
            place = pool.first { !vibes($0).isDisjoint(with: ["Rooftop", "Outdoor seats"]) } ?? pool.first { $0.experience == .bar } ?? pool.first
            line = String(localized: "Lovely out. Sit outside while you can.")
        } else {
            place = pool.first
            line = String(localized: "Nice day for it.")
        }
        return place.map { ($0, line) }
    }
}

