import SwiftUI

// The Journey map path (V2 §4.9): one node per day, newest at the top, x cycling
// 50/76/50/24 % and a soft curved line through the node centres. Calm palette (see
// JourneyNodeLook); today gets the one ring; Sundays carry the weekly-boss castle.

struct JourneyNodeInfo: Identifiable {
    let key: String
    let score: Int?
    let rest: Bool
    let kept: Bool
    let isToday: Bool
    /// Sundays only: true when that week's boss was defeated, false when it survived.
    let bossDefeated: Bool?
    var id: String { key }
}

struct JourneyPath: View {
    /// Newest first.
    let nodes: [JourneyNodeInfo]
    let onTap: (String) -> Void

    private static let rowH: CGFloat = 88
    private static let xs: [CGFloat] = [0.50, 0.76, 0.50, 0.24]

    private func point(_ i: Int, _ width: CGFloat) -> CGPoint {
        CGPoint(x: width * Self.xs[i % 4], y: CGFloat(i) * Self.rowH + Self.rowH / 2 - 8)
    }

    var body: some View {
        GeometryReader { g in
            let width = g.size.width
            ZStack(alignment: .topLeading) {
                Path { p in
                    for i in nodes.indices {
                        let pt = point(i, width)
                        if i == 0 {
                            p.move(to: pt)
                        } else {
                            let prev = point(i - 1, width)
                            let k = Self.rowH * 0.5
                            p.addCurve(to: pt, control1: CGPoint(x: prev.x, y: prev.y + k),
                                       control2: CGPoint(x: pt.x, y: pt.y - k))
                        }
                    }
                }
                .stroke(T.surface2, style: StrokeStyle(lineWidth: 3, lineCap: .round))

                ForEach(Array(nodes.enumerated()), id: \.element.id) { i, n in
                    JourneyNode(info: n) { onTap(n.key) }
                        .position(point(i, width))
                }
            }
        }
        .frame(height: CGFloat(nodes.count) * Self.rowH)
    }
}

// MARK: - Node look

/// Colours per node: every played day is filled with its tier colour (Tier.swift) and shows the
/// tier's symbol, so a glance says which days were productive, average or wasted. Rest days are
/// cyan with a moon; unplayed days stay quiet.
struct JourneyNodeLook {
    var fill: Color
    var text: Color
    var tier: TierStyle?

    init(_ n: JourneyNodeInfo) {
        if n.rest {
            tier = .rest
        } else if let s = n.score {
            tier = .of(score: s)
        } else {
            tier = nil
        }
        fill = tier?.color ?? T.surface
        text = tier?.ink ?? T.dim
    }
}

// MARK: - Node

private struct JourneyNode: View {
    let info: JourneyNodeInfo
    let action: () -> Void

    private static let size: CGFloat = 50

    var body: some View {
        let look = JourneyNodeLook(info)
        Button(action: action) { face(look) }
            .buttonStyle(JourneyNodePress())
            .accessibilityLabel(journeyNice(info.key) + (info.score.map { ", score \($0), \(tierName($0))" } ?? "")
                                + (info.rest ? ", rest day" : "")
                                + (info.bossDefeated.map { $0 ? ", weekly boss defeated" : ", weekly boss survived" } ?? ""))
            .accessibilityHint("Opens this day")
    }

    private func face(_ look: JourneyNodeLook) -> some View {
        ZStack {
            Circle().fill(look.fill)
            center(look)
        }
        .frame(width: Self.size, height: Self.size)
        .overlay {                                     // today: the one selected ring
            if info.isToday {
                Circle().stroke(T.fg, lineWidth: 2).padding(-5)
            }
        }
        .overlay(alignment: .top) {                    // date label under the node
            Text(dateLabel)
                .font(.system(.caption2, weight: info.isToday ? .semibold : .medium))
                .foregroundStyle(info.isToday ? T.fg : T.muted)
                .fixedSize()
                .offset(y: Self.size + 8)
        }
        .overlay(alignment: .topTrailing) { castle.offset(x: 10, y: -6) }
        .contentShape(Circle())
    }

    @ViewBuilder private func center(_ look: JourneyNodeLook) -> some View {
        if let t = look.tier {
            VStack(spacing: 0) {
                Image(systemName: t.symbol).font(.system(size: 16, weight: .bold))
                if !info.rest, let s = info.score {
                    Text("\(s)").font(.system(size: 11, weight: .semibold, design: .rounded)).monospacedDigit()
                        .opacity(0.85)
                }
            }
            .foregroundStyle(look.text)
        } else {
            Text("\(Int(info.key.suffix(2)) ?? 0)")
                .font(T.number(17, .medium))
                .monospacedDigit()
                .foregroundStyle(look.text)
        }
    }

    /// "Today" or "Wed 9".
    private var dateLabel: String {
        info.isToday ? "Today" : "\(Dates.dow[Dates.weekday(info.key)].capitalized) \(Int(info.key.suffix(2)) ?? 0)"
    }

    /// Weekly-boss castle on Sundays: green when defeated, red when it survived.
    @ViewBuilder private var castle: some View {
        if let won = info.bossDefeated {
            JourneyCastleShape()
                .fill(won ? T.good : T.bad)
                .frame(width: 13, height: 13)
                .frame(width: 22, height: 22)
                .background(T.bg, in: Circle())
        }
    }
}

private struct JourneyNodePress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }
}
