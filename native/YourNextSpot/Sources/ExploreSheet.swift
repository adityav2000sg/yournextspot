import SwiftUI

// MARK: - Recommend's bottom sheet

/// A sheet you drag between three heights. It is always laid out at full height and only slides, and the drag lives in
/// here: a slow pull moves one layer, and never lays out the list or the map again.
struct ExploreSheet<Header: View, Content: View>: View {
    @Binding var detent: ExploreView.Detent
    let full: CGFloat
    var onMove: () -> Void
    let header: Header
    let content: Content
    @State private var drag: CGFloat = 0
    @GestureState private var held = false

    /// How much of the screen the middle height takes.
    /// No more than this: on a small iPhone Apple's mark leaves the map when less of it shows, and Apple requires the mark.
    static var middle: CGFloat { 0.6 }
    private let settle = Weight.settle

    init(detent: Binding<ExploreView.Detent>, full: CGFloat, onMove: @escaping () -> Void,
         @ViewBuilder header: () -> Header, @ViewBuilder content: () -> Content) {
        _detent = detent; self.full = full; self.onMove = onMove
        self.header = header(); self.content = content()
    }

    private var tallest: CGFloat { max(0, full - 8) }
    private func height(_ d: ExploreView.Detent) -> CGFloat {
        switch d {
        case .low: min(170, full * 0.3)
        case .mid: full * Self.middle
        case .high: tallest
        }
    }
    private var shown: CGFloat { min(tallest, max(height(.low), height(detent) - drag)) }

    var body: some View {
        VStack(spacing: 0) {
            header
                .contentShape(Rectangle())
                .gesture(dragging)
                .onTapGesture {
                    onMove()
                    withAnimation(settle) { detent = detent == .low ? .mid : detent == .mid ? .high : .mid }
                }
            Hairline()
            content
                // What hangs below the screen at this height, so the end of the list can still be reached.
                .safeAreaPadding(.bottom, max(0, tallest - height(detent)))
        }
        .frame(height: tallest, alignment: .top)
        .frame(maxWidth: .infinity)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26, style: .continuous)
                .fill(Theme.ground)
                .shadow(color: Ember.shadow.opacity(0.18), radius: 14, y: -2)
                .ignoresSafeArea(edges: .bottom)
        }
        .offset(y: tallest - shown)
        // A drag the system takes away (a call, a notification pull) ends without saying so: settle back.
        .onChange(of: held) { _, on in if !on, drag != 0 { withAnimation(settle) { drag = 0 } } }
    }

    /// Measured against the screen, not the header: the header moves with the drag, and measuring from it made it shake.
    private var dragging: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .updating($held) { _, on, _ in on = true }
            .onChanged { v in drag = v.translation.height }
            .onEnded { v in
                let target = height(detent) - v.predictedEndTranslation.height
                let next = [ExploreView.Detent.low, .mid, .high].min { abs(height($0) - target) < abs(height($1) - target) } ?? .mid
                withAnimation(settle) { detent = next; drag = 0 }
                onMove()
            }
    }
}

// MARK: - Filters: how far, what kind, what cuisine, what price

struct ExploreFilters: View {
    @ObservedObject var m: ExploreModel
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var stop: Double = 2

    static let stops: [Double] = [500, 1000, 1500, 2000, 3000, 5000, 8000, 12_000, 20_000, 40_000]
    static let prices = ["$", "$$", "$$$", "$$$$"]
    static func label(_ m: Double) -> String {
        m < 1000 ? "\(Int((m / 50).rounded()) * 50) m" : "\((m / 1000).formatted(.number.precision(.fractionLength(0...1)))) km"
    }

    private var metres: Double { Self.stops[min(max(Int(stop), 0), Self.stops.count - 1)] }

    /// Yours first, the ones you log most; then the usual ones.
    private var cuisines: [String] {
        var n: [String: Int] = [:]
        for v in store.visits where v.place.experience == .restaurant { if let c = v.place.realCuisine { n[c, default: 0] += 1 } }
        let mine = n.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(8).map(\.key)
        let usual = ["Japanese", "Italian", "Chinese", "Indian", "Thai", "Korean", "Mexican", "French", "Vietnamese", "Spanish", "Greek",
                     "Middle Eastern", "American", "Seafood", "Steak", "Vegetarian"]
        return mine + usual.filter { u in !mine.contains { $0.caseInsensitiveCompare(u) == .orderedSame } }
    }

    /// Tap who's coming: their spots and tastes go into the picks.
    @ViewBuilder private var coming: some View {
        let sharing = store.friends.filter { FriendProfiles.shared.summary($0, store: store).sharing }
        if !sharing.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                EmberTitle(title: String(localized: "Who's coming?"))
                Text(m.withFriends.isEmpty ? String(localized: "Tap a friend to get places that suit you both.") : m.groupLine(.picking))
                    .font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(sharing) { f in
                            FriendPickFace(friend: f, on: m.withFriends.contains { $0.id == f.id }, size: 46) { m.toggle(f) }
                        }
                    }
                    // The faces sit in the middle of wider columns: drawn in by that much, so the first starts on the margin.
                    .padding(.leading, Theme.margin - 6).padding(.trailing, Theme.margin)   // design-ok: as above
                }
                .padding(.horizontal, -Theme.margin)
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    coming
                    VStack(alignment: .leading, spacing: 8) {
                        EmberTitle(title: String(localized: "How far"), count: Self.label(metres))
                        Slider(value: $stop, in: 0...Double(Self.stops.count - 1), step: 1) { editing in if !editing { m.setRadius(metres) } }
                            .tint(Ember.ember)
                            .accessibilityValue(Self.label(metres))
                        let walk = Int((metres / 80).rounded()), car = Int((metres / 350).rounded()) + 3
                        Text(walk <= 60 ? "About \(walk) min on foot, \(car) by car" : "About \(car) min by car")
                            .font(Typo.secondary).foregroundStyle(Ember.ink2)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        EmberTitle(title: String(localized: "What kind"))
                        FlowLayout(spacing: 8) {
                            ForEach(Experience.allCases) { e in chip(e.name, m.text == nil && m.kind == e) { m.setKind(e) } }
                        }
                    }
                    if m.kind == .restaurant {
                        VStack(alignment: .leading, spacing: 12) {
                            EmberTitle(title: String(localized: "Cuisine"))
                            FlowLayout(spacing: 8) {
                                chip(String(localized: "Any"), m.cuisine == nil) { m.setCuisine(nil) }
                                ForEach(cuisines, id: \.self) { c in chip(loc(c), m.cuisine == c) { m.setCuisine(m.cuisine == c ? nil : c) } }
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        EmberTitle(title: String(localized: "Price"))
                        FlowLayout(spacing: 8) {
                            chip(String(localized: "Any"), m.maxPrice == nil) { m.maxPrice = nil }
                            ForEach(1...4, id: \.self) { n in
                                chip(n == 1 ? "$" : String(localized: "Up to \(Self.prices[n - 1])"), m.maxPrice == n) { m.maxPrice = n }
                            }
                        }
                        if m.maxPrice != nil {
                            Text("Shows only spots whose price we know.").font(Typo.secondary).foregroundStyle(Ember.ink2)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 32)
            }
            .safeAreaInset(edge: .bottom) {
                EmberButton(title: String(localized: "Show spots")) { dismiss() }.padding(.horizontal, Theme.margin).padding(.vertical, 12).bottomGround()
            }
            .background(Theme.ground)
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .sensoryFeedback(.selection, trigger: stop)
        }
        .onAppear {
            stop = Double(Self.stops.enumerated().min { abs($0.element - m.radius) < abs($1.element - m.radius) }?.offset ?? 2)
        }
    }

    private func chip(_ t: String, _ on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) { Chip(text: t, selected: on) }.buttonStyle(.pressable).accessibilityAddTraits(on ? .isSelected : [])
    }
}
