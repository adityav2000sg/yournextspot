import Foundation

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

enum Sample {
    static let visits: [Visit] = [
        Visit(spot: "Bar Cicheti", cuisine: "Italian", area: "Keong Saik", meal: "Dinner", vibes: ["Date night", "Buzzy"], score: 9.1, date: "3 Dec", photos: 4),
        Visit(spot: "Atlas Coffeehouse", cuisine: "Brunch", area: "Bukit Timah", meal: "Breakfast", vibes: ["Slow morning", "Quiet"], score: 8.4, date: "29 Nov", photos: 2),
        Visit(spot: "Firangi Superstar", cuisine: "Indian", area: "Tanjong Pagar", meal: "Dinner", vibes: ["Group", "Great cocktails"], score: 7.6, date: "22 Nov", photos: 6),
        Visit(spot: "Din Tai Fung", cuisine: "Taiwanese", area: "Orchard", meal: "Lunch", vibes: ["Family", "Reliable"], score: 7.2, date: "16 Nov", photos: 1),
        Visit(spot: "Burnt Ends", cuisine: "Modern BBQ", area: "Dempsey", meal: "Dinner", vibes: ["Celebration", "Worth the wait"], score: 9.4, date: "8 Nov", photos: 5),
    ]
}
