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
    /// Opened to split the bill: the whole table's is picked, and in view.
    var splitting = false
    /// What Log it knows already (QuickLogView): the day and the part of it, and a verdict given with no signal.
    struct Opening {
        var date: Date
        var moment: String
        var rating: Rating? = nil
        /// They were asked about the visit that's there already that day, and want another.
        var separate = false
        /// The place was Chili's to find, so there's a way to another one. The verdict goes along.
        var change: ((Rating?) -> Void)? = nil
        var saved: () -> Void = {}
    }
    var opening: Opening? = nil
    @State private var splitShown = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject var store: Store
    @State private var visitDate = Date.now
    /// The line under the split, saying whether it adds up, is on screen.
    @State private var sumSeen = false
    @State private var result: LogResult?
    /// Nil until you say. Nothing is ever saved with a verdict nobody gave.
    @State private var rating: Rating?
    /// Save tapped with no verdict yet: goes back up to the question.
    @State private var asked = 0
    @State private var rank: Int? = nil
    /// You answered "Which one wins?" on this form: only then is the ranking worth a line afterwards.
    @State private var compared = false
    @State private var moment: String = ""
    @State private var momentTouched = false
    @State private var vibes: Set<String> = []
    @State private var answers: [String] = ["", ""]
    /// What you ordered, dish by dish.
    @State private var dishes: [OrderItem] = []
    /// The ones the last photographed bill put there.
    @State private var billDishes: [OrderItem] = []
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
    /// On your own copy, but no longer on the shared visit (they said no, or were taken off): not ticked, and not invited
    /// again. The name stays on your copy, as it was.
    @State private var left: [String] = []
    /// Everyone the form has shown, by id and by name, and the bill it opened with: what's gone from it was taken off, and
    /// a bill nobody touched isn't sent again over one a friend changed meanwhile.
    @State private var shownIds: Set<String> = []
    @State private var shownNames: Set<String> = []
    @State private var openedBill: OutingBill?
    /// Who paid the table's bill, as the tab knows them. Nil: nobody's said, so it's you. "": you each paid.
    @State private var paidBy: String?
    /// The table's bill, when what you spent is an amount you typed yourself: the form opens on yours, and "Whole table" brings it in.
    @State private var tableBill: OutingBill?
    /// What the cost read on the other side of "Just mine" and "Whole table", so tapping between them loses nothing.
    @State private var tableCost: String?
    @State private var ownCost: String?
    @State private var shareShown: String?
    /// On the visit, but not in its bill: it stays that way until you add them to the split.
    @State private var notInBill: [BillSplitEditor.Person] = []
    /// The ones you've put in the split since, so the minus takes them out again.
    @State private var putIn: [BillSplitEditor.Person] = []
    /// Who the shared copy of an earlier visit that day has on it.
    @State private var sameDayPeople: [String] = []
    @State private var sameDayBill: OutingBill?
    /// How a whole-table bill is split, and each person's % or amount as typed.
    @State private var splitMode: OutingBill.Mode = .even
    @State private var splitValues: [String: String] = [:]
    /// By amount, the total was the last thing changed, not a share or who's in it.
    @State private var totalLeads = false
    /// Whose share you've set yourself, oldest first: the others make up the rest.
    @State private var splitTyped: [String] = []
    /// Set once, and given way to a newer one since: still not a share for somebody new to take half of.
    @State private var gaveWay: Set<String> = []
    /// By amount, the bill the shares are fitted to. Nil when no total was given: then the total follows the shares.
    @State private var splitWhole: Double?
    /// Names being typed for people in the split who don't have one yet.
    @State private var splitNames: [String: String] = [:]
    /// A new visit's id, and the names a link to it has been made for.
    @State private var newID = UUID().uuidString.lowercased()
    @State private var linked: Set<String> = []
    @State private var picking = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var pickingPhotos = false
    @State private var photos: [UIImage] = []
    /// Photos picked but still coming in from the library: shown as placeholders so nothing seems stuck.
    @State private var loadingPhotos = 0
    @State private var keptPhotos: [String] = []
    /// Clips: already compressed and written (new ones), or already on the visit (kept ones).
    @State private var videos: [String] = []
    @State private var keptVideos: [String] = []
    @State private var loadingVideos = 0
    /// Takes over once Log it is tapped: what's still coming in goes onto the visit when it's ready.
    @State private var late = LateMedia()
    /// Set once the clips belong to a saved visit, so closing the sheet doesn't clear them away.
    @State private var clipsSaved = false
    @State private var savedVisit: Visit? = nil
    /// Log it was tapped with the whole table's bill and no total: asked about, and the way back to it.
    @State private var askTotal = false
    @State private var toTotal = 0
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
    @State private var wasOnlyYou = false
    @State private var costSymbol: String?
    /// The table's total as a receipt had it, once one was scanned: "Just mine" then starts from your part of the bill.
    @State private var receiptTable: String?
    /// What the form looked like once filled in, so Cancel can tell whether anything changed.
    @State private var baseline: String?
    @State private var confirmDiscard = false
    /// A dish is still in its field: closing would lose that too.
    @State private var typingDish = false
    /// Keeps what's on the form while it isn't saved (FormDraft).
    @State private var keeper = DraftKeeper()
    /// It came back from the last time.
    @State private var restored = false
    @Environment(\.scenePhase) private var phase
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
        [String(visitDate.timeIntervalSince1970.rounded()), String(rating?.rawValue ?? 0), String(compared ? rank ?? -1 : -1), moment, vibes.sorted().joined(separator: ","),
         answers.joined(separator: "\u{1}"), OrderItem.text(dishes), dishes.map { $0.star ? "1" : "0" }.joined(), note, with.joined(separator: ","), String(photos.count + loadingPhotos), keptPhotos.joined(separator: ","),
         (keptVideos + videos).joined(separator: ",") + "/\(loadingVideos)",
         String(costIsTable), String(tableSize), splitMode.rawValue, splitValues.sorted { $0.key < $1.key }.map { $0.key + "=" + $0.value }.joined(separator: ","), kind?.rawValue ?? "", justMe == true ? "me" : "", paidBy ?? "-"].joined(separator: "\u{2}")
    }
    private var changed: Bool { baseline.map { $0 != fingerprint } ?? false }

    private var people: Int { costIsTable ? max(tableSize, seated.count) : 1 }

    // MARK: The split

    private var myID: String { Session.shared.user?.id ?? (AppConfig.demo ? "me" : "") }

    /// Everyone splitting the bill, you first: tagged friends, the other names, then anyone not named.
    private var splitPeople: [BillSplitEditor.Person] {
        var out = seated
        let extra = max(0, people - out.count)
        if extra > 0 { out += (1...extra).map { .init(id: "x:\($0)", label: extra == 1 ? String(localized: "Someone else") : String(localized: "Someone else \($0)")) } }
        return out
    }

    /// The ones with a name in the split: everyone on the visit, but not who its bill leaves out. Editing who came made
    /// a bill for two an even split between everybody, for everybody.
    private var seated: [BillSplitEditor.Person] { onVisit.filter { !leftOutOfBill($0) } }

    private func leftOutOfBill(_ p: BillSplitEditor.Person) -> Bool {
        if notInBill.contains(where: { $0.id == p.id }) { return true }
        guard p.id != "me", !notInBill.isEmpty else { return false }
        // Known by name when the form opened and by who they are since, or the other way round.
        let here = Set(onVisit.map(\.id))
        return notInBill.contains { $0.id != "me" && !here.contains($0.id) && PastVisits.sameName($0.label, p.label) }
    }

    /// Asked only about a bill friends will see, and that this log puts there. One that's on the visit already has its own
    /// "Who paid?" on the visit's page.
    private var asksWhoPaid: Bool {
        guard costIsTable, justMe != true, !withIds.isEmpty || isShared || sentLink, seated.contains(where: { $0.id != "me" }) else { return false }
        guard let id = joining?.id ?? editing?.outingId else { return true }
        return openedBill == nil && (joining != nil || OutingStore.shared.byId[id] != nil) && OutingStore.shared.byId[id]?.bill == nil
    }

    private func payerKey(_ p: BillSplitEditor.Person) -> String {
        p.id == "me" ? TabKey.me : p.id.hasPrefix("u:") ? p.id : TabKey.of(userId: nil, name: p.label)
    }

    /// Whoever's down as paying: you, until somebody else is picked, and again if they come off the bill.
    private var payer: BillSplitEditor.Person? {
        if paidBy == "" { return nil }
        // Picked by name, and tagged as a friend since: still them.
        if let k = paidBy, let p = seated.first(where: { payerKey($0) == k || k.hasPrefix("n:") && $0.id != "me" && PastVisits.sameName(String(k.dropFirst(2)), $0.label) }) { return p }
        return seated.first { $0.id == "me" }
    }

    /// What's saved with the bill.
    /// Nobody else sees this visit's photos: the padlock is only for that.
    /// Somebody on Chili is on this visit with you: they see all of it.
    private var tableSees: Bool { justMe != true && (!withIds.isEmpty || isShared || sentLink || joining != nil) }
    private var photosStayMine: Bool {
        let me = Session.shared.user
        if tableSees { return false }
        if justMe == true || me?.shareVisits == false { return true }
        if me?.account == "public" || me?.account == "private" || !withIds.isEmpty || isShared || sentLink { return false }
        return me?.photosShown != true
    }
    private var payerToSave: String? { payer.map(payerKey) ?? (paidBy == "" ? "" : nil) }

    /// One more in the split: somebody on the visit the bill leaves out, or a row for a name.
    private func addToSplit() {
        guard let next = onVisit.first(where: leftOutOfBill) else { tableSize = people + 1; return }
        let count = people
        putInBill(next)
        tableSize = count + 1
    }

    /// One fewer: a row without a name goes first, then whoever you put in last.
    private func takeFromSplit() {
        let count = people
        if count <= seated.count {
            guard let i = putIn.lastIndex(where: canLeave) else { return }
            notInBill.append(putIn.remove(at: i))
        }
        tableSize = count - 1
    }

    private func canLeave(_ p: BillSplitEditor.Person) -> Bool { seated.contains { $0.id == p.id } }

    /// The fewest the split can go down to.
    private var fewest: Int {
        let leaving = putIn.filter(canLeave).count
        // Down to only you when that's how the bill was, or who you just put in can go again.
        return min(20, people, max(wasOnlyYou || leaving > 0 ? 1 : 2, seated.count - leaving))
    }

    private func putInBill(_ p: BillSplitEditor.Person) {
        let here = Set(onVisit.map(\.id))
        putIn.append(p)
        notInBill.removeAll { $0.id == p.id || (!here.contains($0.id) && PastVisits.sameName($0.label, p.label)) }
    }

    private var onVisit: [BillSplitEditor.Person] {
        // Your friends, then anyone else on the shared visit (a friend's friend): both are people on Chili, by id.
        let mine = store.friends.filter { withIds.contains($0.id) }
        let tagged = mine + members.filter { m in withIds.contains(m.id) && !mine.contains { $0.id == m.id } }.map(\.friend)
        let named = with.filter { n in !tagged.contains { PastVisits.sameName(n, $0.name) } }
        var out = [BillSplitEditor.Person(id: "me", label: String(localized: "You"))]
        out += tagged.map { .init(id: "u:" + $0.id, label: $0.name) }
        out += named.map { n in .init(id: "n:" + n, label: n, stranger: member(named: n) == nil && store.friend(named: n) == nil) }
        return out
    }

    /// What the whole table paid: what "What did it cost?" says, typed or put there by the receipt. A scanned total was kept
    /// beside it once, and a total put right by hand afterwards was ignored: 1000 in the field, 1,225 saved.
    private var tableTotal: (symbol: String, value: Double)? {
        guard costIsTable else { return nil }
        guard let i = spot.experience.questions.firstIndex(where: { $0.key == "cost" }), i < answers.count else { return nil }
        return Money.parse(answers[i])
    }

    /// What the bill is in: the total's, or before there is one, what's picked beside "What did it cost?". Dirhams picked
    /// first and shares typed after were saved as the country's own currency.
    private var billSymbol: String {
        tableTotal?.symbol ?? costSymbol ?? Currency.symbol(Currency.code(forCountry: spot.country) ?? "")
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
            // Emptied by hand, there's no bill until it's typed again, or a share is.
            if totalLeads, total == nil { return nil }
            values = typed.map { $0 ?? 0 }
            let sum = values.compactMap { $0 }.reduce(0, +)
            // A total typed under what somebody's share already is stays as typed, and the split says it doesn't add up. The
            // shares' own sum was saved over it without a word: 120.50 typed, and Owen still owed 852.17.
            let near = splitDigits == 0 ? 1.0 : 0.01 * Double(max(1, values.count))
            if sum > 0, !totalLeads || total.map({ abs($0.value - sum) <= near }) ?? true {
                total = (billSymbol, (sum * 100).rounded() / 100)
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

    /// By amount, the table's total is the shares added up: written back into "What did it cost?" as you type, so nobody has to redo the sum to the cent.
    private func totalFollowsShares() {
        // A total being typed is ahead of the shares fitted to it: they never put an earlier one back.
        guard costIsTable, splitMode == .amount, !totalLeads, let b = currentBill else { return }
        // Already that number: leave it as it was typed.
        if let t = tableTotal?.value, Self.sameMoney(t, b.total) { return }
        let text = Money.precise(b.currency, b.total)
        if let i = spot.experience.questions.firstIndex(where: { $0.key == "cost" }), i < answers.count, answers[i] != text {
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

    /// The same total, to the cent.
    private static func sameMoney(_ a: Double, _ b: Double) -> Bool {
        abs(a - b) < 0.005
    }

    private static func sameCost(_ a: String?, _ b: String?) -> Bool {
        let a = a ?? "", b = b ?? ""
        if let x = Money.parse(a), let y = Money.parse(b) { return x.symbol == y.symbol && sameMoney(x.value, y.value) }
        return a == b
    }

    private func setSplitMode(_ m: OutingBill.Mode) {
        splitMode = m
        splitValues = [:]
        splitTyped = []; gaveWay = []; totalLeads = false
        splitWhole = m == .amount ? tableTotal?.value : nil
        settleSplit()
    }

    /// Everyone you haven't set a share for splits what's left. By amount with no total there's nothing to fit to.
    private func settleSplit(editing: String? = nil) {
        guard costIsTable, splitMode != .even else { return }
        guard let whole = splitMode == .percent ? 100 : splitWhole else { return }
        let r = OutingBill.settle(splitPeople.map(\.id), values: splitValues, typed: splitTyped, editing: editing, whole: whole, mode: splitMode, digits: splitDigits)
        if let editing { gaveWay = gaveWay.union(splitTyped).subtracting(r.typed).subtracting([editing]) }
        splitTyped = r.typed
        if r.values != splitValues { splitValues = r.values }
    }

    /// Somebody came into the split or left it. What's been typed for the others stays as it is: by amount, whoever leaves
    /// takes their share off the total, and somebody new starts at nothing.
    private func splitPeopleChanged() {
        guard costIsTable, splitMode != .even, let whole = splitWhole ?? (splitMode == .percent ? 100 : nil) else { return }
        totalLeads = false
        let ids = splitPeople.map(\.id)
        var typed = splitTyped.filter { ids.contains($0) }
        // Somebody new: only the shares nobody has set make room for them.
        if ids.contains(where: { splitValues[$0] == nil }) {
            typed = ids.filter { gaveWay.contains($0) && !typed.contains($0) } + typed
            splitTyped = typed
        }
        func sum(_ who: [String]) -> Double { who.reduce(0) { $0 + (OutingBill.share(splitValues[$1]) ?? 0) } }
        if splitMode == .amount {
            // Typed past the bill while somebody was at nothing: the total has followed the shares.
            let all = sum(Array(splitValues.keys))
            if all > whole + 0.005 { splitWhole = all }
            if ids.allSatisfy(typed.contains) {
                splitTyped = typed
                splitWhole = sum(ids)
                splitValues = splitValues.filter { ids.contains($0.key) }
                return
            }
        }
        settleSplit()
        // Percentages still have to make 100, so one gives way, but it's no less yours for that.
        if ids.allSatisfy(typed.contains) { splitTyped = typed }
    }

    /// The total was changed by hand (or by a receipt): the shares are fitted to the new one.
    private func totalChanged(_ t: Double?) {
        guard costIsTable, splitMode == .amount else { return }
        if let t, Self.sameMoney(t, splitValues.values.compactMap(OutingBill.share).reduce(0, +)) { return }   // it followed the shares
        totalLeads = true
        splitWhole = t
        // Emptied: the shares nobody typed go with it. They stayed at a third of the last figure, and saved as the bill.
        if t == nil { splitValues = splitValues.filter { splitTyped.contains($0.key) } }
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
        var key = "n:" + shown
        if let p = onVisit.first(where: { $0.id != "me" && leftOutOfBill($0) && PastVisits.sameName($0.label, shown) }) {
            // On the visit already, just not in its bill until now.
            putInBill(p)
            key = p.id
        } else {
            with.append(shown)
            if let friend, justMe != true {
                if !withIds.contains(friend.id) { withIds.append(friend.id) }
                key = "u:" + friend.id
            }
        }
        tableSize = max(tableSize, count)
        // Their share comes along, and the ones still without a name close up behind them.
        func move(_ from: String, _ to: String) {
            splitValues[to] = splitValues[from]
            splitValues[from] = nil
            splitTyped = splitTyped.map { $0 == from ? to : $0 }
            if gaveWay.remove(from) != nil { gaveWay.insert(to) }
            splitNames[to] = splitNames[from]
            splitNames[from] = nil
        }
        move(id, key)
        if n < extras { for k in n..<extras { move("x:\(k + 1)", "x:\(k)") } }
    }

    /// The visit this form saves to. Known from the start, so a link for someone who was there can lead to it already.
    private var saveID: String { editing?.id ?? newID }

    /// A link for someone here who isn't a friend yet. None on a visit that's just for you.
    private var guestInvite: GuestInvite? {
        guard justMe != true else { return nil }
        return GuestInvite(visitID: saveID, place: spot.name) { linked.insert($0) }
    }
    /// A link went out to someone on this visit: it's shared, even with no friend tagged.
    private var sentLink: Bool { justMe != true && with.contains { n in linked.contains { $0.caseInsensitiveCompare(n) == .orderedSame } } }

    /// Decimals the bill's money has: two, or none in yen.
    private var splitDigits: Int { Currency.digits(billSymbol, country: spot.country) }

    private func tidySplit(typing: String? = nil) {
        let t = OutingBill.tidy(splitValues, mode: splitMode, digits: splitDigits, typing: typing)
        if t != splitValues { splitValues = t }
    }

    /// A share as it's typed: the others follow at once, and a letter or a third decimal doesn't stick.
    private func editShare(_ id: String, _ share: String) {
        totalLeads = false
        splitValues[id] = share
        settleSplit(editing: id)
        let clean = CostField.clean(share, decimals: splitMode == .percent ? 1 : splitDigits)
        guard clean != share else { return }
        Task { @MainActor in
            guard splitValues[id] == share else { return }
            splitValues[id] = clean
            settleSplit(editing: id)
        }
    }

    private var tagFingerprint: String {
        let b = (currentBill.flatMap { try? JSONEncoder().encode($0) }).map { String(decoding: $0, as: UTF8.self) } ?? ""
        return [withIds.sorted().joined(separator: ","), with.joined(separator: ","), b, paidBy ?? "-"].joined(separator: "|")
    }

    /// Who came, tidied so each person is there once: a typed name that's a friend becomes that friend (their full
    /// name, tagged by id), a tagged friend always has their name on the row, and you're never on your own list.
    /// Without this a shared visit opened as "Anousha" (first name) showed her twice: once as the friend, once
    /// as someone to invite.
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
        notInBill = []; putIn = []
        // A friend taken off the split can leave only you in it: that isn't a split between two.
        tableSize = max(1, b.parts.count); wasOnlyYou = b.parts.count == 1
        splitMode = b.mode
        var values: [String: String] = [:]
        var extra = 0
        let named = onVisit, table = Set(named.map(\.id))
        var keys: Set<String> = []
        // Someone by id we can't put a name to yet takes one of the names nobody else in the bill has.
        var spare = with.filter { n in table.contains("n:" + n) && !b.parts.contains { $0.name == n } }
        for p in b.parts {
            let key: String
            if let u = p.userId, u != myID, u != "me", !table.contains("u:" + u), !spare.isEmpty { key = "n:" + spare.removeFirst() }
            else if let u = p.userId { key = (u == myID || u == "me") ? "me" : "u:" + u }
            else if let n = p.name, let f = store.friends.first(where: { withIds.contains($0.id) && PastVisits.sameName(n, $0.name) }) { key = "u:" + f.id }
            else if let n = p.name, with.contains(n) { key = "n:" + n }
            else if p.name == "You", !b.parts.contains(where: { $0.userId == myID || $0.userId == "me" }) { key = "me" }
            else if let n = p.name, let m = named.first(where: { $0.id != "me" && !keys.contains($0.id) && ($0.label.caseInsensitiveCompare(n) == .orderedSame || PastVisits.sameName(n, $0.label)) }) { key = m.id }
            else { extra += 1; key = "x:\(extra)" }
            keys.insert(key)
            if let v = p.value { values[key] = String(format: "%.2f", v) }
        }
        notInBill = named.filter { !keys.contains($0.id) }
        splitValues = OutingBill.tidy(values, mode: b.mode, digits: Currency.digits(b.currency, country: spot.country))
        gaveWay = []
        splitTyped = b.mode == .even ? [] : splitPeople.map(\.id).filter { values[$0] != nil }
        splitWhole = b.mode == .amount ? b.total : nil
        if let i = spot.experience.questions.firstIndex(where: { $0.key == "cost" }), i < answers.count {
            answers[i] = Money.precise(b.currency, b.total)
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
        NavigationStack { ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: UIScreen.main.bounds.height < 700 ? 16 : 24) {
                    top(proxy)
                    questionFields(proxy)
                    billFields(proxy)
                    notes
                    // A comparison with nothing to ask takes no room, so the gap is the same with it and without.
                    TidyStack(spacing: UIScreen.main.bounds.height < 700 ? 16 : 24) { occasion; ranking }
                    closing
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(Theme.ground)
            // The number pad has no place in the middle of a scroll: the first pull on the form puts it away.
            .scrollDismissesKeyboard(numberPad ? .immediately : .interactively)
            .navigationTitle(isEdit ? "Edit visit" : joining != nil ? "Your rating" : "Log it")
            .navigationBarTitleDisplayMode(.inline)
            // A solid bar: nothing on the form shows through the title as it scrolls under.
            .toolbarBackground(Theme.ground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .solidTopEdge()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { leave() }
                        .confirmationDialog("Discard your changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                            Button("Discard changes", role: .destructive) { keeper.finish(draftKey, saved: false); dismiss() }
                            Button("Keep editing", role: .cancel) {}
                        }
                }
            }
            .onPreferenceChange(NumberPadUp.self) { up in Task { @MainActor in numberPad = up } }
            .safeAreaInset(edge: .bottom) {
                saveBar
            }
            .onChange(of: with) { _, names in
                // A friend taken off "who came" is untagged too.
                let gone = store.friends.filter { f in !names.contains { $0 == f.name || store.friend(named: $0)?.id == f.id } }.map(\.id)
                if !gone.isEmpty { withIds.removeAll { gone.contains($0) } }
            }
            .sheet(isPresented: $picking) {
                WhoWasThereSheet(selected: Binding(get: { with }, set: { with = stays($0) }),
                                 friendIds: Binding(get: { withIds }, set: { ids in withIds = ids + withIds.filter { hasItToo.contains($0) && !ids.contains($0) } }),
                                 invite: guestInvite, onVisit: { member(named: $0) != nil }).environmentObject(store)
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
                    let more = LateMedia.keepGoing(); defer { more() }
                    for item in picked {
                        await LateMedia.slowly()
                        let img = await PhotoLoad.image(item)
                        withAnimation(Weight.settle) {
                            loadingPhotos = max(0, loadingPhotos - 1)
                            if let img, !late.took(photo: img, store) { photos.append(img) }
                        }
                    }
                }
                // Clips are cut to a minute and shrunk to 720p HEVC as they come in, one at a time.
                Task {
                    let more = LateMedia.keepGoing(); defer { more() }
                    for item in clips {
                        await LateMedia.slowly()
                        let name = await VideoPrep.importClip(item)
                        withAnimation(Weight.settle) {
                            loadingVideos = max(0, loadingVideos - 1)
                            if let name { if !late.took(clip: name, store) { videos.append(name) } }
                            else if !late.cancelled { store.banner = String(localized: "That video couldn't be added.") }
                        }
                    }
                }
            }
            // A different day isn't the same visit: the question goes, and Log it asks again if it needs to.
            .onChange(of: visitDate) { _, _ in if sameDay != nil { sameDay = nil }; separate = opening.map { $0.separate && Calendar.current.isDate($0.date, inSameDayAs: visitDate) } ?? false }
            .onChange(of: visitDate) { _, d in
                if !momentTouched { withAnimation(Weight.settle) { moment = spot.experience.moment(at: d) } }
            }
            // Cancelled: the clips written for this log go too (saved ones belong to the visit).
            // Closed by something else (an alert that was tapped): the draft keeps them for the next time.
            .onDisappear {
                late.cancelled = !clipsSaved
                if !clipsSaved, keeper.done || !FormDrafts.exists(draftKey) { Videos.discard(videos) }
            }
            .onChange(of: fingerprint) { _, _ in if baseline != nil { keeper.soon(draftKey, snap) } }
            .onChange(of: phase) { _, p in
                guard p != .active, baseline != nil else { return }
                let more = LateMedia.keepGoing()
                Task { await keeper.now(draftKey, snap); more() }
            }
            .onChange(of: changed || savedVisit != nil, initial: true) { _, open in OpenLog.unfinished = open }
            .onDisappear { OpenLog.unfinished = false }
            .task { await refreshShared() }
            #if !APPCLIP
            // Asked now, shown only after the verdict is in.
            .task(id: spot.experience) { await Critics.shared.learn([spot]) }
            #endif
            .onAppear {
                late.cancelled = false
                OpenLog.unfinished = changed || savedVisit != nil
                prefill()
                // After the form settles (a moment picked from the date and so on), that's the starting point.
                Task { @MainActor in if baseline == nil { baseline = fingerprint; await bringBack() } }
            }
        } }
        // Both outside the form: opening the photo picker makes iOS refresh the form, and what's attached in there is rebuilt with it.
        .photosPicker(isPresented: $pickingPhotos, selection: $photoItems, maxSelectionCount: pickRoom, selectionBehavior: .ordered,
                      matching: videoRoom > 0 ? .any(of: [.images, .videos]) : .images)
        .fullScreenCover(item: $savedVisit) { v in
            MomentView(visit: v, result: result ?? LogResult(spotNumber: store.spotCount, newArea: false, firstTime: true, visitsThisMonth: 1), coming: loadingPhotos) {
                // The form goes from under the card, and the card slides off what was there before. Taken away one by one, the
                // form you finished shows again for a moment.
                dismiss()
                Task { try? await Task.sleep(for: .milliseconds(600)); savedVisit = nil }
                PastVisits.shared.logScreenClosed()
            }
        }
        .interactiveDismissDisabled((changed || typingDish) && savedVisit == nil)
        // Pulled down with something on it: the same question as the X.
        .background { PulledDown { if !saving, savedVisit == nil { confirmDiscard = true } } }
        .sessionErrors()
    }

    // MARK: The draft

    /// The same log: this visit, your side of this shared one, or a new one here (for that booking's day, when it has one).
    private var draftKey: String {
        if let editing { return "edit|" + editing.id }
        if let joining { return "join|" + joining.id }
        return "new|" + place.id + (date.map { "|" + Visit.dayKey($0) } ?? "")
    }
    private var outingNow: Outing? { joining ?? editing?.outingId.flatMap { OutingStore.shared.byId[$0] } }

    /// What's on the form, or nil when there's nothing to lose.
    private func snap() -> (FormDraft, [UIImage])? {
        guard changed || !keeper.typing.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        var d = FormDraft()
        d.visitID = saveID; d.base = editing; d.place = editing == nil && joining == nil ? spot : nil; d.shared = FormDraft.stamp(outingNow)
        d.visitDate = visitDate; d.rating = rating; d.rank = rank; d.compared = compared; d.moment = moment; d.momentTouched = momentTouched
        d.vibes = vibes.sorted(); d.kind = kind
        d.answers = Dictionary(zip(spot.experience.questions.map(\.key), answers), uniquingKeysWith: { a, _ in a })
        d.dishes = dishes; d.billDishes = dishes.indices.filter { billDishes.contains(dishes[$0]) }; d.typing = keeper.typing; d.note = note
        d.clips = videos; d.keptPhotos = keptPhotos; d.keptVideos = keptVideos
        d.with = with; d.withIds = withIds; d.justMe = justMe; d.left = left; d.changingWho = changingWho
        d.shownIds = Array(shownIds); d.shownNames = Array(shownNames); d.linked = Array(linked)
        d.costIsTable = costIsTable; d.tableSize = tableSize; d.costSymbol = costSymbol
        d.receiptTable = receiptTable
        d.splitMode = splitMode; d.splitValues = splitValues; d.splitTyped = splitTyped; d.gaveWay = Array(gaveWay)
        d.splitWhole = splitWhole; d.totalLeads = totalLeads; d.splitNames = splitNames; d.notInBill = notInBill; d.putIn = putIn
        d.openedBill = openedBill; d.tableBill = tableBill; d.tableCost = tableCost; d.ownCost = ownCost
        d.shareShown = shareShown; d.hadBill = hadBill; d.paidBy = paidBy
        return (d, photos)
    }

    /// What was on it when Chili closed, put back over what the form opens with.
    private func bringBack() async {
        guard !changed, savedVisit == nil, let d = FormDrafts.load(draftKey) else { return }
        // Saved after all, or logged another way since: it never becomes a second visit.
        if !isEdit, store.visits.contains(where: { $0.id == d.visitID || joining != nil && $0.outingId == joining?.id }) {
            FormDrafts.finish(draftKey, saved: true); return
        }
        // Changed since on another phone or by a friend: only what you'd touched goes on top.
        let base = isEdit && !FormDraft.same(d.base, editing) ? d.base : nil
        func mine<T: Equatable>(_ now: T, _ was: (Visit) -> T) -> Bool { base.map { was($0) != now } ?? true }

        if !isEdit { newID = d.visitID }
        momentTouched = d.momentTouched
        kind = d.kind
        if mine(d.visitDate, \.visitDate) { visitDate = min(d.visitDate, .now) }
        if mine(d.moment, \.moment) { moment = d.moment }
        if mine(d.rating, { Optional($0.rating) }) { rating = d.rating; rank = d.rank; compared = d.compared }
        if mine(Set(d.vibes), { Set($0.vibes) }) { vibes = Set(d.vibes) }
        if mine(d.note, \.note) { note = d.note }
        if mine(d.dishes.map(\.label), { $0.orderItems.map(\.label) }) || !d.typing.isEmpty {
            dishes = d.dishes; billDishes = (d.billDishes ?? []).filter(d.dishes.indices.contains).map { d.dishes[$0] }
        }
        let last = d.typing.trimmingCharacters(in: .whitespacesAndNewlines)
        if !last.isEmpty { dishes.append(OrderItem(name: last)) }
        // What was taken off stays off; what came since stays on.
        let photosThen = Set(d.base?.photoFiles ?? []), videosThen = Set(d.base?.videoFiles ?? [])
        keptPhotos.removeAll { photosThen.contains($0) && !d.keptPhotos.contains($0) }
        keptVideos.removeAll { videosThen.contains($0) && !d.keptVideos.contains($0) }
        for n in d.photos { if let img = FormDrafts.image(n) { keeper.have(img, n); photos.append(img) } }
        videos += d.clips.filter { FileManager.default.fileExists(atPath: Videos.url($0).path) }

        // Who came and the bill are everyone's on a shared visit: put back only over what they were typed on.
        let whole = base == nil && d.shared == FormDraft.stamp(outingNow)
        let own = Dictionary(zip(spot.experience.questions.map(\.key), answers), uniquingKeysWith: { a, _ in a })
        answers = spot.experience.questions.map { q in
            if q.key == "cost", !whole { return own[q.key] ?? "" }
            let now = d.answers[q.key] ?? ""
            return mine(now, { $0.answer(q.key) ?? "" }) ? now : own[q.key] ?? ""
        }
        if whole {
            justMe = d.justMe; left = d.left; changingWho = d.changingWho
            shownIds.formUnion(d.shownIds); shownNames.formUnion(d.shownNames); linked = Set(d.linked)
            with = d.with; withIds = d.withIds
            costSymbol = d.costSymbol; receiptTable = d.receiptTable
            notInBill = d.notInBill; putIn = d.putIn; hadBill = d.hadBill; paidBy = d.paidBy
            openedBill = d.openedBill; tableBill = d.tableBill; tableCost = d.tableCost; ownCost = d.ownCost; shareShown = d.shareShown
            costIsTable = d.costIsTable; tableSize = d.tableSize; splitNames = d.splitNames
            putSplit(d)
        }
        withAnimation(Weight.fade) { restored = true }
        guard whole, d.costIsTable else { return }
        // The split's own rules ran as people came back into it: the shares are what was typed.
        try? await Task.sleep(for: .milliseconds(60))
        putSplit(d)
        if let i = costRow, let c = d.answers["cost"] { answers[i] = c }
    }

    private func putSplit(_ d: FormDraft) {
        splitMode = d.splitMode; splitWhole = d.splitWhole; totalLeads = d.totalLeads ?? false
        splitTyped = d.splitTyped; gaveWay = Set(d.gaveWay); splitValues = d.splitValues
    }

    private func prefill() {
        guard !loaded else { return }
        loaded = true
        // Came from checking a calendar booking's place page: it's that booking being logged, on its date.
        let booked = date ?? CalendarWatch.shared.checkingDate(for: spot)
        if editing == nil, let booked {
            visitDate = min(booked, .now)
            moment = CalendarWatch.shared.moment(for: spot, on: booked) ?? spot.experience.moment(at: booked)
        }
        if editing == nil, joining == nil, let opening {
            visitDate = min(opening.date, .now); rating = opening.rating
            separate = opening.separate; momentTouched = true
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
            if rating == nil { rating = o.youSaid }
            answers = spot.experience.questions.map { _ in "" }
            visitDate = o.visitDate
            moment = o.moment.flatMap { $0.isEmpty ? nil : $0 } ?? spot.experience.moment(at: o.visitDate)
            momentTouched = true
            // Whole names, as the short form saves them: two people called Ana stay two.
            with = o.people.map { m in store.friends.first { $0.id == m.id }?.name ?? m.name } + o.guestNames
            withIds = o.people.map(\.id)
            shownIds = Set(withIds); shownNames = Set(with)
            normalizeWho()
            if let b = o.bill { loadSplit(b) }
        } else {
            answers = spot.experience.questions.map { _ in "" }
            moment = opening?.moment ?? spot.experience.defaultMoment
            #if DEBUG
            // Screenshots: `-sameDay` opens on the question, as if you'd logged this place earlier today.
            if Launch.has("-sameDay"), let v = store.visits.first(where: { $0.place.id == spot.id }) ?? store.visits.first {
                var earlier = v; earlier.visitDate = Calendar.current.date(bySettingHour: 13, minute: 0, second: 0, of: .now) ?? .now
                sameDay = earlier
            }
            #endif
            #if DEBUG
            if let n = Launch.value("-picked").flatMap(Int.init) { rating = Rating(rawValue: n) }
            if Launch.has("-moment") { result = DemoMoment.result(store); savedVisit = DemoMoment.visit(spot, moment: moment) }
            #endif
        }
        firstInRow = Set(withIds)
        initialTag = tagFingerprint
        openedBill = currentBill
    }

    /// Who came and the bill on a visit being edited. Shared, they're everyone's: what the others see is where the edit
    /// starts, not what this phone last had. A split somebody else typed, or one from before a reinstall, used to open as
    /// "Just mine", and an old one could be saved over a newer one. Your own change still on its way up stands.
    private func takeShared(_ v: Visit) {
        var bill = v.bill
        if let id = v.outingId, let o = OutingStore.shared.byId[id], !store.sharedPartWaiting(v.id) {
            bill = o.bill
            // Taken off since, on another phone or by a friend: saving this one doesn't invite them again.
            // By name too: a copy from the account has no ids for them.
            let gone = store.friends.filter { f in
                !o.people.contains { $0.id == f.id } && !o.guestNames.contains { PastVisits.sameName($0, f.name) }
                    && (withIds.contains(f.id) || with.contains { store.friend(named: $0)?.id == f.id })
            }
            func isGone(_ n: String) -> Bool {
                !o.people.contains { $0.answers(to: n) } && gone.contains { $0.name == n || $0.id == store.friend(named: n)?.id }
            }
            withIds.removeAll { id in !o.people.contains { $0.id == id } }
            left = with.filter(isGone)
            with.removeAll(where: isGone)
            shownNames.formUnion(with)
            with = with.map { n in o.people.first { $0.was != nil && $0.answers(to: n) }?.name ?? n }
            for m in o.people where !withIds.contains(m.id) { withIds.append(m.id); if !with.contains(where: { PastVisits.sameName($0, m.name) }) { with.append(m.name) } }
            for g in o.guestNames where !with.contains(where: { $0.caseInsensitiveCompare(g) == .orderedSame }) { with.append(g) }
        }
        shownIds.formUnion(withIds); shownNames.formUnion(with)
        normalizeWho()
        // An amount you typed yourself is yours, whatever the table's bill says: opened as the whole table, saving
        // anything else put your part of the bill over it.
        let own = v.outingId != nil && !(v.answer("cost") ?? "").isEmpty && (v.answer("costTable") ?? "").isEmpty
        if own {
            tableBill = v.clearBill == true ? nil : bill ?? v.outingId.flatMap { OutingStore.shared.byId[$0]?.bill }
            bill = nil
        }
        hadBill = bill != nil; paidBy = v.paidBy
        if let bill { loadSplit(bill) }
    }

    private var costRow: Int? {
        spot.experience.questions.firstIndex { $0.key == "cost" }.flatMap { $0 < answers.count ? $0 : nil }
    }

    /// "Just mine": your own amount, starting from your part of the bill. The table's total used to stay in the field,
    /// and saving it said you'd paid for everyone.
    private func justMine() {
        guard costIsTable else { return }
        let asOpened = openedBill.flatMap { was in tableTotal.map { $0.symbol == was.currency && Self.sameMoney($0.value, was.total) } } ?? false
        if let i = costRow, receiptTable != nil || asOpened {
            tableCost = answers[i]
            let share = costAnswers()["cost"] ?? ""
            shareShown = ownCost == nil ? share : nil
            answers[i] = ownCost ?? share
        }
        costIsTable = false
    }

    private func wholeTable() {
        guard !costIsTable else { return }
        if let b = tableBill {
            if let i = costRow { ownCost = answers[i] }
            tableBill = nil
            loadSplit(b)
            openedBill = currentBill
            return
        }
        if let i = costRow, let t = tableCost {
            ownCost = answers[i] == shareShown ? nil : answers[i]
            answers[i] = t
            tableCost = nil
        }
        costIsTable = true
        tableSize = max(tableSize, seated.count)
    }

    /// Nobody else has rated this shared visit yet, so its bill is only yours to take off. Not known counts as no.
    private var billOnlyYours: Bool {
        guard let id = editing?.outingId else { return true }
        return OutingStore.shared.byId[id]?.people.allSatisfy { !$0.joined } ?? false
    }

    /// Somebody else's bill, there to change: one bill for the whole visit, so a change here is a change for all of them.
    private var whoseBill: String? {
        guard let o = outingNow, o.bill != nil else { return nil }
        if let p = o.people.first(where: { o.paidBy == TabKey.of(userId: $0.id, name: nil) }), TabKey.of(userId: p.id, name: nil) != TabKey.me {
            return String(localized: "\(FirstName.of(p.name)) paid this bill. If you change it, it changes for everyone on the visit.")
        }
        return joining == nil ? nil : String(localized: "This bill is already on the visit. If you change it, it changes for everyone.")
    }

    /// There's a bill on the shared visit that "Just mine" leaves alone.
    private var billStays: Bool {
        !costIsTable && (tableBill != nil || hadBill && !billOnlyYours || joining != nil && openedBill != nil)
    }

    /// The shared copy, fetched as the form opens: taken only while nothing on the form has been touched.
    private func refreshShared() async {
        if let joining { return await refreshBill(joining) }
        guard let v = editing, let id = v.outingId, !AppConfig.demo else { return }
        let had = OutingStore.shared.byId[id].map { "\($0.updatedAt ?? .distantPast)" }
        guard let o = await OutingStore.shared.get(id), had != "\(o.updatedAt ?? .distantPast)", !changed, !numberPad else { return }
        costIsTable = false; splitValues = [:]; splitTyped = []; splitMode = .even; notInBill = []; putIn = []
        tableBill = nil; tableCost = nil; ownCost = nil; shareShown = nil
        if let i = costRow { answers[i] = v.answer("cost") ?? "" }
        with = v.with; withIds = v.withIds
        shownIds = []; shownNames = []
        takeShared(v)
        initialTag = tagFingerprint
        openedBill = currentBill
        await Task.yield()
        baseline = fingerprint
    }

    /// Their split, on a visit you've just said yes to: the invitation comes without it. Never over a cost you've typed.
    private func refreshBill(_ o: Outing) async {
        guard o.bill == nil, let b = await OutingStore.shared.billAfterYes(o.id), !costIsTable, costAnswers().isEmpty, !numberPad else { return }
        let was = changed, tags = tagFingerprint
        loadSplit(b)
        openedBill = currentBill
        if tags == initialTag { initialTag = tagFingerprint }
        await Task.yield()
        if !was { baseline = fingerprint }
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
        let date = v.visitDate.dayWords
        let ask = Calendar.current.isDateInToday(v.visitDate) ? String(localized: "You logged this today. Add to that visit?")
            : Calendar.current.isDateInYesterday(v.visitDate) ? String(localized: "You logged this yesterday. Add to that visit?")
            : String(localized: "You logged this on \(date). Add to that visit?")
        return VStack(spacing: 12) {
            VStack(spacing: 4) {
                Text(ask)
                    .typo(.group).foregroundStyle(Ember.ink)
                Text(v.moment.isEmpty ? "What you've added here goes on your earlier visit. Its verdict stays."
                     : "What you've added here goes on your \(loc(v.moment).lowercased()) visit. Its verdict stays.")
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                if let costs = twoBills(v) {
                    Text(costs).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
                let left = leftOut(v)
                if !left.isEmpty {
                    Text("This bill leaves out \(Outing.list(left)). You can change the split on the visit.")
                        .font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
            }
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            // Who's on it may not be on this phone yet, right after signing in.
            .task(id: v.id) { if let id = v.outingId, let o = await OutingStore.shared.get(id) { sameDayPeople = o.people.map(\.name) + o.guestNames; sameDayBill = o.bill } }
            PrimaryButton(title: saving ? String(localized: "Adding…") : String(localized: "Add to that visit")) { addToSameDay(v) }
                .disabled(saving || splitProblem != nil)
            Button("Log separately") { separate = true; sameDay = nil; save() }
                .buttonStyle(.textLink)
                .frame(minHeight: 44)
                .disabled(saving || splitProblem != nil)
        }
        .transition(.opacity)
    }

    /// Something typed here and something on that visit already: a visit keeps one. Drinks after dinner took the place of the
    /// dinner's bill, for everyone, without a word.
    private func twoBills(_ v: Visit) -> String? {
        let new = costAnswers()
        guard let typed = (new["costTable"] ?? new["cost"]).flatMap(Money.parse) else { return nil }
        let shared = v.outingId.flatMap { OutingStore.shared.byId[$0]?.bill } ?? sameDayBill ?? v.bill
        guard let there = shared.map({ (symbol: $0.currency, value: $0.total) }) ?? (v.answers["costTable"] ?? v.answer("cost")).flatMap(Money.parse), there.value > 0 else { return nil }
        let amount = Money.exact(there.symbol, there.value, country: v.place.country)
        // As addToSameDay does: a bill for the table stays unless this one is for the table too.
        if currentBill == nil, shared != nil || v.answers["costTable"] != nil {
            return String(localized: "The \(amount) bill already on it stays. Log separately to keep both.")
        }
        if typed.symbol == there.symbol, Self.sameMoney(typed.value, there.value) { return nil }
        return String(localized: "This replaces the \(amount) already on it. Log separately to keep both.")
    }

    /// People already on that visit who aren't in the bill on this form: their share isn't made up for them, it's said.
    private func leftOut(_ v: Visit) -> [String] {
        guard currentBill != nil else { return [] }
        var out: [String] = []
        for n in store.companyNames(v) + sameDayPeople where !(with + out).contains(where: { PastVisits.sameName($0, n) }) { out.append(n) }
        return out
    }

    /// Your part of an even split, in the currency's own decimals.
    private func evenShare(_ m: (symbol: String, value: Double)) -> Double {
        let unit = Currency.digits(m.symbol, country: spot.country) == 0 ? 1.0 : 100
        return (m.value / Double(people) * unit).rounded() / unit
    }

    /// What it cost, as it's saved: your share under "cost", and the whole table's total beside it.
    private func costAnswers() -> [String: String] {
        var a: [String: String] = [:]
        if let i = spot.experience.questions.firstIndex(where: { $0.key == "cost" }), i < answers.count {
            let typed = answers[i].trimmingCharacters(in: .whitespaces)
            guard !typed.isEmpty else { return [:] }
            a["cost"] = typed
            if costIsTable, let m = Money.parse(typed) {
                // A bill for the whole table is kept as the table total, and your cost becomes your fair share.
                a["costTable"] = typed
                a["cost"] = Money.precise(m.symbol, evenShare(m))
            }
        }
        // Split by % or amount: what you paid is your part of it.
        if let bill = currentBill, bill.mode != .even, bill.problem == nil, let mine = bill.amounts(digits: splitDigits).first {
            a["cost"] = Money.precise(bill.currency, mine)
            a["costTable"] = Money.precise(bill.currency, bill.total)
        }
        // A bill you're not in isn't what you spent: that stays as it was.
        if costIsTable, notInBill.contains(where: { $0.id == "me" }) { a["cost"] = editing?.answers["cost"] }
        return a
    }

    /// Adds this log's new photos, clips, note, dishes, people and bill to the visit already there that day, as one
    /// change Undo takes back.
    private func addToSameDay(_ v: Visit) {
        guard !saving else { return }
        saving = true
        normalizeWho()
        let picked = photos
        late.saving = true
        let cost = costAnswers(), bill = currentBill, paid = asksWhoPaid ? payerToSave : nil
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
            defer { late.saved(v.id, store, change: store.newestChange) }
            let before = merged
            // The bill on this phone may be older than the one everyone sees, so it isn't sent along with new people.
            if bill == nil, merged.outingId != nil, !store.sharedPartWaiting(v.id) { merged.bill = nil }
            for n in names where !store.companyNames(merged).contains(where: { $0.caseInsensitiveCompare(n) == .orderedSame }) { merged.with.append(n) }
            if !merged.isJustMe { for id in ids where !merged.withIds.contains(id) { merged.withIds.append(id) } }
            // A whole-table bill already on that visit stays, unless this log has one of its own.
            if !cost.isEmpty, bill != nil || (merged.bill == nil && merged.answers["costTable"] == nil && merged.outingId.flatMap({ OutingStore.shared.byId[$0]?.bill }) == nil) {
                merged.answers["cost"] = cost["cost"]
                merged.answers["costTable"] = cost["costTable"]
            }
            if let bill {
                let knew = merged.bill != nil || merged.outingId.flatMap({ OutingStore.shared.byId[$0]?.bill }) != nil
                merged.bill = bill; merged.clearBill = nil
                merged.newBill = !knew && merged.outingId != nil ? true : nil
                if !knew { merged.paidBy = paid }
            }
            // Logged as Just me, so what's added here mustn't end up on a visit friends can see.
            if justMe == true { merged.justMe = true; merged.outingId = nil; merged.withIds = [] } else { merged.openTable = true }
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
            store.undoable(String(localized: "Added to your visit to \(spot.name)")) { _ = store.log(merged, rankPosition: nil, from: before) }
            // New people or a new bill go to the shared visit too.
            if !merged.isJustMe, !merged.withIds.isEmpty || merged.outingId != nil || sentLink,
               merged.withIds != before.withIds || merged.with != before.with || bill != nil || sentLink { store.shareOuting(merged.id) }
            store.saveNow()
            saving = false
            keeper.finish(draftKey, saved: true)
            Haptics.verdictSaved()
            dismiss()
        }
    }

    private func save(noBill: Bool = false) {
        guard !saving else { return }
        guard rating != nil else {
            asked += 1
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            AccessibilityNotification.Announcement(String(localized: "Say how it was first.")).post()
            return
        }
        // A dish or a word of your own still in its field counts too: ending the typing hands it over.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        // A name still being typed in the split counts: the last one first, as naming one moves up those after it.
        if costIsTable {
            for (id, name) in splitNames.sorted(by: { $0.key.localizedStandardCompare($1.key) == .orderedDescending }) { nameInSplit(id, name) }
        }
        if totalMissing, !noBill { askTotal = true; return }
        // Already logged here that day: ask first (once), in place of the button.
        if !separate, sameDay == nil, let match = sameDayVisit { sameDay = match; return }
        // A friend picked by name (from Contacts or typed) is tagged as that friend, not saved as a stranger.
        normalizeWho()
        saving = true
        // Resizing and writing up to ten photos takes a moment: do it off the main thread, with "Saving…" showing.
        let picked = photos
        late.saving = true
        Task {
            // The fields that hand theirs over once they've lost the keyboard get their turn.
            try? await Task.sleep(for: .milliseconds(80))
            let written = await Task.detached(priority: .userInitiated) { picked.compactMap(Photos.save) }.value
            finishSave(files: keptPhotos + written)
        }
    }

    private func finishSave(files: [String]) {
        guard let rating else { saving = false; photos += late.giveBack(); return }
        if let editing {
            PhotoSync.shared.leave(editing.photoFiles.filter { !keptPhotos.contains($0) } + editing.videoFiles.filter { !keptVideos.contains($0) })
        }
        // Photos and clips that reached this visit while its form was open (still loading when it was logged, or back
        // from the account) stay on it: the form never showed them, so leaving them out wasn't a choice.
        var files = files, clips = keptVideos + videos
        if let editing, let now = store.visits.first(where: { $0.id == editing.id }) {
            files += now.photoFiles.filter { !editing.photoFiles.contains($0) && !files.contains($0) }
            clips += now.videoFiles.filter { !editing.videoFiles.contains($0) && !clips.contains($0) }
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
        // An amount of your own isn't part of a bill any more: with the old total still beside it, the next change to the
        // bill took its place.
        if let editing, !costIsTable, hadBill || !Self.sameCost(a["cost"], editing.answer("cost")) { a["costTable"] = nil }
        a.merge(costAnswers()) { _, new in new }
        a["dishes"] = OrderItem.encode(dishes)
        if dishes.isEmpty { a["order"] = nil }
        let bill = currentBill
        // Just me: the names stay on your visit, but nobody is tagged or told.
        // It leaves a visit it was shared on, too; the others keep theirs.
        let alone = justMe == true
        let tagged = alone ? [] : withIds
        // A link made from this form may have shared the visit since it opened.
        let sharedAs = editing.flatMap { e in store.visits.first { $0.id == e.id }?.outingId } ?? editing?.outingId
        var visit = Visit(id: saveID, place: spot, visitDate: visitDate, moment: moment, rating: rating,
                          rank: rank.map { $0 + 1 }, vibes: editing.flatMap { Set($0.vibes) == vibes ? $0.vibes : nil } ?? Array(vibes).sorted(), answers: a,
                          note: note.trimmingCharacters(in: .whitespacesAndNewlines), with: with + left.filter { n in !with.contains { $0 == n || PastVisits.sameName($0, n) } }, photoFiles: files,
                          videoFiles: clips, outingId: alone ? nil : joining?.id ?? sharedAs, withIds: tagged, bill: bill,
                          // Back to "Just mine" on a shared visit that had a bill: it comes off, unless a friend is in it by now.
                          // Taken from them too, what they'd spent was gone.
                          clearBill: !alone && bill == nil && editing?.outingId != nil && (hadBill && billOnlyYours || editing?.clearBill == true) ? true : nil)
        // Friends tagged (or the bill changed) on this visit: sent after the visit itself, and each new friend gets a notification.
        visit.justMe = justMe
        if !alone { visit.openTable = true }
        if !alone, bill != nil { visit.paidBy = asksWhoPaid ? payerToSave : editing.flatMap { e in store.visits.first { $0.id == e.id }?.paidBy } }
        var unsent = false
        if !alone {
            // Said by name, so nobody else goes: a phone that hasn't heard of somebody doesn't take them off.
            let before = editing.flatMap { e in store.visits.first { $0.id == e.id } }
            let off = shownIds.union(before?.takenOff ?? []).subtracting(tagged), names = shownNames.union(before?.namesOff ?? []).subtracting(with)
            visit.takenOff = off.isEmpty ? nil : Array(off)
            visit.namesOff = names.isEmpty ? nil : Array(names)
            // Untouched here, it stays as everyone has it: this one may be older.
            let waiting = before.map { store.sharedPartWaiting($0.id) } ?? false
            visit.newBill = bill != nil && visit.outingId != nil && (openedBill == nil || waiting && before?.newBill == true) ? true : nil
            // Shared while the form was open (a link sent from it), nobody else has it yet, so it goes along.
            let nobodyHasIt = editing != nil && editing?.outingId == nil && visit.outingId.flatMap { OutingStore.shared.byId[$0]?.bill } == nil
            if visit.outingId != nil, bill == openedBill, !waiting, !nobodyHasIt { visit.bill = nil }
            unsent = visit.outingId != nil && visit.bill != nil && nobodyHasIt
        }
        let tag = (!tagged.isEmpty || visit.outingId != nil) && tagFingerprint != initialTag || sentLink || unsent
        clipsSaved = true
        let write: () -> LogResult = {
            // You changed the kind here: every visit and list with this place follows.
            if let kind { store.setExperience(kind, forPlace: place.id); KindRepair.picked(place.id) }
            return store.log(visit, rankPosition: rank, from: editing)
        }
        result = store.undoable(isEdit ? String(localized: "Saved your changes to \(spot.name)") : String(localized: "Logged \(spot.name)"), held: !isEdit, write)
        if !isEdit { Headed.forget(spot); opening?.saved() }
        late.saved(visit.id, store, change: store.newestChange)
        keeper.finish(draftKey, saved: true)
        result?.compared = compared && rank != nil && rating.rawValue >= Rating.solid.rawValue
        if tag { store.shareOuting(visit.id) }
        // On the phone before the next screen is drawn: closed within the second, the app had lost it.
        store.saveNow()
        if let joining { OutingStore.shared.joined(joining.id) }
        // Tagged a friend: offer to link the older visits with them too, once this screen closes.
        let newlyTagged = tagged.filter { !(editing?.withIds ?? []).contains($0) }
        if !newlyTagged.isEmpty { PastVisits.shared.offerAfterTagging(newlyTagged) }
        // Logged somewhere today in another city: you're there, so Home follows you.
        if !isEdit, Calendar.current.isDateInToday(visitDate), store.city.id != spot.cityKey { store.cityID = spot.cityKey }
        #if !APPCLIP
        if !isEdit { AppRouter.shared.justLogged = spot.id }
        #endif
        saving = false
        if isEdit {
            Haptics.verdictSaved()
            dismiss()
            PastVisits.shared.logScreenClosed()
        } else { savedVisit = visit }
    }

    private var header: some View {
        HStack(spacing: 16) {
            PlaceThumb(place: spot, size: CGSize(width: 150, height: 150), corner: 14).frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(spot.name).typo(.section)
                Text(spot.kindLine).font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                FlowLayout(spacing: 8) {
                    if let change = opening?.change {
                        Button { keeper.finish(draftKey, saved: false); change(rating) } label: {
                            SmallPill(title: String(localized: "Change place"), icon: "pencil")
                        }
                        .buttonStyle(.pressable)
                    }
                    Button { choosingKind = true } label: {
                        SmallPill(title: String(localized: "Change kind"), icon: "pencil")
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Kind of place: \(loc(spot.experience.single)). Change")
                }
                .padding(.top, 4)
            }
            .confirmationDialog("What kind of place is it?", isPresented: $choosingKind, titleVisibility: .visible) {
                ForEach(Experience.allCases, id: \.self) { e in
                    Button(e.single.capitalized) { setKind(e) }
                }
            }
        }
    }

    /// The top of the form: where and when, how it was, who came, photos. The same order for a new visit, an edit and a friend's.
    /// In pieces, because the compiler gives up on the whole form as one.
    @ViewBuilder private func top(_ proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 12) { header; day }.staggerIn(0)
        if restored {
            Text("Picked up where you left off.").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        // The one thing it needs, first. The rest is there to add or to skip, and it says so.
        VStack(alignment: .leading, spacing: 12) {
            verdictCard(proxy)
            if !isEdit {
                Text("Everything below is optional.").font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
        }
        if let joining, !changingWho, !joining.names.isEmpty {
            field(String(localized: "Who came")) { alreadyThere(joining) }.staggerIn(1)
        } else {
            field(String(localized: "Who came along?")) { withRow }.staggerIn(1)
        }
        field(String(localized: "Add photos")) { photoRow }
    }

    /// "Today, evening", "31 December, dinner".
    private var whenLine: String {
        let cal = Calendar.current, m = loc(moment).lowercased()
        let d = cal.isDateInToday(visitDate) ? String(localized: "Today") : cal.isDateInYesterday(visitDate) ? String(localized: "Yesterday") : visitDate.dayWords
        return m.isEmpty ? d : String(localized: "log.when", defaultValue: "\(d), \(m)", comment: "Today, afternoon: a day, then a time of day")
    }

    /// The day and the part of it, always written out. Change opens both.
    @ViewBuilder private var day: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(whenLine).font(.system(.body)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button { withAnimation(Weight.settle) { pickingDate.toggle() } } label: {
                    if pickingDate { SmallPill(title: String(localized: "Done")) } else { SmallPill(title: String(localized: "Change"), icon: "pencil") }
                }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(pickingDate ? "Done" : "Change the day")
            }
            if pickingDate {
                DatePicker("Date", selection: $visitDate, in: ...Date.now, displayedComponents: [.date])
                    .datePickerStyle(.graphical).tint(tint)
                    .padding(8)
                    .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                    .transition(.opacity)
                FlowLayout(spacing: 8) {
                    ForEach(spot.experience.moments, id: \.self) { m in
                        Button { momentTouched = true; moment = m } label: { TagChip(text: loc(m), color: tint, selected: moment == m) }
                            .buttonStyle(.pressable)
                    }
                }
            }
        }
    }

    /// What kind of outing it was, and the vibe.
    @ViewBuilder private var occasion: some View {
        // What kind of outing: every kind of spot asks, so a date night at a bar counts as one too.
        field(String(localized: "What was the occasion?")) {
            FlowLayout(spacing: 8) {
                ForEach(VibeWords.occasions(spot.experience), id: \.self) { v in vibeChip(v) }
                ForEach(vibes.sorted().filter { VibeWords.isOccasion($0) && !VibeWords.occasions(spot.experience).contains($0) }, id: \.self) { v in vibeChip(v) }
                // The pills are suggestions: your own words become a chip of their own.
                AddOwnChip { w in OwnWords.addOccasion(w); withAnimation(Weight.settle) { _ = vibes.insert(w) } }
            }
        }
        .staggerIn(3)
        // The words follow the score: a meh visit gets what let it down, not "Hidden gem".
        field(VibeWords.low(rating) ? String(localized: "What wasn't good?") : String(localized: "The vibe")) {
            FlowLayout(spacing: 8) {
                ForEach(VibeWords.vibes(spot.experience, rating: rating), id: \.self) { v in vibeChip(v) }
                // Words this visit was saved with that aren't offered any more still show, so nothing vanishes.
                ForEach(vibes.sorted().filter { !VibeWords.isOccasion($0) && !VibeWords.vibes(spot.experience, rating: rating).contains($0) }, id: \.self) { v in vibeChip(v) }
                AddOwnChip { w in withAnimation(Weight.settle) { _ = vibes.insert(w) } }
            }
            Text("You can filter your spots by the occasion and the vibe later.")
                .font(Typo.caption).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: rating) { _, r in
            // Praise on a bad score (or gripes on a good one) no longer fits, so it comes off.
            let fits = Set(VibeWords.vibes(spot.experience, rating: r))
            // Words you typed yourself stay: only our suggestions that no longer fit come off.
            let ours = Set(VibeWords.allSuggested(spot.experience))
            withAnimation(Weight.settle) { vibes = vibes.filter { VibeWords.isOccasion($0) || fits.contains($0) || !ours.contains($0) } }
        }
    }

    /// Who paid, so the bill counts in who owes whom. It says you, and there's nothing to do when that's right.
    private var whoPaid: some View {
        Menu {
            MenuItems {
                ForEach(seated) { p in
                    Button { paidBy = payerKey(p) } label: { if p.id == payer?.id { Label(p.label, systemImage: "checkmark") } else { Text(p.label) } }
                }
                Button { paidBy = "" } label: { if paidBy == "" { Label("We each paid", systemImage: "checkmark") } else { Text("We each paid") } }
            }
        } label: {
            HStack(spacing: 12) {
                Text("Who paid?").font(Typo.body).foregroundStyle(Ember.ink)
                Spacer(minLength: 8)
                Text(payer?.label ?? (paidBy == "" ? String(localized: "We each paid") : String(localized: "Choose")))
                    .font(Typo.body.weight(.semibold)).foregroundStyle(Ember.ink).multilineTextAlignment(.trailing)
                Image(systemName: "chevron.up.chevron.down").scaledFont(12, .semibold, cap: 1.35).foregroundStyle(Ember.ink3).accessibilityHidden(true)
            }
            .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 48).contentShape(Rectangle())
        }
        .emberSurface(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
        .accessibilityIdentifier("log.payer")
    }

    /// What it cost and who pays what.
    @ViewBuilder private func billFields(_ proxy: ScrollViewProxy) -> some View {
        field(String(localized: "The bill")) {
            // Decide first: is this your bill or the whole table's? The receipt and the split follow from it.
            HStack(spacing: 12) {
                billOption(String(localized: "Just mine"), "person.fill", on: !costIsTable) { justMine() }
                billOption(String(localized: "Whole table"), "person.3.fill", on: costIsTable) { wholeTable() }
            }
            if billStays {
                Text("Only what you spent changes. The bill stays for everyone else.")
                    .font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            if costIsTable, let whoseBill {
                Text(whoseBill).font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("bill.whose")
            }
            if costIsTable {
                Stepper(value: Binding(get: { people }, set: { if $0 > people { addToSplit() } else if $0 < people { takeFromSplit() } }), in: fewest...20) {
                    Text(people == 1 ? "Only you in the split" : "Split between \(people) people").font(Typo.body)
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
                .emberSurface(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
                if asksWhoPaid { whoPaid }
            }
            ReceiptButton(tint: spot.experience.textColor, country: spot.country, people: people, shared: costIsTable) { r in
                // Beside what's there: with one dish typed, the bill's were left out while the form said "Added 2 items".
                let bill = dishes.adding(bill: r.items, instead: r.items.isEmpty ? [] : billDishes)
                withAnimation(Weight.settle) {
                    if !r.items.isEmpty { (dishes, billDishes) = bill }
                    // In the currency's own decimals: a third of ¥1,000 is ¥333.
                    let unit = Currency.digits(r.currency, country: spot.country) == 0 ? 1.0 : 100
                    let yours = (r.yourCost * unit).rounded() / unit
                    // The whole table's bill, when that's what's being filled in: your part of it is in the split below.
                    if let i = costRow { answers[i] = Money.precise(r.currency, r.tableTotal ?? yours) }
                    receiptTable = r.tableTotal.map { Money.precise(r.currency, $0) }
                    let even = r.tableTotal.map { abs($0 / Double(max(1, people)) - r.yourCost) < 0.01 } ?? false
                    // What you picked goes on the shared bill too, or everyone else (and the tab) saw an even split.
                    if let t = r.tableTotal, costIsTable, splitPeople.contains(where: { $0.id == "me" }) {
                        if even { if splitMode != .even { setSplitMode(.even) } }
                        else { setSplitMode(.amount); splitWhole = t; editShare("me", String(format: unit == 1 ? "%.0f" : "%.2f", yours)) }
                    }
                }
                return bill.new.count
            }
            // What it cost sits with the bill and the receipt, not further down the page.
            if let i = spot.experience.questions.firstIndex(where: { $0.key == "cost" }), i < answers.count {
                Text(spot.experience.questions[i].label).font(Typo.secondary.weight(.semibold)).foregroundStyle(Ember.ink2).padding(.top, 4)
                CostField(text: $answers[i], country: spot.country, tint: tint, onCurrency: { costSymbol = $0 }).id("cost")
                // Opened with no signal: only your own part is on this phone, and that isn't the whole bill.
                if joining == nil, let id = editing?.outingId, OutingStore.shared.byId[id] == nil {
                    Text("How this bill is split hasn't loaded yet.").font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                }
                if costIsTable {
                    // Evenly, by % or by amount: a row per person, and whether it adds up. Your share is what you paid.
                    BillSplitEditor(people: splitPeople, currency: billSymbol,
                                    country: spot.country, total: tableTotal?.value, mode: splitMode, values: splitValues, problem: splitProblem,
                                    invite: guestInvite,
                                    onMode: setSplitMode,
                                    onEdit: editShare,
                                    onDone: { tidySplit() },
                                    onName: nameInSplit,
                                    onAdd: addToSplit,
                                    names: $splitNames,
                                    onSeen: { sumSeen = $0 })
                        .padding(.top, 4)
                        .onChange(of: splitPeople.map(\.id)) { _, _ in splitPeopleChanged() }
                        .onChange(of: tableTotal?.value) { _, t in totalChanged(t) }
                        .onChange(of: splitValues) { _, _ in totalFollowsShares() }
                }
            }
        }
        .id("bill").task { await showSplit(proxy) }
        .onChange(of: toTotal) { _, _ in withAnimation(Weight.settle) { proxy.scrollTo("cost", anchor: .center) } }
    }

    /// What you had, and the rest this kind of place asks.
    @ViewBuilder private func questionFields(_ proxy: ScrollViewProxy) -> some View {
        ForEach(Array(spot.experience.questions.enumerated()).filter { $0.element.key != "cost" && $0.offset < answers.count }, id: \.offset) { i, q in
            field(q.label) {
                if q.key == "cost" {
                    CostField(text: $answers[i], country: spot.country, tint: tint)
                } else if q.key == "order" {
                    PickFromMenu(place: spot, dishes: $dishes) { sum, code in
                        if let c = costRow { answers[c] = Money.precise(Currency.written(code, in: spot.country), sum) }
                    }
                    DishListEditor(items: $dishes, placeholder: VibeWords.low(rating) ? String(localized: "What you wouldn't order again") : q.placeholder, tint: Ember.ember, friendsSee: notesOpen != nil,
                                   onNext: { withAnimation(Weight.settle) { proxy.scrollTo(DishListEditor.nextField, anchor: UnitPoint(x: 0.5, y: 0.8)) } },
                                   onTyping: {
                                                   keeper.typing = $0; keeper.soon(draftKey, snap)
                                                   let some = !$0.trimmingCharacters(in: .whitespaces).isEmpty
                                                   if typingDish != some { typingDish = some }
                                               })
                } else {
                    TextField(q.key == "order" && VibeWords.low(rating) ? String(localized: "What you wouldn't order again") : q.placeholder, text: $answers[i])
                        .font(Typo.body)
                        .padding(16)
                        .quiet(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
                }
            }
        }
    }

    private var notes: some View {
        field(String(localized: "Your notes")) {
            TextField("What to order, what to skip, where to sit", text: $note, prompt: Text("What to order, what to skip, where to sit").foregroundStyle(Ember.ink2), axis: .vertical)
                .lineLimit(3...6)
                .font(Typo.body)
                .padding(16)
                .quiet(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
            Text(notesOpen ?? String(localized: "Only you can read this."))
                .font(Typo.caption).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("log.notes.who")
        }
    }

    /// Who reads your note, or nil when it's only you.
    private var notesOpen: String? {
        if justMe == true { return nil }
        guard Session.shared.user?.shareVisits == true else { return tableSees ? String(localized: "Everyone on this visit can read this.") : nil }
        switch Session.shared.user?.account {
        case "public": return String(localized: "Everyone can read this.")
        case "private": return String(localized: "Your followers can read this.")
        default: return String(localized: "Your friends can read this.")
        }
    }

    /// Who can see it, and the way to delete it.
    @ViewBuilder private var closing: some View {
        // Only worth asking when friends could see it at all (or it's already yours alone).
        // Not while adding your rating to a friend's shared visit: that one is for the people who came.
        if joining == nil, Session.shared.user?.shareVisits == true || justMe == true {
            field(String(localized: "Who can see this?")) {
                HStack(spacing: 12) {
                    option(audience, "person.2.fill", on: justMe != true) { setJustMe(false) }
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
                .font(Typo.body).foregroundStyle(.red).frame(maxWidth: .infinity, minHeight: 44)
                // On the button, so the question opens from it (on the whole sheet it floated mid-screen).
                .confirmationDialog(editing.map(Outing.deleteQuestion) ?? String(localized: "Delete this visit and its photos?"), isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) {
                        if let editing { withAnimation { store.undoable(String(localized: "Deleted your visit to \(editing.place.name)")) { store.deleteVisit(editing) } } }
                        keeper.finish(draftKey, saved: true)
                        dismiss()
                    }
                }
        }
    }

    /// Save at the foot, or Done over a number pad.
    @ViewBuilder private var saveBar: some View {
        if !numberPad {
        VStack(spacing: 8) {
            // Says why Save waits: a split that doesn't add up.
            // Not when the split is on screen saying the same.
            if let splitProblem, !sumSeen {
                Text(splitProblem).font(.system(.subheadline, weight: .medium)).foregroundStyle(Ember.ember)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
            if asked > 0, rating == nil {
                Text("Say how it was first.").font(.system(.subheadline, weight: .medium)).foregroundStyle(Ember.mark)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
            if let sameDay {
                sameDayStep(sameDay)
            } else {
                PrimaryButton(title: saving ? String(localized: "Saving…") : (isEdit ? String(localized: "Save changes") : String(localized: "Log it"))) { save() }
                    .disabled(saving || splitProblem != nil)
                    .confirmationDialog("The bill has no total", isPresented: $askTotal, titleVisibility: .visible) {
                        Button("Add the total") { toTotal += 1 }
                        Button("Log it without the bill") { justMine(); save(noBill: true) }
                        Button("Cancel", role: .cancel) {}
                    } message: { Text("It's split between \(people), but nobody will see it without what the table paid.") }
            }
        }
        .animation(Weight.settle, value: splitProblem)
        .animation(Weight.settle, value: sumSeen)
        .animation(Weight.fade, value: sameDay?.id)
        .animation(Weight.settle, value: asked > 0 && rating == nil)
        .padding(.horizontal, Theme.margin).padding(.vertical, 12)
        .bottomGround()
        } else {
            NumberPadBar()
        }
    }

    private func verdictCard(_ proxy: ScrollViewProxy) -> some View {
        scoreCard.staggerIn(2).id("verdict")
            .onChange(of: asked) { _, _ in withAnimation(Weight.settle) { proxy.scrollTo("verdict", anchor: .center) } }
    }

    private func leave() {
        if changed || typingDish { confirmDiscard = true } else { keeper.finish(draftKey, saved: false); dismiss() }
    }

    private var scoreCard: some View {
        RatingSlider(rating: $rating)
    }

    /// "Which one wins?", last of what you can add: under the verdict it came in as you reached for who came, and pushed the
    /// form down. Where it stands follows from the verdict, so it waits for one.
    @ViewBuilder private var ranking: some View {
        if let rating {
            RankCompare(place: spot, verdict: rating, editing: editing?.id, date: visitDate, moment: moment, rank: $rank, compared: $compared).id(spot.experience)
                .transition(.opacity)
        }
    }

    /// The whole table's bill, split with somebody, and no total: it was saved without the split and without a word, and
    /// the friend heard of no bill.
    private var totalMissing: Bool {
        !isEdit && joining == nil && costIsTable && splitMode == .even && people > 1 && (tableTotal?.value ?? 0) <= 0
    }

    /// The people on the shared visit this form belongs to, whether or not they're your friends too.
    private var members: [Outing.Member] {
        joining?.people ?? editing?.outingId.flatMap { OutingStore.shared.byId[$0]?.people } ?? []
    }

    /// The ones who have this visit in their own list too: only they can leave it. Taking one off looked saved, left them
    /// on it, and gave their part of the bill to "Someone else".
    private var hasItToo: Set<String> { justMe == true ? [] : Set(members.filter { $0.joined && withIds.contains($0.id) }.map(\.id)) }

    /// Who's left on the visit out of `names`, with anyone who can't be taken off kept where they were, and a line that says so.
    private func stays(_ names: [String]) -> [String] {
        let theirs = members.filter { hasItToo.contains($0.id) }
        let kept = with.filter { n in !names.contains(n) && theirs.contains { m in m.answers(to: n) || store.friend(named: n)?.id == m.id } }
        guard let first = kept.first else { return names }
        store.banner = String(localized: "\(FirstName.of(first, beside: with)) has this visit too, so they stay on it.")
        return with.filter { names.contains($0) || kept.contains($0) } + names.filter { !with.contains($0) }
    }

    private func member(named name: String) -> Outing.Member? { members.first { $0.answers(to: name) } }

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
            Button { withAnimation(Weight.settle) { changingWho = true } } label: { SmallPill(title: String(localized: "Change"), icon: "pencil") }
                .buttonStyle(.pressable)
        }
    }

    /// Everyone who came, as faces: friends on Chili first (tap to add, tap again to remove; they stay put with a
    /// tick), then people from Contacts. The + to add anyone else comes before them all. Avatars are ready for profile photos and Memoji.
    private var withRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 16) {
                    Button { picking = true } label: {
                        VStack(spacing: 8) {
                            Image(systemName: "plus").scaledFont(18, .semibold, cap: 1.35).foregroundStyle(Ember.ink)
                                .frame(width: 52, height: 52)
                                .quiet(Circle())
                            Text("Add a friend").font(Typo.caption).foregroundStyle(Ember.ink2).multilineTextAlignment(.center)
                                .fixedSize(horizontal: typeSize.isAccessibilitySize, vertical: true)   // on two lines, never cut to "Add a fri…"
                                // Room for the longest word ("znajomego"), a little past the column on either side.
                                .frame(width: typeSize.isAccessibilitySize ? nil : 72)
                        }
                        .frame(minWidth: 62, maxWidth: typeSize.isAccessibilitySize ? nil : 62)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Add a friend")
                    ForEach(rowFriends) { f in
                        let on = withIds.contains(f.id) || with.contains(f.name)
                        Button {
                            withAnimation(Weight.settle) {
                                if on {
                                    with = stays(with.filter { $0 != f.name && store.friend(named: $0)?.id != f.id })
                                    if !hasItToo.contains(f.id) { withIds.removeAll { $0 == f.id } }
                                }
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
                                with = stays(with.filter { $0 != name })
                                if let m, !hasItToo.contains(m.id) { withIds.removeAll { $0 == m.id } }
                            }
                        } label: {
                            face(Avatar(friend: m?.friend ?? Friend(id: "contact-" + name, name: name), size: 52), name: name, on: true)
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(name)
                        .accessibilityAddTraits(.isSelected)
                        .accessibilityHint("Takes them off")
                    }
                }
                .padding(.vertical, 4)
                // Each column is 5 wider than its face on either side: the first face starts at the page's margin.
                .padding(.leading, -5)   // design-ok: undoes the column being wider than its face
            }
            // As wide as the page: a face showing in the margin took no taps there.
            .contentMargins(.horizontal, Theme.margin, for: .scrollContent)
            .padding(.horizontal, -Theme.margin)
            .scrollClipDisabled()   // the first face's ring reaches past the margin
            // Friends newly tagged hear about it, and can add their own rating.
            if !withIds.isEmpty, joining == nil, editing?.outingId == nil, justMe != true {
                // By name: beside somebody who isn't a friend, "they" could be either.
                let told = store.friends.filter { withIds.contains($0.id) }.map { FirstName.of($0.name, beside: with) }
                Text(told.count == 1 && withIds.count == 1 ? "\(told[0]) will get a notification to add their own rating."
                     : told.count == withIds.count && told.count < 4 ? "\(Outing.list(told)) will each get a notification to add their own rating."
                     : "They'll each get a notification to add their own rating.")
                    .font(Typo.caption).foregroundStyle(Ember.ink2)
            }
            if tableSees {
                Text("Everyone on this visit sees all of it: photos, what you ordered, notes and the bill.")
                    .font(Typo.caption).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            // Only people who really aren't your friends yet: a friend's first name is that friend, not someone to invite.
            // Someone on the shared visit is on Chili too, even when they're a friend's friend and not yours.
            let strangers = store.guestNames(with, tagged: withIds).filter { member(named: $0) == nil }
            if !strangers.isEmpty, let invite = guestInvite {
                VStack(alignment: .leading, spacing: 4) {
                    Text(strangers.count == 1 ? "\(strangers[0]) isn't in your friends yet. Your link puts them on this visit, whether they have Chili or not."
                         : "Not in your friends yet. Your link puts them on this visit, whether they have Chili or not.")
                        .font(Typo.caption).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    ForEach(strangers, id: \.self) { n in
                        GuestLinkMenu(visitID: invite.visitID, name: n, place: invite.place, onMade: invite.onMade) { _ in
                            Label("Invite \(FirstName.of(n, beside: with))", systemImage: "paperplane.fill")
                                .scaledFont(15, .semibold).foregroundStyle(Ember.link)
                                .frame(minHeight: 44).contentShape(Rectangle())
                        }
                    }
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
            Text(FirstName.of(name, beside: with)).font(Typo.caption)
                .foregroundStyle(on ? Theme.ink : Ember.ink2).multilineTextAlignment(.center).lineLimit(2)
                // In the largest text the column is as wide as the name: the row scrolls, so there's room.
                .fixedSize(horizontal: typeSize.isAccessibilitySize, vertical: false)
        }
        .frame(minWidth: 62, maxWidth: typeSize.isAccessibilitySize ? nil : 62)
    }

    private func billOption(_ title: String, _ icon: String, on: Bool, _ tap: @escaping () -> Void) -> some View {
        option(title, icon, on: on, tap)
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
    /// Who sees a visit that isn't Just me. "Friends" on a public account wasn't true: anyone can.
    private var audience: String {
        switch Session.shared.user?.account {
        case "public": String(localized: "Everyone")
        case "private": String(localized: "Followers")
        default: String(localized: "Friends")
        }
    }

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
                Button { pickingPhotos = true } label: {
                    VStack(spacing: 8) {
                        Image(systemName: "photo.badge.plus").scaledFont(28, .medium, cap: 1.35)
                        Text("Add photos or videos").font(Typo.headline)
                        Text("The food, the table, the view").font(Typo.secondary).foregroundStyle(Ember.ink2)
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
                            RoundedRectangle(cornerRadius: Corner.tile, style: .continuous).fill(Ember.wash)
                                .frame(width: 130, height: 150)
                                .overlay(Shimmer().clipShape(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous)))
                                .overlay { ProgressView().tint(Ember.ink2) }
                                .accessibilityElement(children: .ignore).accessibilityLabel("Loading")
                                .transition(.opacity)
                        }
                        if photoRoom + videoRoom > 0 {
                            Button { pickingPhotos = true } label: {
                                VStack(spacing: 8) {
                                    Image(systemName: "plus").scaledFont(22, .semibold, cap: 1.35)
                                    Text("More").font(Typo.secondary)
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
                Text(whoSeesPhotos)
            } icon: { Image(systemName: photosStayMine ? "lock.fill" : "person.2.fill") }
                .font(Typo.caption).foregroundStyle(Ember.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var whoSeesPhotos: LocalizedStringKey {
        let me = Session.shared.user, hidden = me?.shareVisits == false
        if justMe == true { return "Private to you. Only you can see this visit." }
        if !hidden, me?.account == "public" { return "Anyone on Chili can see your photos. You can make your account private in Privacy." }
        if tableSees { return !hidden && me?.account == "private" ? "Everyone on this visit and your followers can see these photos." : "Everyone on this visit can see these photos." }
        if hidden { return "Private to you. Friends see photos only if you turn that on in Privacy." }
        if me?.account == "private" { return "Your followers can see your photos." }
        return me?.photosShown == true ? "Friends can see your photos. You can turn that off in Privacy." : "Private to you. Friends see photos only if you turn that on in Privacy."
    }

    private func vibeChip(_ v: String) -> some View {
        Button { if vibes.contains(v) { vibes.remove(v) } else { vibes.insert(v) } } label: {
            TagChip(text: loc(v), color: tint, selected: vibes.contains(v))
        }
        .buttonStyle(.pressable)
    }

    /// "Split the bill" on the card after logging comes straight here.
    private func showSplit(_ proxy: ScrollViewProxy) async {
        guard splitting, !splitShown else { return }
        splitShown = true
        try? await Task.sleep(for: .milliseconds(350))   // the visit is on the form by then
        let was = changed
        withAnimation(Weight.settle) { wholeTable(); proxy.scrollTo("bill", anchor: .top) }
        // Opening the split isn't something you changed: Cancel straight after it asks nothing.
        try? await Task.sleep(for: .milliseconds(50))
        if !was, baseline != nil { baseline = fingerprint }
    }

    private func field<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
            content()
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
/// Photos and clips still coming in from the library when Log it is tapped. The visit saves at once, and each of these
/// goes onto it when it's ready: a minute of video takes a few seconds to shrink, and nobody should have to wait for it.
@MainActor
final class LateMedia {
    /// Saving has begun: what was in the form is on its way, anything after this is ours.
    var saving = false
    /// The form was closed without logging.
    var cancelled = false
    private var visit: String?
    private var change: UUID?
    private var photos: [UIImage] = []
    private var clips: [String] = []

    /// True when it was taken; otherwise the form shows it.
    func took(photo: UIImage, _ store: Store) -> Bool {
        if cancelled { return true }
        guard saving else { return false }
        photos.append(photo); flush(store)
        return true
    }
    func took(clip: String, _ store: Store) -> Bool {
        if cancelled { Videos.discard([clip]); return true }
        // The form's own clips are read when the visit is made, so until then they still go there.
        guard visit != nil else { return false }
        clips.append(clip); flush(store)
        return true
    }
    /// `change`: what Undo would take back, when the visit was already there before.
    func saved(_ id: String, _ store: Store, change: UUID? = nil) { visit = id; self.change = change; flush(store) }

    /// Leaving Chili while a video is still being shrunk: iOS gives it the time to finish. Call the answer when done.
    static func keepGoing() -> () -> Void {
        #if APPCLIP
        return {}
        #else
        var id = UIBackgroundTaskIdentifier.invalid
        let end = { if id != .invalid { UIApplication.shared.endBackgroundTask(id); id = .invalid } }
        id = UIApplication.shared.beginBackgroundTask(expirationHandler: end)
        return end
        #endif
    }
    /// -slowPics 15: every photo and clip takes that long to come in, to log before they have.
    static func slowly() async {
        #if DEBUG
        if let s = Launch.value("-slowPics").flatMap(Double.init) { try? await Task.sleep(for: .seconds(s)) }
        #endif
    }
    /// It couldn't be saved after all: back to the form.
    func giveBack() -> [UIImage] { defer { photos = []; saving = false }; return photos }

    private func flush(_ store: Store) {
        guard let visit, !(photos.isEmpty && clips.isEmpty) else { return }
        let ready = photos, films = clips
        photos = []; clips = []
        let change = change
        Task {
            let files = await Task.detached(priority: .userInitiated) { ready.compactMap(Photos.save) }.value
            store.addLate(photos: files, clips: films, to: visit, change: change)
        }
    }
}

enum PhotoLoad {
    static func image(_ item: PhotosPickerItem, maxSide: Int = 2048) async -> UIImage? {
        guard let data = try? await item.loadTransferable(type: Data.self) else { return nil }
        return await image(data, maxSide: maxSide)
    }
    static func image(_ data: Data, maxSide: Int = 2048) async -> UIImage? {
        await Task.detached(priority: .userInitiated) { () -> UIImage? in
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
    static func low(_ r: Rating?) -> Bool { r == .meh || r == .never }

    /// Everything not an occasion: what a change of score clears when it no longer fits.
    static func vibes(_ e: Experience, rating: Rating?) -> [String] {
        let occ = Set(occasionWords).union(oldOccasions)
        let neutral = e.vibes.filter { !occ.contains($0) && !praise.contains($0) }
        let good = e.vibes.filter { praise.contains($0) }
        switch rating {
        // No verdict yet: the good words, as most visits are. A bad score swaps them.
        case nil: return good + neutral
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

/// A log half filled in is never swept away by an alert or a link: iOS shows one sheet at a time, so theirs waits until this one is saved or closed.
@MainActor enum OpenLog {
    static var unfinished = false
    static func closed() async {
        guard unfinished else { return }
        while unfinished { try? await Task.sleep(for: .milliseconds(300)) }
        try? await Task.sleep(for: .milliseconds(700))   // the sheet slides away first
    }
}

/// Says when a sheet that can't be pulled away is pulled down. SwiftUI keeps its own delegate on the sheet: everything else goes on to that.
private struct PulledDown: UIViewControllerRepresentable {
    var tried: () -> Void
    func makeUIViewController(context: Context) -> Watcher { Watcher() }
    func updateUIViewController(_ v: Watcher, context: Context) { v.ear.tried = tried; v.listen() }
    static func dismantleUIViewController(_ v: Watcher, coordinator: ()) { v.stop() }

    final class Watcher: UIViewController {
        let ear = Ear()
        private weak var sheet: UIPresentationController?
        override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); listen() }
        func listen() {
            var top: UIViewController = self
            while let p = top.parent { top = p }
            guard view.window != nil, let s = top.presentationController, top.presentingViewController != nil, s.delegate !== ear else { return }
            ear.first = s.delegate as? NSObject
            s.delegate = ear
            sheet = s
        }
        func stop() { if let sheet, sheet.delegate === ear { sheet.delegate = ear.first as? UIAdaptivePresentationControllerDelegate } }
    }

    final class Ear: NSObject, UIAdaptivePresentationControllerDelegate {
        nonisolated(unsafe) weak var first: NSObject?
        var tried: () -> Void = {}
        func presentationControllerDidAttemptToDismiss(_ c: UIPresentationController) {
            (first as? UIAdaptivePresentationControllerDelegate)?.presentationControllerDidAttemptToDismiss?(c)
            tried()
        }
        override func responds(to s: Selector!) -> Bool { super.responds(to: s) || first?.responds(to: s) == true }
        override func forwardingTarget(for s: Selector!) -> Any? { first?.responds(to: s) == true ? first : super.forwardingTarget(for: s) }
    }
}
