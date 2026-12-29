import SwiftUI

// MARK: - Ember rows: full-width, left-aligned, an icon, a title, a line under it, and a chevron. Hairlines
// between them, never a box. Make it yours and the You sheet are built from these.

/// The row's content: icon tile, title and subtitle, then whatever sits on the right (a chevron by default).
struct EmberRowLabel<Trailing: View>: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        HStack(spacing: 16) {
            IconTile(icon: icon)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .padding(.vertical, 12)
        .frame(minHeight: 60)
        .contentShape(Rectangle())
    }
}

extension EmberRowLabel where Trailing == EmberChevron {
    init(icon: String, title: String, subtitle: String? = nil) {
        self.init(icon: icon, title: title, subtitle: subtitle) { EmberChevron() }
    }
}

/// A title, a line under it and a chevron, and nothing else.
struct PlainRowLabel: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                if let subtitle, !subtitle.isEmpty { Text(subtitle).font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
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

/// A hairline between rows, starting under the text, not the icon.
struct EmberHairline: View {
    var inset: CGFloat = 52
    var body: some View { Rectangle().fill(Ember.line).frame(height: 1).padding(.leading, inset) }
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
                    child
                    if child.id != children.last?.id { EmberHairline() }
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
            if let footer { Text(footer).font(.system(.footnote)).foregroundStyle(Ember.ink2).padding(.horizontal, 4) }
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
