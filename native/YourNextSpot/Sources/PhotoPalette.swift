import UIKit

/// Up to three deep colours from a photo, for share-card backgrounds: worked out on the phone from a 64 × 64
/// copy. Near-black, near-white and grey are skipped; each colour is darkened (same hue) until white text on it
/// reads at 4.5 : 1 or better, so they come out rich like the burgundy, never pastel.
enum PhotoPalette {
    static func colors(from image: UIImage, max count: Int = 3) -> [UIColor] {
        let side = 64
        var px = [UInt8](repeating: 0, count: side * side * 4)
        guard let cg = image.cgImage,
              let ctx = CGContext(data: &px, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))

        // Hue buckets of 15°, weighted by how colourful each pixel is.
        let buckets = 24
        var weight = [Double](repeating: 0, count: buckets)
        var sum = [(r: Double, g: Double, b: Double)](repeating: (0, 0, 0), count: buckets)
        for i in stride(from: 0, to: px.count, by: 4) {
            let r = Double(px[i]) / 255, g = Double(px[i + 1]) / 255, b = Double(px[i + 2]) / 255
            let mx = Swift.max(r, g, b), mn = Swift.min(r, g, b)
            let s = mx == 0 ? 0 : (mx - mn) / mx
            guard mx > 0.15, !(mn > 0.9), s > 0.22 else { continue }     // not black, not white, not grey
            let h = hue(r, g, b, mx, mn)
            let k = Int(h / 360 * Double(buckets)) % buckets
            let w = s * mx
            weight[k] += w
            sum[k].r += r * w; sum[k].g += g * w; sum[k].b += b * w
        }
        let total = weight.reduce(0, +)
        guard total > 0 else { return [] }
        var picked: [Int] = []
        for k in weight.indices.sorted(by: { weight[$0] > weight[$1] }) where weight[k] > total * 0.04 {
            // Distinct: at least 45° of hue from the ones already picked.
            if picked.allSatisfy({ d in let x = abs(d - k) % buckets; return Swift.min(x, buckets - x) >= 3 }) { picked.append(k) }
            if picked.count == count { break }
        }
        return picked.map { k in
            readable(UIColor(red: sum[k].r / weight[k], green: sum[k].g / weight[k], blue: sum[k].b / weight[k], alpha: 1))   // design-ok: read out of the photo
        }
    }

    private static func hue(_ r: Double, _ g: Double, _ b: Double, _ mx: Double, _ mn: Double) -> Double {
        let d = mx - mn
        guard d > 0 else { return 0 }
        var h: Double
        if mx == r { h = (g - b) / d } else if mx == g { h = (b - r) / d + 2 } else { h = (r - g) / d + 4 }
        h *= 60
        return h < 0 ? h + 360 : h
    }

    /// Same hue, rich and deep: darken until white on it is at least 4.5 : 1.
    static func readable(_ c: UIColor) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        s = Swift.max(s, 0.6)
        b = Swift.min(b, 0.75)
        var out = UIColor(hue: h, saturation: s, brightness: b, alpha: 1)
        while luminance(out) > 0.183, b > 0.1 {   // (1 + 0.05) / (L + 0.05) ≥ 4.5
            b -= 0.03
            out = UIColor(hue: h, saturation: s, brightness: b, alpha: 1)
        }
        return out
    }

    static func luminance(_ c: UIColor) -> Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        func lin(_ v: CGFloat) -> Double { let v = Double(v); return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }
}
