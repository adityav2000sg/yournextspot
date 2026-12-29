import Foundation

/// Names written in another alphabet than the one you type in. Apple lists some spots only in Arabic
/// ("شاي مخمخة" in Dubai) and finds nothing for "makhmakha", so names are also compared by sound, and an English
/// spelling is turned into the likely Arabic ones to ask Apple with.
enum SpotNames {

    // MARK: Which alphabet

    private static func isLatin(_ s: Unicode.Scalar) -> Bool { s.value < 0x250 || (0x1E00...0x1EFF).contains(s.value) }
    static func hasLatin(_ s: String) -> Bool { s.unicodeScalars.contains { $0.properties.isAlphabetic && isLatin($0) } }
    static func hasOther(_ s: String) -> Bool { s.unicodeScalars.contains { $0.properties.isAlphabetic && !isLatin($0) } }
    /// One is in Latin letters and the other isn't.
    static func otherScript(_ name: String, than q: String) -> Bool {
        (hasOther(name) && !hasOther(q) && hasLatin(q)) || (hasOther(q) && !hasOther(name) && hasLatin(name))
    }

    // MARK: By sound

    /// Words that say what a place is, not which one: "makhmakha tea" and "makhmakha cafe" both mean Makhmakha.
    private static let generic: Set<String> = [
        "tea", "chai", "shai", "shay", "coffee", "cafe", "restaurant", "the", "and", "al", "el", "bar", "bakery", "grill", "kitchen",
        "شاي", "قهوة", "كافيه", "مقهى", "كوفي", "مطعم", "مخبز",
    ]

    /// What to ask Apple with: the letters it doesn't match with their plain ones, swapped.
    static func typed(_ s: String) -> String {
        [("ł", "l"), ("Ł", "L"), ("ø", "o"), ("Ø", "O"), ("đ", "d"), ("Đ", "D")].reduce(s) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }

    /// Small letters without accents, and the ones that aren't accents to a computer: "Aniołami" is "aniolami".
    static func plain(_ s: String) -> String {
        var t = s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        for (a, b) in [("ł", "l"), ("ø", "o"), ("đ", "d"), ("ı", "i"), ("æ", "ae"), ("œ", "oe"), ("ß", "ss"), ("ð", "d"), ("þ", "th")] where t.contains(a) {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t
    }

    private static func words(_ s: String) -> [String] {
        plain(s)
            .replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "\u{2019}", with: "")
            .split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    /// The same place name across alphabets: only the consonants count, since Arabic leaves short vowels out and
    /// everyone spells the rest their own way ("makhmakha", "makhmakay", "Makmakha"). The words can come in any order,
    /// and the last one can be half typed. False when both are in the same alphabet: ordinary matching covers that.
    static func sounds(_ name: String, like q: String, atLeast: Int = 3) -> Bool {
        guard otherScript(name, than: q) else { return false }
        let asked = words(q).filter { !generic.contains($0) }.map(consonants).joined()
        guard asked.count >= atLeast else { return false }   // "tea house" would match half the city
        // The Arabic "ال" is "al" to some and nothing to others, so a word counts with and without it.
        let parts = words(name).map { w -> [String] in
            let c = consonants(w)
            guard w.hasPrefix("ال"), w.count > 4 else { return [c] }
            return [consonants(String(w.dropFirst(2))), c]
        }.filter { !$0.allSatisfy(\.isEmpty) }
        // Japanese characters read out the Japanese way ("若丸屋" is "wakamaruya"); the usual reading is the Chinese one.
        // Thai has no spaces, so its words are found the same way, and its "ph" is a "p" ("พิกุล" is "Phikun" or "Pikul").
        if let (read, thai) = aloud(name) {
            func sound(_ s: String) -> String {
                guard thai else { return consonants(s) }
                var c = consonants(s.replacingOccurrences(of: "ph", with: "p"))
                if c.count > 1, let end = c.last, "lr".contains(end) { c.removeLast(); c.append("n") }
                return squeezed(c)
            }
            let asked = thai ? words(q).filter { !generic.contains($0) }.map(sound).joined() : asked
            let w = words(read).map(sound).filter { !$0.isEmpty }
            if asked.count < 3 ? w.contains(squeezed(asked)) : covers(Substring(squeezed(asked)), w.prefix(8).map { [$0] }) { return true }
        }
        // Only two sounds: a whole word of the name has to be exactly those.
        if asked.count < 3 { return parts.contains { $0.contains(squeezed(asked)) } }
        return covers(Substring(squeezed(asked)), parts.prefix(6).map { $0 })
    }

    /// Japanese and Thai names word by word in Latin letters. nil for any other script.
    private static func aloud(_ s: String) -> (String, thai: Bool)? {
        #if canImport(Darwin)
        let thai = s.unicodeScalars.contains { (0x0E00...0x0E7F).contains($0.value) }
        guard thai || s.unicodeScalars.contains(where: { (0x3040...0x30FF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) }) else { return nil }
        let text = s as CFString
        let t = CFStringTokenizerCreate(nil, text, CFRangeMake(0, CFStringGetLength(text)), kCFStringTokenizerUnitWordBoundary, Locale(identifier: thai ? "th_TH" : "ja_JP") as CFLocale)
        var out: [String] = []
        while !CFStringTokenizerAdvanceToNextToken(t).isEmpty {
            if let r = CFStringTokenizerCopyCurrentTokenAttribute(t, kCFStringTokenizerAttributeLatinTranscription) as? String { out.append(r) }
            else if thai {   // the phone splits Thai into words but doesn't read them out
                let r = CFStringTokenizerGetCurrentTokenRange(t)
                let w = thaiWord((s as NSString).substring(with: NSRange(location: r.location, length: r.length)))
                if !w.isEmpty { out.append(w) }
            }
        }
        return out.isEmpty ? nil : (out.joined(separator: " "), thai)
        #else
        return nil
        #endif
    }

    /// One Thai word in Latin letters, the way signs write it: silenced letters, the vowel carrier and a leading silent h left out.
    private static func thaiWord(_ w: String) -> String {
        var t = w.replacingOccurrences(of: ".[\u{0E34}\u{0E38}]?\u{0E4C}", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "\u{0E33}", with: "\u{0E32}\u{0E21}").replacingOccurrences(of: "\u{0E2D}", with: "")
        t = t.replacingOccurrences(of: "\u{0E2B}(?=[\u{0E19}\u{0E21}\u{0E22}\u{0E23}\u{0E25}\u{0E27}\u{0E0D}\u{0E07}])", with: "", options: .regularExpression)
        return plain(t.applyingTransform(.toLatin, reverse: false) ?? "").filter { ($0.isLetter || $0.isNumber) && $0 != "x" }
    }

    /// Whether whole words of the name, each used once, spell out what was typed.
    private static func covers(_ q: Substring, _ parts: [[String]]) -> Bool {
        if q.isEmpty { return true }
        for (i, options) in parts.enumerated() {
            for p in options where !p.isEmpty {
                if p.hasPrefix(q), q.count >= 2 { return true }
                guard q.hasPrefix(p) else { continue }
                var rest = parts
                rest.remove(at: i)
                if covers(q.dropFirst(p.count), rest) { return true }
            }
        }
        return false
    }

    private static let arabicSounds: [Character: String] = [
        "ب": "b", "پ": "b", "ت": "t", "ط": "t", "ث": "t", "ج": "g", "غ": "g", "گ": "g", "ح": "h", "ه": "h", "خ": "k", "ك": "k",
        "ک": "k", "ق": "k", "د": "d", "ض": "d", "ذ": "d", "ظ": "d", "ر": "r", "ز": "z", "ژ": "z", "س": "s", "ص": "s", "ش": "$",
        "چ": "$", "ف": "f", "ڤ": "f", "ل": "l", "م": "m", "ن": "n",
        // Vowels, or as good as: ا و ي ى ع ء ة, and the feminine ending "ه".
        "ا": "", "أ": "", "إ": "", "آ": "", "و": "", "ؤ": "", "ي": "", "ی": "", "ئ": "", "ى": "", "ع": "", "ء": "", "ة": "",
    ]
    private static let latinPairs: [(String, String)] = [
        ("tch", "$"), ("sch", "$"), ("sh", "$"), ("ch", "$"), ("kh", "k"), ("gh", "g"), ("th", "t"), ("dh", "d"), ("ph", "f"), ("ck", "k"), ("x", "ks"),
        ("tz", "z"), ("ts", "s"),
    ]
    private static let latinSounds: [Character: Character] = ["p": "b", "v": "f", "q": "k", "c": "k", "j": "g"]

    /// One word down to its consonant sounds, with letters people mix up made the same: "makhmakha" and "مخمخة" are "mkmk".
    static func consonants(_ word: String) -> String {
        var out = ""
        if word.contains(where: { arabicSounds[$0] != nil }) {
            var w = word
            if w.count > 2, let end = w.last, "هح".contains(end) { w.removeLast() }
            for c in w { out += arabicSounds[c] ?? (c.isNumber ? String(c) : "") }
            out = out.replacingOccurrences(of: "t$", with: "$")
        } else {
            var w = word
            if hasOther(w) {
                // Greek, Cyrillic, Hebrew, Chinese and the rest, read out in Latin letters.
                w = w.applyingTransform(.toLatin, reverse: false) ?? w
                w = w.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
            }
            for (a, b) in latinPairs { w = w.replacingOccurrences(of: a, with: b) }
            if w.count > 2, w.hasSuffix("h") { w.removeLast() }
            for c in w where !"aeiouwy".contains(c) { out.append(latinSounds[c] ?? c) }
        }
        return squeezed(out)
    }

    /// Doubled sounds once: "coffee" and "kofi" agree.
    private static func squeezed(_ s: String) -> String {
        s.reduce(into: "") { if $0.last != $1 { $0.append($1) } }
    }

    // MARK: English letters to Arabic

    /// Where signs are in Arabic: Morocco to Oman.
    static func arabicSpoken(lat: Double, lng: Double) -> Bool { (12.0...37.5).contains(lat) && (-17.5...60.0).contains(lng) }

    /// The likely Arabic spellings of the word that names the place, most likely first: "makhmakha tea" gives "مخمخة".
    /// Short vowels aren't written, so there's never one sure answer; `sounds` checks what comes back.
    static func arabicSpellings(_ q: String) -> [String] {
        guard hasLatin(q), !hasOther(q) else { return [] }
        let named = words(q).filter { !generic.contains($0) }
        guard let key = named.max(by: { consonants($0).count < consonants($1).count }), consonants(key).count >= 2 else { return [] }
        // People drop the h of "kh" now and then: "makhmakay", "makmakha".
        let soft = key.replacingOccurrences(of: "ck", with: "k").replacingOccurrences(of: "kh", with: "k").replacingOccurrences(of: "k", with: "kh")
        var out: [String] = []
        for (w, style) in [(key, Vowels.unwritten), (soft, .unwritten), (key, .written), (key, .firstOnly)] {
            let a = arabic(w, style)
            if a.count >= 3, !out.contains(a) { out.append(a) }
        }
        return out
    }

    private enum Vowels { case unwritten, written, firstOnly }
    private static let toArabic: [(String, String)] = [
        ("kh", "خ"), ("gh", "غ"), ("sh", "ش"), ("ch", "تش"), ("th", "ث"), ("dh", "ظ"), ("ph", "ف"), ("ck", "ك"),
        ("b", "ب"), ("c", "ك"), ("d", "د"), ("f", "ف"), ("g", "ج"), ("h", "ه"), ("j", "ج"), ("k", "ك"), ("l", "ل"), ("m", "م"),
        ("n", "ن"), ("p", "ب"), ("q", "ق"), ("r", "ر"), ("s", "س"), ("t", "ت"), ("v", "ف"), ("w", "و"), ("x", "كس"), ("y", "ي"), ("z", "ز"),
    ]

    private static func arabic(_ word: String, _ vowels: Vowels) -> String {
        var out = "", rest = Substring(word), seenVowels = 0
        if rest.hasPrefix("al"), rest.count > 5 { out = "ال"; rest = rest.dropFirst(2) }
        while let c = rest.first {
            if "aeiou".contains(c) {
                let run = rest.prefix { "aeiouy".contains($0) }
                rest = rest.dropFirst(run.count)
                seenVowels += 1
                let long = c == "a" ? "ا" : "ie".contains(c) ? "ي" : "و"
                let atEnd = rest.isEmpty || rest == "h"
                if atEnd, out.count >= 3, "ae".contains(c) { return out + "ة" }
                if out.isEmpty { out = "ا" + (long == "ا" ? "" : long) }
                else if atEnd || vowels == .written || (vowels == .firstOnly && seenVowels == 1) || run.count > 1 { out += long }
                continue
            }
            if let (latin, letter) = toArabic.first(where: { rest.hasPrefix($0.0) }) {
                if !out.hasSuffix(letter) || latin.count > 1 { out += letter }
                rest = rest.dropFirst(latin.count)
            } else {
                rest = rest.dropFirst()
            }
        }
        return out
    }
}
