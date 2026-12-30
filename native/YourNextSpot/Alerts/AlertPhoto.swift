import Foundation
import ImageIO
import UniformTypeIdentifiers
import UserNotifications

/// A friend's photo on an alert about their visit. Nil whenever it's slow, gone or odd, and the alert goes out as
/// words.
enum AlertPhoto {
    /// An alert waits this long for its picture, no longer.
    static let patience: TimeInterval = 6
    private static let maxBytes = 4 * 1024 * 1024
    private static let longestSide = 1000

    static func attachment(_ link: URL) async -> UNNotificationAttachment? {
        guard link.scheme == "https" else { return nil }
        // Ephemeral: neither the link nor the photo stays in a cache.
        let set = URLSessionConfiguration.ephemeral
        set.timeoutIntervalForRequest = patience
        set.timeoutIntervalForResource = patience
        let session = URLSession(configuration: set)
        defer { session.finishTasksAndInvalidate() }
        guard let (file, answer) = try? await session.download(from: link) else { return nil }
        defer { try? FileManager.default.removeItem(at: file) }
        guard (answer as? HTTPURLResponse)?.statusCode == 200,
              let bytes = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, bytes <= maxBytes,
              let small = shrunk(file) else { return nil }
        // iOS moves the file away once it's attached.
        guard let photo = try? UNNotificationAttachment(identifier: "photo", url: small) else {
            try? FileManager.default.removeItem(at: small)
            return nil
        }
        return photo
    }

    /// A small copy, read straight from the file: an extension has very little memory. Where and when it was taken stays behind.
    private static func shrunk(_ file: URL) -> URL? {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        guard let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: longestSide,
              ] as CFDictionary),
              let written = CGImageDestinationCreateWithURL(out as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(written, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(written) ? out : nil
    }
}
