import SwiftUI
import Vision
import VisionKit
import PhotosUI
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Snap the receipt
//
// 1. Apple's on-device text recognition reads every line (free, private, nothing uploaded).
// 2. On phones with Apple Intelligence, Apple's on-device language model (also free and offline) turns those lines
//    into a clean list of items and prices. Elsewhere, our own line parser does it.
// 3. The receipt checks itself: items should add up to the subtotal, and the subtotal plus each charge (service
//    charge, GST, VAT, tips, discounts, rounding, all listed on their own) to the total. Anything we couldn't read
//    clearly is marked "Check this" instead of being guessed silently.
// Receipts come from the document camera or from Photos (a picture taken earlier, or a screenshot).
// 4. You check the list in a sheet, fix or add anything, and (for a shared bill) split it evenly or pick what you had.

struct ReceiptItem: Identifiable, Hashable {
    var id = UUID()
    var name: String
    var price: Double
    /// The text on this line was faint, glared or bent, so we ask the person to look at it.
    var unsure = false
}

struct ReceiptRead: Hashable {
    var items: [ReceiptItem]
    var total: Double?
    var currency: String
    var subtotal: Double? = nil
    /// Service charge, GST, VAT, tips, discounts (negative) and rounding, each as printed.
    var charges: [ReceiptItem] = []

    static let empty = ReceiptRead(items: [], total: nil, currency: "")
    /// Almost nothing came through: no total and hardly any items.
    var unreadable: Bool { total == nil && items.count < 2 }
}

/// One recognised row of the receipt, with how sure Vision was about it (0 to 1).
struct ReceiptLine { let text: String; let confidence: Float }

/// What the receipt sheet hands back to the log screen.
struct ReceiptResult {
    var items: [String]          // what you had
    var yourCost: Double
    var tableTotal: Double?      // the whole bill, when it was shared
    var currency: String
}

enum ReceiptReader {
    /// Reads one or more photos of the same receipt (long receipts can be scanned in parts, top to bottom).
    static func read(_ images: [UIImage]) async -> ReceiptRead {
        var lines: [ReceiptLine] = []
        for image in images {
            guard let cg = image.cgImage else { continue }
            let orientation = CGImagePropertyOrientation(image.imageOrientation)
            lines += await Task.detached(priority: .userInitiated) {
                let req = VNRecognizeTextRequest()
                req.recognitionLevel = .accurate
                req.usesLanguageCorrection = false
                let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation)
                guard (try? handler.perform([req])) != nil else { return [ReceiptLine]() }
                return rows(req.results ?? [])
            }.value
        }
        let local = await readOnPhone(lines)
        // Phones without Apple's on-device model (before iPhone 15 Pro) go straight to the backup reader, which reads
        // messy receipts far better than our rules. If it's off, capped or offline, the phone's own read stands.
        guard needsBackup(local) || !hasOnPhoneModel, let cloud = await CloudReceipt.read(images) else { return local }
        // Keep whichever read is more complete.
        return (cloud.total != nil && local.total == nil) || cloud.items.count >= local.items.count ? cloud : local
    }

    /// Apple Intelligence phones (iPhone 15 Pro and newer, on iOS 26) can tidy receipts on the phone.
    static var hasOnPhoneModel: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), case .available = SystemLanguageModel.default.availability { return true }
        #endif
        return false
    }

    /// The phone's own read failed its checks: nothing usable, no total, items that don't add up, or lots of guesses.
    static func needsBackup(_ r: ReceiptRead) -> Bool {
        if r.unreadable || r.total == nil { return true }
        let sum = r.items.map(\.price).reduce(0, +)
        if let sub = r.subtotal, abs(sum - sub) > 0.05 { return true }
        if let t = r.total, sum > t + 0.05 || sum < t / 1.32 { return true }
        if let t = r.total, !r.charges.isEmpty, abs(sum + r.charges.map(\.price).reduce(0, +) - t) > 0.05 { return true }
        return r.items.filter(\.unsure).count >= 2
    }

    private static func readOnPhone(_ lines: [ReceiptLine]) async -> ReceiptRead {
        guard !lines.isEmpty else { return .empty }
        let basic = parse(lines)
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), var smart = await SmartReceipt.read(lines.map(\.text)), !smart.items.isEmpty {
            // The model tidies names; Vision still knows which lines were hard to read, and the rules find the subtotal.
            for i in smart.items.indices {
                let price = String(format: "%.2f", smart.items[i].price)
                let source = lines.first { $0.text.contains(price) || $0.text.contains(price.replacingOccurrences(of: ".", with: ",")) }
                smart.items[i].unsure = source == nil || (source?.confidence ?? 1) < sureEnough
            }
            smart.subtotal = basic.subtotal
            if smart.total == nil { smart.total = basic.total }
            if smart.charges.isEmpty { smart.charges = basic.charges }
            return smart
        }
        #endif
        return basic
    }

    static func read(_ image: UIImage) async -> ReceiptRead { await read([image]) }

    /// Below this, Vision is guessing: we show the line as "Check this".
    static let sureEnough: Float = 0.5

    /// Receipts put the name and price far apart on one line; stitch pieces at the same height back together.
    private static func rows(_ obs: [VNRecognizedTextObservation]) -> [ReceiptLine] {
        let pieces = obs.compactMap { o -> (y: CGFloat, x: CGFloat, h: CGFloat, s: String, c: Float)? in
            guard let top = o.topCandidates(1).first else { return nil }
            return (o.boundingBox.midY, o.boundingBox.minX, o.boundingBox.height, top.string, top.confidence)
        }
        .sorted { $0.y > $1.y }
        var rows: [[(y: CGFloat, x: CGFloat, h: CGFloat, s: String, c: Float)]] = []
        for p in pieces {
            if let last = rows.last, let first = last.first, abs(first.y - p.y) < max(first.h, p.h) * 0.6 {
                rows[rows.count - 1].append(p)
            } else { rows.append([p]) }
        }
        return rows.map { r in
            ReceiptLine(text: r.sorted { $0.x < $1.x }.map(\.s).joined(separator: "  "), confidence: r.map(\.c).min() ?? 1)
        }
    }

    private static let skip = ["subtotal", "sub total", "sub-total", "change",
                               "cash", "card", "visa", "mastercard", "amex", "balance", "table", "guest",
                               "receipt", "invoice", "tel", "phone", "date", "time", "total", "amount", "due", "paid", "payment", "thank"]
    /// Lines the bill adds or takes off after the food: each one is kept and shown on its own.
    /// Matched anywhere in the label (distinct enough not to appear in a dish name).
    private static let chargeWords = ["service", "gst", "vat", "gratuity", "surcharge", "cover charge", "discount", "rounding", "round adj"]
    /// Matched only as whole words, so "Tipsy Cake" or "Promo Set Lunch" stay dishes.
    private static let chargeWholeWords: Set<String> = ["svc", "tax", "tip", "tips", "promo"]
    private static func isCharge(_ lower: String) -> Bool {
        if chargeWords.contains(where: { lower.contains($0) }) { return true }
        let words = Set(lower.components(separatedBy: CharacterSet.letters.inverted))
        return !words.isDisjoint(with: chargeWholeWords) && !lower.contains("set")
    }
    /// "Incl. GST 9.17": tax already inside the prices, so it isn't added again.
    private static let includedWords = ["incl", "included", "includes", "inclusive"]

    static func parse(_ lines: [String]) -> ReceiptRead { parse(lines.map { ReceiptLine(text: $0, confidence: 1) }) }

    static func parse(_ lines: [ReceiptLine]) -> ReceiptRead {
        let priceRe = try! NSRegularExpression(pattern: #"([£$€₹¥]|S\$|RM|AED|HK\$)?\s?(\d{1,5}[.,]\d{2})\s*$"#)
        var items: [ReceiptItem] = []
        var charges: [ReceiptItem] = []
        var total: Double?
        var subtotal: Double?
        var currency = ""
        for raw in lines {
            let line = raw.text.trimmingCharacters(in: .whitespaces)
            let ns = line as NSString
            guard let m = priceRe.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
            let sym = m.range(at: 1).location != NSNotFound ? ns.substring(with: m.range(at: 1)) : ""
            if !sym.isEmpty { currency = sym }
            let amount = Double(ns.substring(with: m.range(at: 2)).replacingOccurrences(of: ",", with: ".")) ?? 0
            let label = ns.substring(to: m.range.location).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            let lower = label.lowercased()
            // "Total includes GST 9.17" or "Incl. VAT": tax already inside the prices, not a total and not a charge.
            if includedWords.contains(where: { lower.contains($0) }), ["gst", "vat", "tax"].contains(where: { lower.contains($0) }) { continue }
            if lower.contains("subtotal") || lower.contains("sub total") || lower.contains("sub-total") {
                subtotal = amount
                continue
            }
            if lower.contains("total") && !lower.contains("sub") || lower.contains("amount due") || lower.contains("grand") {
                total = amount     // the last total wins (it's usually the grand total)
                continue
            }
            if isCharge(lower) {
                let before = m.range.location > 0 ? ns.substring(with: NSRange(location: max(0, m.range.location - 2), length: min(2, m.range.location))) : ""
                let negative = before.contains("-") || before.contains("(") || ["discount", "promo"].contains { lower.contains($0) }
                // Keep the rate ("GST 9%"), so only trim spaces and separators.
                let printed = ns.substring(to: m.range.location).trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "-:(")))
                let name = printed.isEmpty ? String(localized: "Charge") : (printed == printed.uppercased() ? printed.capitalized : printed)
                charges.append(ReceiptItem(name: name, price: negative ? -amount : amount, unsure: raw.confidence < sureEnough))
                continue
            }
            guard !skip.contains(where: { lower.contains($0) }), label.count >= 3 else { continue }
            let name = label.replacingOccurrences(of: #"^\d+\s*[xX@]?\s+"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            guard name.rangeOfCharacter(from: .letters) != nil else { continue }
            items.append(ReceiptItem(name: name == name.uppercased() ? name.capitalized : name, price: amount,
                                     unsure: raw.confidence < sureEnough))
        }
        return ReceiptRead(items: Array(items.prefix(40)), total: total, currency: currency, subtotal: subtotal,
                           charges: Array(charges.prefix(10)))
    }
}

#if canImport(FoundationModels)
/// Apple's on-device model, for phones that have it: reads messy receipts far better than rules can.
@available(iOS 26.0, *)
enum SmartReceipt {
    @Generable struct Line {
        @Guide(description: "The dish or drink, as a person would say it, in title case. No codes or quantities.")
        var name: String
        @Guide(description: "The line's price as a plain number, for all units of this line together")
        var price: Double
    }
    @Generable struct Bill {
        @Guide(description: "Only food and drink lines. Leave out subtotals, tax, GST, VAT, service charge, tips, discounts and payments.")
        var items: [Line]
        @Guide(description: "Each line the bill adds or takes off after the food, on its own, in the receipt's words with its rate, like Service charge 10%, GST 9%, VAT 20%, Tip, Discount, Rounding. Discounts as negative numbers. Leave out lines saying tax is already included.")
        var charges: [Line]
        @Guide(description: "The final amount paid, including tax and service. 0 if you can't find it.")
        var total: Double
        @Guide(description: "The currency symbol or code printed on the receipt, like S$, $, £, € or SGD. Empty if none.")
        var currency: String
    }

    static func read(_ lines: [String]) async -> ReceiptRead? {
        guard case .available = SystemLanguageModel.default.availability, !lines.isEmpty else { return nil }
        let session = LanguageModelSession(instructions: "You read restaurant, café and bar receipts and list exactly what was ordered.")
        let text = lines.prefix(120).joined(separator: "\n")
        guard let r = try? await session.respond(to: "Here is a receipt, line by line:\n\(text)", generating: Bill.self).content else { return nil }
        let items = r.items.filter { !$0.name.isEmpty && $0.price > 0 }.map { ReceiptItem(name: $0.name, price: $0.price) }
        let charges = r.charges.filter { !$0.name.isEmpty && $0.price != 0 }.map { ReceiptItem(name: $0.name, price: $0.price) }
        return ReceiptRead(items: items, total: r.total > 0 ? r.total : nil, currency: r.currency, charges: charges)
    }
}
#endif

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

/// Backup reader on our server (Gemini Flash-Lite, capped per day). Only called when the phone's read failed its
/// checks, and only when signed in. Returns nil if it's off, capped, offline or no better.
enum CloudReceipt {
    private struct Out: Decodable {
        struct Item: Decodable { let name: String; let price: Double; let unsure: Bool? }
        let items: [Item]; let charges: [Item]?; let subtotal: Double?; let total: Double?; let currency: String?
    }

    static func read(_ images: [UIImage]) async -> ReceiptRead? {
        guard API.token != nil, !AppConfig.demo, await Session.shared.user?.ai == true, let jpeg = stitched(images) else { return nil }
        struct Body: Encodable { let jpeg: String }
        guard let o: Out = try? await API.call("POST", "/receipt/read", body: Body(jpeg: jpeg.base64EncodedString())) else { return nil }
        let items = o.items.map { ReceiptItem(name: $0.name, price: $0.price, unsure: $0.unsure ?? false) }
        guard !items.isEmpty || o.total != nil else { return nil }
        let charges = (o.charges ?? []).map { ReceiptItem(name: $0.name, price: $0.price, unsure: $0.unsure ?? false) }
        return ReceiptRead(items: items, total: o.total, currency: o.currency ?? "", subtotal: o.subtotal, charges: charges)
    }

    /// The parts of a long receipt, one under the other, shrunk to keep the upload small (about 300 KB).
    private static func stitched(_ images: [UIImage]) -> Data? {
        guard !images.isEmpty else { return nil }
        let width: CGFloat = 1100
        let sized = images.map { CGSize(width: width, height: $0.size.height * width / max($0.size.width, 1)) }
        var height = sized.map(\.height).reduce(0, +)
        let scale = min(1, 3600 / max(height, 1))
        height *= scale
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
        let out = UIGraphicsImageRenderer(size: CGSize(width: width * scale, height: height), format: fmt).image { _ in
            var y: CGFloat = 0
            for (img, sz) in zip(images, sized) {
                img.draw(in: CGRect(x: 0, y: y, width: sz.width * scale, height: sz.height * scale)); y += sz.height * scale
            }
        }
        return out.jpegData(compressionQuality: 0.7)
    }
}

/// The document camera, which finds the receipt's edges and flattens it.
struct ReceiptCamera: UIViewControllerRepresentable {
    var onScan: ([UIImage]) -> Void
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let vc = VNDocumentCameraViewController()
        vc.delegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: VNDocumentCameraViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onScan: ([UIImage]) -> Void
        init(onScan: @escaping ([UIImage]) -> Void) { self.onScan = onScan }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onScan((0..<min(scan.pageCount, 4)).map { scan.imageOfPage(at: $0) })   // long receipts: up to four parts
        }
        func documentCameraViewControllerDidCancel(_ c: VNDocumentCameraViewController) { onScan([]) }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFailWithError error: Error) { onScan([]) }
    }
}

/// "Snap the receipt" on the log screen: scan it or pick a photo taken earlier, then check and split in a sheet.
struct ReceiptButton: View {
    var tint: Color
    /// Everyone at the table, you included (1 when it's just your bill).
    var people: Int
    var shared: Bool
    var onDone: (ReceiptResult) -> Void
    @State private var scanning = false
    @State private var choosing = false
    @State private var showPhotos = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var reading = false
    @State private var read: ReceiptRead?
    @State private var result: String?
    @State private var failed = false

    var body: some View {
        Button {
            if AppConfig.demo {
                read = DemoSpots.singapore
                    ? ReceiptRead(items: [ReceiptItem(name: "Crab spaghettini", price: 38), ReceiptItem(name: "Burrata", price: 26),
                                          ReceiptItem(name: "Negroni", price: 24, unsure: true), ReceiptItem(name: "Tiramisu", price: 16)],
                                  total: 124.70, currency: "S$", subtotal: 104,
                                  charges: [ReceiptItem(name: "Service charge 10%", price: 10.40), ReceiptItem(name: "GST 9%", price: 10.30)])
                    : ReceiptRead(items: [ReceiptItem(name: "Cacio e pepe", price: 28), ReceiptItem(name: "Burrata", price: 22),
                                          ReceiptItem(name: "Negroni", price: 18, unsure: true), ReceiptItem(name: "Tiramisu", price: 14)],
                                  total: 89.28, currency: "$", subtotal: 82,
                                  charges: [ReceiptItem(name: "Sales tax 8.875%", price: 7.28)])
            } else if VNDocumentCameraViewController.isSupported {
                choosing = true
            } else {
                showPhotos = true
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "doc.text.viewfinder").scaledFont(20, .semibold, cap: 1.35).foregroundStyle(tint)
                    .frame(width: 40, height: 40).background(tint.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(reading ? "Reading it…" : "Snap the receipt").font(Typo.headline).foregroundStyle(Theme.ink)
                    Text(result ?? String(localized: "Scan it, or pick a photo you took earlier."))
                        .font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(2)
                }
                Spacer(minLength: 0)
                if reading { ProgressView() }
            }
            .padding(12)
            .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
        }
        .buttonStyle(.pressable)
        .disabled(reading)
        .confirmationDialog("Add the receipt", isPresented: $choosing, titleVisibility: .visible) {
            Button("Scan it now") { scanning = true }
            Button("Choose from Photos") { showPhotos = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Scanning flattens it best. A photo you took earlier, or a screenshot, works too.")
        }
        .fullScreenCover(isPresented: $scanning) {
            ReceiptCamera { imgs in
                scanning = false
                readImages(imgs)
            }
            .ignoresSafeArea()
        }
        // Long receipt photographed in parts? Pick up to four, top to bottom.
        .photosPicker(isPresented: $showPhotos, selection: $picked, maxSelectionCount: 4, selectionBehavior: .ordered, matching: .images)
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            reading = true
            Task {
                var imgs: [UIImage] = []
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) { imgs.append(img) }
                }
                picked = []
                readImages(imgs)
            }
        }
        .confirmationDialog("We couldn't read that one", isPresented: $failed, titleVisibility: .visible) {
            Button("Try again") { if VNDocumentCameraViewController.isSupported { choosing = true } else { showPhotos = true } }
            Button("Just enter the total") { read = .empty }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Curled paper and flash glare are the usual culprits. Lay it flat on the table, turn the flash off and fill the frame.")
        }
        .sheet(item: Binding(get: { read.map(ReadBox.init) }, set: { if $0 == nil { read = nil } })) { box in
            ReceiptSheet(read: box.read, people: people, shared: shared, tint: tint) { res in
                read = nil
                result = String(localized: "Added \(res.items.count) items, \(Money.format(res.currency, res.yourCost)) for you.")
                onDone(res)
            }
            .presentationDetents([.large]).presentationBackground(Theme.ground).presentationCornerRadius(28)
        }
        .sensoryFeedback(.success, trigger: result)
    }

    private func readImages(_ imgs: [UIImage]) {
        guard !imgs.isEmpty else { reading = false; return }
        reading = true
        Task {
            let r = await ReceiptReader.read(imgs)
            reading = false
            if r.unreadable { failed = true } else { read = r }
        }
    }

    private struct ReadBox: Identifiable { let read: ReceiptRead; var id: Int { read.hashValue } }
}

/// The receipt, checked: every item and price, a way to add what it missed, the total, then (for a shared bill)
/// split evenly or pick what you had.
struct ReceiptSheet: View {
    let read: ReceiptRead
    let people: Int
    let shared: Bool
    let tint: Color
    var onSave: (ReceiptResult) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var items: [ReceiptItem] = []
    @State private var charges: [ReceiptItem] = []
    @State private var adding = false
    @State private var addingCharge = false
    @State private var step = 0            // 0: the list, 1: your share
    @State private var pickMine = false
    @State private var mine: Set<UUID> = []
    @State private var loaded = false
    @State private var totalText = ""

    private var cur: String { read.currency }
    private var itemsTotal: Double { items.map(\.price).reduce(0, +) }
    private var chargesTotal: Double { charges.map(\.price).reduce(0, +) }
    private var total: Double? { Self.number(totalText) }
    /// What's still unexplained between the lines and the total (charges the receipt didn't print, or we missed).
    private var leftover: Double { max(0, (total ?? 0) - itemsTotal - chargesTotal) }
    /// Tax and service, spread over items in proportion, so picked items carry their fair share of the extras.
    private var extrasFactor: Double { (total ?? 0) > itemsTotal && itemsTotal > 0 ? (total ?? 0) / itemsTotal : 1 }
    private var billTotal: Double {
        if let t = total, t > 0 { return t }
        return itemsTotal + chargesTotal
    }
    private var unsureCount: Int { items.filter(\.unsure).count }

    static func number(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) }
    static func plain(_ v: Double) -> String { String(format: "%.2f", v) }

    /// The receipt checking itself. Items should match the printed subtotal; without one, they can't be more than the total.
    private enum Check { case good, short(Double, Double), over(Double, Double), none }
    private var check: Check {
        guard !items.isEmpty else { return .none }
        if let sub = read.subtotal, abs(itemsTotal - sub) >= 0.05 {
            return itemsTotal < sub ? .short(itemsTotal, sub) : .over(itemsTotal, sub)
        }
        // With the charges listed, food plus charges should land on the total to the cent.
        if let t = total, !charges.isEmpty {
            let sum = itemsTotal + chargesTotal
            return abs(sum - t) < 0.05 ? .good : sum < t ? .short(sum, t) : .over(sum, t)
        }
        if read.subtotal != nil { return .good }
        if let t = total {
            if itemsTotal > t + 0.05 { return .over(itemsTotal, t) }
            // Tax and service rarely add more than about 30%; a bigger gap usually means a line was missed.
            if itemsTotal < t / 1.32 { return .short(itemsTotal, t) }
            return .good
        }
        return .none
    }
    private var myShare: Double {
        pickMine ? items.filter { mine.contains($0.id) }.map(\.price).reduce(0, +) * extrasFactor : billTotal / Double(max(1, people))
    }

    var body: some View {
        NavigationStack {
            List {
                Group {
                if step == 0 {
                    checkSection
                    Section {
                        ForEach($items) { $it in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    TextField("Item", text: $it.name).font(Typo.body)
                                    Spacer()
                                    PriceField(value: $it.price, currency: cur)
                                }
                                if it.unsure {
                                    Text("Hard to read. Check the name and price.")
                                        .font(Typo.caption).foregroundStyle(Theme.amberText)
                                }
                            }
                            .listRowBackground(it.unsure ? Theme.amber.opacity(0.14) : Theme.card)
                            .onChange(of: it.name) { _, _ in it.unsure = false }
                            .onChange(of: it.price) { _, _ in it.unsure = false }
                        }
                        .onDelete { items.remove(atOffsets: $0) }
                        Button { adding = true } label: {
                            Label("Missed anything? Add it", systemImage: "plus.circle.fill").font(Typo.headline).foregroundStyle(tint)
                        }
                    } header: { Text("What's on the receipt").kicker().textCase(nil) } footer: { Text("Swipe left to remove a line. Tap a name or price to fix it.") }
                    if !charges.isEmpty || leftover > 0.01 {
                        Section {
                            ForEach($charges) { $c in
                                HStack {
                                    TextField("Charge", text: $c.name).font(Typo.body)
                                    Spacer()
                                    PriceField(value: $c.price, currency: cur)
                                }
                                .listRowBackground(c.unsure ? Theme.amber.opacity(0.14) : Theme.card)
                                .onChange(of: c.price) { _, _ in c.unsure = false }
                            }
                            .onDelete { charges.remove(atOffsets: $0) }
                            Button { addingCharge = true } label: {
                                Label("Add service, tax or a discount", systemImage: "plus.circle").font(Typo.secondary).foregroundStyle(tint)
                            }
                        } header: { Text("Service, tax and the rest").kicker().textCase(nil) } footer: {
                            Text("Each charge on its own, as the receipt prints it. Discounts count as minus.")
                        }
                    }
                    Section {
                        row(String(localized: "Food and drinks"), itemsTotal)
                        if !charges.isEmpty { row(String(localized: "Service, tax and the rest"), chargesTotal) }
                        if leftover > 0.01, !items.isEmpty { row(charges.isEmpty ? String(localized: "Tax and service (not listed)") : String(localized: "Not listed"), leftover) }
                        HStack {
                            Text("Total").font(Typo.headline)
                            Spacer()
                            Text(cur).foregroundStyle(Ember.ink2)
                            TextField("0.00", text: $totalText).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                .font(Typo.headline.monospacedDigit()).frame(maxWidth: 110)
                        }
                    } footer: {
                        if read.total == nil {
                            Text("Couldn't read the total. Check the bottom of the receipt and type it in.").foregroundStyle(Theme.amberText)
                        }
                    }
                } else {
                    Section {
                        Button { withAnimation(Weight.settle) { pickMine = false } } label: {
                            choice(String(localized: "Split it evenly"), String(localized: "\(Money.format(cur, billTotal)) between \(people): \(Money.format(cur, billTotal / Double(max(1, people)))) each"), on: !pickMine)
                        }
                        .accessibilityAddTraits(!pickMine ? .isSelected : [])
                        Button { withAnimation(Weight.settle) { pickMine = true } } label: {
                            choice(String(localized: "Pick what I had"), String(localized: "Service, tax and the rest shared out in proportion"), on: pickMine)
                        }
                        .accessibilityAddTraits(pickMine ? .isSelected : [])
                    } header: { Text("How do you want to split it?").kicker().textCase(nil) }
                    if pickMine {
                        Section {
                            ForEach(items) { it in
                                Button { if mine.contains(it.id) { mine.remove(it.id) } else { mine.insert(it.id) } } label: {
                                    HStack {
                                        Image(systemName: mine.contains(it.id) ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(mine.contains(it.id) ? tint : Ember.ink3).scaledFont(20)
                                            .accessibilityHidden(true)
                                        Text(it.name).foregroundStyle(Ember.ink)
                                        Spacer()
                                        Text(Money.format(cur, it.price)).foregroundStyle(Ember.ink2).monospacedDigit()
                                    }
                                }
                                .accessibilityAddTraits(mine.contains(it.id) ? .isSelected : [])
                            }
                        } header: { Text("Tap what you had").kicker().textCase(nil) }
                    }
                    // Your share, big: the number the whole sheet is for.
                    Section {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Your share").kicker()
                            Text(Money.format(cur, myShare)).font(Typo.display(48)).tracking(-1.4).monospacedDigit()
                                .foregroundStyle(Ember.hot).contentTransition(.numericText())
                                .animation(Weight.settle, value: myShare)
                        }
                        .padding(.vertical, 6)
                        .accessibilityElement(children: .combine)
                    }
                }
                }
                .listRowBackground(Theme.card)
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(24)
            .listRowSeparatorTint(Ember.line)
            .scrollContentBackground(.hidden)
            .background(Theme.ground)
            .keyboardDone()
            .navigationTitle(step == 0 ? "Your receipt" : "Your share")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(step == 1 ? "Back" : "Cancel") { if step == 1 { withAnimation { step = 0 } } else { dismiss() } }
                }
            }
            .safeAreaInset(edge: .bottom) {
                PrimaryButton(title: shared && step == 0 ? String(localized: "Next: your share") : String(localized: "Save")) {
                    if shared && step == 0 { withAnimation { step = 1 } } else { save() }
                }
                .disabled((items.isEmpty && total == nil) || (step == 1 && pickMine && mine.isEmpty))
                .padding(.horizontal, Theme.margin).padding(.vertical, 12)
            }
            .sheet(isPresented: $adding) {
                AddReceiptItem(currency: cur, tint: tint) { items.append($0) }
                    .presentationDetents([.height(320)]).presentationBackground(Theme.ground).presentationCornerRadius(28)
            }
            .sheet(isPresented: $addingCharge) {
                AddReceiptItem(currency: cur, tint: tint, charge: true, suggested: leftover > 0.01 ? leftover : nil) { charges.append($0) }
                    .presentationDetents([.height(440)]).presentationBackground(Theme.ground).presentationCornerRadius(28)
            }
            .onAppear {
                if !loaded { loaded = true; items = read.items; charges = read.charges; totalText = read.total.map(Self.plain) ?? "" }
            }
        }
    }

    /// What the self-check found, in plain words, with a way to fix it right there.
    @ViewBuilder private var checkSection: some View {
        switch check {
        case .good where unsureCount == 0:
            Section { Label("Adds up. Nice clean receipt.", systemImage: "checkmark.seal.fill").font(Typo.secondary).foregroundStyle(Theme.green) }
        case .short(let have, let want):
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Something's missing", systemImage: "exclamationmark.triangle.fill").font(Typo.headline).foregroundStyle(Theme.amberText)
                    Text("The lines add up to \(Money.format(cur, have)), the receipt says \(Money.format(cur, want)). A line may be bent out of view or faded.")
                        .font(Typo.secondary).foregroundStyle(Ember.ink2)
                    Button("Add what's missing") { adding = true }.font(Typo.headline).foregroundStyle(tint)
                }
                .padding(.vertical, 4)
            }
        case .over(let have, let want):
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Doesn't add up", systemImage: "exclamationmark.triangle.fill").font(Typo.headline).foregroundStyle(Theme.amberText)
                    Text("The lines come to \(Money.format(cur, have)), more than the \(Money.format(cur, want)) printed. A price was probably misread. Check the highlighted ones.")
                        .font(Typo.secondary).foregroundStyle(Ember.ink2)
                }
                .padding(.vertical, 4)
            }
        default:
            if unsureCount > 0 {
                Section {
                    Label("\(unsureCount) lines were hard to read. Give them a quick look.",
                          systemImage: "eye.fill").font(Typo.secondary).foregroundStyle(Theme.amberText)
                }
            } else if items.isEmpty {
                Section { Text("Type the total below, and add items if you want them in your stats.").font(Typo.secondary).foregroundStyle(Ember.ink2) }
            }
        }
    }

    private func save() {
        let had = shared && pickMine ? items.filter { mine.contains($0.id) } : items
        onSave(ReceiptResult(items: had.map(\.name), yourCost: shared ? myShare : billTotal,
                             tableTotal: shared ? billTotal : nil, currency: cur))
    }

    private func row(_ label: String, _ v: Double, bold: Bool = false) -> some View {
        HStack {
            Text(label).font(bold ? Typo.headline : Typo.body)
            Spacer()
            Text(Money.format(cur, v)).font((bold ? Typo.headline : Typo.body).monospacedDigit())
        }
    }

    private func choice(_ title: String, _ sub: String, on: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: on ? "largecircle.fill.circle" : "circle").scaledFont(22, cap: 1.35).foregroundStyle(on ? tint : Ember.ink3)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Typo.headline).foregroundStyle(Ember.ink)
                Text(sub).font(Typo.caption).foregroundStyle(Ember.ink2)
            }
        }
        .padding(.vertical, 4)
    }
}

/// A price you can tap to fix.
private struct PriceField: View {
    @Binding var value: Double
    let currency: String
    @State private var text = ""
    var body: some View {
        HStack(spacing: 2) {
            if !currency.isEmpty { Text(currency).foregroundStyle(Ember.ink2) }
            TextField("0.00", text: $text).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                .frame(width: 72)
        }
        .font(Typo.body.monospacedDigit())
        .onAppear { text = ReceiptSheet.plain(value) }
        .onChange(of: text) { _, t in if let v = ReceiptSheet.number(t), abs(v - value) > 0.001 { value = v } }
    }
}

/// "What did we miss?": one item (or one charge: service, tax, tip, discount), its price, save.
struct AddReceiptItem: View {
    let currency: String
    let tint: Color
    var charge = false
    /// For a charge: what's still unexplained between the lines and the total, to save typing.
    var suggested: Double? = nil
    var onSave: (ReceiptItem) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var price = ""
    @State private var discount = false
    @FocusState private var focus: Bool

    private static let presets = ["Service charge", "GST", "VAT", "Tax", "Tip", "Discount"]
    private var amount: Double? { Double(price.replacingOccurrences(of: ",", with: ".")) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(charge ? "Add a charge" : "Add an item").font(Typo.title)
            if charge {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Self.presets, id: \.self) { p in
                            Button {
                                name = loc(p)
                                discount = p == "Discount"
                            } label: {
                                Text(loc(p)).font(Typo.secondary).foregroundStyle(name == loc(p) ? Ember.selectedText : Theme.ink)
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(name == loc(p) ? Ember.selectedFill : Ember.solidGlass, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            TextField(charge ? "Service charge 10%" : "What was it?", text: $name).focused($focus)
                .font(Typo.body).padding(14).quiet(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
            HStack {
                Text(currency.isEmpty ? String(localized: "Price") : currency).foregroundStyle(Ember.ink2)
                TextField("0.00", text: $price).keyboardType(.decimalPad)
            }
            .font(Typo.body).padding(14).quiet(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
            if charge {
                Toggle("Takes money off (a discount)", isOn: $discount).tint(tint).font(Typo.secondary)
            }
            PrimaryButton(title: String(localized: "Save")) {
                let v = abs(amount ?? 0)
                onSave(ReceiptItem(name: name.trimmingCharacters(in: .whitespaces), price: charge && discount ? -v : v))
                dismiss()
            }
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || amount == nil)
        }
        .padding(Theme.margin)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.ground)
        .onAppear {
            focus = true
            if let suggested { price = ReceiptSheet.plain(suggested) }
        }
    }
}
