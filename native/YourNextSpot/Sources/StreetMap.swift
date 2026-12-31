import SwiftUI
import MapKit

// MARK: - A spot with no photo: the street it's on
//
// Apple's map of that corner, tilted, with the pin that stands for the spot everywhere else. The map ends where the words
// begin, with a clean edge: Apple's name is at its foot and has to be seen, so nothing is ever laid over it or faded there.
// Until it's drawn, and when it can't be (no signal), the same ground with the same pin is there, so nothing jumps.
// Squares too small for a map get the pin alone.

extension Place {
    /// We know where it is, so its street can be shown.
    var hasStreet: Bool { (lat != 0 || lng != 0) && CLLocationCoordinate2DIsValid(coordinate) }
}

extension EnvironmentValues {
    /// Pictures that get saved or sent, and full-screen art with shade over its foot, keep the kind's light instead of a map.
    @Entry var noStreet = false
}

/// The street up where a photo would be is drawn: a page that waits for its picture can be shown.
struct StreetDrawn: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// The street is up where a photo would be, so a page needn't show the same corner twice.
struct StreetUp: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

struct StreetMap: View {
    let place: Place
    /// Covered at the top: the clock and the page's buttons.
    var topInset: CGFloat = 0
    /// The page's own pull-down, for a map at the top of a page.
    var stretching = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var scale
    /// With whose it is and which look, so a row that's used again never shows the last one's street.
    @State private var drawn: (of: String, picture: StreetArt.Picture)?

    var body: some View {
        GeometryReader { g in
            let size = CGSize(width: g.size.width.rounded(), height: g.size.height.rounded())
            let pin: CGFloat = size.width < 220 || size.height < 90 ? 36 : topInset > 0 ? 54 : 44
            let foot = StreetArt.foot(height: size.height, top: topInset, pin: StandingPin.height(pin))
            let want = "\(place.id)|\(place.lat)|\(place.lng)|\(scheme == .dark)"
            let shown = drawn?.of == want ? drawn?.picture : StreetArt.shared.ready(place, size, dark: scheme == .dark)
            let at = shown.map { CGPoint(x: $0.pin.x * size.width, y: $0.pin.y * size.height) } ?? CGPoint(x: size.width / 2, y: foot)
            ZStack {
                Theme.ground
                Ember.wash
                if let shown {
                    // A picture made for another height (the name just took a second line) fills this one until its own is here.
                    Image(uiImage: shown.image).resizable().frame(width: size.width, height: size.height).transition(.opacity)
                }
                if topInset > 0, let land = shown?.land {
                    // Street names pass under the clock: gone by there, back by the buttons. In the map's own colour, so the map
                    // seems to run on to the top of the screen rather than stop under a band.
                    LinearGradient(stops: [.init(color: land.opacity(0.98), location: 0), .init(color: land.opacity(0.96), location: 0.5), .init(color: land.opacity(0.6), location: 0.75),
                                           .init(color: land.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 110).frame(maxHeight: .infinity, alignment: .top)
                }
                StandingPin(face: .been(place.experience), size: pin).position(x: at.x, y: at.y - StandingPin.height(pin) / 2)
            }
            .frame(width: size.width, height: size.height)
            .stretches(height: stretching ? size.height : nil, from: .bottomLeading)   // where Apple's name is: it stays on screen
            .preference(key: StreetUp.self, value: true)
            .preference(key: StreetDrawn.self, value: shown != nil)
            .task(id: "\(want)|\(Int(size.width))x\(Int(size.height))") {
                guard size.width > 40, size.height > 40 else { return }
                // The words under it settle first, so one map is drawn and not two.
                if StreetArt.shared.ready(place, size, dark: scheme == .dark) == nil { try? await Task.sleep(for: .milliseconds(120)) }
                for wait in [2.0, 8, 0] {
                    if Task.isCancelled { return }
                    if let p = await StreetArt.shared.picture(place, size, foot: foot, pin: StandingPin.height(pin), page: topInset > 0, dark: scheme == .dark, scale: scale) {
                        if !Task.isCancelled { withAnimation(Weight.fade) { drawn = (want, p) } }
                        return
                    }
                    if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                }
            }
            #if DEBUG
            .overlay { if Launch.has("-streetSeen") { Text(verbatim: shown == nil ? "Street waiting" : "Street drawn \(Int(at.x)) \(Int(at.y)) \(Int(size.width)) \(Int(size.height))").font(.system(size: 11)).opacity(0.02).accessibilityIdentifier("street") } }
            #endif
        }
        .accessibilityHidden(!Launch.has("-streetSeen"))
        .allowsHitTesting(false)
    }
}

/// A square with no photo: the pin that marks it on every map.
struct PinTile: View {
    let kind: Experience
    var body: some View {
        GeometryReader { g in
            let s = min(48, max(14, min(g.size.width, g.size.height) * 0.57))
            ZStack { Ember.wash; StandingPin(face: .been(kind), size: s) }.frame(width: g.size.width, height: g.size.height)
        }
        .accessibilityHidden(true)
    }
}

/// Draws the maps, two at a time, and keeps them only while the app is open: Apple's own store of maps makes a second one quick.
@MainActor final class StreetArt {
    static let shared = StreetArt()
    final class Picture {
        let image: UIImage
        /// Where the spot is on it, 0 to 1 each way.
        let pin: CGPoint
        /// The colour most of its top is: the land there, or the water.
        let land: Color
        init(image: UIImage, pin: CGPoint) { self.image = image; self.pin = pin; land = Self.most(image) }

        private static func most(_ i: UIImage) -> Color {
            let w = 44, h = 24
            var px = [UInt8](repeating: 0, count: w * h * 4)
            guard let all = i.cgImage, let top = all.cropping(to: CGRect(x: 0, y: 0, width: CGFloat(all.width), height: min(CGFloat(all.height), 110 * i.scale))),
                  let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return Theme.ground }
            c.draw(top, in: CGRect(x: 0, y: 0, width: w, height: h))
            // Alike colours counted together, and the middle of the biggest lot: roads and names are few beside the land.
            var lots: [Int: (n: Int, r: Int, g: Int, b: Int)] = [:]
            for k in stride(from: 0, to: px.count, by: 4) {
                let r = Int(px[k]), g = Int(px[k + 1]), b = Int(px[k + 2])
                let key: Int = (r / 12) * 65_536 + (g / 12) * 256 + b / 12
                var lot = lots[key] ?? (0, 0, 0, 0)
                lot.n += 1; lot.r += r; lot.g += g; lot.b += b
                lots[key] = lot
            }
            guard let big = lots.values.max(by: { ($0.n, $0.r) < ($1.n, $1.r) }) else { return Theme.ground }
            let n = Double(big.n) * 255
            return Color(.sRGB, red: Double(big.r) / n, green: Double(big.g) / n, blue: Double(big.b) / n)
        }
    }
    private let kept = NSCache<NSString, Picture>()
    private var busy = 0
    private var line: [CheckedContinuation<Void, Never>] = []
    private init() { kept.totalCostLimit = 40_000_000 }

    private static func key(_ p: Place, _ size: CGSize, _ dark: Bool) -> NSString {
        String(format: "%.5f,%.5f|%dx%d|%d", p.lat, p.lng, Int(size.width), Int(size.height), dark ? 1 : 0) as NSString
    }
    func ready(_ p: Place, _ size: CGSize, dark: Bool) -> Picture? { kept.object(forKey: Self.key(p, size, dark)) }

    /// Where the pin's foot goes: the pin in the middle of what's in sight, and clear of Apple's name.
    static func foot(height: CGFloat, top: CGFloat, pin: CGFloat) -> CGFloat {
        max(pin + 4, min(height - 24, top + (height - top) / 2 + pin * 0.45))
    }

    func picture(_ p: Place, _ size: CGSize, foot: CGFloat, pin: CGFloat, page: Bool, dark: Bool, scale: CGFloat) async -> Picture? {
        #if DEBUG
        if Launch.has("-noStreet") { return nil }
        #endif
        guard p.hasStreet else { return nil }
        let key = Self.key(p, size, dark)
        if let hit = kept.object(forKey: key) { return hit }
        if busy >= 2 { await withCheckedContinuation { line.append($0) } } else { busy += 1 }
        defer { if line.isEmpty { busy -= 1 } else { line.removeFirst().resume() } }
        if Task.isCancelled { return nil }
        if let hit = kept.object(forKey: key) { return hit }   // drawn while we stood in line

        // Moved up the street, so the spot sits lower than the middle. Where it really landed is asked of the picture.
        // A card sees a little further than a page: near enough for one wide road to fill it, it could be anywhere.
        let near: CGFloat = page ? max(280, min(520, size.height * 2)) : max(380, min(640, size.height * 3.4)), tilt = 52.0, turn = 24.0
        let lean: Double = tilt * Double.pi / 180, half: Double = tan(15 * Double.pi / 180)
        // Apple leaves its name off a map this small, so a bigger one is drawn and cut down to its lower left corner,
        // where the name is. The camera moves up and to the right by as much, so the spot stays where it was wanted.
        let whole = CGSize(width: max(size.width, 350), height: max(size.height, 200))
        let far: CGFloat = near * whole.height / size.height
        // Ground nearer the camera is drawn bigger, so the way down the picture is worked out with that in it.
        let down: Double = Double(foot + whole.height - size.height - whole.height / 2), lens: Double = Double(whole.height) / 2 / half
        var ahead: Double = down * Double(far) / (lens * cos(lean) + down * sin(lean))
        var aside: Double = Double(whole.width - size.width) / 2 * (Double(far) - ahead * sin(lean)) / lens
        for go in 0..<3 {
            // Twice where it's wanted, the second time put right by how far off the first one was. Then straight at the spot.
            let straight = go == 2, drawn = straight ? size : whole
            if straight && whole != size { break }
            let o = MKMapSnapshotter.Options()
            o.size = drawn
            o.traitCollection = UITraitCollection { $0.userInterfaceStyle = dark ? .dark : .light; $0.displayScale = min(3, scale) }
            let look = MKStandardMapConfiguration(elevationStyle: .realistic)
            look.pointOfInterestFilter = .excludingAll
            o.preferredConfiguration = look
            let centre = straight ? p.coordinate : Self.moved(Self.moved(p.coordinate, by: ahead, towards: turn), by: aside, towards: turn + 90)
            o.camera = MKMapCamera(lookingAtCenter: centre, fromDistance: Double(straight ? near : far), pitch: tilt, heading: turn)
            guard let s = try? await MKMapSnapshotter(options: o).start() else { return nil }
            let landed = s.point(for: p.coordinate)
            let at = CGPoint(x: landed.x, y: landed.y - (drawn.height - size.height))
            let fits = at.x > pin * 0.5 && at.x < size.width - pin * 0.5 && at.y > pin && at.y < size.height - 16
            // On a low card a pin a little out of place is better than no street, as long as it's on it.
            let close = go == 1 && whole != size && at.x > 0 && at.x < size.width && at.y > pin * 0.6 && at.y < size.height - 8
            guard fits || close || straight else {
                let low = Double(landed.y - whole.height / 2), left = Double(whole.width / 2 - landed.x)
                if down > 1, low > 1 { ahead *= min(2, max(0.3, down / low)) }
                if aside > 1, left > 1 { aside *= min(2, max(0.3, Double(whole.width - size.width) / 2 / left)) }
                continue
            }
            let made = Picture(image: Self.corner(s.image, size), pin: fits || close ? CGPoint(x: at.x / size.width, y: at.y / size.height) : CGPoint(x: 0.5, y: 0.5))
            kept.setObject(made, forKey: key, cost: Int(size.width * size.height * scale * scale * 4))
            return made
        }
        return nil
    }

    /// The lower left corner of a map, this big.
    private static func corner(_ i: UIImage, _ size: CGSize) -> UIImage {
        guard i.size != size, let whole = i.cgImage else { return i }
        let tall = size.height * i.scale
        guard let cut = whole.cropping(to: CGRect(x: 0, y: CGFloat(whole.height) - tall, width: size.width * i.scale, height: tall)) else { return i }
        return UIImage(cgImage: cut, scale: i.scale, orientation: i.imageOrientation)
    }

    private static func moved(_ c: CLLocationCoordinate2D, by m: Double, towards heading: Double) -> CLLocationCoordinate2D {
        let h: Double = heading * Double.pi / 180, degree: Double = 111_320
        let wide: Double = degree * max(0.05, cos(c.latitude * Double.pi / 180))
        return CLLocationCoordinate2D(latitude: c.latitude + m * cos(h) / degree, longitude: c.longitude + m * sin(h) / wide)
    }
}
