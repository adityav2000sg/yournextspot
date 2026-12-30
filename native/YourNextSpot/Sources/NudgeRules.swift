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
