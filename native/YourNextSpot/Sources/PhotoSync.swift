import Foundation

/// Backs visit photos up to the account (Cloudflare R2 via our server) and brings them back on a new phone.
/// Local files stay the source of truth for display; this only mirrors them.
/// - Upload: any photo file on a visit that has no cloud id yet.
/// - Delete: cloud ids queued when a photo file is removed.
/// - Download: cloud photos this phone doesn't have yet (new phone, reinstall).
@MainActor
final class PhotoSync {
    static let shared = PhotoSync()

    private struct State: Codable {
        var cloudID: [String: String] = [:]   // local file name → cloud photo id
        var deletes: [String] = []            // cloud ids to remove
        var leaving: [String]?                // local files taken off a visit, until Undo has passed
    }
    private var state: State
    private var running = false
    private var again = false
    /// The server answers 503 until the storage keys are set; stay quiet until then.
    private var switchedOff = false

    private static var file: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("photo-cloud.json")
    }

    private init() {
        state = State()
        load()
    }

    /// Written before, but the phone hasn't been unlocked since it restarted: starting afresh would send every photo again.
    private var unread = false
    private func load() {
        let data = try? Data(contentsOf: Self.file)
        unread = data == nil && FileManager.default.fileExists(atPath: Self.file.path)
        if let data, let s = try? JSONDecoder().decode(State.self, from: data) { state = s }
    }

    /// A backed-up photo's id on the account, and back again. Nil until it's up there.
    func id(_ file: String) -> String? { state.cloudID[file] }
    func file(_ id: String) -> String? { state.cloudID.first { $0.value == id }?.key }

    /// A photo or clip on a visit that hasn't gone up yet. One too big to go up doesn't count.
    var unsent: Bool {
        Store.shared.visits.contains { v in
            v.photoFiles.contains { state.cloudID[$0] == nil && Photos.has($0) }
                || v.videoFiles.contains { state.cloudID[$0] == nil && (1...Videos.maxBytes).contains(Videos.size($0)) }
        }
    }

    private func persist() {
        guard !unread else { return }
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: Self.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    /// After account deletion: the server has already removed everything.
    func reset() {
        state = State(); unread = false
        try? FileManager.default.removeItem(at: Self.file)
    }

    /// Taken off a visit by a change that can be undone, or by the Undo itself. The files go once Undo has passed, and
    /// only if no visit shows them again. Written down, so closing Chili meanwhile neither keeps them nor brings them back.
    func leave(_ files: [String]) {
        guard !files.isEmpty else { return }
        state.leaving = (state.leaving ?? []) + files
        persist()
        settling?.cancel()
        settling = Task { @MainActor [weak self] in
            repeat { try? await Task.sleep(for: .seconds(8)) } while !Task.isCancelled && Store.shared.undoOffer != nil
            guard let self, !Task.isCancelled else { return }
            self.settling = nil
            self.settle()
            await self.run()
        }
    }
    private var settling: Task<Void, Never>?
    private func settle() {
        guard settling == nil, !Store.shared.loadBlocked, let files = state.leaving, !files.isEmpty else { return }
        state.leaving = nil
        let shown = Set(Store.shared.visits.flatMap { $0.photoFiles + $0.videoFiles })
        let gone = files.filter { !shown.contains($0) }
        Photos.delete(gone.filter { !$0.hasSuffix(".mp4") })
        Videos.delete(gone.filter { $0.hasSuffix(".mp4") })
        persist()
    }

    /// Called when photo files are removed locally (edited out, or the visit deleted).
    func forget(_ files: [String]) {
        let ids = files.compactMap { state.cloudID.removeValue(forKey: $0) }
        guard !ids.isEmpty else { return }
        state.deletes.append(contentsOf: ids)
        persist()
    }

    /// Push new photos and pending deletes; with `download`, also fetch photos this phone is missing.
    func run(download: Bool = false) async {
        guard !AppConfig.demo, API.token != nil, !switchedOff || download else { return }
        guard !Store.shared.loadBlocked else { return }   // locked since a restart: no visits yet to compare with
        if unread { load(); if unread { return } }
        if running { again = true; return }
        running = true
        defer { running = false; persist() }
        switchedOff = false
        retryAt = nil
        settle()
        do {
            try await pushDeletes()
            try await pushUploads()
            if download { try await pullMissing() }
        } catch APIError.server(let m) where m.contains("switched on") {
            switchedOff = true
        } catch APIError.offline {
            // Longer each time, so a clip that can't get through on weak signal doesn't use up somebody's data.
            retryAt = .now.addingTimeInterval(retryWait)
            retryWait = min(retryWait * 2, 900)
            retryDownload = download
        } catch {}
        if retryAt == nil { retryWait = 30 }
        if again { again = false; running = false; await run() }
    }

    private var retryAt: Date?
    private var retryWait: TimeInterval = 30
    private var retryDownload = false
    /// A photo or clip that lost its connection on the way up goes again while Chili is open, not only at the next opening.
    func retryIfDue() async {
        guard let at = retryAt, at <= .now, !running else { return }
        await run(download: retryDownload)
    }

    private func pushDeletes() async throws {
        while let id = state.deletes.first {
            let status = try await API.send("DELETE", "/photos/\(id)")
            // Busy or down: try again next run. Anything else (done, already gone, refused) is finished with, so one
            // stuck delete can't hold up every backup after it.
            if status >= 500 || status == 429 || status == 408 { throw APIError.offline }
            state.deletes.removeFirst()
            persist()
        }
    }

    private func pushUploads() async throws {
        // A visit the server doesn't have yet can't take photos; they go up once it does.
        for visit in Store.shared.visits where !Store.shared.onItsWay(visit.id) {
            for (position, name) in visit.photoFiles.enumerated() where state.cloudID[name] == nil {
                guard let data = Photos.data(name) else { continue }
                let id: String
                do { id = try await upload(data, visit: visit.id, position: position) }
                catch APIError.server(let m) where !m.contains("switched on") { continue }   // this one refused: carry on with the rest
                // The file may have been removed while it was uploading.
                if Store.shared.visits.contains(where: { $0.photoFiles.contains(name) }) {
                    state.cloudID[name] = id
                } else {
                    state.deletes.append(id)
                }
                persist()
            }
            // Clips go up the same way, after the photos, as MP4.
            for (i, name) in visit.videoFiles.enumerated() where state.cloudID[name] == nil {
                guard Videos.size(name) <= Videos.maxBytes, let data = Videos.data(name) else { continue }
                let id: String
                do { id = try await upload(data, visit: visit.id, position: visit.photoFiles.count + i, contentType: "video/mp4") }
                catch APIError.server(let m) where !m.contains("switched on") { continue }
                if Store.shared.visits.contains(where: { $0.videoFiles.contains(name) }) {
                    state.cloudID[name] = id
                } else {
                    state.deletes.append(id)
                }
                persist()
            }
        }
    }

    private func upload(_ data: Data, visit: String, position: Int, contentType: String = "image/jpeg") async throws -> String {
        struct Body: Encodable { let contentType: String; let bytes: Int; let position: Int }
        struct Start: Decodable {
            struct Photo: Decodable { let id: String }
            struct Upload: Decodable { let url: URL; let headers: [String: String] }
            let photo: Photo; let upload: Upload
        }
        let start: Start = try await API.call("POST", "/visits/\(visit)/photos",
                                              body: Body(contentType: contentType, bytes: data.count, position: position))
        var req = URLRequest(url: start.upload.url, timeoutInterval: contentType.hasPrefix("video") ? 300 : 60)
        req.httpMethod = "PUT"
        start.upload.headers.forEach { req.setValue($0.value, forHTTPHeaderField: $0.key) }
        let (_, resp): (Data, URLResponse)
        do { (_, resp) = try await URLSession.shared.upload(for: req, from: data) } catch { throw APIError.offline }
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw APIError.offline }
        let _: API.Empty = try await API.call("POST", "/photos/\(start.photo.id)/done")
        return start.photo.id
    }

    private func pullMissing() async throws {
        struct R: Decodable { let photos: [Remote] }
        struct Remote: Decodable { let id: String; let clientKey: String; let position: Int; let url: URL; let kind: String?; let contentType: String? }
        let r: R = try await API.call("GET", "/photos")
        let known = Dictionary(state.cloudID.map { ($0.value, $0.key) }, uniquingKeysWith: { a, _ in a })
        let shown = Set(Store.shared.visits.flatMap { $0.photoFiles + $0.videoFiles })
        let visitIDs = Set(Store.shared.visits.map(\.id))
        var fetched: [String: [(Int, String)]] = [:], clips: [String: [(Int, String)]] = [:]
        for p in r.photos where visitIDs.contains(p.clientKey) && !state.deletes.contains(p.id) {
            let isVideo = p.kind == "video" || (p.contentType ?? "").hasPrefix("video")
            if let name = known[p.id] {
                if state.leaving?.contains(name) == true { continue }
                if shown.contains(name) { continue }
                // Still on this phone, but its visit lost track of it (videos did, on signing out and in again): put back.
                if isVideo ? Videos.size(name) > 0 : Photos.has(name) {
                    if isVideo { clips[p.clientKey, default: []].append((p.position, name)) } else { fetched[p.clientKey, default: []].append((p.position, name)) }
                    continue
                }
                state.cloudID[name] = nil
            }
            guard let (data, resp) = try? await URLSession.shared.data(from: p.url),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let name = isVideo ? Videos.write(data) : Photos.write(data) else { continue }
            state.cloudID[name] = p.id
            if isVideo { clips[p.clientKey, default: []].append((p.position, name)) }
            else { fetched[p.clientKey, default: []].append((p.position, name)) }
        }
        if !fetched.isEmpty { Store.shared.attachPhotos(fetched.mapValues { $0.sorted { $0.0 < $1.0 }.map(\.1) }) }
        if !clips.isEmpty { Store.shared.attachVideos(clips.mapValues { $0.sorted { $0.0 < $1.0 }.map(\.1) }) }
    }
}
