import SwiftUI
import AuthenticationServices

struct OnboardingView: View {
    var onFinish: () -> Void
    @State private var page = 0

    private let pages: [(icon: String, color: Color, title: String, body: String)] = [
        ("map.fill", Theme.primary, "Every spot. Logged.", "Restaurants, coffee and bars, in any city. Bin the Notes app list."),
        ("camera.fill", Theme.restaurant, "Score it, snap it", "Rate it out of ten, vibe check it, add pics. Your photos are for your eyes only."),
        ("book.closed.fill", Theme.bar, "Collect the stamps", "First spot in a new area? That's a stamp. Fill your Passport, city by city."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { i in
                    let p = pages[i]
                    VStack(spacing: 28) {
                        Spacer()
                        if i == 0 {
                            VStack(spacing: 16) {
                                BrandMark(direction: BrandDirection.all[0], size: 150, color: Theme.primary, cutout: Theme.ground)
                                Text("yournextspot").font(Typo.display(34)).foregroundStyle(Theme.primary)
                            }
                        } else if i == pages.count - 1 {
                            ZStack {
                                StampView(area: "Shoreditch", cityName: "London", date: "Oct 2026", experience: .restaurant, size: 120, tilt: -10)
                                    .offset(x: -70, y: 12)
                                StampView(area: "Tiong Bahru", cityName: "Singapore", date: "Sep 2026", experience: .coffee, size: 120, tilt: 9)
                                    .offset(x: 70, y: 12)
                                StampView(area: "Soho", cityName: "London", date: "Oct 2026", experience: .bar, size: 132, tilt: -2)
                            }
                            .frame(height: 200)
                        } else {
                        ZStack {
                            Circle().fill(p.color.opacity(0.14)).frame(width: 200, height: 200)
                            Circle().fill(p.color.opacity(0.22)).frame(width: 136, height: 136)
                            Image(systemName: p.icon).font(.system(size: 54, weight: .medium)).foregroundStyle(p.color)
                        }
                        }
                        VStack(spacing: 12) {
                            Text(p.title).font(Typo.largeTitle).multilineTextAlignment(.center)
                            Text(p.body).font(Typo.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }
                        .padding(.horizontal, 32)
                        Spacer()
                    }
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            HStack(spacing: 8) {
                ForEach(pages.indices, id: \.self) { i in
                    Capsule().fill(i == page ? Theme.primary : Theme.fill)
                        .frame(width: i == page ? 22 : 8, height: 8)
                }
            }
            .animation(.snappy, value: page)
            .padding(.bottom, 28)

            VStack(spacing: 12) {
                if page < pages.count - 1 {
                    PrimaryButton(title: "Next") { withAnimation { page += 1 } }
                    Button("Skip") { withAnimation { page = pages.count - 1 } }
                        .font(Typo.body).foregroundStyle(.secondary).frame(height: 44)
                } else {
                    SignInWithAppleButton(.continue) { _ in } onCompletion: { _ in onFinish() }
                        .signInWithAppleButtonStyle(.black)
                        .frame(height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    Button("Just looking") { onFinish() }
                        .font(Typo.body).foregroundStyle(.secondary).frame(height: 44)
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 12)
        }
        .background(Theme.ground)
    }
}
