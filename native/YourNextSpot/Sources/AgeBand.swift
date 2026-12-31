#if !APPCLIP
import SwiftUI
import DeclaredAgeRange

/// How old Apple says someone is, as a range. Everybody new is asked where they can sign in; people already here only
/// where Apple says a law requires it (California from 1 January 2027, AB 1043). Outside those places they can say no, and
/// sign up all the same. The range stays on this phone, for the rules below and nothing else: our server hears only
/// whether they're 16 or over (AgeSaid), and nothing about it goes into the counts.
enum AgeBand: String {
    case under13, from13, from16, adult
    static let key = "age.band"
    private static let whenKey = "age.asked"

    /// Nil when nobody asked, or they'd rather not say.
    static var known: AgeBand? {
        #if DEBUG
        if let v = Launch.value("-ageBand") { return AgeBand(rawValue: v) }
        #endif
        return UserDefaults.standard.string(forKey: key).flatMap(AgeBand.init)
    }
    /// Chili is for 16 and over (Boss, 30 Dec 2026; it was 13). Known to be younger: no new account. Somebody who already has
    /// one on this phone keeps it and can sign back in, 13 to 15; it stays private (isMinor).
    /// `returning`: they've said they have an account, on whichever phone they made it.
    static func stopsNewAccount(returning: Bool) -> Bool {
        switch known {
        case .under13?: true
        case .from13?: !returning && !UserDefaults.standard.bool(forKey: hadAccount)
        default: false
        }
    }
    /// Somebody has been signed in on this phone.
    static let hadAccount = "age.hadAccount"
    static var isMinor: Bool { known.map { $0 != .adult } ?? false }

    /// Apple's sheet is up: two places on screen never ask at once.
    @MainActor fileprivate static var asking = false
    /// The simulator has no answer to give, and Apple's sheet would sit over the tests: only with -askAge.
    fileprivate static var canAsk: Bool {
        #if targetEnvironment(simulator)
        Launch.has("-askAge")
        #else
        true
        #endif
    }

    /// Once, then again after a year: people get older. After a month for somebody kept out, who may have turned 16.
    fileprivate static var due: Bool {
        guard canAsk, !AppConfig.demo, Launch.value("-ageBand") == nil else { return false }
        guard let at = UserDefaults.standard.object(forKey: whenKey) as? Date else { return true }
        return Date.now.timeIntervalSince(at) > (known == .under13 || known == .from13 ? 30 : 365) * 86_400
    }
    fileprivate static func keep(_ b: AgeBand?) {
        UserDefaults.standard.set(Date.now, forKey: whenKey)
        if let b { UserDefaults.standard.set(b.rawValue, forKey: key) }
    }
    /// The law's own bands. A region can answer with other limits than the ones asked for, so go by the youngest they could be.
    static func of(lower: Int?, upper: Int?) -> AgeBand {
        guard let lower else { return (upper ?? 0) >= 18 ? .adult : .under13 }
        return lower >= 18 ? .adult : lower >= 16 ? .from16 : lower >= 13 ? .from13 : .under13
    }
}

@available(iOS 26.2, *)
private struct AgeAsk: ViewModifier {
    let now: Bool
    let everyone: Bool
    @Environment(\.requestAgeRange) private var request
    func body(content: Content) -> some View {
        content.task(id: now) {
            guard now, AgeBand.due, !AgeBand.asking else { return }
            AgeBand.asking = true
            defer { AgeBand.asking = false }
            if everyone {
                // Once the page has settled: Apple's sheet is refused while another one is still on its way up.
                try? await Task.sleep(for: .seconds(0.8))
            } else {
                guard (try? await AgeRangeService.shared.isEligibleForAgeFeatures) == true else { return }
            }
            guard !Task.isCancelled else { return }
            // Offline, no Apple Account or not available: another time, and nobody is kept out for it.
            guard let answer = try? await request(ageGates: 13, 16, 18) else { return }
            // No limits either way says nothing about their age.
            if case .sharing(let r) = answer, r.lowerBound != nil || r.upperBound != nil { AgeBand.keep(.of(lower: r.lowerBound, upper: r.upperBound)) } else { AgeBand.keep(nil) }
        }
    }
}

extension View {
    /// Asks Apple for the age range while `now` is true and nothing covers this view: only where a law says to, or `everyone`.
    @ViewBuilder func asksAge(_ now: Bool, everyone: Bool = false) -> some View {
        if #available(iOS 26.2, *) { modifier(AgeAsk(now: now, everyone: everyone)) } else { self }
    }
}
#endif
