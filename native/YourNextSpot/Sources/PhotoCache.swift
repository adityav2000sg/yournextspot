import UIKit
import ImageIO

/// Your own visit photos, decoded once at the size a screen needs and kept in memory, so a view body never
/// reads and decodes a 2048px JPEG from disk on every render.
enum PhotoCache {
    private static let memory: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 80 * 1024 * 1024
        return c
    }()

    /// A small copy for cards and thumbnails.
    static func thumb(_ name: String) -> UIImage? { image(name, maxSide: 640) }
    /// A big copy for heroes and the full-screen viewer.
    static func large(_ name: String) -> UIImage? { image(name, maxSide: 1600) }

    static func image(_ name: String, maxSide: Int) -> UIImage? {
        let key = "\(name)@\(maxSide)" as NSString
        if let hit = memory.object(forKey: key) { return hit }
        guard let data = Photos.data(name), let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: maxSide, kCGImageSourceShouldCacheImmediately: true]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let img = UIImage(cgImage: cg)
        memory.setObject(img, forKey: key, cost: cg.bytesPerRow * cg.height)
        return img
    }
}
