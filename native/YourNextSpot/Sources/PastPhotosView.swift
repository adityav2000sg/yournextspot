#if !APPCLIP
import SwiftUI
import MapKit
import PhotosUI

// MARK: - Pick photos, say where and how
//
// One question at a time, as everywhere in Chili: where first, then how it was. Close keeps the rest for later.

struct PastPhotosView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var past = PastFinds.shared
    @State private var picked: [PhotosPickerItem] = []
    /// Where it was, for the find on screen.
    @State private var place: Place?
    @State private var verdict: Rating?
    @State private var keepPhotos = false
    @State private var finding = false
    @State private var logged = 0
    @State private var taps = 0

    @ObservedObject private var pro = Pro.shared
    @State private var ask: ProAsk?
    private var find: PastFind? { past.finds.first { PastFinds.isFree($0.date) } }
    /// Kept here and never asked about until they want to go further back than a year.
    private var older: PastFind? { past.finds.first { !PastFinds.isFree($0.date) } }
    private var fresh: Bool { past.finds.isEmpty && past.waiting.isEmpty && past.reading == nil && logged == 0 && past.left == PastFinds.Left() }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if let f = find {
                        card(f)
                            .id(f.id)
                            .transition(.nextCard)
                        under(f)
                        if past.reading != nil || past.looking { working }
                    } else if past.reading != nil || past.looking {
                        working.padding(.top, 48)
                    } else if fresh {
                        intro
                    } else {
                        finished
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 24)
                .readableColumn()
            }
            .background(Theme.ground.ignoresSafeArea())
            .navigationTitle("From your photos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.ground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .sensoryFeedback(.selection, trigger: taps)
            .sheet(isPresented: $finding) {
                if let f = find { PastPlaceSearch(find: f) { p in choose(p) }.environmentObject(store) }
            }
            .onChange(of: picked) { _, items in
                guard !items.isEmpty else { return }
                picked = []
                past.add(items)
            }
            .onChange(of: find?.id) { _, _ in place = nil; verdict = nil }
            .task { past.resume() }
            .proAsk($ask, then: {})
        }
        .sessionErrors()
    }

    // MARK: Before and after

    private var intro: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Remember that one place?").typo(.title).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
            Text("Pick photos from places you've been: the plate, the menu, the sign outside, the round of drinks. Chili works out where it could have been and asks you.")
                .font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            picker(String(localized: "Pick photos"))
            Label("Your photos are read on your phone. Nothing is uploaded.", systemImage: "lock.fill")
                .font(Typo.caption).foregroundStyle(Ember.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 24)
    }

    private var finished: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(past.stalled ? "Apple Maps isn't answering." : older != nil ? "Some of these are from over a year ago." : logged > 0 ? "That's all of them." : "Nothing left to ask.")
                .typo(.title).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
            if past.stalled {
                Text("The rest of your photos are kept here. Try again in a minute.").font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                EmberButton(title: String(localized: "Try again")) { past.resume() }
            } else {
                if older != nil {
                    Text("Working out where those were is part of Chili Pro. They're kept here, and adding a place by hand is free however long ago it was.").font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    EmberButton(title: String(localized: "Look further back")) { ask = .past(nil) }.accessibilityIdentifier("pastOlder")
                }
                leftOut
                picker(logged > 0 ? String(localized: "Pick more photos") : String(localized: "Pick other photos"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 24)
    }

    /// Why a photo didn't turn into a question.
    @ViewBuilder private var leftOut: some View {
        let l = past.left
        VStack(alignment: .leading, spacing: 8) {
            if l.blind > 0 { Text("Some photos don't say where or when they were taken. When you pick, check that Location is on under Options.") }
            if l.other > 0 { Text("Some had nowhere to eat or drink nearby, or were taken where you are most days.") }
            if l.logged > 0 { Text("Some are from visits already on your map.") }
            if l.unread > 0 { Text("Some photos couldn't be opened.") }
        }
        .font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
    }

    private func picker(_ title: String) -> some View {
        PhotosPicker(selection: $picked, maxSelectionCount: 40, matching: .images, preferredItemEncoding: .current) {
            Label { Text(title).multilineTextAlignment(.center) } icon: { Image(systemName: "photo.on.rectangle.angled") }
        }
        .buttonStyle(EmberButtonStyle())
        .accessibilityIdentifier("pastPick")
    }

    private var working: some View {
        HStack(spacing: 12) {
            ProgressView().tint(Ember.ink)
            if let r = past.reading { Text("Reading photo \(min(r.done + 1, r.of)) of \(r.of)") } else { Text("Looking at what's around there") }
        }
        .font(Typo.secondary).foregroundStyle(Ember.ink2)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: The question

    private func card(_ f: PastFind) -> some View {
        VStack(spacing: 0) {
            FindPhotos(files: f.files, title: place?.name ?? String(localized: "Where was this?"), subtitle: Self.when(f.date), height: place == nil ? 260 : 320)
            VStack(alignment: .leading, spacing: 12) {
                if let p = place {
                    QuestionLine(decline: String(localized: "Somewhere else"), hidden: verdict != nil) { withAnimation(Weight.settle) { place = nil } }
                    VerdictButtons(picked: verdict) { r in answer(f, p, r) }.accessibilityIdentifier("pastVerdict")
                    Hairline()
                    Toggle(isOn: $keepPhotos) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(f.files.count == 1 ? "Add this photo to the visit" : "Add these photos to the visit").font(Typo.headline).foregroundStyle(Ember.ink)
                            Text(photoLine).font(Typo.secondary).foregroundStyle(Ember.ink2)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .tint(Ember.ember)
                    .padding(.horizontal, 8)
                } else {
                    Text(Self.why(f)).font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 8)
                    if !f.options.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(Array(f.options.enumerated()), id: \.element.id) { i, o in
                                if i > 0 { Hairline().padding(.leading, 8) }
                                row(o.place)
                            }
                        }
                    }
                    if f.options.isEmpty { EmberButton(title: String(localized: "Find the place"), icon: "magnifyingglass") { finding = true } }
                    else { GlassButton(title: String(localized: "Somewhere else"), height: 52, wide: true) { finding = true } }
                }
            }
            .padding(16)
        }
        .questionPlate(behind: past.finds.filter { PastFinds.isFree($0.date) }.count - 1)
    }

    private func row(_ p: Place) -> some View {
        Button { choose(p) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.name).font(Typo.headline).foregroundStyle(Ember.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Text(p.kindLine).font(Typo.secondary).foregroundStyle(Ember.ink2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                EmberChevron()
            }
            .padding(.horizontal, 8).padding(.vertical, 12).frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
    }

    @ViewBuilder private func under(_ f: PastFind) -> some View {
        Group {
            if let p = place {
                // Later keeps the place and the day, not the photo. With the photo wanted on it, it waits for the verdict.
                if !keepPhotos { TextLink(title: String(localized: "Rate it later"), chevron: false) { withAnimation(Weight.settle) { logged += 1; past.later(f, p) } } }
            } else {
                TextLink(title: String(localized: "Skip this one"), chevron: false) { withAnimation(Weight.settle) { past.drop(f) } }.accessibilityIdentifier("pastSkip")
            }
        }
        .frame(minHeight: 44)
        .disabled(verdict != nil)
    }

    private var photoLine: String {
        guard keepPhotos else { return String(localized: "Off, nothing leaves this phone but the visit.") }
        if let a = Session.shared.user?.account, Session.shared.user?.shareVisits != false {
            return a == "public" ? String(localized: "On, it's backed up to your account and anyone on Chili can see it on your visit.")
                : String(localized: "On, it's backed up to your account and your followers can see it on your visit.")
        }
        return Session.shared.user?.photosShown == true && Session.shared.user?.shareVisits != false
            ? String(localized: "On, it's backed up to your account and friends can see it on your visit.")
            : String(localized: "On, it's backed up to your account and only you can see it.")
    }

    private func choose(_ p: Place) {
        taps += 1
        withAnimation(Weight.settle) { place = p }
    }

    /// The pick shows for a moment, lands with a thud, and the next photo comes up.
    private func answer(_ f: PastFind, _ p: Place, _ r: Rating) {
        guard verdict == nil else { return }
        verdict = r
        Haptics.verdictSaved()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(320))
            withAnimation(Weight.settle) { logged += 1; past.log(f, p, r, photos: keepPhotos, in: store) }
            verdict = nil
        }
    }

    /// "Saturday 7 February 2026, 20:14", in the phone's own way.
    static func when(_ d: Date) -> String { d.formatted(.dateTime.weekday(.wide).day().month(.wide).year().hour().minute()) }

    /// What the guess rests on, so it can be judged.
    static func why(_ f: PastFind) -> String {
        guard let o = f.options.first else {
            return f.sitting.vague ? String(localized: "This photo only knows roughly where it was taken.") : String(localized: "There's a lot to eat and drink around there, so we won't guess.")
        }
        let n = o.place.name
        if o.clues.contains(.read), o.clues.contains(.booked) { return String(localized: "\(n) is in your photo, and in your calendar that day.") }
        if o.clues.contains(.read) { return String(localized: "We read \(n) in your photo.") }
        if o.clues.contains(.booked) { return String(localized: "\(n) was in your calendar that day.") }
        if o.clues.contains(.history) { return String(localized: "\(n) is in the history you brought in.") }
        return f.options.count == 1 ? String(localized: "The only place we found right there.") : String(localized: "These are the places we found right there.")
    }
}

/// The photos of one sitting, with the question on the shade.
private struct FindPhotos: View {
    let files: [String], title: String, subtitle: String
    let height: CGFloat
    @State private var on = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            FullName(title, step: .large).foregroundStyle(Ember.paper)
            Text(subtitle).scaledFont(15, cap: 1.5).foregroundStyle(Ember.paper.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .padding(.trailing, files.count > 1 ? 48 : 0)
        .frame(maxWidth: .infinity, minHeight: height, alignment: .bottomLeading)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            FindPhoto(file: files[min(on, files.count - 1)])
                .overlay(LinearGradient(colors: [.clear, .black.opacity(0.72)], startPoint: UnitPoint(x: 0.5, y: 0.35), endPoint: .bottom))
        }
        .clipped()
        .overlay(alignment: .bottomTrailing) {
            if files.count > 1 {
                IconCircle(icon: "photo.stack", label: String(localized: "Next photo"), size: 44, overImagery: true) { withAnimation(Weight.fade) { on = (on + 1) % files.count } }
                    .padding(16)
            }
        }
        .sameInBothModes()
    }
}

private struct FindPhoto: View {
    let file: String
    @State private var image: UIImage?
    var body: some View {
        Color.clear
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill().transition(.opacity) } else { Ember.ink3.opacity(0.2) }   // design-ok: while it loads
            }
            .clipped()
            .accessibilityLabel("Your photo")
            .task(id: file) {
                let i = await PastFinds.ready(file)
                guard !Task.isCancelled else { return }
                withAnimation(Weight.fade) { image = i }
            }
    }
}

/// Everything to eat or drink right where the photo was taken, and a search for the rest.
private struct PastPlaceSearch: View {
    let find: PastFind
    var pick: (Place) -> Void
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var search = PlaceSearch()
    @State private var around: [Place]?
    @State private var adding: PlaceToAdd?
    @FocusState private var typing: Bool

    private var typed: String { search.query.trimmingCharacters(in: .whitespaces) }
    private var here: CLLocation { CLLocation(latitude: find.near.latitude, longitude: find.near.longitude) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    TextField("", text: $search.query).hint("Name of the place", empty: search.query.isEmpty)
                        .font(Typo.body).focused($typing).submitLabel(.search).autocorrectionDisabled()
                        .padding(.horizontal, 16).frame(minHeight: 54)
                        .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                    if typed.count >= 2 {
                        if !search.items.isEmpty {
                            ResultGroup(title: String(localized: "Places by that name")) {
                                ForEach(search.items.prefix(12).map { Place(item: $0) }) { p in row(p) }
                            }
                        } else if search.loading { ProgressView().frame(maxWidth: .infinity) }
                        TextLink(title: String(localized: "Can't find it? Add it")) { adding = PlaceToAdd(name: typed, near: find.near, exact: !find.sitting.vague) }
                            .frame(minHeight: 44)
                    } else if let around {
                        if !around.isEmpty {
                            ResultGroup(title: String(localized: "Right where it was taken")) { ForEach(around) { p in row(p) } }
                        }
                    } else { ProgressView().frame(maxWidth: .infinity) }
                }
                .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 24)
                .readableColumn()
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.ground)
            .navigationTitle("Where was this?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.ground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .sheet(item: $adding) { a in AddPlaceSheet(start: a) { p in done(p) }.environmentObject(store) }
        }
        .task {
            search.setRegion(center: find.near, span: find.sitting.vague ? 0.05 : 0.01)
            if find.sitting.vague { around = []; typing = true; return }
            around = await PlaceSearch.around(find.near, radius: 150).map { Place(item: $0) }
        }
    }

    private func row(_ p: Place) -> some View {
        Button { done(p) } label: { PlaceResultRow(place: p, here: find.sitting.vague ? nil : here, badge: nil) }.buttonStyle(.pressable)
    }
    private func done(_ p: Place) { dismiss(); pick(p) }
}
#endif
