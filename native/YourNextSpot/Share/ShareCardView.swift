import SwiftUI
import UIKit

/// The card over the other app: the place, "Add to Hit list", "I've been", and your friends. One tap and it's done.
struct HandOverSheet: View {
    @ObservedObject var model: HandOver
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var query = ""
    @State private var taps = 0
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 0) {
            // The other app shows above; a tap there puts the card away.
            Color.clear.contentShape(Rectangle()).frame(minHeight: 44).onTapGesture { if closable { model.close() } }.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Text(shownSource).font(.subheadline.weight(.semibold)).foregroundStyle(SE.kicker)
                    Spacer(minLength: 0)
                    Button { model.close() } label: {
                        Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(SE.ink)
                            .frame(width: 44, height: 44).background(SE.wash, in: Circle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("Close")
                }
                content.transition(.opacity)
            }
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 20)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
            .background(alignment: .top) {
                UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32, style: .continuous).fill(SE.ground).ignoresSafeArea(.container, edges: .bottom)
            }
            .layoutPriority(1)   // all the height it wants, short of the strip above
        }
        .animation(.easeOut(duration: 0.25), value: model.phase)
        .sensoryFeedback(.impact(weight: .medium), trigger: taps)
        .sensoryFeedback(.success, trigger: model.phase) { _, new in if case .done = new { true } else { new == .saved } }
    }

    private var closable: Bool { if case .sending = model.phase { false } else { true } }

    private var shownSource: String {
        switch model.source {
        case "From a screenshot": String(localized: "From a screenshot")
        case "From a note": String(localized: "From a note")
        default: String(localized: "From \(String(model.source.dropFirst(5)))")
        }
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .reading:
            VStack(alignment: .leading, spacing: 16) {
                title(String(localized: "Finding the spot…"))
                ProgressView().tint(SE.ink)
            }
            .frame(minHeight: 120, alignment: .top)
        case .sure(let p): fits { choices(p, sendingTo: nil) }
        case .sending(let p, let id): fits { choices(p, sendingTo: id) }.disabled(true)
        case .which(let all):
            fits {
                VStack(alignment: .leading, spacing: 16) {
                    title(String(localized: "Which one is it?"))
                    rows(all)
                    another
                }
            }
        case .ask(let linkOnly): asking(linkOnly)
        case .done(let t, let text): news(t, text)
        case .saved:
            news(String(localized: "Sent to Chili."), model.friend.map { String(localized: "Open Chili to send it to \($0).") } ?? String(localized: "Open Chili to keep it, log it or send it to a friend."))
        case .nothing:
            news(String(localized: "We couldn't find a place in that."), String(localized: "Share a link, a caption or a screenshot of the place."))
        }
    }

    /// As tall as it needs, and it scrolls when that's more than there is (large text, a small iPhone).
    private func fits(@ViewBuilder _ build: () -> some View) -> some View {
        let inside = build()
        return ViewThatFits(in: .vertical) { inside; ScrollView { inside }.scrollIndicators(.hidden) }
    }

    private func title(_ s: String) -> some View {
        Text(s).font(SE.display).foregroundStyle(SE.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }

    private func news(_ t: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            title(t)
            Text(text).font(.body).foregroundStyle(SE.ink2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(minHeight: 120, alignment: .top)
        .accessibilityElement(children: .combine)
    }

    private func choices(_ p: SharedPlace, sendingTo: String?) -> some View {
        let wanted = model.isWanted(p)
        let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                title(p.name)
                Text(p.line).font(.body).foregroundStyle(SE.ink2).fixedSize(horizontal: false, vertical: true)
                if let why = model.problem { Text(why).font(.subheadline.weight(.semibold)).foregroundStyle(SE.kicker).fixedSize(horizontal: false, vertical: true) }
            }
            layout {
                Button { taps += 1; Task { await model.want(p) } } label: {
                    Text(wanted ? String(localized: "On your Hit list") : String(localized: "Add to Hit list")).font(.headline).foregroundStyle(wanted ? SE.ink2 : .white).multilineTextAlignment(.center)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background { if wanted { Capsule().fill(SE.wash) } else { Capsule().fill(SE.fill) } }
                }
                .disabled(wanted)
                Button { taps += 1; Task { await model.been(p) } } label: {
                    Text("I've been").font(.headline).foregroundStyle(SE.ink).multilineTextAlignment(.center)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .frame(maxWidth: .infinity, minHeight: 52).background(SE.wash, in: Capsule())
                }
            }
            .buttonStyle(.plain)
            if !model.friends.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Send it to").font(.headline).foregroundStyle(SE.ink).accessibilityAddTraits(.isHeader)
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(model.friends) { f in
                                Button { taps += 1; Task { await model.send(p, to: f) } } label: { face(f, busy: sendingTo == f.id) }
                                    .buttonStyle(.plain).accessibilityLabel("Send it to \(f.name)")
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .scrollIndicators(.hidden).padding(.horizontal, -20)
                }
            }
            another
        }
    }

    private func face(_ f: ShareCardFeed.Person, busy: Bool) -> some View {
        VStack(spacing: 8) {
            ZStack {
                if let d = f.face, let i = UIImage(data: d) { Image(uiImage: i).resizable().scaledToFill() }
                else {
                    let c = SE.discs[min(SE.discs.count - 1, max(0, f.disc))]
                    Circle().fill(c.0)
                    Text(String(f.name.prefix(1)).uppercased()).font(.system(size: 25, weight: .semibold)).foregroundStyle(c.1)
                }
                if busy { Color.black.opacity(0.45); ProgressView().tint(.white) }
            }
            .frame(width: 60, height: 60).clipShape(Circle())
            Text(f.first).font(.footnote.weight(.medium)).foregroundStyle(SE.ink).multilineTextAlignment(.center).lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 76).contentShape(Rectangle())
    }

    private var another: some View {
        Button { model.phase = .ask(linkOnly: false); model.problem = nil } label: {
            Text("Another place").font(.subheadline.weight(.semibold)).foregroundStyle(SE.kicker).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// The name, typed. Places turn up as you type.
    private func asking(_ linkOnly: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            title(String(localized: "Which place is it?"))
            if linkOnly, query.isEmpty {
                Text("Only the link came across, so type the name.").font(.body).foregroundStyle(SE.ink2).fixedSize(horizontal: false, vertical: true)
            }
            TextField("", text: $query, prompt: Text("Restaurant, café or bar").foregroundStyle(SE.ink2))
                .focused($typing).submitLabel(.search).autocorrectionDisabled().foregroundStyle(SE.ink)
                .padding(.horizontal, 16).frame(minHeight: 48).background(SE.wash, in: Capsule())
                .accessibilityIdentifier("share.name")
            if !model.results.isEmpty { fits { rows(model.results) } }
            else if model.looking { ProgressView().tint(SE.ink) }
            else if query.trimmingCharacters(in: .whitespaces).count >= 2 {
                Text("No restaurants, cafés or bars by that name. Try fewer words.").font(.subheadline).foregroundStyle(SE.ink2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .task(id: query) { await model.look(query) }
        .onAppear { typing = true }
    }

    private func rows(_ places: [SharedPlace]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(places.enumerated()), id: \.element.id) { i, p in
                Button { taps += 1; typing = false; model.phase = .sure(p) } label: {
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(p.name).font(.headline).foregroundStyle(SE.ink)
                            Text(p.line).font(.subheadline).foregroundStyle(SE.ink2)
                        }
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(SE.ink2)
                    }
                    .padding(.vertical, 12).frame(minHeight: 56).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("share.place")
                .overlay(alignment: .top) { if i > 0 { Rectangle().fill(SE.line).frame(height: 1) } }
            }
        }
    }
}

/// Ember tokens for the extension, night and day (the app's Ember.swift isn't compiled in here).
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
    static let wash = d(0xF7EEE6, 0x1E1A16, 0.08)
    static let line = d(0xFFECDC, 0x1E1A16, 0.10)
    static let kicker = d(0xFF4438, 0xA3172B)
    static let fill = LinearGradient(colors: [d(0xC81E33, 0xC81E33), d(0xA3172B, 0xA3172B), d(0x8E0F1E, 0x8E0F1E)], startPoint: .topLeading, endPoint: .bottomTrailing)
    private static let paper = d(0xFFF5EA, 0xFFF5EA)
    /// The five discs people wear in the app (Monogram), in its order.
    static let discs: [(Color, Color)] = [(ink, ground), (d(0xA3172B, 0xA3172B), paper), (d(0xE09A2A, 0xE09A2A), d(0x1E1A16, 0x1E1A16)), (d(0x2F6B3C, 0x2F6B3C), paper), (d(0x7A4A2E, 0x7A4A2E), paper)]
    private static let registered: Void = BrandFace.register()
    static var display: Font { _ = registered; return .custom(BrandFace.name(for: 30), size: 30, relativeTo: .title) }
}
