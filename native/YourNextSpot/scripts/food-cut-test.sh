#!/bin/bash
# Cuts the food out of ordinary photos the way the app does (FoodCut.swift) and draws the finished card's cover and the
# story with each, to look at. A real Mac only: GitHub's virtual ones may not run Apple's model.
# food-cut-test.sh <folder for the pictures> [photo file or address ...]
set -euo pipefail
cd "$(dirname "$0")/.."
out="$1"; shift; mkdir -p "$out"; t=$(mktemp -d)
cat > "$t/main.swift" <<'S'
import AppKit; import ImageIO
let out = CommandLine.arguments[1], font = CommandLine.arguments[2], words = ["Obsessed", "Would go back", "Solid", "Meh", "Never again"]
CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: font) as CFURL, .process, nil)
func load(_ a: String) -> (String, CGImage)? {
    let u = a.hasPrefix("http") ? URL(string: a)! : URL(fileURLWithPath: a)
    guard let d = try? Data(contentsOf: u), let s = CGImageSourceCreateWithData(d as CFData, nil),
          let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1600] as CFDictionary) else { return nil }
    return (u.deletingPathExtension().lastPathComponent, i)
}
func draw(_ photo: CGImage, _ cut: FoodCut?, _ word: String, _ size: CGSize, _ band: ClosedRange<CGFloat>, into ctx: CGContext, at x: CGFloat, height H: CGFloat) -> String {
    // The view's own space, from its top left.
    func flip(_ r: CGRect) -> CGRect { CGRect(x: x + r.minX, y: H - r.maxY, width: r.width, height: r.height) }
    let s = max(size.width / CGFloat(photo.width), size.height / CGFloat(photo.height)), w = CGFloat(photo.width) * s, h = CGFloat(photo.height) * s
    let place = flip(CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
    ctx.saveGState(); ctx.clip(to: flip(CGRect(origin: .zero, size: size))); ctx.interpolationQuality = .high
    ctx.draw(photo, in: place)
    let shade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [CGColor(gray: 0, alpha: 0.5), CGColor(gray: 0, alpha: 0.38), CGColor(gray: 0, alpha: 0)] as CFArray, locations: [0, 0.6, 1])!
    ctx.drawLinearGradient(shade, start: CGPoint(x: 0, y: H), end: CGPoint(x: 0, y: H - band.upperBound - 110), options: [])
    let probe = NSFont(name: "BricolageChili76-SemiBold", size: 100)!
    func line(_ f: NSFont) -> CTLine { CTLineCreateWithAttributedString(NSAttributedString(string: word, attributes: [.font: f, .kern: -0.035 * f.pointSize, .foregroundColor: NSColor(red: 1, green: 0.96, blue: 0.92, alpha: 1)])) }
    let points = min(size.width * 0.37, 100 * size.width * 0.94 / CTLineGetTypographicBounds(line(probe), nil, nil, nil)), f = NSFont(name: probe.fontName, size: points)!
    let l = line(f), lw = CTLineGetTypographicBounds(l, nil, nil, nil), box = CGSize(width: lw, height: f.capHeight)
    let spot = cut?.spot(in: size, word: box, letters: word.count, band: band) ?? .init(y: band.lowerBound, behind: false)
    ctx.textPosition = CGPoint(x: x + (size.width - lw) / 2, y: H - spot.y - f.capHeight); CTLineDraw(l, ctx)
    if spot.behind, let cut { ctx.draw(cut.picture, in: place) }
    ctx.restoreGState()
    return spot.behind ? "behind" : "on top"
}
var n = 0
for a in CommandLine.arguments.dropFirst(3) {
    guard let (name, photo) = load(a) else { print("couldn't load", a); continue }
    let word = words[n % words.count], t0 = Date(), cut = FoodCut.make(photo), took = Date().timeIntervalSince(t0); n += 1
    let H: CGFloat = 640, ctx = CGContext(data: nil, width: 802, height: 640, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(gray: 0.9, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 802, height: 640))
    let card = draw(photo, cut, word, CGSize(width: 402, height: 506), 92...330, into: ctx, at: 0, height: H)
    let story = draw(photo, cut, word, CGSize(width: 360, height: 640), 108...330, into: ctx, at: 442, height: H)
    print(name, word, cut == nil ? "no clean cut" : "cut", "| card:", card, "| story:", story, String(format: "| %.2f s", took))
    let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out + "/\(name).png") as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(d, ctx.makeImage()!, nil); CGImageDestinationFinalize(d)
}
S
swiftc -O -swift-version 5 -o "$t/run" Sources/FoodCut.swift "$t/main.swift"
if [ $# = 0 ]; then
  # One plate, several, a whole table, hands, a waiter, a wide shot, the dark. All from Pexels, free to use.
  for i in 12173356 14459158 17517943 18345081 23644633 25390102 28445970 29320544 29935507 30738182 30882835 31235409 33097111 34326256 35495061 36701471 39640990 5531093 6327536 7243881 7462775 8194817 \
           34163980 29707925 30682898 30682902 33712150 29707927; do set -- "$@" "https://images.pexels.com/photos/$i/pexels-photo-$i.jpeg?auto=compress&cs=tinysrgb&w=1200"; done
fi
"$t/run" "$out" "$PWD/Resources/Fonts/BricolageChili76-SemiBold.ttf" "$@"
