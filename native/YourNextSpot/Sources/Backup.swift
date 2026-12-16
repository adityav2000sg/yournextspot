import SwiftUI
import UniformTypeIdentifiers

// MARK: - One-file backup: everything in a .chili file, and back again
//
// A .chili file is JSON: visits, lists, the hit list, rankings and the settings worth keeping, and (when you ask for
// them) your photos. Opening one in Chili brings back what this phone hasn't got, matched by each visit's client key,
// so restoring twice never doubles anything.

extension UTType {
    /// Declared in project.yml (UTExportedTypeDeclarations), conforming to public.json.
    static let chiliBackup = UTType(exportedAs: "com.adityavaidya.chili.backup", conformingTo: .json)
}

/// A setting as UserDefaults keeps it.
enum SettingValue: Codable, Equatable {
    case string(String), int(Int), double(Double), bool(Bool), strings([String]), data(Data)

    init?(_ any: Any) {
        switch any {
        case let v as String: self = .string(v)
        case let v as Bool where type(of: any) == type(of: NSNumber(value: true)): self = .bool(v)
        case let v as Int: self = .int(v)
        case let v as Double: self = .double(v)
        case let v as [String]: self = .strings(v)
        case let v as Data: self = .data(v)
        default: return nil
        }
    }
    var value: Any {
        switch self {
        case .string(let v): v
        case .int(let v): v
        case .double(let v): v
        case .bool(let v): v
        case .strings(let v): v
        case .data(let v): v
        }
    }
}

struct ChiliBackup: Codable {
    var kind = "chili-backup"
    var version = 1
    var exportedAt: Date
    var appVersion: String
    var visits: [Visit]
    var wantToGo: [Place]
    var lists: [SpotList]
    var rankings: [String: [String]]
    var settings: [String: SettingValue]
    /// Photo file name → JPEG bytes (base64 in the file). Only when you chose to include them.
    var photos: [String: Data]?

    /// Settings worth carrying to a new phone: how Chili looks, your taste answers, your list tiers. Not the one-off
    /// "seen this" flags, which a new phone should show again.
    static let settingKeys = ["appearance", "city", "taste.style", "taste.budget", "taste.looks", "taste.notForMe", "taste.rejected",
                              "taste.rejectedNames", "money.home", "recap.muted", "leaderboard.period", "leaderboard.metric",
                              "showdown-name", "list.tiers"]

    enum CodingKeys: String, CodingKey { case kind, version, exportedAt, appVersion, visits, wantToGo, lists, rankings, settings, photos }

    init(exportedAt: Date, appVersion: String, visits: [Visit], wantToGo: [Place], lists: [SpotList], rankings: [String: [String]],
         settings: [String: SettingValue], photos: [String: Data]?) {
        self.exportedAt = exportedAt; self.appVersion = appVersion; self.visits = visits; self.wantToGo = wantToGo
        self.lists = lists; self.rankings = rankings; self.settings = settings; self.photos = photos
    }

    /// Forgiving, like the store: a visit this build can't read is skipped, not the whole file.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(String.self, forKey: .kind)
        guard kind == "chili-backup" else { throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "not a Chili backup") }
        version = (try? c.decode(Int.self, forKey: .version)) ?? 1
        exportedAt = (try? c.decode(Date.self, forKey: .exportedAt)) ?? .now
        appVersion = (try? c.decode(String.self, forKey: .appVersion)) ?? ""
        visits = (try? c.decode(Lossy<Visit>.self, forKey: .visits))?.items ?? []
        wantToGo = (try? c.decode(Lossy<Place>.self, forKey: .wantToGo))?.items ?? []
        lists = (try? c.decode(Lossy<SpotList>.self, forKey: .lists))?.items ?? []
        rankings = (try? c.decode([String: [String]].self, forKey: .rankings)) ?? [:]
        settings = (try? c.decode([String: SettingValue].self, forKey: .settings)) ?? [:]
        photos = try? c.decodeIfPresent([String: Data].self, forKey: .photos)
    }
}

enum BackupFile {
    /// Writes the backup to a temporary .chili file for the share sheet. Photos are streamed in one at a time, so a
    /// big library isn't held in memory twice.
    @MainActor static func write(store: Store, photos: Bool) async -> URL? {
        var settings: [String: SettingValue] = [:]
        for k in ChiliBackup.settingKeys { if let v = UserDefaults.standard.object(forKey: k).flatMap(SettingValue.init) { settings[k] = v } }
        let backup = ChiliBackup(exportedAt: .now, appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
                                 visits: store.visits, wantToGo: store.wantToGo, lists: store.lists, rankings: store.rankings,
                                 settings: settings, photos: nil)
        let names = photos ? Array(Set(store.visits.flatMap(\.photoFiles))) : []
        let day = Date.now.formatted(.iso8601.year().month().day())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Chili backup \(day).chili")
        return await Task.detached(priority: .userInitiated) { () -> URL? in
            let e = JSONEncoder()
            e.dateEncodingStrategy = .iso8601
            guard var data = try? e.encode(backup), data.last == UInt8(ascii: "}") else { return nil }
            try? FileManager.default.removeItem(at: url)
            guard !names.isEmpty else { return (try? data.write(to: url)) == nil ? nil : url }
            // {"…":…} becomes {"…":…,"photos":{"a.jpg":"<base64>",…}}
            data.removeLast()
            data.append(contentsOf: Array(#","photos":{"#.utf8))
            guard FileManager.default.createFile(atPath: url.path, contents: data), let h = try? FileHandle(forWritingTo: url) else { return nil }
            defer { try? h.close() }
            try? h.seekToEnd()
            var first = true
            for n in names {
                guard let bytes = Photos.data(n), let key = try? JSONEncoder().encode(n) else { continue }
                var chunk = Data(first ? [] : Array(",".utf8))
                chunk.append(key)
                chunk.append(contentsOf: Array(":\"".utf8))
                chunk.append(bytes.base64EncodedData())
                chunk.append(contentsOf: Array("\"".utf8))
                try? h.write(contentsOf: chunk)
                first = false
            }
            try? h.write(contentsOf: Data("}}".utf8))
            return url
        }.value
    }

    /// Reads a .chili file off the main thread. Nil when it isn't one.
    static func read(_ url: URL) async -> ChiliBackup? {
        await Task.detached(priority: .userInitiated) {
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
            return try? JSONDecoder.api.decode(ChiliBackup.self, from: data)
        }.value
    }

    /// Brings a backup in: photos first (each saved under a new name), then visits with their photos pointed at the new
    /// names, lists, the hit list and rankings; settings only where this phone has none.
    @MainActor static func restore(_ b: ChiliBackup, into store: Store) -> (visits: Int, lists: Int, wants: Int, photos: Int) {
        let have = Set(store.visits.map(\.id))
        var renamed: [String: String] = [:]
        var photoCount = 0
        if let photos = b.photos {
            // Only the photos of visits that are new here: the rest are on this phone already.
            let wanted = Set(b.visits.filter { !have.contains($0.id) }.flatMap(\.photoFiles))
            for (name, bytes) in photos where wanted.contains(name) {
                if let saved = Photos.write(bytes) { renamed[name] = saved; photoCount += 1 }
            }
        }
        let visits = b.visits.map { v -> Visit in
            var v = v
            v.photoFiles = v.photoFiles.compactMap { renamed[$0] ?? (Photos.data($0) != nil ? $0 : nil) }
            v.videoFiles = []
            // Shared visits and tagged friends belong to the account the backup came from; the names stay.
            v.outingId = nil; v.withIds = []; v.bill = nil; v.clearBill = nil
            return v
        }
        let r = store.restore(visits: visits, wantToGo: b.wantToGo, lists: b.lists, rankings: b.rankings)
        for (k, v) in b.settings where UserDefaults.standard.object(forKey: k) == nil {
            if k == "list.tiers", case .data(let d) = v, let tiers = try? JSONDecoder().decode([String: ListTier].self, from: d) {
                for (id, t) in tiers where ListTiers.shared.tier(id) == nil { ListTiers.shared.set(t, for: id) }
            } else {
                UserDefaults.standard.set(v.value, forKey: k)
            }
        }
        return (r.visits, r.lists, r.wants, photoCount)
    }
}

// MARK: - Settings › Your data

/// Back up to a file (with or without photos), and restore one.
struct BackupRows: View {
    @EnvironmentObject var store: Store
    @State private var file: URL?
    @State private var busy: Bool?   // true: with photos
    @State private var picking = false
    @State private var restoring: FileRef?
    @State private var taps = 0

    private var photoCount: Int { store.visits.reduce(0) { $0 + $1.photoFiles.count } }

    var body: some View {
        Section {
            Button { export(photos: false) } label: {
                row("doc.badge.arrow.up", String(localized: "Back up to a file"), String(localized: "Visits, lists, hit list and settings"), busy == false)
            }
            if photoCount > 0 {
                Button { export(photos: true) } label: {
                    row("photo.on.rectangle", String(localized: "Back up with photos"), String(localized: "Adds your \(photoCount) photos. A bigger file."), busy == true)
                }
            }
            Button { taps += 1; picking = true } label: {
                row("arrow.down.doc", String(localized: "Restore from a backup"), String(localized: "Pick a .chili file"), false)
            }
        } header: {
            Text("One-file backup")
        } footer: {
            Text("A .chili file you keep wherever you like. Open it in Chili on any phone and it brings back what's missing; nothing already here is doubled.")
        }
        .disabled(busy != nil)
        .sensoryFeedback(.selection, trigger: taps)
        .sheet(isPresented: Binding(get: { file != nil }, set: { if !$0 { file = nil } })) {
            if let file { ActivitySheet(items: [file]).presentationDetents([.medium, .large]) }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.chiliBackup, .json]) { r in
            guard case .success(let url) = r else { return }
            // Copied while we have access, so the restore screen can read it in its own time.
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent("restore-\(UUID().uuidString).chili")
            if (try? FileManager.default.copyItem(at: url, to: copy)) != nil { restoring = FileRef(url: copy) }
        }
        .sheet(item: $restoring) { f in BackupRestoreView(url: f.url) }
    }

    private func row(_ icon: String, _ title: String, _ sub: String, _ spinning: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Ember.ember).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Typo.body).foregroundStyle(Theme.ink)
                Text(sub).font(Typo.caption).foregroundStyle(Ember.ink2)
            }
            Spacer(minLength: 8)
            if spinning { ProgressView() }
        }
        .contentShape(Rectangle())
    }

    private func export(photos: Bool) {
        taps += 1
        busy = photos
        Task {
            file = await BackupFile.write(store: store, photos: photos)
            busy = nil
            if file == nil { store.fail(String(localized: "Couldn't write the backup. Try again.")) }
        }
    }
}

// MARK: - Restore

/// Opened from Settings, or by opening a .chili file in Chili: what's in it, what's new here, one button.
struct BackupRestoreView: View {
    let url: URL
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var backup: ChiliBackup?
    @State private var failed = false
    @State private var result: (visits: Int, lists: Int, wants: Int, photos: Int)?

    private var newVisits: Int {
        guard let b = backup else { return 0 }
        let have = Set(store.visits.map(\.id))
        return Set(b.visits.map(\.id)).subtracting(have).count
    }

    var body: some View {
        NavigationStack {
            Group {
                if let result { done(result) }
                else if let backup { summary(backup) }
                else if failed { notABackup }
                else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
            .background(Theme.ground.ignoresSafeArea())
            .navigationTitle("Restore a backup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.ground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(result == nil ? "Cancel" : "Done") { dismiss() } } }
            .task {
                backup = await BackupFile.read(url)
                failed = backup == nil
                // Our own copy (Settings, or iOS's Inbox when it was opened in Chili): tidied away once read.
                if url.path.contains("/tmp/") || url.path.contains("/Documents/Inbox/") { try? FileManager.default.removeItem(at: url) }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: result == nil)
    }

    private func summary(_ b: ChiliBackup) -> some View {
        let n = newVisits
        let photos = b.photos?.count ?? 0
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(n == 0 ? "You're all caught up." : "\(n) visits to bring back.")
                        .font(Typo.display(30)).foregroundStyle(Theme.ink)
                    Text("Backed up \(b.exportedAt.formatted(.dateTime.day().month(.wide).year())). Anything already on this phone stays as it is.")
                        .font(Typo.body).foregroundStyle(Ember.ink2)
                }
                VStack(spacing: 0) {
                    line("fork.knife", String(localized: "\(b.visits.count) visits"), n == b.visits.count ? String(localized: "All new here") : String(localized: "\(n) new here"))
                    Hairline().padding(.leading, 52)
                    line("bookmark.fill", String(localized: "\(b.wantToGo.count) on your hit list"), nil)
                    Hairline().padding(.leading, 52)
                    line("list.bullet", String(localized: "\(b.lists.count) lists"), nil)
                    if photos > 0 {
                        Hairline().padding(.leading, 52)
                        line("photo.on.rectangle", String(localized: "\(photos) photos"), nil)
                    }
                }
                .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            }
            .padding(Theme.margin)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Hairline()
                EmberButton(title: n == 0 ? String(localized: "Bring in lists and settings") : String(localized: "Bring back \(n) visits"), icon: "arrow.down.doc") {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    result = BackupFile.restore(b, into: store)
                }
                .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 12)
            }
            .background(Theme.ground)
        }
    }

    private func line(_ icon: String, _ title: String, _ note: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Ember.ember).frame(width: 28)
            Text(title).font(Typo.headline).foregroundStyle(Theme.ink)
            Spacer(minLength: 8)
            if let note { Text(note).font(Typo.caption.weight(.semibold)).foregroundStyle(Ember.ink2) }
        }
        .padding(.horizontal, 12).frame(minHeight: 52)
    }

    private func done(_ r: (visits: Int, lists: Int, wants: Int, photos: Int)) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(r.visits + r.lists + r.wants == 0 ? "Nothing missing." : "Back where it belongs.")
                .font(Typo.display(30)).foregroundStyle(Theme.ink)
            if r.visits > 0 { Label("\(r.visits) visits back on your map", systemImage: "fork.knife") }
            if r.wants > 0 { Label("\(r.wants) on your hit list", systemImage: "bookmark.fill") }
            if r.lists > 0 { Label("\(r.lists) lists added", systemImage: "list.bullet") }
            if r.photos > 0 { Label("\(r.photos) photos", systemImage: "photo.on.rectangle") }
            Spacer()
        }
        .font(Typo.body).foregroundStyle(Theme.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.margin)
        .transition(.opacity)
    }

    private var notABackup: some View {
        VStack(spacing: 10) {
            Text("That isn't a Chili backup.").font(Typo.display(26)).foregroundStyle(Theme.ink)
            Text("Pick a .chili file made from Settings, Your data, Back up to a file.").font(Typo.body).foregroundStyle(Ember.ink2)
                .multilineTextAlignment(.center)
        }
        .padding(Theme.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
