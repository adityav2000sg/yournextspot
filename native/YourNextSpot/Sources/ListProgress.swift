import Foundation

/// A list split in two: spots still to do, and the ones you've been to.
struct ListProgress {
    let todo: [Place]
    let done: [Place]
    var total: Int { todo.count + done.count }
    /// "4 of 12 done". Nil until you've done one: then the plain count says more.
    var line: String? { done.isEmpty ? nil : String(localized: "\(done.count) of \(total) done") }
}

/// A list the visit you just logged ticked a spot off.
struct ListTick {
    let name: String
    let done: Int
    let total: Int

    /// The logged screen's line, short however many lists it was on. Nil when it wasn't on any.
    static func line(hitList: Bool, lists: [ListTick]) -> String? {
        switch (hitList, lists.count) {
        case (false, 0): return nil
        case (true, 0): return String(localized: "Ticked off your Hit list")
        case (false, 1): return String(localized: "\(lists[0].name): \(lists[0].done) of \(lists[0].total) done")
        case (true, 1): return String(localized: "Ticked off your Hit list and \(lists[0].name)")
        case (false, 2): return String(localized: "Ticked off \(lists[0].name) and \(lists[1].name)")
        default: return String(localized: "Ticked off \(lists.count + (hitList ? 1 : 0)) of your lists")
        }
    }
}
