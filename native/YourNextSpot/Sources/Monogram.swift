import SwiftUI

/// A person with no photo: their initial, set in Bricolage, on one flat colour. The same person always gets the same one
/// (from their id's hue), in every mode. No shine, no shadow: that belongs to the Chili card.
struct Monogram: View {
    let initial: String
    let hue: Double
    var size: CGFloat = 40
    /// A thin chili ring, for the person a screen is about (Partner in crime, the taste match pair).
    var ring = false

    /// Ink, chili, honey, deep green, brown. The letter reads 4.5:1 or better on each, by day and at night.
    private static let discs: [(fill: Color, text: Color)] = [
        (Ember.ink, Ember.char), (Ember.emberLo, Ember.paper), (Ember.honey, Theme.inkOnLight), (Ember.stem, Ember.paper), (Ember.husk, Ember.paper),
    ]

    var body: some View {
        let d = Self.discs[min(Self.discs.count - 1, max(0, Int(hue * Double(Self.discs.count))))]
        Circle().fill(d.fill)
            .overlay {
                Text(initial.isEmpty ? "+" : initial)
                    .font(BrandFace.fixed(size * 0.42))   // a letter in a disc grows with the disc
                    .foregroundStyle(d.text)
            }
            .frame(width: size, height: size)
            .overlay {
                if ring { Circle().strokeBorder(Ember.yes, lineWidth: max(2, size / 22)).padding(-size * 0.09) }
            }
            .accessibilityHidden(true)
    }
}

extension Monogram {
    /// The same hue the rest of the app gives this id or name (Friend.hue's formula).
    static func hue(for id: String) -> Double {
        PersonColour.hue(id)
    }
}

/// Which of the discs a person wears. You're always ink. A friend's comes from their id, then moves on to the next one free
/// if another friend has it already, and is kept, so two friends in one list don't look like the same person.
enum PersonColour {
    private static let key = "person.colours"
    nonisolated(unsafe) private static var kept: [String: Int] = UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]

    /// Your own id, once you're signed in.
    nonisolated(unsafe) static var me: String?

    static func hue(_ id: String) -> Double {
        if id == me || id == "me" { return 0.1 }
        if let k = kept[id] ?? met[id] { return (Double(k) + 0.5) / 5 }
        if id.hasPrefix("contact-") {
            // Somebody typed in: never the colour of a friend with the same first name, or both were the same red A.
            let taken = Set(FirstName.alike(String(id.dropFirst(8))).map { kept[$0] ?? own($0) })
            // "zed" and "Zed" are one person, as on your visits.
            let first = own(id.lowercased())
            let k = (0..<4).map { 1 + (first - 1 + $0) % 4 }.first { !taken.contains($0) } ?? first
            return (Double(k) + 0.5) / 5
        }
        return (Double(own(id)) + 0.5) / 5
    }
    /// 1 to 4: chili, honey, green, brown.
    private static func own(_ id: String) -> Int { 1 + Int(id.unicodeScalars.reduce(UInt32(7)) { $0 &* 31 &+ $1.value } % 4) }

    /// Somebody on an invite link, known only by its code: a colour none of your friends with that letter has, so it's still theirs
    /// once you're friends. It went from green on the card to yellow in the list.
    nonisolated(unsafe) private static var met: [String: Int] = [:]
    static func meet(_ code: String, name: String, friends: [Friend]) {
        let letter = name.prefix(1).lowercased()
        let taken = Set(friends.filter { $0.name.prefix(1).lowercased() == letter }.map { kept[$0.id] ?? own($0.id) })
        met[code] = (0..<4).map { 1 + (own(code) - 1 + $0) % 4 }.first { !taken.contains($0) } ?? own(code)
    }
    static func became(_ id: String, from code: String) { if kept[id] == nil, let k = met[code] { kept[id] = k } }

    static func settle(_ friends: [Friend]) {
        let had = kept.filter { k in friends.contains { $0.id == k.key } }
        var next: [String: Int] = [:], letters: [String: [Int: Int]] = [:]
        // Those with a colour keep it, unless somebody before them has the same letter on it: two friends called Ana both
        // had a red A. They move to one that letter hasn't got.
        for f in friends.sorted(by: { (had[$0.id] == nil ? 1 : 0, $0.id) < (had[$1.id] == nil ? 1 : 0, $1.id) }) {
            let letter = f.name.prefix(1).lowercased()
            var disc = had[f.id]
            if disc == nil || letters[letter]?[disc!] != nil {
                let used = Dictionary(grouping: Array(next.values) + friends.compactMap { next[$0.id] == nil && $0.id != f.id ? had[$0.id] : nil }, by: { $0 }).mapValues(\.count)
                let same = letters[letter] ?? [:]
                let turns = (0..<4).map { 1 + (own(f.id) - 1 + $0) % 4 }
                let fresh = turns.min { (same[$0] ?? 0, used[$0] ?? 0) < (same[$1] ?? 0, used[$1] ?? 0) }!
                // All four taken by that letter: whoever had a colour keeps it.
                disc = disc != nil && (same[fresh] ?? 0) > 0 ? disc : fresh
            }
            next[f.id] = disc
            letters[letter, default: [:]][disc!, default: 0] += 1
        }
        guard next != kept else { return }
        kept = next
        UserDefaults.standard.set(next, forKey: key)
    }
}

#if DEBUG
#Preview("Monograms") {
    let names = ["Javed", "Anousha", "Priya", "Mei", "Arjun", "Sam", "Lena", "Omar"]
    return VStack(spacing: 24) {
        HStack(spacing: 16) { ForEach(names, id: \.self) { Monogram(initial: String($0.prefix(1)), hue: Monogram.hue(for: $0), size: 40) } }
        HStack(spacing: 20) { ForEach(names.prefix(4), id: \.self) { Monogram(initial: String($0.prefix(1)), hue: Monogram.hue(for: $0), size: 72, ring: true) } }
    }
    .padding().background(Theme.ground)
}
#endif

/// Any place picture with no photo: the kind's mark, small and fine, in quiet ink on a breath of ink. No letters and no
/// blocks of colour, so a list of spots stays calm. Every such picture in the app is this one.
struct PlaceTile: View {
    let experience: Experience
    var corner: CGFloat = 14
    var icon = true

    init(place: Place, corner: CGFloat = 14) { self.init(experience: place.experience, corner: corner) }
    init(experience: Experience, corner: CGFloat = 14, icon: Bool = true) { self.experience = experience; self.corner = corner; self.icon = icon }

    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            let side = min(40, max(13, s * 0.32))
            ZStack {
                Theme.ground
                Ember.wash
                if icon { ExperienceIcon(experience: experience, color: Ember.ink2).frame(width: side, height: side) }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .clipShape(Corner.shape(corner))
        .accessibilityHidden(true)
    }
}

/// A place's whole name, never cut short: it wraps, steps its type down until its longest word fits on a line, and whatever
/// holds it grows. With `display`, the steps are the title sizes; otherwise 17, 15 and 13.
struct FullName: View {
    let name: String
    let step: TypoStep?
    var weight: Font.Weight = .semibold
    init(_ name: String, step: TypoStep? = nil, weight: Font.Weight = .semibold) {
        self.name = name; self.step = step; self.weight = weight
    }
    private var longest: String {
        name.components(separatedBy: .whitespaces).max { $0.count < $1.count } ?? name
    }
    var body: some View {
        Group {
            if let step {
                let steps = TypoStep.all.filter { $0.size <= step.size }
                ViewThatFits(in: .horizontal) {
                    ForEach(steps, id: \.self) { s in line { Text($0).typo(s) } }
                    line { Text($0).scaledFont(15, weight, cap: 1.8) }
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    line { Text($0).scaledFont(17, weight, cap: 1.8) }
                    line { Text($0).scaledFont(15, weight, cap: 1.8) }
                    line { Text($0).scaledFont(13, weight, cap: 1.8) }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
    }
    private func line<T: View>(@ViewBuilder _ styled: (String) -> T) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            styled(longest).fixedSize().hidden().frame(height: 0)
            styled(name).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
    }
}
