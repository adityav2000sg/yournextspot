import SwiftUI

// MARK: - Ember rows: full-width, left-aligned, an icon, a title, a line under it, and a chevron. Hairlines
// between them, never a box. Make it yours and the You sheet are built from these.

/// The row's content: icon tile, title and subtitle, then whatever sits on the right (a chevron by default).
struct EmberRowLabel<Trailing: View>: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    /// Below rows that lead with a picture, the icon takes the picture's width, so the words line up.
    var iconWidth: CGFloat? = nil
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack(spacing: 16) {
            IconTile(icon: icon).frame(width: iconWidth)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).words()
            trailing()
        }
        .padding(.vertical, 12)
        .frame(minHeight: 60)
        .contentShape(Rectangle())
    }
}

extension EmberRowLabel where Trailing == EmberChevron {
    init(icon: String, title: String, subtitle: String? = nil, iconWidth: CGFloat? = nil) {
        self.init(icon: icon, title: title, subtitle: subtitle, iconWidth: iconWidth) { EmberChevron() }
    }
}

/// A title, a line under it and a chevron, and nothing else.
struct PlainRowLabel: View {
    let title: String
    var subtitle: String? = nil
    /// Part of Pro, and you haven't got it.
    var pro = false
    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                if let subtitle, !subtitle.isEmpty { Text(subtitle).font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            #if !APPCLIP
            if pro { ProPill() }
            #endif
            EmberChevron()
        }
        .padding(.vertical, 12).frame(minHeight: 60).contentShape(Rectangle())
    }
}

struct EmberChevron: View {
    var body: some View {
        Image(systemName: "chevron.right").scaledFont(13, .bold, cap: 1.35).foregroundStyle(Ember.ink3).accessibilityHidden(true)
    }
}

// MARK: Lines between rows

/// Where a row's words start, for the line under it.
private struct WordsStart: PreferenceKey {
    static let defaultValue: Anchor<CGPoint>? = nil
    static func reduce(value: inout Anchor<CGPoint>?, nextValue: () -> Anchor<CGPoint>?) { value = value ?? nextValue() }
}

extension View {
    /// Marks a row's words. Its line starts exactly here, whatever sits in front: a picture, a numeral, a tick, at any text size.
    func words() -> some View { anchorPreference(key: WordsStart.self, value: .topLeading) { $0 } }

    /// The hairline under a row, from where its words start. A row with nothing in front has no mark, and gets the full width.
    func lineBelow(_ show: Bool = true) -> some View { rowLine(show, .bottom) }
    /// The same line over a row.
    func lineAbove(_ show: Bool = true) -> some View { rowLine(show, .top) }

    private func rowLine(_ show: Bool, _ edge: Alignment) -> some View {
        overlayPreferenceValue(WordsStart.self) { start in
            if show {
                GeometryReader { g in
                    Hairline().padding(.leading, max(0, start.map { g[$0].x } ?? 0))
                        .frame(maxHeight: .infinity, alignment: edge)
                }
                .allowsHitTesting(false)
            }
        }
    }
}

/// Rows with a hairline between each. Hidden rows leave no gap or double line.
struct EmberRowGroup<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        _VariadicView.Tree(Layout()) { content() }
    }
    private struct Layout: _VariadicView_MultiViewRoot {
        func body(children: _VariadicView.Children) -> some View {
            VStack(spacing: 0) {
                ForEach(children) { child in
                    child.lineBelow(child.id != children.last?.id)
                }
            }
        }
    }
}

/// A section of the You sheet: a title, then its rows on one card.
struct EmberSection<Content: View>: View {
    let title: String
    var footer: String? = nil
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).typo(.group).foregroundStyle(Ember.ink)
                .accessibilityAddTraits(.isHeader)
            EmberRowGroup(content: content)
                .padding(.horizontal, 16).padding(.vertical, 4)
                .clipShape(Corner.shape(Corner.card))   // a pressed row stays inside the card
                .plate(Corner.shape(Corner.card))
            if let footer { Text(footer).font(.system(.footnote)).foregroundStyle(Ember.ink2) }
        }
    }
}

/// A screen or section whose load didn't come back: says so, with Retry, instead of looking empty.
/// Reads stay quiet everywhere else; this is for places where empty would be a lie ("No friends yet").
struct LoadFailedRow: View {
    var title = String(localized: "Couldn't load this.")
    var subtitle: String? = String(localized: "Check your connection, then try again.")
    var retry: () async -> Void
    @State private var trying = false
    var body: some View {
        Button {
            guard !trying else { return }
            trying = true
            Task { await retry(); trying = false }
        } label: {
            EmberRowLabel(icon: "arrow.clockwise", title: title, subtitle: subtitle) {
                if trying { ProgressView().tint(Ember.ink3) }
                else { Text("Retry").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.link) }
            }
            .padding(.horizontal, 16).padding(.vertical, 4)
            .plate(Corner.shape(Corner.card))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("\(title) Retry")
    }
}
