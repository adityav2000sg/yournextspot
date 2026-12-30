#if !APPCLIP
import SwiftUI
import DeclaredAgeRange

/// How old Apple says someone is, as a range. Asked for only where Apple says a law requires it (California from
/// 1 January 2027, AB 1043): everywhere else nobody is asked and nothing shows. It stays on this phone, is used for the
/// rules below and nothing else, and never goes into the counts or to anyone.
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

    /// Once, then again after a year: people get older. After a month for somebody kept out, who may have turned 16.
    fileprivate static var due: Bool {
        guard !AppConfig.demo, Launch.value("-ageBand") == nil else { return false }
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
    @Environment(\.requestAgeRange) private var request
    func body(content: Content) -> some View {
        content.task(id: now) {
            guard now, AgeBand.due else { return }
            // Not where no law asks for it. Offline or not available: another time.
            guard (try? await AgeRangeService.shared.isEligibleForAgeFeatures) == true, !Task.isCancelled else { return }
            guard let answer = try? await request(ageGates: 13, 16, 18) else { return }
            // No limits either way says nothing about their age.
            if case .sharing(let r) = answer, r.lowerBound != nil || r.upperBound != nil { AgeBand.keep(.of(lower: r.lowerBound, upper: r.upperBound)) } else { AgeBand.keep(nil) }
        }
    }
}

extension View {
    /// Asks Apple for the age range, where a law says to, while `now` is true and nothing covers this view.
    @ViewBuilder func asksAge(_ now: Bool) -> some View {
        if #available(iOS 26.2, *) { modifier(AgeAsk(now: now)) } else { self }
    }
}
#endif
