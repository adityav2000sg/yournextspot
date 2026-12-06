import SwiftUI
import PhotosUI
import ContactsUI

/// Log a visit, or edit one you've logged: score, when, vibes, what you had, who with, photos, a note.
struct LogVisitView: View {
    let place: Place
    var editing: Visit? = nil
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var store: Store
    @State private var visitDate = Date.now
    @State private var result: LogResult?
    @State private var rating: Rating = .goBack
    @State private var rank: Int? = nil
    @State private var moment: String = ""
    @State private var momentTouched = false
    @State private var vibes: Set<String> = []
    @State private var answers: [String] = ["", ""]
    @State private var note = ""
    @State private var with: [String] = []
    @State private var picking = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var photos: [UIImage] = []
    @State private var keptPhotos: [String] = []
    @State private var savedVisit: Visit? = nil
    @State private var saving = false
    @State private var loaded = false
    @State private var confirmDelete = false

    private var tint: Color { place.experience.color }
    private var isEdit: Bool { editing != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header.staggerIn(0)
                    scoreCard.staggerIn(1)
                    field("When'd you go?") {
                        HStack {
                            DatePicker("Date", selection: $visitDate, in: ...Date.now, displayedComponents: [.date, .hourAndMinute])
                                .labelsHidden().tint(tint)
                            Spacer(minLength: 0)
                        }
                        FlowLayout(spacing: 8) {
                            ForEach(place.experience.moments, id: \.self) { m in
                                Button { momentTouched = true; moment = m } label: { TagChip(text: m, color: tint, selected: moment == m) }
                                    .buttonStyle(.pressable)
                            }
                        }
                    }
                    .staggerIn(2)
                    field("The vibe") {
                        FlowLayout(spacing: 8) {
                            ForEach(place.experience.vibes, id: \.self) { v in
                                Button { if vibes.contains(v) { vibes.remove(v) } else { vibes.insert(v) } } label: {
                                    TagChip(text: v, color: tint, selected: vibes.contains(v))
                                }
                                .buttonStyle(.pressable)
                            }
                        }
                    }
                    .staggerIn(3)
                    ReceiptButton(tint: tint) { r in
                        withAnimation(.snappy) {
                            if !r.items.isEmpty && answers[0].isEmpty { answers[0] = r.items.prefix(3).joined(separator: ", ") }
                            if let t = r.total, answers.count > 1 { answers[1] = t }
                        }
                    }
                    ForEach(Array(place.experience.questions.enumerated()), id: \.offset) { i, q in
                        field(q.label) {
                            TextField(q.placeholder, text: $answers[i])
                                .font(Typo.body)
                                .padding(14)
                                .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                    field("Who came along?") { withRow }
                    field("Pics or it didn't happen") { photoRow }
                    field("Notes to future you") {
                        TextField("What to order, what to skip, where to sit", text: $note, axis: .vertical)
                            .lineLimit(3...6)
                            .font(Typo.body)
                            .padding(14)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    if isEdit {
                        Button("Delete this visit", role: .destructive) { confirmDelete = true }
                            .font(Typo.body).frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                .padding(.horizontal, Theme.margin)
                .padding(.top, 8)
                .padding(.bottom, 200)
            }
            .background(Theme.ground)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isEdit ? "Edit visit" : "How'd it go?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                PrimaryButton(title: saving ? "Saving…" : (isEdit ? "Save changes" : "Log it")) { save() }
                    .padding(.horizontal, Theme.margin).padding(.vertical, 12)
                    .background(.bar)
            }
            .sheet(isPresented: $picking) {
                ContactPicker { names in with.append(contentsOf: names.filter { !with.contains($0) }) }
                    .ignoresSafeArea()
            }
            .fullScreenCover(item: $savedVisit) { v in
                MomentView(visit: v, rank: rank.map { $0 + 1 }, result: result ?? LogResult(spotNumber: store.spotCount, newArea: false, firstTime: true, visitsThisMonth: 1)) {
                    savedVisit = nil; dismiss()
                }
            }
            .confirmationDialog("Delete this visit and its photos?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let editing { withAnimation { store.deleteVisit(editing) } }
                    dismiss()
                }
            }
            .onChange(of: photoItems) { _, items in
                Task {
                    var loaded: [UIImage] = []
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) { loaded.append(img) }
                    }
                    withAnimation(.snappy) { photos = loaded }
                }
            }
            .onChange(of: visitDate) { _, d in
                if !momentTouched { withAnimation(.snappy) { moment = place.experience.moment(at: d) } }
            }
            .onAppear(perform: prefill)
        }
    }

    private func prefill() {
        guard !loaded else { return }
        loaded = true
        if let v = editing {
            visitDate = v.visitDate
            rating = v.rating
            moment = v.moment
            momentTouched = true
            vibes = Set(v.vibes)
            answers = place.experience.questions.map { v.answer($0.key) ?? "" }
            note = v.note
            with = v.with
            keptPhotos = v.photoFiles
            rank = store.ranked(place.experience).firstIndex(of: place)
        } else {
            moment = place.experience.defaultMoment
            if Launch.has("-moment") {
                savedVisit = Visit(id: "demo-moment", place: place, visitDate: .now, moment: moment, rating: .obsessed, rank: 1,
                                   vibes: [], answers: ["order": "Crab spaghettini"], note: "", with: ["Priya"])
            }
        }
    }

    private func save() {
        guard !saving else { return }
        saving = true
        let files = keptPhotos + photos.compactMap(Photos.save)
        if let editing { Photos.delete(editing.photoFiles.filter { !keptPhotos.contains($0) }) }
        var a: [String: String] = [:]
        // Keep answers to questions older builds asked, so editing never loses anything.
        if let editing {
            let current = Set(place.experience.questions.flatMap { [$0.key] + $0.legacy })
            for (k, v) in editing.answers where !current.contains(k) { a[k] = v }
        }
        for (i, q) in place.experience.questions.enumerated() where !answers[i].trimmingCharacters(in: .whitespaces).isEmpty {
            a[q.key] = answers[i].trimmingCharacters(in: .whitespaces)
        }
        let visit = Visit(id: editing?.id ?? UUID().uuidString.lowercased(), place: place, visitDate: visitDate, moment: moment, rating: rating,
                          rank: rank.map { $0 + 1 }, vibes: Array(vibes).sorted(), answers: a,
                          note: note.trimmingCharacters(in: .whitespacesAndNewlines), with: with, photoFiles: files)
        result = store.log(visit, rankPosition: rank)
        saving = false
        if isEdit {
            store.banner = "Updated \(place.name)."
            dismiss()
        } else {
            savedVisit = visit
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            PlaceThumb(place: place, size: CGSize(width: 150, height: 150), corner: 14).frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(place.name).font(Typo.title)
                Text(place.subtitle).font(Typo.secondary).foregroundStyle(.secondary)
            }
        }
    }

    private var scoreCard: some View {
        VStack(alignment: .leading, spacing: 20) {
            RatingSlider(rating: $rating)
            CardBox(padding: 18) { RankCompare(place: place, rank: $rank) }
        }
    }

    private var withRow: some View {
        FlowLayout(spacing: 8) {
            ForEach(with, id: \.self) { name in
                Button { withAnimation(.snappy) { with.removeAll { $0 == name } } } label: {
                    HStack(spacing: 6) {
                        Text(name)
                        Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                    }
                    .font(.system(size: 15, weight: .medium))
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Theme.fill, in: Capsule())
                }
                .buttonStyle(.pressable)
                .transition(.scale.combined(with: .opacity))
            }
            Button { picking = true } label: {
                Label("Add from Contacts", systemImage: "person.crop.circle.badge.plus")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.primary)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Theme.primary.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.pressable)
        }
    }

    private var photoRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                PhotosPicker(selection: $photoItems, maxSelectionCount: 10, matching: .images) {
                    VStack(spacing: 6) {
                        Image(systemName: "photo.badge.plus").font(.system(size: 22))
                        Text("Add").font(Typo.caption)
                    }
                    .foregroundStyle(Theme.primary)
                    .frame(width: 88, height: 88)
                    .background(Theme.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                ForEach(keptPhotos, id: \.self) { f in
                    if let img = Photos.load(f) {
                        Image(uiImage: img).resizable().scaledToFill()
                            .frame(width: 88, height: 88)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(alignment: .topTrailing) {
                                Button { withAnimation(.snappy) { keptPhotos.removeAll { $0 == f } } } label: {
                                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                                        .frame(width: 24, height: 24).background(.black.opacity(0.5), in: Circle())
                                }
                                .padding(5)
                                .accessibilityLabel("Remove photo")
                            }
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                ForEach(photos.indices, id: \.self) { i in
                    Image(uiImage: photos[i]).resizable().scaledToFill()
                        .frame(width: 88, height: 88)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .transition(.scale.combined(with: .opacity))
                }
                if photos.isEmpty && keptPhotos.isEmpty {
                    Label("Your pics stay private. Always.", systemImage: "lock.fill")
                        .font(Typo.caption).foregroundStyle(.secondary)
                        .padding(.leading, 4)
                }
            }
        }
    }

    private func field<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(Typo.headline)
            content()
        }
    }
}

// MARK: - The moment (after saving)

/// The celebration: the screen fills with the rating's colour, the picture lands, the count rolls over.
struct MomentView: View {
    let visit: Visit
    var rank: Int? = nil
    var result: LogResult
    var onDone: () -> Void
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @State private var stage = 0
    @State private var count = 0
    @State private var sharing = false
    @State private var breathe = false

    private var place: Place { visit.place }
    private var bg: Color { visit.rating.color }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 12)
            ZStack {
                ConfettiBurst(fire: stage >= 1)
                VisitHeroCard(visit: visit)
                    .frame(width: 230, height: 270)
                    .scaleEffect(stage >= 1 ? 1 : 0.4)
                    .opacity(stage >= 1 ? 1 : 0)
                    .overlay(alignment: .bottomTrailing) {
                        if result.newArea && !place.area.isEmpty {
                            StampView(area: place.area, cityName: store.city(for: place).name,
                                      date: visit.visitDate.formatted(.dateTime.month(.abbreviated).year()), experience: place.experience, size: 92)
                                .offset(x: 40, y: 34)
                                .scaleEffect(stage >= 2 ? 1 : 2.2)
                                .opacity(stage >= 2 ? 1 : 0)
                        }
                    }
            }
            .frame(height: 320)

            VStack(spacing: 6) {
                if result.firstTime {
                    HStack(spacing: 0) {
                        Text("Spot ")
                        Text("\(count)").contentTransition(.numericText(value: Double(count)))
                        Text("!")
                    }
                    .font(Typo.display(58))
                } else {
                    Text("Back again!").font(Typo.display(58))
                }
                Text(place.name).font(Typo.title).multilineTextAlignment(.center)
                Text(visit.rating.word).font(.system(size: 20, weight: .semibold))
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(.white.opacity(0.18), in: Capsule())
                    .padding(.top, 4)
            }
            .opacity(stage >= 2 ? 1 : 0)
            .offset(y: stage >= 2 ? 0 : 20)
            .padding(.top, 8)

            VStack(spacing: 10) {
                let lines = momentLines
                ForEach(Array(lines.enumerated()), id: \.offset) { i, l in
                    MomentLine(icon: l.0, text: l.1)
                        .opacity(stage >= 3 ? 1 : 0)
                        .offset(y: stage >= 3 ? 0 : 16)
                        .animation(.spring(duration: 0.5, bounce: 0.3).delay(Double(i) * 0.08), value: stage)
                }
            }
            .padding(.top, 18)
            .padding(.horizontal, Theme.margin)
            Spacer(minLength: 12)
            VStack(spacing: 12) {
                Button { sharing = true } label: {
                    Label("Show it off", systemImage: "square.and.arrow.up")
                        .font(Typo.headline)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundStyle(bg)
                        .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.pressable)
                Button(action: onDone) {
                    Text("Back to it").font(Typo.headline).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.pressable)
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 16)
            .opacity(stage >= 3 ? 1 : 0)
        }
        .foregroundStyle(.white)
        .background {
            ZStack {
                bg
                Circle().fill(.white.opacity(0.10)).frame(width: 520).offset(x: 160, y: -330)
                    .scaleEffect(breathe ? 1.08 : 0.94)
                Circle().fill(.black.opacity(0.08)).frame(width: 460).offset(x: -200, y: 380)
                    .scaleEffect(breathe ? 0.94 : 1.06)
            }
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 3).repeatForever(), value: breathe)
        }
        .sheet(isPresented: $sharing) { ShareComposer(content: ShareCardContent.make(place: place, visit: visit, store: store)) }
        .task { await play() }
        .sensoryFeedback(.impact(weight: .heavy), trigger: stage) { _, s in s == 1 }
        .sensoryFeedback(.success, trigger: stage) { _, s in s == 2 }
    }

    private var momentLines: [(String, String)] {
        var out: [(String, String)] = []
        if let rank { out.append(("trophy", "Straight in at #\(rank) of your \(place.experience.name.lowercased())")) }
        if result.newArea && !place.area.isEmpty { out.append(("map", "New area unlocked: \(place.area)")) }
        if result.visitsThisMonth > 2 { out.append(("flame", "\(result.visitsThisMonth) visits this month. On a roll.")) }
        if !visit.with.isEmpty { out.append(("person.2", "With \(visit.with.joined(separator: ", "))")) }
        return Array(out.prefix(3))
    }

    private func play() async {
        count = max(0, result.spotNumber - 1)
        breathe = true
        try? await Task.sleep(for: .milliseconds(120))
        withAnimation(.spring(duration: 0.55, bounce: 0.4)) { stage = 1 }
        try? await Task.sleep(for: .milliseconds(380))
        withAnimation(.spring(duration: 0.5, bounce: 0.3)) { stage = 2 }
        try? await Task.sleep(for: .milliseconds(250))
        withAnimation(.spring(duration: 0.6, bounce: 0.25)) { count = result.spotNumber }
        try? await Task.sleep(for: .milliseconds(250))
        withAnimation(.spring(duration: 0.5, bounce: 0.3)) { stage = 3 }
    }
}

/// The visit's picture as a card: your photo, or the street view, or the category mark.
struct VisitHeroCard: View {
    let visit: Visit
    var body: some View {
        Group {
            if let f = visit.photoFiles.first, let img = Photos.load(f) {
                Color.clear.overlay(Image(uiImage: img).resizable().scaledToFill())
            } else {
                PlaceThumb(place: visit.place, size: CGSize(width: 460, height: 540), corner: 0)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.white, lineWidth: 5))
        .shadow(color: .black.opacity(0.25), radius: 24, y: 14)
    }
}

/// Dots and pills that burst out from the middle and drift down. Round shapes only, nothing tilted.
struct ConfettiBurst: View {
    var fire: Bool
    private struct Bit { let angle: Double; let dist: Double; let size: Double; let pill: Bool; let shade: Int }
    /// Fixed scatter (not random per render), so the burst doesn't jump when the screen updates.
    private static func r(_ i: Int, _ k: Double) -> Double { let x = sin(Double(i) * 12.9898 + k) * 43758.5453; return x - floor(x) }
    private let bits: [Bit] = (0..<34).map { i in
        Bit(angle: Double(i) / 34 * 2 * .pi + (ConfettiBurst.r(i, 1) - 0.5) * 0.24,
            dist: 120 + ConfettiBurst.r(i, 2) * 90, size: 7 + ConfettiBurst.r(i, 3) * 7, pill: i % 3 == 0, shade: i % 3)
    }
    @State private var fall = false
    var body: some View {
        ZStack {
            ForEach(bits.indices, id: \.self) { i in
                let b = bits[i]
                let color: Color = b.shade == 0 ? .white : b.shade == 1 ? Theme.peach : Color(uiColor: UIColor(hex: 0xFFE7A8))
                Group {
                    if b.pill { Capsule().fill(color).frame(width: b.size, height: b.size * 2.2) }
                    else { Circle().fill(color).frame(width: b.size, height: b.size) }
                }
                .offset(x: fire ? cos(b.angle) * b.dist : 0, y: fire ? sin(b.angle) * b.dist + (fall ? 90 : 0) : 0)
                .opacity(fire ? (fall ? 0 : 1) : 0)
                .scaleEffect(fire ? 1 : 0.2)
            }
        }
        .allowsHitTesting(false)
        .onChange(of: fire) { _, f in
            guard f else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(700))
                withAnimation(.easeIn(duration: 1.2)) { fall = true }
            }
        }
    }
}

struct MomentLine: View {
    let icon: String
    let text: String
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).frame(width: 22)
            Text(text).font(Typo.body)
            Spacer()
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - Contacts (no permission needed for the system picker)

struct ContactPicker: UIViewControllerRepresentable {
    var onPick: ([String]) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }
    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let vc = CNContactPickerViewController()
        vc.delegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: CNContactPickerViewController, context: Context) {}

    final class Coordinator: NSObject, CNContactPickerDelegate {
        let onPick: ([String]) -> Void
        init(onPick: @escaping ([String]) -> Void) { self.onPick = onPick }
        func contactPicker(_ picker: CNContactPickerViewController, didSelect contacts: [CNContact]) {
            onPick(contacts.map { $0.givenName.isEmpty ? $0.familyName : $0.givenName })
        }
    }
}
