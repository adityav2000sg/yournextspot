import SwiftUI

// MARK: - What you ordered, dish by dish: a name, how many, and whether it's a favourite.
// Stored as answers["dishes"] (JSON [{name, qty, star?}]; "star" only when true), with answers["order"] kept as a readable line for older builds
// and the export: "Iced latte ×1, Chorizo, eggs and avo ×1".

extension [OrderItem] {
    /// The dishes with a bill's added: what's there stays, a dish that's there already isn't doubled, and an earlier
    /// photo's own dishes make way for the new one, unless they were changed or starred since. Says which came from this bill.
    func adding(bill new: [OrderItem], instead earlier: [OrderItem]) -> (all: [OrderItem], new: [OrderItem]) {
        let kept = filter { !earlier.contains($0) }
        let had = Set(kept.map { PlainQuery.fold($0.name.trimmingCharacters(in: .whitespaces)) })
        let new = new.filter { !had.contains(PlainQuery.fold($0.name.trimmingCharacters(in: .whitespaces))) }
        return (kept + new, new)
    }
}

struct OrderItem: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var qty: Int = 1
    /// A favourite: its own part of "What you order" on Passport, first on the place's page, and marked on the visit, for friends too.
    var star = false
    private enum CodingKeys: String, CodingKey { case name, qty, star }
    init(name: String, qty: Int = 1, star: Bool = false) { self.name = name; self.qty = qty; self.star = star }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        qty = max(1, (try? c.decode(Int.self, forKey: .qty)) ?? 1)
        // Older dishes have no "star"; anything odd there reads as not starred.
        star = (try? c.decodeIfPresent(Bool.self, forKey: .star)) ?? false
    }
    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(qty, forKey: .qty)
        if star { try c.encode(true, forKey: .star) }
    }
    /// "2× Iced latte"
    var label: String { qty > 1 ? "\(qty)× \(name)" : name }

    static func encode(_ items: [OrderItem]) -> String? {
        let clean = items.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !clean.isEmpty, let d = try? JSONEncoder().encode(clean) else { return nil }
        return String(decoding: d, as: UTF8.self)
    }
    static func decode(_ s: String?) -> [OrderItem]? {
        guard let s, let d = s.data(using: .utf8), let items = try? JSONDecoder().decode([OrderItem].self, from: d) else { return nil }
        return items
    }
    /// The readable line older builds and the export read.
    static func text(_ items: [OrderItem]) -> String { items.map { "\($0.name) ×\($0.qty)" }.joined(separator: ", ") }

    /// Text from before dishes were itemised: one dish per line or semicolon. Commas stay inside a dish
    /// ("Chorizo, eggs and avo" is one plate).
    static func legacy(_ s: String?) -> [OrderItem] {
        // The readable line this build writes, "Iced latte ×2, Chorizo, eggs and avo ×1": every dish ends in ×N.
        if let s, s.range(of: #" ×\d{1,2}$"#, options: .regularExpression) != nil,
           let re = try? NSRegularExpression(pattern: #"(.+?) ×(\d{1,2})(?:, |$)"#) {
            let ns = s as NSString
            let found = re.matches(in: s, range: NSRange(location: 0, length: ns.length))
            if found.map(\.range.length).reduce(0, +) == ns.length {
                return found.map { OrderItem(name: ns.substring(with: $0.range(at: 1)).trimmingCharacters(in: .whitespaces),
                                             qty: max(1, Int(ns.substring(with: $0.range(at: 2))) ?? 1)) }
            }
        }
        return (s ?? "").split(whereSeparator: { ";\n".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            .map { piece in
                // "2× Iced latte" or "2x Iced latte" back into a quantity.
                if let r = piece.range(of: #"^(\d{1,2})\s*[×x]\s+"#, options: .regularExpression), let n = Int(piece[r].filter(\.isNumber)) {
                    return OrderItem(name: String(piece[r.upperBound...]), qty: max(1, n))
                }
                // "Iced latte ×2" (the readable line this build writes, if it's all there is).
                if let r = piece.range(of: #"\s+×(\d{1,2})$"#, options: .regularExpression), let n = Int(piece[r].filter(\.isNumber)) {
                    return OrderItem(name: String(piece[..<r.lowerBound]), qty: max(1, n))
                }
                return OrderItem(name: piece)
            }
    }
}

extension Visit {
    /// What you had, dish by dish.
    var orderItems: [OrderItem] { OrderItem.decode(answers["dishes"]) ?? OrderItem.legacy(order) }
}

/// The order, as rows: dish name, a ×1 stepper on the right, and Add a dish under them.
struct DishListEditor: View {
    @Binding var items: [OrderItem]
    var placeholder: String
    var tint: Color = Ember.ember
    /// Friends can open this visit, so they see its favourites.
    var friendsSee = false
    /// A dish went in and the field is ready for the next: the page keeps it in view.
    var onNext: () -> Void = {}
    /// Each letter of a dish that isn't on the list yet.
    var onTyping: (String) -> Void = { _ in }
    static let nextField = "dish.next"
    @State private var draft = ""
    /// Goes up when the field is emptied from outside it.
    @State private var emptied = 0
    @State private var next = 0
    @FocusState private var focus: UUID?


    /// What the star is for, and once it's on, where that dish turns up ("I would never know how that would contribute to
    /// my passport", Boss, 2 Jan 2027).
    private var starLine: String {
        let stars = items.filter { $0.star && !$0.name.isEmpty }.map(\.name)
        if stars.isEmpty { return String(localized: "Tap the star on a dish to make it a favourite.") }
        if stars.count > 1 {
            return friendsSee ? String(localized: "Your favourites are in your Passport, under What you order. Friends see them on your visit.")
                : String(localized: "Your favourites are in your Passport, under What you order.")
        }
        return friendsSee ? String(localized: "\(stars[0]) is a favourite. It's in your Passport, under What you order, and friends see it on your visit.")
            : String(localized: "\(stars[0]) is a favourite. It's in your Passport, under What you order.")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            rows
            if !items.isEmpty {
                Text(starLine)
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity).accessibilityIdentifier("dish.star")
            }
        }
        .animation(Weight.fade, value: items.isEmpty)
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach($items) { $item in
                // Each row hugs its text: a long dish wraps to three lines at most, never a tall empty box.
                HStack(alignment: .center, spacing: 12) {
                    // The words set the height, not the field: a field is measured before it knows its width, so a saved
                    // dish opened twice as tall, and the first tap on Add a dish only made it snap back.
                    Text(item.name.isEmpty ? " " : item.name)
                        .font(Typo.body).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .hidden().accessibilityHidden(true)
                        .overlay(alignment: .leading) {
                            TextField("Dish", text: $item.name, axis: .vertical)
                                .lineLimit(1...3)
                                .font(Typo.body).foregroundStyle(Theme.ink)
                                .focused($focus, equals: item.id)
                        }
                    starToggle($item)
                    qtyControl($item).fixedSize()
                }
                .frame(minHeight: 44)
                .padding(.horizontal, 16).padding(.vertical, 8)
                Hairline().padding(.leading, 16)
            }
            HStack(spacing: 12) {
                Image(systemName: "plus.circle.fill").scaledFont(20, cap: 1.35).foregroundStyle(tint)
                // UIKit's field, so Return adds the dish and the keyboard stays up for the next one.
                // The hint wraps: a field on its own cuts a long one short with dots.
                let hint = items.isEmpty ? placeholder : String(localized: "Add a dish")
                ZStack(alignment: .leading) {
                    if draft.isEmpty {
                        Text(hint).font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                    KeepTypingField(placeholder: "", text: $draft, emptied: emptied, tint: UIColor(tint), onReturn: { if add($0) { next += 1 } }, onEnd: { add($0) })
                        .accessibilityLabel(hint)
                }
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                if !draft.trimmingCharacters(in: .whitespaces).isEmpty {
                    Button("Add") { let name = draft; draft = ""; emptied += 1; if add(name) { next += 1 } }
                        .font(Typo.headline).foregroundStyle(tint)
                        .sensoryFeedback(.selection, trigger: items.count)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .id(Self.nextField)
        }
        .quiet(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
        .animation(Weight.fade, value: items.count)
        .onChange(of: next) { _, _ in onNext() }
        .onChange(of: draft) { _, d in onTyping(d) }
    }

    /// Marks a dish as a favourite: an outline star when off, filled ember when on.
    private func starToggle(_ item: Binding<OrderItem>) -> some View {
        let on = item.wrappedValue.star
        return Button {
            withAnimation(Weight.fade) { item.wrappedValue.star.toggle() }
        } label: {
            ZStack {
                Image(systemName: "star").scaledFont(17, .semibold, cap: 1.35).foregroundStyle(Ember.ink3).opacity(on ? 0 : 1)
                Image(systemName: "star.fill").scaledFont(17, .semibold, cap: 1.35).foregroundStyle(Ember.ember).opacity(on ? 1 : 0)
            }
            .frame(width: 36, height: 36).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Favourite dish")
        .accessibilityValue(on ? "On" : "Off")
        .accessibilityAddTraits(on ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: on)
    }

    private func qtyControl(_ item: Binding<OrderItem>) -> some View {
        HStack(spacing: 4) {
            Button {
                if item.wrappedValue.qty > 1 { item.wrappedValue.qty -= 1 }
                else { let id = item.wrappedValue.id; withAnimation(Weight.fade) { items.removeAll { $0.id == id } } }
            } label: {
                Image(systemName: item.wrappedValue.qty > 1 ? "minus" : "xmark").scaledFont(12, .bold, cap: 1.35)
                    .frame(width: 30, height: 30).contentShape(Rectangle()).tapTarget()
            }
            .accessibilityLabel(item.wrappedValue.qty > 1 ? "One less" : "Remove \(item.wrappedValue.name)")
            Text("×\(item.wrappedValue.qty)").font(.system(.subheadline, weight: .semibold).monospacedDigit())
                .frame(minWidth: 28).contentTransition(.numericText())
            Button { item.wrappedValue.qty = min(20, item.wrappedValue.qty + 1) } label: {
                Image(systemName: "plus").scaledFont(12, .bold, cap: 1.35).frame(width: 30, height: 30).contentShape(Rectangle()).tapTarget()
            }
            .accessibilityLabel("One more")
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.ink)
        .background(Theme.ink.opacity(0.06), in: Capsule())
        .sensoryFeedback(.selection, trigger: item.wrappedValue.qty)
    }

    @discardableResult private func add(_ typed: String) -> Bool {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return false }
        if let i = items.firstIndex(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { items[i].qty += 1 }
        else { items.append(OrderItem(name: name)) }
        return true
    }
}

/// "Add your own": a chip that opens into a field; what you type becomes a chip of its own.
struct AddOwnChip: View {
    var onAdd: (String) -> Void
    @State private var open = false
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if open {
                TextField("Your words", text: $text)
                    .font(.system(.subheadline, weight: .semibold))
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(commit)
                    .frame(minWidth: 120)
                    .padding(.horizontal, 16).frame(minHeight: 34)
                    .background(Capsule().strokeBorder(Ember.ink, lineWidth: 1.5))
                    .onAppear { focused = true }
                    .onChange(of: focused) { _, f in if !f { commit() } }
            } else {
                Button { withAnimation(Weight.fade) { open = true } } label: {
                    Label("Add your own", systemImage: "plus")
                        .font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink)
                        .padding(.horizontal, 16).frame(minHeight: 34)
                        .quiet(Capsule())
                }
                .buttonStyle(.pressable)
                .sensoryFeedback(.selection, trigger: open)
            }
        }
    }

    private func commit() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { onAdd(String(t.prefix(40))) }
        text = ""
        withAnimation(Weight.fade) { open = false }
    }
}

/// Words people added themselves on "What was it?", remembered so they're offered again next time.
enum OwnWords {
    private static let key = "log.ownOccasions"
    static var occasions: [String] { UserDefaults.standard.stringArray(forKey: key) ?? [] }
    static func addOccasion(_ w: String) {
        var all = occasions.filter { $0.caseInsensitiveCompare(w) != .orderedSame }
        all.insert(w, at: 0)
        UserDefaults.standard.set(Array(all.prefix(12)), forKey: key)
    }
}

/// A one-line field where Return doesn't end typing: it hands the text over and stays ready for the next.
/// Leaving the field (tapping elsewhere) hands over whatever was typed too.
struct KeepTypingField: UIViewRepresentable {
    let placeholder: String
    /// What's in the field, for the page to read. The field itself is the truth: a redraw never writes over what's being typed.
    @Binding var text: String
    var emptied = 0
    var tint: UIColor
    var onReturn: (String) -> Void
    var onEnd: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextField {
        let f = UITextField()
        f.text = text
        f.font = .preferredFont(forTextStyle: .body)
        f.adjustsFontForContentSizeCategory = true
        f.autocapitalizationType = .sentences
        f.returnKeyType = .next
        f.tintColor = tint
        f.delegate = context.coordinator
        f.setContentHuggingPriority(.defaultLow, for: .horizontal)
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        f.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        return f
    }

    func updateUIView(_ f: UITextField, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.emptied != emptied { context.coordinator.emptied = emptied; f.text = "" }
        if f.placeholder != placeholder { f.placeholder = placeholder }
        // The examples in it don't say what it's for.
        f.accessibilityLabel = String(localized: "Add a dish")
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: KeepTypingField
        var emptied: Int
        init(_ parent: KeepTypingField) { self.parent = parent; emptied = parent.emptied }
        @objc func changed(_ f: UITextField) { parent.text = f.text ?? "" }
        func textFieldShouldReturn(_ f: UITextField) -> Bool {
            handOver(f, to: parent.onReturn)
            return false
        }
        func textFieldDidEndEditing(_ f: UITextField) {
            handOver(f, to: parent.onEnd)
        }
        private func handOver(_ f: UITextField, to take: (String) -> Void) {
            let typed = f.text ?? ""
            f.text = ""
            parent.text = ""
            take(typed)
        }
    }
}
