import MapKit
import SwiftUI

// MARK: - Pins that stand on their spot
//
// A round head in the kind's colour on a foot, the foot's tip on the place itself, and a small shadow lying on the ground.
// Each look is drawn once and kept as one flat picture: a live blur or shadow on every pin made the map stutter.
// Put it on a map with `anchor: .bottom`.

struct StandingPin: View {
    enum Face: Hashable {
        /// You've been, or it's on your hit list.
        case been(Experience), want(Experience)
        /// Several spots too close together to tell apart.
        case count(Int)
        /// Paper, for a face or a picture laid over the head.
        case paper
    }
    let face: Face
    var size: CGFloat = 30
    /// How big it's drawn, still standing on the same spot: a picked pin grows from its foot. Its room on the map stays `size`.
    var grown: CGFloat? = nil
    var photo: UIImage? = nil
    /// Which photo, so its picture is kept too.
    var photoKey = ""
    @Environment(\.colorScheme) private var scheme

    static func height(_ size: CGFloat) -> CGFloat { size * 1.24 }

    var body: some View {
        let big = grown ?? size, k = size / big
        let art = PinArt.shared.picture(face, big, dark: scheme == .dark, photo: photo, key: photoKey)
        Image(uiImage: art).resizable()
            .frame(width: art.size.width * k, height: art.size.height * k)
            .frame(width: size, height: Self.height(size), alignment: .top)
            .offset(y: -PinArt.above * k)
            .scaleEffect(big / size, anchor: .bottom)
            .contentShape(Rectangle())
    }
}

/// One of your places on a map. With `photo`, its picture is the pin's face once there is a real one; until then, and
/// for a place with none, the kind's mark.
struct PlacePin: View {
    let place: Place
    var want = false
    var size: CGFloat = 30
    var photo = false
    /// The one whose card is up.
    var picked = false
    private static let cut = CGSize(width: 180, height: 180)
    /// With whose it is: the map hands a pin that's leaving to the next place, state and all.
    @State private var picture: (of: String, image: UIImage)?
    var body: some View {
        let shown = (photo || picked) && picture?.of == place.id ? picture?.image : nil
        StandingPin(face: want ? .want(place.experience) : .been(place.experience), size: size,
                    grown: picked ? 58 : shown == nil ? size : max(40, size), photo: shown, photoKey: place.id)
            .animation(Weight.settle, value: picked)
            .task(id: photo || picked ? place.id : "") {
                guard photo || picked, picture?.of != place.id else { return }
                let img = await PlaceImages.shared.image(for: place, size: Self.cut)
                if let img, !Task.isCancelled { withAnimation(Weight.fade) { picture = (place.id, img) } }
            }
    }
}

@MainActor
final class PinArt {
    static let shared = PinArt()
    /// Room for the outline over the head and the shadow under the foot.
    static let above: CGFloat = 2
    private static let below: CGFloat = 8
    private let kept = NSCache<NSString, UIImage>()
    private init() { kept.countLimit = 200 }

    func picture(_ face: StandingPin.Face, _ s: CGFloat, dark: Bool, photo: UIImage?, key: String) -> UIImage {
        let id = "\(face)|\(s)|\(dark)|\(photo == nil ? "" : key + String(ObjectIdentifier(photo!).hashValue))" as NSString
        if let hit = kept.object(forKey: id) { return hit }
        let made = draw(face, s, dark, photo)
        kept.setObject(made, forKey: id)
        return made
    }

    private func draw(_ face: StandingPin.Face, _ s: CGFloat, _ dark: Bool, _ photo: UIImage?) -> UIImage {
        let paper = UIColor(Ember.paper), ink = UIColor(Theme.inkOnLight)
        let h = StandingPin.height(s), r = s / 2, wide = s * 2
        let body: UIColor, inner: UIColor, mark: UIColor
        var line = paper
        switch face {
        case .been(let e): (body, inner, mark) = (UIColor(e.flat), UIColor(e.flat), paper)
        case .want(let e): (body, inner, mark) = (UIColor(e.flat), paper, UIColor(e.flat))
        case .count: (body, inner, mark) = dark ? (paper, paper, ink) : (ink, ink, paper); if dark { line = ink }
        case .paper: (body, inner, mark) = (paper, paper, ink); line = ink.withAlphaComponent(0.55)
        }
        let format = UIGraphicsImageRendererFormat.preferred()
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: wide, height: h + Self.above + Self.below), format: format).image { c in
            let g = c.cgContext
            g.translateBy(x: r, y: Self.above)
            // Its shadow, lying on the ground behind it.
            g.saveGState()
            g.translateBy(x: r + s * 0.16, y: h - s * 0.03)
            g.rotate(by: -0.24)
            g.scaleBy(x: 1, y: 0.3)
            let shade = CGGradient(colorsSpace: nil, colors: [UIColor.black.withAlphaComponent(dark ? 0.6 : 0.38).cgColor, UIColor.black.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])
            if let shade { g.drawRadialGradient(shade, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: s * 0.46, options: []) }
            g.restoreGState()

            let p = UIBezierPath(), tip = CGPoint(x: r, y: h)
            let turn = acos(0.4)   // where the round head runs into the foot
            func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r + x * r, y: y * r) }
            p.move(to: tip)
            p.addCurve(to: at(-0.4, 1 + sin(turn)), controlPoint1: at(-0.12, 2.34), controlPoint2: at(-0.29, 1.965))
            p.addArc(withCenter: CGPoint(x: r, y: r), radius: r, startAngle: .pi - turn, endAngle: 2 * .pi + turn, clockwise: true)
            p.addCurve(to: tip, controlPoint1: at(0.29, 1.965), controlPoint2: at(0.12, 2.34))
            p.close()
            p.lineJoinStyle = .round
            body.setFill(); p.fill()
            line.setStroke(); p.lineWidth = 1.5; p.stroke()

            var rim: CGFloat = 0
            if photo != nil { rim = 2.5 } else if case .want = face { rim = 2.5 }
            let head = UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: s, height: s).insetBy(dx: rim, dy: rim))
            if rim > 0 { inner.setFill(); head.fill() }
            if let photo, photo.size.width > 0, photo.size.height > 0 {
                g.saveGState()
                head.addClip()
                let k = max(s / photo.size.width, s / photo.size.height), w = photo.size.width * k, t = photo.size.height * k
                photo.draw(in: CGRect(x: (s - w) / 2, y: (s - t) / 2, width: w, height: t))
                g.restoreGState()
                return
            }
            switch face {
            case .been(let e), .want(let e):
                let side = s * 0.5
                guard let icon = UIImage(systemName: e.icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: side))?.withTintColor(mark, renderingMode: .alwaysOriginal) else { return }
                let k = min(side / icon.size.width, side / icon.size.height), w = icon.size.width * k, t = icon.size.height * k
                icon.draw(in: CGRect(x: r - w / 2, y: r - t / 2, width: w, height: t))
            case .count(let n):
                let word = "\(n)" as NSString
                let font = UIFont.systemFont(ofSize: s * (n > 999 ? 0.3 : n > 99 ? 0.36 : 0.45), weight: .bold)
                let look: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: mark], box = word.size(withAttributes: look)
                word.draw(at: CGPoint(x: r - box.width / 2, y: r - box.height / 2), withAttributes: look)
            case .paper: break
            }
        }
    }
}

// MARK: - The lean

/// Down among the streets the full map leans back, so buildings stand up; from further out it looks straight down.
/// Whoever flattens it by hand keeps it flat until they've been further out again.
@MainActor
final class MapLean {
    static let angle = 48.0
    /// How far off the camera is, in metres: leans closer than the first, straightens beyond the second.
    private static let near = 1_900.0, far = 2_700.0
    private var leaned = false, byHand = false
    /// Metres from side to side for each metre the camera is off, measured whenever the map is flat.
    private var wide = 2 * tan(15 * Double.pi / 180) * UIScreen.main.bounds.width / UIScreen.main.bounds.height

    struct Sight {
        /// What a flat map would show from as far off: how close in you are.
        let flat: MKCoordinateRegion
        /// The same width, but as deep as what's in sight.
        let seen: MKCoordinateRegion
        /// Map points to a point of screen, in the middle.
        let scale: Double
    }

    /// Apple's own frame of a leaning map runs to the far edge, so everything in it looks further away than it is.
    func view(_ c: MapCameraUpdateContext) -> Sight {
        let cam = c.camera, screen = max(1, UIScreen.main.bounds.width), lat = cam.centerCoordinate.latitude
        let narrow = max(0.2, cos(lat * .pi / 180)), turned = min(cam.heading, 360 - cam.heading)
        guard cam.pitch > 3 else {
            if turned < 2, cam.distance > 100, cam.distance < 50_000 { wide = c.region.span.longitudeDelta * 111_320 * narrow / cam.distance }
            return Sight(flat: c.region, seen: c.region, scale: c.rect.width / screen)
        }
        let across = wide * cam.distance, half = atan(wide * UIScreen.main.bounds.height / screen / 2), p = cam.pitch * .pi / 180
        // On the ground, ahead of the middle and behind it.
        let ahead = cam.distance * min(1.2, cos(p) * tan(min(p + half, 1.4)) - sin(p)), behind = cam.distance * (sin(p) - cos(p) * tan(p - half))
        let way = cam.heading * .pi / 180, middle = (ahead - behind) / 2
        let deep = max(across, (ahead + behind) * abs(cos(way)) + across * abs(sin(way)))
        let x = across / 111_320 / narrow
        return Sight(flat: .init(center: cam.centerCoordinate, span: .init(latitudeDelta: across * UIScreen.main.bounds.height / screen / 111_320, longitudeDelta: x)),
                    seen: .init(center: .init(latitude: lat + middle * cos(way) / 111_320, longitude: cam.centerCoordinate.longitude + middle * sin(way) / 111_320 / narrow),
                                span: .init(latitudeDelta: deep / 111_320, longitudeDelta: x)),
                    scale: across / screen * MKMapPointsPerMeterAtLatitude(lat))
    }

    /// The camera to go to now that the map has come to rest, or nil to leave it be.
    func next(_ cam: MapCamera) -> MapCamera? {
        #if DEBUG
        if Launch.has("-noLean") { return nil }
        #endif
        if cam.distance > Self.far {
            defer { leaned = false; byHand = false }
            return leaned && cam.pitch > 3 ? MapCamera(centerCoordinate: cam.centerCoordinate, distance: cam.distance, heading: cam.heading, pitch: 0) : nil
        }
        if leaned, cam.pitch < Self.angle - 12 { byHand = true }
        guard cam.distance < Self.near, !leaned, !byHand else { return nil }
        leaned = true
        return cam.pitch > Self.angle - 12 ? nil : MapCamera(centerCoordinate: cam.centerCoordinate, distance: cam.distance, heading: cam.heading, pitch: Self.angle)
    }
}

extension MKCoordinateRegion {
    func holds(_ c: CLLocationCoordinate2D) -> Bool {
        abs(c.latitude - center.latitude) < span.latitudeDelta / 2 && abs(c.longitude - center.longitude) < span.longitudeDelta / 2
    }
}
