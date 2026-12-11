import SwiftUI

/// Home: one quiet row for bookings your calendar remembers, with their photos stacked, instead of a list of them.
struct CalendarHomeRow: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var watch = CalendarWatch.shared

    var body: some View {
        if !watch.unlogged.isEmpty {
            let n = watch.unlogged.count
            // The list opens from the app's root, not from this row: logging the last booking takes this row away,
            // and a sheet hung on it went too, taking the log screen and its "Logged" moment with it.
            Button { AppRouter.shared.openCalendar = true } label: {
                HStack(spacing: 12) {
                    ZStack(alignment: .leading) {
                        ForEach(Array(watch.unlogged.prefix(3).enumerated()), id: \.element.id) { i, b in
                            PlaceThumb(place: b.place, size: CGSize(width: 96, height: 96), corner: 10)
                                .frame(width: 36, height: 36)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.card, lineWidth: 2))
                                .offset(x: CGFloat(i) * 18)
                                .zIndex(Double(3 - i))
                        }
                    }
                    .frame(width: 36 + CGFloat(min(n, 3) - 1) * 18, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(n) \(n == 1 ? "booking" : "bookings") to log").font(Typo.headline).foregroundStyle(Theme.ink)
                        Text("From your calendar").font(Typo.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(.tertiary)
                }
                .padding(12)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("\(n) calendar \(n == 1 ? "booking" : "bookings") to log")
        }
    }
}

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
                        .frame(maxWidth: .infinity).padding(.top, 80)
                    }
                    ForEach(months) { m in
                        Section {
                            ForEach(m.bookings) { b in
                                BookingCard(booking: b, log: { logging = b },
                                            hide: { withAnimation(.snappy) { watch.hide(b) } })
                                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                            }
                        } header: {
                            HStack {
                                Text(m.title).font(Typo.headline)
                                Spacer()
                                Text("\(m.bookings.count)").font(Typo.secondary).foregroundStyle(.secondary)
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
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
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
        let meal = h < 11 ? "Breakfast" : h < 15 ? "Lunch" : h < 17 ? "Afternoon" : h < 22 ? "Dinner" : "Late"
        return "\(day) · \(meal)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Tap the photo or name to check it's the right place before logging.
            ZoomLink(value: Route.place(booking.place)) {
                VStack(alignment: .leading, spacing: 0) {
                    PlaceThumb(place: booking.place, size: CGSize(width: 720, height: 300), corner: 0)
                        .frame(maxWidth: .infinity).frame(height: 130).clipped()
                        .overlay(alignment: .topTrailing) { CheckPlaceTag().padding(10) }
                    HStack(spacing: 6) {
                        Text(booking.place.name).font(Typo.headline).foregroundStyle(Theme.ink).lineLimit(1)
                        Image(systemName: "chevron.right").scaledFont(12, .semibold, cap: 1.35).foregroundStyle(.tertiary)
                    }
                    .padding([.horizontal, .top], 14)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Logging from that place page then uses this booking's date, not today's.
            .simultaneousGesture(TapGesture().onEnded { CalendarWatch.shared.checking = booking })
            .accessibilityHint("Opens the place page")
            VStack(alignment: .leading, spacing: 4) {
                Text(when).font(Typo.secondary).foregroundStyle(.secondary)
                if let t = booking.title?.trimmingCharacters(in: .whitespaces), !t.isEmpty, t.lowercased() != booking.place.name.lowercased() {
                    Label(t, systemImage: "calendar").font(Typo.caption).foregroundStyle(.tertiary).lineLimit(1)
                }
                HStack(spacing: 10) {
                    Button(action: log) {
                        Text("Log it").font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.onPrimary)
                            .frame(maxWidth: .infinity, minHeight: 44).background(Theme.primary, in: Capsule())
                    }
                    Button(action: hide) {
                        Text("Not a visit").font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, minHeight: 44).background(Theme.ink.opacity(0.08), in: Capsule())
                    }
                }
                .buttonStyle(.pressable)
                .padding(.top, 8)
            }
            .padding(.horizontal, 14).padding(.bottom, 14).padding(.top, 4)
        }
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

/// "Check" on a photo: tap through to the place page to see it's the right spot.
struct CheckPlaceTag: View {
    var body: some View {
        Label("Check", systemImage: "magnifyingglass").scaledFont(12, .semibold)
            .foregroundStyle(.white).padding(.horizontal, 10).frame(height: 28)
            .background(.black.opacity(0.55), in: Capsule())
    }
}
