import SwiftUI

// The daily win moment: the first time today's score reaches the win line (60), a short
// full-screen card shows the result, the streak and this week. Once a day, one tap to close.

enum WinMoment {
    private static let key = "winShownDay"

    /// True when today's score is at the win line and today's card hasn't been shown yet.
    static func isDue(_ store: Store) -> Bool {
        let t = Dates.todayKey()
        guard let s = store.score(t), Double(s) >= store.keep else { return false }
        return UserDefaults.standard.string(forKey: key) != t
    }

    static func markShown() { UserDefaults.standard.set(Dates.todayKey(), forKey: key) }
}

struct WinMomentView: View {
    @Environment(Store.self) private var store
    let close: () -> Void
    @State private var shown = false

    var body: some View {
        let t = Dates.todayKey()
        let score = store.score(t) ?? 0
        let tier = TierStyle.of(score: score)
        let streak = store.game().streak.cur
        let week = store.weekKeys(t)
        ZStack {
            Color.black.opacity(0.92).ignoresSafeArea()
            RadialGradient(colors: [tier.color.opacity(0.28), .clear], center: .center, startRadius: 10, endRadius: 360)
                .ignoresSafeArea()
            VStack(spacing: 22) {
                Spacer()
                ZStack {
                    Circle().fill(tier.color).frame(width: 132, height: 132)
                        .shadow(color: tier.color.opacity(0.7), radius: 34)
                    Image(systemName: tier.symbol)
                        .font(.system(size: 58, weight: .bold)).foregroundStyle(tier.ink)
                }
                .scaleEffect(shown ? 1 : 0.4)
                .opacity(shown ? 1 : 0)

                VStack(spacing: 8) {
                    Text(score >= 80 ? "Hyper productive day" : "Productive day won")
                        .font(.system(.title, weight: .bold)).foregroundStyle(T.fg)
                    Text("\(score) / 100 today").font(T.number(20)).foregroundStyle(T.muted).monospacedDigit()
                }

                HStack(spacing: 8) {
                    Image(systemName: "flame.fill").foregroundStyle(T.accent)
                    Text(streak == 1 ? "1-day streak" : "\(streak)-day streak")
                        .font(.headline).foregroundStyle(T.fg)
                }
                .padding(.horizontal, 18).padding(.vertical, 10)
                .background(T.surface, in: Capsule())

                weekRow(week, today: t)
                    .padding(.top, 6)
                Spacer()
                Button("Continue") { Haptic.tap(); close() }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.horizontal, 24)
                    .padding(.bottom, 16)
            }
            .padding(.horizontal, 20)
        }
        .onAppear {
            Haptic.success()
            withAnimation(.spring(response: 0.5, dampingFraction: 0.6)) { shown = true }
        }
        .accessibilityAddTraits(.isModal)
    }

    /// Monday to Sunday: past and today in their tier colours, days to come empty.
    private func weekRow(_ keys: [String], today: String) -> some View {
        HStack(spacing: 10) {
            ForEach(keys, id: \.self) { k in
                VStack(spacing: 6) {
                    Text(["S", "M", "T", "W", "T", "F", "S"][Dates.weekday(k)])
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(k == today ? T.fg : T.muted)
                    Group {
                        if k > today {
                            Circle().strokeBorder(T.surface3, lineWidth: 2)
                        } else if store.isRest(k) {
                            TierDot(tier: .rest, size: 30)
                        } else if let s = store.score(k) {
                            TierDot(tier: .of(score: s), size: 30)
                        } else {
                            Circle().fill(T.surface2)
                        }
                    }
                    .frame(width: 30, height: 30)
                    .overlay(Circle().strokeBorder(k == today ? T.fg : .clear, lineWidth: 2).padding(-4))
                }
            }
        }
    }
}
