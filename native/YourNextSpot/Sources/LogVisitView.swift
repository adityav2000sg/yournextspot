import SwiftUI
import PhotosUI
import ContactsUI

/// Log a visit: score, moment, vibes, the experience's own questions, who with, photos, a note.
struct LogVisitView: View {
    let place: Place
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var store: Store
    @State private var visitDate = Date.now
    @State private var result: LogResult?
    @State private var rating: Rating = .goBack
    @State private var rank: Int? = nil
    @State private var moment: String = ""
    @State private var vibes: Set<String> = []
    @State private var answers: [String] = ["", ""]
    @State private var note = ""
    @State private var with: [String] = []
    @State private var picking = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var photos: [UIImage] = []
    @State private var saved = Launch.has("-moment")
    @State private var saving = false

    private var tint: Color { place.experience.color }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    scoreCard
                    field("When'd you go?") {
                        DatePicker("Date", selection: $visitDate, in: ...Date.now, displayedComponents: .date)
                            .labelsHidden().tint(tint)
                        FlowLayout(spacing: 8) {
                            ForEach(place.experience.moments, id: \.self) { m in
                                Button { moment = m } label: { TagChip(text: m, color: tint, selected: moment == m) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                    field("The vibe") {
                        FlowLayout(spacing: 8) {
                            ForEach(place.experience.vibes, id: \.self) { v in
                                Button { if vibes.contains(v) { vibes.remove(v) } else { vibes.insert(v) } } label: {
                                    TagChip(text: v, color: tint, selected: vibes.contains(v))
                                }
                                .buttonStyle(.plain)
                            }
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
                }
                .padding(.horizontal, Theme.margin)
                .padding(.top, 8)
                .padding(.bottom, 200)
            }
            .background(Theme.ground)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("How'd it go?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                PrimaryButton(title: saving ? "Saving…" : "Log it") { save() }
                    .padding(.horizontal, Theme.margin).padding(.vertical, 12)
                    .background(.bar)
            }
            .sheet(isPresented: $picking) {
                ContactPicker { names in with.append(contentsOf: names.filter { !with.contains($0) }) }
                    .ignoresSafeArea()
            }
            .fullScreenCover(isPresented: $saved) {
                MomentView(place: place, rating: rating, rank: rank.map { $0 + 1 }, with: with, result: result ?? LogResult(spotNumber: store.spotCount, newArea: true, firstTime: true, visitsThisMonth: 1)) { saved = false; dismiss() }
            }
            .onChange(of: photoItems) { _, items in
                Task {
                    var loaded: [UIImage] = []
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) { loaded.append(img) }
                    }
                    photos = loaded
                }
            }
            .onAppear { if moment.isEmpty { moment = place.experience.defaultMoment } }
        }
    }

    private func save() {
        guard !saving else { return }
        saving = true
        let files = photos.compactMap(Photos.save)
        var a: [String: String] = [:]
        for (i, q) in place.experience.questions.enumerated() where !answers[i].trimmingCharacters(in: .whitespaces).isEmpty {
            a[q.label] = answers[i].trimmingCharacters(in: .whitespaces)
        }
        let visit = Visit(id: UUID().uuidString.lowercased(), place: place, visitDate: visitDate, moment: moment, rating: rating,
                          rank: rank.map { $0 + 1 }, vibes: Array(vibes).sorted(), answers: a,
                          note: note.trimmingCharacters(in: .whitespacesAndNewlines), with: with, photoFiles: files)
        result = store.log(visit, rankPosition: rank)
        saved = true
        saving = false
    }

    private var header: some View {
        HStack(spacing: 14) {
            PhotoTile(experience: place.experience, corner: 14).frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(place.name).font(Typo.title)
                Text("\(place.cuisine) · \(place.area)").font(Typo.secondary).foregroundStyle(.secondary)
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
                Button { with.removeAll { $0 == name } } label: {
                    HStack(spacing: 6) {
                        Text(name)
                        Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                    }
                    .font(.system(size: 15, weight: .medium))
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Theme.fill, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            Button { picking = true } label: {
                Label("Add from Contacts", systemImage: "person.crop.circle.badge.plus")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.primary)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Theme.primary.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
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
                ForEach(photos.indices, id: \.self) { i in
                    Image(uiImage: photos[i]).resizable().scaledToFill()
                        .frame(width: 88, height: 88)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                if photos.isEmpty {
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

struct MomentView: View {
    let place: Place
    let rating: Rating
    var rank: Int? = nil
    let with: [String]
    var result: LogResult
    var onDone: () -> Void
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @State private var appear = false

    private var shareText: String {
        let link = session.user?.inviteUrl.map { " Come compare notes: \($0)" } ?? ""
        return "\(place.name): \(rating.word). I'm keeping score of every spot on YourNextSpot.\(link)"
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            VStack(spacing: 22) {
                StampView(area: place.area.ifEmpty(place.city), cityName: store.city(for: place).name, date: Date.now.formatted(.dateTime.month(.abbreviated).year()),
                          experience: place.experience, size: 170)
                    .scaleEffect(appear ? 1 : 1.6)
                    .opacity(appear ? 1 : 0)
                VStack(spacing: 6) {
                    if result.newArea {
                        Text("New area unlocked: \(place.area)!").font(Typo.secondary.weight(.medium)).opacity(0.85)
                    }
                    Text(result.firstTime ? "Spot \(result.spotNumber)!" : "Back again!").font(Typo.display(56))
                    Text(place.name).font(Typo.title)
                    ScoreBadge(rating: rating, large: true).padding(.top, 4)
                }
                .opacity(appear ? 1 : 0)
                .offset(y: appear ? 0 : 16)
                VStack(spacing: 10) {
                    if let rank { MomentLine(icon: "trophy", text: "Straight in at #\(rank) of your \(place.experience.name.lowercased())") }
                    if result.visitsThisMonth > 2 { MomentLine(icon: "flame", text: "\(result.visitsThisMonth) visits this month. Busy bee.") }
                    if !with.isEmpty { MomentLine(icon: "person.2", text: "Fun with \(with.joined(separator: ", "))") }
                }
                .padding(.top, 6)
                .opacity(appear ? 1 : 0)
            }
            .padding(.horizontal, Theme.margin)
            Spacer()
            VStack(spacing: 12) {
                ShareLink(item: shareText) {
                    Label("Show it off", systemImage: "square.and.arrow.up")
                        .font(Typo.headline)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundStyle(Theme.primary)
                        .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                Button(action: onDone) {
                    Text("Back to it").font(Typo.headline).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 16)
        }
        .foregroundStyle(.white)
        .background(Theme.primary.ignoresSafeArea())
        .onAppear { withAnimation(.spring(duration: 0.45, bounce: 0.35).delay(0.15)) { appear = true } }
        .sensoryFeedback(.success, trigger: appear)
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
