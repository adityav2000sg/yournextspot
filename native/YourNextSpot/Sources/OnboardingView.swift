import SwiftUI
import AuthenticationServices

struct OnboardingView: View {
    var onFinish: () -> Void
    @State private var page = 0

    private let pages: [(icon: String, color: Color, title: String, body: String)] = [
        ("map.fill", Theme.primary, "Your Singapore, logged", "Every restaurant, café and bar you've been to, in one place. No more Notes lists."),
        ("camera.fill", Theme.restaurant, "Photos stay yours", "Add photos, a score and the vibe after each visit. Only you see your photos."),
        ("book.closed.fill", Theme.bar, "Your Passport", "Favourite cuisine, busiest day, how much of Singapore you've covered."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { i in
                    let p = pages[i]
                    VStack(spacing: 28) {
                        Spacer()
                        ZStack {
                            Circle().fill(p.color.opacity(0.14)).frame(width: 200, height: 200)
                            Circle().fill(p.color.opacity(0.22)).frame(width: 136, height: 136)
                            Image(systemName: p.icon).font(.system(size: 54, weight: .medium)).foregroundStyle(p.color)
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
                    PrimaryButton(title: "Continue") { withAnimation { page += 1 } }
                    Button("Skip") { withAnimation { page = pages.count - 1 } }
                        .font(Typo.body).foregroundStyle(.secondary).frame(height: 44)
                } else {
                    SignInWithAppleButton(.continue) { _ in } onCompletion: { _ in onFinish() }
                        .signInWithAppleButtonStyle(.black)
                        .frame(height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    Button("Not now") { onFinish() }
                        .font(Typo.body).foregroundStyle(.secondary).frame(height: 44)
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 12)
        }
        .background(Theme.ground)
    }
}
