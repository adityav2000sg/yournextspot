#if !APPCLIP
import SwiftUI
import CoreLocation
import MapKit

// MARK: - Ask Chili: "book Zuma for 4 tomorrow at 7"

/// What a booking already knows while Ask waits for the place.
struct BookingNote { var want: TableWant; var also: String; var step: TableTalk.Step = .details }

extension AskTalk {
    /// What was on screen when they asked: "book it", "make it 8 instead".
    private var onScreen: AskReply? { before }

    /// The phone's own reading, in the shape the server gives.
    static func filters(_ b: BookingAsk, _ guess: AskFilters) -> AskFilters {
        var f = AskFilters()
        f.intent = .book; f.booking = b.what.rawValue
        f.place = b.place
        f.where = guess.where; f.kind = guess.kind; f.dishes = guess.dishes
        // "in Rome" isn't part of a name, and a name that is only the city isn't one.
        if !f.where.isEmpty, AskDiary.fold(f.place) == AskDiary.fold(f.where) { f.place = "" }
        f.from = b.want.day?.description ?? ""; f.to = f.from; f.time = b.want.clock; f.party = b.want.party
        return f
    }

    /// Without the server, a bare answer to what Ask just asked, or a small change to the table on screen.
    func heard(_ q: String, _ f: AskFilters) -> AskFilters {
        guard f.intent != .safety, f.intent != .book else { return f }
        let words = q.split(separator: " ").count
        if halfTable != nil, words <= 6 {
            var g = AskFilters(); g.intent = .book; g.booking = "new"
            g.place = BookingAsk.name(" " + q.prefix(1).lowercased() + q.dropFirst()).ifEmpty(q.trimmingCharacters(in: .punctuationCharacters))
            return g
        }
        guard onScreen?.table != nil, words <= 8 else { return f }
        var rest = " " + q + " "
        let m = BookingAsk.clock(&rest), n = BookingAsk.party(&rest), d = TripAsk.read(rest, today: TripDay(.now, .current)).first
        guard m != nil || n > 0 || d != nil else { return f }
        var g = AskFilters(); g.intent = .book; g.booking = "new"
        g.time = m.map { String(format: "%02d:%02d", $0 / 60, $0 % 60) }; g.party = n; g.from = d?.description ?? ""
        return g
    }

    func book(_ f: AskFilters, _ q: String, guessed: Bool, _ s: Store) async -> AskReply {
        let want = TableWant(day: TableWant.day(f.from), minutes: f.time.flatMap(TableWant.minutes), party: f.party)
        let also = f.diets.formatted(.list(type: .and)), half = halfTable
        halfTable = nil
        switch f.booking {
        case "show", "cancel", "change": return await mine(f, want)
        default: break
        }
        // Still about the table on screen.
        if let t = onScreen?.table, f.place.isEmpty && f.dishes.isEmpty && f.where.isEmpty || AskDiary.sameName(t.place.name, f.place) {
            // The server sends the whole of it again: only what's different from what it knew was said now.
            t.hear(changed(want))
            if !also.isEmpty { t.also = also }
            return reply(t)
        }
        var note = BookingNote(want: want, also: also)
        if let half {
            note.want = TableWant(day: want.day ?? half.want.day, minutes: want.minutes ?? half.want.minutes, party: want.party > 0 ? want.party : half.want.party)
            if also.isEmpty { note.also = half.also }
        }
        // "Book a table" under places for a New Year's dinner for two: that's the night, and that's how many.
        if half == nil, let was = asked, was.intent == .places, let on = onScreen, f.place.isEmpty || on.picks.contains(where: { AskDiary.sameName($0.place.name, f.place) }) {
            let known = plan(was)
            note.want = TableWant(day: note.want.day ?? known.day, minutes: note.want.minutes, party: note.want.party > 0 ? note.want.party : known.party)
        }
        if f.place.isEmpty {
            // "Book it": the one thing on screen, or which of them.
            if meansThose(f) || f.dishes.isEmpty && f.cuisines.isEmpty && f.where.isEmpty && f.vibes.isEmpty && f.kind == "any", let was = onScreen {
                if let v = was.visit, was.choices.isEmpty { return await start(v.place, note) }
                let there = was.picks.filter(\.onMaps).map(\.place)
                if there.count == 1 { return await start(there[0], note) }
                if there.count > 1 { return which(there.map { ($0, $0.subtitle) }, note) }
            }
            // "Book somewhere quiet for sushi on Friday": places with a vote behind them, then which one.
            if !f.dishes.isEmpty || !f.cuisines.isEmpty || !f.where.isEmpty || !f.vibes.isEmpty || f.kind != "any" {
                var g = f
                g.intent = .places; g.booking = nil; g.time = nil
                let found = await places(g, q, s, guessed: guessed), there = found.picks.filter(\.onMaps)
                guard !there.isEmpty else { return found }
                return which(there.map { ($0.place, $0.spot.vote.line) }, note)
            }
            halfTable = note
            return AskReply(pose: .declining(.question), title: String(localized: "Where shall I book?"), lines: [String(localized: "Name the place. If there are a few, add the area or the city.")])
        }
        // On the map only: looking a place up needs a signal, and so does their page.
        guard Connectivity.shared.online else { return AskReply(pose: .declining(.drop), title: String(localized: "You're offline."), lines: [String(localized: "Booking needs a signal. Ask me again when you have one.")]) }
        let there = await Self.named(f.place, f.where, s)
        if there.isEmpty {
            halfTable = note
            return AskReply(pose: .declining(.question), title: String(localized: "I can't find \(f.place)."), lines: [String(localized: "Check the name, or add the city it's in.")])
        }
        if there.count == 1 { return await start(there[0], note) }
        return which(there.map { ($0, $0.subtitle) }, note)
    }

    /// The one night the places on screen are for, if there is one, and how many are going.
    private func plan(_ f: AskFilters) -> TableWant {
        let today = TripDay(.now, .current)
        var day = f.to.isEmpty || f.to == f.from ? TableWant.day(f.from) : nil
        if day == nil, f.from.isEmpty, today.m == 12, f.occasion == AskGuess.newYear { day = TableWant.day(String(today.description.prefix(4)) + "-12-31") }
        return TableWant(day: day.flatMap { $0 >= today ? $0 : nil }, minutes: nil, party: f.party)
    }

    /// What they said now, without what the table on screen already knew.
    private func changed(_ w: TableWant) -> TableWant {
        guard let was = lastTable else { return w }
        return TableWant(day: w.day == was.day ? nil : w.day, minutes: w.minutes == was.minutes ? nil : w.minutes, party: w.party == was.party ? 0 : w.party)
    }

    private func which(_ l: [(Place, String)], _ note: BookingNote) -> AskReply {
        halfTable = note
        return AskReply(pose: .holding(.pin), title: String(localized: "Which one?"), options: l.prefix(4).map { .init(id: $0.0.id, label: $0.0.name, line: $0.1, what: .place($0.0)) })
    }

    private func start(_ p: Place, _ note: BookingNote) async -> AskReply {
        // Both at once: how many are left this month, and how the place takes bookings.
        async let left: Void = BookCount.shared.refresh()
        let ways = await BookingWays.of(p)
        await left
        // One they already have there: that's the one they mean, unless it's for another day.
        if let t = Tables.shared.at(p), note.want.day == nil || note.want.day == t.want.day {
            let talk = TableTalk(t, ways: ways, counts: true)
            if note.want.minutes != nil || note.want.party > 0 { talk.hear(note.want) }
            return reply(talk)
        }
        // Started before and not finished: still the same booking.
        let was = Tables.shared.tried.flatMap { Outlet.same($0.place, p) ? $0.id : nil }
        return reply(TableTalk(place: p, want: note.want, ways: ways, counts: true, also: note.also, id: was ?? UUID()))
    }

    /// A table they have: to see, change or cancel.
    private func mine(_ f: AskFilters, _ want: TableWant) async -> AskReply {
        Tables.shared.turnOver(store: Store.shared)
        let all = Tables.shared.all, change = f.booking == "change", cancel = f.booking == "cancel"
        var fit = f.place.isEmpty ? all : all.filter { AskDiary.sameName($0.place.name, f.place) }
        // For a change the day said is the new one.
        if !change, let from = TableWant.day(f.from), !fit.isEmpty { let to = TableWant.day(f.to) ?? from; fit = fit.filter { t in t.want.day.map { $0 >= from && $0 <= to } ?? false } }
        if f.place.isEmpty, change || cancel, let t = onScreen?.table?.held { fit = [t] }
        let note = BookingNote(want: change ? want : TableWant(), also: "", step: cancel ? .cancelling : change ? .changing : .booked)
        guard let first = fit.first else {
            return AskReply(pose: .holding(.ring), title: f.place.isEmpty ? String(localized: "No tables to come.") : String(localized: "I don't have a table at \(f.place)."),
                            lines: [String(localized: "I only know the ones you told me about. For any other, their confirmation has the way to change it.")])
        }
        if fit.count == 1 { return await open(first, note) }
        halfTable = note
        return AskReply(pose: .holding(.pin), title: f.booking == "show" ? String(localized: "Your tables.") : String(localized: "Which one?"),
                        options: fit.prefix(5).map { .init(id: $0.id.uuidString, label: $0.place.name, line: TableTalk.when($0), what: .table($0)) })
    }
    private func open(_ t: BookedTable, _ note: BookingNote) async -> AskReply {
        let talk = TableTalk(t, ways: await BookingWays.of(t.place), counts: true)
        switch note.step {
        case .cancelling: talk.cancel()
        case .changing: talk.change(); talk.hear(note.want)
        default: break
        }
        return reply(talk)
    }

    /// One of the places or tables offered.
    func choose(_ o: AskReply.Option) async {
        run += 1
        let me = run, note = halfTable ?? BookingNote(want: TableWant(), also: "")
        halfTable = nil
        stage = .looking([String(localized: "Finding how they take bookings")])
        let r: AskReply
        switch o.what { case .place(let p): r = await start(p, note); case .table(let t): r = await open(t, note) }
        guard me == run else { return }
        stage = .answered(r); turn += 1
    }

    /// Their page was open when Chili closed, or they were on the phone: asked once, the next time they open Ask.
    func resume() async {
        guard Tables.isOn, case .resting = stage, let o = Tables.shared.open, !o.asked, o.table.ends > .now else { return }
        Tables.shared.askedOnce()
        run += 1
        let me = run, ways = await BookingWays.of(o.table.place)
        guard me == run, case .resting = stage else { return }
        let t = TableTalk(o.table, ways: ways, counts: true, step: .details)
        t.ask()
        question = o.table.place.name
        stage = .answered(reply(t)); turn += 1
    }

    private func reply(_ t: TableTalk) -> AskReply {
        t.onChange = { [weak self, weak t] in if let self, let t { self.follow(t) } }
        return Self.said(t)
    }
    private static func said(_ t: TableTalk) -> AskReply {
        let form = AskForm(t.place.experience)
        let pose: AskPose = switch t.step {
        case .details: t.want.isWhole || t.ways.walkIns ? .holding(form) : .declining(.question)
        case .booked: .holding(form)
        case .full: .holding(.pin)
        case .gone: .holding(.ring)
        case .asked, .changing, .cancelling: .resting
        }
        return AskReply(pose: pose, title: t.title, lines: t.lines, table: t)
    }
    /// The table on screen changed: the words and the shape go with it.
    private func follow(_ t: TableTalk) {
        guard case .answered(let r) = stage, r.table === t else { return }
        // In the same breath as the change itself: once that has been made.
        Task { @MainActor in
            guard case .answered(let r) = stage, r.table === t else { return }
            withAnimation(Weight.fade) { stage = .answered(Self.said(t)) }
        }
    }

    /// Every place of that name they could mean, nearest first: their own spots and their friends', then the map.
    private static func named(_ name: String, _ city: String, _ s: Store) async -> [Place] {
        // No clock on this: the first time, iOS is asking them whether Chili may know.
        let here = await Whereabouts.shared.current() != nil ? Whereabouts.shared.here : nil
        var centre = here ?? (s.city.id.isEmpty ? nil : s.city.center)
        var known = (s.visits.map(\.place) + s.wantToGo + s.friendVisits.map(\.place)).filter { AskDiary.sameName($0.name, name) && $0.lat != 0 && !ClosedPlaces.shared.isClosed($0) }
        if !city.isEmpty {
            if let at = await TripMaker.within(8, { await town(city) })?.location?.coordinate { centre = at }
            if let c = centre { known = known.filter { far($0, c) < 60_000 } }
        } else if let c = centre { known = known.filter { far($0, c) < 100_000 } }
        var out: [Place] = []
        func add(_ p: Place) { if !out.contains(where: { $0.id == p.id || ($0.name == p.name && far($0, p.coordinate) < 400) }) { out.append(p) } }
        known.forEach(add)
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = city.isEmpty ? name : "\(name), \(city)"; r.resultTypes = .pointOfInterest
        if let c = centre { r.region = MKCoordinateRegion(center: c, latitudinalMeters: 40_000, longitudinalMeters: 40_000) }
        // One they know already is most likely the one they mean: the map gets less time to add another.
        let items = await TripMaker.within(known.isEmpty ? 8 : 3) { try? await MKLocalSearch(request: r).start().mapItems } ?? []
        for i in PlaceSearch.sure(items) {
            guard let n = i.name, AskDiary.sameName(n, name) || HistoryImport.similarity(name, n) >= 0.6 else { continue }
            let p = Place(item: i)
            // The map answers a name it doesn't have nearby with one on another continent.
            if let c = centre, far(p, c) > 100_000 { continue }
            add(p)
        }
        if let c = centre { out.sort { far($0, c) < far($1, c) } }
        // One they've logged with exactly that name, and no other branch: no question to ask.
        return Array(out.prefix(4))
    }
    private static func far(_ p: Place, _ c: CLLocationCoordinate2D) -> Double { CLLocation(latitude: p.lat, longitude: p.lng).distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude)) }
}
#endif
