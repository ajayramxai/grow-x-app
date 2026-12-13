import SwiftUI

// Data and small building blocks for the Journey tab and the Journey day sheet
// (V2 renderJourney(), docs/V2-SPEC.md §2.2, §4.9, §6.7). Formulas come from Game.swift.

// MARK: - Month model

/// One month of the Journey map.
struct JourneyMonth {
    let ym: String
    /// Every day of the month up to today, newest first (one path node each).
    let days: [String]
    /// Days that have a score or are rest days.
    let played: [String]
    /// Played days that were kept (productive or rest).
    let productive: Int
    let best: Int?
    /// Longest run of kept days inside the month.
    let bestStreak: Int
    let avg: Int?
    // Month banner: V2 agg() over the same days.
    let earn, recv, profit, work, vids, scr: Double
    let woDays: Int
}

extension Store {
    /// Months for the chip strip, oldest first: from the first played month to the current month (max 36).
    func journeyMonths(today t: String) -> [String] {
        let cur = String(t.prefix(7))
        let first = data.days.keys
            .filter { JourneyYM.isDayKey($0) && $0 <= t && (isRest($0) || score($0) != nil) }
            .min()
            .map { String($0.prefix(7)) } ?? cur
        var out: [String] = []
        var m = cur
        while m >= first && out.count < 36 { out.append(m); m = JourneyYM.add(m, -1) }
        return out.reversed()
    }

    func journeyMonth(_ ym: String, today t: String) -> JourneyMonth {
        let start = JourneyYM.start(ym), end = min(JourneyYM.end(ym), t)
        let chrono = start <= end ? rangeKeys(start, end) : []
        let played = chrono.filter { isRest($0) || score($0) != nil }
        let scores = played.compactMap { score($0) }

        var run = 0, bestRun = 0
        for k in chrono {
            if kept(k) { run += 1; bestRun = max(bestRun, run) } else { run = 0 }
        }

        var earn = 0.0, work = 0.0, vids = 0.0, scr = 0.0, woDays = 0
        for k in chrono {
            let d = day(k)
            earn += d.n("earn"); work += d.n("work"); scr += d.n("scr")
            vids += d.n("vMe") + d.n("vTeam")
            if d.n("wo") >= 1 { woDays += 1 }
        }
        let recv = recvOf(chrono)
        let fx = setting("fx") == 0 ? 88 : setting("fx")

        return JourneyMonth(
            ym: ym, days: chrono.reversed(), played: played,
            productive: played.filter { kept($0) }.count,
            best: scores.max(), bestStreak: bestRun,
            avg: scores.isEmpty ? nil : Int((Double(scores.reduce(0, +)) / Double(scores.count)).rounded()),
            earn: earn, recv: recv, profit: recv - expOf(chrono) / fx,
            work: work, vids: vids, scr: scr, woDays: woDays)
    }
}

/// "Tue 9 Dec" (sentence-case `Dates.nice`).
func journeyNice(_ k: String) -> String { Dates.nice(k).capitalized }

// MARK: - Month keys ("YYYY-MM")

enum JourneyYM {
    static func add(_ ym: String, _ n: Int) -> String {
        let p = ym.split(separator: "-").compactMap { Int($0) }
        guard p.count >= 2 else { return ym }
        let i = p[0] * 12 + (p[1] - 1) + n
        return String(format: "%04d-%02d", i / 12, i % 12 + 1)
    }
    static func start(_ ym: String) -> String { ym + "-01" }
    static func end(_ ym: String) -> String { ym + String(format: "-%02d", daysInMonth(ym)) }

    /// Chip label: "Nov", plus " '25" when the year is not the current one.
    /// (V2 printed "Nov 25", which reads like a date; the apostrophe matches ymName's "Nov '26".)
    static func chipLabel(_ ym: String, current: String) -> String {
        let name = Dates.monthShort(ym)
        return ym.prefix(4) == current.prefix(4) ? name : name + " '" + ym.dropFirst(2).prefix(2)
    }

    /// V2's /^\d{4}-\d\d-\d\d$/ filter.
    static func isDayKey(_ k: String) -> Bool {
        let c = Array(k.utf8)
        guard c.count == 10, c[4] == 45, c[7] == 45 else { return false }
        return c.indices.allSatisfy { $0 == 4 || $0 == 7 || (48...57).contains(c[$0]) }
    }
}

// MARK: - Flow layout (V2 flex-wrap rows)

/// Lays children out left to right and wraps to a new row when the width runs out.
struct JourneyFlowLayout: Layout {
    var hSpacing: CGFloat = 6
    var vSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x > 0, x + sz.width > maxW { y += rowH + vSpacing; x = 0; rowH = 0 }
            widest = max(widest, x + sz.width)
            x += sz.width + hSpacing
            rowH = max(rowH, sz.height)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x > bounds.minX, x + sz.width > bounds.maxX { y += rowH + vSpacing; x = bounds.minX; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + hSpacing
            rowH = max(rowH, sz.height)
        }
    }
}

// MARK: - Chips

/// Filter chip: capsule, selected = white fill with black text, otherwise grey with white text.
struct JourneyChip: View {
    let title: String
    var on: Bool
    var accessibility: String? = nil
    let action: () -> Void
    var body: some View {
        Button { Haptic.tap(); action() } label: {
            Text(title)
                .font(.system(.subheadline, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? Color.black : T.fg)
                .padding(.horizontal, 14)
                .frame(minHeight: 34)
                .background(on ? T.fg : T.surface2, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibility ?? title)
        .accessibilityAddTraits(on ? .isSelected : [])
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: on)
    }
}

// MARK: - Icons (V2 SVGs, 24×24 viewBox)

/// Rest-day flame (outline): M12 3c3 4 6 6 6 11a6 6 0 0 1-12 0c0-3 2-5 3-6 0 2 1 3 2 3 0-3-1-5 1-8z
struct JourneyFlameShape: Shape {
    func path(in r: CGRect) -> Path {
        let s = min(r.width, r.height) / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * s, y: r.minY + y * s) }
        var path = Path()
        path.move(to: p(12, 3))
        path.addCurve(to: p(18, 14), control1: p(15, 7), control2: p(18, 9))
        path.addArc(center: p(12, 14), radius: 6 * s, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
        path.addCurve(to: p(9, 8), control1: p(6, 11), control2: p(8, 9))
        path.addCurve(to: p(11, 11), control1: p(9, 10), control2: p(10, 11))
        path.addCurve(to: p(12, 3), control1: p(11, 8), control2: p(10, 6))
        path.closeSubpath()
        return path
    }
}

/// Weekly-boss castle (filled): M3 21V9h3v3h2V9h3v3h2V9h3v3h2V9h3v12h-8v-5a2 2 0 0 0-4 0v5z
struct JourneyCastleShape: Shape {
    func path(in r: CGRect) -> Path {
        let s = min(r.width, r.height) / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * s, y: r.minY + y * s) }
        var path = Path()
        path.move(to: p(3, 21))
        for (x, y) in [(3, 9), (6, 9), (6, 12), (8, 12), (8, 9), (11, 9), (11, 12), (13, 12), (13, 9),
                       (16, 9), (16, 12), (18, 12), (18, 9), (21, 9), (21, 21), (13, 21), (13, 16)] as [(CGFloat, CGFloat)] {
            path.addLine(to: p(x, y))
        }
        path.addArc(center: p(11, 16), radius: 2 * s, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: true)
        path.addLine(to: p(9, 21))
        path.closeSubpath()
        return path
    }
}
