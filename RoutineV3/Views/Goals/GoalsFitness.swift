import SwiftUI

// Goals → Fitness (V2 §2.3.3, §4.17): body-goal banner, day nav, fuel (calories + protein with
// quick adds), training (week strip, workout toggle, type and length chips), body weight with a
// 60-day chart, 14-day fuel chart, workouts per week and the coach summary.

extension Store {
    /// V2 `gainRate`: weekly gain from 3-weigh-in averages over the last ~4 weeks, nil when unknown.
    func goalsGainRate() -> Double? {
        let t = Dates.todayKey(), from = Dates.add(t, -28)
        let rec = kgSeries().filter { $0.0 >= from }
        guard rec.count >= 3, let first = rec.first, let last = rec.last else { return nil }
        let days = Double(Dates.diff(first.0, last.0))
        guard days >= 7 else { return nil }
        let n = Double(min(3, rec.count))
        let a = rec.prefix(3).reduce(0) { $0 + $1.1 } / n
        let b = rec.suffix(3).reduce(0) { $0 + $1.1 } / n
        return (b - a) / days * 7
    }

    var goalsKg0: Double { GoalsFmt.nz(setting("kg0"), 65) }
    var goalsKg1: Double { GoalsFmt.nz(setting("kg1"), 72) }
    var goalsKg2: Double { GoalsFmt.nz(setting("kg2"), 75) }
    /// 6-month weight goal. V2's fallbacks disagree (70 vs 75); the DEF value 75 is used everywhere here.
    var goalsGKg: Double { GoalsFmt.nz(setting("gKg"), 75) }
}


struct GoalsFitnessView: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    /// GoalsView's scroll proxy, for "Log weight" (scrolls to the weight card).
    let proxy: ScrollViewProxy
    @State private var weightFocus = 0
    @State private var showWorkout = false

    private static let weightAnchor = "goals-fit-weight"

    var body: some View {
        let gs = GoalsState.shared
        let goal = "Goal " + fmtNum(store.goalsKg0) + " → " + fmtNum(store.goalsKg1) + "–" + fmtNum(store.goalsKg2) + " kg"
        VStack(alignment: .leading, spacing: 24) {
            GoalsFitBanner(
                onWeight: {
                    withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(Self.weightAnchor, anchor: .top) }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { weightFocus += 1 }
                },
                onWorkout: { goalsEndEditing(); showWorkout = true })
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader("Log a day")
                GoalsCard { GoalsDayNav(dayKey: Bindable(gs).logKey, sub: goal) }
            }
            GoalsFuelCard(day: gs.logKey)
            GoalsTrainingCard(day: gs.logKey)
            GoalsWeightCard(day: gs.logKey, focusTick: weightFocus)
                .id(Self.weightAnchor)
            GoalsFuelChartCard()
            GoalsWeeksCard()
            GoalsFitCoachCard()
        }
        .sheet(isPresented: $showWorkout, onDismiss: { ui.tapped() }) {
            GoalsWorkoutSheet(day: gs.logKey)
        }
    }
}

// MARK: - Banner (§4.17.3)

private struct GoalsFitBanner: View {
    @Environment(Store.self) private var store
    let onWeight: () -> Void
    let onWorkout: () -> Void

    var body: some View {
        let t = Dates.todayKey()
        let kg = store.kgAt(t)
        let k0 = store.goalsKg0, gk = store.goalsGKg
        let p = kg.map { gk == k0 ? 0 : max(0, min(1, ($0 - k0) / (gk - k0))) } ?? 0
        let title = kg == nil ? "Log your weight" : kg! >= gk ? "Goal reached" : fmtNum(r1(gk - kg!)) + " kg"
        let today = store.day(t)
        let note = "Today: " + fmtInt(today.n("kcal")) + " / " + fmtInt(store.setting("kcal")) + " kcal · "
            + fmtInt(today.n("pro")) + " / " + fmtInt(store.setting("pro")) + "g protein"
        GoalsBanner(icon: "figure.strengthtraining.traditional", color: T.good, p: p, big: kg.map { fmtNum($0) } ?? "–", small: "kg",
                    kicker: "Body goal · " + fmtNum(k0) + " → " + fmtNum(gk) + " kg",
                    title: title, titleSmall: (kg != nil && kg! < gk) ? "to go" : nil,
                    level: store.goalsHero("strength"), note: note, stats: stats(t, kg, k0),
                    actions: [GoalsBannerAction(title: "Log weight", primary: true, run: onWeight),
                              GoalsBannerAction(title: "Workout & food", run: onWorkout)]) {
            EmptyView()
        }
    }

    private func stats(_ t: String, _ kg: Double?, _ k0: Double) -> [GoalsBannerStat] {
        let woDays = store.weekKeys(t).filter { $0 <= t && store.goalsDidWo($0) }
        let wk = GoalsFmt.nz(store.setting("wk"), 4)
        let woMin = GoalsFmt.nz(store.setting("woMin"), 45)
        let mins = woDays.reduce(0.0) { $0 + GoalsFmt.nz(store.num($1, "woMin") ?? 0, woMin) }
        let fuel = (0..<7).filter { store.fuelOk(store.day(Dates.add(t, -$0))) }.count
        let gained = kg.map { (r1($0 - k0) < 0 ? "−" : "+") + fmtNum(abs(r1($0 - k0))) + " kg" } ?? "–"
        let start = store.settingStr("gStart").isEmpty ? START_DAY : store.settingStr("gStart")
        return [
            GoalsBannerStat(label: "Workouts · week", value: "\(woDays.count)/\(fmtNum(wk))", sub: fmtInt(mins) + " min"),
            GoalsBannerStat(label: "Fuel days · 7d", value: "\(fuel)/7"),
            GoalsBannerStat(label: "Gained", value: gained, sub: "Since " + GoalsFmt.monDay(start)),
        ]
    }
}

// MARK: - Fuel

private struct GoalsFuelCard: View {
    @Environment(Store.self) private var store
    let day: String

    var body: some View {
        let d = store.day(day)
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Fuel") { pill(d) }
            GoalsCard(spacing: 16) {
                GoalsFuelRow(day: day, label: "Calories", field: "kcal", unit: " kcal", target: store.setting("kcal"),
                             quick: [("+250", 250), ("+500", 500), ("+800 meal", 800), ("−250", -250)])
                GoalsSeparator()
                GoalsFuelRow(day: day, label: "Protein", field: "pro", unit: "g", target: store.setting("pro"),
                             quick: [("+10g", 10), ("+20g", 20), ("+30g", 30), ("−10g", -10)])
            }
        }
    }

    @ViewBuilder private func pill(_ d: JSONObject) -> some View {
        if !d.has("kcal") && !d.has("pro") {
            Pill(text: "Not logged")
        } else if store.fuelOk(d) {
            Pill(text: "Both hit", tone: T.good)
        } else {
            let kLeft = max(0, (store.setting("kcal") - d.n("kcal")).rounded())
            let pLeft = max(0, (store.setting("pro") - d.n("pro")).rounded())
            let parts = (kLeft > 0 ? [fmtInt(kLeft) + " kcal"] : []) + (pLeft > 0 ? [fmtInt(pLeft) + "g protein"] : [])
            Pill(text: parts.isEmpty ? "Almost there" : parts.joined(separator: " · ") + " to go", tone: T.warn)
        }
    }
}

private struct GoalsFuelRow: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    let day: String
    let label: String
    let field: String
    let unit: String
    let target: Double
    let quick: [(String, Double)]

    var body: some View {
        let v = store.num(day, field) ?? 0
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(.system(.subheadline, weight: .semibold)).foregroundStyle(T.muted)
                    (Text(fmtInt(v)).font(T.number(28, .bold))
                     + Text(" / " + fmtInt(target) + unit).font(.system(.subheadline, design: .rounded)).foregroundStyle(T.muted))
                        .monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .contentTransition(.numericText())
                }
                Spacer(minLength: 6)
                GoalsNumField(key: day, value: store.num(day, field), placeholder: "0", width: 88) { k, nv in
                    store.setNum(k, field, nv.map { r1($0) })
                    ui.tapped()
                    return true
                }
                .accessibilityLabel(label)
            }
            Bar(value: target > 0 ? v / target : 0, color: target > 0 && v >= target ? T.good : T.accent)
            HStack(spacing: 6) {
                ForEach(quick, id: \.0) { q in
                    Button(q.0) { add(q.1) }.buttonStyle(GoalsQuickButtonStyle())
                }
            }
        }
    }

    /// Quick add: `d[f] = max(0, (d[f]||0) + n)`; toast when this add makes both targets hit.
    private func add(_ n: Double) {
        Haptic.tap()
        ui.tapped()
        let before = store.fuelOk(store.day(day))
        store.setNum(day, field, max(0, (store.num(day, field) ?? 0) + n))
        if n > 0 && !before && store.fuelOk(store.day(day)) { ui.show("Both fuel targets hit") }
    }
}

// MARK: - Training

private struct GoalsTrainingCard: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    let day: String

    private static let dayLetters = ["M", "T", "W", "T", "F", "S", "S"]

    var body: some View {
        let t = Dates.todayKey()
        let week = store.weekKeys(day)
        let did = store.goalsDidWo(day)
        GoalsSection(title: "Training", spacing: 14) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    let k = week[i]
                    let on = store.goalsDidWo(k)
                    Text(Self.dayLetters[i])
                        .font(.system(.footnote, weight: .semibold))
                        .foregroundStyle(on ? Color.black : k > t ? T.dim : T.muted)
                        .frame(width: 34, height: 34)
                        .background(on ? T.good : T.surface2, in: Circle())
                        .padding(3)
                        .overlay {
                            if k == day { Circle().stroke(T.fg, lineWidth: 1.5) }
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(goalsNice(k) + (on ? ", workout done" : ""))
                }
            }
            GoalsSeparator()
            Toggle(isOn: Binding(get: { did }, set: { _ in toggle() })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Workout done").font(.body)
                    Text(day == t ? "Today's session" : "Session · " + goalsNice(day))
                        .font(.footnote).foregroundStyle(T.muted)
                }
            }
            .tint(T.good)
            VStack(alignment: .leading, spacing: 8) {
                Label11("Type")
                GoalsFlow(spacing: 6, lineSpacing: 6) {
                    ForEach(GoalsLists.workoutTypes, id: \.self) { w in
                        GoalsChip(title: w, on: store.str(day, "wtype") == w) { tapType(w) }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Label11("How long?")
                GoalsFlow(spacing: 6, lineSpacing: 6) {
                    ForEach(GoalsLists.woMins, id: \.m) { x in
                        GoalsChip(title: x.t, on: store.num(day, "woMin") == x.m) {
                            ui.tapped()
                            store.goalsSetWoMin(day, x.m)
                        }
                    }
                }
            }
        }
    }

    /// V2 `fDid`: on → off clears the type (and length); off → on toasts the week count.
    /// The hidden `train` routine block only follows when the edited day is today.
    private func toggle() {
        Haptic.tap()
        ui.tapped()
        let isToday = day == Dates.todayKey()
        if store.goalsDidWo(day) {
            store.setNum(day, "wo", 0)
            store.setValue(day, "wtype", nil)
            store.setValue(day, "woMin", nil)
            if isToday { store.goalsSetTrain(day, false) }
        } else {
            store.setNum(day, "wo", 1)
            if isToday { store.goalsSetTrain(day, true) }
            let n = store.weekKeys(day).filter { store.goalsDidWo($0) }.count
            ui.show("Workout logged. \(n) this week")
        }
    }

    /// Tapping toggles the type; picking one also marks the workout done.
    private func tapType(_ w: String) {
        ui.tapped()
        if store.str(day, "wtype") == w {
            store.setValue(day, "wtype", nil)
        } else {
            store.setStr(day, "wtype", w)
            if !store.goalsDidWo(day) { store.setNum(day, "wo", 1) }
        }
    }
}

// MARK: - Body weight

private struct GoalsWeightCard: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    let day: String
    let focusTick: Int

    var body: some View {
        let t = Dates.todayKey(), start = Dates.add(t, -60)
        let kg1 = store.goalsKg1, kg2 = store.goalsKg2
        let range = fmtNum(kg1) + "–" + fmtNum(kg2) + " kg"
        let pts = store.kgSeries().filter { $0.0 >= start && $0.0 <= t }.map { (x: Double(Dates.diff(start, $0.0)), kg: $0.1) }
        let stored = store.num(day, "kg").flatMap { $0 > 0 ? $0 : nil }
        let last = store.kgAt(Dates.add(day, -1))
        GoalsSection(title: "Body weight", trailing: "60 days", spacing: 14) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Morning weight").font(.body)
                    Text("After the bathroom" + (stored == nil && last != nil ? " · last " + fmtNum(last!) + " kg" : ""))
                        .font(.footnote).foregroundStyle(T.muted)
                }
                Spacer(minLength: 6)
                GoalsNumField(key: day, value: stored, placeholder: last.map { fmtNum($0) } ?? "kg", width: 92,
                              focusTick: focusTick) { k, v in
                    guard let v else { store.setValue(k, "kg", nil); ui.tapped(); return true }
                    guard v >= 30 && v <= 200 else { ui.show("Enter a weight between 30 and 200 kg"); return false }
                    store.setNum(k, "kg", r1(v))
                    ui.tapped()
                    return true
                }
                .accessibilityLabel("Morning weight in kg")
                Text("kg").font(.system(.subheadline, weight: .semibold)).foregroundStyle(T.muted)
            }
            GoalsSeparator()
            GoalsFlow(spacing: 14) {
                GoalsLegendItem(color: T.good, text: "Weight")
                GoalsLegendItem(color: T.good.opacity(0.3), text: "Goal " + range, square: true)
            }
            if pts.isEmpty {
                Text("Log your weight above. Your trend line toward \(range) starts here.")
                    .font(.subheadline).foregroundStyle(T.muted)
            } else {
                GoalsWeightChart(pts: pts, start: start, k0: store.goalsKg0, kg1: kg1, kg2: kg2,
                                 xLabels: [GoalsFmt.dayMon(start), GoalsFmt.dayMon(Dates.add(t, -30)), GoalsFmt.dayMon(t)])
            }
            Text("Weigh 2–3 times a week. The trend matters, not one day.")
                .font(.footnote).foregroundStyle(T.muted)
        }
    }
}

/// Weight, 60 days: goal band kg1–kg2, time-proportional x, last value labelled.
private struct GoalsWeightChart: View {
    let pts: [(x: Double, kg: Double)]
    /// Day 0 of the 60-day window (`x` counts days from it).
    let start: String
    let k0: Double
    let kg1: Double
    let kg2: Double
    let xLabels: [String]

    var body: some View {
        Canvas { ctx, size in
            let left: CGFloat = 30, right: CGFloat = 12, top: CGFloat = 20, bottom: CGFloat = 20
            let w = size.width - left - right, h = size.height - top - bottom
            let vals = pts.map(\.kg)
            let lo = floor(min(k0, vals.min() ?? k0) - 1)
            let hi = ceil(max(kg2, vals.max() ?? kg2) + 0.5)
            let span = max(1, hi - lo)
            let step = max(1, (span / 4).rounded())
            func y(_ v: Double) -> CGFloat { top + h - CGFloat((v - lo) / span) * h }
            func x(_ d: Double) -> CGFloat { left + CGFloat(d / 60) * w }

            let bandTop = y(max(kg1, kg2)), bandBottom = y(min(kg1, kg2))
            ctx.fill(Path(roundedRect: CGRect(x: left, y: bandTop, width: w, height: max(0, bandBottom - bandTop)), cornerRadius: 4),
                     with: .color(T.good.opacity(0.12)))
            var g = lo
            while g <= hi + 0.001 {
                ctx.goalsHLine(y(g), from: left, to: size.width - right)
                ctx.goalsText(fmtNum(g), at: CGPoint(x: left - 6, y: y(g)), anchor: .trailing)
                g += step
            }
            for (i, d) in [0.0, 30, 60].enumerated() where i < xLabels.count {
                ctx.goalsText(xLabels[i], at: CGPoint(x: x(d), y: size.height - 7),
                              anchor: i == 0 ? .leading : i == 2 ? .trailing : .center)
            }
            let cg = pts.map { CGPoint(x: x($0.x), y: y($0.kg)) }
            if cg.count > 1 {
                var line = Path()
                line.addLines(cg)
                ctx.stroke(line, with: .color(T.good), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            for (i, p) in cg.enumerated() { ctx.goalsDot(p, r: i == cg.count - 1 ? 4 : 2.5, color: T.good) }
            if let lp = cg.last, let lv = pts.last?.kg {
                let nearEnd = lp.x > left + w * 0.8
                ctx.goalsText(fmtNum(lv) + " kg", at: CGPoint(x: nearEnd ? lp.x + 4 : lp.x, y: lp.y - 8),
                              anchor: nearEnd ? .bottomTrailing : .bottom, size: 11, color: T.fg, bold: true)
            }
        }
        .frame(height: 180)
        .chartTips(owner: "kg", highlight: false, slots: { size in
            chartColumns(xs: pts.map { 30 + CGFloat($0.x / 60) * (size.width - 42) }, size: size)
        }) { i in
            let k = Dates.add(start, Int(pts[i].x))
            var lines = [goalsNice(k), fmtNum(pts[i].kg) + " kg"]
            if i > 0 {
                let d = r1(pts[i].kg - pts[i - 1].kg)
                lines.append((d > 0 ? "+" : d < 0 ? "−" : "±") + fmtNum(abs(d)) + " kg since " + GoalsFmt.dayMon(Dates.add(start, Int(pts[i - 1].x))))
            }
            return (lines, StatsDraw.editableDay(k))
        }
        .accessibilityLabel("Body weight, last 60 days")
    }
}

// MARK: - Calories & protein, 14 days

private struct GoalsFuelChartCard: View {
    @Environment(Store.self) private var store

    var body: some View {
        let t = Dates.todayKey()
        let kT = store.setting("kcal"), pT = store.setting("pro")
        let days = (0..<14).reversed().map { i -> GoalsFuelChart.Day in
            let k = Dates.add(t, -i), d = store.day(k)
            let logged = d.has("kcal") || d.has("pro")
            return GoalsFuelChart.Day(k: k, kc: kT > 0 ? d.n("kcal") / kT * 100 : 0, pr: pT > 0 ? d.n("pro") / pT * 100 : 0,
                                      ok: logged && store.fuelOk(d), kcal: d.n("kcal"), pro: d.n("pro"))
        }
        let empty = days.allSatisfy { $0.kc == 0 && $0.pr == 0 }
        GoalsSection(title: "Calories & protein", trailing: "14 days") {
            GoalsFlow(spacing: 14) {
                GoalsLegendItem(color: T.warn, text: "Calories vs target")
                GoalsLegendItem(color: T.grow, text: "Protein vs target")
                if !empty { GoalsLegendItem(color: T.good, text: "Both hit") }
            }
            if empty {
                Text("Log calories and protein to see which days you fed the muscle.")
                    .font(.subheadline).foregroundStyle(T.muted)
            } else {
                GoalsFuelChart(days: days)
            }
        }
    }
}

/// Paired % of target bars (0–125 %), dashed 100 % line, green dot on fuel days.
private struct GoalsFuelChart: View {
    struct Day { let k: String; let kc: Double; let pr: Double; let ok: Bool; var kcal = 0.0; var pro = 0.0 }
    let days: [Day]

    var body: some View {
        Canvas { ctx, size in
            let left: CGFloat = 34, right: CGFloat = 4, top: CGFloat = 14, bottom: CGFloat = 18
            let w = size.width - left - right, h = size.height - top - bottom
            func y(_ pct: Double) -> CGFloat { top + h - CGFloat(min(125, max(0, pct)) / 125) * h }
            ctx.goalsHLine(y(0), from: left, to: size.width - right, width: 1)
            ctx.goalsHLine(y(50), from: left, to: size.width - right)
            ctx.goalsHLine(y(100), from: left, to: size.width - right, color: T.fg.opacity(0.35), dash: [3, 3], width: 1)
            for g in [0.0, 50, 100] {
                ctx.goalsText("\(Int(g))%", at: CGPoint(x: left - 6, y: y(g)), anchor: .trailing)
            }
            let slot = w / CGFloat(max(1, days.count))
            let bw = min(8, slot * 0.3)
            for (i, d) in days.enumerated() {
                let cx = left + slot * (CGFloat(i) + 0.5)
                ctx.goalsBar(x: cx - bw - 0.75, width: bw, top: y(d.kc), base: y(0), color: T.warn, radius: 3)
                ctx.goalsBar(x: cx + 0.75, width: bw, top: y(d.pr), base: y(0), color: T.grow, radius: 3)
                if d.ok { ctx.goalsDot(CGPoint(x: cx, y: 5), r: 2.5, color: T.good) }
                if (days.count - 1 - i) % 2 == 0 {
                    let last = i == days.count - 1
                    ctx.goalsText(String(Int(d.k.suffix(2)) ?? 0), at: CGPoint(x: cx, y: size.height - 7),
                                  color: last ? T.fg : T.muted, bold: last)
                }
            }
        }
        .frame(height: 160)
        .chartTips(owner: "fuel", slots: { chartColumns(days.count, left: 34, right: 4, size: $0) }) { i in
            let d = days[i]
            var lines = [goalsNice(d.k)]
            if d.kcal == 0 && d.pro == 0 {
                lines.append("Not logged")
            } else {
                lines.append("Calories " + fmtInt(d.kcal) + " · \(Int(d.kc.rounded()))%")
                lines.append("Protein " + fmtInt(d.pro) + " g · \(Int(d.pr.rounded()))%")
                if d.ok { lines.append("Both targets hit") }
            }
            return (lines, StatsDraw.editableDay(d.k))
        }
        .accessibilityLabel("Calories and protein against target, last 14 days")
    }
}

// MARK: - Workouts per week

private struct GoalsWeeksCard: View {
    @Environment(Store.self) private var store

    var body: some View {
        let t = Dates.todayKey()
        let mon = store.weekKeys(t)[0]
        let counts = (0..<8).map { i in
            store.weekKeys(Dates.add(mon, -7 * (7 - i))).filter { $0 <= t && store.goalsDidWo($0) }.count
        }
        let wk = GoalsFmt.nz(store.setting("wk"), 4)
        VStack(alignment: .leading, spacing: 8) {
            GoalsSection(title: "Workouts per week", trailing: "8 weeks") {
                GoalsWeeksChart(counts: counts, target: wk, weeks: (0..<8).map { Dates.add(mon, -7 * (7 - $0)) })
            }
            GoalsFootnote(wk < 5 ? "Shaded band = your \(fmtNum(wk))–5 day target." : "Green line = your \(fmtNum(wk)) day target.")
                .padding(.horizontal, 4)
        }
    }
}

/// 8 Mon–Sun weeks, y 0–7, target band `wk`–5, count above each bar.
private struct GoalsWeeksChart: View {
    let counts: [Int]
    let target: Double
    /// Monday of each week, oldest first.
    var weeks: [String] = []

    var body: some View {
        Canvas { ctx, size in
            let left: CGFloat = 22, right: CGFloat = 4, top: CGFloat = 16, bottom: CGFloat = 18
            let w = size.width - left - right, h = size.height - top - bottom
            func y(_ v: Double) -> CGFloat { top + h - CGFloat(min(7, max(0, v)) / 7) * h }
            if target < 5 {
                ctx.fill(Path(CGRect(x: left, y: y(5), width: w, height: y(target) - y(5))), with: .color(T.good.opacity(0.1)))
            } else {
                ctx.goalsHLine(y(target), from: left, to: size.width - right, color: T.good.opacity(0.6), dash: [3, 3], width: 1)
            }
            for g in [0.0, 3, 5, 7] {
                ctx.goalsHLine(y(g), from: left, to: size.width - right, width: g == 0 ? 1 : 0.5)
                ctx.goalsText("\(Int(g))", at: CGPoint(x: left - 6, y: y(g)), anchor: .trailing)
            }
            let slot = w / CGFloat(max(1, counts.count))
            let bw = min(22, slot * 0.5)
            for (i, c) in counts.enumerated() {
                let cx = left + slot * (CGFloat(i) + 0.5)
                let now = i == counts.count - 1
                let color = Double(c) >= target ? T.good : now ? T.dim : T.warn
                ctx.goalsBar(x: cx - bw / 2, width: bw, top: y(Double(c)), base: y(0), color: color, radius: 5)
                ctx.goalsText("\(c)", at: CGPoint(x: cx, y: y(Double(c)) - 7), size: 11, color: T.fg, bold: true)
                ctx.goalsText(now ? "Now" : "W-\(counts.count - 1 - i)", at: CGPoint(x: cx, y: size.height - 7),
                              color: now ? T.fg : T.muted, bold: now)
            }
        }
        .frame(height: 160)
        .chartTips(owner: "wkw", slots: { chartColumns(counts.count, left: 22, right: 4, size: $0) }) { i in
            let c = counts[i], now = i == counts.count - 1
            let head = now ? "This week" : weeks.indices.contains(i) ? "Week of " + GoalsFmt.dayMon(weeks[i]) : "W-\(counts.count - 1 - i)"
            let hit = Double(c) >= target ? " · target hit" : ""
            return ([head, "\(c) workout\(c == 1 ? "" : "s") · target \(fmtNum(target))" + hit], nil)
        }
        .accessibilityLabel("Workouts per week, last 8 weeks")
    }
}

// MARK: - Coach summary (§4.17.4)

private struct GoalsCoachItem: Identifiable {
    let id: Int
    let color: Color
    let title: String
    let text: String
}

private struct GoalsFitCoachCard: View {
    @Environment(Store.self) private var store

    var body: some View {
        let list = items
        GoalsSection(title: "Coach", spacing: 0) {
            ForEach(list) { it in
                if it.id != list.first?.id { GoalsSeparator().padding(.leading, 18) }
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Circle().fill(it.color).frame(width: 8, height: 8)
                        .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(it.title).font(.system(.subheadline, weight: .semibold))
                        Text(it.text).font(.footnote).foregroundStyle(T.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 10)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var items: [GoalsCoachItem] {
        var out: [(Color, String, String)] = []
        let t = Dates.todayKey()
        let l7 = (0..<7).map { Dates.add(t, -$0) }
        let p = GoalsFmt.plural

        // 1. Training this week
        let wk = Int(GoalsFmt.nz(store.setting("wk"), 4))
        let wkN = store.weekKeys(t).filter { $0 <= t && store.goalsDidWo($0) }.count
        let needWk = max(0, wk - wkN)
        let daysLeft = 6 - (Dates.weekday(t) + 6) % 7 + (store.goalsDidWo(t) ? 0 : 1)
        if needWk == 0 {
            out.append((T.good, "Training on track",
                        "You hit \(wkN) \(p(wkN, "session", "sessions")) this week. A 5th is a bonus; rest days build muscle too."))
        } else if needWk > daysLeft {
            out.append((T.bad, "Week at risk",
                        "\(needWk) more \(p(needWk, "session", "sessions")) needed with \(daysLeft) \(p(daysLeft, "day", "days")) left. Do what you can and reset Monday."))
        } else {
            out.append((T.warn, "\(needWk) more \(p(needWk, "session", "sessions")) this week",
                        "Plan them now: \(daysLeft) \(p(daysLeft, "day", "days")) left. A simple 4-day split: Upper, Lower, rest, Upper, Lower."))
        }

        // 2. Calories
        let kT = store.setting("kcal")
        let kc = l7.compactMap { k -> Double? in let v = store.num(k, "kcal") ?? 0; return v > 0 ? v : nil }
        if kc.isEmpty {
            out.append((T.muted, "Log your food", "Calories and protein drive the gain. Log once after dinner if that is easier."))
        } else {
            let avg = (kc.reduce(0, +) / Double(kc.count)).rounded()
            if avg < kT * 0.9 {
                out.append((T.bad, "Eating short: \(fmtInt(avg)) kcal avg",
                            "That is \(fmtInt(kT - avg)) kcal under target. Add a shake (milk, banana, peanut butter, oats) to close most of the gap."))
            } else {
                out.append((T.good, "Calories on target: \(fmtInt(avg)) kcal avg", "Keep it consistent, including rest days."))
            }
        }

        // 3. Protein (only when logged)
        let pT = store.setting("pro")
        let pr = l7.compactMap { k -> Double? in let v = store.num(k, "pro") ?? 0; return v > 0 ? v : nil }
        if !pr.isEmpty {
            let avg = (pr.reduce(0, +) / Double(pr.count)).rounded()
            if avg < pT {
                out.append((T.warn, "Protein \(fmtInt(avg))g avg",
                            "Short by \(fmtInt(pT - avg))g a day. Eggs, paneer, curd, dal, chicken or a whey scoop at each meal gets you there."))
            } else {
                out.append((T.good, "Protein on target: \(fmtInt(avg))g avg",
                            "About \(String(format: "%.1f", avg / store.goalsKg0)) g per kg. Enough to build."))
            }
        }

        // 4. Gain rate
        let kg1 = store.goalsKg1
        if let r = store.goalsGainRate() {
            let rs = fmtNum(r, 2).replacingOccurrences(of: "-", with: "−")
            if r < 0.15 {
                out.append((T.warn, "Gaining slowly: \(rs) kg/week",
                            "Aim for 0.25–0.5 kg a week. If this holds 2 more weeks, add about 200 kcal a day."))
            } else if r > 0.6 {
                out.append((T.warn, "Gaining fast: \(rs) kg/week",
                            "Faster than about 0.5 kg a week adds more fat than muscle. Trim about 150 kcal a day."))
            } else {
                let cur = store.kgAt(t) ?? store.goalsKg0
                let weeks = max(1, Int(((kg1 - cur) / r).rounded()))
                out.append((T.good, "Good pace: \(rs) kg/week",
                            "At this rate you reach \(fmtNum(kg1)) kg in about \(weeks) \(p(weeks, "week", "weeks"))."))
            }
        } else {
            out.append((T.muted, "Pace unknown yet",
                        "Log weight 3+ times over 1–2 weeks and the coach estimates your weekly gain and time to \(fmtNum(kg1)) kg."))
        }

        // 5. Sleep (when logged)
        let sl = l7.compactMap { store.sleepHrs(store.data.days[$0]) }
        if !sl.isEmpty {
            let avg = r1(sl.reduce(0, +) / Double(sl.count))
            out.append(avg < 6.5
                       ? (T.warn, "Sleep \(fmtNum(avg))h avg", "Muscle grows while you sleep. Protect the 11 PM lights out.")
                       : (T.good, "Sleep \(fmtNum(avg))h avg", "Recovery is covered."))
        }

        // 6. Always
        out.append((T.accent, "The rule", "Add weight or reps every week on your main lifts. Track the trend, not single days."))
        return out.enumerated().map { GoalsCoachItem(id: $0.offset, color: $0.element.0, title: $0.element.1, text: $0.element.2) }
    }
}

// MARK: - "Workout & food" sheet (stands in for Play's attack sheet)

private struct GoalsWorkoutSheet: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    @Environment(\.dismiss) private var dismiss
    let day: String

    var body: some View {
        let part = SCORE_PARTS.first { $0.id == "wo" }!
        let res = store.part(part, store.day(day))
        let did = store.goalsDidWo(day)
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Workout").font(.system(.title2, weight: .bold))
                            Spacer()
                            Text(fmtNum(res.got) + " / " + fmtNum(part.pts) + " damage")
                                .font(.system(.subheadline, design: .rounded, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(T.muted)
                                .contentTransition(.numericText())
                        }
                        Bar(value: res.r, color: res.r >= 1 ? T.good : T.accent)
                    }
                    .padding(.vertical, 6)
                    Toggle("Workout done", isOn: Binding(get: { did }, set: { _ in
                        Haptic.tap()
                        ui.tapped()
                        store.goalsToggleWo(day)
                    }))
                    .tint(T.good)
                }
                .goalsFormRows()
                Section("How long?") {
                    GoalsFlow(spacing: 6, lineSpacing: 6) {
                        ForEach(GoalsLists.woMins, id: \.m) { x in
                            GoalsChip(title: x.t, on: store.num(day, "woMin") == x.m) {
                                ui.tapped()
                                store.goalsSetWoMin(day, x.m)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
                .goalsFormRows()
                Section {
                    StepperRow(title: "Calories", sub: "Target " + fmtInt(store.setting("kcal")) + " kcal",
                               day: day, field: "kcal", step: 100)
                    StepperRow(title: "Protein (g)", sub: "Target " + fmtInt(store.setting("pro")) + "g",
                               day: day, field: "pro", step: 10)
                } header: {
                    Text("Fuel")
                } footer: {
                    Text("Tracked in Fitness, no damage.")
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
