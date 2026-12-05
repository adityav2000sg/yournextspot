import SwiftUI
import PhotosUI
import ContactsUI

/// Log a visit: score, moment, vibes, the experience's own questions, who with, photos, a note.
struct LogVisitView: View {
    let place: Place
    @Environment(\.dismiss) private var dismiss
    @State private var rating: Rating = .goBack
    @State private var moment: String = ""
    @State private var vibes: Set<String> = []
    @State private var answers: [String] = ["", ""]
    @State private var note = ""
    @State private var with: [String] = []
    @State private var picking = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var photos: [UIImage] = []
    @State private var saved = Launch.has("-moment")

    private var tint: Color { place.experience.color }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    scoreCard
                    field("When'd you go?") {
                        HStack(spacing: 8) {
                            ForEach(place.experience.moments, id: \.self) { m in
                                Button { moment = m } label: { TagChip(text: m, color: tint, selected: moment == m) }
                                    .buttonStyle(.plain)
                            }
                        }
                    }
                    field("Vibe check") {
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
                .padding(.bottom, 120)
            }
            .background(Theme.ground)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("How'd it go?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                PrimaryButton(title: "Log it") { saved = true }
                    .padding(.horizontal, Theme.margin).padding(.vertical, 12)
                    .background(.bar)
            }
            .sheet(isPresented: $picking) {
                ContactPicker { names in with.append(contentsOf: names.filter { !with.contains($0) }) }
                    .ignoresSafeArea()
            }
            .fullScreenCover(isPresented: $saved) {
                MomentView(place: place, rating: rating, with: with) { saved = false; dismiss() }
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
            .onAppear { if moment.isEmpty { moment = place.experience.moments[2] } }
        }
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
        CardBox(padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                Text("So, how was it?").font(Typo.headline)
                HStack(spacing: 6) {
                    ForEach(Rating.allCases) { r in
                        let on = r == rating
                        Button { withAnimation(.snappy) { rating = r } } label: {
                            VStack(spacing: 6) {
                                Text(r.emoji).font(.system(size: on ? 32 : 26))
                                Text(r.short).font(.system(size: 13, weight: on ? .semibold : .regular))
                                    .lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .foregroundStyle(on ? Theme.onPrimary : .primary)
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                            .background(on ? tint : Theme.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .sensoryFeedback(.selection, trigger: rating)
                HStack(spacing: 8) {
                    Text(rating.word).font(.system(size: 20, weight: .semibold)).foregroundStyle(tint)
                    Text(rating.line).font(Typo.secondary).foregroundStyle(.secondary)
                }
                .contentTransition(.opacity)
            }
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
    let with: [String]
    var onDone: () -> Void
    @EnvironmentObject var store: Store
    @State private var appear = false

    private var spotNumber: Int { 59 }
    private var shareText: String {
        "\(place.name): \(rating.emoji) \(rating.word). I'm keeping score of every spot on YourNextSpot. Come compare notes: https://yournextspot.app/invite"
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            VStack(spacing: 22) {
                StampView(area: place.area, cityName: store.city(for: place).name, date: "Dec 2026",
                          experience: place.experience, size: 170, tilt: appear ? -4 : 8)
                    .scaleEffect(appear ? 1 : 1.6)
                    .opacity(appear ? 1 : 0)
                VStack(spacing: 6) {
                    Text("New area unlocked: \(place.area)!").font(Typo.secondary.weight(.medium)).opacity(0.85)
                    Text("Spot \(spotNumber)!").font(Typo.display(56))
                    Text(place.name).font(Typo.title)
                    ScoreBadge(rating: rating, large: true).padding(.top, 4)
                }
                .opacity(appear ? 1 : 0)
                .offset(y: appear ? 0 : 16)
                VStack(spacing: 10) {
                    MomentLine(icon: "flame", text: "10 visits this month. Busy bee.")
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
        .overlay(alignment: .topLeading) {
            BrandMark(direction: BrandDirection.all[0], size: 260, color: .white.opacity(0.08), cutout: Theme.primary)
                .offset(x: -90, y: -60).allowsHitTesting(false)
        }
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
