#!/bin/bash
# Reads real photos of menus the way the app does (Apple's text recognition, then MenuText) and prints what came out. A real Mac only:
# on GitHub's virtual ones Apple's accurate reader fails ("nilError", 30 Dec 2026).
# menu-photo-test.sh <currency>=<photo address or file> ...
set -euo pipefail
cd "$(dirname "$0")/.."
t=$(mktemp -d)
{ echo 'import Foundation; import CoreGraphics; import ImageIO; import Vision'; echo 'enum MenuReader {'
  # The app's own function, not a copy of it.
  sed -n '/static func words(in img: CGImage/,/^    }$/p' Sources/MenuReader.swift; echo '}'; } > "$t/words.swift"
cat > "$t/main.swift" <<'S'
import Foundation; import ImageIO; import Vision; import CoreML
/// Why nothing was read: the app itself only needs to know that nothing was.
func why(_ img: CGImage) {
    func go(_ what: String, _ set: (VNRecognizeTextRequest) throws -> Void) {
        let q = VNRecognizeTextRequest()
        do { try set(q); try VNImageRequestHandler(cgImage: img).perform([q]); print("  try", what, (q.results ?? []).count, "pieces,", (q.results ?? []).prefix(6).compactMap { $0.topCandidates(1).first.map { "\($0.string) \($0.confidence)" } }) } catch { print("  try", what, "error:", error) }
    }
    go("as it comes") { _ in }
    go("the app's settings") { $0.recognitionLevel = .accurate; $0.automaticallyDetectsLanguage = true; $0.usesLanguageCorrection = true; $0.minimumTextHeight = 0.004 }
    go("the app's, no smallest height") { $0.recognitionLevel = .accurate; $0.automaticallyDetectsLanguage = true }
    go("the app's, one language") { $0.recognitionLevel = .accurate; $0.minimumTextHeight = 0.004 }
    go("fast") { $0.recognitionLevel = .fast }
    go("on the processor") { q in
        for (stage, on) in try q.supportedComputeStageDevices { if let cpu = on.first(where: { if case .cpu = $0 { true } else { false } }) { q.setComputeDevice(cpu, for: stage) } }
    }
}
var asked = false
for a in CommandLine.arguments.dropFirst() {
    let i = a.firstIndex(of: "=")!, code = String(a[..<i]), file = String(a[a.index(after: i)...])
    guard let u = URL(string: file), let d = try? Data(contentsOf: u.scheme == nil ? URL(fileURLWithPath: file) : u), let s = CGImageSourceCreateWithData(d as CFData, nil),
          let img = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 3000] as CFDictionary) else { print("===", file, "couldn't be loaded"); continue }
    let w = MenuReader.words(in: img), m = MenuLayout.menu(pages: [w], local: code)
    print("===", URL(string: file)?.lastPathComponent ?? file, "\(img.width)x\(img.height)", w.count, "pieces ->", m.map { "\($0.dishes.count) dishes" } ?? "no menu")
    if w.isEmpty, !asked { asked = true; why(img) }
    for g in m?.groups ?? [] { print("  {\(g.title)}", g.dishes.map { "\($0.name)=\($0.price.map { "\($0)" } ?? "?")\($0.more == true ? "+" : "")" }.joined(separator: ", ")) }
    // What the reader saw, to tell its mistakes from ours.
    if m != nil { print("  seen:", w.sorted { $0.y < $1.y }.prefix(90).map(\.text).joined(separator: " | ")) }
    if m == nil { print("  words:", w.prefix(90).map(\.text).joined(separator: " | ")) }
}
S
swiftc -swift-version 5 -o "$t/run" Sources/MenuText.swift "$t/words.swift" "$t/main.swift"
"$t/run" "$@"
