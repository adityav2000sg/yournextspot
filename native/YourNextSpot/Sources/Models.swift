import SwiftUI
import CoreLocation

// MARK: - Three experiences

enum Experience: String, CaseIterable, Identifiable, Hashable {
    case restaurant, coffee, bar
    var id: String { rawValue }

    var name: String {
        switch self { case .restaurant: "Restaurants"; case .coffee: "Coffee"; case .bar: "Bars" }
    }
    var single: String {
        switch self { case .restaurant: "Restaurant"; case .coffee: "Café"; case .bar: "Bar" }
    }
    var icon: String {
        switch self { case .restaurant: "fork.knife"; case .coffee: "cup.and.saucer.fill"; case .bar: "wineglass.fill" }
    }
    var color: Color {
        switch self { case .restaurant: Theme.restaurant; case .coffee: Theme.coffee; case .bar: Theme.bar }
    }
    var vibes: [String] {
        switch self {
        case .restaurant: ["Date night", "Family", "Worth the wait", "Hidden gem", "Great service", "Group", "Pricey", "Hawker"]
        case .coffee: ["Quiet", "Laptop friendly", "Great beans", "Pastries", "Busy", "Good light", "Outdoor seats"]
        case .bar: ["Buzzy", "Cocktails", "Rooftop", "Live music", "Chill", "Late night", "Good snacks"]
        }
    }
    /// The questions this experience asks when you log a visit.
    var questions: [(label: String, placeholder: String)] {
        switch self {
        case .restaurant: [("Standout dish", "What would you order again?"), ("Spent", "About how much?")]
        case .coffee: [("What you ordered", "Flat white, iced latte…"), ("Good for working?", "Seats, wifi, plugs")]
        case .bar: [("What you drank", "Negroni, house sour…"), ("Music and noise", "Could you talk?")]
        }
    }
    var moments: [String] {
        switch self {
        case .restaurant: ["Breakfast", "Lunch", "Dinner", "Supper"]
        case .coffee: ["Morning", "Afternoon", "Working", "Catch-up"]
        case .bar: ["Early", "After work", "Late", "Very late"]
        }
    }
}

// MARK: - Places and visits

struct Place: Identifiable, Hashable {
    let id: String
    let name: String
    let experience: Experience
    let cuisine: String
    let area: String
    let price: String
    let lat: Double, lng: Double
    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lng) }
    static func == (a: Place, b: Place) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct Visit: Identifiable, Hashable {
    let id = UUID()
    let place: Place
    let date: String
    let moment: String
    let score: Double
    let vibes: [String]
    let note: String
    let with: [String]
    let photos: Int
    static func == (a: Visit, b: Visit) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct Friend: Identifiable {
    let id = UUID()
    let name: String
    let initials: String
    let hue: Double
}

struct FriendVisit: Identifiable {
    let id = UUID()
    let friend: Friend
    let place: Place
    let when: String
    let score: Double
    let note: String
}

// MARK: - Sample store (replaced by the API later)

final class Store: ObservableObject {
    static let shared = Store()

    let places: [Place] = [
        Place(id: "cicheti", name: "Bar Cicheti", experience: .restaurant, cuisine: "Italian", area: "Keong Saik", price: "$$$", lat: 1.2797, lng: 103.8420),
        Place(id: "atlas-coffee", name: "Atlas Coffeehouse", experience: .coffee, cuisine: "Specialty coffee", area: "Bukit Timah", price: "$$", lat: 1.3270, lng: 103.8070),
        Place(id: "firangi", name: "Firangi Superstar", experience: .restaurant, cuisine: "Indian", area: "Tanjong Pagar", price: "$$$", lat: 1.2785, lng: 103.8440),
        Place(id: "atlas-bar", name: "Atlas Bar", experience: .bar, cuisine: "Gin and cocktails", area: "Bugis", price: "$$$", lat: 1.3007, lng: 103.8590),
        Place(id: "burnt-ends", name: "Burnt Ends", experience: .restaurant, cuisine: "Modern BBQ", area: "Dempsey", price: "$$$$", lat: 1.3050, lng: 103.8100),
        Place(id: "common-man", name: "Common Man Coffee Roasters", experience: .coffee, cuisine: "Specialty coffee", area: "Robertson Quay", price: "$$", lat: 1.2925, lng: 103.8390),
        Place(id: "maxwell", name: "Maxwell Food Centre", experience: .restaurant, cuisine: "Hawker", area: "Chinatown", price: "$", lat: 1.2803, lng: 103.8448),
        Place(id: "jigger", name: "Jigger & Pony", experience: .bar, cuisine: "Cocktails", area: "Tanjong Pagar", price: "$$$", lat: 1.2770, lng: 103.8430),
        Place(id: "tiong-bahru", name: "Tiong Bahru Bakery", experience: .coffee, cuisine: "Bakery café", area: "Tiong Bahru", price: "$$", lat: 1.2846, lng: 103.8300),
        Place(id: "level33", name: "Level33", experience: .bar, cuisine: "Craft brewery", area: "Marina Bay", price: "$$$", lat: 1.2800, lng: 103.8540),
        Place(id: "din-tai-fung", name: "Din Tai Fung", experience: .restaurant, cuisine: "Taiwanese", area: "Orchard", price: "$$", lat: 1.3036, lng: 103.8357),
        Place(id: "tippling", name: "The Tippling Club", experience: .bar, cuisine: "Cocktails", area: "Tanjong Pagar", price: "$$$$", lat: 1.2790, lng: 103.8415),
        Place(id: "chye-seng", name: "Chye Seng Huat Hardware", experience: .coffee, cuisine: "Roastery", area: "Jalan Besar", price: "$$", lat: 1.3112, lng: 103.8608),
        Place(id: "candlenut", name: "Candlenut", experience: .restaurant, cuisine: "Peranakan", area: "Dempsey", price: "$$$", lat: 1.3045, lng: 103.8115),
        Place(id: "lau-pa-sat", name: "Lau Pa Sat", experience: .restaurant, cuisine: "Hawker", area: "Raffles Place", price: "$", lat: 1.2807, lng: 103.8504),
    ]

    lazy var visits: [Visit] = [
        Visit(place: place("cicheti"), date: "Thu 3 Dec", moment: "Dinner", score: 9.1, vibes: ["Date night", "Worth the wait"], note: "Crab spaghettini was unreal. Sit at the counter next time.", with: ["Priya"], photos: 4),
        Visit(place: place("atlas-coffee"), date: "Sun 29 Nov", moment: "Morning", score: 8.4, vibes: ["Quiet", "Pastries"], note: "Big windows, slow Sunday.", with: [], photos: 2),
        Visit(place: place("jigger"), date: "Fri 27 Nov", moment: "After work", score: 8.8, vibes: ["Buzzy", "Cocktails"], note: "Ask for the off-menu sour.", with: ["Arjun", "Mei"], photos: 3),
        Visit(place: place("maxwell"), date: "Tue 24 Nov", moment: "Lunch", score: 8.0, vibes: ["Hawker"], note: "Tian Tian queue was 20 minutes. Worth it.", with: [], photos: 1),
        Visit(place: place("firangi"), date: "Sun 22 Nov", moment: "Dinner", score: 7.6, vibes: ["Group", "Great service"], note: "", with: ["Mum", "Arjun"], photos: 6),
        Visit(place: place("common-man"), date: "Sat 21 Nov", moment: "Working", score: 7.9, vibes: ["Laptop friendly", "Busy"], note: "", with: [], photos: 0),
    ]

    lazy var wantToGo: [Place] = [place("burnt-ends"), place("tippling"), place("candlenut"), place("chye-seng")]

    lazy var friends: [Friend] = [
        Friend(name: "Priya", initials: "P", hue: 0.95),
        Friend(name: "Arjun", initials: "A", hue: 0.58),
        Friend(name: "Mei", initials: "M", hue: 0.12),
    ]

    lazy var friendVisits: [FriendVisit] = [
        FriendVisit(friend: friends[2], place: place("candlenut"), when: "2 hours ago", score: 9.3, note: "The buah keluak fried rice. Go."),
        FriendVisit(friend: friends[1], place: place("level33"), when: "Yesterday", score: 7.8, note: "View carries it, beer is fine."),
        FriendVisit(friend: friends[0], place: place("tiong-bahru"), when: "Wed", score: 8.6, note: "Kouign-amann still the best in town."),
    ]

    func place(_ id: String) -> Place { places.first { $0.id == id }! }
    func visits(at p: Place) -> [Visit] { visits.filter { $0.place.id == p.id } }
    func visited(_ p: Place) -> Bool { visits.contains { $0.place.id == p.id } }
}

enum Singapore {
    static let center = CLLocationCoordinate2D(latitude: 1.300, longitude: 103.835)
    /// Places in our index (sample figure until the real index is built).
    static let indexSize = 14_200
}
