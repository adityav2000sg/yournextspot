import SwiftUI

// MARK: - Search your own history: what you had, what you wrote, who came, the city and the vibe. On the phone, instant.

enum HistorySearch {
    struct Hit: Identifiable {
        let visit: Visit
        /// Why it matched, as a short line: "Had the laksa", "With Priya", "Date night".
        let why: String
        var id: String { visit.id }
    }

    /// Every visit the words find, newest first, each once. The first thing that matched explains it.
    @MainActor
    static func find(_ raw: String, in store: Store, kind: Experience? = nil, skipping places: Set<String> = []) -> [Hit] {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { return [] }
        let names = Dictionary(store.friends.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        var out: [Hit] = [], seen = Set<String>()
        for v in store.visits where kind == nil || v.place.experience == kind {
            guard !places.contains(v.place.id), seen.insert(v.id).inserted, let why = reason(v, q, names) else { continue }
            out.append(Hit(visit: v, why: why))
        }
        return out
    }

    private static func reason(_ v: Visit, _ q: String, _ names: [String: String]) -> String? {
        func has(_ s: String) -> Bool { s.localizedCaseInsensitiveContains(q) }
        if let d = v.orderItems.first(where: { has($0.name) }) { return "Had \(d.name)" }
        if let o = v.order, has(o) { return "Had \(o)" }
        let friends = v.withIds.compactMap { names[$0] } + v.with
        if let f = friends.first(where: has) { return "With \(f)" }
        if let w = v.vibes.first(where: has) { return w }
        if has(v.note) { return "\u{201C}\(snippet(v.note, around: q))\u{201D}" }
        for (k, a) in v.answers where k != "dishes" && k != "order" && has(a) { return snippet(a, around: q) }
        let city = v.place.cityKey
        if has(city) || has(v.place.city) || has(v.place.country) { return "In \(city)" }
        if has(v.place.area) { return "In \(v.place.area)" }
        return nil
    }

    /// A few words either side of the match, so a long note still shows why it came up.
    private static func snippet(_ text: String, around q: String) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        guard flat.count > 60, let r = flat.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) else { return flat }
        let start = flat.index(r.lowerBound, offsetBy: -24, limitedBy: flat.startIndex) ?? flat.startIndex
        let end = flat.index(r.upperBound, offsetBy: 30, limitedBy: flat.endIndex) ?? flat.endIndex
        return (start == flat.startIndex ? "" : "…") + flat[start..<end].trimmingCharacters(in: .whitespaces) + (end == flat.endIndex ? "" : "…")
    }
}

/// One of your visits in search: its photo, the place, when, and why it came up.
struct HistoryHitRow: View {
    let hit: HistorySearch.Hit
    var body: some View {
        let v = hit.visit
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                VisitPhoto(visit: v, corner: 12).frame(width: 56, height: 56).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(v.place.name).font(Typo.headline).foregroundStyle(.primary).lineLimit(1)
                    Text([v.date, v.place.cityKey].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(Typo.caption).foregroundStyle(.secondary).lineLimit(1)
                    Text(hit.why).font(Typo.caption.weight(.medium)).foregroundStyle(Ember.kicker).lineLimit(1)
                }
                Spacer(minLength: 0)
                RatingMark(rating: v.rating, size: 16)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            Divider().padding(.leading, 84)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
