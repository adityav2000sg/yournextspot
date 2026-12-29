import SwiftUI

/// The bookings to log, a card each, grouped by month, newest first.
struct CalendarInboxView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var watch = CalendarWatch.shared
    @State private var logging: CalendarWatch.Booking?
    @State private var showAll = false

    private struct Month: Identifiable { let id: Date; let title: String; let bookings: [CalendarWatch.Booking] }

    private var months: [Month] {
        let cal = Calendar.current
        let groups = Dictionary(grouping: watch.unlogged) { cal.dateInterval(of: .month, for: $0.date)?.start ?? $0.date }
        let thisYear = cal.component(.year, from: .now)
        return groups.keys.sorted(by: >).map { start in
            let title = cal.component(.year, from: start) == thisYear
                ? start.formatted(.dateTime.month(.wide))
                : start.formatted(.dateTime.month(.wide).year())
            return Month(id: start, title: title, bookings: groups[start, default: []].sorted { $0.date > $1.date })
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12, pinnedViews: .sectionHeaders) {
                    if watch.unlogged.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill").scaledFont(34, cap: 1.35).foregroundStyle(Theme.primaryText)
                            Text(watch.scanning ? "Looking through your calendar…" : "All caught up").font(Typo.headline)
                        }
                        .frame(maxWidth: .infinity).padding(.top, 48)
                    }
                    ForEach(months) { m in
                        Section {
                            ForEach(m.bookings) { b in
                                BookingCard(booking: b, log: { logging = b },
                                            hide: { withAnimation(Weight.settle) { watch.hide(b) } })
                                    .transition(.opacity)
                            }
                        } header: {
                            HStack {
                                Text(m.title).font(Typo.headline)
                                Spacer()
                                Text("\(m.bookings.count)").font(Typo.secondary).foregroundStyle(Ember.ink2)
                            }
                            .padding(.vertical, 8)
                            .background(Theme.ground)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .background(Theme.ground.ignoresSafeArea())
            .navigationTitle("From your calendar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { showAll = true } label: { Image(systemName: "magnifyingglass") }
                        .accessibilityLabel("Search, logged and hidden bookings")
                }
            }
            .appDestinations()
            .task { await watch.scan(store: store) }
            // Back from checking a place: whatever you open next isn't that booking any more.
            .onAppear { watch.checking = nil }
            // Logged from the place page instead of Log it: move those bookings along too.
            .onChange(of: store.visits.count) { _, _ in watch.sweep(store: store) }
            .sheet(item: $logging) { b in
                LogVisitView(place: b.place, date: b.date).onDisappear { watch.finished(b, store: store) }
            }
            .sheet(isPresented: $showAll) { CalendarFindsView() }
        }
        .plainPushes()
        .sessionErrors()
    }
}

private struct BookingCard: View {
    let booking: CalendarWatch.Booking
    var log: () -> Void
    var hide: () -> Void

    private var when: String {
        let d = booking.date
        let sameYear = Calendar.current.isDate(d, equalTo: .now, toGranularity: .year)
        let day = sameYear ? d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
                           : d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        let h = c.hour ?? 0
        // Midnight on the dot is an all-day event: no meal to name.
        if h == 0 && (c.minute ?? 0) == 0 { return day }
        let meal = h < 11 ? String(localized: "Breakfast") : h < 15 ? String(localized: "Lunch") : h < 17 ? String(localized: "Afternoon") : h < 22 ? String(localized: "Dinner") : String(localized: "Late")
        return "\(day) · \(meal)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Tap the photo or name to check it's the right place before logging.
            ZoomLink(value: Route.place(booking.place)) {
                VStack(alignment: .leading, spacing: 0) {
                    PlaceThumb(place: booking.place, size: CGSize(width: 720, height: 300), corner: 0)
                        .frame(maxWidth: .infinity).frame(height: 130).clipped()
                        .overlay(alignment: .topTrailing) { CheckPlaceTag().padding(12) }
                    HStack(spacing: 8) {
                        Text(booking.place.name).font(Typo.headline).foregroundStyle(Theme.ink).lineLimit(4).minimumScaleFactor(0.75)
                        Image(systemName: "chevron.right").scaledFont(12, .semibold, cap: 1.35).foregroundStyle(Ember.ink3)
                    }
                    .padding([.horizontal, .top], 16)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Logging from that place page then uses this booking's date, not today's.
            .simultaneousGesture(TapGesture().onEnded { CalendarWatch.shared.checking = booking })
            .accessibilityHint("Opens the place page")
            VStack(alignment: .leading, spacing: 4) {
                Text(when).font(Typo.secondary).foregroundStyle(Ember.ink2)
                if let t = booking.title?.trimmingCharacters(in: .whitespaces), !t.isEmpty, t.lowercased() != booking.place.name.lowercased() {
                    Label(t, systemImage: "calendar").font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1)
                }
                HStack(spacing: 12) {
                    Button(action: log) {
                        Text("Log it").font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.onPrimary)
                            .frame(maxWidth: .infinity, minHeight: 44).emberFill(Capsule())
                    }
                    Button(action: hide) {
                        Text("Not a visit").font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, minHeight: 44).background(Theme.ink.opacity(0.08), in: Capsule())
                    }
                }
                .buttonStyle(.pressable)
                .padding(.top, 8)
            }
            .padding(.horizontal, 16).padding(.bottom, 16).padding(.top, 4)
        }
        .background(Ember.ink.opacity(0.045))
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

/// "Check" on a photo: tap through to the place page to see it's the right spot.
struct CheckPlaceTag: View {
    var body: some View {
        Label("Check", systemImage: "magnifyingglass").scaledFont(13, .semibold)
            .foregroundStyle(.white).padding(.horizontal, 12).frame(height: 28)
            .background(.black.opacity(0.55), in: Capsule())
    }
}
