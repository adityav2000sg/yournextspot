import Foundation

// The friend you're part-way through naming while you type: "the bar with K" offers everyone whose name has a word
// starting with K. Only plain text in, so scripts/friend-typing-test.swift can check it on its own.

enum FriendTyping {
    struct Name: Equatable {
        let id: String, name: String
        var username: String? = nil
        /// How often you've been out together: who you go out with most comes first.
        var together = 0
    }

    static func fold(_ s: some StringProtocol) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil).replacingOccurrences(of: "ł", with: "l")
    }

    /// Where the name being typed starts, and who it could be. Nothing after a space, or once the whole name is there.
    private static func reading(_ text: String, _ people: [Name]) -> (start: String.Index, ids: [String])? {
        guard let last = text.last, !last.isWhitespace else { return nil }
        // Longest first, so "Kai T" is one name and not somebody with a T.
        for start in starts(text).suffix(3) {
            var typed = fold(text[start...])
            let at = typed.hasPrefix("@")
            if at { typed.removeFirst() }
            guard !typed.isEmpty else { continue }
            let several = typed.contains(" ")
            let found = people.compactMap { p -> (Name, Int)? in
                let name = fold(p.name), whole = name == typed
                if whole { return (p, -1) }
                if name.hasPrefix(typed) { return (p, 0) }
                if !several, name.split(separator: " ").contains(where: { $0.hasPrefix(typed) }) { return (p, 1) }
                if !several, let u = p.username, fold(u).hasPrefix(typed) { return (p, 2) }
                return nil
            }
            if found.isEmpty { continue }
            if found.count == 1, found[0].1 == -1 { return nil }
            let sorted = found.sorted { a, b in
                if a.1 != b.1 { return a.1 < b.1 }
                if a.0.together != b.0.together { return a.0.together > b.0.together }
                let x = fold(a.0.name), y = fold(b.0.name)
                return x != y ? x < y : a.0.id < b.0.id
            }
            return (start, sorted.map(\.0.id))
        }
        return nil
    }

    /// Where each word starts, first to last. An opening quote or bracket isn't part of a word.
    private static func starts(_ text: String) -> [String.Index] {
        var out: [String.Index] = [], between = true
        for i in text.indices {
            let c = text[i]
            if c.isWhitespace { between = true; continue }
            if between, c.isLetter || c.isNumber || c == "@" { out.append(i); between = false }
        }
        return out
    }

    static func matches(_ text: String, _ people: [Name]) -> [String] { reading(text, people)?.ids ?? [] }

    /// The text with the half-typed name finished, and a space to carry on from.
    static func finish(_ text: String, with id: String, _ people: [Name]) -> String {
        guard let r = reading(text, people), let p = people.first(where: { $0.id == id }) else { return text }
        return String(text[..<r.start]) + p.name + " "
    }
}
