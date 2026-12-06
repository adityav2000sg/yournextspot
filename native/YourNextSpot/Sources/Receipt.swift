import SwiftUI
import Vision
import VisionKit
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Snap the receipt
//
// 1. Apple's on-device text recognition reads every line (free, private, nothing uploaded).
// 2. On phones with Apple Intelligence, Apple's on-device language model (also free and offline) turns those lines
//    into a clean list of items and prices. Elsewhere, our own line parser does it.
// 3. You check the list in a sheet, add anything it missed, and (for a shared bill) split it evenly or pick
//    what you had.

struct ReceiptItem: Identifiable, Hashable {
    var id = UUID()
    var name: String
    var price: Double
}

struct ReceiptRead: Equatable {
    var items: [ReceiptItem]
    var total: Double?
    var currency: String
}

/// What the receipt sheet hands back to the log screen.
struct ReceiptResult {
    var items: [String]          // what you had
    var yourCost: Double
    var tableTotal: Double?      // the whole bill, when it was shared
    var currency: String
}

enum ReceiptReader {
    static func read(_ image: UIImage) async -> ReceiptRead {
        guard let cg = image.cgImage else { return ReceiptRead(items: [], total: nil, currency: "") }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        let lines: [String] = await Task.detached(priority: .userInitiated) {
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = false
            let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation)
            guard (try? handler.perform([req])) != nil else { return [] }
            return rows(req.results ?? [])
        }.value
        let basic = parse(lines)
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), let smart = await SmartReceipt.read(lines), !smart.items.isEmpty { return smart }
        #endif
        return basic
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
        var items: [ReceiptItem] = []
        var total: Double?
        var currency = ""
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let ns = line as NSString
            guard let m = priceRe.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
            let sym = m.range(at: 1).location != NSNotFound ? ns.substring(with: m.range(at: 1)) : ""
            if !sym.isEmpty { currency = sym }
            let amount = Double(ns.substring(with: m.range(at: 2)).replacingOccurrences(of: ",", with: ".")) ?? 0
            let label = ns.substring(to: m.range.location).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            let lower = label.lowercased()
            if lower.contains("total") && !lower.contains("sub") || lower.contains("amount due") || lower.contains("grand") {
                total = amount     // the last total wins (it's usually the grand total)
                continue
            }
            guard !skip.contains(where: { lower.contains($0) }), label.count >= 3 else { continue }
            let name = label.replacingOccurrences(of: #"^\d+\s*[xX@]?\s+"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            guard name.rangeOfCharacter(from: .letters) != nil else { continue }
            items.append(ReceiptItem(name: name == name.uppercased() ? name.capitalized : name, price: amount))
        }
        return ReceiptRead(items: Array(items.prefix(40)), total: total, currency: currency)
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
        return ReceiptRead(items: items, total: r.total > 0 ? r.total : nil, currency: r.currency)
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

/// "Snap the receipt" on the log screen: scan, then check and split in a sheet.
struct ReceiptButton: View {
    var tint: Color
    /// Everyone at the table, you included (1 when it's just your bill).
    var people: Int
    var shared: Bool
    var onDone: (ReceiptResult) -> Void
    @State private var scanning = false
    @State private var reading = false
    @State private var read: ReceiptRead?
    @State private var result: String?

    var body: some View {
        Button { if AppConfig.demo { read = ReceiptRead(items: [ReceiptItem(name: "Crab spaghettini", price: 38), ReceiptItem(name: "Burrata", price: 26), ReceiptItem(name: "Negroni", price: 24), ReceiptItem(name: "Tiramisu", price: 16)], total: 115.5, currency: "S$") } else { scanning = true } } label: {
            HStack(spacing: 12) {
                Image(systemName: "doc.text.viewfinder").font(.system(size: 20, weight: .semibold)).foregroundStyle(tint)
                    .frame(width: 40, height: 40).background(tint.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(reading ? "Reading it…" : "Snap the receipt").font(Typo.headline).foregroundStyle(Theme.ink)
                    Text(result ?? (shared ? "We'll list it all and split it for you" : "We'll fill in what you had and what it cost"))
                        .font(Typo.caption).foregroundStyle(.secondary).lineLimit(2)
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
                    if r.items.isEmpty && r.total == nil { result = "Couldn't make that one out. Try flatter, with more light." }
                    else { read = r }
                }
            }
            .ignoresSafeArea()
        }
        .sheet(item: Binding(get: { read.map(ReadBox.init) }, set: { if $0 == nil { read = nil } })) { box in
            ReceiptSheet(read: box.read, people: people, shared: shared, tint: tint) { res in
                read = nil
                result = "Added \(res.items.count) \(res.items.count == 1 ? "item" : "items"), \(Money.format(res.currency, res.yourCost)) for you."
                onDone(res)
            }
            .presentationDetents([.large]).presentationCornerRadius(28)
        }
        .sensoryFeedback(.success, trigger: result)
    }

    private struct ReadBox: Identifiable { let read: ReceiptRead; var id: Int { read.items.count &+ Int(read.total ?? 0) } }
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
    @State private var adding = false
    @State private var step = 0            // 0: the list, 1: your share
    @State private var pickMine = false
    @State private var mine: Set<UUID> = []
    @State private var loaded = false

    private var cur: String { read.currency }
    private var itemsTotal: Double { items.map(\.price).reduce(0, +) }
    /// Tax and service, spread over items in proportion, so picked items carry their fair share of the extras.
    private var extrasFactor: Double { (read.total ?? 0) > itemsTotal && itemsTotal > 0 ? (read.total ?? 0) / itemsTotal : 1 }
    private var billTotal: Double { max(itemsTotal, read.total ?? 0) }
    private var myShare: Double {
        pickMine ? items.filter { mine.contains($0.id) }.map(\.price).reduce(0, +) * extrasFactor : billTotal / Double(max(1, people))
    }

    var body: some View {
        NavigationStack {
            List {
                if step == 0 {
                    Section {
                        ForEach($items) { $it in
                            HStack {
                                TextField("Item", text: $it.name).font(Typo.body)
                                Spacer()
                                Text(Money.format(cur, it.price)).font(Typo.body.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                        .onDelete { items.remove(atOffsets: $0) }
                        Button { adding = true } label: {
                            Label("Missed anything? Add it", systemImage: "plus.circle.fill").font(Typo.headline).foregroundStyle(tint)
                        }
                    } header: { Text("What's on the receipt") } footer: { Text("Swipe left to remove a line. Tap a name to fix it.") }
                    Section {
                        row("Items", itemsTotal)
                        if let t = read.total, t > itemsTotal + 0.01 { row("Tax and service", t - itemsTotal) }
                        row("Total", billTotal, bold: true)
                    }
                } else {
                    Section {
                        Button { withAnimation(.snappy) { pickMine = false } } label: {
                            choice("Split it evenly", "\(Money.format(cur, billTotal)) between \(people): \(Money.format(cur, billTotal / Double(max(1, people)))) each", on: !pickMine)
                        }
                        Button { withAnimation(.snappy) { pickMine = true } } label: {
                            choice("Pick what I had", "Tax and service shared out in proportion", on: pickMine)
                        }
                    } header: { Text("How do you want to split it?") }
                    if pickMine {
                        Section("Tap what you had") {
                            ForEach(items) { it in
                                Button { if mine.contains(it.id) { mine.remove(it.id) } else { mine.insert(it.id) } } label: {
                                    HStack {
                                        Image(systemName: mine.contains(it.id) ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(mine.contains(it.id) ? tint : .secondary).font(.system(size: 20))
                                        Text(it.name).foregroundStyle(Theme.ink)
                                        Spacer()
                                        Text(Money.format(cur, it.price)).foregroundStyle(.secondary).monospacedDigit()
                                    }
                                }
                            }
                        }
                    }
                    Section { row("Your share", myShare, bold: true) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ground)
            .navigationTitle(step == 0 ? "Your receipt" : "Your share")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(step == 1 ? "Back" : "Cancel") { if step == 1 { withAnimation { step = 0 } } else { dismiss() } }
                }
            }
            .safeAreaInset(edge: .bottom) {
                PrimaryButton(title: shared && step == 0 ? "Next: your share" : "Save") {
                    if shared && step == 0 { withAnimation { step = 1 } } else { save() }
                }
                .disabled(items.isEmpty || (step == 1 && pickMine && mine.isEmpty))
                .padding(.horizontal, Theme.margin).padding(.vertical, 12)
            }
            .sheet(isPresented: $adding) {
                AddReceiptItem(currency: cur, tint: tint) { items.append($0) }
                    .presentationDetents([.height(320)]).presentationCornerRadius(28)
            }
            .onAppear { if !loaded { loaded = true; items = read.items } }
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
            Image(systemName: on ? "largecircle.fill.circle" : "circle").font(.system(size: 22)).foregroundStyle(on ? tint : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Typo.headline).foregroundStyle(Theme.ink)
                Text(sub).font(Typo.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

/// "What did we miss?": one item, its price, save.
struct AddReceiptItem: View {
    let currency: String
    let tint: Color
    var onSave: (ReceiptItem) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var price = ""
    @FocusState private var focus: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add an item").font(Typo.title)
            TextField("What was it?", text: $name).focused($focus)
                .font(Typo.body).padding(14).background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            HStack {
                Text(currency.isEmpty ? "Price" : currency).foregroundStyle(.secondary)
                TextField("0.00", text: $price).keyboardType(.decimalPad)
            }
            .font(Typo.body).padding(14).background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            PrimaryButton(title: "Save") {
                onSave(ReceiptItem(name: name.trimmingCharacters(in: .whitespaces), price: Double(price.replacingOccurrences(of: ",", with: ".")) ?? 0))
                dismiss()
            }
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || Double(price.replacingOccurrences(of: ",", with: ".")) == nil)
        }
        .padding(Theme.margin)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.ground)
        .onAppear { focus = true }
    }
}
