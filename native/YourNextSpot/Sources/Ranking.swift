import SwiftUI

// Your ranking, country by country (the rules are in RankOrder.swift).

extension String {
    /// "of your 12 restaurants in Singapore". Unchanged when you've only ranked in one country.
    func inCountry(_ country: String?) -> String {
        guard let country else { return self }
        return String(localized: "rank.in", defaultValue: "\(self) in \(country)", comment: "Second of your 7 restaurants, in Singapore.")
    }
    /// The same for a whole sentence: its full stop makes way for the country.
    func sentenceInCountry(_ country: String?) -> String {
        guard let country else { return self }
        return (hasSuffix(".") ? String(dropLast()) : self).inCountry(country)
    }
}

/// Where a spot stands among your spots of its kind in its country.
struct Standing {
    let pos: Int            // 0 is the best
    let list: [Place]       // that country's ranking, this spot included
    let country: String?    // named only once you've ranked in more than one
}

/// What a spot being logged is compared with.
struct RankTable {
    /// Your ranking of its kind in its country, without it.
    let list: [Place]
    let country: String?
    /// The verdict it's placed under: the last you've given it, counting the one being logged.
    let verdict: Rating
    /// Positions in `list` of the spots it could be asked about: the same verdict, best first.
    let pool: [Int]
    /// Where it goes with nobody to ask about.
    let start: Int
    /// Where it already stands, if you've been before and the verdict hasn't moved.
    let current: Int?

    /// A place among the pool, as a place in the whole list.
    func position(_ i: Int) -> Int {
        if i < pool.count { return pool[i] }
        return pool.last.map { $0 + 1 } ?? start
    }
}

extension Store {
    static func countryName(_ code: String) -> String {
        code.isEmpty ? "" : (Locale.current.localizedString(forRegionCode: code) ?? code)
    }

    /// Your places of one kind in one country, best first.
    func ranked(_ e: Experience, country: String) -> [Place] { ranked(e).filter { countryKey($0) == country } }

    /// The countries you've ranked this kind in (every kind for nil), the one with the most spots first.
    func rankedCountries(_ e: Experience? = nil) -> [String] {
        let all = (e.map { [$0] } ?? Experience.allCases).flatMap { ranked($0) }.map { countryKey($0) }.filter { !$0.isEmpty }
        let counts = Dictionary(all.map { ($0, 1) }, uniquingKeysWith: +)
        return counts.keys.sorted { counts[$0]! != counts[$1]! ? counts[$0]! > counts[$1]! : $0 < $1 }
    }

    private func countryShown(_ p: Place, _ e: Experience) -> String? {
        let c = countryKey(p)
        guard !c.isEmpty, rankedCountries(e).contains(where: { $0 != c }) else { return nil }
        return Self.countryName(c)
    }

    func standing(of p: Place, _ e: Experience) -> Standing? {
        let list = ranked(e, country: countryKey(p))
        guard let pos = list.firstIndex(where: { Outlet.same($0, p) }) else { return nil }
        return Standing(pos: pos, list: list, country: countryShown(p, e))
    }

    /// Who to ask about for this place and verdict. `editing` is the visit being changed: its old verdict doesn't count.
    /// `date` and `moment` are the visit's: one from before your last time there doesn't change what you think now.
    func rankTable(for p: Place, verdict: Rating, editing: String?, date: Date, moment: String) -> RankTable {
        let e = p.experience, all = ranked(e, country: countryKey(p))
        let list = all.filter { !Outlet.same($0, p) }
        var this = Visit(id: editing ?? "new", place: p, visitDate: date, moment: moment, rating: verdict, vibes: [], answers: [:], note: "", with: [])
        this.loggedAt = editing.map { id in visits.first { $0.id == id }?.loggedAt } ?? .now
        let others = visits.filter { $0.id != editing && $0.place.experience == e && Outlet.same($0.place, p) }
        let tier = Facts.spots(others + [this]).first?.rating.rawValue ?? verdict.rawValue
        let tiers = list.map { verdictOrNever($0).rawValue }
        var pool = list.indices.filter { tiers[$0] == tier }
        // A tea, dessert or bakery spot is compared with its own sort (as soon as you have one), not with espresso bars.
        if e == .coffee {
            let mine = KindHints.cafeKind(p.name) == .coffee
            let alike = pool.filter { (KindHints.cafeKind(list[$0].name) == .coffee) == mine }
            if !alike.isEmpty { pool = alike }
        }
        let here = all.firstIndex { Outlet.same($0, p) }
        return RankTable(list: list, country: countryShown(p, e), verdict: Rating(rawValue: tier) ?? verdict, pool: pool,
                         start: tiers.firstIndex { $0 <= tier } ?? list.count,
                         current: here.flatMap { verdictOrNever(p).rawValue == tier ? $0 : nil })
    }
}

/// Placing a spot in your ranking: two spots side by side, tap the one that wins. Only spots with the same verdict in
/// the same country are asked about, so it's a couple of taps, and a repeat visit keeps its place without any.
struct RankCompare: View {
    let place: Place
    let verdict: Rating
    var editing: String? = nil
    /// When the visit was: the last one there is the one that counts.
    var date = Date.now
    var moment = ""
    /// Position in this country's ranking, from 0 (best). Nil until placed.
    @Binding var rank: Int?
    /// Placed by your own answers, not by us.
    var compared: Binding<Bool> = .constant(false)
    @EnvironmentObject var store: Store
    @State private var table: RankTable?
    @State private var duel = RankDuel(count: 0)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let table {
                if let rank { settled(rank, table) } else if !duel.settled { question(table) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Weight.settle, value: duel)
        .animation(Weight.settle, value: rank)
        .onAppear { if table == nil { deal() } }
        .onChange(of: verdict) { _, _ in deal() }
        .onChange(of: date) { _, _ in deal() }
        .onChange(of: moment) { _, _ in deal() }
    }

    /// Works out who to ask about. A verdict that doesn't move it (an older visit than your last, or the same verdict
    /// again) leaves the answers alone.
    private func deal() {
        let t = store.rankTable(for: place, verdict: verdict, editing: editing, date: date, moment: moment)
        if let table, table.verdict == t.verdict { return }
        table = t
        duel = RankDuel(count: t.pool.count)
        rank = t.current ?? (t.pool.isEmpty ? t.start : nil)
        compared.wrappedValue = false
    }

    @ViewBuilder private func settled(_ rank: Int, _ t: RankTable) -> some View {
        let e = place.experience
        let line = (t.list.isEmpty ? e.yourFirst : e.ofYours(t.list.count + 1)).inCountry(t.country)
        // Only once you've said which one wins, only on the verdict you said it for, and never under a bad verdict:
        // "#9 of your 9" isn't something to be told about a place you won't go back to.
        if compared.wrappedValue, t.verdict == verdict, verdict.rawValue >= Rating.solid.rawValue {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: "#\(rank + 1)").typo(.large).foregroundStyle(Theme.primaryText)
                Text(line).font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            if !t.pool.isEmpty {
                Button("Redo the ranking") { duel = RankDuel(count: t.pool.count); self.rank = nil }
                    .font(Typo.secondary).foregroundStyle(Theme.primaryText)
            }
        } else if !t.pool.isEmpty, verdict.rawValue >= Rating.solid.rawValue {
            // It has a place already, from before or from its verdict: moving it is still a tap away, and says what it does.
            Button("Compare it with your others") { duel = RankDuel(count: t.pool.count); self.rank = nil }
                .font(Typo.secondary).foregroundStyle(Theme.primaryText)
        }
    }

    @ViewBuilder private func question(_ t: RankTable) -> some View {
        let cuisine = place.realCuisine
        let i = duel.rival { cuisine != nil && t.list[t.pool[$0]].realCuisine == cuisine }
        let rival = t.list[t.pool[i]]
        VStack(alignment: .leading, spacing: 4) {
            Text("Which one wins?").typo(.section).foregroundStyle(Theme.ink)
            Text(t.verdict.word.inCountry(t.country)).font(Typo.secondary).foregroundStyle(Ember.ink2)
        }
        .accessibilityElement(children: .combine)
        HStack(alignment: .top, spacing: 12) {
            RankContender(place: place, line: place.areaName ?? place.cityName) { answer(.better, i, t) }
            RankContender(place: rival, line: store.visits(at: rival).first.map { MySpotsView.lastLine($0.visitDate) } ?? rival.area) { answer(.worse, i, t) }
                .id(rival.id)
                .transition(.opacity)
        }
        Button("Too close to call") { answer(.same, i, t) }
            .font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.primaryText)
            .frame(maxWidth: .infinity, minHeight: 40)
        // The first time only: what the taps are for.
        FirstUseHint("rank-country", String(localized: "You're only asked about spots with the same verdict, in the same country."))
    }

    private func answer(_ a: RankDuel.Answer, _ i: Int, _ t: RankTable) {
        var d = duel
        d.answer(a, against: i)
        duel = d
        if d.settled {
            rank = t.position(d.spot)
            compared.wrappedValue = true
            Haptics.ranked()
        } else {
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }
}

/// One side of "Which one wins?": its picture, its name, and a line to jog your memory.
struct RankContender: View {
    let place: Place
    let line: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                SpotHero(place: place, size: CGSize(width: 340, height: 400))
                    .frame(maxWidth: .infinity).frame(height: 180)
                    .clipShape(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                if !line.isEmpty { Text(line).font(Typo.caption).foregroundStyle(Ember.ink2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true) }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
