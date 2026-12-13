import SwiftUI

// Weekly review (V2 §6.6, `rvsheet`).

/// V2 WFOCUS (§9.5).
let FLOW_WFOCUS = ["Screen time under my limit every day", "Finish P1 before noon", "4 workouts this week",
                   "10 outreach messages a day", "Post every day", "Lights out by 11:00", "6 hours of deep work a day"]

extension Store {
    /// V2 `reviewWeek`: Sunday reviews this week, Monday–Saturday the week before.
    func flowReviewMonday() -> String {
        let t = Dates.todayKey(), mon = weekKeys(t)[0]
        return Dates.weekday(t) == 0 ? mon : Dates.add(mon, -7)
    }
}

struct FlowReviewSheet: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    @State private var mon = ""
    @State private var pick = ""
    @State private var custom = ""

    var body: some View {
        FlowSheetChrome(onClose: { Flows.shared.closeSheet() }) {
            ScaffoldTitle(text: "Weekly review")
        } content: {
            if !mon.isEmpty { content }
        }
        .onAppear(perform: load)
    }

    @ViewBuilder
    private var content: some View {
        let t = Dates.todayKey()
        let ks = store.weekKeys(mon).filter { $0 <= t }
        let prev = store.weekKeys(Dates.add(mon, -7))
        let A = store.flowTotals(ks.first ?? mon, ks.last ?? mon)
        let P = store.flowTotals(prev[0], prev[6])
        let ws = store.weekStat(mon, t)
        let scored = ks.compactMap { k in store.score(k).map { (k, $0) } }
        // Stable picks: the earliest day wins a tie, like V2's stable sort.
        let best = scored.reduce(nil as (String, Int)?) { b, x in b == nil || x.1 > b!.1 ? x : b }
        let worst = scored.reduce(nil as (String, Int)?) { w, x in w == nil || x.1 < w!.1 ? x : w }

        FlowTitle("Week of " + Dates.nice(mon))

        banner(A, days: ks.count, ws: ws)

        if best != nil {
            HStack(spacing: 8) {
                if let best { dayTile("Best day", best) }
                if let worst, worst.0 != best?.0 { dayTile("Worst day", worst) }
            }
        }

        FlowGroup(title: "vs last week") {
            VStack(spacing: 0) {
                vsRow("Work", A.work, P.work) { flowNum(r1($0)) + "h" }
                vsRow("Value created", A.value, P.value) { store.money($0) }
                vsRow("Received", A.recv, P.recv) { flowUSD($0) }
                vsRow("Outreach", A.out, P.out) { flowNum($0) }
                vsRow("Posts", A.posts, P.posts) { flowNum($0) }
                vsRow("Workouts", Double(A.woDays), Double(P.woDays)) { flowNum($0) }
                vsRow("Screen time", A.scr, P.scr, inverted: true) { flowNum(r1($0)) + "h" }
                vsRow("Avg sleep", A.sleep ?? 0, P.sleep ?? 0) { $0 != 0 ? flowNum(r1($0)) + "h" : "–" }
            }
        }

        FlowGroup(title: "Pace needed for your 6-month goals") {
            VStack(spacing: 6) {
                ForEach(pace(t), id: \.0) { row in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(row.0).fontWeight(.semibold)
                        Spacer(minLength: 6)
                        Text(row.1).foregroundStyle(T.muted).multilineTextAlignment(.trailing)
                    }
                    .font(.subheadline)
                    .padding(.vertical, 2)
                }
            }
        }

        FlowGroup(title: "One focus for next week") {
            FlowWrap(spacing: 8) {
                ForEach(FLOW_WFOCUS, id: \.self) { f in
                    FlowChip(title: f, on: f == pick) { pick = f; custom = "" }
                }
            }
            TextField("", text: $custom, prompt: Text("Or write your own").foregroundStyle(T.dim))
                .font(.body)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(T.surface2, in: RoundedRectangle(cornerRadius: T.radiusSmall, style: .continuous))
                .submitLabel(.done)
                .padding(.top, 4)
                .onChange(of: custom) { _, v in
                    if v.count > 60 { custom = String(v.prefix(60)); return }
                    let trimmed = v.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty || !FLOW_WFOCUS.contains(pick) { pick = trimmed }
                }
        }

        FlowButton(pick.isEmpty ? "Pick one focus for next week" : "Lock in: " + (pick.count > 28 ? String(pick.prefix(26)) + "…" : pick), .primary, action: save)
    }

    // MARK: pieces

    private func banner(_ A: FlowTotals, days: Int, ws: WeekBoss) -> some View {
        let rk = A.avg.map(rankOf)
        return HStack(alignment: .center, spacing: 16) {
            RankChip(rank: rk, size: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(A.wins >= 4 ? "Strong week" : A.wins >= 2 ? "Mixed week" : "Tough week")
                    .font(.footnote).foregroundStyle(T.muted)
                Text("\(A.wins)/\(days) productive · avg \(A.avg.map { "\($0)" } ?? "–")")
                    .font(T.number(22, .bold)).monospacedDigit()
                    .lineLimit(2).minimumScaleFactor(0.7)
                Text("Weekly boss \(ws.name): " + (ws.defeated ? "defeated, +\(BOSS_XP) XP" : "survived (\(max(0, ws.hp - ws.net)) HP left)"))
                    .font(.footnote).foregroundStyle(ws.defeated ? T.good : T.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
    }

    private func dayTile(_ label: String, _ x: (String, Int)) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.footnote).foregroundStyle(T.muted)
            Text(Dates.nice(x.0)).font(.system(.subheadline, weight: .semibold))
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(x.1)").font(T.number(22, .bold)).monospacedDigit()
                Text(TierStyle.of(score: x.1).short).font(.footnote).foregroundStyle(T.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
    }

    /// `label | value | ▲/▼ N%` ("new" when last week was 0, "same" when equal).
    private func vsRow(_ label: String, _ a: Double, _ b: Double, inverted: Bool = false,
                       _ f: (Double) -> String) -> some View {
        let ch: Int? = b != 0 ? Int(((a - b) / abs(b) * 100).rounded()) : nil
        let good: Bool? = ch == nil || ch == 0 ? nil : inverted ? ch! < 0 : ch! > 0
        let txt = ch == nil ? "new" : ch == 0 ? "same" : (ch! > 0 ? "▲ " : "▼ ") + "\(abs(ch!))%"
        return VStack(spacing: 0) {
            if label != "Work" { FlowDivider() }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label).font(.subheadline)
                Spacer(minLength: 4)
                Text(f(a)).font(T.number(17)).monospacedDigit()
                Text(txt).font(.system(.caption, weight: .semibold).monospacedDigit())
                    .foregroundStyle(good == nil ? T.muted : good! ? T.good : T.bad)
                    .frame(width: 60, alignment: .trailing)
            }
            .padding(.vertical, 10)
        }
    }

    /// "Pace needed for your 6-month goals" rows.
    private func pace(_ t: String) -> [(String, String)] {
        let set = store.setting
        let end = store.settingStr("gEnd").isEmpty ? "2027-04-30" : store.settingStr("gEnd")
        let wl = max(1, Double(Dates.diff(t, end)) / 7)
        let fol = store.folTotal(t) ?? 0, gf = set("gFol") == 0 ? 100000 : set("gFol")
        let kg = store.kgAt(t), gk = set("gKg") == 0 ? 75 : set("gKg")
        let gm = set("gMoney") == 0 ? 10000 : set("gMoney")
        let mr = store.recvOf(store.rangeKeys(store.monthStart(t), t))
        let date = Dates.parse(t)
        let dim = Dates.cal.range(of: .day, in: .month, for: date)?.count ?? 30
        let dayOfMonth = Dates.cal.component(.day, from: date)
        let wkLeftM = max(1, Double(dim - dayOfMonth + 1) / 7)
        return [
            ("$" + kfmt(gm) + "/mo", mr >= gm ? "Hit this month"
                : flowUSD((gm - mr) / wkLeftM) + " a week to land " + flowUSD(gm) + " in " + Dates.monthShort(t)),
            (kfmt(gf) + " followers", "+" + kfmt(max(0, gf - fol) / wl) + " a week"),
            (flowNum(gk) + " kg", kg == nil ? "Log your weight" : "+" + flowNum(r1(max(0, gk - kg!) / wl)) + " kg a week"),
        ]
    }

    // MARK: actions

    private func load() {
        mon = store.flowReviewMonday()
        pick = store.str(Dates.add(mon, 7), "wfocus") ?? ""
        custom = FLOW_WFOCUS.contains(pick) ? "" : pick
    }

    /// "Lock in": next Monday gets `wfocus`, the review Monday gets `reviewed`.
    private func save() {
        flowEndEditing()
        let p = pick.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.isEmpty else { ui.show("Pick one focus first"); return }
        ui.tapped()
        store.setStr(Dates.add(mon, 7), "wfocus", p)
        store.setFlag(mon, "reviewed", true)
        Flows.shared.closeSheet()
        ui.flowWin("Next week locked: " + p)
    }
}
