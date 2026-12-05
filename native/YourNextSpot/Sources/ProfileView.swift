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
                            Text("48 spots · since March 2024").font(Typo.secondary).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 6)
                }
                Section("Privacy") {
                    Toggle("Friends see my visits", isOn: $friendsSee)
                    Label("Photos are only ever visible to you", systemImage: "lock.fill")
                        .font(Typo.secondary).foregroundStyle(.secondary)
                }
                Section("Connections") {
                    Toggle("Read plans from Calendar", isOn: $calendar)
                    NavigationLink("Import from Notes or Sheets") { Text("Paste a list or upload a CSV.").padding() }
                    NavigationLink("Location") { Text("Used only to find spots near you.").padding() }
                }
                Section("Appearance") {
                    Picker("Appearance", selection: $appearance) {
                        Text("System").tag(0); Text("Light").tag(1); Text("Dark").tag(2)
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    ShareLink(item: "I'm logging my Singapore food spots on YourNextSpot. Join me: https://yournextspot.app/invite") {
                        Label("Invite friends", systemImage: "person.badge.plus")
                    }
                    Label("Export my data", systemImage: "square.and.arrow.up.on.square")
                }
                Section {
                    Button("Sign out", role: .destructive) {}
                }
            }
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
