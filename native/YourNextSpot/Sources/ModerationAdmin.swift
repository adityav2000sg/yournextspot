import SwiftUI

// MARK: - Reports, for Chili's editors: comments, visits and people someone reported. Remove, dismiss or ban.

struct ModerationReport: Decodable, Identifiable {
    struct Who: Decodable { let id: String; let name: String; var banned: Bool? }
    let id: String
    let kind: String
    let reason: String
    let details: String?
    let commentText: String?
    var reportedUser: Who?
    let reporters: Int
    let createdAt: String
    var date: Date? {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: createdAt) ?? ISO8601DateFormatter().date(from: createdAt)
    }
}

/// Someone with a set username who'd like another one.
struct UsernameChangeAsk: Decodable, Identifiable {
    let id: String
    let name: String
    let from: String
    let to: String
    let reason: String?
    let free: Bool
}

struct ModerationAdminView: View {
    private struct Done: Decodable {}
    private struct Drill: Decodable { let at: String?; let ok: Bool?; let rows: Int? }
    private enum Ask: Identifiable {
        case remove(ModerationReport), ban(ModerationReport), rename(UsernameChangeAsk)
        var id: String { switch self { case .remove(let r): "r" + r.id; case .ban(let r): "b" + r.id; case .rename(let u): "u" + u.id } }
    }
    @State private var reports: [ModerationReport]?
    @State private var names: [UsernameChangeAsk] = []
    @State private var drill: Drill?
    @State private var drillKnown = false
    @State private var failure: String?
    @State private var problem: String?
    @State private var asking: Ask?
    @State private var working: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if !names.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        EmberTitle(title: "Username changes", count: "\(names.count)")
                        ForEach(names) { nameRow($0); Hairline() }
                    }
                }
                if let reports {
                    VStack(alignment: .leading, spacing: 4) {
                        EmberTitle(title: "Reports", count: reports.isEmpty ? nil : "\(reports.count)")
                        if reports.isEmpty { Text("Nothing to look at.").font(Typo.body).foregroundStyle(Ember.ink2).padding(.top, 8) }
                        ForEach(reports) { row($0); Hairline() }
                    }
                } else if let failure {
                    LoadFailedRow(title: "Couldn't load the reports.", subtitle: failure) { await load() }
                } else { ProgressView().frame(maxWidth: .infinity).padding(.top, 48) }
                if drillKnown {
                    VStack(alignment: .leading, spacing: 8) {
                        EmberTitle(title: "Backup check")
                        Label(drillLine, systemImage: drill?.ok == true ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(Typo.body).foregroundStyle(drill?.ok == true ? Ember.ink : Ember.kicker)
                    }
                }
            }
            // Nothing left to look at is a few short words: without this the page shrinks to their width, cream and all.
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 32).readableColumn()
        }
        .background(Theme.ground)
        .navigationTitle("Reports")
        .navigationBarTitleDisplayMode(.inline)
        .pullToRefresh { await load() }
        .task { if reports == nil { await load() } }
        .confirmationDialog(title, isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible, presenting: asking) { a in
            switch a {
            case .remove(let r):
                Button("Delete and tell them", role: .destructive) { act(r, "POST", "/admin/reports/\(r.id)/hide") }
                Button("Delete without telling them", role: .destructive) { act(r, "POST", "/admin/reports/\(r.id)/hide", tell: false) }
            case .ban(let r):
                Button("Ban and tell them", role: .destructive) { ban(r) }
                Button("Ban without telling them", role: .destructive) { ban(r, tell: false) }
            case .rename(let u): Button("Change it") { answer(u, yes: true) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { a in
            switch a {
            case .remove(let r): Text((r.kind == "visit" ? "The whole visit is deleted from their account." : "The \(r.kind) is deleted.") + " This can't be undone. If the police may need to know, delete without telling them.")
            case .rename(let u): Text("@\(u.from) stays held, so nobody else can take it. Links to their city guides with the old name stop working.")
            case .ban: Text("Nobody sees them, and they see nobody, until you lift it. They keep their own places. Their open reports are closed.")
            }
        }
        .alert("That didn't work", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) { Button("OK") {} } message: { Text(problem ?? "") }
    }

    private var title: String {
        switch asking {
        case .remove(let r): r.kind == "visit" ? "Delete this visit?" : "Delete this \(r.kind)?"
        case .ban(let r): "Ban \(r.reportedUser?.name ?? "them")?"
        case .rename(let u): "Make @\(u.from) @\(u.to)?"
        case nil: ""
        }
    }
    private var drillLine: String {
        guard let d = drill else { return "No restore has been tested yet." }
        let day = d.at.map { String($0.prefix(10)) } ?? "an unknown day"
        return d.ok == true ? "Last restore worked: \((d.rows ?? 0).formatted()) rows on \(day)." : "The last restore failed, on \(day)."
    }

    private func nameRow(_ u: UsernameChangeAsk) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("@\(u.from) to @\(u.to)").font(Typo.headline).foregroundStyle(Ember.ink)
                if let why = u.reason, !why.isEmpty { Text("\u{201C}\(why)\u{201D}").font(Typo.body).foregroundStyle(Ember.ink) }
                Text(u.free ? u.name : "\(u.name) · @\(u.to) has been taken since").font(Typo.secondary).foregroundStyle(Ember.ink2)
            }
            FlowLayout(spacing: 8) {
                if u.free { Button("Change it") { asking = .rename(u) }.buttonStyle(.glass(height: 44)) }
                Button("Say no") { answer(u, yes: false) }.buttonStyle(.glass(height: 44))
                if working == u.id { ProgressView() }
            }
            .disabled(working != nil)
        }
        .padding(.vertical, 16)
    }

    private func answer(_ u: UsernameChangeAsk, yes: Bool) {
        guard working == nil else { return }
        struct Body: Encodable { let username: String }
        working = u.id
        Task {
            defer { working = nil }
            do {
                let _: Done = try await API.call("POST", "/admin/username-requests/\(u.id)/\(yes ? "approve" : "decline")", body: Body(username: u.to))
                withAnimation(Weight.fade) { names.removeAll { $0.id == u.id } }
            } catch { problem = (error as? LocalizedError)?.errorDescription ?? "Try again." }
        }
    }

    private func row(_ r: ModerationReport) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text([r.kind.capitalized, r.reportedUser?.name].compactMap { $0 }.joined(separator: " by ")).font(Typo.headline).foregroundStyle(Ember.ink)
                if let t = r.commentText, !t.isEmpty { Text("\u{201C}\(t)\u{201D}").font(Typo.body).foregroundStyle(Ember.ink) }
                Text([r.reason == "illegal" ? "Illegal, look at this first" : r.reason, r.details].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ": ")).font(Typo.secondary).foregroundStyle(Ember.ink2)
                Text(["\(r.reporters) \(r.reporters == 1 ? "person" : "people") reported it", r.date?.formatted(.relative(presentation: .named))].compactMap { $0 }.joined(separator: " · "))
                    .font(Typo.secondary).foregroundStyle(Ember.ink2)
            }
            FlowLayout(spacing: 8) {
                // A report about a person has nothing to delete: dismiss it or ban them.
                if r.kind != "user" { Button("Delete") { asking = .remove(r) }.buttonStyle(.glass(height: 44)) }
                Button("Dismiss") { act(r, "POST", "/admin/reports/\(r.id)/dismiss") }.buttonStyle(.glass(height: 44))
                if let u = r.reportedUser {
                    if u.banned == true { Button("Lift ban") { act(r, "DELETE", "/admin/users/\(u.id)/ban", keep: true) }.buttonStyle(.glass(height: 44)) }
                    else { Button("Ban") { asking = .ban(r) }.buttonStyle(.glass(height: 44)) }
                }
                if working == r.id { ProgressView() }
            }
            .disabled(working != nil)
        }
        .padding(.vertical, 16)
    }

    private func ban(_ r: ModerationReport, tell: Bool = true) {
        if let u = r.reportedUser { act(r, "POST", "/admin/users/\(u.id)/ban", clearing: u.id, tell: tell) }
    }

    /// They're emailed what went and how to object, unless `tell` is false.
    private func act(_ r: ModerationReport, _ method: String, _ path: String, clearing user: String? = nil, keep: Bool = false, tell: Bool = true) {
        guard working == nil else { return }
        working = r.id
        Task {
            defer { working = nil }
            do {
                let _: Done = try await API.call(method, path, body: tell ? nil : (["tell": false] as [String: Bool]))
                withAnimation(Weight.fade) {
                    if keep { for i in (reports ?? []).indices where reports?[i].reportedUser?.id == r.reportedUser?.id { reports?[i].reportedUser?.banned = false } }
                    else { reports?.removeAll { $0.id == r.id || (user != nil && $0.reportedUser?.id == user) } }
                }
            } catch { problem = (error as? LocalizedError)?.errorDescription ?? "Try again." }
        }
    }

    private func load() async {
        struct R: Decodable { let reports: [ModerationReport] }
        struct B: Decodable { let drill: Drill? }
        struct N: Decodable { let requests: [UsernameChangeAsk] }
        if let n = try? await API.call("GET", "/admin/username-requests", as: N.self) { names = n.requests }
        do { reports = try await API.call("GET", "/admin/reports", as: R.self).reports; failure = nil }
        catch { failure = (error as? LocalizedError)?.errorDescription ?? "Pull down to try again." }
        if let b = try? await API.call("GET", "/admin/backups", as: B.self) { drill = b.drill; drillKnown = true }
    }
}
