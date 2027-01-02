#if !APPCLIP
import SwiftUI

// MARK: - Pro, always on Home
//
// One card under the four actions, for anyone without Pro, so nobody can fail to find it (Boss, 29 December 2026). It can't
// be waved away, but the server can switch it off or change its words (ProBannerSetting), and it's not one of the things
// that come up by themselves (ProNudge). A different line each day.
// See them: -demo -onboarded YES, with -proBanner 0, 1 or 2 for a certain one.

struct ProBanner: View {
    @ObservedObject private var pro = Pro.shared
    @ObservedObject private var session = Session.shared
    @Environment(\.dynamicTypeSize) private var size
    @State private var picking = false
    /// It was on sale here the last time: its card has its place from the first frame, and nothing under it moves when the
    /// App Store answers.
    @AppStorage("pro.onSaleHere") private var was = false

    private var setting: ProBannerSetting {
        #if DEBUG
        // -proBannerSet '{"on":false}': as if the server had sent that.
        if let v = Launch.value("-proBannerSet"), let s = try? JSONDecoder().decode(ProBannerSetting.self, from: Data(v.utf8)) { return s }
        #endif
        return session.user?.proBanner ?? ProBannerSetting()
    }
    private var words: (title: String, line: String) {
        let own: [(title: String, line: String)] = [(String(localized: "Where tonight?"), String(localized: "Chili suggests places based on what you've liked.")),
                   (String(localized: "Going somewhere?"), String(localized: "Tell Chili where you're going and it plans where to eat.")),
                   (String(localized: "Can't decide where to go?"), String(localized: "Chili picks a place for you, as often as you want."))]
        let all: [(title: String, line: String)] = setting.words(Bundle.main.preferredLocalizations.first ?? "en") ?? own
        if let v = Launch.value("-proBanner").flatMap(Int.init), all.indices.contains(v) { return all[v] }
        let day = Calendar.current.ordinality(of: .day, in: .era, for: .now) ?? 0
        // The first trip is free: trips aren't sold to somebody who hasn't had theirs.
        let days = setting.words(Bundle.main.preferredLocalizations.first ?? "en") == nil && TripRules.mine == nil ? [own[0], own[2]] : all
        return days[day % days.count]
    }

    var body: some View {
        // Never quite nothing: once it's bought the card goes, but the cover on it still has the moment to play. (TidyStack
        // leaves no gap for it.)
        ZStack { if pro.canBuy || was, !pro.active, setting.on { card } else { Color.clear.frame(height: 0) } }
            .onChange(of: pro.canBuy, initial: true) { _, can in if can { was = true } }
            .onChange(of: pro.loading) { _, on in if !on, !pro.canBuy { was = false } }
            .fullScreenCover(isPresented: $picking) { ChiliProView(from: .home) }
    }

    /// Built like the Clink phones card on Friends.
    private var card: some View {
        let w = words
        let row = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return Button { picking = true } label: {
            row {
                VStack(alignment: .leading, spacing: 4) {
                    Text(w.title).typo(.section)
                    Text(w.line).font(.system(.subheadline)).opacity(0.9)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 12) {
                    Text(verbatim: "Pro").scaledFont(13, .bold, cap: 1.5).foregroundStyle(Ember.yes)
                        .padding(.horizontal, 8).padding(.vertical, 4).background(Ember.paper, in: Capsule())
                    Image(systemName: "chevron.right").scaledFont(14, .bold, cap: 1.35)
                }
                .fixedSize()
            }
            .foregroundStyle(Ember.paper)
            .padding(.horizontal, 20).padding(.vertical, 16)
            .background(Ember.yes, in: RoundedRectangle(cornerRadius: Corner.hero, style: .continuous))
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(w.title) \(w.line) Chili Pro")).accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("pro.banner")
    }
}
#endif
