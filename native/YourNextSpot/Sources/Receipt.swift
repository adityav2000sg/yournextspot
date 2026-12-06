import SwiftUI
import Vision
import VisionKit

// MARK: - Snap the receipt: read what you ordered and what it cost, on this phone

struct ReceiptRead: Equatable {
    var items: [String]
    var total: String?
}

enum ReceiptReader {
    /// Reads a receipt photo with Apple's on-device text recognition.
    static func read(_ image: UIImage) async -> ReceiptRead {
        guard let cg = image.cgImage else { return ReceiptRead(items: [], total: nil) }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        let lines: [String] = await Task.detached(priority: .userInitiated) {
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = false
            let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation)
            guard (try? handler.perform([req])) != nil else { return [] }
            return rows(req.results ?? [])
        }.value
        return parse(lines)
    }

    /// Receipts put the name and price far apart on one line; stitch pieces at the same height back together.
    private static func rows(_ obs: [VNRecognizedTextObservation]) -> [String] {
        let pieces = obs.compactMap { o -> (y: CGFloat, x: CGFloat, h: CGFloat, s: String)? in
            guard let s = o.topCandidates(1).first?.string else { return nil }
            return (o.boundingBox.midY, o.boundingBox.minX, o.boundingBox.height, s)
        }
        .sorted { $0.y > $1.y }
        var rows: [[(y: CGFloat, x: CGFloat, h: CGFloat, s: String)]] = []
        for p in pieces {
            if let last = rows.last, let first = last.first, abs(first.y - p.y) < max(first.h, p.h) * 0.6 {
                rows[rows.count - 1].append(p)
            } else { rows.append([p]) }
        }
        return rows.map { $0.sorted { $0.x < $1.x }.map(\.s).joined(separator: "  ") }
    }

    private static let skip = ["subtotal", "sub total", "sub-total", "tax", "gst", "vat", "service", "svc", "tip", "gratuity", "change",
                               "cash", "card", "visa", "mastercard", "amex", "balance", "rounding", "discount", "table", "guest",
                               "receipt", "invoice", "tel", "phone", "date", "time", "total", "amount", "due", "paid", "payment", "thank"]

    static func parse(_ lines: [String]) -> ReceiptRead {
        let priceRe = try! NSRegularExpression(pattern: #"([£$€₹¥]|S\$|RM|AED|HK\$)?\s?(\d{1,5}[.,]\d{2})\s*$"#)
        var items: [String] = []
        var total: String?
        var currency = ""
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let ns = line as NSString
            guard let m = priceRe.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
            let sym = m.range(at: 1).location != NSNotFound ? ns.substring(with: m.range(at: 1)) : ""
            if !sym.isEmpty { currency = sym }
            let amount = ns.substring(with: m.range(at: 2)).replacingOccurrences(of: ",", with: ".")
            let label = ns.substring(to: m.range.location).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            let lower = label.lowercased()
            if lower.contains("total") && !lower.contains("sub") || lower.contains("amount due") || lower.contains("grand") {
                total = amount     // the last total wins (it's usually the grand total)
                continue
            }
            guard !skip.contains(where: { lower.contains($0) }), label.count >= 3 else { continue }
            // Drop quantities like "2 x", "2x", "1 ".
            let name = label.replacingOccurrences(of: #"^\d+\s*[xX@]?\s+"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            guard name.rangeOfCharacter(from: .letters) != nil else { continue }
            let pretty = name == name.uppercased() ? name.capitalized : name
            if !items.contains(pretty) { items.append(pretty) }
        }
        return ReceiptRead(items: Array(items.prefix(5)), total: total.map { currency + $0 })
    }
}

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up; case .down: self = .down; case .left: self = .left; case .right: self = .right
        case .upMirrored: self = .upMirrored; case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored; case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}

/// The document camera, which finds the receipt's edges and flattens it.
struct ReceiptCamera: UIViewControllerRepresentable {
    var onScan: (UIImage?) -> Void
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let vc = VNDocumentCameraViewController()
        vc.delegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: VNDocumentCameraViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onScan: (UIImage?) -> Void
        init(onScan: @escaping (UIImage?) -> Void) { self.onScan = onScan }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onScan(scan.pageCount > 0 ? scan.imageOfPage(at: 0) : nil)
        }
        func documentCameraViewControllerDidCancel(_ c: VNDocumentCameraViewController) { onScan(nil) }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFailWithError error: Error) { onScan(nil) }
    }
}

/// "Snap the receipt" button for the log screen.
struct ReceiptButton: View {
    var tint: Color
    var onRead: (ReceiptRead) -> Void
    @State private var scanning = false
    @State private var reading = false
    @State private var result: String?

    var body: some View {
        Button { scanning = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "doc.text.viewfinder").font(.system(size: 20, weight: .semibold)).foregroundStyle(tint)
                    .frame(width: 40, height: 40).background(tint.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(reading ? "Reading it…" : "Snap the receipt").font(Typo.headline).foregroundStyle(Theme.ink)
                    Text(result ?? "We'll fill in what you ordered and what it cost").font(Typo.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
                if reading { ProgressView() }
            }
            .padding(12)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.pressable)
        .disabled(!VNDocumentCameraViewController.isSupported && !AppConfig.demo)
        .fullScreenCover(isPresented: $scanning) {
            ReceiptCamera { img in
                scanning = false
                guard let img else { return }
                reading = true
                Task {
                    let r = await ReceiptReader.read(img)
                    reading = false
                    if r.items.isEmpty && r.total == nil {
                        result = "Couldn't make that one out. Try flatter, with more light."
                    } else {
                        result = "Filled in \(r.items.count) \(r.items.count == 1 ? "item" : "items")\(r.total.map { " and the total, \($0)" } ?? "")."
                        onRead(r)
                    }
                }
            }
            .ignoresSafeArea()
        }
        .sensoryFeedback(.success, trigger: result)
    }
}
