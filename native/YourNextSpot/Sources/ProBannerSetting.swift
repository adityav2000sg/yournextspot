import Foundation

// What the server says about the Pro card on Home (ProBanner), so it can be switched off or reworded without an update:
//   "proBanner": { "on": true, "lines": { "en": [["Where tonight?", "Ask Chili. It knows what you like."]] } }
// Whatever is missing or can't be read is as if it wasn't sent: the card shows, in its built-in words. It must never stop
// the rest of the account from being read. Its own test: scripts/pro-banner-test.swift.

struct ProBannerSetting: Codable, Equatable {
    var on = true
    /// By language: a title and a line each, one a day in turn.
    var lines: [String: [[String]]]?

    init(on: Bool = true, lines: [String: [[String]]]? = nil) { self.on = on; self.lines = lines }
    private enum Key: String, CodingKey { case on, lines }
    init(from decoder: Decoder) {
        let c = try? decoder.container(keyedBy: Key.self)
        on = (try? c?.decodeIfPresent(Bool.self, forKey: .on)) ?? true
        lines = try? c?.decodeIfPresent([String: [[String]]].self, forKey: .lines)
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(on, forKey: .on); try c.encodeIfPresent(lines, forKey: .lines)
    }

    /// The server's words in the language Chili is in. nil when it has none: then the built-in ones, never English by surprise.
    func words(_ language: String) -> [(title: String, line: String)]? {
        let sent = lines?[language] ?? language.split(separator: "-").first.flatMap { lines?[String($0)] }
        let good = (sent ?? []).compactMap { l -> (title: String, line: String)? in
            guard l.count >= 2 else { return nil }
            let t = l[0].trimmingCharacters(in: .whitespacesAndNewlines), s = l[1].trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty || s.isEmpty ? nil : (t, s)
        }
        return good.isEmpty ? nil : good
    }
}
