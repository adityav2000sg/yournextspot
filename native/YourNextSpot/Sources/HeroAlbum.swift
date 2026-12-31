import SwiftUI

// MARK: - The photos at the top of a spot's page: yours, newest visit first, then the spot's own. Swipe through them; the
// name and the dots stay where they are.

struct HeroPage: Identifiable, Equatable {
    /// The photo's file, or "theirs".
    let id: String
    /// The spot's own photo. It's only ever in memory, so it comes with the page. Nil: one of yours, read from its file.
    let theirs: UIImage?
}

/// What there is to swipe through, and where you are.
struct HeroAlbum {
    let pages: [HeroPage]
    /// Your newest photo, already read, so the page never opens without a picture.
    var first: UIImage?
    @Binding var at: Int
    @Binding var theirsInSight: Bool

    func view(kind: Experience, size: CGSize, words: CGFloat?) -> some View { HeroPager(album: self, kind: kind, size: size, words: words) }

    #if DEBUG
    /// A numbered picture for tests and for looking at the page: nobody's real photo.
    static func madeUp(_ n: Int) -> UIImage {
        let size = n == 0 ? CGSize(width: 1500, height: 1000) : CGSize(width: 900, height: 1200), f = UIGraphicsImageRendererFormat()
        f.scale = 1
        return UIGraphicsImageRenderer(size: size, format: f).image { c in
            UIColor(hue: CGFloat(n % 12) / 12, saturation: 0.45, brightness: 0.75, alpha: 1).setFill()
            c.fill(CGRect(origin: .zero, size: size))
            UIColor(white: 1, alpha: 0.6).setStroke()
            for i in 1..<10 { let y = size.height * CGFloat(i) / 10; let p = UIBezierPath(); p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y)); p.lineWidth = 3; p.stroke() }
            NSAttributedString(string: n == 0 ? "T" : "\(n)", attributes: [.font: UIFont.systemFont(ofSize: 300, weight: .bold), .foregroundColor: UIColor.white]).draw(at: CGPoint(x: size.width / 2 - 90, y: size.height * 0.22))
        }
    }
    #endif
}

private struct HeroPager: View {
    let album: HeroAlbum
    let kind: Experience
    let size: CGSize
    let words: CGFloat?
    @State private var showing: String?
    @State private var touched = false

    /// Which page is nearest, and whether any of the spot's own photo is in sight.
    private struct Where: Equatable { var at: Int, theirs: Bool }

    var body: some View {
        let pages = album.pages, their = pages.firstIndex { $0.theirs != nil }
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(Array(pages.enumerated()), id: \.element.id) { i, p in
                    HeroPicture(page: p, ready: i == 0 ? album.first : nil, near: abs(i - album.at) <= 1, kind: kind, size: size, words: words)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $showing)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .frame(width: size.width, height: size.height)
        .onScrollGeometryChange(for: Where.self) { g in
            let w = max(1, size.width), x = g.contentOffset.x / w
            return Where(at: max(0, min(pages.count - 1, Int(x.rounded()))), theirs: their.map { abs(x - Double($0)) < 0.995 } ?? false)
        } action: { _, new in
            if album.at != new.at { album.at = new.at }
            if album.theirsInSight != new.theirs { album.theirsInSight = new.theirs }
        }
        .onScrollPhaseChange { _, new in if new == .interacting { touched = true } }
        // A photo that arrives in front (the spot's own, when that's your cover) is the one you see, unless you're already swiping.
        .onChange(of: pages.first?.id) { _, id in if !touched { showing = id } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Photo \(album.at + 1) of \(pages.count)")
        .accessibilityIdentifier("spot-photos")
        .accessibilityHidden(pages.count < 2)
        .accessibilityAdjustableAction { way in
            let to = album.at + (way == .increment ? 1 : -1)
            if pages.indices.contains(to) { touched = true; withAnimation(Weight.settle) { showing = pages[to].id } }
        }
    }
}

/// One photo. Yours are read from their files off the main line, and let go of when they're two swipes away.
private struct HeroPicture: View {
    let page: HeroPage
    let ready: UIImage?
    let near: Bool
    let kind: Experience
    let size: CGSize
    let words: CGFloat?
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            LinearGradient(colors: [kind.flat, kind.deep], startPoint: .top, endPoint: .bottom)
            if let shown = page.theirs ?? ready ?? image { LitPhoto(photo: shown, kind: kind, whole: page.theirs != nil, size: size, words: words).transition(.opacity) }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .task(id: near) {
            guard page.theirs == nil, ready == nil else { return }
            guard near else { image = nil; return }
            let file = page.id
            let img = await Task.detached(priority: .userInitiated) { PhotoCache.large(file) }.value
            guard !Task.isCancelled else { return }
            withAnimation(Weight.fade) { image = img }
        }
    }
}

/// Where you are among them: dots, or "3 of 14" when there are too many to count.
struct HeroDots: View {
    let count: Int
    let at: Int
    var body: some View {
        Group {
            if count <= 8 {
                HStack(spacing: 8) { ForEach(0..<count, id: \.self) { i in Circle().fill(Ember.paper.opacity(i == at ? 1 : 0.4)).frame(width: 6, height: 6) } }
                    .animation(Weight.fade, value: at)
            } else {
                Text("\(at + 1) of \(count)").scaledFont(11, .semibold).monospacedDigit().foregroundStyle(Ember.paper)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
