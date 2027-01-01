#if !APPCLIP
import SwiftUI
import Combine
import MapKit
import PhotosUI
import Vision
import ImageIO

// MARK: - Photos you pick, turned into questions about where they were taken
//
// You pick the photos: Chili never looks through the library. Each one is read on the phone (when, where, the words in it), and PastRules decides what to offer. Every find is a question. Nothing is logged, sent or backed up
// until you've said where it was and how it was. Finds wait here, on this phone only, until they're answered.

struct PastFind: Codable, Identifiable, Hashable {
    struct Option: Codable, Hashable, Identifiable {
        var place: Place
        var clues: Set<PastRules.Clue> = []
        var id: String { place.id }
    }
    var sitting: Sitting
    /// Best first. Empty when it could be too many places: you find it yourself.
    var options: [Option]
    var id: String { sitting.id }
    var date: Date { sitting.date }
    /// The photos, by file name in PastFinds' folder.
    var files: [String] { sitting.photos.map(\.id) }
    var near: CLLocationCoordinate2D { .init(latitude: sitting.lat, longitude: sitting.lng) }
}

@MainActor
final class PastFinds: ObservableObject {
    static let shared = PastFinds()
    /// The one switch for photos from the past: false takes them off every screen.
    nonisolated static var on: Bool { Switches.pastPlaces.isOn }

    /// Waiting for an answer: ones with a name to offer first, then the newest.
    @Published private(set) var finds: [PastFind] = []
    /// Photos being read now, and how many of them are done.
    @Published private(set) var reading: (done: Int, of: Int)?
    /// Sittings read and still to be looked up on the map.
    @Published private(set) var waiting: [Sitting] = []
    @Published private(set) var looking = false
    /// Apple Maps didn't answer. The rest is looked up the next time.
    @Published private(set) var stalled = false
    /// What was left out of the last photos picked, so it's never a silence.
    @Published private(set) var left = Left()

    struct Left: Equatable {
        /// No location or no time in the photo.
        var blind = 0
        /// Nowhere to eat or drink nearby, or where you are most days.
        var other = 0
        /// Already on your map that day.
        var logged = 0
        /// The photo couldn't be opened.
        var unread = 0
    }

    private var task: Task<Void, Never>?
    private struct Saved: Codable { var finds: [PastFind]; var waiting: [Sitting] }

    private init() {
        guard let d = try? Data(contentsOf: Self.index), let s = try? JSONDecoder().decode(Saved.self, from: d) else { return }
        finds = s.finds; waiting = s.waiting
        // Closed halfway through reading, or just after an answer: copies nothing points to any more.
        let used = Set((finds.flatMap(\.files) + waiting.flatMap { $0.photos.map(\.id) }).map { $0 + ".jpg" })
        for f in (try? FileManager.default.contentsOfDirectory(atPath: Self.folder.path)) ?? [] where f.hasSuffix(".jpg") && !used.contains(f) {
            try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(f))
        }
    }

    /// Which finds everyone gets. The one place this is decided.
    static func isFree(_ date: Date) -> Bool { FreeRules.pastIsFree(date) }

    // MARK: Files

    private static var folder: URL {
        var dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("PastFinds", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                     attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            // Copies of photos you already have: no need for iCloud to keep them twice.
            var v = URLResourceValues(); v.isExcludedFromBackup = true
            try? dir.setResourceValues(v)
        }
        return dir
    }
    private static var index: URL { folder.appendingPathComponent("finds.json") }
    nonisolated private static func file(_ id: String, in dir: URL) -> URL { dir.appendingPathComponent(id + ".jpg") }

    static func image(_ id: String) -> UIImage? { UIImage(contentsOfFile: file(id, in: folder).path) }
    /// Ready to draw, opened off the main thread: opening it while the screen slides up makes the slide stutter.
    static func ready(_ id: String) async -> UIImage? {
        let at = file(id, in: folder)
        return await Task.detached(priority: .userInitiated) { UIImage(contentsOfFile: at.path)?.preparingForDisplay() }.value
    }

    private func save() {
        guard let d = try? JSONEncoder().encode(Saved(finds: finds, waiting: waiting)) else { return }
        try? d.write(to: Self.index, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    private static func forget(_ ids: [String]) { for i in ids { try? FileManager.default.removeItem(at: file(i, in: folder)) } }

    /// Sign-out: these were the last person's photos.
    func wipe() {
        task?.cancel(); task = nil
        finds = []; waiting = []; last = nil; undone = nil; reading = nil; looking = false; stalled = false; left = Left()
        try? FileManager.default.removeItem(at: Self.folder)
    }

    // MARK: Reading what you picked

    func add(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty, reading == nil else { return }
        left = Left(); stalled = false
        reading = (0, items.count)
        let before = task
        before?.cancel()
        task = Task {
            await before?.value
            await read(items.map { i in { try? await i.loadTransferable(type: Data.self) } })
            await look()
        }
    }

    /// Carries on with what was still to be looked up when the app closed.
    func resume() {
        guard reading == nil, !looking, !waiting.isEmpty else { return }
        stalled = false
        let before = task
        task = Task { await before?.value; await look() }
    }

    private func read(_ items: [() async -> Data?]) async {
        var got: [PastPhoto] = [], gone = Left()
        let dir = Self.folder
        let have = Set(finds.flatMap(\.files) + waiting.flatMap { $0.photos.map(\.id) })
        // One at a time: thirty full photos at once is more memory than an iPhone gives an app.
        for (n, load) in items.enumerated() {
            guard !Task.isCancelled else { Self.forget(got.map(\.id).filter { !have.contains($0) }); return }
            reading = (n, items.count)
            guard let data = await load() else { gone.unread += 1; continue }
            let one = await Task.detached(priority: .userInitiated) { PhotoReader.read(data, into: dir) }.value
            switch one {
            case .photo(let p): if !have.contains(p.id), !got.contains(where: { $0.id == p.id }) { got.append(p) }
            case .blind: gone.blind += 1
            case .unreadable: gone.unread += 1
            }
        }
        guard !Task.isCancelled else { Self.forget(got.map(\.id).filter { !have.contains($0) }); return }
        let all = PastRules.sittings(got)
        // In a group where no photo knows where it was.
        let placed = Set(all.flatMap { $0.photos.map(\.id) })
        gone.blind += got.count - placed.count
        let meals = PastRules.worthAsking(all)
        gone.other = all.reduce(0) { $0 + $1.photos.count } - meals.reduce(0) { $0 + $1.photos.count }
        let new = meals.filter { s in
            let known = Self.onMap(s)
            if known { gone.logged += s.photos.count }
            return !known
        }
        let kept = Set(new.flatMap { $0.photos.map(\.id) })
        Self.forget(got.map(\.id).filter { !kept.contains($0) })
        waiting += new.sorted { $0.date > $1.date }
        left = gone
        reading = nil
        save()
    }

    /// There's a visit within a short walk, that day and at that time of day already.
    private static func onMap(_ s: Sitting) -> Bool {
        let hour = Calendar.current.component(.hour, from: s.date)
        return Store.shared.visits.contains { v in
            Calendar.current.isDate(v.visitDate, inSameDayAs: s.date)
                && (v.moment.isEmpty || v.moment == v.place.experience.moment(hour: hour))
                && PastRules.metres((v.place.lat, v.place.lng), (s.lat, s.lng)) <= PastRules.walk
        }
    }

    // MARK: Looking it up

    private enum Answer { case find(PastFind), nothing, later }

    private func look() async {
        guard !waiting.isEmpty, !Task.isCancelled else { return }
        looking = true
        defer { looking = false }
        var strikes = 0, asked = 0
        while let s = waiting.first, !Task.isCancelled {
            let start = Date.now
            let answer = await lookUp(s)
            // Signed out, or more photos picked, while Apple was answering.
            guard !Task.isCancelled, let i = waiting.firstIndex(where: { $0.id == s.id }) else { return }
            switch answer {
            case .later:
                strikes += 1
                guard strikes < 3 else { stalled = true; return }
                try? await Task.sleep(for: .seconds(15))
                continue
            case .nothing:
                waiting.remove(at: i)
                left.other += s.photos.count
                Self.forget(s.photos.map(\.id))
            case .find(let f):
                waiting.remove(at: i)
                // The one on screen stays where it is while the rest come in behind it.
                let first = finds.first
                let rest = (finds.dropFirst() + [f]).sorted { ($0.options.isEmpty ? 1 : 0, $1.date) < ($1.options.isEmpty ? 1 : 0, $0.date) }
                finds = (first.map { [$0] } ?? []) + rest
            }
            strikes = 0; asked += 1
            save()
            // Apple Maps allows about 50 searches a minute, and each of these is up to nine: the first few go straight through.
            if asked >= 4, !waiting.isEmpty { try? await Task.sleep(for: .seconds(max(0, 10 - Date.now.timeIntervalSince(start)))) }
        }
    }

    private func lookUp(_ s: Sitting) async -> Answer {
        let c = CLLocationCoordinate2D(latitude: s.lat, longitude: s.lng)
        var places: [Place] = []
        func add(_ p: Place) { if !places.contains(where: { $0.id == p.id }) { places.append(p) } }
        if !s.vague {
            let (items, whole) = await PlaceSearch.everything(around: c, radius: PastRules.around)
            // Half an answer looks like fewer places than there are, and fewer places looks like being sure.
            guard whole else { return .later }
            places = items.map { Place(item: $0) }
        }
        // The calendar and Google history know the name: add the place even when the map left it out.
        let booked = CalendarWatch.shared.unlogged.filter { abs($0.date.timeIntervalSince(s.date)) <= 4 * 3600 }.map(\.place).filter { near($0, s) }
        let past = RateQueue.shared.places.filter { p in
            (RateQueue.shared.stamps[p.id] ?? []).contains { Calendar.current.isDate($0.day, inSameDayAs: s.date) && abs($0.hour - Calendar.current.component(.hour, from: s.date)) <= 3 }
        }.filter { near($0, s) }
        (booked + past).forEach(add)
        // A name read in the photo that none of those has: search for it, close by.
        if !places.contains(where: { reads(s, $0) }) {
            let names = SpotFinder.names(in: s.lines.filter { $0.rangeOfCharacter(from: .decimalDigits) == nil }.prefix(6).joined(separator: "\n"))
            for n in names.prefix(3) {
                guard let items = await Self.named(n, around: c, within: s.vague ? PastRules.vagueReach : 300) else { return .later }
                items.map { Place(item: $0) }.filter { reads(s, $0) }.forEach(add)
            }
        }
        // Nothing to eat or drink there, and no name: dinner at home.
        if places.isEmpty, !s.vague { return .nothing }
        let all = places.map { p in
            var clues: Set<PastRules.Clue> = []
            if reads(s, p) { clues.insert(.read) }
            if booked.contains(where: { Self.same($0, p) }) { clues.insert(.booked) }
            if past.contains(where: { Self.same($0, p) }) { clues.insert(.history) }
            return PastRules.Candidate(id: p.id, metres: PastRules.metres((p.lat, p.lng), (s.lat, s.lng)), clues: clues)
        }
        let offered = PastRules.offer(all, vague: s.vague).compactMap { c in
            places.first { $0.id == c.id }.map { PastFind.Option(place: $0, clues: c.clues) }
        }
        return .find(PastFind(sitting: s, options: offered))
    }

    private func near(_ p: Place, _ s: Sitting) -> Bool {
        PastRules.metres((p.lat, p.lng), (s.lat, s.lng)) <= (s.vague ? PastRules.vagueReach : 300)
    }
    private func reads(_ s: Sitting, _ p: Place) -> Bool { NameMatch.reads(s.lines, p.name, area: [p.city, p.area]) }
    private static func same(_ a: Place, _ b: Place) -> Bool {
        a.id == b.id || (NameMatch.same(a.name, b.name, area: [b.city, b.area]) && PastRules.metres((a.lat, a.lng), (b.lat, b.lng)) <= 150)
    }

    /// Food and drink places by that name close by. Nil when Apple didn't answer.
    private static func named(_ name: String, around c: CLLocationCoordinate2D, within metres: Double) async -> [MKMapItem]? {
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = name
        r.resultTypes = .pointOfInterest
        r.pointOfInterestFilter = PlaceSearch.foodFilter
        r.region = MKCoordinateRegion(center: c, latitudinalMeters: metres * 2, longitudinalMeters: metres * 2)
        let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
        do {
            return try await MKLocalSearch(request: r).start().mapItems.filter { ($0.placemark.location?.distance(from: here) ?? .infinity) <= metres }
        } catch let e as MKError where e.code == .placemarkNotFound { return [] } catch { return nil }
    }

    // MARK: Your answer

    /// Not a meal out, or not one to keep.
    func drop(_ f: PastFind) {
        finds.removeAll { $0.id == f.id }
        // The newest answer can be taken back for a few seconds, so its photos go when the next one does.
        if let l = last { let used = Set(finds.flatMap(\.files) + waiting.flatMap { $0.photos.map(\.id) }); Self.forget(l.files.filter { !used.contains($0) }) }
        last = f; undone = nil
        save()
    }
    private var last: PastFind?
    private var undone: AnyCancellable?

    /// Undo took the visit away: the question comes back.
    private func watch(_ id: String, _ f: PastFind, _ p: Place, _ days: [ImportStamp], in store: Store) {
        let until = Date.now.addingTimeInterval(8)
        undone = store.$visits.dropFirst().sink { [weak self] visits in
            guard !visits.contains(where: { $0.id == id }) else { return }
            Task { @MainActor in
                guard let self, self.last?.id == f.id, Date.now < until else { return }
                self.last = nil; self.undone = nil
                withAnimation(Weight.settle) { self.finds.insert(f, at: 0) }
                if !days.isEmpty { RateQueue.shared.add(p, days: days) }
                self.save()
            }
        }
    }

    /// How it was: one visit, on the day the photos were taken.
    func log(_ f: PastFind, _ p: Place, _ r: Rating, photos: Bool, in store: Store) {
        let kept = photos ? f.files.prefix(10).compactMap { Self.image($0).flatMap(Photos.save) } : []
        let hour = Calendar.current.component(.hour, from: f.date), moment = p.experience.moment(hour: hour)
        // Two lots of photos from one long dinner, or a night you'd logged: still one visit, with what you said last.
        var v = store.visits.first { $0.place.id == p.id && Calendar.current.isDate($0.visitDate, inSameDayAs: f.date) && ($0.moment.isEmpty || $0.moment == moment) }
            ?? Visit(id: UUID().uuidString.lowercased(), place: p, visitDate: f.date, moment: moment, rating: r, vibes: [], answers: [:], note: "", with: [])
        v.rating = r
        v.photoFiles += kept.prefix(max(0, 10 - v.photoFiles.count))
        let days = (RateQueue.shared.stamps[p.id] ?? []).filter { Calendar.current.isDate($0.day, inSameDayAs: f.date) }
        store.undoable(String(localized: "\(p.name) logged: \(r.word)")) { _ = store.log(v, rankPosition: nil) }
        // The same day from Google history or Swarm: said once is enough.
        RateQueue.shared.answered(p, on: f.date)
        CalendarWatch.shared.sweep(store: store)
        drop(f)
        watch(v.id, f, p, days, in: store)
    }

    /// You know where, not yet how: it waits with the other spots to rate, on its own day.
    func later(_ f: PastFind, _ p: Place) {
        RateQueue.shared.add(p, days: [ImportStamp(day: Calendar.current.startOfDay(for: f.date), hour: Calendar.current.component(.hour, from: f.date))])
        drop(f)
    }

    #if DEBUG
    /// scripts/past-check.sh, on a Mac: -demo -import -pastFolder <folder> reads a folder of real photos exactly as picked ones
    /// are, and writes chili-check.html beside them, to mark right or wrong. No account, so nothing goes to Chili's server.
    func check(folder: URL) async {
        wipe()
        let types: Set<String> = ["heic", "heif", "jpg", "jpeg", "png"]
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { types.contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        reading = (0, files.count); PhotoReader.said = []
        await read(files.map { f in { try? Data(contentsOf: f) } })
        while !waiting.isEmpty { await look(); if stalled { stalled = false; try? await Task.sleep(for: .seconds(30)) } }
        func safe(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;") }
        let cards = finds.enumerated().map { n, f -> String in
            let shots = f.files.prefix(4).compactMap { Self.image($0)?.preparingThumbnail(of: CGSize(width: 480, height: 480))?.jpegData(compressionQuality: 0.7)?.base64EncodedString() }
                .map { "<img src='data:image/jpeg;base64,\($0)'>" }.joined()
            let named = f.options.first.map { !$0.clues.isEmpty } ?? false
            let kind = named ? "named" : f.options.isEmpty ? "blank" : "asked"
            let list = f.options.map { "<li>\(safe($0.place.name)) <small>\(safe($0.place.area)) \($0.clues.map(\.rawValue).sorted().joined(separator: ", "))</small></li>" }.joined()
            let marks = kind == "blank" ? "" : ["right": named ? "The first one is right" : "It's in this list", "wrong": named ? "The first one is wrong" : "It's not in this list"].sorted { $0.key < $1.key }
                .map { "<label><input type=radio name=q\(n) value=\($0.key) data-k=\(kind)> \($0.value)</label>" }.joined()
            return "<section><div>\(shots)</div><p>\(safe(PastPhotosView.when(f.date)))</p>\(list.isEmpty ? "<p><b>Too many places, or too vague: Chili asks you to find it.</b></p>" : "<ul>\(list)</ul>")\(marks)</section>"
        }.joined()
        let blank = finds.count { $0.options.isEmpty }
        let page = """
        <!doctype html><meta charset=utf-8><title>Was Chili right?</title><style>body{font:17px -apple-system;max-width:720px;margin:32px auto;padding:0 16px 120px}section{border-top:1px solid #ccc;padding:20px 0}img{height:200px;border-radius:12px;margin-right:8px}label{display:block;padding:8px 0}footer{position:fixed;bottom:0;left:0;right:0;background:#8E0F1E;color:#fff;padding:16px;text-align:center}</style>
        <h1>Was Chili right?</h1><p>\(files.count) photos. Left out: \(left.blind) with no place or time, \(left.other) with nowhere to eat or drink nearby, \(left.unread) that wouldn't open.</p><details><summary>The words in them</summary><ol>\(PhotoReader.said.map { "<li>\(safe($0))</li>" }.joined())</ol></details>\(cards)<footer id=f></footer>
        <script>const g=(k,v)=>document.querySelectorAll(`input[data-k=${k}][value=${v}]:checked`).length;function s(){f.textContent=`Named: ${g('named','right')} right, ${g('named','wrong')} wrong. Asked: ${g('asked','right')} in the list, ${g('asked','wrong')} not. Left to you: \(blank).`}document.onchange=s;s()</script>
        """
        try? page.write(to: folder.appendingPathComponent("chili-check.html"), atomically: true, encoding: .utf8)
    }

    /// Screenshots and tests: -import -pastDemo opens three made-up nights, one with its name in the photo, one with three
    /// places around, one with too many.
    func seedDemo(_ places: [Place]) {
        guard places.count >= 5 else { return }
        wipe()
        let cal = Calendar.current
        func night(_ n: Int, _ hour: Int, _ art: String, _ p: Place, _ options: [PastFind.Option]) -> PastFind? {
            guard let img = UIImage(named: art), let d = img.jpegData(compressionQuality: 0.9),
                  let day = cal.date(byAdding: .day, value: -n, to: .now), let at = cal.date(bySettingHour: hour, minute: 14, second: 0, of: day) else { return nil }
            let id = "demo-\(n)"
            try? d.write(to: Self.file(id, in: Self.folder))
            return PastFind(sitting: Sitting(photos: [PastPhoto(id: id, date: at, lat: p.lat, lng: p.lng, accuracy: 10)], lat: p.lat, lng: p.lng, vague: false), options: options)
        }
        finds = [night(40, 20, "News-ramen", places[0], [.init(place: places[0], clues: [.read, .booked])]),
                 night(75, 13, "News-pizza", places[1], [.init(place: places[1]), .init(place: places[2]), .init(place: places[3])]),
                 night(120, 21, "News-plates", places[4], [])].compactMap(\.self)
        save()
    }
    #endif
}

#if DEBUG
/// Tests: -stallLog <file> writes down every time the app's main thread is stuck for over three seconds and what it was doing, so
/// a test that times out can say whether the app was frozen or the Mac was slow.
enum StallLog {
    nonisolated(unsafe) fileprivate static var out: Int32 = -1

    @MainActor static func start() {
        guard Launch.once("-stallLog"), let path = Launch.value("-stallLog") else { return }
        out = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        guard out >= 0 else { return }
        let main = pthread_self()
        // Runs on the stuck thread itself: where it is, function by function.
        signal(SIGUSR2) { _ in
            var frames = [UnsafeMutableRawPointer?](repeating: nil, count: 80)
            let n = backtrace(&frames, 80)
            backtrace_symbols_fd(&frames, n, StallLog.out)
        }
        Thread.detachNewThread {
            func note(_ s: String) { _ = s.withCString { write(out, $0, strlen($0)) } }
            while true {
                let turn = DispatchSemaphore(value: 0), asked = Date.now
                DispatchQueue.main.async { turn.signal() }
                var looks = 0
                while turn.wait(timeout: .now() + 3) == .timedOut {
                    looks += 1
                    if looks <= 3 { note("STUCK at \(asked.formatted(date: .omitted, time: .standard))\n"); pthread_kill(main, SIGUSR2); Thread.sleep(forTimeInterval: 0.5) }
                }
                if looks > 0 { note("FREE after \(Int(Date.now.timeIntervalSince(asked)))s\n") }
                Thread.sleep(forTimeInterval: 0.25)
            }
        }
    }
}
#endif

/// One photo: when, where and the words in it. All on the phone.
enum PhotoReader {
    enum Result { case photo(PastPhoto), blind, unreadable }

    static func read(_ data: Data, into dir: URL) -> Result {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else { return .unreadable }
        guard let date = taken(props) else { return .blind }
        let small: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1600,
                                      kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, small as CFDictionary) else { return .unreadable }
        // The same photo picked again is the same photo.
        var p = PastPhoto(id: "\(Int(date.timeIntervalSince1970))-\(data.count)", date: date)
        if let at = place(props) { p.lat = at.lat; p.lng = at.lng; p.accuracy = at.accuracy }
        p.lines = look(cg)
        guard let jpg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.82),
              (try? jpg.write(to: dir.appendingPathComponent(p.id + ".jpg"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil else { return .unreadable }
        return .photo(p)
    }

    /// The clock on the wall where it was taken: dinner at eight in Tokyo is dinner at eight, wherever the phone is now.
    static func taken(_ props: [CFString: Any]) -> Date? {
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any], tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        guard let s = (exif?[kCGImagePropertyExifDateTimeOriginal] ?? tiff?[kCGImagePropertyTIFFDateTime]) as? String else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian); f.timeZone = .current
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        // A camera whose clock was never set says 1980, or a day that hasn't come.
        guard let d = f.date(from: s), d.timeIntervalSince1970 > 1_000_000_000, d < .now.addingTimeInterval(86_400) else { return nil }
        return min(d, .now)
    }

    static func place(_ props: [CFString: Any]) -> (lat: Double, lng: Double, accuracy: Double?)? {
        guard let g = props[kCGImagePropertyGPSDictionary] as? [CFString: Any],
              var lat = g[kCGImagePropertyGPSLatitude] as? Double, var lng = g[kCGImagePropertyGPSLongitude] as? Double else { return nil }
        if (g[kCGImagePropertyGPSLatitudeRef] as? String) == "S" { lat = -lat }
        if (g[kCGImagePropertyGPSLongitudeRef] as? String) == "W" { lng = -lng }
        guard abs(lat) <= 90, abs(lng) <= 180, lat != 0 || lng != 0 else { return nil }
        return (lat, lng, g[kCGImagePropertyGPSHPositioningError] as? Double)
    }

    private static func look(_ cg: CGImage) -> [String] {
        let words = VNRecognizeTextRequest()
        words.recognitionLevel = .accurate
        words.automaticallyDetectsLanguage = true
        // Names aren't dictionary words: correcting them turns "Koyo" into "Kayo".
        words.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: cg)
        try? handler.perform([words])
        let lines = (words.results ?? []).sorted { $0.boundingBox.height > $1.boundingBox.height }
            .compactMap { $0.topCandidates(1).first }.filter { $0.confidence >= 0.4 }.map(\.string)
        #if DEBUG
        said.append(lines.isEmpty ? "No words" : lines.prefix(8).joined(separator: " / "))
        #endif
        return Array(lines.prefix(60))
    }

    #if DEBUG
    /// What the phone made of each photo, for the check's page. Read one at a time.
    nonisolated(unsafe) static var said: [String] = []
    #endif
}
#endif
