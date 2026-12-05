import SwiftUI
import MapKit

struct AddSpotView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var search = PlaceSearch()
    @FocusState private var focused: Bool
    @State private var category: String? = Launch.value("-cat")
    @State private var path: [MKMapItem] = []

    private let categories: [(String, String)] = [
        ("Near me", "location"), ("Coffee", "cup.and.saucer"), ("Brunch", "sun.horizon"),
        ("Dinner", "fork.knife"), ("Drinks", "wineglass"), ("Dessert", "birthday.cake"), ("Hawker", "takeoutbag.and.cup.and.straw"),
    ]

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Text("Add a spot").font(.system(size: 28, weight: .semibold)).kerning(-0.5)
                        Spacer()
                        CircleButton(icon: "xmark", label: "Close") { dismiss() }
                    }
                    .padding(.top, 20)

                    searchField

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(categories, id: \.0) { c in
                                Button { pick(c.0) } label: { Chip(text: c.0, icon: c.1, selected: category == c.0) }
                                    .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    .padding(.horizontal, -16)

                    results
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.ground)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: MKMapItem.self) { SpotPage(name: $0.name ?? "", item: $0) }
            .onAppear {
                if let q = Launch.value("-q") { search.query = q } else if category == nil { focused = true }
                if let c = category { pick(c) }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .medium)).foregroundStyle(.secondary)
            TextField("Restaurant, café or bar", text: $search.query)
                .font(.system(size: 17))
                .focused($focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onChange(of: search.query) { _, q in if !q.isEmpty { category = nil } }
            if !search.query.isEmpty {
                Button { search.query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 54)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(focused ? Theme.primary.opacity(0.5) : .clear, lineWidth: 1))
        .shadow(color: .black.opacity(0.05), radius: 12, y: 4)
    }

    @ViewBuilder private var results: some View {
        if !search.query.isEmpty {
            ResultList(title: "Places") {
                ForEach(search.completions, id: \.self) { c in
                    Button {
                        Task { if let item = await search.resolve(c) { path.append(item) } }
                    } label: { ResultRow(icon: "fork.knife", title: c.title, subtitle: c.subtitle) }
                    .buttonStyle(.plain)
                }
            }
        } else if let category {
            if search.locationDenied && category == "Near me" {
                Card { Text("Location is off for YourNextSpot. Turn it on in Settings to see spots around you.").font(.subheadline).foregroundStyle(.secondary) }
            } else if search.loading {
                HStack { Spacer(); ProgressView(); Spacer() }.padding(.top, 40)
            } else {
                ResultList(title: category) {
                    ForEach(search.items, id: \.self) { item in
                        NavigationLink(value: item) {
                            ResultRow(icon: Theme.icon(for: item.pointOfInterestCategory), title: item.name ?? "",
                                      subtitle: item.placemark.thoroughfare.map { "\($0) · \(item.placemark.locality ?? "Singapore")" } ?? (item.placemark.title ?? ""))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Eyebrow(text: "Other ways to add").padding(.leading, 4)
                VStack(spacing: 0) {
                    WayRow(icon: "link", title: "Paste a link", sub: "Google Maps, Instagram or a booking")
                    Divider().padding(.leading, 60)
                    WayRow(icon: "calendar", title: "From your calendar", sub: "Finds restaurant bookings")
                    Divider().padding(.leading, 60)
                    WayRow(icon: "photo.on.rectangle", title: "From a photo", sub: "Uses where and when it was taken")
                    Divider().padding(.leading, 60)
                    WayRow(icon: "shuffle", title: "Surprise me", sub: "Somewhere nearby you haven't been")
                }
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        }
    }

    private func pick(_ c: String) {
        focused = false
        search.query = ""
        category = c
        if c == "Near me" { search.findNearby() } else { Task { await search.search(c == "Hawker" ? "hawker centre" : c) } }
    }
}

struct ResultList<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Eyebrow(text: title).padding(.leading, 4)
            VStack(spacing: 0) { content }
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
}

struct ResultRow: View {
    let icon: String, title: String, subtitle: String
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.primary)
                    .frame(width: 36, height: 36)
                    .background(Theme.primary.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.medium)).lineLimit(1)
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            Divider().padding(.leading, 64)
        }
        .contentShape(Rectangle())
    }
}

struct WayRow: View {
    let icon: String, title: String, sub: String
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .frame(width: 36, height: 36)
                .background(Theme.secondary.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text(sub).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }
}
