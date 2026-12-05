import Foundation
import CoreLocation

struct Visit: Identifiable, Hashable {
    let id = UUID()
    let spot: String
    let cuisine: String
    let area: String
    let meal: String
    let vibes: [String]
    let score: Double
    let date: String
    let photos: Int
}

struct MapDot: Identifiable {
    let id = UUID()
    let name: String
    let lat: Double, lng: Double
    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lng) }
}

enum Sample {
    static let visits: [Visit] = [
        Visit(spot: "Bar Cicheti", cuisine: "Italian", area: "Keong Saik", meal: "Dinner", vibes: ["Date night", "Buzzy"], score: 9.1, date: "3 Dec", photos: 4),
        Visit(spot: "Atlas Coffeehouse", cuisine: "Brunch", area: "Bukit Timah", meal: "Breakfast", vibes: ["Slow morning", "Quiet"], score: 8.4, date: "29 Nov", photos: 2),
        Visit(spot: "Firangi Superstar", cuisine: "Indian", area: "Tanjong Pagar", meal: "Dinner", vibes: ["Group", "Great cocktails"], score: 7.6, date: "22 Nov", photos: 6),
        Visit(spot: "Din Tai Fung", cuisine: "Taiwanese", area: "Orchard", meal: "Lunch", vibes: ["Family", "Reliable"], score: 7.2, date: "16 Nov", photos: 1),
        Visit(spot: "Burnt Ends", cuisine: "Modern BBQ", area: "Dempsey", meal: "Dinner", vibes: ["Celebration", "Worth the wait"], score: 9.4, date: "8 Nov", photos: 5),
    ]

    static let dots: [MapDot] = [
        MapDot(name: "Bar Cicheti", lat: 1.2797, lng: 103.8420),
        MapDot(name: "Atlas Coffeehouse", lat: 1.3270, lng: 103.8070),
        MapDot(name: "Firangi Superstar", lat: 1.2785, lng: 103.8440),
        MapDot(name: "Din Tai Fung", lat: 1.3036, lng: 103.8357),
        MapDot(name: "Burnt Ends", lat: 1.3050, lng: 103.8100),
        MapDot(name: "Level 33", lat: 1.2800, lng: 103.8540),
        MapDot(name: "Merci Marcel", lat: 1.2846, lng: 103.8300),
        MapDot(name: "Coucou", lat: 1.2930, lng: 103.8510),
        MapDot(name: "Super Loco", lat: 1.2905, lng: 103.8380),
        MapDot(name: "Bee's Knees", lat: 1.3110, lng: 103.8160),
        MapDot(name: "KOMA", lat: 1.2834, lng: 103.8607),
        MapDot(name: "Shikar", lat: 1.2540, lng: 103.8200),
        MapDot(name: "La Pizzaiola", lat: 1.3400, lng: 103.7760),
    ]

    static let months: [(String, Int)] = [
        ("J", 3), ("F", 4), ("M", 6), ("A", 5), ("M", 4), ("J", 7),
        ("J", 2), ("A", 6), ("S", 5), ("O", 8), ("N", 9), ("D", 4),
    ]

    static let cuisines: [(String, Int)] = [
        ("Italian", 14), ("Japanese", 9), ("Indian", 8), ("Brunch", 7), ("Modern BBQ", 4),
    ]
}
