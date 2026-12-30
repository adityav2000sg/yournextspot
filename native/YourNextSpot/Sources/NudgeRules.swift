import Foundation

// MARK: - When Chili may write (docs/brand/VOICE.md). Pure: scripts/nudge-test.swift.

/// One notification Chili planned or sent.
struct NudgeNote: Codable, Equatable {
    /// The notification's own id, so a tap finds it.
    let id: String
    /// A NotifyKind.
    let kind: String
    var place: String? = nil
    var at: Date
    var opened = false
    /// The place was logged within two days.
    var logged = false
    /// Already counted as sent.
    var counted = false
}

enum NudgeRules {
    /// Chili's own ideas: one a week between them. Everything else follows something you or a friend did.
    static let own: Set<String> = ["walkPast", "favourites", "share", "recap"]
    static let week: TimeInterval = 7 * 86_400
    /// Left alone this many times in a row, a kind goes quiet: asking how it was sooner than the rest.
    static func patience(_ kind: String) -> Int { kind == "howWasIt" ? 2 : 3 }
    /// How long it stays quiet. Logging a place yourself ends it for "How was it?".
    static let rest: TimeInterval = 60 * 86_400
    /// A note counts as left alone after a day.
    static let settle: TimeInterval = 86_400

    /// Room for one of Chili's own ideas at `date`: none in the seven days before. `skip` is the note being replaced.
    static func room(_ notes: [NudgeNote], _ kind: String, at date: Date, skip: String? = nil) -> Bool {
        guard own.contains(kind) else { return true }
        return !notes.contains { own.contains($0.kind) && $0.id != skip && $0.at <= date && date.timeIntervalSince($0.at) < week }
    }

    /// Planned ones of Chili's own that would now come within a week after this one: they make way. The two yearly notes,
    /// which are about no one place, stay.
    static func crowded(_ notes: [NudgeNote], _ kind: String, at date: Date, by id: String, now: Date) -> [NudgeNote] {
        guard own.contains(kind) else { return [] }
        return notes.filter { own.contains($0.kind) && $0.place != nil && $0.id != id && $0.at > now && $0.at >= date && $0.at.timeIntervalSince(date) < week }
    }

    /// The list with this one in it. A planned one with the same id is replaced; one that has arrived stays, since being
    /// left alone counts.
    static func adding(_ n: NudgeNote, to notes: [NudgeNote], now: Date) -> [NudgeNote] {
        notes.filter { $0.id != n.id || ($0.at <= now && (n.at > now || now.timeIntervalSince($0.at) > 3600)) } + [n]
    }

    static func resting(_ notes: [NudgeNote], _ kind: String, at now: Date) -> Bool {
        let past = notes.filter { $0.kind == kind && now.timeIntervalSince($0.at) >= settle }.sorted { $0.at > $1.at }.prefix(patience(kind))
        guard past.count == patience(kind), let newest = past.first, now.timeIntervalSince(newest.at) < rest else { return false }
        return past.allSatisfy { !$0.opened && !$0.logged }
    }

    /// A place was logged: notes about it in the two days before worked. Any log says yes to being asked how it was.
    static func log(_ notes: [NudgeNote], place: String, at now: Date) -> (notes: [NudgeNote], worked: [String]) {
        var out = notes, worked: [String] = []
        for i in out.indices where out[i].at <= now && !out[i].logged {
            if out[i].place == place, now.timeIntervalSince(out[i].at) < 2 * 86_400 { out[i].logged = true; worked.append(out[i].kind) }
            else if out[i].kind == "howWasIt" { out[i].logged = true }
        }
        return (out, worked)
    }
}
