import SwiftUI
import EventKit

// MARK: - What's free, in one place
//
// What you put in is always free: logging, typing a bill in, adding an old place by hand, photos, friends, and everything
// already on your map. What Chili works out for you is free up to a point, and past it it's Chili Pro: five receipts read a
// month, three lists of your own, one filter at a time, December's Hot Takes, a year of your past, and a tab with one friend.
// (Picks count in Picks.swift, trips in TripDesk.swift.)
//
// Your calendar is Pro altogether, wherever Chili would read it: past visits, reminders and trips. Putting something into it
// ("Add to calendar") is Apple's own sheet, reads nothing and stays free.
//
// Everyone who had Chili before this keeps it all as it was. And with nothing to buy (no prices yet, or none in this
// country), nothing locks.

@MainActor
enum FreeRules {
    static let scans = 5, lists = 3
    /// How far back found visits go. Longer ago is Pro; typing one in never is.
    static let pastMonths = 12

    /// Nothing to count for them.
    static var open: Bool { Pro.shared.works || early || !Pro.shared.canBuy || off }

    /// The Clip sells nothing, and the demo has no account, unless a test asks: `-freeRules new`, or `-freeRules early`.
    private static let off: Bool = {
        #if APPCLIP
        return true
        #else
        return AppConfig.demo && !Launch.has("-freeRules")
        #endif
    }()

    // MARK: Who was here before

    private static let earlyKey = "free.early"
    /// Asked once, the first time a version with these rules opens: this phone had already been through setup.
    static func start() {
        let d = UserDefaults.standard
        if d.object(forKey: earlyKey) == nil { d.set(d.bool(forKey: "onboarded"), forKey: earlyKey) }
        // The same, the first time a version where the calendar is Pro opens: it was connected already.
        if d.object(forKey: connectedKey) == nil { d.set(EKEventStore.authorizationStatus(for: .event) == .fullAccess, forKey: connectedKey) }
    }
    /// On this phone or, on a new one, by when the account was made.
    static var early: Bool {
        #if DEBUG
        if let v = Launch.value("-freeRules") { return v == "early" }
        #endif
        return UserDefaults.standard.bool(forKey: earlyKey) || Session.shared.user?.early == true
    }

    // MARK: Your calendar

    private static let connectedKey = "free.calendar"
    /// Whoever connected it while it was free keeps it, on that phone. False here makes it Pro for them too: it stops being
    /// read, and what it found stays.
    nonisolated static let connectedKeep = true
    private static var connectedBefore: Bool {
        #if DEBUG
        if Launch.has("-calendarKept") { return connectedKeep }
        if Launch.has("-freeRules") || Launch.has("-calendarPro") { return false }
        #endif
        return connectedKeep && UserDefaults.standard.bool(forKey: connectedKey)
    }
    /// Chili may ask for the calendar and read it. Having been here before isn't enough, and neither are prices that haven't
    /// come yet: it's read each time Chili opens, and a slow answer would open it for a moment every time.
    static var calendar: Bool { Pro.shared.works || connectedBefore || off }

    // MARK: Receipts

    static var canScan: Bool { open || ScanCount.used < scans }
    /// One was read. A receipt Chili couldn't make out doesn't count.
    static func scanned() { if !Pro.shared.works, !off { ScanCount.add() } }

    // MARK: Lists

    /// Lists you made yourself. A friend's you edit, and ones saved from someone's link, don't count.
    static func ownLists(_ all: [SpotList]) -> Int { all.count { !$0.isEditor && !SavedLists.has($0.id) } }
    static func canMakeList(_ all: [SpotList]) -> Bool { open || ownLists(all) < lists }

    // MARK: Your past

    static func pastIsFree(_ date: Date) -> Bool {
        if open { return true }
        guard let from = Calendar.current.date(byAdding: .month, value: -pastMonths, to: Calendar.current.startOfDay(for: .now)) else { return true }
        return date >= from
    }

    /// How far back the calendar is read, of what was asked for.
    static func monthsBack(_ asked: Int) -> Int { open ? asked : min(asked, pastMonths) }

    // MARK: The tab

    /// New for everyone, so having been here before changes nothing: one friend's is free for good, the rest are Pro.
    static func tabIsFree(_ key: String, free: String?) -> Bool { tripTabIsFree || free == nil || free == key }
    static var tripTabIsFree: Bool { Pro.shared.works || !Pro.shared.canBuy || off }

    // MARK: Hot Takes

    /// December's year is everyone's. Any other time, and any city, is Pro.
    static func hotTakesFree(year: Int?) -> Bool { open || (WrappedData.season && year == WrappedData.wrappedYear) }
}

/// Receipts read this month, on this phone. A clock moved back gives nothing.
@MainActor
private enum ScanCount {
    private static let key = "free.scans", monthKey = "free.scans.month"
    private static let seed: Void = {
        #if DEBUG
        // UI tests: `-scans 5` starts with five already read this month.
        if let n = Launch.value("-scans").flatMap(Int.init) { UserDefaults.standard.set(n, forKey: key); UserDefaults.standard.set(PickCount.month, forKey: monthKey) }
        #endif
    }()
    static var used: Int {
        _ = seed
        return PickCount.month > UserDefaults.standard.integer(forKey: monthKey) ? 0 : UserDefaults.standard.integer(forKey: key)
    }
    static func add() {
        let n = used + 1, d = UserDefaults.standard
        d.set(n, forKey: key)
        d.set(max(PickCount.month, d.integer(forKey: monthKey)), forKey: monthKey)
    }
}

/// Lists that came from somebody else, kept on this phone so they never use up one of yours.
enum SavedLists {
    private static let key = "lists.saved"
    static func add(_ id: String) { UserDefaults.standard.set((UserDefaults.standard.stringArray(forKey: key) ?? []) + [id], forKey: key) }
    static func has(_ id: String) -> Bool { UserDefaults.standard.stringArray(forKey: key)?.contains(id) ?? false }
}
