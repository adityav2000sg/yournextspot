#!/bin/bash
# Reads real photos of menus the way the app does (Apple's text recognition, then MenuText) and prints what came out. Mac only.
# menu-photo-test.sh <currency>=<photo address or file> ...
set -euo pipefail
cd "$(dirname "$0")/.."
t=$(mktemp -d)
{ echo 'import Foundation; import CoreGraphics; import ImageIO; import Vision'; echo 'enum MenuReader {'
  # The app's own function, not a copy of it.
  sed -n '/static func words(in img: CGImage/,/^    }$/p' Sources/MenuReader.swift; echo '}'; } > "$t/words.swift"
cat > "$t/main.swift" <<'S'
import Foundation; import ImageIO
for a in CommandLine.arguments.dropFirst() {
    let i = a.firstIndex(of: "=")!, code = String(a[..<i]), file = String(a[a.index(after: i)...])
    guard let u = URL(string: file), let d = try? Data(contentsOf: u.scheme == nil ? URL(fileURLWithPath: file) : u), let s = CGImageSourceCreateWithData(d as CFData, nil),
          let img = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 3000] as CFDictionary) else { print("===", file, "couldn't be loaded"); continue }
    let w = MenuReader.words(in: img), m = MenuLayout.menu(pages: [w], local: code)
    print("===", file.split(separator: "/").last ?? "", "\(img.width)x\(img.height)", w.count, "pieces ->", m.map { "\($0.dishes.count) dishes" } ?? "no menu")
    for g in m?.groups ?? [] { print("  {\(g.title)}", g.dishes.map { "\($0.name)=\($0.price.map { "\($0)" } ?? "?")\($0.more == true ? "+" : "")" }.joined(separator: ", ")) }
    // What the reader saw, to tell its mistakes from ours.
    if m != nil { print("  seen:", w.sorted { $0.y < $1.y }.prefix(90).map(\.text).joined(separator: " | ")) }
    if m == nil { print("  words:", w.prefix(90).map(\.text).joined(separator: " | ")) }
}
S
swiftc -swift-version 5 -o "$t/run" Sources/MenuText.swift "$t/words.swift" "$t/main.swift"
"$t/run" "$@"
