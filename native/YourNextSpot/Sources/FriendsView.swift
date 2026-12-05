import SwiftUI

struct FriendsView: View {
    @EnvironmentObject var store: Store
    @State private var path: [Route] = []
    @State private var showSearch = false
    @State private var showProfile = false

    private let invite = "I'm keeping score of every spot I eat and drink at on YourNextSpot. Come compare notes: https://yournextspot.app/invite"

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.section) {
                    TopBar(title: "Friends", subtitle: "\(store.friends.count) friends, all hungry", showSearch: $showSearch, showProfile: $showProfile)
                        .padding(.horizontal, Theme.margin)

                    // Faces row
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 18) {
                            ForEach(store.friends) { f in
                                VStack(spacing: 6) {
                                    Avatar(friend: f, size: 60)
                                    Text(f.name).font(Typo.caption)
                                }
                            }
                            ShareLink(item: invite) {
                                VStack(spacing: 6) {
                                    Image(systemName: "plus").font(.system(size: 22, weight: .medium))
                                        .foregroundStyle(Theme.primary)
                                        .frame(width: 60, height: 60)
                                        .background(Theme.primary.opacity(0.12), in: Circle())
                                    Text("Invite").font(Typo.caption).foregroundStyle(Theme.primary)
                                }
                            }
                        }
                        .padding(.horizontal, Theme.margin)
                    }

                    VStack(alignment: .leading, spacing: Theme.inside) {
                        SectionHeader(title: "On both your hit lists")
                        CardBox {
                            VStack(alignment: .leading, spacing: 12) {
                                OverlapRow(friend: store.friends[0], place: store.place("burnt-ends"))
                                Divider()
                                OverlapRow(friend: store.friends[1], place: store.place("tippling"))
                            }
                        }
                    }
                    .padding(.horizontal, 16)

                    VStack(alignment: .leading, spacing: Theme.inside) {
                        SectionHeader(title: "Fresh from friends")
                        ForEach(store.friendVisits) { fv in
                            NavigationLink(value: Route.place(fv.place)) { FriendVisitCard(visit: fv) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)

                    VStack(alignment: .leading, spacing: Theme.inside) {
                        SectionHeader(title: "December league")
                        CardBox {
                            VStack(spacing: 14) {
                                LeaderRow(rank: 1, name: "Mei", count: 14, friend: store.friends[2])
                                LeaderRow(rank: 2, name: "You", count: 9, friend: nil)
                                LeaderRow(rank: 3, name: "Arjun", count: 7, friend: store.friends[1])
                                LeaderRow(rank: 4, name: "Priya", count: 4, friend: store.friends[0])
                            }
                        }
                        Text("Most new spots this month. Mei is running away with it.").font(Typo.caption).foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .background(Theme.ground)
            .statusBarScrim()
            .toolbar(.hidden, for: .navigationBar)
            .appDestinations()
            .sheet(isPresented: $showSearch) { SearchAddView() }
            .sheet(isPresented: $showProfile) { ProfileView() }
        }
    }
}

struct FriendVisitCard: View {
    let visit: FriendVisit
    var body: some View {
        CardBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Avatar(friend: visit.friend, size: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(visit.friend.name) went to").font(Typo.secondary).foregroundStyle(.secondary)
                        Text(visit.place.name).font(Typo.headline)
                    }
                    Spacer()
                    Text(visit.when).font(Typo.caption).foregroundStyle(.secondary)
                }
                HStack(spacing: 12) {
                    PhotoTile(experience: visit.place.experience, seed: visit.place.name.count, corner: 12)
                        .frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: 6) {
                        ScoreBadge(score: visit.score)
                        Text("“\(visit.note)”").font(Typo.secondary).lineLimit(2)
                    }
                }
                HStack(spacing: 6) {
                    Circle().fill(visit.place.experience.color).frame(width: 8, height: 8)
                    Text("\(visit.place.cuisine) · \(visit.place.area)").font(Typo.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct OverlapRow: View {
    let friend: Friend
    let place: Place
    var body: some View {
        HStack(spacing: 12) {
            Avatar(friend: friend, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(place.name).font(Typo.headline)
                Text("\(friend.name)'s keen too").font(Typo.secondary).foregroundStyle(.secondary)
            }
            Spacer()
            Text("Make plans").font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.primary)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Theme.primary.opacity(0.12), in: Capsule())
        }
    }
}

struct LeaderRow: View {
    let rank: Int
    let name: String
    let count: Int
    let friend: Friend?
    var body: some View {
        HStack(spacing: 12) {
            Text("\(rank)").font(.system(size: 17, weight: .semibold).monospacedDigit())
                .foregroundStyle(.secondary).frame(width: 18)
            if let friend { Avatar(friend: friend, size: 32) } else {
                Text("A").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.onPrimary)
                    .frame(width: 32, height: 32).background(Theme.primary, in: Circle())
            }
            Text(name).font(friend == nil ? Typo.headline : Typo.body)
            Spacer()
            Text("\(count)").font(.system(size: 17, weight: .semibold).monospacedDigit())
        }
    }
}
