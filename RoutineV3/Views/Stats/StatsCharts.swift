import SwiftUI
import Observation

// Stats charts (V2-SPEC §4.14.8 and the month-over-month chart of §4.14.4). V2 draws them as
// 340-unit-wide SVGs; here each one is a Canvas drawn in the same 340-unit coordinates and scaled
// to the card width, so paddings, bar widths and label spacing match V2.
// V2's tap tooltip (.ctip, §1.6) becomes a native callout: tap a bar or cell to show it, tap
// again (or anywhere else, or scroll) to hide it; it also hides after 4 s.

// MARK: - Callout state

struct StatsTip: Equatable {
    let owner: String
    let index: Int
    let lines: [String]
    /// The tapped element's frame in the owning chart's coordinates (points).
    let anchor: CGRect
    /// A tracked day the callout can open in the journey day sheet.
    var day: String?
    let serial = UUID()
}

/// One callout at a time across the Stats tab, like V2.
@Observable
final class StatsTipModel {
    var tip: StatsTip?
    @ObservationIgnored private var scrollY: CGFloat = 0
    @ObservationIgnored private var shownAtY: CGFloat = 0

    func toggle(_ t: StatsTip) {
        Haptic.tap()
        if let cur = tip, cur.owner == t.owner, cur.index == t.index { tip = nil; return }
        tip = t
        shownAtY = scrollY
    }

    func hide() { if tip != nil { tip = nil } }

    /// Called with the scroll offset; any real scroll hides the callout (V2 hides it on scroll).
    func scrolled(to y: CGFloat) {
        scrollY = y
        if tip != nil, abs(y - shownAtY) > 4 { tip = nil }
    }

    func highlighted(_ owner: String) -> Int? { tip?.owner == owner ? tip?.index : nil }
}

/// Lifts a card above its neighbours while it shows a callout, so a callout placed below the
/// chart is not covered by the next card.
struct StatsTipLayer<Content: View>: View {
    let owners: Set<String>
    @ViewBuilder var content: Content
    @Environment(StatsTipModel.self) private var tips
    var body: some View {
        content.zIndex(owners.contains(tips.tip?.owner ?? "") ? 1 : 0)
    }
}

// MARK: - Callout view

/// A small frosted card: the first line (the day or month) semibold, the values under it, and an
/// "Edit day" link for tracked days. No border, a soft shadow.
private struct StatsCallout: View {
    let tip: StatsTip
    let openDay: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(tip.lines.first ?? "")
                .font(.system(.footnote, weight: .semibold))
                .foregroundStyle(T.fg)
                .padding(.bottom, 1)
            ForEach(Array(tip.lines.dropFirst().enumerated()), id: \.offset) { _, line in
                Text(line).font(.footnote).foregroundStyle(T.fg.opacity(0.82))
            }
            if let day = tip.day {
                Button { openDay(day) } label: {
                    HStack(spacing: 2) {
                        Text("Edit day")
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                    }
                    .font(.system(.footnote, weight: .semibold))
                    .foregroundStyle(T.accent)
                    .padding(.top, 5).padding(.bottom, 1)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .monospacedDigit()
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: T.radiusSmall, style: .continuous))
        .environment(\.colorScheme, .dark)
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
    }
}

/// Centres the callout above the anchor, clamped to the chart's sides; below it when there is no
/// room above on screen. Max width 220 (V2).
private struct StatsCalloutLayout: Layout {
    var anchor: CGRect
    var roomAbove: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let v = subviews.first else { return }
        var size = v.sizeThatFits(.unspecified)
        if size.width > 220 { size = v.sizeThatFits(ProposedViewSize(width: 220, height: nil)) }
        let slack: CGFloat = 10
        let x = min(max(anchor.midX - size.width / 2, -slack), bounds.width + slack - size.width)
        let y = roomAbove >= size.height + 8 ? anchor.minY - size.height - 8 : anchor.maxY + 8
        v.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), anchor: .topLeading, proposal: ProposedViewSize(size))
    }
}

struct StatsCalloutHost: View {
    let owner: String
    @Environment(StatsTipModel.self) private var tips
    @Environment(Nav.self) private var nav

    var body: some View {
        if let tip = tips.tip, tip.owner == owner {
            GeometryReader { g in
                // ~104 pt at the top of the screen is the status bar and the navigation bar.
                StatsCalloutLayout(anchor: tip.anchor, roomAbove: g.frame(in: .global).minY + tip.anchor.minY - 104) {
                    StatsCallout(tip: tip) { day in
                        tips.hide()
                        nav.journeyDay = day
                    }
                }
            }
            .task(id: tip.serial) {
                guard (try? await Task.sleep(for: .seconds(4))) != nil else { return }
                if tips.tip?.serial == tip.serial { tips.hide() }
            }
        }
    }
}

// MARK: - Canvas chart

/// A chart drawn in 340-unit-wide coordinates and scaled to the available width.
struct StatsCanvasChart: View {
    let owner: String
    /// Height in chart units (width is always 340).
    let height: CGFloat
    /// Tap areas in chart units, one per bar / cell. Use `.null` for cells that can't be tapped.
    let slots: [CGRect]
    /// Light fill over the tapped slot (V2 `rect.hit.on`). The heatmap outlines its cell instead.
    var highlightSlot = true
    let label: String
    /// Callout content for a slot; nil = no callout.
    var tip: ((Int) -> (lines: [String], day: String?)?)? = nil
    /// Replaces the callout: called with the tapped slot (month-over-month chart).
    var onTap: ((Int) -> Void)? = nil
    /// Draws the chart; gets the highlighted slot, if any.
    let draw: (inout GraphicsContext, Int?) -> Void

    @Environment(StatsTipModel.self) private var tips

    var body: some View {
        let on = tips.highlighted(owner)
        GeometryReader { g in
            let s = g.size.width / 340
            Canvas { ctx, _ in
                ctx.scaleBy(x: s, y: s)
                if highlightSlot, let on, slots.indices.contains(on) {
                    ctx.fill(Path(roundedRect: slots[on], cornerRadius: 5, style: .continuous), with: .color(.white.opacity(0.06)))
                }
                draw(&ctx, on)
            }
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { p in
                tapped(at: CGPoint(x: p.x / s, y: p.y / s), scale: s)
            }
        }
        .aspectRatio(340 / height, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .overlay { StatsCalloutHost(owner: owner) }
    }

    private func tapped(at p: CGPoint, scale s: CGFloat) {
        guard let i = slots.firstIndex(where: { $0.contains(p) }) else { tips.hide(); return }
        onTap?(i)
        guard let content = tip?(i) else { if onTap == nil { tips.hide() }; return }
        let r = slots[i]
        let anchor = CGRect(x: r.minX * s, y: r.minY * s, width: r.width * s, height: r.height * s)
        tips.toggle(StatsTip(owner: owner, index: i, lines: content.lines, anchor: anchor, day: content.day))
    }
}

// MARK: - Drawing helpers

enum StatsDraw {
    static let work = T.accent                 // --work
    static let body = T.good                   // --body (building, sleep, workouts)
    /// Consistency cells: the accent at three strengths (under 40, 40 to the win line, kept).
    static let heatLow = T.accent.opacity(0.22)
    static let heatMid = T.accent.opacity(0.5)

    /// V2 `niceStep`: a 1/2/5 × 10ⁿ step giving about 4 grid lines.
    static func niceStep(_ m: Double) -> Double {
        let r = m / 4, p = pow(10, floor(log10(r == 0 ? 1 : r))), n = r / p
        return (n <= 1 ? 1 : n <= 2 ? 2 : n <= 5 ? 5 : 10) * p
    }

    /// Axis maximum: at least `floor`, rounded up to a whole step.
    static func axis(_ values: [Double], floor: Double) -> (max: Double, step: Double) {
        let raw = max(floor, values.max() ?? 0)
        let step = niceStep(raw)
        return ((raw / step).rounded(.up) * step, step)
    }

    static func text(_ ctx: inout GraphicsContext, _ s: String, _ p: CGPoint, _ anchor: UnitPoint,
                     color: Color = T.muted, bold: Bool = false) {
        ctx.draw(Text(s).font(.system(size: 10, weight: bold ? .semibold : .regular)).monospacedDigit().foregroundStyle(color),
                 at: p, anchor: anchor)
    }

    /// Grid lines are hairlines; dashed target / limit lines are a little stronger.
    static func hLine(_ ctx: inout GraphicsContext, from x1: CGFloat, to x2: CGFloat, y: CGFloat,
                      color: Color = T.line, dashed: Bool = false) {
        var p = Path()
        p.move(to: CGPoint(x: x1, y: y))
        p.addLine(to: CGPoint(x: x2, y: y))
        ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: dashed ? 1 : 0.6, dash: dashed ? [3, 3] : []))
    }

    /// Target / limit line colour.
    static let target = T.fg.opacity(0.4)

    /// Grid line and left label at every step from 0 to `max`.
    static func grid(_ ctx: inout GraphicsContext, left L: CGFloat, right R: CGFloat, max mx: Double, step: Double,
                     y: (Double) -> CGFloat, fmt: (Double) -> String) {
        let n = Int((mx / step).rounded())
        for j in 0...max(0, n) {
            let v = Double(j) * step
            hLine(&ctx, from: L, to: R, y: y(v))
            text(&ctx, fmt(v), CGPoint(x: L - 5, y: y(v)), .trailing)
        }
    }

    /// A bar with rounded top corners (flat on the baseline). `radius: 0` for the lower parts of
    /// a stacked bar.
    static func bar(_ ctx: inout GraphicsContext, _ r: CGRect, color: Color, radius: CGFloat = 3, opacity: Double = 1) {
        let rad = max(0, min(radius, r.width / 2, r.height))
        let shape = UnevenRoundedRectangle(topLeadingRadius: rad, bottomLeadingRadius: 0, bottomTrailingRadius: 0,
                                           topTrailingRadius: rad, style: .continuous)
        ctx.fill(shape.path(in: r), with: .color(color.opacity(opacity)))
    }

    /// Day-of-month labels on every other bar, always including the last one (V2).
    static func showsDayLabel(_ i: Int, of n: Int) -> Bool { i % 2 == (n - 1) % 2 }
    static func dayNumber(_ k: String) -> String { String(Int(k.suffix(2)) ?? 0) }

    /// Days the journey day sheet can open: tracked days up to today.
    static func editableDay(_ k: String) -> String? { k >= START_DAY && k <= Dates.todayKey() ? k : nil }
}

/// V2 `.empty`: centred muted line.
struct StatsEmpty: View {
    let text: String
    var body: some View {
        Text(text)
            .font(T.body(13)).foregroundStyle(T.muted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18).padding(.horizontal, 8)
    }
}

// MARK: - Work vs screen (V2 pairChart)

struct StatsPairChart: View {
    let keys: [String]
    @Environment(Store.self) private var store

    var body: some View {
        let work = keys.map { store.data.days[$0]?.n("work") ?? 0 }
        let scr = keys.map { store.data.days[$0]?.n("scr") ?? 0 }
        if work.contains(where: { $0 > 0 }) || scr.contains(where: { $0 > 0 }) {
            chart(work: work, scr: scr)
        } else {
            StatsEmpty(text: "Log work and social media hours to see who wins each day.")
        }
    }

    private func chart(work: [Double], scr: [Double]) -> some View {
        let W: CGFloat = 340, H: CGFloat = 150, L: CGFloat = 28, B: CGFloat = 20, top: CGFloat = 10
        let w = W - L - 6, h = H - B - top
        let lim = store.setting("scr"), rate = store.setting("rate")
        let ax = StatsDraw.axis(work + scr + [lim], floor: 4)
        let y: (Double) -> CGFloat = { top + h - CGFloat($0 / ax.max) * h }
        let bw = w / CGFloat(keys.count)
        let slots = keys.indices.map { CGRect(x: L + CGFloat($0) * bw, y: 0, width: bw, height: H - B) }
        return StatsCanvasChart(
            owner: "scr", height: H, slots: slots, label: "Work hours versus social media hours",
            tip: { i in
                let sc = scr[i]
                let cost: String = sc > 0 ? " · cost \(store.money(sc * rate))" : ""
                let screen = "Social / TV \(statsHours(sc))\(cost)"
                return ([Dates.nice(keys[i]), "Work " + statsHours(work[i]), screen], StatsDraw.editableDay(keys[i]))
            },
            draw: { ctx, _ in
                StatsDraw.grid(&ctx, left: L, right: W, max: ax.max, step: ax.step, y: y) { statsNum($0) + "h" }
                for i in keys.indices {
                    let x = L + CGFloat(i) * bw, bwi = bw * 0.34
                    if work[i] > 0 {
                        StatsDraw.bar(&ctx, CGRect(x: x + bw * 0.14, y: y(work[i]), width: bwi, height: y(0) - y(work[i])), color: StatsDraw.work)
                    }
                    if scr[i] > 0 {
                        StatsDraw.bar(&ctx, CGRect(x: x + bw * 0.52, y: y(scr[i]), width: bwi, height: y(0) - y(scr[i])), color: T.bad)
                    }
                    if StatsDraw.showsDayLabel(i, of: keys.count) {
                        StatsDraw.text(&ctx, StatsDraw.dayNumber(keys[i]), CGPoint(x: x + bw / 2, y: H - 2.5), .bottom)
                    }
                }
                if lim > 0 { StatsDraw.hLine(&ctx, from: L, to: W, y: y(lim), color: StatsDraw.target, dashed: true) }
            }
        )
    }
}

// MARK: - Stacked bars per day (V2 barChart: hours per day, value created per day)

struct StatsStackSeries {
    let key: String
    let name: String
    let color: Color
}

struct StatsStackChart: View {
    let owner: String
    let keys: [String]
    let series: [StatsStackSeries]
    let target: Double
    /// Minimum axis maximum.
    let floor: Double
    /// Value created: money labels and tooltips.
    var isMoney = false
    /// Used in the empty state and for VoiceOver.
    let label: String
    let fmt: (Double) -> String
    @Environment(Store.self) private var store

    var body: some View {
        let vals = keys.map { k in series.map { store.data.days[k]?.n($0.key) ?? 0 } }
        let tot = vals.map { $0.reduce(0, +) }
        if tot.contains(where: { $0 != 0 }) {
            chart(vals: vals, tot: tot)
        } else {
            StatsEmpty(text: "Log a few days and your \(label.lowercased()) show up here.")
        }
    }

    private func chart(vals: [[Double]], tot: [Double]) -> some View {
        // Money labels ("$300", "$1.5k") need a wider left gutter than hours ("10h"), or the "$" gets cut off.
        let W: CGFloat = 340, H: CGFloat = 150, L: CGFloat = isMoney ? 40 : 28, B: CGFloat = 20, top: CGFloat = 10
        let w = W - L - 6, h = H - B - top
        let ax = StatsDraw.axis(tot + [target], floor: floor)
        let y: (Double) -> CGFloat = { top + h - CGFloat($0 / ax.max) * h }
        let bw = w / CGFloat(keys.count)
        let slots = keys.indices.map { CGRect(x: L + CGFloat($0) * bw, y: 0, width: bw, height: H - B) }
        return StatsCanvasChart(
            owner: owner, height: H, slots: slots, label: label,
            tip: { i in
                var lines = [Dates.nice(keys[i])]
                for (j, s) in series.enumerated() {
                    lines.append(s.name + " " + (isMoney ? store.money(vals[i][j]) : statsHours(vals[i][j])))
                }
                if series.count > 1 { lines.append("Total " + statsHours(tot[i])) }
                let day: JSONObject = store.day(keys[i])
                let videos = day.n("vMe") + day.n("vTeam")
                if isMoney && videos > 0 { lines.append("Videos " + statsNum(videos)) }
                return (lines, StatsDraw.editableDay(keys[i]))
            },
            draw: { ctx, _ in
                StatsDraw.grid(&ctx, left: L, right: W, max: ax.max, step: ax.step, y: y, fmt: fmt)
                for i in keys.indices {
                    var acc = 0.0
                    let x = L + CGFloat(i) * bw + bw * 0.18
                    // Only the top part of a stacked bar gets rounded corners.
                    let topJ = series.indices.last { vals[i][$0] > 0 }
                    for (j, s) in series.enumerated() where vals[i][j] > 0 {
                        let v = vals[i][j]
                        StatsDraw.bar(&ctx, CGRect(x: x, y: y(acc + v), width: bw * 0.64, height: y(acc) - y(acc + v)), color: s.color,
                                      radius: j == topJ ? 3 : 0)
                        acc += v
                    }
                    if StatsDraw.showsDayLabel(i, of: keys.count) {
                        StatsDraw.text(&ctx, StatsDraw.dayNumber(keys[i]), CGPoint(x: L + CGFloat(i) * bw + bw / 2, y: H - 2.5), .bottom)
                    }
                }
                if target > 0 { StatsDraw.hLine(&ctx, from: L, to: W, y: y(target), color: StatsDraw.target, dashed: true) }
            }
        )
    }
}

// MARK: - Sleep (V2 sleepChart)

struct StatsSleepChart: View {
    let keys: [String]
    @Environment(Store.self) private var store

    var body: some View {
        let hrs = keys.map { store.sleepHrs(store.data.days[$0]) }
        if hrs.contains(where: { $0 != nil }) {
            chart(hrs: hrs)
        } else {
            StatsEmpty(text: "Add sleep and wake times in Log to see your sleep trend.")
        }
    }

    private func chart(hrs: [Double?]) -> some View {
        let W: CGFloat = 340, H: CGFloat = 140, L: CGFloat = 28, B: CGFloat = 20, top: CGFloat = 10
        let w = W - L - 10, h = H - B - top, lo = 4.0, hi = 10.0
        let n = keys.count, cw = w / CGFloat(max(1, n - 1))
        let y: (Double) -> CGFloat = { top + h - CGFloat((min(hi, max(lo, $0)) - lo) / (hi - lo)) * h }
        let x: (Int) -> CGFloat = { L + CGFloat($0) * cw + 5 }
        let pts = hrs.indices.compactMap { i in hrs[i].map { CGPoint(x: x(i), y: y($0)) } }
        let slots = keys.indices.map { CGRect(x: x($0) - cw / 2, y: 0, width: cw, height: H - B) }
        return StatsCanvasChart(
            owner: "sleep", height: H, slots: slots, label: "Sleep hours",
            tip: { i in
                let k = keys[i]
                var lines: [String] = [Dates.nice(k)]
                if let slept = hrs[i] {
                    let bed: String = store.str(k, "sleep") ?? "–"
                    let up: String = store.str(k, "wake") ?? "–"
                    lines.append("Slept \(statsNum(slept))h")
                    lines.append("Bed \(bed) · up \(up)")
                } else {
                    lines.append("Sleep not logged")
                }
                return (lines, StatsDraw.editableDay(k))
            },
            draw: { ctx, _ in
                for v in stride(from: lo, through: hi, by: 2) {
                    StatsDraw.hLine(&ctx, from: L, to: W, y: y(v))
                    StatsDraw.text(&ctx, statsNum(v) + "h", CGPoint(x: L - 5, y: y(v)), .trailing)
                }
                StatsDraw.hLine(&ctx, from: L, to: W, y: y(7), color: StatsDraw.target, dashed: true)
                var line = Path()
                line.addLines(pts)
                ctx.stroke(line, with: .color(StatsDraw.body), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                for (j, p) in pts.enumerated() {
                    let r: CGFloat = j == pts.count - 1 ? 4 : 2.5
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(StatsDraw.body))
                }
                for i in keys.indices where StatsDraw.showsDayLabel(i, of: n) {
                    StatsDraw.text(&ctx, StatsDraw.dayNumber(keys[i]), CGPoint(x: x(i), y: H - 2.5), .bottom)
                }
            }
        )
    }
}

// MARK: - Consistency heatmap

struct StatsHeatmap: View {
    let keys: [String]
    @Environment(Store.self) private var store

    var body: some View {
        let m = model()
        StatsCanvasChart(
            owner: "heat", height: m.height, slots: m.slots, highlightSlot: false, label: "Consistency heatmap",
            tip: { i in
                guard let k = m.cells[i].key else { return nil }
                let s = store.score(k)
                let line = store.isRest(k) ? "Rest day" : s.map { "Score \($0) · " + tierName($0) } ?? "Nothing logged"
                return ([Dates.nice(k), line], StatsDraw.editableDay(k))
            },
            draw: { ctx, on in
                for (c, d) in ["M", "T", "W", "T", "F", "S", "S"].enumerated() {
                    StatsDraw.text(&ctx, d, CGPoint(x: Self.pad + CGFloat(c) * (m.size + Self.gap) + m.size / 2, y: 7), .center, color: T.dim)
                }
                for (i, cell) in m.cells.enumerated() {
                    guard let color = cell.color else { continue }
                    let r = m.slots[i]
                    ctx.fill(Path(roundedRect: r, cornerRadius: 7, style: .continuous), with: .color(color))
                    // Tapped cell: a white ring; today: a fainter one.
                    if i == on || cell.today {
                        ctx.stroke(Path(roundedRect: r.insetBy(dx: -1.5, dy: -1.5), cornerRadius: 8.5, style: .continuous),
                                   with: .color(i == on ? T.fg : T.fg.opacity(0.45)), lineWidth: i == on ? 2 : 1.5)
                    }
                }
            }
        )
    }

    private struct Cell { var key: String?; var color: Color?; var today = false }
    private struct Model { let cells: [Cell]; let slots: [CGRect]; let size: CGFloat; let height: CGFloat }

    /// Cell gap (V2) and an edge inset so the 2-unit outlines of edge cells are not clipped.
    private static let gap: CGFloat = 5, pad: CGFloat = 3, header: CGFloat = 14

    /// V2 cell colours: rest → grow, no score → surface-2, ≥ keep → accent, ≥ 40 → mid gold, else dark gold.
    private func color(_ k: String) -> Color {
        // Same colours as Journey and the rest of the app (Tier.swift).
        if store.isRest(k) { return TierStyle.rest.color }
        guard let s = store.score(k) else { return T.surface2 }
        return TierStyle.of(score: s).color
    }

    /// Mon–Sun rows from the Monday of the window's first week, at most 9 weeks (63 cells).
    private func model() -> Model {
        let t = Dates.todayKey()
        let hs = keys.first ?? t, he = keys.last ?? t
        var start = store.weekKeys(hs)[0]
        // V2 always started at the first week and cut the grid at 63 cells, which dropped the
        // newest days of windows longer than 9 weeks. Keep the newest 9 weeks instead.
        if Dates.diff(start, he) + 1 > 63 { start = Dates.add(store.weekKeys(he)[0], -56) }
        let count = min(63, Int((Double(Dates.diff(start, he) + 1) / 7).rounded(.up)) * 7)
        let gap = Self.gap, pad = Self.pad
        let size = (340 - pad * 2 - gap * 6) / 7
        var cells: [Cell] = [], slots: [CGRect] = []
        for i in 0..<count {
            let k = Dates.add(start, i)
            if k > t || k < hs || k > he {
                cells.append(Cell())
                slots.append(.null)
                continue
            }
            cells.append(Cell(key: k, color: color(k), today: k == t))
            slots.append(CGRect(x: pad + CGFloat(i % 7) * (size + gap), y: Self.header + gap + CGFloat(i / 7) * (size + gap),
                                width: size, height: size))
        }
        let rows = CGFloat(max(1, count / 7))
        return Model(cells: cells, slots: slots, size: size, height: Self.header + gap + rows * size + (rows - 1) * gap + pad)
    }
}

// MARK: - Month over month

struct StatsMoMChart: View {
    let months: [String]
    let values: [Double]
    let metric: String
    let isSelected: (String) -> Bool
    let fmt: (Double) -> String
    let onSelect: (String) -> Void
    /// Callout lines for a tapped month (shown as well as selecting it).
    var tipLines: ((Int) -> [String])? = nil

    var body: some View {
        let W: CGFloat = 340, H: CGFloat = 170, L: CGFloat = 34, B: CGFloat = 22, top: CGFloat = 16
        let w = W - L - 4, h = H - B - top, n = months.count
        let ax = StatsDraw.axis(values, floor: 1)
        let y: (Double) -> CGFloat = { top + h - CGFloat($0 / ax.max) * h }
        let bw = w / CGFloat(max(1, n))
        let color = metric == "scr" ? T.bad : metric == "woDays" ? StatsDraw.body : T.accent
        let slots = months.indices.map { CGRect(x: L + CGFloat($0) * bw, y: 0, width: bw, height: H) }
        StatsCanvasChart(
            owner: "mom", height: H, slots: slots, highlightSlot: false, label: "Month over month",
            tip: tipLines.map { f in { i in (f(i), nil) } },
            onTap: { i in onSelect(months[i]) },
            draw: { ctx, _ in
                StatsDraw.grid(&ctx, left: L, right: W, max: ax.max, step: ax.step, y: y, fmt: fmt)
                let selIdx = months.firstIndex(where: isSelected)
                for (i, ym) in months.enumerated() {
                    let v = values[i], X = L + CGFloat(i) * bw, sel = isSelected(ym)
                    // On long ranges the bold selected label is wide: drop the plain labels next to it.
                    let crowded = n > 12 && !sel && selIdx.map { abs($0 - i) <= 2 } == true
                    // Zero and negative months get a 1-unit stub on the baseline.
                    let r = v > 0 ? CGRect(x: X + bw * 0.15, y: y(v), width: bw * 0.7, height: y(0) - y(v))
                                  : CGRect(x: X + bw * 0.15, y: y(0) - 1, width: bw * 0.7, height: 1)
                    StatsDraw.bar(&ctx, r, color: color, radius: 4, opacity: sel ? 1 : 0.4)
                    if v > 0 && n <= 8 {
                        StatsDraw.text(&ctx, fmt(v), CGPoint(x: X + bw / 2, y: y(v) - 1.5), .bottom, color: sel ? T.fg : T.muted)
                    }
                    let mi = Int(ym.suffix(2)) ?? 1
                    guard (n <= 12 || mi % 3 == 1 || sel) && !crowded else { continue }
                    let lastWide = i == n - 1 && n > 12
                    let text = mi == 1 || (n > 12 && sel) ? StatsYM.short(ym) : StatsYM.bare(ym)
                    StatsDraw.text(&ctx, text, CGPoint(x: lastWide ? X + bw : X + bw / 2, y: H - 3.5),
                                   lastWide ? .bottomTrailing : .bottom, color: sel ? T.fg : T.muted, bold: sel)
                }
            }
        )
    }
}
