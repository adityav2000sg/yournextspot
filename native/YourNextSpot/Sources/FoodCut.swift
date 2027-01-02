import CoreGraphics
import CoreImage
import Vision

// MARK: - The food, cut out of a photo
//
// The finished card and the share card stand the verdict's word behind what's in the picture. The iPhone does the cutting
// (Vision, on the phone, free). It can't always: several plates, a dark room, a wide shot of the room. So the word goes
// behind only where it still reads, and everywhere else it stands on the photo, in the same place and size. Nobody sees a
// half-cut picture. scripts/food-cut-test.sh tries it on ordinary photos.

struct FoodCut: @unchecked Sendable {
    /// The picture with everything but the subject gone, the same size as the one it came from.
    let picture: CGImage
    /// How solid the subject is, row by row from the top, in a small copy: 0 to 1.
    let grid: [Float], columns: Int, rows: Int

    /// Off the main thread.
    static func of(_ image: CGImage) async -> FoodCut? { await Task.detached(priority: .userInitiated) { make(image) }.value }

    /// Nil when there's nothing clear to cut out.
    static func make(_ image: CGImage) -> FoodCut? {
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: image)
        guard (try? handler.perform([request])) != nil, let found = request.results?.first, !found.allInstances.isEmpty,
              let buffer = try? found.generateScaledMaskForImage(forInstances: found.allInstances, from: handler) else { return nil }
        let mask = CIImage(cvPixelBuffer: buffer), context = CIContext()
        let columns = 120, rows = max(1, Int((120 * CGFloat(image.height) / CGFloat(image.width)).rounded()))
        // A small copy to measure in.
        let small = mask.transformed(by: CGAffineTransform(scaleX: CGFloat(columns) / mask.extent.width, y: CGFloat(rows) / mask.extent.height))
        var grid = [Float](repeating: 0, count: columns * rows)
        grid.withUnsafeMutableBytes { p in
            context.render(small, toBitmap: p.baseAddress!, rowBytes: columns * 4, bounds: CGRect(x: 0, y: 0, width: columns, height: rows), format: .Rf, colorSpace: nil)
        }
        guard clean(grid) else { return nil }
        let source = CIImage(cgImage: image)
        let cut = source.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: CIImage.empty(), kCIInputMaskImageKey: mask])
        guard let out = context.createCGImage(cut, from: source.extent) else { return nil }
        return FoodCut(picture: out, grid: grid, columns: columns, rows: rows)
    }

    /// Big enough to be the subject, small enough to leave a background, and with an edge: a cut that's half see-through
    /// over much of itself is a guess.
    static func clean(_ grid: [Float]) -> Bool {
        let n = Float(grid.count), solid = Float(grid.filter { $0 > 0.9 }.count) / n, unsure = Float(grid.filter { $0 > 0.15 && $0 <= 0.9 }.count) / n
        return solid > 0.03 && solid < 0.7 && unsure < solid * 0.35
    }

    /// Where the word goes.
    struct Spot: Equatable {
        /// The top of its capitals, in the view.
        var y: CGFloat
        /// The food stands in front of it. Otherwise the word is on top of the photo.
        var behind: Bool
    }

    /// The lowest place where the food stands in front of a little of the word and every letter still reads.
    /// - Parameters:
    ///   - view: what the photo fills, cut off evenly where it's too wide or too tall.
    ///   - word: the size of its capitals, in the middle of the view. `letters`: how many.
    ///   - band: the highest and lowest its top may be.
    func spot(in view: CGSize, word: CGSize, letters: Int, band: ClosedRange<CGFloat>) -> Spot {
        let scale = max(view.width / CGFloat(columns), view.height / CGFloat(rows))
        let dx = (view.width - CGFloat(columns) * scale) / 2, dy = (view.height - CGFloat(rows) * scale) / 2
        func covered(_ r: CGRect) -> CGFloat {
            var sum: Float = 0, n = 0
            for i in 0..<6 { for j in 0..<10 {
                let c = Int((r.minX + r.width * (CGFloat(i) + 0.5) / 6 - dx) / scale), w = Int((r.minY + r.height * (CGFloat(j) + 0.5) / 10 - dy) / scale)
                n += 1
                if c >= 0, c < columns, w >= 0, w < rows { sum += grid[w * columns + c] }
            } }
            return CGFloat(sum) / CGFloat(n)
        }
        let step = word.width / CGFloat(max(1, letters)), left = (view.width - word.width) / 2
        var y = band.upperBound
        while y >= band.lowerBound {
            let each = (0..<max(1, letters)).map { covered(CGRect(x: left + step * CGFloat($0), y: y, width: step, height: word.height)) }
            let all = each.reduce(0, +) / CGFloat(each.count)
            if all >= 0.04, all <= 0.2, each.allSatisfy({ $0 <= 0.42 }) { return Spot(y: y, behind: true) }
            y -= 2
        }
        return Spot(y: band.lowerBound, behind: false)
    }
}
