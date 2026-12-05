import SwiftUI

struct ProfileView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appearance") private var appearance = 0
    @State private var calendar = true
    @State private var friendsSee = true

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Text("A").font(.system(size: 26, weight: .semibold)).foregroundStyle(Theme.onPrimary)
                            .frame(width: 64, height: 64).background(Theme.primary, in: Circle())
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Aditya").font(Typo.title)
                            Text("58 spots across 2 cities").font(Typo.secondary).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 6)
                }
                Section("Privacy") {
                    Toggle("Let friends see my visits", isOn: $friendsSee)
                    Label("Your pics are for your eyes only", systemImage: "lock.fill")
                        .font(Typo.secondary).foregroundStyle(.secondary)
                }
                Section("Connections") {
                    Toggle("Spot bookings in my calendar", isOn: $calendar)
                    NavigationLink("Bring your Notes or Sheets list") { Text("Paste a list or upload a CSV. We'll do the rest.").padding() }
                    NavigationLink("Location") { Text("Used only to find spots near you.").padding() }
                }
                Section("Appearance") {
                    Picker("Appearance", selection: $appearance) {
                        Text("System").tag(0); Text("Light").tag(1); Text("Dark").tag(2)
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    ShareLink(item: "I'm keeping score of every spot I eat and drink at on YourNextSpot. Come compare notes: https://yournextspot.app/invite") {
                        Label("Bring a friend", systemImage: "person.badge.plus")
                    }
                    Label("Export everything", systemImage: "square.and.arrow.up.on.square")
                }
                Section {
                    Button("Sign out", role: .destructive) {}
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ground)
            .navigationTitle("You")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
