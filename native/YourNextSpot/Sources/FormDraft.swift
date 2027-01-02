import UIKit
import CryptoKit

// MARK: - A half-filled form, kept
//
// iOS closes Chili whenever it wants the memory, and a form with ten minutes of typing in it went with it. What's on the
// form is written down as it changes, on this phone only, and comes back when the same log is opened again. It goes when
// you save, when you discard it yourself, when you sign out, and after two weeks.
//
// It never becomes a visit on its own. A new log keeps the id it will be saved under, so one that was saved just as Chili
// closed is recognised and dropped. A draft is filed under the account that wrote it: nobody else signed in here gets it.

struct FormDraft: Codable {
    /// The account it belongs to.
    var owner = ""
    var at = Date.now
    /// What the visit will be saved as.
    var visitID = ""
    /// Where it was, for a new one: Home offers it by name.
    var place: Place?
    var key: String?
    /// The visit as it was when an edit started, and who's on the shared one with its bill: changed since, only what you
    /// touched comes back, and who came and the bill stay as they are now.
    var base: Visit?
    var shared = ""

    var visitDate = Date.now
    var rating: Rating?
    var rank: Int?
    var compared = false
    var moment = ""
    var momentTouched = false
    var vibes: [String] = []
    var kind: Experience?
    /// By question, so a change of kind can't put one answer under another's.
    var answers: [String: String] = [:]
    var dishes: [OrderItem] = []
    /// Which of them the last photographed bill put there. By place: a dish gets a new id when it's read back.
    var billDishes: [Int]?
    /// Still in the field, no Return yet.
    var typing = ""
    var note = ""
    var photos: [String] = []
    var clips: [String] = []
    var keptPhotos: [String] = []
    var keptVideos: [String] = []

    var with: [String] = []
    var withIds: [String] = []
    var justMe: Bool?
    var left: [String] = []
    var shownIds: [String] = []
    var shownNames: [String] = []
    var linked: [String] = []
    var changingWho = false

    var costIsTable = false
    var tableSize = 2
    var costSymbol: String?
    var receiptTable: String?
    var splitMode = OutingBill.Mode.even
    var splitValues: [String: String] = [:]
    var splitTyped: [String] = []
    var gaveWay: [String] = []
    var splitWhole: Double?
    /// The total was typed last, over the shares.
    var totalLeads: Bool?
    var splitNames: [String: String] = [:]
    var notInBill: [BillSplitEditor.Person] = []
    var putIn: [BillSplitEditor.Person] = []
    var openedBill: OutingBill?
    var tableBill: OutingBill?
    var tableCost: String?
    var ownCost: String?
    var shareShown: String?
    var hadBill = false
    var paidBy: String?

    /// Two copies of a visit are the same one, bill and people included (Visit's own == leaves those out).
    static func same(_ a: Visit?, _ b: Visit?) -> Bool {
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        // Visits are kept to the whole second. Compared any closer, every edit brought back after Chili was closed looked
        // changed on another phone, and lost who came and the bill.
        e.dateEncodingStrategy = .iso8601
        // The account writes when it was logged and "not only me" onto a visit the verdict has just made. That's the same
        // visit: taken for a change, closing Chili over the form lost the friend tagged on it, and the bill.
        func plain(_ v: Visit?) -> Visit? { v.map { var x = $0; x.loggedAt = nil; x.justMe = x.justMe == true ? true : nil; return x } }
        return (try? e.encode(plain(a))) == (try? e.encode(plain(b)))
    }
    @MainActor static func stamp(_ o: Outing?) -> String {
        guard let o else { return "" }
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        let bill = o.bill.flatMap { try? e.encode($0) }.map { String(decoding: $0, as: UTF8.self) } ?? ""
        return (o.people.map(\.id).sorted() + o.guestNames.sorted() + [bill]).joined(separator: "|")
    }
}

/// A new log that was never saved.
struct HalfLog: Equatable {
    let key: String
    let place: Place
    let date: Date
    /// The day it was opened for, when a booking or an alert opened it.
    var booked: Date? {
        guard key != "new|" + place.id else { return nil }
        let p = key.suffix(10).split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? Facts.calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)) : nil
    }
}

/// Visits with something added that was never saved, and new ones left half done, for Home to say so.
@MainActor
final class UnfinishedVisits: ObservableObject {
    static let shared = UnfinishedVisits()
    fileprivate var owner: String?
    fileprivate var ids: Set<String> = []
    fileprivate var new: [HalfLog] = []
    fileprivate func put(_ key: String, _ h: HalfLog?) {
        // The same place on the same day: nothing on Home changes while they type.
        guard new.first(where: { $0.key == key }) != h else { return }
        objectWillChange.send()
        new = (h.map { [$0] } ?? []) + new.filter { $0.key != key }
    }
    fileprivate func put(_ new: Set<String>) {
        guard new != ids else { return }
        objectWillChange.send()
        ids = new
    }
}

@MainActor
enum FormDrafts {
    private static let keep: TimeInterval = 14 * 86_400
    /// Saved or thrown away since Chili opened: not given back, even before the file has gone.
    private static var spent: Set<String> = []

    /// The demo keeps none (its visits come back at every opening), unless a test asks with -drafts.
    static var on: Bool { !AppConfig.demo || Launch.has("-drafts") }
    private static var owner: String { Store.shared.owner ?? Session.shared.user?.id ?? "nobody" }

    private static var root: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Drafts", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                     attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        }
        return dir
    }
    private static func file(_ key: String, _ who: String? = nil) -> URL {
        let name = SHA256.hash(data: Data(((who ?? owner) + "|" + key).utf8)).map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent(name + ".json")
    }
    private static func read(_ url: URL) -> FormDraft? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(FormDraft.self, from: $0) }
    }

    /// The visits whose form was left with something on it. Read from the files once for each person, and kept up as they change.
    static var unfinished: Set<String> {
        guard on else { return [] }
        let all = UnfinishedVisits.shared
        if all.owner != owner {
            all.owner = owner
            let mine = ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }.compactMap(read)
                .filter { $0.owner == owner && Date.now.timeIntervalSince($0.at) < keep }
            all.ids = Set(mine.compactMap(\.base?.id).filter { !spent.contains("edit|" + $0) })
            let kept = Set(Store.shared.visits.map(\.id))
            all.new = mine.sorted { $0.at > $1.at }.compactMap { d in
                guard let p = d.place, let key = d.key, !spent.contains(key), !kept.contains(d.visitID) else { return nil }
                return HalfLog(key: key, place: p, date: d.visitDate)
            }
        }
        return all.ids
    }
    static var halfLogs: [HalfLog] { _ = unfinished; return on ? UnfinishedVisits.shared.new : [] }
    private static func note(_ key: String, _ d: FormDraft?) {
        if key.hasPrefix("new|") { _ = unfinished; UnfinishedVisits.shared.put(key, d.flatMap { d in d.place.map { HalfLog(key: key, place: $0, date: d.visitDate) } }) }
        let waiting = d != nil
        guard key.hasPrefix("edit|") else { return }
        let id = String(key.dropFirst(5)), now = unfinished
        UnfinishedVisits.shared.put(waiting ? now.union([id]) : now.subtracting([id]))
    }

    static func load(_ key: String) -> FormDraft? {
        guard on, !spent.contains(key), let d = read(file(key)), d.owner == owner else { return nil }
        guard Date.now.timeIntervalSince(d.at) < keep else { drop(file(key), d); note(key, nil); return nil }
        return d
    }

    static func save(_ d: FormDraft, _ key: String) {
        guard on else { return }
        var d = d
        d.owner = owner; d.at = .now; d.key = key
        guard let data = try? JSONEncoder().encode(d) else { return }
        spent.remove(key)
        try? data.write(to: file(key), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        note(key, d)
    }

    static func exists(_ key: String) -> Bool { on && !spent.contains(key) && FileManager.default.fileExists(atPath: file(key).path) }

    /// Saved, or thrown away. After a save the file goes a moment later: closed before the visit itself was written, the
    /// form can still come back.
    static func finish(_ key: String, saved: Bool) {
        guard on else { return }
        let url = file(key)
        spent.insert(key)
        note(key, nil)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        guard saved else { drop(url, read(url)); return }
        Task {
            try? await Task.sleep(for: .seconds(2))
            // Opened and changed again meanwhile: that's a new draft, in the same file.
            if spent.contains(key) { drop(url, read(url)) }
        }
    }

    /// Its photos go with it. A clip only goes when no visit has it.
    private static func drop(_ url: URL, _ d: FormDraft?) {
        try? FileManager.default.removeItem(at: url)
        guard let d else { return }
        d.photos.forEach(forget)
        let kept = Set(Store.shared.visits.flatMap(\.videoFiles))
        Videos.discard(d.clips.filter { !kept.contains($0) })
    }

    /// Signed out: the drafts stay for that person (each is under its owner's name, and only they get it back), for two weeks at
    /// most. With nobody to keep them for, an account that was deleted, they all go.
    static func reset(keepFor id: String? = nil) {
        UnfinishedVisits.shared.owner = nil   // read again for whoever signs in
        if let id {
            for k in spent { drop(file(k, id), read(file(k, id))) }
            spent = []
            return
        }
        spent = []
        for url in (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] {
            if url.pathExtension == "json" { drop(url, read(url)) } else { try? FileManager.default.removeItem(at: url) }
        }
    }

    /// Two weeks old and never opened again.
    static func tidy() {
        guard on else { return }
        for url in (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] where url.pathExtension == "json" {
            if let d = read(url), Date.now.timeIntervalSince(d.at) >= keep { drop(url, d) }
        }
    }

    // Photos, as they'll look on the visit.
    static func write(_ image: UIImage) async -> String? {
        let name = UUID().uuidString + ".jpg", url = root.appendingPathComponent(name)
        return await Task.detached(priority: .utility) {
            guard let data = image.jpegData(compressionQuality: 0.92) else { return nil }
            do { try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]); return name } catch { return nil }
        }.value
    }
    static func image(_ name: String) -> UIImage? { UIImage(contentsOfFile: root.appendingPathComponent(name).path) }
    static func forget(_ name: String) { try? FileManager.default.removeItem(at: root.appendingPathComponent(name)) }
}

/// Writes one form down, a moment after it changes. A plain object, so keeping a draft never redraws the form being typed in.
@MainActor
final class DraftKeeper {
    /// A dish still in its field.
    var typing = ""
    /// Each photo on the form and the file that holds it, so it's written once.
    private(set) var files: [(image: UIImage, name: String)] = []
    private(set) var done = false
    private var wait: Task<Void, Never>?
    private var writing = false, again = false

    func have(_ image: UIImage, _ name: String) { files.append((image, name)) }
    func name(of image: UIImage) -> String? { files.first { $0.image === image }?.name }

    /// `snap`: the form as it is, or nil when nothing on it has changed.
    func soon(_ key: String, _ snap: @escaping () -> (FormDraft, [UIImage])?) {
        guard FormDrafts.on, !done else { return }
        wait?.cancel()
        wait = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            await self?.now(key, snap)
        }
    }

    func now(_ key: String, _ snap: @escaping () -> (FormDraft, [UIImage])?) async {
        guard FormDrafts.on, !done else { return }
        guard !writing else { again = true; return }
        writing = true
        defer { writing = false }
        repeat {
            again = false
            // The words first: they're quick, and the photos may not get the time.
            guard let (d, photos) = snap() else { if FormDrafts.exists(key) { FormDrafts.finish(key, saved: false); files = [] }; return }
            put(d, photos, key)
            let new = photos.filter { name(of: $0) == nil }
            for p in new {
                let n = await FormDrafts.write(p)
                if done { if let n { FormDrafts.forget(n) }; return }
                if let n { have(p, n) }
            }
            if !new.isEmpty, let (d, photos) = snap() { put(d, photos, key) }
            // Taken off the form since: its file goes too.
            let on = snap()?.1 ?? []
            for f in files where !on.contains(where: { $0 === f.image }) { FormDrafts.forget(f.name) }
            files.removeAll { f in !on.contains { $0 === f.image } }
        } while again && !done
    }

    private func put(_ d: FormDraft, _ photos: [UIImage], _ key: String) {
        var d = d
        d.photos = photos.compactMap(name(of:))
        FormDrafts.save(d, key)
    }

    func finish(_ key: String, saved: Bool) {
        done = true
        wait?.cancel()
        FormDrafts.finish(key, saved: saved)
    }
}
