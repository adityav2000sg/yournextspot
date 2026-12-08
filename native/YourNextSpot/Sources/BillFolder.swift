import SwiftUI

// MARK: - The year's recap as the bill at the end of a meal
//
// A burgundy leather bill folder sits on a dark table. Swipe (or tap) and the cover swings open on its spine
// in half a second; inside, your year is a receipt, one "course" per page, each page turning on the same
// hinge. The last page is the total, which is the card you share. Same numbers as WrappedData.

/// A page turning on its left edge. Used for the cover and for every page after it.
private struct Hinge: ViewModifier {
    let angle: Double
    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), anchor: .leading, perspective: 0.45)
            .opacity(abs(angle) >= 89 ? 0 : 1)
    }
}

private enum Bill {
    static let leather = Color(uiColor: UIColor(hex: 0x6B1820))
    static let leatherDeep = Color(uiColor: UIColor(hex: 0x3F0C12))
    static let gold = Color(uiColor: UIColor(hex: 0xD4AF72))
    static let table = Color(uiColor: UIColor(hex: 0x120D0C))
    static let paper = Color(uiColor: UIColor(hex: 0xFBF6EC))
    static let ink = Color(uiColor: UIColor(hex: 0x1E1A16))
    static let red = Color(uiColor: UIColor(hex: 0xA3202B))
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font { .system(size: size, weight: weight, design: .monospaced) }
    static let size = CGSize(width: 320, height: 520)
}

/// The closed folder: stitched leather, gold lettering.
private struct BillCover: View {
    let year: Int
    let name: String
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [Bill.leather, Bill.leatherDeep], startPoint: .topLeading, endPoint: .bottomTrailing))
            // Grain: a faint diagonal sheen, so it reads as leather and not a flat colour.
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [.white.opacity(0.10), .clear, .black.opacity(0.18)], startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Bill.gold.opacity(0.55), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                .padding(12)
            VStack(spacing: 10) {
                Spacer()
                Image("Logo").resizable().scaledToFit().frame(width: 54, height: 54)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Bill.gold.opacity(0.7), lineWidth: 1))
                Text("CHILI").font(.system(size: 40, weight: .bold, design: .serif)).tracking(8)
                Rectangle().fill(Bill.gold.opacity(0.6)).frame(width: 60, height: 1)
                Text("The Bill").font(.system(size: 22, weight: .semibold, design: .serif)).italic()
                Spacer()
                Text(String(year)).font(.system(size: 18, weight: .semibold, design: .serif)).tracking(4)
                if !name.isEmpty { Text("Table for \(name)").font(.system(size: 14, weight: .medium, design: .serif)).opacity(0.85) }
                Spacer().frame(height: 34)
            }
            .foregroundStyle(Bill.gold)
        }
        .frame(width: Bill.size.width, height: Bill.size.height)
        .shadow(color: .black.opacity(0.55), radius: 24, y: 16)
    }
}

/// One receipt page, clipped into the open folder.
private struct ReceiptPage<Content: View>: View {
    let course: String
    let number: Int
    let total: Int
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(course.uppercased()).font(Bill.mono(13, .bold)).tracking(2)
                Spacer()
                Text("\(number)/\(total)").font(Bill.mono(12)).opacity(0.5)
            }
            Dotted().padding(.vertical, 12)
            content()
            Spacer(minLength: 0)
            Dotted().padding(.vertical, 12)
            Text("CHILI · THANK YOU FOR DINING").font(Bill.mono(11, .semibold)).tracking(1.5).opacity(0.45)
                .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Bill.ink)
        .padding(22)
        .frame(width: Bill.size.width - 28, height: Bill.size.height - 28, alignment: .topLeading)
        .background(Bill.paper, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
    }
}

private struct Dotted: View {
    var body: some View {
        Line().stroke(Bill.ink.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [2, 3])).frame(height: 1)
    }
    private struct Line: Shape {
        func path(in r: CGRect) -> Path { Path { $0.move(to: CGPoint(x: 0, y: r.midY)); $0.addLine(to: CGPoint(x: r.maxX, y: r.midY)) } }
    }
}

/// "ITEM ........ 12" on one line.
private struct Item: View {
    let label: String, value: String
    var strong = false
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label.uppercased()).font(Bill.mono(13, strong ? .bold : .medium)).lineLimit(1).minimumScaleFactor(0.7)
            Dotted().frame(maxWidth: .infinity).offset(y: -3)
            Text(value).font(Bill.mono(strong ? 16 : 13, .bold)).lineLimit(1)
        }
        .padding(.vertical, 3)
    }
}

struct BillFolderView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still
    @ObservedObject private var session = Session.shared
    let d: WrappedData
    @State private var cover: Double = 0          // 0 closed, -180 open
    @State private var page = 0
    @State private var turning = false
    @State private var shareImage: UIImage?

    private var opened: Bool { cover <= -179 }
    private var guest: String { (session.user?.displayName ?? "").split(separator: " ").first.map(String.init) ?? "" }

    var body: some View {
        let pages = makePages()
        ZStack {
            RadialGradient(colors: [Color(uiColor: UIColor(hex: 0x2A1E1A)), Bill.table], center: .center, startRadius: 40, endRadius: 520)
                .ignoresSafeArea()

            ZStack(alignment: .leading) {
                // The inside: the folder's back panel with the receipt clipped to it.
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Bill.leatherDeep)
                    .frame(width: Bill.size.width, height: Bill.size.height)
                    .shadow(color: .black.opacity(0.55), radius: 24, y: 16)
                ZStack {
                    ForEach(pages.indices, id: \.self) { i in
                        if i == page {
                            pages[i]
                                .zIndex(Double(-i))   // the page being turned stays on top of the next one
                                .transition(still ? .opacity : .asymmetric(
                                    insertion: .opacity,
                                    removal: .modifier(active: Hinge(angle: -90), identity: Hinge(angle: 0))))
                        }
                    }
                }
                .frame(width: Bill.size.width, height: Bill.size.height)
                // The cover on top, swinging open on its spine.
                BillCover(year: d.year, name: guest)
                    .modifier(Hinge(angle: cover))
                    .allowsHitTesting(!opened)
            }
            .frame(width: Bill.size.width, height: Bill.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 20).onEnded { g in
                if g.translation.width < -40 { next(pages.count) } else if g.translation.width > 40 { back() }
            })
            .onTapGesture { next(pages.count) }

            VStack(spacing: 14) {
                HStack(spacing: 4) {
                    ForEach(0..<pages.count, id: \.self) { i in
                        Capsule().fill(Bill.gold.opacity(opened && i <= page ? 1 : 0.25)).frame(height: 3)
                    }
                }
                HStack {
                    Text(WrappedData.title(d.year)).font(Typo.headline).foregroundStyle(Bill.gold)
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 17, weight: .bold)).foregroundStyle(Bill.gold)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Close")
                }
                Spacer()
                Text(opened ? (page == pages.count - 1 ? "That's the year. Share the bill." : "Swipe for the next course") : "Swipe left to open")
                    .font(Typo.secondary.weight(.semibold)).foregroundStyle(Bill.gold.opacity(0.85))
                    .contentTransition(.opacity)
                    .padding(.bottom, 8)
            }
            .padding(.horizontal, 18).padding(.top, 8)
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: opened)
        .sensoryFeedback(.impact(weight: .light), trigger: page)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Next") { next(pages.count) }
        .accessibilityAction(named: "Previous") { back() }
        .sheet(item: Binding(get: { shareImage.map(IdentifiedImage.init) }, set: { shareImage = $0?.image })) { item in
            ShareLink(item: Image(uiImage: item.image), preview: SharePreview("My \(String(d.year)) on Chili", image: Image(uiImage: item.image))) {
                Label("Share my \(String(d.year)) bill", systemImage: "square.and.arrow.up").font(Typo.headline)
            }
            .presentationDetents([.height(160)])
        }
        .dynamicTypeSize(.large)
    }

    private func next(_ count: Int) {
        guard !turning else { return }
        if !opened {
            turning = true
            withAnimation(still ? .easeInOut(duration: 0.2) : .spring(duration: 0.55, bounce: 0.12)) { cover = -180 } completion: { turning = false }
            return
        }
        guard page < count - 1 else { return }
        withAnimation(still ? .easeInOut(duration: 0.2) : .easeInOut(duration: 0.45)) { page += 1 }
    }

    private func back() {
        guard opened, page > 0 else { return }
        withAnimation(.easeInOut(duration: 0.3)) { page -= 1 }
    }

    // MARK: The courses

    private func makePages() -> [AnyView] {
        var out: [AnyView] = []
        var specs: [(String, AnyView)] = []
        func add<V: View>(_ course: String, @ViewBuilder _ v: () -> V) { specs.append((course, AnyView(v()))) }

        add("Starters") {
            VStack(alignment: .leading, spacing: 6) {
                Text("Your year, itemised.").font(.system(size: 24, weight: .semibold, design: .serif)).padding(.bottom, 10)
                Item(label: "Times out", value: "\(d.visits)")
                Item(label: "Different spots", value: "\(d.spots)")
                Item(label: "New to you", value: "\(d.firstTimers)")
                ForEach(d.split.filter { $0.1 > 0 }, id: \.0) { e in Item(label: e.0.name, value: "\(e.1)") }
                Text(d.firstTimers > d.spots / 2 ? "More new places than old ones. Restless palate." : "You know what you like. The staff know you too.")
                    .font(Bill.mono(12)).opacity(0.6).padding(.top, 12)
            }
        }
        if let c = d.topCuisine {
            add("House special") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Ordered most").font(Bill.mono(12, .semibold)).opacity(0.55)
                    Text(c.name).font(.system(size: 52, weight: .bold, design: .serif)).foregroundStyle(Bill.red).lineLimit(2).minimumScaleFactor(0.5)
                    Item(label: "Meals", value: "\(c.count)")
                    Text("At this point it's a personality trait.").font(Bill.mono(12)).opacity(0.6).padding(.top, 8)
                }
            }
        }
        if let n1 = d.number1 {
            add("The regular") {
                VStack(alignment: .leading, spacing: 10) {
                    PlaceThumb(place: n1.place, size: CGSize(width: 260, height: 150), corner: 8).frame(height: 150).clipped()
                    Text(n1.place.name).font(.system(size: 30, weight: .bold, design: .serif)).lineLimit(2).minimumScaleFactor(0.6)
                    Item(label: "Visits", value: "\(n1.visits)")
                    Item(label: "Verdict", value: n1.rating.word)
                    Text(n1.visits > 1 ? "They should save you a table." : "Once was enough to win you over.").font(Bill.mono(12)).opacity(0.6)
                }
            }
        }
        if !d.cities.isEmpty {
            add("Where you dined") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(d.cities.count == 1 ? "One city, thoroughly eaten." : "\(d.cities.count) cities on the tab.")
                        .font(.system(size: 24, weight: .semibold, design: .serif)).padding(.bottom, 10)
                    ForEach(Array(d.cities.prefix(7).enumerated()), id: \.offset) { _, c in
                        Item(label: "\(c.flag) \(c.name)".trimmingCharacters(in: .whitespaces), value: "\(c.spots)")
                    }
                }
            }
        }
        if let m = d.moment {
            add("Your usual") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Usually booked for").font(Bill.mono(12, .semibold)).opacity(0.55)
                    Text(m.name).font(.system(size: 46, weight: .bold, design: .serif)).lineLimit(1).minimumScaleFactor(0.5)
                    Item(label: "Of your outings", value: "\(m.share)%")
                    if let mo = d.month { Item(label: "Hungriest month", value: mo.name) }
                }
            }
        }
        add("Critic's note") {
            VStack(alignment: .leading, spacing: 10) {
                Text(d.critic).font(.system(size: 38, weight: .bold, design: .serif)).foregroundStyle(Bill.red).lineLimit(2).minimumScaleFactor(0.6)
                Item(label: "Obsessed", value: "\(d.obsessed)")
                if let c = d.crew { Item(label: "Usually with", value: c.name) }
                Text(d.obsessed == 0 ? "Nothing made you Obsessed. Next year, surely." : "They should frame that.").font(Bill.mono(12)).opacity(0.6).padding(.top, 6)
            }
        }
        add("Total") {
            VStack(alignment: .leading, spacing: 6) {
                Item(label: "Spots", value: "\(d.spots)", strong: true)
                Item(label: "Cities", value: "\(d.cities.count)", strong: true)
                Item(label: "Obsessed", value: "\(d.obsessed)", strong: true)
                Dotted().padding(.vertical, 8)
                HStack(alignment: .firstTextBaseline) {
                    Text("TOTAL").font(Bill.mono(18, .bold))
                    Spacer()
                    Text("\(d.visits) meals").font(Bill.mono(22, .bold)).foregroundStyle(Bill.red)
                }
                Text("Service included. Tip your friends with a recommendation.").font(Bill.mono(12)).opacity(0.6).padding(.top, 8)
                Spacer(minLength: 14)
                Button {
                    let r = ImageRenderer(content: WrappedSummaryCard(d: d).frame(width: 360, height: 640))
                    r.scale = 3
                    shareImage = r.uiImage
                } label: {
                    Label("Share the bill", systemImage: "square.and.arrow.up").font(Typo.headline)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .foregroundStyle(.white).background(Bill.leather, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.pressable)
            }
        }
        for (i, s) in specs.enumerated() {
            out.append(AnyView(ReceiptPage(course: s.0, number: i + 1, total: specs.count) { s.1 }))
        }
        return out
    }
}
