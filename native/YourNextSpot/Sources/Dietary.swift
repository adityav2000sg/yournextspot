import SwiftUI

/// Q6: what you don't eat or drink. Kept on the phone (so onboarding can ask before you've signed in) and on your
/// account (PATCH /me), which the server's picks already weigh. The phone weighs it too, wherever it ranks on its own:
/// Explore's list, Surprise me without the server, and Where should we go.
@MainActor
final class Dietary: ObservableObject {
    static let shared = Dietary()

    enum Need: String, CaseIterable, Identifiable {
        case vegetarian, vegan, halal, kosher, noPork = "no-pork", noAlcohol = "no-alcohol", glutenFree = "gluten-free"
        var id: String { rawValue }
        var title: String {
            switch self {
            case .vegetarian: String(localized: "Vegetarian"); case .vegan: String(localized: "Vegan"); case .halal: String(localized: "Halal"); case .kosher: String(localized: "Kosher")
            case .noPork: String(localized: "No pork"); case .noAlcohol: String(localized: "No alcohol"); case .glutenFree: String(localized: "Gluten-free")
            }
        }
    }

    private let d = UserDefaults.standard
    private static let key = "dietary", pendingKey = "dietary.pending"

    /// Yours, in the order above.
    @Published private(set) var needs: Set<Need>

    private init() {
        #if DEBUG
        if let s = Launch.value("-dietary") {
            needs = Set(s.split(separator: ",").compactMap { Need(rawValue: String($0)) })
            return
        }
        #endif
        needs = Set((UserDefaults.standard.stringArray(forKey: Self.key) ?? []).compactMap(Need.init))
    }

    var raw: [String] { Need.allCases.filter(needs.contains).map(\.rawValue) }

    /// "Vegetarian, halal", for the Settings row.
    var summary: String {
        let t = Need.allCases.filter(needs.contains).map(\.title)
        guard let first = t.first else { return String(localized: "Anything goes") }
        return ([first] + t.dropFirst().map { $0.lowercased() }).joined(separator: ", ")
    }

    /// A change here: saved on the phone at once, then sent to your account (or as soon as you sign in).
    func set(_ new: Set<Need>) {
        guard new != needs else { return }
        needs = new
        d.set(raw, forKey: Self.key)
        d.set(true, forKey: Self.pendingKey)
        Task { await push() }
    }

    func toggle(_ n: Need) {
        var s = needs
        if s.contains(n) { s.remove(n) } else { s.insert(n) }
        // Vegan covers vegetarian: picking one of them drops the other.
        if n == .vegan, s.contains(.vegan) { s.remove(.vegetarian) }
        if n == .vegetarian, s.contains(.vegetarian) { s.remove(.vegan) }
        set(s)
    }

    /// Sends a change made here. Failing, it shows "Couldn't save. Retry" (and the next sign-in or launch tries again).
    func push() async {
        guard !AppConfig.demo, API.token != nil, d.bool(forKey: Self.pendingKey) else { return }
        struct Body: Encodable { let dietary: [String] }
        struct R: Decodable { let user: MeUser }
        let sent = raw
        await Store.shared.saving {
            let r: R = try await API.call("PATCH", "/me", body: Body(dietary: sent))
            Session.shared.save(r.user)
            if self.raw == sent { self.d.set(false, forKey: Self.pendingKey) }
        }
    }

    /// The account's copy, from /me: it wins unless a change made here is still on its way up.
    func adopt(_ user: MeUser?) {
        guard let server = user?.dietary else { return }
        if d.bool(forKey: Self.pendingKey) { Task { await push() }; return }
        let s = Set(server.compactMap(Need.init))
        guard s != needs else { return }
        needs = s
        d.set(raw, forKey: Self.key)
    }

    /// Signed out: the next person on this phone starts with nothing picked.
    func forget() {
        needs = []
        d.removeObject(forKey: Self.key)
        d.set(false, forKey: Self.pendingKey)
    }

    // MARK: How a place sits with it

    /// A score nudge, the same rule as the server's (recs.ts dietFit): bars step well back for no alcohol,
    /// pork-forward places for halal and no pork, meat-forward ones for vegetarians; places that say they cater step forward.
    func fit(_ p: Place) -> Double { Self.fit(raw, kind: p.experience.rawValue, cuisine: p.realCuisine ?? "", name: p.name) }

    nonisolated static func fit(_ diet: [String], kind: String, cuisine: String, name: String) -> Double {
        guard !diet.isEmpty else { return 0 }
        let text = "\(cuisine) \(name)".lowercased()
        func has(_ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
        let veg = diet.contains("vegetarian") || diet.contains("vegan")
        var d = 0.0
        if diet.contains("no-alcohol") && kind == "bar" { d -= 3 }
        if diet.contains("vegan") && has("\\bvegan|plant") { d += 1.2 }
        if veg && has("vegetarian|\\bveg\\b|vegan|plant|salad|falafel") { d += 0.8 }
        if veg && has("steak|bbq|barbecue|grill|burger|yakiniku|churrasc|smokehouse|butcher") { d -= 1 }
        if diet.contains("halal") && has("halal|muslim|malay|turkish|lebanese|middle eastern|arab|persian|pakistani") { d += 1 }
        if (diet.contains("halal") || diet.contains("no-pork")) && has(Self.porky) { d -= 2 }
        if diet.contains("kosher") && has("kosher|jewish") { d += 1 }
        if diet.contains("gluten-free") && has("gluten|celiac|coeliac") { d += 0.8 }
        return d
    }

    private nonisolated static let porky = "pork|bak kut teh|char siu|siu yuk|tonkatsu|lechon|bacon|iberico|charcuterie"

    /// A place that steps right back for you (a bar when you don't drink, a pork place when you don't eat it).
    func clashes(_ p: Place) -> Bool { fit(p) <= -2 }

    /// "Fits you": only when the place itself says it caters for every one of your needs, and nothing says it
    /// doesn't. Name or cuisine only, never a guess from the area or the kind of food.
    func fitsClearly(_ p: Place) -> Bool {
        guard !needs.isEmpty else { return false }
        let text = "\(p.realCuisine ?? "") \(p.name)".lowercased()
        func has(_ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
        let vegan = has("\\bvegan\\b|plant[- ]based")
        let vegetarian = vegan || has("vegetarian")
        let halal = has("\\bhalal\\b")
        let kosher = has("\\bkosher\\b")
        let glutenFree = has("gluten[- ]free|coeliac|celiac")
        if has(Self.porky) { return false }
        if needs.contains(.vegan) || needs.contains(.vegetarian), has("steak|bbq|barbecue|butcher|smokehouse") { return false }
        for n in needs {
            let ok: Bool
            switch n {
            case .vegan: ok = vegan
            case .vegetarian: ok = vegetarian
            case .halal: ok = halal
            case .kosher: ok = kosher
            case .glutenFree: ok = glutenFree
            case .noPork: ok = halal || kosher || vegetarian
            case .noAlcohol: ok = p.experience != .bar && (halal || p.experience == .coffee)
            }
            if !ok { return false }
        }
        return true
    }
}

/// Settings and onboarding: the seven as chips. Tap to toggle; nothing picked means anything goes.
struct DietaryChips: View {
    @ObservedObject private var diet = Dietary.shared
    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(Dietary.Need.allCases) { n in
                Button { diet.toggle(n) } label: { Chip(text: n.title, selected: diet.needs.contains(n)) }
                    .buttonStyle(.pressable)
                    .accessibilityAddTraits(diet.needs.contains(n) ? .isSelected : [])
            }
        }
    }
}

/// The Settings page for it: one card of chips and a line on what it changes.
struct DietarySettingsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Picks lean towards places that suit you, and away from ones that don't. Nothing is hidden: a place that clearly fits says so on its page.")
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                DietaryChips()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 48)
        }
        .background(Theme.ground)
        .navigationTitle("What you eat")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.ground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .solidTopEdge()
    }
}

/// On a place page, under its name, when the place itself says it suits what you eat.
struct FitsYouChip: View {
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark.seal.fill").accessibilityHidden(true)
            Text("Fits you")
        }
        .font(.system(.footnote, weight: .semibold))
        .foregroundStyle(Ember.ink)
        .padding(.horizontal, 12).frame(minHeight: 26)
        .background(Ember.ink.opacity(0.08), in: Capsule())
        .accessibilityLabel("Fits what you eat")
    }
}
