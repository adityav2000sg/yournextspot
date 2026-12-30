#if DEBUG
import UIKit

/// Scale testing: -frameLog counts late frames while the screen is being moved, and writes them to tmp/frames.txt.
/// Not in the app people get.
@MainActor final class FrameLog: NSObject {
    static let shared = FrameLog()
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0, began: CFTimeInterval = 0
    private var gaps: [Double] = []

    func start() {
        guard link == nil else { return }
        began = CACurrentMediaTime()
        let l = CADisplayLink(target: self, selector: #selector(tick)); l.add(to: .main, forMode: .common); link = l
    }
    @objc private func tick(_ l: CADisplayLink) {
        let now = CACurrentMediaTime()
        if last > 0 { gaps.append((now - last) * 1000) }
        last = now
        guard gaps.count >= 60 else { return }
        let s = String(format: "%.0f s: longest %.0f ms, over 50 ms: %d, over 100 ms: %d of %d\n", now - began, gaps.max() ?? 0,
                       gaps.count { $0 > 50 }, gaps.count { $0 > 100 }, gaps.count)
        gaps = []
        // `-frameLogTo <path>`: somewhere a test on this simulator can read it.
        let url = Launch.value("-frameLogTo").map { URL(fileURLWithPath: $0) } ?? FileManager.default.temporaryDirectory.appendingPathComponent("frames.txt")
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(s.utf8)); try? h.close() } else { try? Data(s.utf8).write(to: url) }
    }
}
#endif
