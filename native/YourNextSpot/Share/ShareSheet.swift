import SwiftUI
import MapKit

/// Ember, small: a sheet from the bottom on the ground colour, the place as a poster line, one ember button.
struct ShareSheet: View {
    @ObservedObject var model: ShareModel
    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Add to Chili").font(.system(.subheadline, weight: .semibold)).foregroundStyle(SE.kicker)
                    Spacer()
                    Button { model.close() } label: {
                        Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(SE.ink)
                            .frame(width: 32, height: 32).background(SE.ink.opacity(0.08), in: Circle())
                    }
                    .accessibilityLabel("Close")
                }
                content
            }
            .padding(22)
            .background(SE.ground, in: UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32, style: .continuous))
        }
        .ignoresSafeArea(edges: .bottom)
        .animation(.easeOut(duration: 0.25), value: phaseKey)
    }

    private var phaseKey: String {
        switch model.phase { case .looking: "l"; case .found: "f"; case .nothing: "n"; case .added: "a" }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .looking:
            HStack(spacing: 12) { ProgressView().tint(SE.ink); Text("Finding the spot…").foregroundStyle(SE.ink2) }
                .frame(maxWidth: .infinity, minHeight: 120, alignment: .leading)
        case .nothing:
            VStack(alignment: .leading, spacing: 10) {
                Text("Couldn't find a spot in that.").font(SE.display(28)).foregroundStyle(SE.ink)
                Text("Try sharing the place from Google Maps or Apple Maps.").foregroundStyle(SE.ink2)
            }
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .leading)
        case .found(let items):
            VStack(alignment: .leading, spacing: 14) {
                Text(items[model.picked].name ?? "").font(SE.display(34)).tracking(-1).foregroundStyle(SE.ink).lineLimit(2)
                Text(subtitle(items[model.picked])).font(.subheadline).foregroundStyle(SE.ink2).lineLimit(2)
                if items.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(items.indices, id: \.self) { i in
                                Button { model.picked = i } label: {
                                    Text(items[i].name ?? "").font(.system(.subheadline, weight: .semibold)).lineLimit(1)
                                        .padding(.horizontal, 14).frame(minHeight: 34)
                                        .foregroundStyle(i == model.picked ? SE.selectedText : SE.ink)
                                        .background(i == model.picked ? SE.selected : SE.ink.opacity(0.07), in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .sensoryFeedback(.selection, trigger: model.picked)
                            }
                        }
                    }
                }
                Button { model.add() } label: {
                    Label("Add to my hit list", systemImage: "bookmark.fill").font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 52)
                        .background(SE.fill, in: Capsule())
                        .shadow(color: SE.glow.opacity(0.4), radius: 12, y: 8)
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.impact(weight: .medium), trigger: phaseKey)
                .padding(.top, 4)
            }
        case .added(let name):
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 30)).foregroundStyle(SE.fill)
                Text("\(name) is on your hit list.").font(SE.display(28)).foregroundStyle(SE.ink)
                Text("You'll see it next time you open Chili.").foregroundStyle(SE.ink2)
            }
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .leading)
            .sensoryFeedback(.success, trigger: true)
        }
    }

    private func subtitle(_ i: MKMapItem) -> String {
        [i.pointOfInterestCategory.map(SE.kind) ?? "", i.placemark.locality ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// Ember tokens for the share sheet: night and day.
enum SE {
    static func d(_ dark: UInt32, _ light: UInt32, _ a: CGFloat = 1) -> Color {
        Color(uiColor: UIColor { t in
            let h = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((h >> 16) & 0xFF) / 255, green: CGFloat((h >> 8) & 0xFF) / 255, blue: CGFloat(h & 0xFF) / 255, alpha: a)
        })
    }
    static let ground = d(0x0B0807, 0xFFF5EA)
    static let ink = d(0xF7EEE6, 0x1E1A16)
    static let ink2 = d(0xF7EEE6, 0x1E1A16, 0.64)
    static let kicker = d(0xFF9A6E, 0xC2412A)
    static let selected = d(0xFFFFFF, 0x1E1A16)
    static let selectedText = d(0x2A060C, 0xFFF5EA)
    static let glow = Color(red: 240 / 255, green: 67 / 255, blue: 58 / 255)
    static let fill = LinearGradient(colors: [Color(red: 1, green: 138 / 255, blue: 92 / 255), glow, Color(red: 163 / 255, green: 23 / 255, blue: 43 / 255)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing)
    private static let registered: Bool = {
        if let url = Bundle.main.url(forResource: "BricolageDisplay-SemiBold", withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return true
    }()
    static func display(_ size: CGFloat) -> Font { _ = registered; return .custom("BricolageDisplay-SemiBold", size: size, relativeTo: .title) }
    static func kind(_ c: MKPointOfInterestCategory) -> String {
        switch c {
        case .cafe, .bakery: "Café"
        case .nightlife, .brewery, .winery: "Bar"
        default: "Restaurant"
        }
    }
}
