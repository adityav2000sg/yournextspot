import SwiftUI
import AVFoundation
import PhotosUI
import CoreImage
import UniformTypeIdentifiers

// MARK: - Short clips on a visit: stored on this phone like photos, backed up to the account.

enum Videos {
    /// Three clips a visit, a minute each at most.
    static let perVisit = 3
    static let maxSeconds: Double = 60
    /// The account takes up to 60 MB a clip.
    static let maxBytes = 60 * 1024 * 1024

    private static var root: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Videos", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                     attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        }
        return dir
    }

    static func url(_ name: String) -> URL { root.appendingPathComponent(name) }
    static func data(_ name: String) -> Data? { try? Data(contentsOf: url(name), options: .mappedIfSafe) }
    static func size(_ name: String) -> Int { (try? FileManager.default.attributesOfItem(atPath: url(name).path)[.size] as? Int) ?? 0 }

    /// A new, empty place to write a clip, and its file name.
    static func newFile() -> (name: String, url: URL) {
        let name = UUID().uuidString + ".mp4"
        return (name, url(name))
    }

    /// Stores a clip coming back from the account and returns its file name.
    static func write(_ data: Data) -> String? {
        let (name, dest) = newFile()
        do { try data.write(to: dest, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]); return name } catch { return nil }
    }

    /// Removes the files here and from the account backup.
    @MainActor
    static func delete(_ names: [String]) {
        guard !names.isEmpty else { return }
        names.forEach { try? FileManager.default.removeItem(at: url($0)) }
        PhotoSync.shared.forget(names)
    }
    /// Clips written for a log that was then cancelled: never synced, so only the files go.
    static func discard(_ names: [String]) { names.forEach { try? FileManager.default.removeItem(at: url($0)) } }
    static func deleteAll() { try? FileManager.default.removeItem(at: root) }

    static func isVideo(_ item: PhotosPickerItem) -> Bool {
        item.supportedContentTypes.contains { $0.conforms(to: .movie) || $0.conforms(to: .video) }
    }
}

/// A picked clip, copied out of the library as a file.
private struct PickedMovie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { m in SentTransferredFile(m.url) } importing: { received in
            let dest = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + (received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension))
            try FileManager.default.copyItem(at: received.file, to: dest)
            return PickedMovie(url: dest)
        }
    }
}

enum VideoPrep {
    /// Brings a picked clip in: the first minute, at most 1280 px on the long side, HEVC in an MP4.
    /// Returns the saved file's name, or nil if it couldn't be read.
    static func importClip(_ item: PhotosPickerItem) async -> String? {
        guard let picked = try? await item.loadTransferable(type: PickedMovie.self) else { return nil }
        defer { try? FileManager.default.removeItem(at: picked.url) }
        return await compress(picked.url)
    }

    static func compress(_ source: URL) async -> String? {
        let asset = AVURLAsset(url: source)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let natural = try? await track.load(.naturalSize),
              let transform = try? await track.load(.preferredTransform),
              let duration = try? await asset.load(.duration) else { return nil }
        let shown = natural.applying(transform)
        let w = abs(shown.width), h = abs(shown.height)
        guard w > 0, h > 0 else { return nil }
        let scale = min(1, 1280 / max(w, h))
        // Even sizes: encoders round odd ones and leave a green line.
        let render = CGSize(width: (w * scale / 2).rounded() * 2, height: (h * scale / 2).rounded() * 2)

        // HEVC where the phone can (every phone iOS 18 runs on can); H.264 otherwise.
        let presets = AVAssetExportSession.allExportPresets()
        let preset = presets.contains(AVAssetExportPresetHEVC1920x1080) ? AVAssetExportPresetHEVC1920x1080 : AVAssetExportPreset1280x720
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { return nil }

        // Scale down in the composition: the preset picks the codec, this picks the size.
        let composition: AVVideoComposition
        do {
            composition = try await AVMutableVideoComposition.videoComposition(with: asset) { request in
                let img = request.sourceImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                request.finish(with: img, context: nil)
            }
        } catch { return nil }
        let mutable = composition.mutableCopy() as! AVMutableVideoComposition
        mutable.renderSize = render
        session.videoComposition = mutable
        session.shouldOptimizeForNetworkUse = true
        // Where and when it was filmed stays on this phone: without these the camera's own notes go along in the new file.
        session.metadata = []
        session.metadataItemFilter = .forSharing()
        session.fileLengthLimit = Int64(Videos.maxBytes - 1_000_000)
        if duration.seconds > Videos.maxSeconds {
            session.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: Videos.maxSeconds, preferredTimescale: 600))
        }
        let (name, dest) = Videos.newFile()
        do {
            try await session.export(to: dest, as: .mp4)
        } catch {
            try? FileManager.default.removeItem(at: dest)
            return nil
        }
        try? (dest as NSURL).setResourceValue(URLFileProtection.completeUntilFirstUserAuthentication, forKey: .fileProtectionKey)
        return name
    }

    /// A clip's first frame, for thumbnails.
    static func poster(_ url: URL, maxSide: CGFloat = 640) async -> UIImage? {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: maxSide, height: maxSide)
        guard let cg = try? await gen.image(at: CMTime(seconds: 0.1, preferredTimescale: 600)).image else { return nil }
        return UIImage(cgImage: cg)
    }

    static func duration(_ url: URL) async -> String? {
        guard let d = try? await AVURLAsset(url: url).load(.duration), d.seconds.isFinite else { return nil }
        let s = Int(d.seconds.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// A clip's first frame with a play mark and its length: the log sheet's strip.
struct VideoThumb: View {
    let name: String
    @State private var image: UIImage?
    @State private var length: String?
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let image { Image(uiImage: image).resizable().scaledToFill() }
                else { Rectangle().fill(Ember.ink.opacity(0.08)) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            PlayMark(size: 38).frame(maxWidth: .infinity, maxHeight: .infinity)
            if let length {
                Text(length).font(.system(.footnote, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.black.opacity(0.45), in: Capsule())
                    .padding(8)
            }
        }
        .task(id: name) {
            let u = Videos.url(name)
            image = await VideoPrep.poster(u)
            length = await VideoPrep.duration(u)
        }
        .accessibilityElement()
        .accessibilityLabel(length.map { String(localized: "Video, \($0)") } ?? String(localized: "Video"))
    }
}
