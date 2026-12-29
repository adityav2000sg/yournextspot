import SwiftUI

// MARK: - What Pro has done for you
//
// True counts of what someone had from Chili Pro on this phone, so deciding whether to keep paying is easy. Counted only while
// they have Pro, each thing once: a trip for good, a question or a pick once a day. Kept per account, and never sent anywhere.
// Opens of their guide come from the server; only the ones since they went Pro count.

@MainActor
final class ProTally: ObservableObject {
    static let shared = ProTally()
    enum Did: String, Codable { case trip, question, pick }

    private struct Kept: Codable {
        var since = Date.now
        var trips: Set<String> = [], questions = 0, picks = 0
        var day = "", today: Set<String> = []
        /// How often their guides had been opened when we first knew, and now.
        var opensBefore: Int?, opens = 0
    }
    @Published private var kept = Kept()
    private var whose = ""

    /// `what` is the trip's id, the question or the place's id: the same one again doesn't count twice.
    static func add(_ did: Did, _ what: String) { shared.add(did, what) }

    private func add(_ did: Did, _ what: String) {
        guard Pro.shared.active, !AppConfig.demo else { return }
        read()
        if did == .trip {
            guard kept.trips.insert(what).inserted else { return }
        } else {
            let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: .now), day = "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
            if kept.day != day { kept.day = day; kept.today = [] }
            guard kept.today.insert("\(did.rawValue)|\(what.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))").inserted else { return }
            if did == .question { kept.questions += 1 } else { kept.picks += 1 }
        }
        write()
    }

    /// How often all their guides have been opened, as the server says it.
    func guides(opened n: Int) {
        guard Pro.shared.active, !AppConfig.demo else { return }
        read()
        let before = min(kept.opensBefore ?? n, n)
        guard kept.opensBefore != before || kept.opens != n else { return }
        kept.opensBefore = before; kept.opens = n
        write()
    }

    private var key: String { "pro.tally.\(Session.shared.user?.id ?? "phone")" }
    /// Another account signed in: its own counts.
    func read() {
        guard whose != key else { return }
        whose = key
        kept = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) } ?? Kept()
    }
    private func write() { if let d = try? JSONEncoder().encode(kept) { UserDefaults.standard.set(d, forKey: key) } }

    var since: Date { kept.since }
    /// Each count with its words, the number first. Nothing with a zero.
    var lines: [String] {
        var n = (kept.trips.count, kept.questions, kept.picks, max(0, kept.opens - (kept.opensBefore ?? kept.opens)))
        #if DEBUG
        // -demo -pro -profile -proTally 2,14,31,62
        if let v = Launch.value("-proTally")?.split(separator: ",").compactMap({ Int($0) }), v.count == 4 { n = (v[0], v[1], v[2], v[3]) }
        #endif
        return [n.0 > 0 ? String(localized: "\(n.0) trips planned") : nil,
                n.1 > 0 ? String(localized: "\(n.1) questions answered") : nil,
                n.2 > 0 ? String(localized: "\(n.2) picks found") : nil,
                n.3 > 0 ? String(localized: "\(n.3) opens of your guide") : nil].compactMap { $0 }
    }
}

#if !APPCLIP
/// The first thing on the Chili Pro page. Not there at all until there's something to count.
struct ProTallySection: View {
    @ObservedObject private var tally = ProTally.shared

    var body: some View {
        let lines = tally.lines
        if !lines.isEmpty {
            Section {
                ForEach(lines, id: \.self) { ProTallyRow(line: $0) }
            } header: {
                Text("What Pro has done for you")
            } footer: {
                Text("Counted on this iPhone since \(tally.since.formatted(.dateTime.day().month(.wide))).")
            }
        }
    }

}

/// The number big, its words beside it. They're one phrase, so the words always agree with the number.
struct ProTallyRow: View {
    let line: String
    var body: some View {
        let s = line
        let words = s.trimmingCharacters(in: CharacterSet.letters.inverted), number = String(s.prefix { !$0.isLetter }).trimmingCharacters(in: .whitespaces)
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(number).font(Typo.display(28)).tracking(-0.8).foregroundStyle(Ember.ink).frame(minWidth: 52, alignment: .leading)
            Text(words).font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(s)
    }
}
#endif
