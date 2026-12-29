import SwiftUI
import Vortex
import PhotosUI
import ContactsUI
import ImageIO

/// Log a visit, or edit one you've logged: score, when, vibes, what you had, who with, photos, a note.
struct LogVisitView: View {
    let place: Place
    var editing: Visit? = nil
    /// When it happened, if we already know (a booking from your calendar).
    var date: Date? = nil
    /// A friend logged this with you: your own rating of their shared visit (the place, day and who came are theirs).
    var joining: Outing? = nil
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var store: Store
    @State private var visitDate = Date.now
    @State private var result: LogResult?
    @State private var rating: Rating = .goBack
    @State private var rank: Int? = nil
    @State private var moment: String = ""
    @State private var momentTouched = false
    @State private var vibes: Set<String> = []
    @State private var answers: [String] = ["", ""]
    /// What you ordered, dish by dish.
    @State private var dishes: [OrderItem] = []
    @State private var note = ""
    @State private var with: [String] = []
    /// The Chili friends among them, by id: they're tagged and get a notification.
    @State private var withIds: [String] = []
    /// The friends already on it when the form opened: first in the row, so nobody has to scroll to see who's ticked.
    /// Fixed from then on, so faces don't jump about as you tap.
    @State private var firstInRow: Set<String> = []
    /// Adding your rating to a friend's shared visit already says who came; Change opens the full row.
    @State private var changingWho = false
    /// Only you see this visit. nil until it's been chosen.
    @State private var justMe: Bool?
    /// Who was tagged and the bill when the form opened, so saving only re-sends them when they changed.
    @State private var initialTag = ""
    /// The visit being edited had a split, ours or somebody else's.
    @State private var hadBill = false
    /// How a whole-table bill is split, and each person's % or amount as typed.
    @State private var splitMode: OutingBill.Mode = .even
    @State private var splitValues: [String: String] = [:]
    /// Whose share you've set yourself, oldest first: the others make up the rest.
    @State private var splitTyped: [String] = []
    /// By amount, the bill the shares are fitted to. Nil when no total was given: then the total follows the shares.
    @State private var splitWhole: Double?
    /// Names being typed for people in the split who don't have one yet.
    @State private var splitNames: [String: String] = [:]
    @State private var picking = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var photos: [UIImage] = []
    /// Photos picked but still coming in from the library: shown as placeholders so nothing seems stuck.
    @State private var loadingPhotos = 0
    @State private var keptPhotos: [String] = []
    /// Clips: already compressed and written (new ones), or already on the visit (kept ones).
    @State private var videos: [String] = []
    @State private var keptVideos: [String] = []
    @State private var loadingVideos = 0
    /// Set once the clips belong to a saved visit, so closing the sheet doesn't clear them away.
    @State private var clipsSaved = false
    @State private var savedVisit: Visit? = nil
    /// Already logged here that day: the question in place of Log it, and whether you chose to log it separately.
    @State private var sameDay: Visit?
    @State private var separate = false
    @State private var saving = false
    @State private var numberPad = false
    @State private var loaded = false
    @State private var confirmDelete = false
    @State private var costIsTable = false
    @State private var pickingDate = false
    @State private var tableSize = 2
    /// Set when a receipt has already worked out your share, so saving doesn't split it again.
    @State private var receiptTable: String?
    /// How many were splitting when the receipt worked out your share; a different table size at save splits it again.
    @State private var receiptPeople = 1
    /// Whether the receipt split the bill evenly (rather than you picking what you had), so a new table size can re-split it.
    @State private var receiptEven = false
    /// What the form looked like once filled in, so Cancel can tell whether anything changed.
    @State private var baseline: String?
    @State private var confirmDiscard = false
    /// The kind you corrected it to (Apple files some tea shops as restaurants), or nil for the place's own.
    @State private var kind: Experience?
    @State private var choosingKind = false
    /// The place as it'll be saved: with your corrected kind, now or on an earlier visit. Without the earlier one,
    /// logging a café again from search (to add a friend, say) opened it as a restaurant.
    private var spot: Place {
        let known = editing == nil ? store.visits(at: place).first?.place.experience : nil
        return place.filed(as: kind ?? known ?? place.experience)
    }

    private var fingerprint: String {
        [String(visitDate.timeIntervalSince1970.rounded()), String(rating.rawValue), String(rank ?? -1), moment, vibes.sorted().joined(separator: ","),
         answers.joined(separator: "\u{1}"), OrderItem.text(dishes), dishes.map { $0.star ? "1" : "0" }.joined(), note, with.joined(separator: ","), String(photos.count + loadingPhotos), keptPhotos.joined(separator: ","),
         (keptVideos + videos).joined(separator: ",") + "/\(loadingVideos)",
         String(costIsTable), String(tableSize), splitMode.rawValue, splitValues.sorted { $0.key < $1.key }.map { $0.key + "=" + $0.value }.joined(separator: ","), kind?.rawValue ?? "", justMe == true ? "me" : ""].joined(separator: "\u{2}")
    }
    private var changed: Bool { baseline.map { $0 != fingerprint } ?? false }

    private var dayWord: String {
        let cal = Calendar.current
        if cal.isDateInToday(visitDate) { return String(localized: "Today") }
        if cal.isDateInYesterday(visitDate) { return String(localized: "Yesterday") }
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: visitDate), to: cal.startOfDay(for: .now)).day ?? 0
        if days < 7 { return String(localized: "\(days) days ago") }
        if days < 14 { return String(localized: "Last week") }
        if days < 28 { return String(localized: "\(days / 7) weeks ago") }
        let months = cal.dateComponents([.month], from: visitDate, to: .now).month ?? 0
        if months <= 1 { return String(localized: "Last month") }
        return visitDate.formatted(.dateTime.month(.wide).year())
    }
    private var people: Int { costIsTable ? max(tableSize, with.count + 1) : 1 }

    // MARK: The split

    private var myID: String { Session.shared.user?.id ?? (AppConfig.demo ? "me" : "") }

    /// Everyone at the table, you first: tagged friends, the other names, then anyone not named.
    private var splitPeople: [BillSplitEditor.Person] {
        // Your friends, then anyone else on the shared visit (a friend's friend): both are people on Chili, by id.
        let mine = store.friends.filter { withIds.contains($0.id) }
        let tagged = mine + members.filter { m in withIds.contains(m.id) && !mine.contains { $0.id == m.id } }.map(\.friend)
        let named = with.filter { n in !tagged.contains { PastVisits.sameName(n, $0.name) } }
        var out = [BillSplitEditor.Person(id: "me", label: String(localized: "You"))]
        out += tagged.map { .init(id: "u:" + $0.id, label: $0.name) }
        out += named.map { n in .init(id: "n:" + n, label: n, stranger: member(named: n) == nil && store.friend(named: n) == nil) }
        let extra = max(0, people - out.count)
        if extra > 0 { out += (1...extra).map { .init(id: "x:\($0)", label: extra == 1 ? String(localized: "Someone else") : String(localized: "Someone else \($0)")) } }
        return out
    }

    /// What the whole table paid: the receipt's total, or what's typed in "What did it cost?".
    private var tableTotal: (symbol: String, value: Double)? {
        guard costIsTable else { return nil }
        if let t = receiptTable, let m = Money.parse(t) { return m }
        guard let i = spot.experience.questions.firstIndex(where: { $0.key == "cost" }), i < answers.count else { return nil }
        return Money.parse(answers[i])
    }

    private var currentBill: OutingBill? {
        guard costIsTable else { return nil }
        let typed = splitPeople.map { p in
            splitMode == .even ? nil : OutingBill.share(splitValues[p.id])
        }
        var total = tableTotal
        var values = typed
        switch splitMode {
        case .even: break
        case .amount:
            // By amount, the shares ARE the bill: the total follows whatever you type, and a blank share is nothing.
            values = typed.map { $0 ?? 0 }
            let sum = values.compactMap { $0 }.reduce(0, +)
            if sum > 0 {
                total = (tableTotal?.symbol ?? Currency.symbol(Currency.code(forCountry: spot.country) ?? ""), (sum * 100).rounded() / 100)
            }
        case .percent:
            // One share left blank takes whatever's left of 100%.
            if typed.filter({ $0 == nil }).count == 1 {
                let rest = 100 - typed.compactMap { $0 }.reduce(0, +)
                if rest >= 0 { values = typed.map { $0 ?? rest } }
            }
        }
        guard let t = total, t.value > 0 else { return nil }
        let table = splitPeople
        let extras = table.filter { $0.id.hasPrefix("x:") }.count
        let parts = zip(table, values).map { p, v -> OutingBill.Part in
            switch p.id.prefix(2) {
            case "u:": return .init(userId: String(p.id.dropFirst(2)), value: v)
            case "n:": return .init(name: String(p.id.dropFirst(2)), value: v)
            default: return p.id == "me" ? (myID.isEmpty ? .init(name: "You", value: v) : .init(userId: myID, value: v)) : .init(name: extras == 1 ? "Someone else" : "Someone else \(p.id.dropFirst(2))", value: v)   // saved in English
            }
        }
        return OutingBill(currency: t.symbol, total: t.value, mode: splitMode, parts: parts)
    }

    /// By amount, the table's total is the shares added up: written back into "What did it cost?" (or the receipt's
    /// total) as you type, so nobody has to redo the sum to the cent.
    private func totalFollowsShares() {
        guard costIsTable, splitMode == .amount, let b = currentBill else { return }
        // Already that number: leave it as it was typed.
        if let t = tableTotal?.value, Self.sameMoney(t, b.total) { return }
        let text = Money.format(b.currency, b.total)
        if receiptTable != nil {
            if receiptTable != text { receiptTable = text }
        } else if let i = spot.experience.questions.firstIndex(where: { $0.key == "cost" }), i < answers.count, answers[i] != text {
            answers[i] = text
        }
    }

    /// What stops saving: a split that doesn't add up.
    private var splitProblem: String? {
        guard costIsTable, splitMode != .even else { return nil }
        guard let b = currentBill else {
            // Without a total there's nothing to take a percentage of, and the split used to be dropped without a word.
            return splitMode == .amount ? String(localized: "Add what the table paid to split it by amount.")
                : String(localized: "Add what the table paid to split it by %.")
        }
        return b.problem
    }

    /// The same total, allowing for how it's written: 100 and over shows without cents.
    private static func sameMoney(_ a: Double, _ b: Double) -> Bool {
        abs(a - b) < 0.005 || Money.format("", a) == Money.format("", b)
    }

    private func setSplitMode(_ m: OutingBill.Mode) {
        splitMode = m
        splitValues = [:]
        splitTyped = []
        splitWhole = m == .amount ? tableTotal?.value : nil
        settleSplit()
    }

    /// Everyone you haven't set a share for splits what's left. By amount with no total there's nothing to fit to.
    private func settleSplit(editing: String? = nil) {
        guard costIsTable, splitMode != .even else { return }
        guard let whole = splitMode == .percent ? 100 : splitWhole else { return }
        let r = OutingBill.settle(splitPeople.map(\.id), values: splitValues, typed: splitTyped, editing: editing, whole: whole, mode: splitMode)
        splitTyped = r.typed
        if r.values != splitValues { splitValues = r.values }
    }

    /// The total was changed by hand (or by a receipt): the shares are fitted to the new one.
    private func totalChanged(_ t: Double?) {
        guard costIsTable, splitMode == .amount else { return }
        if let t, Self.sameMoney(t, splitValues.values.compactMap(OutingBill.share).reduce(0, +)) { return }   // it followed the shares
        splitWhole = t
        settleSplit()
    }

    /// A name for someone in the split who had none: they're on the visit now, with the share they had. A friend's
    /// name tags that friend; anyone else can be sent an invite.
    private func nameInSplit(_ id: String, _ name: String) {
        splitNames[id] = nil
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let n = Int(id.dropFirst(2)) else { return }
        let friend = store.friend(named: name)
        let shown = friend?.name ?? name
        // Already at the table: nothing to add.
        guard !splitPeople.contains(where: { !$0.id.hasPrefix("x:") && $0.id != "me" && PastVisits.sameName($0.label, shown) }) else {
            store.banner = String(localized: "\(shown) is already in the split.")
            return
        }
        let count = people
        let extras = splitPeople.filter { $0.id.hasPrefix("x:") }.count
        with.append(shown)
        var key = "n:" + shown
        if let friend, justMe != true {
            if !withIds.contains(friend.id) { withIds.append(friend.id) }
            key = "u:" + friend.id
        }
        tableSize = max(tableSize, count)
        // Their share comes along, and the ones still without a name close up behind them.
        func move(_ from: String, _ to: String) {
            splitValues[to] = splitValues[from]
            splitValues[from] = nil
            splitTyped = splitTyped.map { $0 == from ? to : $0 }
            splitNames[to] = splitNames[from]
            splitNames[from] = nil
        }
        move(id, key)
        if n < extras { for k in n..<extras { move("x:\(k + 1)", "x:\(k)") } }
    }

    /// The invite for someone in the split who isn't on Chili.
    private var splitInvite: (text: String, url: URL)? {
        guard let link = Session.shared.user?.inviteUrl, let url = URL(string: "\(link)") else { return nil }
        return (String(localized: "I just logged \(spot.name) on Chili and put you down as coming along. Get it and add me: \(link)"), url)
    }

    private var tagFingerprint: String {
        let b = (currentBill.flatMap { try? JSONEncoder().encode($0) }).map { String(decoding: $0, as: UTF8.self) } ?? ""
        return [withIds.sorted().joined(separator: ","), with.joined(separator: ","), b].joined(separator: "|")
    }

    /// Who came, tidied so each person is there once: a typed name that's a friend becomes that friend (their full
    /// name, tagged by id), a tagged friend always has their name on the row, and you're never on your own list.
    /// Without this a shared visit opened as "Anousha" (first name) showed her twice: once as the friend, once
    /// as "Not on Chili yet" with an invite.
    private func normalizeWho() {
        var names: [String] = []
        var ids = withIds.filter { $0 != myID }
        for n in with {
            let t = n.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { continue }
            if let f = store.friend(named: t) {
                if !names.contains(f.name) { names.append(f.name) }
                if !ids.contains(f.id), justMe != true { ids.append(f.id) }
            } else if let f = store.friends.first(where: { ids.contains($0.id) && PastVisits.sameName(t, $0.name) }) {
                if !names.contains(f.name) { names.append(f.name) }
            } else if !names.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) {
                names.append(t)
            }
        }
        for id in ids { if let f = store.friends.first(where: { $0.id == id }), !names.contains(f.name) { names.append(f.name) } }
        if names != with { with = names }
        if ids != withIds { withIds = ids }
    }

    /// A bill saved with the visit, back into the form.
    private func loadSplit(_ b: OutingBill) {
        costIsTable = true
        tableSize = max(2, b.parts.count)
        splitMode = b.mode
        var values: [String: String] = [:]
        var extra = 0
        let table = Set(splitPeople.map(\.id))
        // Someone by id we can't put a name to yet takes one of the names nobody else in the bill has.
        var spare = with.filter { n in table.contains("n:" + n) && !b.parts.contains { $0.name == n } }
        for p in b.parts {
            let key: String
            if let u = p.userId, u != myID, u != "me", !table.contains("u:" + u), !spare.isEmpty { key = "n:" + spare.removeFirst() }
            else if let u = p.userId { key = (u == myID || u == "me") ? "me" : "u:" + u }
            else if let n = p.name, let f = store.friends.first(where: { withIds.contains($0.id) && PastVisits.sameName(n, $0.name) }) { key = "u:" + f.id }
            else if let n = p.name, with.contains(n) { key = "n:" + n }
            else { extra += 1; key = "x:\(extra)" }
            if let v = p.value { values[key] = b.mode == .percent ? OutingBill.number(v) : String(format: "%.2f", v) }
        }
        splitValues = values
        splitTyped = b.mode == .even ? [] : splitPeople.map(\.id).filter { values[$0] != nil }
        splitWhole = b.mode == .amount ? b.total : nil
        if let i = spot.experience.questions.firstIndex(where: { $0.key == "cost" }), i < answers.count {
            answers[i] = Money.format(b.currency, b.total)
        }
    }

    private var tint: Color { spot.experience.color }
    /// Ten photos a visit.
    private var photoRoom: Int { max(0, 10 - photos.count - keptPhotos.count - loadingPhotos) }
    /// Three clips a visit.
    private var videoRoom: Int { max(0, Videos.perVisit - videos.count - keptVideos.count - loadingVideos) }
    /// What one trip to the picker may bring back.
    private var pickRoom: Int { max(1, photoRoom + videoRoom) }
    private var isEdit: Bool { editing != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header.staggerIn(0)
                    if let joining, !changingWho, !joining.names.isEmpty {
                        field(String(localized: "Who came")) { alreadyThere(joining) }.staggerIn(1)
                    } else {
                        field(String(localized: "Who came along?")) { withRow }.staggerIn(1)
                    }
                    scoreCard.staggerIn(2)
                    field(String(localized: "When'd you go?")) {
                        // The day is enough; the meal below says when in the day. A proper field, opening a calendar.
                        Button { withAnimation(Weight.settle) { pickingDate.toggle() } } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "calendar").scaledFont(17, .semibold, cap: 1.35).foregroundStyle(tint)
                                    .frame(width: 36, height: 36).quiet(Corner.shape(10))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(dayWord).font(Typo.caption).foregroundStyle(Ember.ink2)
                                    Text(visitDate.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(Typo.headline).foregroundStyle(Theme.ink)
                                }
                                Spacer()
                                Image(systemName: "chevron.down").scaledFont(13, .bold, cap: 1.35).foregroundStyle(Ember.ink2)
                                    .rotationEffect(.degrees(pickingDate ? 180 : 0))
                            }
                            .padding(12)
                            .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                        }
                        .buttonStyle(.pressable)
                        if pickingDate {
                            DatePicker("Date", selection: $visitDate, in: ...Date.now, displayedComponents: [.date])
                                .datePickerStyle(.graphical).tint(tint)
                                .padding(8)
                                .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                                .transition(.opacity)
                                .onChange(of: visitDate) { _, _ in withAnimation(Weight.settle) { pickingDate = false } }
                        }
                        FlowLayout(spacing: 8) {
                            ForEach(spot.experience.moments, id: \.self) { m in
                                Button { momentTouched = true; moment = m } label: { TagChip(text: loc(m), color: tint, selected: moment == m) }
                                    .buttonStyle(.pressable)
                            }
                        }
                    }
                    .staggerIn(2)
                    // What kind of outing: every kind of spot asks, so a date night at a bar counts as one too.
                    field(String(localized: "What was it?")) {
                        FlowLayout(spacing: 8) {
                            ForEach(VibeWords.occasions(spot.experience), id: \.self) { v in vibeChip(v) }
                            ForEach(vibes.sorted().filter { VibeWords.isOccasion($0) && !VibeWords.occasions(spot.experience).contains($0) }, id: \.self) { v in vibeChip(v) }
                            // The pills are suggestions: your own words become a chip of their own.
                            AddOwnChip { w in OwnWords.addOccasion(w); withAnimation(Weight.settle) { _ = vibes.insert(w) } }
                        }
                    }
                    .staggerIn(3)
                    // The words follow the score: a meh visit gets what let it down, not "Hidden gem".
                    field(VibeWords.low(rating) ? String(localized: "What let it down?") : String(localized: "The vibe")) {
                        FlowLayout(spacing: 8) {
                            ForEach(VibeWords.vibes(spot.experience, rating: rating), id: \.self) { v in vibeChip(v) }
                            // Words this visit was saved with that aren't offered any more still show, so nothing vanishes.
                            ForEach(vibes.sorted().filter { !VibeWords.isOccasion($0) && !VibeWords.vibes(spot.experience, rating: rating).contains($0) }, id: \.self) { v in vibeChip(v) }
                            AddOwnChip { w in withAnimation(Weight.settle) { _ = vibes.insert(w) } }
                        }
                    }
                    .onChange(of: rating) { _, r in
                        // Praise on a bad score (or gripes on a good one) no longer fits, so it comes off.
                        let fits = Set(VibeWords.vibes(spot.experience, rating: r))
                        // Words you typed yourself stay: only our suggestions that no longer fit come off.
                        let ours = Set(VibeWords.allSuggested(spot.experience))
                        withAnimation(Weight.settle) { vibes = vibes.filter { VibeWords.isOccasion($0) || fits.contains($0) || !ours.contains($0) } }
                    }
                    field(String(localized: "The bill")) {
                        // Decide first: is this your bill or the whole table's? The receipt and the split follow from it.
                        HStack(spacing: 12) {
                            billOption(String(localized: "Just mine"), "person.fill", on: !costIsTable) { costIsTable = false }
                            billOption(String(localized: "Whole table"), "person.3.fill", on: costIsTable) { costIsTable = true; tableSize = max(tableSize, with.count + 1) }
                        }
                        if costIsTable {
                            Stepper(value: $tableSize, in: max(2, with.count + 1)...20) {
                                Text("Split between \(people) people").font(Typo.body)
                            }
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .emberSurface(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
                        }
                        ReceiptButton(tint: tint, people: people, shared: costIsTable) { r in
                            withAnimation(Weight.settle) {
                                // Fill in what you had only if you haven't typed it yourself.
                                if !r.items.isEmpty, dishes.isEmpty { dishes = r.items.map { OrderItem(name: $0) } }
                                if answers.count > 1 { answers[1] = Money.format(r.currency, r.yourCost) }
                                receiptTable = r.tableTotal.map { Money.format(r.currency, $0) }
                                receiptPeople = people
                                receiptEven = r.tableTotal.map { abs($0 / Double(max(1, people)) - r.yourCost) < 0.01 } ?? false
                            }
                        }
                        // What it cost sits with the bill and the receipt, not further down the page.
                        if let i = spot.experience.questions.firstIndex(where: { $0.key == "cost" }), i < answers.count {
                            Text(spot.experience.questions[i].label).font(Typo.secondary.weight(.semibold)).foregroundStyle(Ember.ink2).padding(.top, 4)
                            CostField(text: $answers[i], country: spot.country, tint: tint)
                            if costIsTable {
                                // Evenly, by % or by amount: a row per person, and whether it adds up. Your share is what you paid.
                                BillSplitEditor(people: splitPeople, currency: tableTotal?.symbol ?? Currency.symbol(Currency.code(forCountry: spot.country) ?? ""),
                                                total: tableTotal?.value, mode: splitMode, values: splitValues, problem: splitProblem,
                                                invite: splitInvite,
                                                onMode: setSplitMode,
                                                onEdit: { id, share in splitValues[id] = share; settleSplit(editing: id) },
                                                onName: nameInSplit,
                                                onAdd: { tableSize = people + 1 },
                                                names: $splitNames)
                                    .padding(.top, 4)
                                    .onChange(of: splitPeople.map(\.id)) { _, _ in settleSplit() }
                                    .onChange(of: tableTotal?.value) { _, t in totalChanged(t) }
                                    .onChange(of: splitValues) { _, _ in totalFollowsShares() }
                            }
                        }
                    }
                    ForEach(Array(spot.experience.questions.enumerated()).filter { $0.element.key != "cost" && $0.offset < answers.count }, id: \.offset) { i, q in
                        field(q.label) {
                            if q.key == "cost" {
                                CostField(text: $answers[i], country: spot.country, tint: tint)
                            } else if q.key == "order" {
                                DishListEditor(items: $dishes, placeholder: VibeWords.low(rating) ? String(localized: "So nobody orders it again") : q.placeholder, tint: Ember.ember)
                            } else {
                                TextField(q.key == "order" && VibeWords.low(rating) ? String(localized: "So nobody orders it again") : q.placeholder, text: $answers[i])
                                    .font(Typo.body)
                                    .padding(16)
                                    .quiet(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
                            }
                        }
                    }
                    field(String(localized: "Pics or it didn't happen")) { photoRow }
                    field(String(localized: "Notes to future you")) {
                        TextField("What to order, what to skip, where to sit", text: $note, axis: .vertical)
                            .lineLimit(3...6)
                            .font(Typo.body)
                            .padding(16)
                            .quiet(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
                    }
                    // Only worth asking when friends could see it at all (or it's already yours alone).
                    // Not while adding your rating to a friend's shared visit: that one is for the people who came.
                    if joining == nil, Session.shared.user?.shareVisits == true || justMe == true {
                        field(String(localized: "Who can see this?")) {
                            HStack(spacing: 12) {
                                option(String(localized: "Friends"), "person.2.fill", on: justMe != true) { setJustMe(false) }
                                option(String(localized: "Just me"), "lock.fill", on: justMe == true) { setJustMe(true) }
                            }
                            if justMe == true {
                                Text(isShared ? "Your side comes off the shared visit and friends stop seeing it. Everyone else who came keeps theirs."
                                              : "It's on your map and in your Passport, and nowhere your friends can see. Nobody who came is told.")
                                    .font(Typo.caption).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                                    .transition(.opacity)
                            }
                        }
                    }
                    if isEdit {
                        Button("Delete this visit", role: .destructive) { confirmDelete = true }
                            .font(Typo.body).frame(maxWidth: .infinity, minHeight: 44)
                            // On the button, so the question opens from it (on the whole sheet it floated mid-screen).
                            .confirmationDialog(editing.map(Outing.deleteQuestion) ?? String(localized: "Delete this visit and its photos?"), isPresented: $confirmDelete, titleVisibility: .visible) {
                                Button("Delete", role: .destructive) {
                                    if let editing { withAnimation { store.undoable(String(localized: "Deleted your visit to \(editing.place.name)")) { store.deleteVisit(editing) } } }
                                    dismiss()
                                }
                            }
                    }
                }
                .padding(.horizontal, Theme.margin)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(Theme.ground)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isEdit ? "Edit visit" : joining != nil ? "Your rating" : "How'd it go?")
            .navigationBarTitleDisplayMode(.inline)
            // A solid bar: nothing on the form shows through the title as it scrolls under.
            .toolbarBackground(Theme.ground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .solidTopEdge()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if changed { confirmDiscard = true } else { dismiss() } }
                        .confirmationDialog("Discard your changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                            Button("Discard changes", role: .destructive) { dismiss() }
                            Button("Keep editing", role: .cancel) {}
                        }
                }
            }
            .onPreferenceChange(NumberPadUp.self) { up in Task { @MainActor in numberPad = up } }
            .safeAreaInset(edge: .bottom) {
                if !numberPad {
                VStack(spacing: 8) {
                    // Says why Save waits: a split that doesn't add up.
                    if let splitProblem {
                        Text(splitProblem).font(.system(.subheadline, weight: .medium)).foregroundStyle(Ember.ember)
                            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                            .transition(.opacity)
                    }
                    if let sameDay {
                        sameDayStep(sameDay)
                    } else {
                        PrimaryButton(title: saving ? String(localized: "Saving…") : (isEdit ? String(localized: "Save changes") : String(localized: "Log it"))) { save() }
                            .disabled(saving || splitProblem != nil)
                    }
                }
                .animation(Weight.settle, value: splitProblem)
                .animation(Weight.fade, value: sameDay?.id)
                .padding(.horizontal, Theme.margin).padding(.vertical, 12)
                .background(Theme.ground)
                } else {
                    HStack {
                        Spacer()
                        Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                            .font(Typo.headline).buttonStyle(.textLink).frame(minWidth: 60, minHeight: 44).contentShape(Rectangle())
                    }
                    .padding(.horizontal, Theme.margin)
                    .background(Theme.ground)
                }
            }
            .onChange(of: with) { _, names in
                // A friend taken off "who came" is untagged too.
                let gone = store.friends.filter { f in !names.contains { $0 == f.name || store.friend(named: $0)?.id == f.id } }.map(\.id)
                if !gone.isEmpty { withIds.removeAll { gone.contains($0) } }
            }
            .sheet(isPresented: $picking) {
                WhoWasThereSheet(selected: $with, friendIds: $withIds).environmentObject(store)
            }
            .fullScreenCover(item: $savedVisit) { v in
                MomentView(visit: v, rank: rank.map { $0 + 1 }, result: result ?? LogResult(spotNumber: store.spotCount, newArea: false, firstTime: true, visitsThisMonth: 1)) {
                    savedVisit = nil; dismiss()
                    PastVisits.shared.logScreenClosed()
                }
            }
            .onChange(of: photoItems) { _, items in
                // Each pick adds to what's there, then the picker starts empty again, so opening it twice never
                // re-adds or reshuffles earlier picks. Photos come in one by one, shrunk off the main thread.
                guard !items.isEmpty else { return }
                photoItems = []
                let clips = Array(items.filter(Videos.isVideo).prefix(videoRoom))
                let picked = Array(items.filter { !Videos.isVideo($0) }.prefix(photoRoom))
                if items.filter(Videos.isVideo).count > clips.count {
                    store.banner = String(localized: "Three videos a visit. The first \(Videos.perVisit) are in.")
                }
                withAnimation(Weight.settle) { loadingPhotos += picked.count; loadingVideos += clips.count }
                Task {
                    for item in picked {
                        let img = await PhotoLoad.image(item)
                        withAnimation(Weight.settle) {
                            loadingPhotos = max(0, loadingPhotos - 1)
                            if let img { photos.append(img) }
                        }
                    }
                }
                // Clips are cut to a minute and shrunk to 720p HEVC as they come in, one at a time.
                Task {
                    for item in clips {
                        let name = await VideoPrep.importClip(item)
                        withAnimation(Weight.settle) {
                            loadingVideos = max(0, loadingVideos - 1)
                            if let name { videos.append(name) } else { store.banner = String(localized: "That video couldn't be added.") }
                        }
                    }
                }
            }
            // A different day isn't the same visit: the question goes, and Log it asks again if it needs to.
            .onChange(of: visitDate) { _, _ in if sameDay != nil { sameDay = nil }; separate = false }
            .onChange(of: visitDate) { _, d in
                if !momentTouched { withAnimation(Weight.settle) { moment = spot.experience.moment(at: d) } }
            }
            // Cancelled: the clips written for this log go too (saved ones belong to the visit).
            .onDisappear { if !clipsSaved { Videos.discard(videos) } }
            .task { await refreshShared() }
            .onAppear {
                prefill()
                // After the form settles (a moment picked from the date and so on), that's the starting point.
                Task { @MainActor in if baseline == nil { baseline = fingerprint } }
            }
        }
        .interactiveDismissDisabled(changed && savedVisit == nil)
        .sessionErrors()
    }

    private func prefill() {
        guard !loaded else { return }
        loaded = true
        // Came from checking a calendar booking's place page: it's that booking being logged, on its date.
        let booked = date ?? CalendarWatch.shared.checkingDate(for: spot)
        if editing == nil, let booked {
            visitDate = min(booked, .now)
            moment = spot.experience.moment(at: booked)
        }
        if let v = editing {
            visitDate = v.visitDate
            rating = v.rating
            moment = v.moment
            momentTouched = true
            vibes = Set(v.vibes)
            answers = spot.experience.questions.map { v.answer($0.key) ?? "" }
            dishes = v.orderItems
            note = v.note
            with = v.with
            withIds = v.withIds
            justMe = v.justMe
            takeShared(v)
            keptPhotos = v.photoFiles
            keptVideos = v.videoFiles
        } else if let o = joining {
            // Their shared visit: the day, the time of day and who came are already set. The rating's yours.
            answers = spot.experience.questions.map { _ in "" }
            visitDate = o.visitDate
            moment = o.moment.flatMap { $0.isEmpty ? nil : $0 } ?? spot.experience.moment(at: o.visitDate)
            momentTouched = true
            with = o.names
            withIds = o.people.map(\.id)
            normalizeWho()
            if let b = o.bill { loadSplit(b) }
        } else {
            answers = spot.experience.questions.map { _ in "" }
            moment = spot.experience.defaultMoment
            #if DEBUG
            // Screenshots: `-sameDay` opens on the question, as if you'd logged this place earlier today.
            if Launch.has("-sameDay"), let v = store.visits.first(where: { $0.place.id == spot.id }) ?? store.visits.first {
                var earlier = v; earlier.visitDate = Calendar.current.date(bySettingHour: 13, minute: 0, second: 0, of: .now) ?? .now
                sameDay = earlier
            }
            #endif
            if Launch.has("-moment") {
                savedVisit = Visit(id: "demo-moment", place: spot, visitDate: .now, moment: moment, rating: .obsessed, rank: 1,
                                   vibes: ["Date night", "Worth the wait"], answers: [:], note: "", with: ["Priya"])
            }
        }
        firstInRow = Set(withIds)
        initialTag = tagFingerprint
    }

    /// Who came and the bill on a visit being edited. Shared, they're everyone's: what the others see is where the edit
    /// starts, not what this phone last had. A split somebody else typed, or one from before a reinstall, used to open as
    /// "Just mine", and an old one could be saved over a newer one. Your own change still on its way up stands.
    private func takeShared(_ v: Visit) {
        var bill = v.bill
        if let id = v.outingId, let o = OutingStore.shared.byId[id], !store.sharedPartWaiting(v.id) {
            bill = o.bill
            for m in o.people where !withIds.contains(m.id) { withIds.append(m.id); if !with.contains(where: { PastVisits.sameName($0, m.name) }) { with.append(m.name) } }
            for g in o.guestNames where !with.contains(where: { $0.caseInsensitiveCompare(g) == .orderedSame }) { with.append(g) }
        }
        normalizeWho()
        hadBill = bill != nil
        if let bill { loadSplit(bill) }
    }

    /// The shared copy, fetched as the form opens: taken only while nothing on the form has been touched.
    private func refreshShared() async {
        guard let v = editing, let id = v.outingId, !AppConfig.demo else { return }
        let had = OutingStore.shared.byId[id].map { "\($0.updatedAt ?? .distantPast)" }
        guard let o = await OutingStore.shared.get(id), had != "\(o.updatedAt ?? .distantPast)", !changed, !numberPad else { return }
        costIsTable = false; splitValues = [:]; splitTyped = []; splitMode = .even
        with = v.with; withIds = v.withIds
        takeShared(v)
        initialTag = tagFingerprint
        await Task.yield()
        baseline = fingerprint
    }

    /// A different kind: its own questions (keeping answers that carry over) and a fresh ranking against that list.
    private func setKind(_ e: Experience) {
        guard e != spot.experience else { return }
        let old = Dictionary(zip(spot.experience.questions.map(\.key), answers), uniquingKeysWith: { a, _ in a })
        withAnimation(Weight.settle) {
            kind = e
            answers = e.questions.map { old[$0.key] ?? "" }
            rank = nil
            if !momentTouched { moment = e.moment(at: visitDate) }
        }
    }

    /// Your visit to this place on the day you picked, if there is one (a new log only).
    private var sameDayVisit: Visit? {
        guard !isEdit, joining == nil else { return nil }
        return store.visits.first { $0.place.id == spot.id && Calendar.current.isDate($0.visitDate, inSameDayAs: visitDate) }
    }

    /// "You logged this today. Add to that visit?": in the bar where Log it was, not a pop-up.
    private func sameDayStep(_ v: Visit) -> some View {
        let date = v.visitDate.formatted(.dateTime.weekday(.wide).day().month(.wide))
        let ask = Calendar.current.isDateInToday(v.visitDate) ? String(localized: "You logged this today. Add to that visit?")
            : Calendar.current.isDateInYesterday(v.visitDate) ? String(localized: "You logged this yesterday. Add to that visit?")
            : String(localized: "You logged this on \(date). Add to that visit?")
        return VStack(spacing: 12) {
            VStack(spacing: 4) {
                Text(ask)
                    .typo(.group).foregroundStyle(Ember.ink)
                Text(v.moment.isEmpty ? "Your new photos, notes and dishes go on your earlier visit. Its verdict stays."
                     : "Your new photos, notes and dishes go on your \(loc(v.moment).lowercased()) visit. Its verdict stays.")
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2)
            }
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            PrimaryButton(title: saving ? String(localized: "Adding…") : String(localized: "Add to that visit")) { addToSameDay(v) }
                .disabled(saving || splitProblem != nil)
            Button("Log separately") { separate = true; sameDay = nil; save() }
                .buttonStyle(.textLink)
                .frame(minHeight: 44)
                .disabled(saving || splitProblem != nil)
        }
        .transition(.opacity)
    }

    /// What it cost, as it's saved: your share under "cost", and the whole table's total beside it.
    private func costAnswers() -> [String: String] {
        var a: [String: String] = [:]
        if let i = spot.experience.questions.firstIndex(where: { $0.key == "cost" }), i < answers.count {
            let typed = answers[i].trimmingCharacters(in: .whitespaces)
            guard !typed.isEmpty else { return [:] }
            a["cost"] = typed
            if let t = receiptTable {
                a["costTable"] = t          // the receipt sheet already worked out your share
                // ...unless the table size changed after scanning: split the total again for the new number.
                if costIsTable, receiptEven, people != receiptPeople, let m = Money.parse(t) { a["cost"] = Money.format(m.symbol, m.value / Double(people)) }
            } else if costIsTable, let m = Money.parse(typed) {
                // A bill for the whole table is kept as the table total, and your cost becomes your fair share.
                a["costTable"] = typed
                a["cost"] = Money.format(m.symbol, m.value / Double(people))
            }
        }
        // Split by % or amount: what you paid is your part of it.
        if let bill = currentBill, bill.mode != .even, bill.problem == nil, let mine = bill.amounts.first {
            a["cost"] = Money.format(bill.currency, mine)
            a["costTable"] = Money.format(bill.currency, bill.total)
        }
        return a
    }

    /// Adds this log's new photos, clips, note, dishes, people and bill to the visit already there that day, as one
    /// change Undo takes back.
    private func addToSameDay(_ v: Visit) {
        guard !saving else { return }
        saving = true
        normalizeWho()
        let picked = photos
        let cost = costAnswers(), bill = currentBill
        let names = with, ids = withIds
        Task {
            let written = await Task.detached(priority: .userInitiated) { picked.compactMap(Photos.save) }.value
            var merged = store.visits.first { $0.id == v.id } ?? v
            let photoRoom = max(0, 10 - merged.photoFiles.count)
            merged.photoFiles += written.prefix(photoRoom)
            Photos.delete(Array(written.dropFirst(photoRoom)))
            let clipRoom = max(0, Videos.perVisit - merged.videoFiles.count)
            merged.videoFiles += videos.prefix(clipRoom)
            Videos.discard(Array(videos.dropFirst(clipRoom)))
            clipsSaved = true
            let before = merged
            for n in names where !store.companyNames(merged).contains(where: { $0.caseInsensitiveCompare(n) == .orderedSame }) { merged.with.append(n) }
            if !merged.isJustMe { for id in ids where !merged.withIds.contains(id) { merged.withIds.append(id) } }
            // A whole-table bill already on that visit stays, unless this log has one of its own.
            if !cost.isEmpty, bill != nil || (merged.bill == nil && merged.answers["costTable"] == nil && merged.outingId.flatMap({ OutingStore.shared.byId[$0]?.bill }) == nil) {
                merged.answers["cost"] = cost["cost"]
                merged.answers["costTable"] = cost["costTable"]
            }
            if let bill { merged.bill = bill; merged.clearBill = nil }
            // Logged as Just me, so what's added here mustn't end up on a visit friends can see.
            if justMe == true { merged.justMe = true; merged.outingId = nil; merged.withIds = [] }
            let n = note.trimmingCharacters(in: .whitespacesAndNewlines)
            if !n.isEmpty, !merged.note.contains(n) { merged.note = merged.note.isEmpty ? n : merged.note + "\n\n" + n }
            var items = merged.orderItems
            for d in dishes where !d.name.trimmingCharacters(in: .whitespaces).isEmpty {
                if let i = items.firstIndex(where: { $0.name.caseInsensitiveCompare(d.name) == .orderedSame }) {
                    items[i].qty += d.qty
                    items[i].star = items[i].star || d.star
                } else {
                    items.append(d)
                }
            }
            if !items.isEmpty {
                merged.answers["dishes"] = OrderItem.encode(items)
                merged.answers["order"] = OrderItem.text(items)
            }
            store.undoable(String(localized: "Added to your visit to \(spot.name)")) { _ = store.log(merged, rankPosition: nil) }
            // New people or a new bill go to the shared visit too.
            if !merged.isJustMe, !merged.withIds.isEmpty || merged.outingId != nil,
               merged.withIds != before.withIds || merged.with != before.with || merged.bill != before.bill { store.shareOuting(merged.id) }
            saving = false
            Haptics.verdictSaved()
            dismiss()
        }
    }

    private func save() {
        guard !saving else { return }
        // A name still being typed in the split counts: the last one first, as naming one moves up those after it.
        if costIsTable {
            for (id, name) in splitNames.sorted(by: { $0.key.localizedStandardCompare($1.key) == .orderedDescending }) { nameInSplit(id, name) }
        }
        // Already logged here that day: ask first (once), in place of the button.
        if !separate, sameDay == nil, let match = sameDayVisit { sameDay = match; return }
        // A friend picked by name (from Contacts or typed) is tagged as that friend, not saved as a stranger.
        normalizeWho()
        saving = true
        // Resizing and writing up to ten photos takes a moment: do it off the main thread, with "Saving…" showing.
        let picked = photos
        Task {
            let written = await Task.detached(priority: .userInitiated) { picked.compactMap(Photos.save) }.value
            finishSave(files: keptPhotos + written)
        }
    }

    private func finishSave(files: [String]) {
        if let editing {
            Photos.delete(editing.photoFiles.filter { !keptPhotos.contains($0) })
            Videos.delete(editing.videoFiles.filter { !keptVideos.contains($0) })
        }
        // The order as rows, plus readable text for older builds.
        if let i = spot.experience.questions.firstIndex(where: { $0.key == "order" }), i < answers.count { answers[i] = OrderItem.text(dishes) }
        var a: [String: String] = [:]
        // Keep answers to questions older builds asked, so editing never loses anything.
        if let editing {
            let current = Set(spot.experience.questions.flatMap { [$0.key] + $0.legacy })
            for (k, v) in editing.answers where !current.contains(k) { a[k] = v }
        }
        for (i, q) in spot.experience.questions.enumerated() where i < answers.count && !answers[i].trimmingCharacters(in: .whitespaces).isEmpty {
            a[q.key] = answers[i].trimmingCharacters(in: .whitespaces)
        }
        a.merge(costAnswers()) { _, new in new }
        a["dishes"] = OrderItem.encode(dishes)
        if dishes.isEmpty { a["order"] = nil }
        let bill = currentBill
        // Just me: the names stay on your visit, but nobody is tagged or told.
        // It leaves a visit it was shared on, too; the others keep theirs.
        let alone = justMe == true
        let tagged = alone ? [] : withIds
        var visit = Visit(id: editing?.id ?? UUID().uuidString.lowercased(), place: spot, visitDate: visitDate, moment: moment, rating: rating,
                          rank: rank.map { $0 + 1 }, vibes: Array(vibes).sorted(), answers: a,
                          note: note.trimmingCharacters(in: .whitespacesAndNewlines), with: with, photoFiles: files,
                          videoFiles: keptVideos + videos, outingId: alone ? nil : joining?.id ?? editing?.outingId, withIds: tagged, bill: bill,
                          // Back to "Just mine" on a shared visit that had a bill: it comes off for everyone.
                          clearBill: !alone && bill == nil && editing?.outingId != nil && (hadBill || editing?.clearBill == true) ? true : nil)
        // Friends tagged (or the bill changed) on this visit: sent after the visit itself, and each new friend gets a notification.
        visit.justMe = justMe
        let tag = (!tagged.isEmpty || visit.outingId != nil) && tagFingerprint != initialTag
        clipsSaved = true
        result = store.undoable(isEdit ? String(localized: "Saved your changes to \(spot.name)") : String(localized: "Logged \(spot.name)")) {
            // You changed the kind here: every visit and list with this place follows.
            if let kind { store.setExperience(kind, forPlace: place.id) }
            return store.log(visit, rankPosition: rank)
        }
        if tag { store.shareOuting(visit.id) }
        if let joining { OutingStore.shared.joined(joining.id) }
        // Tagged a friend: offer to link the older visits with them too, once this screen closes.
        let newlyTagged = tagged.filter { !(editing?.withIds ?? []).contains($0) }
        if !newlyTagged.isEmpty { PastVisits.shared.offerAfterTagging(newlyTagged) }
        // Logged somewhere today in another city: you're there, so Home follows you.
        if !isEdit, Calendar.current.isDateInToday(visitDate), store.city.id != spot.cityKey { store.cityID = spot.cityKey }
        saving = false
        if isEdit {
            Haptics.verdictSaved()
            store.banner = String(localized: "Updated \(spot.name).")
            dismiss()
            PastVisits.shared.logScreenClosed()
        } else {
            savedVisit = visit
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            PlaceThumb(place: spot, size: CGSize(width: 150, height: 150), corner: 14).frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(spot.name).typo(.section)
                Text(spot.subtitle).font(Typo.secondary).foregroundStyle(Ember.ink2)
                Button { choosingKind = true } label: {
                    Text("\(loc(spot.experience.single).capitalized) · change").font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.primaryText)
                        .frame(minHeight: 30)
                }
                .accessibilityLabel("Kind of place: \(loc(spot.experience.single)). Change")
            }
            .confirmationDialog("What kind of place is it?", isPresented: $choosingKind, titleVisibility: .visible) {
                ForEach(Experience.allCases, id: \.self) { e in
                    Button(e.single.capitalized) { setKind(e) }
                }
            }
        }
    }

    private var scoreCard: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 12) {
                RatingSlider(rating: $rating)
                FirstUseHint("verdict", String(localized: "Five verdicts, from Never again to Obsessed. Drag across the card to pick one."))
            }
            CardBox(padding: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    RankCompare(place: spot, verdict: rating, editing: editing?.id, rank: $rank).id(spot.experience)
                    Button("Not the same kind of place?") { choosingKind = true }
                        .font(Typo.caption.weight(.semibold)).foregroundStyle(Theme.primaryText).frame(minHeight: 32)
                }
            }
        }
    }

    /// The people on the shared visit this form belongs to, whether or not they're your friends too.
    private var members: [Outing.Member] {
        joining?.people ?? editing?.outingId.flatMap { OutingStore.shared.byId[$0]?.people } ?? []
    }

    private func member(named name: String) -> Outing.Member? { members.first { PastVisits.sameName(name, $0.name) } }

    /// Friends for the row: the ones already on this visit, then everyone else.
    private var rowFriends: [Friend] {
        store.friends.filter { firstInRow.contains($0.id) } + store.friends.filter { !firstInRow.contains($0.id) }
    }

    /// Adding your rating to a friend's visit: who came is settled, so it's stated, not asked.
    private func alreadyThere(_ o: Outing) -> some View {
        HStack(spacing: 12) {
            PeopleFaces(people: o.faces, size: 40, ring: Theme.ground)
                .accessibilityHidden(true)   // the names are right beside them
            Text(Outing.list(o.names)).font(Typo.headline).foregroundStyle(Theme.ink)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("Change") { withAnimation(Weight.settle) { changingWho = true } }
                .buttonStyle(.textLink)
                .frame(minHeight: 44)
        }
    }

    /// Everyone who came, as faces: friends on Chili first (tap to add, tap again to remove; they stay put with a
    /// tick), then people from Contacts, then the + to add more. Avatars are ready for profile photos and Memoji.
    private var withRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 16) {
                    ForEach(rowFriends) { f in
                        let on = withIds.contains(f.id) || with.contains(f.name)
                        Button {
                            withAnimation(Weight.settle) {
                                if on { with.removeAll { $0 == f.name || store.friend(named: $0)?.id == f.id }; withIds.removeAll { $0 == f.id } }
                                else { with.append(f.name); if !withIds.contains(f.id) { withIds.append(f.id) } }
                            }
                        } label: {
                            face(Avatar(friend: f, size: 52), name: f.name, on: on)
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(f.name)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                    ForEach(store.guestNames(with, tagged: withIds), id: \.self) { name in
                        let m = member(named: name)
                        Button {
                            withAnimation(Weight.settle) {
                                with.removeAll { $0 == name }
                                if let m { withIds.removeAll { $0 == m.id } }
                            }
                        } label: {
                            face(Avatar(friend: m?.friend ?? Friend(id: "contact-" + name, name: name), size: 52), name: name, on: true)
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(name)
                        .accessibilityAddTraits(.isSelected)
                        .accessibilityHint("Takes them off")
                    }
                    Button { picking = true } label: {
                        VStack(spacing: 8) {
                            Image(systemName: "plus").scaledFont(18, .semibold, cap: 1.35).foregroundStyle(Ember.ink)
                                .frame(width: 52, height: 52)
                                .quiet(Circle())
                            Text("Add").font(Typo.caption).foregroundStyle(Ember.ink2)
                        }
                        .frame(width: 62)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Add someone who came")
                }
                .padding(.vertical, 4)
            }
            // Friends newly tagged hear about it, and can add their own rating.
            if !withIds.isEmpty, joining == nil, editing?.outingId == nil, justMe != true {
                Text(withIds.count == 1 ? "They'll get a notification to add their own rating." : "They'll each get a notification to add their own rating.")
                    .font(Typo.caption).foregroundStyle(Ember.ink2)
            }
            // Only people who really aren't on Chili: a friend's first name is that friend, not a stranger to invite.
            // Someone on the shared visit is on Chili too, even when they're a friend's friend and not yours.
            let strangers = store.guestNames(with, tagged: withIds).filter { member(named: $0) == nil }
            if !strangers.isEmpty, let invite = Session.shared.user?.inviteUrl {
                ShareLink(item: String(localized: "I just logged \(spot.name) on Chili and put you down as coming along. Get it and add me: \(invite)")) {
                    Label(strangers.count == 1 ? "Invite \(strangers[0].components(separatedBy: " ").first ?? strangers[0]) to Chili" : "Invite them to Chili",
                          systemImage: "paperplane.fill")
                        .scaledFont(15, .semibold).foregroundStyle(tint)
                }
            }
        }
    }

    private func face(_ avatar: Avatar, name: String, on: Bool) -> some View {
        VStack(spacing: 8) {
            avatar
                .overlay(Circle().strokeBorder(on ? tint : .clear, lineWidth: 3).padding(-4))
                .overlay(alignment: .bottomTrailing) {
                    if on {
                        Image(systemName: "checkmark").scaledFont(10, .bold, cap: 1.35).foregroundStyle(spot.experience.onColor)
                            .frame(width: 20, height: 20).background(tint, in: Circle())
                            .overlay(Circle().strokeBorder(Theme.ground, lineWidth: 2))
                            .offset(x: 3, y: 3)
                            .transition(.opacity)
                    }
                }
                .opacity(on ? 1 : 0.55)
            Text(name.components(separatedBy: " ").first ?? name).font(Typo.caption)
                .foregroundStyle(on ? Theme.ink : .secondary).lineLimit(1)
        }
        .frame(width: 62)
    }

    private func billOption(_ title: String, _ icon: String, on: Bool, _ tap: @escaping () -> Void) -> some View {
        option(title, icon, on: on) { tap(); receiptTable = nil }
    }

    /// A shared visit: one you're adding your rating to, or one friends are already on.
    private var isShared: Bool { joining != nil || editing?.outingId != nil }

    private func setJustMe(_ on: Bool) {
        justMe = on
        // Open to friends again: the friends named on it are tagged, as they'd have been.
        if !on, !isShared {
            var ids: [String] = []
            for n in with { if let f = store.friend(named: n), !ids.contains(f.id) { ids.append(f.id) } }
            withIds = ids
        }
    }

    /// Two big choices side by side; the chosen one solid.
    private func option(_ title: String, _ icon: String, on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button { withAnimation(Weight.settle) { tap() } } label: {
            HStack(spacing: 8) {
                Image(systemName: icon).scaledFont(16, .semibold, cap: 1.35)
                Text(title).font(Typo.headline)
            }
            .foregroundStyle(on ? Ember.selectedText : Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(on ? Ember.selectedFill : Ember.solidGlass, in: RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous).strokeBorder(on ? .clear : Theme.ink.opacity(0.1)))
        }
        .buttonStyle(.pressable)
        .sensoryFeedback(.selection, trigger: on)
    }

    private var photoRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            if photos.isEmpty && keptPhotos.isEmpty && loadingPhotos == 0 && videos.isEmpty && keptVideos.isEmpty && loadingVideos == 0 {
                // Nothing yet: one big, full-width place to drop them.
                PhotosPicker(selection: $photoItems, maxSelectionCount: 10 + Videos.perVisit, selectionBehavior: .ordered,
                             matching: .any(of: [.images, .videos])) {
                    VStack(spacing: 8) {
                        Image(systemName: "photo.badge.plus").scaledFont(28, .medium, cap: 1.35)
                        Text("Add photos or videos").font(Typo.headline)
                        Text("The food, the table, the view").font(Typo.caption).foregroundStyle(Ember.ink2)
                    }
                    .foregroundStyle(Ember.ink)
                    .frame(maxWidth: .infinity, minHeight: 150)
                    .quiet(Corner.shape(Corner.card))
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(keptPhotos, id: \.self) { f in
                            if let img = PhotoCache.thumb(f) {
                                Image(uiImage: img).resizable().scaledToFill()
                                    .frame(width: 130, height: 150)
                                    .clipShape(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                                    .overlay(alignment: .topTrailing) {
                                        Button { withAnimation(Weight.settle) { keptPhotos.removeAll { $0 == f } } } label: {
                                            Image(systemName: "xmark").scaledFont(11, .bold, cap: 1.35).foregroundStyle(.white)
                                                .frame(width: 24, height: 24).background(.black.opacity(0.5), in: Circle())
                                                .frame(width: 44, height: 44).contentShape(Rectangle())
                                        }
                                        .accessibilityLabel("Remove photo")
                                    }
                                    .transition(.opacity)
                            }
                        }
                        ForEach(Array(photos.enumerated()), id: \.offset) { i, img in
                            Image(uiImage: img).resizable().scaledToFill()
                                .frame(width: 130, height: 150)
                                .clipShape(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                                .overlay(alignment: .topTrailing) {
                                    Button { withAnimation(Weight.settle) { if photos.indices.contains(i) { photos.remove(at: i) } } } label: {
                                        Image(systemName: "xmark").scaledFont(11, .bold, cap: 1.35).foregroundStyle(.white)
                                            .frame(width: 24, height: 24).background(.black.opacity(0.5), in: Circle())
                                            .frame(width: 44, height: 44).contentShape(Rectangle())
                                    }
                                    .accessibilityLabel("Remove photo")
                                }
                                .transition(.opacity)
                        }
                        ForEach(keptVideos + videos, id: \.self) { f in
                            VideoThumb(name: f)
                                .frame(width: 130, height: 150)
                                .clipShape(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                                .overlay(alignment: .topTrailing) {
                                    Button {
                                        withAnimation(Weight.settle) {
                                            if videos.contains(f) { videos.removeAll { $0 == f }; Videos.discard([f]) }
                                            else { keptVideos.removeAll { $0 == f } }
                                        }
                                    } label: {
                                        Image(systemName: "xmark").scaledFont(11, .bold, cap: 1.35).foregroundStyle(.white)
                                            .frame(width: 24, height: 24).background(.black.opacity(0.5), in: Circle())
                                            .frame(width: 44, height: 44).contentShape(Rectangle())
                                    }
                                    .accessibilityLabel("Remove video")
                                }
                                .transition(.opacity)
                        }
                        ForEach(0..<(loadingPhotos + loadingVideos), id: \.self) { _ in
                            RoundedRectangle(cornerRadius: Corner.tile, style: .continuous).fill(tint.opacity(0.08))
                                .frame(width: 130, height: 150)
                                .overlay(Shimmer(tint: tint).clipShape(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous)))
                                .transition(.opacity)
                        }
                        if photoRoom + videoRoom > 0 {
                            PhotosPicker(selection: $photoItems, maxSelectionCount: pickRoom, selectionBehavior: .ordered,
                                         matching: videoRoom > 0 ? .any(of: [.images, .videos]) : .images) {
                                VStack(spacing: 8) {
                                    Image(systemName: "plus").scaledFont(22, .semibold, cap: 1.35)
                                    Text("More").font(Typo.caption)
                                }
                                .foregroundStyle(Ember.ink)
                                .frame(width: 100, height: 150)
                                .quiet(Corner.shape(Corner.tile))
                            }
                        }
                    }
                }
                CoverChoice(placeID: spot.id, tint: tint)
                if photos.count + keptPhotos.count > 1, !CoverPrefs.shared.usesVenue(spot.id) {
                    Text("The first photo is the cover. Swipe the photo after you save to pick another.")
                        .font(Typo.caption).foregroundStyle(Ember.ink2)
                }
            }
            Label {
                Text(justMe == true ? "Only you can see this visit and its photos. We store them securely so they're backed up, never sell them or use them for ads, and you can delete them at any time."
                     : Session.shared.user?.photosShown == true
                     ? "Friends can see the photos and videos on your visits (you turned that on in Privacy). We store them securely so they're backed up, never sell them or use them for ads, and you can delete them at any time."
                     : "Your photos are private to your account. We store them securely so they're backed up, and we never show them to anyone else, friends included, unless you turn that on in Privacy. We don't sell them or use them for ads, and you can delete them at any time.")
            } icon: { Image(systemName: "lock.fill") }
                .font(Typo.caption).foregroundStyle(Ember.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func vibeChip(_ v: String) -> some View {
        Button { if vibes.contains(v) { vibes.remove(v) } else { vibes.insert(v) } } label: {
            TagChip(text: loc(v), color: tint, selected: vibes.contains(v))
        }
        .buttonStyle(.pressable)
    }

    private func field<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
            content()
        }
    }
}

// MARK: - The moment (after saving)

/// After you save: the screen in the verdict's own colour, one headline, one sentence, and one result, the spot's place
/// in your ranking between its neighbours. Then one button and Done.
struct MomentView: View {
    let visit: Visit
    var rank: Int? = nil
    var result: LogResult
    var onDone: () -> Void
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @ObservedObject private var coverPrefs = CoverPrefs.shared
    @State private var stage = 0
    @State private var count = 0
    @State private var sharing = false
    @Environment(\.requestReview) private var requestReview

    private var place: Place { visit.place }
    /// The daytime colour in both modes; for Obsessed it's the red every main button wears.
    private var bg: Color {
        visit.rating == .obsessed ? Ember.emberLo : Color(uiColor: UIColor(visit.rating.color).resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)))
    }
    private var ink: Color { visit.rating.pale ? Theme.inkOnLight : Ember.paper }
    /// The photo you picked for the cover, on the card and the poster.
    @State private var cover: String?
    private var shown: Visit {
        var v = visit
        if let cover, let i = v.photoFiles.firstIndex(of: cover), i > 0 { v.photoFiles.remove(at: i); v.photoFiles.insert(cover, at: 0) }
        return v
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) { logged.fixedSize(); Spacer(minLength: 16); Text(when).fixedSize() }
                    VStack(alignment: .leading, spacing: 4) { logged; Text(when) }
                }
                .font(.system(.subheadline)).opacity(0.86)

                PosterText(news.title, step: UIScreen.main.bounds.height < 700 ? .large : .poster)
                    .padding(.top, 32)
                    .accessibilityAddTraits(.isHeader)
                Text(news.line).font(.system(.body)).opacity(0.9)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)

                Group {
                    if let s = placed, s.list.count > 1 {
                        RankResult(place: place, line: cardLine, ranked: s.list, stood: result.stood, color: visit.rating.pale ? Theme.inkOnLight : bg, ink: ink, photo: ownPhoto, go: stage >= 2)
                    } else {
                        plainCard
                    }
                }
                .padding(.top, 40)
                .opacity(stage >= 2 ? 1 : 0)

                VStack(alignment: .leading, spacing: 16) {
                    if visit.photoFiles.count > 1, !coverPrefs.usesVenue(place.id) { coverRow }
                    // A new place this year, with a goal set: "Spot 9 of 27", or the goal itself.
                    if result.firstTime { YearGoalMoment(visit: visit, go: stage >= 3) }
                    // It was on one of your lists: say it's done.
                    if let ticked = result.ticked { Text(ticked).font(.system(.subheadline)).opacity(0.9).fixedSize(horizontal: false, vertical: true) }
                }
                .padding(.top, 20)
                .opacity(stage >= 3 ? 1 : 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin)
            .padding(.top, 16)
            .padding(.bottom, 24)
            .readableColumn()
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 4) {
                NudgeAsk(tint: bg).padding(.bottom, 8)
                // Just me: nothing here asks you to show it to anyone.
                if visit.isJustMe {
                    Button(action: onDone) { mainLabel(String(localized: "Done")) }.buttonStyle(.pressable)
                } else {
                    Button { sharing = true } label: { mainLabel(VibeWords.low(visit.rating) ? String(localized: "Warn your friends") : String(localized: "Share the poster")) }
                        .buttonStyle(.pressable)
                    Button(action: onDone) {
                        Text("Done").font(.system(.body, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 50).contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .readableColumn()
            .background { bg.ignoresSafeArea() }
            .opacity(stage >= 3 ? 1 : 0)
        }
        .foregroundStyle(ink)
        .background { bg.ignoresSafeArea() }
        // The verdict's colour fills the screen in both modes, so the clock follows it.
        .preferredColorScheme(visit.rating.pale ? .light : .dark)
        .fullScreenCover(isPresented: $sharing) { ShareComposer(content: posterContent).chosenAppearance() }
        .task { await play() }
    }

    private func mainLabel(_ t: String) -> some View {
        Text(t).font(.system(.body, weight: .semibold))
            .foregroundStyle(visit.rating.pale ? Ember.paper : bg)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(visit.rating.pale ? Theme.inkOnLight : Ember.paper, in: Capsule())
    }

    /// "Spot 12, logged"
    @ViewBuilder private var logged: some View {
        if result.firstTime {
            Text("Spot \(count), logged").monospacedDigit().contentTransition(.numericText(value: Double(count)))
        } else {
            Text("Logged")
        }
    }
    /// "Monday dinner", or the date when it was more than a week ago.
    private var when: String {
        let d = visit.visitDate, recent = Date.now.timeIntervalSince(d) < 6 * 86_400
        let day = d.formatted(recent ? .dateTime.weekday(.wide) : .dateTime.day().month(.wide))
        let m = loc(visit.moment).lowercased()
        return m.isEmpty ? day : String(localized: "moment.when", defaultValue: "\(day) \(m)", comment: "Monday dinner: a day, then a time of day")
    }
    /// "Obsessed. Second time here."
    private var cardLine: String {
        let here = store.visits(at: place).filter { $0.id != visit.id }.count + 1
        let times = switch here {
        case 1: result.newOutlet ? String(localized: "First time at this location.") : String(localized: "First time here.")
        case 2: String(localized: "Second time here.")
        case 3: String(localized: "Third time here.")
        default: String(localized: "\(here) times now.")
        }
        return visit.rating.word + ". " + times
    }

    /// Not ranked (a Meh, or your very first): the same card, without a number.
    private var plainCard: some View {
        HStack(spacing: 16) {
            RatingMark(rating: visit.rating, size: 44)
            VStack(alignment: .leading, spacing: 4) {
                FullName(place.name, step: .title).foregroundStyle(Theme.inkOnLight)
                Text(cardLine).font(.system(.subheadline)).foregroundStyle(Theme.inkOnLight.opacity(0.68)).fixedSize(horizontal: false, vertical: true)
            }
            if let ownPhoto {
                Image(uiImage: ownPhoto).resizable().scaledToFill().frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
        .background(Ember.paper, in: RoundedRectangle(cornerRadius: Corner.hero, style: .continuous))
    }

    private var ownPhoto: UIImage? { shown.photoFiles.first.flatMap { PhotoCache.large($0) } }

    /// Several photos: tap the one that leads.
    private var coverRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Pick the cover").font(.system(.subheadline)).opacity(0.9)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(visit.photoFiles.enumerated()), id: \.element) { i, f in
                        let on = f == (cover ?? visit.photoFiles[0])
                        Button { withAnimation(Weight.fade) { cover = f }; store.setCover(f, of: visit.id) } label: {
                            Color.clear.overlay { if let img = PhotoCache.large(f) { Image(uiImage: img).resizable().scaledToFill() } }
                                .frame(width: 56, height: 56)
                                .clipShape(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: Corner.small, style: .continuous).strokeBorder(ink, lineWidth: on ? 3 : 0))
                                .opacity(on ? 1 : 0.7)
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel("Photo \(i + 1)").accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
        }
    }

    /// Where it stands among your spots of its kind in its country, worked out once, so nothing here changes while you look at it.
    private var standing: Standing? { store.standing(of: place, place.experience) }
    @State private var frozen: (Standing?, (title: String, line: String))?
    private var placed: Standing? { frozen.map(\.0) ?? standing }
    private var news: (title: String, line: String) { frozen?.1 ?? work(standing) }

    /// The best news this log made (see MomentHeadline), then one sentence that's true of the ranking.
    private func work(_ s: Standing?) -> (title: String, line: String) {
        let c = store.city(for: place)
        let h = MomentHeadline.make(.init(
            rating: visit.rating, firstTime: result.firstTime, newOutlet: result.newOutlet, spotNumber: result.spotNumber,
            newArea: result.newArea, area: place.area, city: c.name, spotsInCity: store.spots(in: c), experience: place.experience,
            rankPos: s?.pos ?? rank.map { $0 - 1 }, rankedCount: s?.list.count ?? 0, rankedIn: s?.country,
            here: store.visits(at: place).filter { $0.id != visit.id }.count + 1,
            moment: visit.moment, with: visit.with, vibes: visit.vibes))
        // These already say it: the headline is the ranking, or there's no ranking to be proud of.
        if [.favourite, .topThree, .low].contains(h.kind) { return (h.title, h.sub) }
        return (h.title, s.flatMap { RankSentence.make(place.name, place.experience, pos: $0.pos, of: $0.list.count, stood: result.stood, country: $0.country) } ?? h.sub)
    }

    private var posterContent: ShareCardContent { ShareCardContent.make(place: place, visit: shown, store: store) }

    private func play() async {
        count = max(0, result.spotNumber - 1)
        let s = standing
        frozen = (s, work(s))
        try? await Task.sleep(for: .milliseconds(120))
        withAnimation(Weight.settle) { stage = 1 }
        Haptics.verdictSaved()
        try? await Task.sleep(for: .milliseconds(180))
        withAnimation(Weight.settle) { stage = 2; count = result.spotNumber }
        try? await Task.sleep(for: .milliseconds(300))
        withAnimation(Weight.settle) { stage = 3 }
        if Launch.once("-share") { try? await Task.sleep(for: .milliseconds(900)); sharing = true; return }
        // A visit they loved, about a second and a half after saving: the one moment a rating ask feels earned.
        if ReviewAsk.due(rating: visit.rating, logs: store.visits.count) {
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled, !sharing else { return }
            ReviewAsk.asked()
            requestReview()
        }
    }
}

// MARK: - Contacts (no permission needed for the system picker)

struct ContactPicker: UIViewControllerRepresentable {
    var onPick: ([String]) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }
    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let vc = CNContactPickerViewController()
        vc.delegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: CNContactPickerViewController, context: Context) {}

    final class Coordinator: NSObject, CNContactPickerDelegate {
        let onPick: ([String]) -> Void
        init(onPick: @escaping ([String]) -> Void) { self.onPick = onPick }
        func contactPicker(_ picker: CNContactPickerViewController, didSelect contacts: [CNContact]) {
            onPick(contacts.map { $0.givenName.isEmpty ? $0.familyName : $0.givenName })
        }
    }
}


/// The moment you log: a few seconds of fireworks behind the card, in white light that picks up the
/// screen's colour, then gone. Real particle physics (Vortex), not drawn shapes.
struct Celebration: View {
    var on: Bool
    @State private var visible = false
    var body: some View {
        ZStack {
            if visible {
                VortexView(.fireworks) {
                    Circle().fill(.white).blendMode(.plusLighter).frame(width: 32).tag("circle")
                }
                .transition(.opacity)
                .allowsHitTesting(false)
            }
        }
        .frame(height: 420)
        .onChange(of: on, initial: true) { _, now in
            guard now else { return }
            withAnimation(.easeIn(duration: 0.3)) { visible = true }
            Task {
                try? await Task.sleep(for: .seconds(4))
                withAnimation(.easeOut(duration: 1.2)) { visible = false }
            }
        }
    }
}

/// What you ordered, said briefly: the first couple of dishes and how many more, so a 20-dish table never runs off
/// the screen and a single dish never stands in for the whole meal.
enum OrderText {
    /// The dishes in an order's text, one per line or semicolon ("Chorizo, eggs and avo" is one dish).
    static func items(_ order: String?) -> [String] { OrderItem.legacy(order).map(\.label) }
    static func summary(_ order: String?, show n: Int = 2) -> String? {
        let all = items(order)
        guard !all.isEmpty else { return nil }
        if all.count <= n + 1 { return Outing.list(all) }
        return String(localized: "\(all.prefix(n).joined(separator: ", ")) and \(all.count - n) more")
    }
}

/// Brings a picked library photo in quickly: decoded straight to at most 2048px off the main thread, the right way up.
enum PhotoLoad {
    static func image(_ item: PhotosPickerItem, maxSide: Int = 2048) async -> UIImage? {
        guard let data = try? await item.loadTransferable(type: Data.self) else { return nil }
        return await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return UIImage(data: data) }
            let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                         kCGImageSourceCreateThumbnailWithTransform: true,
                                         kCGImageSourceThumbnailMaxPixelSize: maxSide]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return UIImage(data: data) }
            return UIImage(cgImage: cg)
        }.value
    }
}

/// The words offered on the log screen. Who it was with and what for is asked of every kind of spot; the rest follow
/// the score, so praise only shows on a good visit and the let-downs only on a bad one.
enum VibeWords {
    static let occasionWords = ["Date night", "With friends", "With family", "Solo", "Work", "Celebration"]
    /// Occasion words older builds saved, still counted as occasions.
    static let oldOccasions: Set<String> = ["Work meal"]
    static func occasions(_ e: Experience) -> [String] { occasionWords + OwnWords.occasions.filter { !occasionWords.contains($0) } }
    static let praise: Set<String> = ["Hidden gem", "Worth the wait", "Great service", "Great value", "Great coffee", "Good food", "Splurge"]
    static func gripes(_ e: Experience) -> [String] {
        switch e {
        case .restaurant: ["Overpriced", "Overhyped", "Slow service", "Small portions", "Bland", "Too loud", "Not worth the wait"]
        case .coffee: ["Weak coffee", "Overpriced", "Slow", "Too crowded", "Nowhere to sit"]
        case .bar: ["Weak drinks", "Overpriced", "Too loud", "Too crowded", "Slow service"]
        }
    }
    static func low(_ r: Rating) -> Bool { r == .meh || r == .never }

    /// Everything not an occasion: what a change of score clears when it no longer fits.
    static func vibes(_ e: Experience, rating: Rating) -> [String] {
        let occ = Set(occasionWords).union(oldOccasions)
        let neutral = e.vibes.filter { !occ.contains($0) && !praise.contains($0) }
        let good = e.vibes.filter { praise.contains($0) }
        switch rating {
        case .meh, .never: return gripes(e) + neutral
        case .solid:
            let mild = good.filter { ["Great value", "Good food", "Great coffee", "Great service"].contains($0) }
            return mild + neutral + ["Overpriced", e == .coffee ? "Slow" : "Slow service"]
        default: return good + neutral
        }
    }
    static func isOccasion(_ v: String) -> Bool { occasionWords.contains(v) || oldOccasions.contains(v) || OwnWords.occasions.contains(v) }
    /// Every word we ever offer for this kind of spot, at any score.
    static func allSuggested(_ e: Experience) -> [String] { e.vibes + gripes(e) + Array(praise) }
}
