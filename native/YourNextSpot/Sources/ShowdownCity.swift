import SwiftUI
import MapKit

// MARK: - Picking a city (for a Showdown, the host only; for a trip): where you are, your cities, or any in the world

@MainActor
private final class CitySearch: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published var query = "" {
        didSet { if query.trimmingCharacters(in: .whitespaces).isEmpty { results = [] } else { completer.queryFragment = query } }
    }
    @Published private(set) var results: [MKLocalSearchCompletion] = []
    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = .address
        if #available(iOS 18, *) { completer.addressFilter = MKAddressFilter(including: [.locality, .administrativeArea]) }
    }
    nonisolated func completerDidUpdateResults(_ c: MKLocalSearchCompleter) {
        let r = Array(c.results.prefix(8))
        Task { @MainActor in self.results = self.query.trimmingCharacters(in: .whitespaces).isEmpty ? [] : r }
    }
    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {}

    func city(_ c: MKLocalSearchCompletion) async -> HereCity? {
        guard let item = try? await MKLocalSearch(request: MKLocalSearch.Request(completion: c)).start().mapItems.first else { return nil }
        return HereCity(item.placemark, at: item.placemark.coordinate)
    }
}

struct CityPicker: View {
    var title = String(localized: "Which city?")
    let current: String?
    var onPick: (HereCity) async -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var search = CitySearch()
    @ObservedObject private var where_ = Whereabouts.shared
    @State private var busy = false
    @State private var missed = false

    private var mine: [HereCity] {
        let store = Store.shared
        return store.cities.prefix(8).compactMap { c in
            guard !c.id.isEmpty, c.name != where_.city?.name, c.name != "Elsewhere" else { return nil }
            let country = (store.visits.map(\.place) + store.wantToGo).first { $0.cityKey == c.id && !$0.country.isEmpty }?.country ?? ""
            return HereCity(name: c.name, country: country, lat: c.lat, lng: c.lng)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if search.results.isEmpty {
                        if let here = where_.city { row(here.label, icon: "location.fill", detail: String(localized: "Where you are")) { await choose(here) } }
                        ForEach(mine, id: \.name) { c in row(c.name, icon: "mappin", detail: nil) { await choose(c) } }
                    } else {
                        ForEach(Array(search.results.enumerated()), id: \.offset) { _, r in
                            row(r.title, icon: "mappin", detail: r.subtitle.isEmpty ? nil : r.subtitle) { await choose(await search.city(r)) }
                        }
                    }
                    if missed { Text("Couldn't find that one. Try the city's full name.").font(Typo.secondary).foregroundStyle(Ember.ink2).padding(.top, 8) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin).padding(.bottom, 32)
                .disabled(busy)
            }
            .searchable(text: $search.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Any city")
            .background(Theme.ground)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
        }
    }

    private func choose(_ c: HereCity?) async {
        guard let c else { missed = true; return }
        busy = true
        await onPick(c)
        busy = false
        dismiss()
    }

    private func row(_ title: String, icon: String, detail: String?, _ tap: @escaping () async -> Void) -> some View {
        VStack(spacing: 0) {
            Button { missed = false; Task { await tap() } } label: {
                HStack(spacing: 12) {
                    Image(systemName: icon).scaledFont(15, .semibold, cap: 1.35).foregroundStyle(Ember.kicker).frame(width: 24)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(Typo.headline).foregroundStyle(Ember.ink)
                        if let detail { Text(detail).font(Typo.secondary).foregroundStyle(Ember.ink2) }
                    }
                    Spacer(minLength: 8)
                    if title == current { Image(systemName: "checkmark").scaledFont(14, .bold, cap: 1.35).foregroundStyle(Ember.kicker) }
                }
                .frame(minHeight: 56).contentShape(Rectangle())
            }
            .buttonStyle(.row)
            Hairline()
        }
    }
}
