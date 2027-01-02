import SwiftUI
import MapKit

// MARK: - Home, in Ember (docs/ember/EMBER.md, screens 01 and 03)
// The map is the screen. Search, filters and Tonight's pick float on glass over it; four round actions sit under it;
// then every section is its own shape: a photo row, a strip, a notification stack, a podium photo, decks, headlines, pills.

extension Rating {
    /// The verdict as a word on the page, hotter the better. Straw and ash are too pale for words, so those stay ink.
    var emberText: Color {
        switch self {
        case .never, .meh: Ember.ink2
        case .solid: Theme.coffeeText
        case .goBack, .obsessed: Ember.mark
        }
    }
}

/// Under the map: log where you are, or find somewhere to go. Surprise and Showdown are on the page the second one opens:
/// three buttons here used to answer one question. (Boss, 31 December 2026: "Yes, and build all four".)
struct HomeActions: View {
    var onLog: () -> Void
    var onWhere: () -> Void
    var body: some View {
        // Side by side when both fit on one line; in the largest text one under the other.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { log; find }
            VStack(spacing: 12) { log; find }
        }
    }
    private var log: some View {
        PrimaryButton(title: String(localized: "Log it"), icon: "plus", action: onLog)
            .accessibilityHint("Logs the place you're in, or asks which one")
    }
    private var find: some View {
        Button(action: onWhere) { Label("Find a spot", systemImage: "safari") }
            .buttonStyle(QuietButtonStyle(height: 52))
            .accessibilityHint("Spots near you or in any area, with the best match for you first")
    }
}

extension Visit {
    /// A photo of yours goes on its tile: from this visit, or another one there.
    @MainActor var hasPicture: Bool {
        (!CoverPrefs.shared.usesVenue(place.id) && photoFiles.first.flatMap(PhotoCache.thumb) != nil) || PlaceImages.shared.source(place) != nil
    }
}

/// A small tile about a visit: your photo with cream words on the fade. With no photo, a plain card with dark words and the
/// kind's mark, the same for every kind; there's no room on it for a map with Apple's name.
struct VisitTile<Words: View>: View {
    let visit: Visit
    /// Where the words start on a photo.
    var from: CGFloat
    var corner: CGFloat = Corner.card
    /// The mark stands at the top left; a tile whose words start there goes without.
    var mark = true
    @ViewBuilder var words: (_ pictured: Bool) -> Words
    @ObservedObject private var cover = CoverPrefs.shared
    @Environment(\.colorScheme) private var scheme
    /// Counts photos that came or went, so the tile looks again.
    @State private var looks = 0

    var body: some View {
        let pictured = looks >= 0 && visit.hasPicture
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        ZStack(alignment: .bottomLeading) {
            if pictured {
                Color.clear.overlay(VisitPhoto(visit: visit, corner: 0, words: from)).clipped()
            } else {
                Theme.ground.overlay(Ember.wash)
                if mark {
                    ExperienceIcon(experience: visit.place.experience, color: Ember.ink2).frame(width: 20, height: 20)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(16)
                }
            }
            words(pictured).padding(12)
        }
        .clipShape(shape)
        .overlay { if !pictured { shape.strokeBorder(Ember.line, lineWidth: 1) } }
        .environment(\.colorScheme, pictured ? .dark : scheme)
        .onReceive(PlaceImages.shared.changed) { id in if id == visit.place.id { looks += 1 } }
    }
}

/// Where you've been lately, as an account lists its last payments: what kind of place, its name, when and with whom, and the
/// verdict where the amount would be. No photos and no chart (Boss, 2 January 2027). A row opens that visit.
struct LatelyList: View {
    @EnvironmentObject var store: Store
    private static let most = 5

    var body: some View {
        let here = store.cityVisits, visits = here.isEmpty ? store.visits : here
        // Nothing more to see than what's here: no button for it.
        let more = store.visits.count > min(visits.count, Self.most)
        let title = store.justStarted ? String(localized: "Your spots")
            : here.isEmpty || here.count == store.visits.count ? String(localized: "Lately") : String(localized: "Lately in \(locCity(store.city.name))")
        VStack(alignment: .leading, spacing: 16) {
            EmberTitle(title: title, count: store.justStarted ? nil : String(localized: "\(visits.count) visits"))
            VStack(spacing: 0) {
                // By place in the list, not by visit: a new one changes the words where they are. Rows sliding through each
                // other moved the page under the finger that had just rated.
                ForEach(Array(visits.prefix(Self.most).enumerated()), id: \.offset) { i, v in
                    ZoomLink(value: Route.visit(v.id)) { LatelyRow(visit: v).lineBelow(more || i < min(visits.count, Self.most) - 1) }.buttonStyle(.row)
                }
                .transaction { $0.animation = nil }
                if more {
                    NavigationLink(value: Route.visits) {
                        Text("See all").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                            .frame(maxWidth: .infinity, minHeight: 52).contentShape(Rectangle())
                    }
                    .buttonStyle(.row).accessibilityIdentifier("home.visits")
                }
            }
            .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, more ? 0 : 4)
            .clipShape(Corner.shape(Corner.card))
            .plate(Corner.shape(Corner.card))
        }
    }
}

private struct LatelyRow: View {
    let visit: Visit
    @EnvironmentObject var store: Store
    @Environment(\.dynamicTypeSize) private var type

    /// "Last night, Dubai, with Priya", on one line: the city only when it isn't the one Home shows.
    private var line: String {
        let p = visit.place, when = WaitingInbox.whenStart(visit.visitDate, moment: visit.moment), came = store.shownCompany(visit)
        let at = p.cityKey == store.city.id || p.cityKey == Facts.nowhere ? when : when + ", " + locCity(store.city(for: p).name)
        guard let first = came.first else { return at }
        let who = came.count < 3 ? Outing.list(came) : String(localized: "\(first) and \(came.count - 1) more")
        return String(localized: "\(at), with \(who)")
    }

    var body: some View {
        HStack(spacing: 12) {
            if !type.isAccessibilitySize {
                ExperienceIcon(experience: visit.place.experience, color: Ember.ink).frame(width: 18, height: 18)
                    .frame(width: 40, height: 40).background(Ember.wash, in: Circle())
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(visit.place.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                Text(line).font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(type.isAccessibilitySize ? nil : 1)
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).words()
            RatingMark(rating: visit.rating, size: 28)
        }
        .padding(.vertical, 12).frame(minHeight: 64).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(visit.rating.word)
    }
}

/// A list as a deck: its first photo with two darker layers peeking out above.
struct ListDeck: View {
    let name: String
    let places: [Place]
    var count: Int? = nil
    /// How much of it you've done: "4 of 12 done" in place of the count, once you've done any.
    var progress: ListProgress? = nil
    var icon = "bookmark.fill"
    /// "With Priya", on a list you edit with friends.
    var byline: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: Corner.card, style: .continuous).fill(Ember.deckA).frame(width: 112, height: 140).offset(y: -12)
                RoundedRectangle(cornerRadius: Corner.card, style: .continuous).fill(Ember.deckB).frame(width: 124, height: 140).offset(y: -6)
                Group {
                    if !places.isEmpty {
                        ListCover(places: places)
                    } else {
                        RoundedRectangle(cornerRadius: Corner.card, style: .continuous).fill(Ember.yes)
                            .overlay(Image(systemName: icon).scaledFont(28, .semibold, cap: 1.35).foregroundStyle(.white.opacity(0.85)))
                    }
                }
                .frame(width: 136, height: 150)
                // The list says its own name first: read out, the places on its cover came before it.
                .accessibilityHidden(true)
                .clipShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Corner.card, style: .continuous).strokeBorder(Ember.line, lineWidth: 1))
                .shadow(color: Ember.shadow.opacity(0.16), radius: 12, y: 6)
            }
            .padding(.top, 12)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                let n = count ?? places.count
                Text(progress?.line ?? (n == 0 ? String(localized: "Nothing yet") : String(localized: "\(n) spots"))).font(Typo.secondary).foregroundStyle(Ember.ink2)
                if let byline { Text(byline).font(Typo.secondary.weight(.semibold)).foregroundStyle(Ember.kicker).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .frame(width: 136, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A list's cover: the photos of its first spots, up to four. With no photos, what's on it, in dark words on a plain card.
private struct ListCover: View {
    let places: [Place]
    @State private var pictured: [Place] = []

    private var found: [Place] { Array(places.prefix(8).filter { PlaceImages.shared.source($0) != nil }.prefix(4)) }

    var body: some View {
        Group {
            switch pictured.count {
            case 0: names
            case 1: thumb(0, 280, 300)
            case 2: VStack(spacing: 2) { thumb(0, 280, 150); thumb(1, 280, 150) }   // design-ok: the seam between photos
            case 3: VStack(spacing: 2) { thumb(0, 280, 150); HStack(spacing: 2) { thumb(1, 140, 150); thumb(2, 140, 150) } }   // design-ok: the seam between photos
            default: VStack(spacing: 2) { HStack(spacing: 2) { thumb(0, 140, 150); thumb(1, 140, 150) }; HStack(spacing: 2) { thumb(2, 140, 150); thumb(3, 140, 150) } }   // design-ok: the seam between photos
            }
        }
        .background(Theme.ground)
        .onAppear { pictured = found }
        .onChange(of: places) { _, _ in pictured = found }
        .onReceive(PlaceImages.shared.changed) { id in
            if places.contains(where: { $0.id == id }) { withAnimation(Weight.fade) { pictured = found } }
        }
        .task(id: places.prefix(4).map(\.id)) {
            for p in places.prefix(4) { _ = await PlaceImages.shared.image(for: p, size: CGSize(width: 120, height: 120)) }
            if pictured != found { pictured = found }   // a photo of yours that's gone since: its spot's name again, not an empty square
        }
    }

    private func thumb(_ i: Int, _ w: CGFloat, _ h: CGFloat) -> some View {
        PlaceThumb(place: pictured[i], size: CGSize(width: w, height: h), corner: 0).frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
    }

    private var names: some View {
        Theme.ground.overlay(Ember.wash)
            .overlay(alignment: .bottomLeading) {
                ViewThatFits(in: .vertical) {
                    ForEach([3, 2, 1], id: \.self) { n in
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(places.prefix(n)) { Text($0.name).fixedSize(horizontal: false, vertical: true) }
                        }
                    }
                }
                .scaledFont(17, .semibold, cap: 1.2).foregroundStyle(Ember.ink).multilineTextAlignment(.leading)
                .padding(12)
            }
    }
}

extension EnvironmentValues {
    /// A page that leads with one line of its own (a spot's verdict) sets its other headings a step or two under it.
    @Entry var titleStep = TypoStep.section
}

/// A section title in Ember: Bricolage, with an optional count beside it.
struct EmberTitle: View {
    let title: String
    var count: String? = nil
    @Environment(\.titleStep) private var step
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).typo(step).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
            if let count { Text(count).font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
