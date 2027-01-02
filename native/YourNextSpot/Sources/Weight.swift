import SwiftUI
import CoreHaptics
import UIKit

// MARK: - Weight: how the app feels under the thumb.
//
// Every button gives a little going down (a touch smaller, a touch darker, a tap you can feel matched to how
// important it is) and settles back on a heavy, damped spring with no overshoot. With Reduce Motion nothing
// scales; the haptics stay.

enum Weight {
    /// The release, and cards coming and going: heavy and settled, never bouncy.
    static let settle = Animation.spring(response: 0.45, dampingFraction: 0.82)
    /// Going down: quick and firm.
    static let give = Animation.spring(response: 0.2, dampingFraction: 0.9)
    /// Things appearing, disappearing and changing colour in place.
    static let fade = Animation.easeOut(duration: 0.22)
    static let pressScale: CGFloat = 0.97
    static let pressDarken: Double = -0.05
}

/// The tap felt as a button goes down, by how much the button matters.
enum PressFeel {
    /// The one main action (ember capsules).
    static let primary: SensoryFeedback = .impact(weight: .heavy, intensity: 0.8)
    /// Cream capsules on ember bands.
    static let firm: SensoryFeedback = .impact(weight: .medium, intensity: 0.9)
    /// Glass capsules, cards, text links.
    static let secondary: SensoryFeedback = .impact(weight: .light, intensity: 0.8)
    /// Hairline rows.
    static let row: SensoryFeedback = .impact(flexibility: .soft, intensity: 0.6)
}

/// The shared press: give, darken, a haptic on the way down, then the heavy settle.
struct WeightedPress: ViewModifier {
    let pressed: Bool
    var feel: SensoryFeedback?
    /// Off for rows and text, which only darken or fade.
    var shrink = true
    var darken = true
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        content
            .scaleEffect(shrink && !still && pressed ? Weight.pressScale : 1)
            .brightness(darken && pressed ? Weight.pressDarken : 0)
            .animation(pressed ? Weight.give : Weight.settle, value: pressed)
            .sensoryFeedback(trigger: pressed) { _, new in new && enabled ? feel : nil }
    }
}

extension View {
    /// Pulling down. The work runs on its own: the first answer redraws the page, iOS then calls off what the pull started,
    /// and the rest was never fetched ("Couldn't load your crews" with a perfectly good connection).
    /// Goes above the page's sheets: one attached inside it takes the pull along, so pulling its rows down refreshed the page
    /// behind and left the sheet open, with its rows out of place.
    func pullToRefresh(_ work: @escaping @MainActor () async -> Void) -> some View {
        modifier(WholePull(work: work))
    }
}

private struct WholePull: ViewModifier {
    let work: @MainActor () async -> Void
    @State private var running: Task<Void, Never>?
    @Environment(\.grewFromTile) private var grew
    @StateObject private var spot = SheetSpot()

    func body(content: Content) -> some View {
        content.environment(\.sheetSpot, spot).background { if grew { PullStaysHere().accessibilityHidden(true) } }.refreshable {
            // Pulled again while the last one's still going: wait for that one, not a second lot.
            if let running { return await running.value }
            let t = Task { @MainActor in await work() }
            running = t
            await t.value
            running = nil
        }
        .sheet(item: $spot.up, onDismiss: { spot.closed?(); spot.closed = nil }) { $0.view }
    }
}

/// Where a page you can pull puts up a sheet that's opened by something on it (see `sheetClearOfPull`).
@MainActor final class SheetSpot: ObservableObject {
    struct Up: Identifiable { let id = UUID(); let view: AnyView }
    @Published var up: Up?
    var closed: (() -> Void)?
}

extension EnvironmentValues {
    @Entry var sheetSpot: SheetSpot? = nil
}

extension View {
    /// A sheet opened by a card or a row on a page. On a page you can pull down it's put up from outside the page: from inside
    /// it took the pull along, and pulling its rows down refreshed the page instead of closing it.
    func sheetClearOfPull<S: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> S) -> some View {
        modifier(SheetClearOfPull(isPresented: isPresented, sheet: content))
    }
}

private struct SheetClearOfPull<S: View>: ViewModifier {
    @Binding var isPresented: Bool
    let sheet: () -> S
    @Environment(\.sheetSpot) private var spot
    @State private var mine: UUID?

    func body(content: Content) -> some View {
        if let spot {
            content.onChange(of: isPresented) { _, on in
                if on {
                    let up = SheetSpot.Up(view: AnyView(sheet()))
                    mine = up.id
                    spot.closed = { isPresented = false }
                    spot.up = up
                } else if let mine, spot.up?.id == mine {
                    spot.up = nil
                }
            }
        } else {
            content.sheet(isPresented: $isPresented, content: sheet)
        }
    }
}

extension View {
    func weightedPress(_ pressed: Bool, feel: SensoryFeedback?, shrink: Bool = true, darken: Bool = true) -> some View {
        modifier(WeightedPress(pressed: pressed, feel: feel, shrink: shrink, darken: darken))
    }
}

/// Presses that feel heaviest: a firm impact going down, a rigid click coming up, and the slow, damped settle.
struct HeavyPressStyle: ButtonStyle {
    /// Off for anything holding a photo: photos never zoom.
    var shrink = true
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(!enabled ? 0.45 : (configuration.isPressed && !shrink ? 0.85 : 1))
            .weightedPress(configuration.isPressed, feel: .impact(weight: .heavy, intensity: 0.8), shrink: shrink, darken: shrink)
            .sensoryFeedback(.impact(flexibility: .rigid, intensity: 0.4), trigger: configuration.isPressed) { old, new in old && !new && enabled }
    }
}

// MARK: - Placeholders

/// Steady stand-ins while something loads: the rough size of what replaces them, so nothing jumps when it lands.
struct PlaceholderLines: View {
    var lines = 3
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(0..<lines, id: \.self) { i in
                Capsule().fill(Ember.wash)
                    .frame(maxWidth: i == lines - 1 ? 180 : .infinity)
                    .frame(height: 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement()
        .accessibilityLabel("Loading")
    }
}

/// A row stand-in: a square, two lines, and the row's own height.
struct PlaceholderRow: View {
    var height: CGFloat = 64
    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Ember.wash).frame(width: 28, height: 18)
            VStack(alignment: .leading, spacing: 8) {
                Capsule().fill(Ember.wash).frame(width: 170, height: 12)
                Capsule().fill(Ember.wash).frame(width: 110, height: 10)
            }
            Spacer(minLength: 0)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

// MARK: - Haptics for the big moments

/// Named Core Haptics patterns for the moments that should land with weight.
/// Without Core Haptics, the same shape from impact generators.
@MainActor
enum Haptics {
    private static var shared: CHHapticEngine?
    private static let rich = CHHapticEngine.capabilitiesForHardware().supportsHaptics

    /// The one engine, started and ready, or nil on hardware without Core Haptics.
    static func engine() -> CHHapticEngine? {
        guard rich else { return nil }
        if let shared { try? shared.start(); return shared }
        guard let e = try? CHHapticEngine() else { return nil }
        e.playsHapticsOnly = true
        e.resetHandler = { [weak e] in try? e?.start() }
        try? e.start()
        shared = e
        return e
    }

    /// A verdict saved: one firm thud with a short low tail.
    static func verdictSaved() {
        play([
            transient(at: 0, intensity: 1, sharpness: 0.45),
            continuous(at: 0.01, for: 0.16, intensity: 0.5, sharpness: 0.05),
        ]) {
            impact(.heavy, 1)
        }
    }

    /// The verdict landing on a finished visit. Obsessed hits hardest; the ones you didn't like barely touch down.
    static func landed(_ r: Rating) {
        switch r {
        case .obsessed: verdictSaved()
        case .goBack: play([transient(at: 0, intensity: 0.8, sharpness: 0.45), continuous(at: 0.01, for: 0.09, intensity: 0.35, sharpness: 0.05)]) { impact(.medium, 1) }
        case .solid: play([transient(at: 0, intensity: 0.65, sharpness: 0.45)]) { impact(.medium, 0.75) }
        case .meh: play([transient(at: 0, intensity: 0.35, sharpness: 0.3)]) { impact(.light, 0.7) }
        case .never: play([transient(at: 0, intensity: 0.6, sharpness: 0)]) { impact(.soft, 0.9) }
        }
    }

    /// A ranking placed: two quick ticks, then it settles into its spot.
    static func ranked() {
        play([
            transient(at: 0, intensity: 0.55, sharpness: 0.85),
            transient(at: 0.09, intensity: 0.6, sharpness: 0.85),
            transient(at: 0.24, intensity: 0.95, sharpness: 0.3),
            continuous(at: 0.25, for: 0.14, intensity: 0.35, sharpness: 0.05),
        ]) {
            impact(.rigid, 0.55)
            after(0.09) { impact(.rigid, 0.6) }
            after(0.24) { impact(.heavy, 0.95) }
        }
    }

    /// Something unlocked: a swell that rises, then the thud as it lands.
    static func unlocked() {
        let swell = 0.55
        let rise = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
            .init(relativeTime: 0, value: 0.1), .init(relativeTime: swell * 0.6, value: 0.45), .init(relativeTime: swell, value: 0.85),
        ], relativeTime: 0)
        let sharpen = CHHapticParameterCurve(parameterID: .hapticSharpnessControl, controlPoints: [
            .init(relativeTime: 0, value: 0), .init(relativeTime: swell, value: 0.35),
        ], relativeTime: 0)
        play([
            continuous(at: 0, for: swell, intensity: 1, sharpness: 0.15),
            transient(at: swell + 0.03, intensity: 1, sharpness: 0.55),
            continuous(at: swell + 0.04, for: 0.18, intensity: 0.5, sharpness: 0.05),
        ], curves: [rise, sharpen]) {
            for i in 0..<5 { after(Double(i) * 0.11) { impact(.soft, 0.25 + 0.15 * Double(i)) } }
            after(swell + 0.03) { impact(.heavy, 1) }
        }
    }

    /// Going Pro: it builds with the light from `rise`, then one deep hit as the word strikes the card.
    static func goingPro(rise: Double, hit: Double) {
        let build = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
            .init(relativeTime: rise, value: 0.05), .init(relativeTime: rise + (hit - rise) * 0.7, value: 0.3), .init(relativeTime: hit - 0.06, value: 0.75),
            .init(relativeTime: hit, value: 1),
        ], relativeTime: 0)
        play([
            continuous(at: rise, for: hit - rise - 0.05, intensity: 0.8, sharpness: 0.08),
            transient(at: hit, intensity: 1, sharpness: 0.5),
            continuous(at: hit + 0.01, for: 0.45, intensity: 0.5, sharpness: 0.02),
        ], curves: [build]) { after(hit) { impact(.heavy, 1) } }
    }

    // MARK: Building blocks

    private static func transient(at t: Double, intensity: Float, sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
        ], relativeTime: t)
    }

    private static func continuous(at t: Double, for d: Double, intensity: Float, sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
        ], relativeTime: t, duration: d)
    }

    private static func play(_ events: [CHHapticEvent], curves: [CHHapticParameterCurve] = [], fallback: () -> Void) {
        if let e = engine(),
           let pattern = try? CHHapticPattern(events: events, parameterCurves: curves),
           let p = try? e.makePlayer(with: pattern),
           (try? p.start(atTime: CHHapticTimeImmediate)) != nil { return }
        fallback()
    }

    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle, _ intensity: CGFloat) {
        let g = UIImpactFeedbackGenerator(style: style)
        g.prepare()
        g.impactOccurred(intensity: intensity)
    }

    private static func after(_ seconds: Double, _ work: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Int(seconds * 1000)))
            work()
        }
    }
}

// MARK: - From one sheet to the next

/// iOS drops a page asked for while the one before it is still closing. Waiting a guessed half second for that is either a
/// pause where nothing happens or, on a busy phone, not long enough, and then the next page never comes. This waits for exactly
/// as long as the sheet on top takes to go.
@MainActor
enum NextSheet {
    /// Call it as you close the sheet (before or after). `go` runs the moment it's gone, or after 2 seconds if it never went.
    static func once(gone go: @escaping @MainActor () -> Void) {
        weak let closing = top
        Task { @MainActor in
            for _ in 0..<125 where closing?.presentingViewController != nil { try? await Task.sleep(for: .milliseconds(16)) }
            // SwiftUI hears about it a moment after UIKit.
            try? await Task.sleep(for: .milliseconds(32))
            go()
        }
    }

    /// The sheet or full screen page over everything else. Banners live in a window of their own and don't count.
    private static var top: UIViewController? {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        var v = windows.compactMap { $0.rootViewController?.presentedViewController }.first
        while let next = v?.presentedViewController { v = next }
        return v
    }
}
