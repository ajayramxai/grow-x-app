import SwiftUI

// Goals → Brand (V2 §2.3.2, §4.16): follower summary, KPI tiles, the per-platform
// "Update your numbers" form for the shared log day and 30-day follower sparklines.

struct GoalsBrandView: View {
    @Environment(AppUI.self) private var ui
    /// GoalsView's scroll proxy, for "Update followers" (scrolls to the form).
    let proxy: ScrollViewProxy
    @State private var focusTick = 0
    @State private var showWork = false

    private static let formAnchor = "goals-brand-update"

    var body: some View {
        let gs = GoalsState.shared
        VStack(alignment: .leading, spacing: 24) {
            GoalsBrandBanner(
                onUpdate: {
                    withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(Self.formAnchor, anchor: .top) }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { focusTick += 1 }
                },
                onWork: { goalsEndEditing(); showWork = true })
            GoalsBrandKpis()
            GoalsFollowerForm(day: Bindable(gs).logKey, focusTick: focusTick)
                .id(Self.formAnchor)
            GoalsGrowthCard()
        }
        .sheet(isPresented: $showWork, onDismiss: { ui.tapped() }) {
            GoalsBrandWorkSheet(day: gs.logKey)
        }
    }
}

// MARK: - Banner (§4.16.2)

private struct GoalsBrandBanner: View {
    @Environment(Store.self) private var store
    let onUpdate: () -> Void
    let onWork: () -> Void

    var body: some View {
        let t = Dates.todayKey()
        let total = store.folTotal(t)
        let fol = total ?? 0
        let gf = GoalsFmt.nz(store.setting("gFol"), 100000)
        let p = fol / gf
        GoalsBanner(icon: "person.2.fill", color: T.brand, p: p, big: gpct(p), small: "of " + kfmt(gf),
                    kicker: "Followers, all platforms",
                    title: kfmt(fol), titleSmall: "/ " + kfmt(gf),
                    level: store.goalsHero("influence"), note: note(fol, gf, t), stats: stats(t, total),
                    actions: [GoalsBannerAction(title: "Update followers", primary: true, run: onUpdate),
                              GoalsBannerAction(title: "Brand work", run: onWork)]) {
            legend(t)
        }
    }

    private func note(_ fol: Double, _ gf: Double, _ t: String) -> String {
        let need = gf - fol
        guard need > 0 else { return "Goal reached: \(kfmt(fol)) followers. Set a bigger one in Targets." }
        let end = store.settingStr("gEnd").isEmpty ? "2027-04-30" : store.settingStr("gEnd")
        let monthsLeft = max(1, Double(Dates.diff(t, end)) / 30.4)
        return kfmt(need) + " to go · about " + kfmt(need / monthsLeft) + " a month to hit it by " + Dates.monthShort(end)
    }

    private func stats(_ t: String, _ total: Double?) -> [GoalsBannerStat] {
        let week = store.folTotal(Dates.add(t, -7))
        let month = store.goalsMonthKeys(String(t.prefix(7)))
        let thisWeek = (total != nil && week != nil) ? GoalsFmt.signedK(total! - week!) : "–"
        return [
            GoalsBannerStat(label: "This week", value: thisWeek),
            GoalsBannerStat(label: "Posts · " + Dates.monthShort(t), value: fmtInt(store.goalsSum(month, "posts"))),
            GoalsBannerStat(label: "Brand work", value: fmtNum(r1(store.goalsSum(month, "brand"))) + "h"),
        ]
    }

    @ViewBuilder private func legend(_ t: String) -> some View {
        let items = PLATFORMS.compactMap { p in store.fol(p.k, t).map { GoalsPlatformValue(p: p, v: $0) } }
        if !items.isEmpty {
            GoalsFlow(spacing: 12, lineSpacing: 6) {
                ForEach(items) { x in
                    HStack(spacing: 5) {
                        Circle().fill(Color(hex: x.p.c)).frame(width: 7, height: 7)
                        Text(x.p.t).font(.caption).foregroundStyle(T.muted)
                        Text(kfmt(x.v)).font(.system(.caption, weight: .semibold)).monospacedDigit()
                    }
                }
            }
        }
    }
}

private struct GoalsPlatformValue: Identifiable {
    let p: Platform
    let v: Double
    var id: String { p.k }
}

// MARK: - KPI grid

private struct GoalsBrandKpis: View {
    @Environment(Store.self) private var store

    var body: some View {
        let t = Dates.todayKey()
        let total = store.folTotal(t)
        let l7 = (0..<7).map { Dates.add(t, -$0) }
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader("At a glance")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                GoalsKpiTile(label: "Total followers", value: total.map(GoalsFmt.fmtN) ?? "–")
                GoalsKpiTile(label: "New this week", value: GoalsFmt.dlt(total, store.folTotal(Dates.add(t, -7))))
                GoalsKpiTile(label: "New this month", value: GoalsFmt.dlt(total, store.folTotal(Dates.add(t, -30))))
                GoalsKpiTile(label: "Brand hours, 7 days", value: fmtNum(r1(store.goalsSum(l7, "brand"))) + "h")
                GoalsKpiTile(label: "Posts, 7 days", value: fmtInt(store.goalsSum(l7, "posts")))
                GoalsKpiTile(label: "Reach, 7 days", value: reach(l7).map(GoalsFmt.fmtN) ?? "–")
            }
        }
    }

    /// Σ soc.*.r over the days, nil when no reach was logged.
    private func reach(_ keys: [String]) -> Double? {
        var sum = 0.0, any = false
        for k in keys {
            for (_, v) in store.value(k, "soc")?.object ?? [:] {
                if let o = v.object, o.has("r") { sum += o.n("r"); any = true }
            }
        }
        return any ? sum : nil
    }
}

// MARK: - Update your numbers

private struct GoalsFollowerForm: View {
    @Environment(Store.self) private var store
    @Binding var day: String
    let focusTick: Int

    private static let fieldW: CGFloat = 92

    var body: some View {
        let prev = Dates.add(day, -1)
        VStack(alignment: .leading, spacing: 8) {
            GoalsSection(title: "Update your numbers", spacing: 0) {
                GoalsDayNav(dayKey: $day, sub: "Brand growth")
                    .padding(.bottom, 6)
                GoalsSeparator()
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Text("Followers").frame(width: Self.fieldW)
                    Text("Reach").frame(width: Self.fieldW)
                }
                .font(.caption).foregroundStyle(T.muted)
                .padding(.top, 10).padding(.bottom, 2)
                ForEach(Array(PLATFORMS.enumerated()), id: \.element.k) { i, p in
                    if i > 0 { GoalsSeparator() }
                    GoalsPlatformRow(platform: p, day: day, last: store.fol(p.k, prev),
                                     fieldW: Self.fieldW, focusTick: i == 0 ? focusTick : 0)
                }
            }
            GoalsFootnote("Log followers whenever you check. Reach is that day's views or accounts reached.")
                .padding(.horizontal, 4)
        }
    }
}

private struct GoalsPlatformRow: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    let platform: Platform
    let day: String
    /// Last known count before the edited day.
    let last: Double?
    let fieldW: CGFloat
    let focusTick: Int

    var body: some View {
        let o = store.value(day, "soc")?[platform.k]?.object ?? [:]
        let f = o.has("f") ? o.n("f") : nil
        let r = o.has("r") ? o.n("r") : nil
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Circle().fill(Color(hex: platform.c)).frame(width: 8, height: 8)
                    Text(platform.t).font(.system(.subheadline, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                }
                Text(last.map { "Last " + GoalsFmt.fmtN($0) } ?? "No data yet")
                    .font(.caption).foregroundStyle(T.muted).lineLimit(1)
                    .padding(.leading, 14)
            }
            Spacer(minLength: 4)
            field(value: f, placeholder: last.map(fmtPlain) ?? "0", field: "f", tick: focusTick)
                .accessibilityLabel(platform.t + " followers")
            field(value: r, placeholder: "0", field: "r", tick: 0)
                .accessibilityLabel(platform.t + " reach")
        }
        .padding(.vertical, 8)
    }

    private func field(value: Double?, placeholder: String, field: String, tick: Int) -> some View {
        GoalsNumField(key: day, value: value, placeholder: placeholder, width: fieldW, focusTick: tick) { k, v in
            store.goalsSetSoc(k, platform.k, field, v)
            ui.tapped()
            ui.show("Saved")
            return true
        }
    }
}

// MARK: - Follower growth, 30 days (§4.16.1)

private struct GoalsSpark: Identifiable {
    let p: Platform
    let values: [Double?]
    var id: String { p.k }
    var first: Double? { values.compactMap { $0 }.first }
    var last: Double? { values.compactMap { $0 }.last }
}

private struct GoalsGrowthCard: View {
    @Environment(Store.self) private var store

    var body: some View {
        let t = Dates.todayKey()
        let days = (0..<30).reversed().map { Dates.add(t, -$0) }
        let lines = PLATFORMS.compactMap { p -> GoalsSpark? in
            let s = store.goalsFolSeries(p.k, days)
            return s.contains { $0 != nil } ? GoalsSpark(p: p, values: s) : nil
        }
        GoalsSection(title: "Follower growth", trailing: "30 days", spacing: 0) {
            if lines.isEmpty {
                Text("Enter today's follower counts above. Your growth lines start from there.")
                    .font(.subheadline).foregroundStyle(T.muted)
            } else {
                ForEach(Array(lines.enumerated()), id: \.element.id) { i, s in
                    if i > 0 { GoalsSeparator() }
                    sparkRow(s, days: days)
                }
            }
        }
    }

    private func sparkRow(_ s: GoalsSpark, days: [String]) -> some View {
        let color = Color(hex: s.p.c)
        let delta = (s.last ?? 0) - (s.first ?? 0)
        let tone = delta > 0 ? T.good : delta < 0 ? T.bad : T.muted
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(s.p.t).font(.system(.subheadline, weight: .semibold))
                Spacer()
                Text(s.last.map(GoalsFmt.fmtN) ?? "–").font(T.number(17)).monospacedDigit()
                Text(GoalsFmt.dlt(s.last, s.first)).font(.system(.footnote, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(tone)
            }
            GoalsSparkline(values: s.values, color: color, name: s.p.t, days: days)
                .frame(height: 48)
        }
        .padding(.vertical, 12)
    }
}

/// Soft area + 2 pt line + a dot on the last point.
private struct GoalsSparkline: View {
    let values: [Double?]
    let color: Color
    /// Platform name and the 30 days behind `values`, for the tap callout.
    let name: String
    let days: [String]

    /// Logged points only, so a tap always lands on a real count.
    private var logged: [(i: Int, v: Double)] { values.enumerated().compactMap { i, v in v.map { (i: i, v: $0) } } }

    var body: some View {
        chart
            .chartTips(owner: "spark-" + name, highlight: false, slots: { size in
                let n = CGFloat(max(1, values.count - 1))
                return chartColumns(xs: logged.map { 4 + CGFloat($0.i) / n * (size.width - 8) }, size: size)
            }) { j in
                let pts = logged
                guard pts.indices.contains(j), days.indices.contains(pts[j].i) else { return nil }
                var lines = [goalsNice(days[pts[j].i]), name + " " + GoalsFmt.fmtN(pts[j].v)]
                if j > 0 { lines.append(GoalsFmt.dlt(pts[j].v, pts[j - 1].v) + " since " + GoalsFmt.dayMon(days[pts[j - 1].i])) }
                return (lines, nil)
            }
    }

    private var chart: some View {
        Canvas { ctx, size in
            let pts = values.enumerated().compactMap { i, v in v.map { (i: i, v: $0) } }
            guard let lo = pts.map(\.v).min(), let hi = pts.map(\.v).max() else { return }
            let pad: CGFloat = 6
            let n = CGFloat(max(1, values.count - 1))
            let cg = pts.map { p -> CGPoint in
                let x = 4 + CGFloat(p.i) / n * (size.width - 8)
                let y = hi == lo ? size.height / 2 : pad + (1 - CGFloat((p.v - lo) / (hi - lo))) * (size.height - pad * 2)
                return CGPoint(x: x, y: y)
            }
            guard let firstPt = cg.first, let lastPt = cg.last else { return }
            var area = Path()
            area.move(to: CGPoint(x: firstPt.x, y: size.height))
            for p in cg { area.addLine(to: p) }
            area.addLine(to: CGPoint(x: lastPt.x, y: size.height))
            area.closeSubpath()
            ctx.fill(area, with: .color(color.opacity(0.12)))
            if cg.count > 1 {
                var line = Path()
                line.addLines(cg)
                ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            ctx.goalsDot(lastPt, r: 3, color: color)
        }
    }
}

// MARK: - "Brand work" sheet (stands in for Play's attack sheet)

private struct GoalsBrandWorkSheet: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    @Environment(\.dismiss) private var dismiss
    let day: String

    var body: some View {
        let part = SCORE_PARTS.first { $0.id == "brand" }!
        let res = store.part(part, store.day(day))
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Personal brand").font(.system(.title2, weight: .bold))
                            Spacer()
                            Text(fmtNum(res.got) + " / " + fmtNum(part.pts) + " damage")
                                .font(.system(.subheadline, design: .rounded, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(T.muted)
                                .contentTransition(.numericText())
                        }
                        Bar(value: res.r, color: res.r >= 1 ? T.good : T.accent)
                    }
                    .padding(.vertical, 6)
                }
                .goalsFormRows()
                Section {
                    StepperRow(title: "Brand hours", sub: "Target \(fmtNum(store.setting("brand")))h",
                               day: day, field: "brand", step: 0.5)
                    StepperRow(title: "Posts published", sub: "Tracked, not scored · target \(fmtNum(store.setting("posts")))",
                               day: day, field: "posts", step: 1)
                }
                .goalsFormRows()
                Section {
                    Button("Strike") { close() }
                        .buttonStyle(PrimaryButtonStyle())
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            .modifier(GoalsFormLook())
            .navigationTitle(goalsNice(day))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { close() }.fontWeight(.semibold)
                }
            }
            .modifier(GoalsKeyboardDone())
        }
        .tint(T.accent)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(T.bg)
    }

    private func close() {
        goalsEndEditing()
        ui.tapped()
        dismiss()
    }
}
