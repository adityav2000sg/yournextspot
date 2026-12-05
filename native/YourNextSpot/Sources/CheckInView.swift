import SwiftUI
import PhotosUI
import ContactsUI

/// Logging a visit: reached from "I've been here" or "Log a visit".
struct CheckInView: View {
    var spot = "Bar Cicheti"
    @Environment(\.dismiss) private var dismiss
    @State private var score = 9.1
    @State private var picked: Set<String> = ["Date night", "Buzzy"]
    @State private var meal = "Dinner"
    @State private var again = "Yes"
    @State private var notes = "Crab spaghettini was unreal. Sit at the counter next time."
    @State private var people: [String] = ["Priya"]
    @State private var pickingContact = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var photos: [UIImage] = []
    private let vibes = ["Date night", "Buzzy", "Cosy", "Worth the wait", "Great service", "Loud", "Pricey", "Hidden gem"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Eyebrow(text: "Thursday 3 December · \(meal)")
                        Text("How was \(spot)?").font(.system(size: 28, weight: .semibold)).kerning(-0.5)
                    }
                    .padding(.horizontal, 4).padding(.bottom, 6)

                    Card(padding: 18) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .center, spacing: 16) {
                                ScoreRing(score: score, size: 72, line: 5)
                                    .contentTransition(.numericText(value: score))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(Theme.verdict(score)).font(.title3.weight(.medium))
                                    Text("Drag to score it out of 10").font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                            Slider(value: $score, in: 1...10, step: 0.1)
                                .sensoryFeedback(.selection, trigger: Int(score))
                        }
                    }

                    Section2(title: "Meal") {
                        Picker("Meal", selection: $meal) {
                            ForEach(["Breakfast", "Lunch", "Dinner", "Drinks"], id: \.self) { Text($0) }
                        }
                        .pickerStyle(.segmented)
                    }

                    Section2(title: "The vibe") {
                        FlowLayout(spacing: 8) {
                            ForEach(vibes, id: \.self) { v in
                                Button {
                                    if picked.contains(v) { picked.remove(v) } else { picked.insert(v) }
                                } label: { VibeChip(text: v, selected: picked.contains(v)) }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Section2(title: "Notes") {
                        TextField("What stood out? What would you order again?", text: $notes, axis: .vertical)
                            .lineLimit(3...6)
                    }

                    Section2(title: "Who you went with") {
                        FlowLayout(spacing: 8) {
                            ForEach(people, id: \.self) { p in
                                HStack(spacing: 8) {
                                    Text(String(p.prefix(1))).font(.caption.weight(.semibold))
                                        .frame(width: 24, height: 24)
                                        .background(Theme.fill, in: Circle())
                                    Text(p).font(.subheadline.weight(.medium))
                                }
                                .padding(.leading, 4).padding(.trailing, 12).padding(.vertical, 4)
                                .background(Theme.ground, in: Capsule())
                            }
                            Button { pickingContact = true } label: {
                                Label("Add from Contacts", systemImage: "person.crop.circle.badge.plus")
                                    .font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .overlay(Capsule().strokeBorder(Theme.hairline))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Section2(title: "Photos", note: "Only you can see these") {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                            ForEach(photos.indices, id: \.self) { i in
                                Image(uiImage: photos[i]).resizable().scaledToFill()
                                    .frame(minWidth: 0, maxWidth: .infinity).aspectRatio(1, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            if photos.isEmpty {
                                PhotoTile(shade: 0.1).aspectRatio(1, contentMode: .fit)
                                PhotoTile(shade: 0.6).aspectRatio(1, contentMode: .fit)
                            }
                            PhotosPicker(selection: $photoItems, maxSelectionCount: 12, matching: .images) {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4]))
                                    .foregroundStyle(.tertiary)
                                    .aspectRatio(1, contentMode: .fit)
                                    .overlay(Image(systemName: "plus").foregroundStyle(.secondary))
                            }
                            .accessibilityLabel("Add photos")
                        }
                    }

                    Section2(title: "Would you go back?") {
                        Picker("Go back", selection: $again) {
                            ForEach(["Yes", "Maybe", "No"], id: \.self) { Text($0) }
                        }
                        .pickerStyle(.segmented)
                    }

                    ShareLink(item: shareText) {
                        Label("Share this moment", systemImage: "square.and.arrow.up")
                            .font(.body.weight(.medium))
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                }
                .padding(16)
            }
            .background(Theme.ground)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { dismiss() }.fontWeight(.medium) }
            }
            .sheet(isPresented: $pickingContact) {
                ContactPicker { name in if !people.contains(name) { people.append(name) } }
                    .ignoresSafeArea()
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
        }
    }

    private var shareText: String {
        "\(meal) at \(spot): \(Theme.verdict(score).lowercased()), \(String(format: "%.1f", score))/10. See the moment on YourNextSpot: https://yournextspot.netlify.app"
    }
}

/// A titled white card section on the grouped background.
struct Section2<Content: View>: View {
    let title: String
    var note: String? = nil
    @ViewBuilder var content: Content
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(title).font(.subheadline.weight(.medium))
                    Spacer()
                    if let note { Label(note, systemImage: "lock.fill").font(.caption).foregroundStyle(.secondary) }
                }
                content
            }
        }
    }
}

struct VibeChip: View {
    let text: String
    var selected = false
    var body: some View {
        Text(text)
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 13).padding(.vertical, 8)
            .foregroundStyle(selected ? Color(uiColor: .systemBackground) : .primary)
            .background(selected ? Color.primary : Theme.ground, in: Capsule())
    }
}

/// System contact picker: the person chooses one contact, no Contacts permission needed.
struct ContactPicker: UIViewControllerRepresentable {
    var onPick: (String) -> Void
    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let picker = CNContactPickerViewController()
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ vc: CNContactPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }
    final class Coordinator: NSObject, CNContactPickerDelegate {
        let onPick: (String) -> Void
        init(onPick: @escaping (String) -> Void) { self.onPick = onPick }
        func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
            let name = [contact.givenName, contact.familyName].filter { !$0.isEmpty }.joined(separator: " ")
            onPick(name.isEmpty ? "Friend" : name)
        }
    }
}

/// Wraps chips onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += size.width + spacing; rowH = max(rowH, size.height); maxX = max(maxX, x)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing; rowH = max(rowH, size.height)
        }
    }
}
