import SwiftUI

/// Logging a visit: reached from "I've been here" or "Log a visit".
struct CheckInView: View {
    var spot = "Bar Cicheti"
    @Environment(\.dismiss) private var dismiss
    @State private var score = 9.1
    @State private var picked: Set<String> = ["Date night", "Buzzy"]
    @State private var meal = "Dinner"
    @State private var again = "Yes"
    private let vibes = ["Date night", "Buzzy", "Cosy", "Worth the wait", "Great service", "Loud", "Pricey", "Hidden gem"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    VStack(alignment: .leading, spacing: 4) {
                        Eyebrow(text: "Thursday 3 December")
                        Text("How was \(spot)?").font(.system(size: 28, weight: .regular)).kerning(-0.4)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(score, format: .number.precision(.fractionLength(1)))
                                .font(Theme.figure(64))
                                .contentTransition(.numericText(value: score))
                            Text("/ 10").font(.title3).foregroundStyle(.secondary)
                        }
                        Slider(value: $score, in: 1...10, step: 0.1)
                            .sensoryFeedback(.selection, trigger: Int(score))
                    }

                    Field(label: "Meal") {
                        Picker("Meal", selection: $meal) {
                            ForEach(["Breakfast", "Lunch", "Dinner", "Drinks"], id: \.self) { Text($0) }
                        }
                        .pickerStyle(.segmented)
                    }

                    Field(label: "The vibe") {
                        FlowLayout(spacing: 8) {
                            ForEach(vibes, id: \.self) { v in
                                Button {
                                    if picked.contains(v) { picked.remove(v) } else { picked.insert(v) }
                                } label: { Chip(text: v, selected: picked.contains(v)) }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    VStack(spacing: 0) {
                        DetailRow(label: "With", value: "Priya")
                        Hairline()
                        DetailRow(label: "Standout dish", value: "Crab spaghettini")
                        Hairline()
                        DetailRow(label: "Spent", value: "About S$140")
                        Hairline()
                    }

                    Field(label: "Photos · only you can see these") {
                        HStack(spacing: 8) {
                            PhotoTile(shade: 0.1).aspectRatio(1, contentMode: .fit)
                            PhotoTile(shade: 0.5).aspectRatio(1, contentMode: .fit)
                            PhotoTile(shade: 0.8).aspectRatio(1, contentMode: .fit)
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Theme.hairline)
                                .aspectRatio(1, contentMode: .fit)
                                .overlay(Image(systemName: "plus").foregroundStyle(.secondary))
                        }
                    }

                    Field(label: "Would you go back?") {
                        Picker("Go back", selection: $again) {
                            ForEach(["Yes", "Maybe", "No"], id: \.self) { Text($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                }
                .padding(20)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { dismiss() } }
            }
        }
    }
}

struct Field<Content: View>: View {
    let label: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Eyebrow(text: label)
            content
        }
    }
}

struct DetailRow: View {
    let label: String, value: String
    var body: some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).foregroundStyle(.secondary)
        }
        .padding(.vertical, 14)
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
