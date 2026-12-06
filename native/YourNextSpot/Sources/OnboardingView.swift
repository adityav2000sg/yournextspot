import SwiftUI
import AuthenticationServices

/// Five quick pages, each its own colour, each with something moving or something to play with.
struct OnboardingView: View {
    var onFinish: () -> Void
    @EnvironmentObject var session: Session
    @State private var page = 0
    @State private var rating: Rating = .goBack
    private let last = 4

    private var paper: Color {
        switch page {
        case 0: Theme.primary
        case 1: rating.color.opacity(0.16)
        case 2: Color(uiColor: UIColor(hex: 0x1E1A16))
        case 3: Theme.peach
        default: Theme.ground
        }
    }
    private var onDark: Bool { page == 0 || page == 2 }
    private var ink: Color { onDark ? .white : Theme.ink }

    var body: some View {
        ZStack {
            Theme.ground.ignoresSafeArea()
            paper.ignoresSafeArea()
            VStack(spacing: 0) {
                TabView(selection: $page) {
                    OnboardPage(ink: .white, title: "Every spot you love.\nEvery city.",
                                text: "Restaurants, coffee and bars, logged in seconds. Bin the Notes app list.") {
                        OrbitLogo()
                    }
                    .tag(0)
                    OnboardPage(ink: Theme.ink, title: "Go on, rate something.",
                                text: "Slide from Never again to Obsessed. Then rank it against everywhere you've been.") {
                        RatingSlider(rating: $rating).padding(.horizontal, 24)
                    }
                    .tag(1)
                    OnboardPage(ink: .white, title: "Stats that write themselves.",
                                text: "Your critic type, your peak hunger, how much of each city you've eaten.") {
                        MiniPassport(active: page == 2)
                    }
                    .tag(2)
                    OnboardPage(ink: Theme.ink, title: "Then show it off.",
                                text: "Every spot turns into a poster for your story, coloured by how much you loved it.") {
                        ShareCardView(content: Self.sampleCard, paint: .rating, link: AppConfig.apiBase)
                            .scaleEffect(0.5)
                            .frame(width: 180, height: 320)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .shadow(color: .black.opacity(0.2), radius: 20, y: 12)
                            .offset(y: page == 3 ? 0 : 60)
                            .opacity(page == 3 ? 1 : 0)
                            .animation(.spring(duration: 0.6, bounce: 0.3), value: page)
                    }
                    .tag(3)
                    OnboardPage(ink: Theme.ink, title: "Keep it all, on every phone.",
                                text: "Sign in to back up your spots and swap them with friends. Your photos never leave this phone.") {
                        Image("Logo").resizable().scaledToFit().frame(width: 150, height: 150)
                            .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
                            .shadow(color: Theme.primary.opacity(0.3), radius: 24, y: 12)
                    }
                    .tag(4)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                HStack(spacing: 8) {
                    ForEach(0...last, id: \.self) { i in
                        Capsule().fill(i == page ? ink : ink.opacity(0.22))
                            .frame(width: i == page ? 22 : 8, height: 8)
                    }
                }
                .padding(.bottom, 24)

                VStack(spacing: 12) {
                    if page < last {
                        Button { withAnimation(.spring(duration: 0.45)) { page += 1 } } label: {
                            Text(page == 0 ? "Let's go" : "Next").font(Typo.headline)
                                .frame(maxWidth: .infinity, minHeight: 52)
                                // Fixed colours on the white button: Theme.ink turns near-white in dark mode.
                                .foregroundStyle(onDark ? (page == 0 ? Theme.primaryOnWhite : Theme.onWhite) : .white)
                                .background(onDark ? Color.white : Theme.primary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.pressable)
                        Button("Skip") { withAnimation { page = last } }
                            .font(Typo.body).foregroundStyle(ink.opacity(0.7)).frame(height: 44)
                    } else {
                        SignInButtons()
                        Button("Not now, just let me log") { onFinish() }
                            .font(Typo.body).foregroundStyle(.secondary).frame(height: 44)
                    }
                }
                .padding(.horizontal, Theme.margin)
                .padding(.bottom, 12)
            }
        }
        .overlay(alignment: .topLeading) {
            if page > 0 {
                Button { withAnimation(.spring(duration: 0.45)) { page -= 1 } } label: {
                    Label("Back", systemImage: "chevron.left")
                        .font(Typo.headline)
                        .foregroundStyle(ink)
                        .padding(.horizontal, 14).frame(height: 44)
                        .background(ink.opacity(0.1), in: Capsule())
                }
                .buttonStyle(.pressable)
                .padding(.leading, Theme.margin - 6)
                .padding(.top, 4)
                .transition(.opacity)
                .accessibilityLabel("Back to the previous page")
            }
        }
        .animation(.easeInOut(duration: 0.4), value: page)
        .animation(.easeInOut(duration: 0.35), value: rating)
        .sensoryFeedback(.selection, trigger: page)
        .onChange(of: session.user) { _, u in if u != nil { onFinish() } }
    }

    static let sampleCard = ShareCardContent(
        place: Place(id: "sample", name: "Kiln", experience: .restaurant, cuisine: "Thai", area: "Soho", lat: 51.5118, lng: -0.1357, city: "London", country: "GB"),
        rating: .obsessed, order: "Clay pot glass noodles", rankLine: "#1 of my 23 restaurants", dateLine: "12 October 2026", photo: nil)
}

struct OnboardPage<Art: View>: View {
    let ink: Color
    let title: String
    let text: String
    @ViewBuilder var art: Art
    var body: some View {
        VStack(spacing: 28) {
            Spacer(minLength: 0)
            art.frame(maxHeight: 340)
            VStack(spacing: 12) {
                Text(title).font(Typo.display(34)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                Text(text).font(Typo.body).opacity(0.8).multilineTextAlignment(.center)
            }
            .foregroundStyle(ink)
            .padding(.horizontal, 30)
            Spacer(minLength: 0)
        }
    }
}

/// The logo, breathing, with the three kinds of spot circling it. Icons stay upright as they travel.
struct OrbitLogo: View {
    var body: some View {
        TimelineView(.animation) { t in
            let time = t.date.timeIntervalSinceReferenceDate
            let breathe = 1 + 0.03 * sin(time * 1.6)
            ZStack {
                Circle().strokeBorder(.white.opacity(0.25), style: StrokeStyle(lineWidth: 1.5, dash: [4, 6])).frame(width: 270, height: 270)
                Image("Logo").resizable().scaledToFit().frame(width: 150, height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
                    .shadow(color: .black.opacity(0.25), radius: 20, y: 10)
                    .scaleEffect(breathe)
                ForEach(Array(Experience.allCases.enumerated()), id: \.offset) { i, e in
                    let a = time * 0.5 + Double(i) * 2 * .pi / 3
                    e.glyph(color: e == .restaurant ? Theme.primary : e.color).frame(width: 22, height: 22)
                        .frame(width: 50, height: 50)
                        .background(.white, in: Circle())
                        .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
                        .offset(x: cos(a) * 135, y: sin(a) * 135)
                }
            }
        }
        .frame(width: 320, height: 320)
    }
}

/// A tiny Passport that counts up and grows its bars when you land on the page.
struct MiniPassport: View {
    let active: Bool
    private let critic: [CGFloat] = [0.15, 0.3, 0.55, 1, 0.7]
    private let week: [CGFloat] = [0.2, 0.3, 0.25, 0.5, 1, 0.8, 0.45]
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(active ? 47 : 0)").font(Typo.display(72)).contentTransition(.numericText(value: active ? 47 : 0))
                Text("spots").font(Typo.display(24))
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text("3").font(Typo.display(24))
                    Text("cities").font(.system(size: 13)).opacity(0.7)
                }
            }
            .foregroundStyle(.white)
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(0..<5, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(i == 3 ? Theme.primary : Theme.peach.opacity(0.5))
                        .frame(height: active ? 60 * critic[i] + 6 : 6)
                        .animation(.spring(duration: 0.7, bounce: 0.35).delay(0.2 + Double(i) * 0.06), value: active)
                }
            }
            .frame(height: 66, alignment: .bottom)
            Text("A \u{201C}would go back\u{201D} kind of person").font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.85))
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(0..<7, id: \.self) { i in
                    Capsule().fill(i == 4 ? Theme.primary : .white.opacity(0.2))
                        .frame(width: 16, height: active ? 44 * week[i] + 6 : 6)
                        .animation(.spring(duration: 0.7, bounce: 0.35).delay(0.5 + Double(i) * 0.05), value: active)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 50, alignment: .bottom)
            Text("Peak hunger: Friday dinner").font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.85))
        }
        .padding(20)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .padding(.horizontal, 28)
        .animation(.spring(duration: 0.9), value: active)
    }
}
