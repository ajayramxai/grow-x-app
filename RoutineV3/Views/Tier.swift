import SwiftUI

/// How a day's rank looks everywhere in the app: one colour, one SF Symbol and a plain word, so
/// nobody has to know what "S" or "B" means. Thresholds still come from `TIERS` in
/// Model/Game.swift (unchanged); this only decides the look.
struct TierStyle {
    let rank: String        // S A B C D: kept for the game logic and VoiceOver
    let name: String        // "Hyper productive", "Productive", …
    let short: String       // "Hyper", "Productive", "Average", "Low", "Wasted"
    let range: String       // "80+", "60+", "40+", "20+", "0–19"
    let symbol: String
    let color: Color
    let ink: Color          // the symbol's colour on the filled shape

    static func of(rank: String) -> TierStyle {
        switch rank {
        case "S": return .init(rank: "S", name: "Hyper productive", short: "Hyper", range: "80+",
                               symbol: "star.fill", color: T.accent, ink: .black)
        case "A": return .init(rank: "A", name: "Productive", short: "Productive", range: "60+",
                               symbol: "checkmark", color: T.good, ink: .black)
        case "B": return .init(rank: "B", name: "Average", short: "Average", range: "40+",
                               symbol: "equal", color: Color(hex: 0x0A84FF), ink: .white)
        case "C": return .init(rank: "C", name: "Non-productive", short: "Low", range: "20+",
                               symbol: "arrow.down", color: T.warn, ink: .black)
        default:  return .init(rank: "D", name: "Wasted", short: "Wasted", range: "0–19",
                               symbol: "xmark", color: T.bad, ink: .white)
        }
    }
    static func of(score: Int) -> TierStyle { of(rank: rankOf(score)) }

    /// Rest day (streak protected).
    static let rest = TierStyle(rank: "R", name: "Rest day", short: "Rest", range: "",
                                symbol: "moon.fill", color: T.grow, ink: .black)

    /// Best tier first, then rest: the order used by legends.
    static let all: [TierStyle] = ["S", "A", "B", "C", "D"].map { of(rank: $0) } + [rest]
}

/// The tier's symbol on its colour, as a circle (Journey nodes, legends).
struct TierDot: View {
    let tier: TierStyle
    var size: CGFloat = 18
    var body: some View {
        Image(systemName: tier.symbol)
            .font(.system(size: size * 0.5, weight: .bold))
            .foregroundStyle(tier.ink)
            .frame(width: size, height: size)
            .background(tier.color, in: Circle())
            .accessibilityHidden(true)
    }
}

/// Symbol + word in a capsule, e.g. "✓ Productive". For headers and summaries.
struct TierBadge: View {
    let tier: TierStyle
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: tier.symbol).font(.caption.weight(.bold))
            Text(tier.short).font(.footnote.weight(.semibold))
        }
        .foregroundStyle(tier.color)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(tier.color.opacity(0.16), in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(tier.name)
    }
}
