import SwiftUI

// Stats cards (V2-SPEC §2.4): report card banner, Report grid, Month over month, 2025 vs 2026
// and Screen time cost.

// MARK: - Building blocks

/// A Stats card: grey surface, continuous corners, no outline (same look as `Card`).
struct StatsCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
    }
}

/// A heading inside a card: headline title, short muted label on the right.
struct StatsSectionHead: View {
    let title: String
    var right: String?
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).font(.headline)
            Spacer(minLength: 4)
            if let right {
                Text(right).font(.footnote).foregroundStyle(T.muted).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
            }
        }
    }
}

/// A page section: the title above (iOS section style) and the content under it.
struct StatsSection<Trailing: View, Content: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: title) { trailing }
            content
        }
    }
}

extension StatsSection where Trailing == StatsDetail {
    /// Section with a short muted label on the right of the title.
    init(_ title: String, detail: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.trailing = StatsDetail(text: detail)
        self.content = content()
    }
}

/// The short muted label next to a section title ("Average per month", "$20/hr").
struct StatsDetail: View {
    let text: String?
    var body: some View {
        if let text {
            Text(text).font(.footnote).foregroundStyle(T.muted).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.75)
        }
    }
}

/// Label of a pop-up menu: the current choice and the up/down chevrons.
struct StatsMenuLabel: View {
    let title: String
    var icon: String? = nil
    var body: some View {
        HStack(spacing: 6) {
            if let icon { Image(systemName: icon).font(.system(.subheadline, weight: .semibold)).foregroundStyle(T.muted) }
            Text(title).font(.system(.subheadline, weight: .semibold)).foregroundStyle(T.fg).lineLimit(1)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(T.muted)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 36)
        .background(T.surface, in: Capsule())
        .contentShape(Capsule())
    }
}

struct StatsLegendItem: Identifiable {
    let label: String
    let color: Color
    var id: String { label }
}

struct StatsLegend: View {
    let items: [StatsLegendItem]
    var body: some View {
        StatsFlow(spacing: 14, lineSpacing: 6) {
            ForEach(items) { item in
                HStack(spacing: 6) {
                    Circle().fill(item.color).frame(width: 8, height: 8)
                    Text(item.label)
                }
                .font(.caption).foregroundStyle(T.muted)
            }
        }
    }
}

/// Press feedback for whole-row buttons (no tint, a light dim).
struct StatsRowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Wrapping row (CSS flex-wrap) for chips and legends.
struct StatsFlow: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(0, rows.count - 1))
        let proposed = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        return CGSize(width: proposed ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for i in row.items {
                let s = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y + (row.height - s.height) / 2), anchor: .topLeading, proposal: ProposedViewSize(s))
                x += s.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width maxW: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [], row = Row()
        for (i, v) in subviews.enumerated() {
            let s = v.sizeThatFits(.unspecified)
            let needed = row.items.isEmpty ? s.width : row.width + spacing + s.width
            if !row.items.isEmpty && needed > maxW {
                rows.append(row)
                row = Row()
            }
            row.width = row.items.isEmpty ? s.width : row.width + spacing + s.width
            row.height = max(row.height, s.height)
            row.items.append(i)
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}

/// Fixed-proportion columns (CSS `grid-template-columns` with fr units), one row.
struct StatsColumns: Layout {
    var weights: [CGFloat]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        var height: CGFloat = 0
        for (i, v) in subviews.enumerated() {
            height = max(height, v.sizeThatFits(ProposedViewSize(width: columnWidth(i, width), height: nil)).height)
        }
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (i, v) in subviews.enumerated() {
            let w = columnWidth(i, bounds.width)
            v.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: w, height: bounds.height))
            x += w
        }
    }

    private func columnWidth(_ i: Int, _ total: CGFloat) -> CGFloat {
        guard !weights.isEmpty else { return 0 }
        return total * weights[min(i, weights.count - 1)] / weights.reduce(0, +)
    }
}

/// Muted text with bold, full-colour parts (V2 `<b>` / `<strong>` in summary lines).
func statsRich(_ parts: [(String, Bool)], size: CGFloat) -> AttributedString {
    var out = AttributedString()
    for (s, bold) in parts {
        var a = AttributedString(s)
        a.foregroundColor = bold ? T.fg : T.muted
        a.font = T.body(size, bold ? .semibold : .regular)
        out += a
    }
    return out
}

extension StatsTone {
    var color: Color {
        switch self {
        case .up: T.good
        case .down: T.bad
        case .plain: T.muted
        }
    }
}

// MARK: - Period picker (§4.14.1)

/// The period every card below uses: a pop-up for the mode (last 7 days, this month, last month,
/// pick a month, custom range), a month pop-up for "Pick month" and From / To dates for a range.
struct StatsPeriodBar: View {
    @Environment(Store.self) private var store

    var body: some View {
        @Bindable var st = StatsState.shared
        let calc = StatsCalc(store)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Menu {
                    Picker("Period", selection: Binding(get: { st.mode }, set: { m in Haptic.tap(); st.select(m) })) {
                        ForEach(StatsMode.allCases) { Text($0.title).tag($0) }
                    }
                } label: {
                    StatsMenuLabel(title: st.mode.title, icon: "calendar")
                }
                .accessibilityLabel("Period, \(st.mode.title)")
                if st.mode == .pick { monthPicker(calc.monthOptions, selection: $st.month, today: calc.today) }
                Spacer(minLength: 0)
            }
            if st.mode == .range { rangePicker(from: $st.from, to: $st.to, today: calc.today) }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: st.mode)
    }

    /// V2's month <select>, newest first.
    private func monthPicker(_ options: [String], selection: Binding<String?>, today: String) -> some View {
        let current = selection.wrappedValue ?? StatsYM.of(today)
        return Menu {
            Picker("Month", selection: Binding(get: { current }, set: { selection.wrappedValue = $0; Haptic.tap() })) {
                ForEach(options, id: \.self) { Text(StatsYM.long($0)).tag($0) }
            }
        } label: {
            StatsMenuLabel(title: StatsYM.long(current))
        }
        .accessibilityLabel("Month, \(StatsYM.long(current))")
    }

    /// V2's From / To date inputs (max today).
    private func rangePicker(from: Binding<String?>, to: Binding<String?>, today: String) -> some View {
        let last = Dates.parse(today).addingTimeInterval(86_399)
        func field(_ title: String, _ key: Binding<String?>, _ fallback: String) -> some View {
            DatePicker(selection: Binding(get: { Dates.parse(key.wrappedValue ?? fallback) },
                                          set: { key.wrappedValue = Dates.key($0) }),
                       in: ...last, displayedComponents: .date) {
                Text(title).font(.body).foregroundStyle(T.fg)
            }
            .datePickerStyle(.compact)
            .tint(T.accent)
            .frame(minHeight: 48)
        }
        // Two grouped rows, like a Calendar event's Starts / Ends.
        return VStack(spacing: 0) {
            field("From", from, Dates.add(today, -14))
            Rectangle().fill(T.line).frame(height: 0.5)
            field("To", to, today)
        }
        .padding(.horizontal, 16)
        .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
    }
}

// MARK: - Report card banner (§4.14.7)

struct StatsBanner: View {
    let period: StatsPeriod
    @Environment(Store.self) private var store

    var body: some View {
        let played = period.keys.filter { store.score($0) != nil || store.isRest($0) }
        let scores = played.compactMap { store.score($0) }
        let wins = played.filter { store.kept($0) }.count
        let avg = scores.isEmpty ? 0 : Int(statsRound(Double(scores.reduce(0, +)) / Double(scores.count)))
        let best = scores.max() ?? 0
        let winRate = played.isEmpty ? 0 : Double(wins) / Double(played.count)
        let title = scores.isEmpty ? "No battles yet" : Double(avg) >= store.keep ? "Winning stretch" : "Room to climb"

        Card {
            HStack(spacing: 14) {
                RankChip(rank: scores.isEmpty ? nil : rankOf(avg), size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(.title3, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                    if !scores.isEmpty { TierBadge(tier: .of(score: avg)).padding(.vertical, 2) }
                    Text("Report card · " + period.name).font(.subheadline).foregroundStyle(T.muted)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ProgressRing(p: winRate, color: T.accent, lineWidth: 6) {
                    VStack(spacing: 0) {
                        Text(played.isEmpty ? "–" : "\(Int(statsRound(winRate * 100)))%")
                            .font(T.number(15)).monospacedDigit()
                            .contentTransition(.numericText())
                        Text("wins").font(.caption2).foregroundStyle(T.muted)
                    }
                }
                .frame(width: 58, height: 58)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(played.isEmpty ? "No wins yet" : "\(Int(statsRound(winRate * 100))) percent of days won")
            }
            HStack(alignment: .top, spacing: 8) {
                stat("Victories", "\(wins)/\(played.count)")
                stat("Avg score", scores.isEmpty ? "–" : "\(avg)")
                stat("Best day", scores.isEmpty ? "–" : "\(best)")
                // V2 labelled this "XP earned", but it is the sum of day scores, not XP (§10.9).
                stat("Points", fmtInt(Double(scores.reduce(0, +))))
            }
            .padding(.top, 2)
            Text(scores.isEmpty ? "Grade from your average day score." : "Grade from your average day score. Win line is \(Int(store.keep)).")
                .font(.caption).foregroundStyle(T.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(T.muted).lineLimit(1).minimumScaleFactor(0.7)
            Text(value).font(T.number(17)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Report (§4.14.3)

private struct StatsReportModel {
    struct Cell: Identifiable {
        let label: String
        var value: String
        var delta: StatsDelta
        var sub: String
        var id: String { label }
    }

    let cells: [Cell]
    let daysLabel: String
    let note: String

    init(calc: StatsCalc, period p: StatsPeriod) {
        let store = calc.store
        let n = p.keys.count, dn = Double(max(1, n))
        let prev = store.rangeKeys(Dates.add(p.a, -n), Dates.add(p.a, -1))
        var A = calc.agg(p.keys)
        var P: StatsAgg? = calc.agg(prev)
        var cmp: String?
        let q = StatsYM.add(p.ym, -1)
        if p.startsHistMonth, let h = calc.hist(p.ym) {
            // A whole historical month: compare with the month before when that is historical too.
            A = h
            P = calc.hist(q)
            cmp = P == nil ? nil : "vs " + StatsYM.long(q)
        } else if p.a == StatsYM.start(p.ym), let h = calc.hist(q) {
            // The first tracked month: compare with the last Notion month at the same pace.
            P = h.scaled(min(1, Double(n) / Double(h.days)))
            let pace: String = n < h.days ? " at the same pace (\(n) of \(h.days) days)" : ""
            cmp = "vs \(StatsYM.long(q))\(pace)"
        }

        func d(_ c: Double?, _ pv: Double?, _ inverse: Bool = false) -> StatsDelta { statsDelta(c, pv, inverse: inverse) }
        let rate = store.setting("rate")
        var cells: [Cell] = [
            Cell(label: "Received", value: statsUSD(A.recv), delta: d(A.recv, P?.recv), sub: "client payments in"),
            Cell(label: "Net profit", value: statsSignedUSD(A.profit), delta: d(A.profit, P?.profit), sub: "expenses " + statsINR(A.exp)),
            Cell(label: "Value created", value: store.money(A.earn), delta: d(A.earn, P?.earn), sub: "avg " + store.money(A.earn / dn) + "/day"),
            Cell(label: "Videos edited", value: statsNum(A.vids), delta: d(A.vids, P?.vids),
                 sub: "you \(statsNum(A.vMe)) · team \(statsNum(A.vTeam))"),
            Cell(label: "Work", value: statsHours(A.work), delta: d(A.work, P?.work), sub: "avg " + statsHours(A.work / dn) + "/day"),
            Cell(label: "Skill learning", value: statsHours(A.skill), delta: d(A.skill, P?.skill), sub: ""),
            Cell(label: "Personal brand", value: statsHours(A.brand), delta: d(A.brand, P?.brand), sub: ""),
            Cell(label: "Research & building", value: statsHours(A.build), delta: d(A.build, P?.build), sub: ""),
            Cell(label: "Pages read", value: statsNum(A.read), delta: d(A.read, P?.read), sub: "avg " + statsNum(r1(A.read / dn)) + "/day"),
            Cell(label: "Posts", value: statsNum(A.posts), delta: d(A.posts, P?.posts), sub: ""),
            Cell(label: "Outreach", value: statsNum(A.out), delta: d(A.out, P?.out), sub: ""),
            Cell(label: "Workouts", value: statsNum(A.woDays), delta: d(A.woDays, P?.woDays),
                 sub: "~" + statsNum(r1(A.woDays / dn * 7)) + " per week"),
            Cell(label: "Social / TV", value: statsHours(A.scr), delta: d(A.scr, P?.scr, true), sub: "cost " + store.money(A.scr * rate)),
            Cell(label: "Avg day score", value: A.score.map { "\(Int($0))%" } ?? "–", delta: d(A.score, P?.score),
                 sub: "\(Int(A.kept ?? 0))/\(n) productive+ days"),
            Cell(label: "P1 completed", value: A.p1.map { "\(Int($0))%" } ?? "–", delta: d(A.p1, P?.p1), sub: "of days with a P1 set"),
            Cell(label: "Avg sleep", value: A.sleep.map { statsNum($0) + "h" } ?? "–", delta: d(A.sleep, P?.sleep), sub: ""),
            Cell(label: "Fuel days", value: "\(Int(A.fuel ?? 0))/\(n)", delta: d(A.fuel, P?.fuel), sub: "calories + protein hit"),
            Cell(label: "Weight", value: A.kg.map { statsNum($0) + " kg" } ?? "–",
                 delta: Self.change(A.kgD, zeroSign: "") { statsNum($0) + " kg in period" }, sub: ""),
            Cell(label: "Followers", value: A.fol.map(statsFmtN) ?? "–",
                 delta: Self.change(A.folD, zeroSign: "+") { statsFmtN($0) + " in period" }, sub: ""),
        ]
        if A.hist {
            for i in cells.indices where ["Avg day score", "Fuel days", "P1 completed"].contains(cells[i].label) {
                cells[i].value = "–"
                cells[i].delta = StatsDelta(text: "–")
                cells[i].sub = "tracked from Nov 2026"
            }
        }
        self.cells = cells
        let plural: String = n > 1 ? "s" : "", totals: String = A.hist ? " · monthly totals" : ""
        daysLabel = "\(p.name) · \(n) day\(plural)\(totals)"
        if A.hist {
            let change: String = cmp.map { ". Change \($0). Green is better." } ?? "."
            note = "Monthly totals from your Notion tracker\(change) Day-by-day detail starts 1 Nov 2026."
        } else if A.logged > 0 {
            let vs: String = cmp ?? (n == 1 ? "vs the day before" : "vs the \(n) days before")
            note = "Change \(vs). Green is better."
        } else {
            note = "Nothing logged in this period yet."
        }
    }

    /// "+1.2 kg in period" / "−340 in period": green when up, red when down. V2 writes a zero
    /// weight change unsigned and a zero follower change as "+0".
    private static func change(_ v: Double?, zeroSign: String, _ fmt: (Double) -> String) -> StatsDelta {
        guard let v else { return StatsDelta(text: "–") }
        return StatsDelta(text: (v > 0 ? "+" : v < 0 ? "−" : zeroSign) + fmt(abs(v)), tone: v > 0 ? .up : v < 0 ? .down : .plain)
    }
}

struct StatsReportCard: View {
    let period: StatsPeriod
    @Environment(Store.self) private var store

    var body: some View {
        @Bindable var st = StatsState.shared
        let calc = StatsCalc(store)
        let report = StatsReportModel(calc: calc, period: period)
        let shown = report.cells.filter { st.showAll || STATS_KEY_ROWS.contains($0.label) }

        StatsSection("Report", detail: report.daysLabel) {
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                ForEach(Array(stride(from: 0, to: shown.count, by: 2)), id: \.self) { i in
                    GridRow {
                        cell(shown[i])
                        if i + 1 < shown.count { cell(shown[i + 1]) } else { Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]) }
                    }
                }
            }

            Button {
                Haptic.tap()
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { st.showAll.toggle() }
            } label: {
                Text(st.showAll ? "Show less" : "Show all \(report.cells.count)")
                    .font(.system(.subheadline, weight: .semibold)).foregroundStyle(T.accent)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(StatsRowPressStyle())

            Text(report.note).font(.footnote).foregroundStyle(T.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
    }

    /// Metric tile: name, big rounded value, the change (green better / red worse), one muted line.
    private func cell(_ c: StatsReportModel.Cell) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(c.label).font(.system(.footnote, weight: .semibold)).foregroundStyle(T.muted)
                .lineLimit(1).minimumScaleFactor(0.75)
            Text(c.value).font(T.number(26)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
                .contentTransition(.numericText())
            Text(c.delta.text).font(.system(.caption, weight: .semibold)).monospacedDigit()
                .foregroundStyle(c.delta.tone.color)
            if !c.sub.isEmpty {
                Text(c.sub).font(.caption).monospacedDigit().foregroundStyle(T.muted)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Month over month (§4.14.4)

struct StatsMoMCard: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui

    var body: some View {
        @Bindable var st = StatsState.shared
        let calc = StatsCalc(store)
        let months = calc.momMonths
        let metric = st.mom
        let values = months.map { calc.monthAgg($0)?[metric] ?? 0 }
        let cur = StatsYM.of(calc.today), prev = StatsYM.add(cur, -1)

        StatsSection(title: "Month over month") {
            Menu {
                Picker("Metric", selection: Binding(get: { metric }, set: { k in Haptic.tap(); st.mom = k })) {
                    ForEach(STATS_MOMS) { Text($0.label).tag($0.key) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(STATS_MOMS.first { $0.key == metric }?.label ?? "")
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
                }
                .font(.system(.subheadline, weight: .semibold))
                .foregroundStyle(T.accent)
                .frame(minHeight: 32)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Metric")
        } content: {
            StatsCard {
                momContent(months: months, values: values, metric: metric, cur: cur, prev: prev)
            }
        }
    }

    @ViewBuilder
    private func momContent(months: [String], values: [Double], metric: String, cur: String, prev: String) -> some View {
        let st = StatsState.shared
        Group {
            if values.contains(where: { $0 != 0 }) {
                StatsMoMChart(
                    months: months, values: values, metric: metric,
                    isSelected: { ym in
                        (st.mode == .pick && st.month == ym) || (st.mode == .month && ym == cur) || (st.mode == .last && ym == prev)
                    },
                    fmt: fmt,
                    onSelect: { ym in
                        // The callout (tipLines) now shows the month and its number; the
                        // report below still switches to the tapped month.
                        st.month = ym
                        st.mode = .pick
                    },
                    tipLines: { i in momTip(i, months: months, values: values, metric: metric, cur: cur) }
                )
                summary(months: months, values: values, cur: cur, prev: prev, mode: st.mode, picked: st.month)
                Text("Tap a month to see its number and open its report.")
                    .font(.caption).foregroundStyle(T.dim)
            } else {
                StatsEmpty(text: metric == "score" ? "Day scores start with your daily tracking in November 2026."
                                                   : "Each month you log becomes a bar here.")
            }
        }
    }

    /// Callout for a tapped month: the month, its exact number, and the change from the month before.
    private func momTip(_ i: Int, months: [String], values: [Double], metric: String, cur: String) -> [String] {
        let label = STATS_MOMS.first { $0.key == metric }?.label ?? ""
        let ym = months[i], v = values[i]
        var lines = [StatsYM.long(ym) + (ym == cur ? " · so far" : ""), label + " " + exact(v, metric)]
        if i > 0, values[i - 1] != 0, ym != cur {
            let p = values[i - 1], pct = Int(abs(statsRound((v - p) / abs(p) * 100)))
            lines.append((v >= p ? "+" : "−") + "\(pct)% vs " + StatsYM.bare(months[i - 1]))
        }
        return lines
    }

    /// Unrounded callout value: "$2,350", "41.5h", "62%", "18".
    private func exact(_ v: Double, _ metric: String) -> String {
        if ["earn", "recv", "profit"].contains(metric) {
            return (v < 0 ? "−" : "") + store.currency + fmtInt(statsRound(abs(v)))
        }
        if metric == "score" { return "\(Int(statsRound(v)))%" }
        if ["work", "scr", "brand", "skill", "build"].contains(metric) { return statsHours(v) }
        return fmtInt(statsRound(v))
    }

    /// Axis / value format: money "$X" or "$Xk", score "N%", hours "Nh", else an integer.
    private func fmt(_ v: Double) -> String {
        let metric = StatsState.shared.mom
        if ["earn", "recv", "profit"].contains(metric) {
            let a = abs(v)
            let sign: String = v < 0 ? "−" : ""
            let amount: String = a >= 1000 ? "\(statsNum(r1(a / 1000)))k" : fmtInt(statsRound(a))
            return "\(sign)\(store.currency)\(amount)"
        }
        if metric == "score" { return "\(Int(statsRound(v)))%" }
        if ["work", "scr", "brand", "skill", "build"].contains(metric) { return "\(Int(statsRound(v)))h" }
        return fmtInt(statsRound(v))
    }

    private func summary(months: [String], values: [Double], cur: String, prev: String, mode: StatsMode, picked: String?) -> some View {
        let metric = StatsState.shared.mom
        let label = STATS_MOMS.first { $0.key == metric }?.label ?? ""
        let sel = mode == .pick ? (picked ?? cur) : mode == .last ? prev : cur

        // Best (lowest for screen time) finished month with data.
        var best: Int?
        for i in months.indices where months[i] < cur && values[i] != 0 {
            if let b = best {
                if metric == "scr" ? values[i] < values[b] : values[i] > values[b] { best = i }
            } else {
                best = i
            }
        }
        func yearAvg(_ y: String) -> Double? {
            let l = months.indices.filter { months[$0] < cur && values[$0] != 0 && months[$0].hasPrefix(y) }.map { values[$0] }
            return l.isEmpty ? nil : l.reduce(0, +) / Double(l.count)
        }
        let a25 = yearAvg("2025"), a26 = yearAvg("2026")

        var lines: [AttributedString] = []
        if let si = months.firstIndex(of: sel) {
            lines.append(statsRich([(StatsYM.long(sel), true),
                                    (" · \(label) \(fmt(values[si]))\(sel == cur ? " so far" : "")", false)], size: 13))
        }
        if let b = best {
            lines.append(statsRich([((metric == "scr" ? "Lowest" : "Best") + " month: ", false), (StatsYM.long(months[b]), true),
                                    (" · " + fmt(values[b]), false)], size: 13))
        }
        if metric != "score", let a25, let a26 {
            let change = Int(abs(statsRound((a26 - a25) / a25 * 100)))
            let sign: String = a26 >= a25 ? "+" : "−"
            let pct: String = a25 != 0 ? " (\(sign)\(change)%)" : ""
            lines.append(statsRich([("Average month: 2025 " + fmt(a25) + " → 2026 ", false), (fmt(a26), true), (pct, false)], size: 13))
        }
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(lines.indices, id: \.self) { Text(lines[$0]).monospacedDigit().fixedSize(horizontal: false, vertical: true) }
        }
    }
}

// MARK: - 2025 vs 2026 (§4.14.5)

struct StatsYoYCard: View {
    @Environment(Store.self) private var store
    private let weights: [CGFloat] = [1.3, 1, 1, 1]

    var body: some View {
        let calc = StatsCalc(store)
        let m26List = finished("2026", calc)
        let m25 = finished("2025", calc).compactMap(calc.monthAgg)
        let m26 = m26List.compactMap(calc.monthAgg)
        let n26 = m26.count

        StatsSection("2025 vs 2026", detail: "Average per month") {
            VStack(spacing: 0) {
                StatsColumns(weights: weights) {
                    ForEach(Array(["", "2025", "2026", "Change"].enumerated()), id: \.offset) { i, s in
                        Text(s)
                            .font(.system(.caption, weight: .semibold)).foregroundStyle(T.muted)
                            .frame(maxWidth: .infinity, alignment: i == 0 ? .leading : .trailing)
                    }
                }
                .padding(.top, 8).padding(.bottom, 6)
                .accessibilityHidden(true)
                ForEach(STATS_YOY) { r in
                    let a = avg(m25, r.key), b = avg(m26, r.key)
                    // V2: no change unless 2025 has a non-zero average and 2026 has a value.
                    let change = a == nil || a == 0 || b == nil ? StatsDelta(text: "–") : statsDelta(b, a, inverse: r.inverse)
                    row {
                        Text(r.label).font(.subheadline).foregroundStyle(T.fg)
                            .lineLimit(2).minimumScaleFactor(0.85)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        number(format(a, r.unit), color: T.muted)
                        number(format(b, r.unit), color: T.fg)
                        number(change.text, color: change.tone == .plain ? T.muted : change.tone.color, bold: change.tone != .plain)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 6)
            .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
            Text(note(finished: n26, last: m26List.last)).font(.footnote).foregroundStyle(T.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
    }

    private func note(finished n: Int, last: String?) -> String {
        let plural = n == 1 ? "" : "s"
        let range = last.map { " (Jan to \(StatsYM.long($0)))" } ?? ""
        return "2025: all 12 months. 2026: \(n) finished month\(plural)\(range). The current month joins once it ends. "
            + "Team videos and workout days before November are estimates."
    }

    /// Finished months of a year: before the current month, and historical or with daily keys.
    private func finished(_ year: String, _ calc: StatsCalc) -> [String] {
        let cur = StatsYM.of(calc.today)
        let daily = Set(calc.dailyKeys.map { StatsYM.of($0) })
        return (1...12).map { year + String(format: "-%02d", $0) }.filter { $0 < cur && (isHist($0) || daily.contains($0)) }
    }

    /// Mean of a field over the months that have it.
    private func avg(_ list: [StatsAgg], _ key: String) -> Double? {
        let l = list.compactMap { $0[key] }
        return l.isEmpty ? nil : l.reduce(0, +) / Double(l.count)
    }

    /// One grouped row with a hairline above it.
    private func row<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        StatsColumns(weights: weights) { content() }
            .padding(.vertical, 11)
            .frame(minHeight: 44)
            .overlay(alignment: .top) { Rectangle().fill(T.line).frame(height: 0.5) }
    }

    private func number(_ s: String, color: Color, bold: Bool = false) -> some View {
        Text(s).font(.system(.subheadline, weight: bold ? .semibold : .regular)).monospacedDigit().foregroundStyle(color)
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    /// "$1,250" / "12.5h" / "7.1h" (per night) / "42"
    private func format(_ v: Double?, _ unit: String) -> String {
        guard let v else { return "–" }
        switch unit {
        case "$": return statsSignedUSD(v)
        case "h", "avg": return statsHours(v)
        default: return fmtInt(statsRound(v))
        }
    }
}

// MARK: - Screen time cost (§4.19)

struct StatsScreenCard: View {
    let period: StatsPeriod
    let chartKeys: [String]
    @Environment(Store.self) private var store

    private struct Model {
        var cost = "", hours = "", avg = "–", trend = "–", trendLabel = ""
        var trendTone = StatsTone.plain
        var verdict = AttributedString()
    }

    var body: some View {
        let m = model()
        StatsSection("Screen time cost", detail: store.currency + statsNum(store.setting("rate")) + "/hr") {
            StatsCard {
                Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                    GridRow {
                        kpi(m.cost, "Lost · " + period.name, color: T.bad)
                        kpi(m.hours, "Social / TV · " + period.name)
                    }
                    GridRow {
                        kpi(m.avg, "Daily average")
                        kpi(m.trend, m.trendLabel, color: m.trendTone == .plain ? T.fg : m.trendTone.color)
                    }
                }
                Text(m.verdict).fixedSize(horizontal: false, vertical: true)
                if !period.startsHistMonth {
                    StatsLegend(items: [
                        StatsLegendItem(label: "Work hours", color: StatsDraw.work),
                        StatsLegendItem(label: "Social media / TV", color: T.bad),
                        StatsLegendItem(label: "Daily limit", color: StatsDraw.target),
                    ])
                    .padding(.top, 4)
                    StatsPairChart(keys: chartKeys)
                }
            }
        }
    }

    private func kpi(_ value: String, _ label: String, color: Color = T.fg) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(T.number(22)).monospacedDigit().foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            Text(label).font(.caption).foregroundStyle(T.muted).lineLimit(2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(T.surface2, in: RoundedRectangle(cornerRadius: T.radiusSmall, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func model() -> Model {
        var m = Model()
        let rate = store.setting("rate")
        let name = period.name
        let ks = period.keys, n = ks.count
        let prev = store.rangeKeys(Dates.add(period.a, -n), Dates.add(period.a, -1))
        func sum(_ keys: [String], _ f: String) -> Double { keys.reduce(0) { $0 + (store.data.days[$1]?.n(f) ?? 0) } }
        func trend(_ a: Double?, _ p: Double?) {
            guard let a, let p, p != 0 else { m.trend = "–"; m.trendTone = .plain; return }
            let ch = Int(statsRound((a - p) / p * 100))
            m.trend = (ch > 0 ? "+" : "") + "\(ch)%"
            m.trendTone = ch > 0 ? .down : .up      // more screen time is bad
        }

        if period.startsHistMonth, let h = histAgg(period.ym) {
            let q = StatsYM.add(period.ym, -1), qh = isHist(q) ? histAgg(q) : nil
            m.cost = store.money(h.scr * rate)
            m.hours = statsHours(h.scr)
            m.avg = statsHours(h.scrAvg)
            m.trendLabel = qh == nil ? "vs month before" : "vs " + StatsYM.long(q)
            trend(h.scrAvg, qh?.scrAvg)
            m.verdict = statsRich([(name + ": ", false), (statsHours(h.scr) + " on screens vs " + statsHours(h.work) + " of work.", true),
                                   (" " + (h.scr > h.work ? "Screens won that month." : "Work won that month.") + " Monthly totals from Notion.", false)],
                                  size: 13)
            return m
        }

        let scr = sum(ks, "scr"), work = sum(ks, "work")
        m.cost = store.money(scr * rate)
        m.hours = statsHours(scr)
        m.trendLabel = n == 1 ? "vs the day before" : "vs the \(n) days before"
        let logged = ks.filter { store.data.days[$0]?.has("scr") ?? false }
        let loggedPrev = prev.filter { store.data.days[$0]?.has("scr") ?? false }
        let avg = logged.isEmpty ? nil : sum(logged, "scr") / Double(logged.count)
        let avgPrev = loggedPrev.isEmpty ? nil : sum(loggedPrev, "scr") / Double(loggedPrev.count)
        m.avg = avg.map(statsHours) ?? "–"
        trend(avg, avgPrev)

        if scr == 0 && work == 0 {
            m.verdict = statsRich([("Nothing logged for \(name). Log your social media hours each night from iPhone Screen Time.", false)], size: 13)
        } else if scr > work {
            m.verdict = statsRich([(name + ": ", false), (statsHours(scr) + " on screens vs " + statsHours(work) + " of work.", true),
                                   (" Screens are winning. Flip it.", false)], size: 13)
        } else {
            m.verdict = statsRich([(name + ": ", false), (statsHours(work) + " of work vs " + statsHours(scr) + " on screens.", true),
                                   (" Work is winning. Keep the gap growing.", false)], size: 13)
        }
        return m
    }
}
