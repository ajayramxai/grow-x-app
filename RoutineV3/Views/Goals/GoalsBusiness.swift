import SwiftUI

// Goals → Business (V2 §2.3.1, §4.15): month nav, money banner, production steppers for the
// shared log day, the "Add money in or out" form, the month ledger and the 6-month chart.

// MARK: - Month money model

/// One month of business money. Historical months (before Nov 2026) come from `HIST`/`MONEY`.
struct GoalsBizMonth {
    let ym: String
    let hist: Bool
    let recv: Double          // USD
    let exp: Double           // INR
    let profit: Double        // USD
    let value: Double         // value created ($)
    let vMe: Double
    let vTeam: Double
    let sources: [(name: String, amount: Double)]
}

extension Store {
    var goalsFx: Double { GoalsFmt.nz(setting("fx"), 88) }

    func goalsBizMonth(_ ym: String) -> GoalsBizMonth {
        let fx = goalsFx
        if isHist(ym), let h = histAgg(ym) {
            return GoalsBizMonth(ym: ym, hist: true, recv: h.recv, exp: h.exp, profit: h.profit(fx: fx, ym: ym),
                                 value: h.earn, vMe: h.vMe, vTeam: h.vTeam, sources: [])
        }
        let keys = goalsMonthKeys(ym)
        let recv = recvOf(keys), exp = expOf(keys)
        var bySource: [String: Double] = [:]
        for k in keys {
            for e in value(k, "pay")?.array ?? [] {
                let c = e["c"]?.string ?? ""
                bySource[c.isEmpty ? "Other income" : c, default: 0] += e["a"]?.double ?? 0
            }
        }
        let sources = bySource.filter { $0.value > 0 }
            .map { (name: $0.key, amount: $0.value) }
            .sorted { $0.amount > $1.amount }
        return GoalsBizMonth(ym: ym, hist: false, recv: recv, exp: exp, profit: recv - exp / fx,
                             value: goalsSum(keys, "earn"), vMe: goalsSum(keys, "vMe"), vTeam: goalsSum(keys, "vTeam"),
                             sources: sources)
    }
}


// MARK: - View

/// Business: month switcher, money summary, production for the shared log day, "Add money",
/// the month ledger and the last 6 months. Lives inside GoalsView's scroll view.
struct GoalsBusinessView: View {
    @Environment(Store.self) private var store

    var body: some View {
        let gs = GoalsState.shared
        let m = store.goalsBizMonth(gs.bizYm)
        VStack(alignment: .leading, spacing: 24) {
            VStack(spacing: 10) {
                GoalsMonthNav(ym: Bindable(gs).bizYm)
                GoalsBizBanner(m: m)
            }
            GoalsProductionCard(day: Bindable(gs).logKey)
            GoalsAddMoneyCard { gs.bizYm = $0 }
            GoalsLedgerCard(m: m)
            GoalsSixMonthCard(viewed: gs.bizYm)
        }
    }
}

/// "‹ December 2026 ›". Next stops at the current month, Prev at the first `HIST` month.
private struct GoalsMonthNav: View {
    @Binding var ym: String
    var body: some View {
        let cur = String(Dates.todayKey().prefix(7))
        HStack {
            GoalsNavButton(symbol: "chevron.left", enabled: ym > GoalsLists.firstYm, label: "Previous month") {
                ym = GoalsFmt.ymAdd(ym, -1)
            }
            Spacer()
            Text(Dates.monthLong(ym)).font(.headline)
                .contentTransition(.numericText())
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: ym)
            Spacer()
            GoalsNavButton(symbol: "chevron.right", enabled: ym < cur, label: "Next month") {
                ym = min(cur, GoalsFmt.ymAdd(ym, 1))
            }
        }
        .padding(.horizontal, -6)
    }
}

// MARK: - Banner (§4.15.4)

private struct GoalsBizBanner: View {
    @Environment(Store.self) private var store
    let m: GoalsBizMonth

    var body: some View {
        let gm = GoalsFmt.nz(store.setting("gMoney"), GoalsFmt.nz(store.setting("month"), 10000))
        let r = m.recv
        let p = r / gm
        GoalsBanner(icon: "dollarsign.circle.fill", color: T.good, p: p, big: gpct(p), small: "of $" + kfmt(gm),
                    kicker: "Money received",
                    title: GoalsFmt.usd(r), titleSmall: "/ $" + kfmt(gm),
                    level: store.goalsHero("wealth"), note: note(r, gm), stats: stats) {
            if !m.sources.isEmpty { sourcesBlock }
        }
    }

    private func note(_ r: Double, _ gm: Double) -> String {
        let cur = String(Dates.todayKey().prefix(7))
        if r >= gm { return "Goal month. Lock it in again next month." }
        if m.ym < cur {
            return GoalsFmt.usd(gm - r) + " short of $" + kfmt(gm) + " that month"
                + (m.hist ? " · monthly totals from Notion" : "") + "."
        }
        return GoalsFmt.usd(gm - r) + " more to hit $" + kfmt(gm) + " this month."
    }

    private var stats: [GoalsBannerStat] {
        [
            GoalsBannerStat(label: "Value created", value: store.money(m.value)),
            GoalsBannerStat(label: "Net profit", value: GoalsFmt.signedUSD(m.profit), sub: "Costs " + GoalsFmt.inr(m.exp)),
            GoalsBannerStat(label: "Videos", value: fmtNum(m.vMe + m.vTeam),
                            sub: "You \(fmtNum(m.vMe)) · team \(fmtNum(m.vTeam))"),
        ]
    }

    /// "Where the money came from": segmented bar by income source, largest first, plus a legend.
    private var sourcesBlock: some View {
        let total = max(1, m.sources.reduce(0) { $0 + $1.amount })
        let colors = GoalsLists.sourceColors
        return VStack(alignment: .leading, spacing: 8) {
            Label11("Where the money came from")
            GeometryReader { g in
                let gaps = CGFloat(max(0, m.sources.count - 1)) * 2
                HStack(spacing: 2) {
                    ForEach(Array(m.sources.indices), id: \.self) { i in
                        Rectangle()
                            .fill(colors[i % colors.count])
                            .frame(width: max(2, (g.size.width - gaps) * CGFloat(m.sources[i].amount / total)))
                    }
                }
            }
            .frame(height: 8)
            .clipShape(Capsule())
            GoalsFlow(spacing: 12, lineSpacing: 6) {
                ForEach(Array(m.sources.indices), id: \.self) { i in
                    HStack(spacing: 5) {
                        Circle().fill(colors[i % colors.count]).frame(width: 7, height: 7)
                        Text(m.sources[i].name).font(.caption).foregroundStyle(T.muted)
                        Text(GoalsFmt.usd(m.sources[i].amount)).font(.system(.caption, weight: .semibold)).monospacedDigit()
                    }
                }
            }
        }
        .padding(.top, 12)
        .overlay(alignment: .top) { GoalsSeparator() }
    }
}

// MARK: - Production (shared log day)

private struct GoalsProductionCard: View {
    @Environment(Store.self) private var store
    @Binding var day: String

    var body: some View {
        GoalsSection(title: "Production", spacing: 0) {
            GoalsDayNav(dayKey: $day, sub: "Production")
                .padding(.bottom, 6)
            GoalsSeparator()
            StepperRow(title: "Videos you edited", day: day, field: "vMe", step: 1)
            GoalsSeparator()
            StepperRow(title: "Videos team edited", day: day, field: "vTeam", step: 1)
            GoalsSeparator()
            StepperRow(title: "Your work hours", sub: "Target \(fmtNum(store.setting("work")))h",
                       day: day, field: "work", step: 0.5)
            GoalsSeparator()
            StepperRow(title: "Value created ($)", sub: "Today's finished work, you + team",
                       day: day, field: "earn", step: 10)
        }
    }
}

// MARK: - Add money in or out

private struct GoalsAddMoneyCard: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    /// Called with the entry's month so the view can jump there.
    let onAdded: (String) -> Void

    @State private var isPay = true
    @State private var date = Dates.parse(Dates.todayKey())
    @State private var amount = ""
    @State private var note = ""
    @State private var source = GoalsLists.incomeSources[0]
    @State private var category = GoalsLists.expenseCats[0]
    @FocusState private var focus: Field?
    private enum Field { case amount, note }

    var body: some View {
        let today = Dates.parse(Dates.todayKey())
        let first = min(Dates.parse(START_DAY), today)
        GoalsSection(title: "Add money", spacing: 12) {
            Picker("Kind", selection: $isPay) {
                Text("Payment ($)").tag(true)
                Text("Expense (₹)").tag(false)
            }
            .pickerStyle(.segmented)
            .onChange(of: isPay) { _, _ in switchKind() }

            VStack(spacing: 0) {
                GoalsFormRow(label: "Date") {
                    DatePicker("Date", selection: $date, in: first...today, displayedComponents: .date)
                        .labelsHidden()
                        .datePickerStyle(.compact)
                        .tint(T.accent)
                }
                GoalsSeparator()
                GoalsFormRow(label: "Amount") {
                    TextField(isPay ? "$0" : "₹0", text: $amount)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .font(.system(.body, design: .rounded, weight: .semibold).monospacedDigit())
                        .focused($focus, equals: .amount)
                }
                .contentShape(Rectangle())
                .onTapGesture { focus = .amount }
                GoalsSeparator()
                GoalsFormRow(label: isPay ? "Client" : "Note") {
                    TextField(isPay ? "Client name" : "Editor, tool…", text: $note)
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .focused($focus, equals: .note)
                        .onChange(of: note) { _, v in if v.count > 60 { note = String(v.prefix(60)) } }
                }
                .contentShape(Rectangle())
                .onTapGesture { focus = .note }
                if isPay && focus == .note {
                    let sugg = suggestions
                    if !sugg.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(sugg, id: \.self) { s in
                                    GoalsChip(title: s, on: false) { note = s; focus = nil }
                                }
                            }
                        }
                        .padding(.bottom, 8)
                    }
                }
                GoalsSeparator()
                GoalsFormRow(label: isPay ? "Source" : "Category") { picker }
            }

            Button(isPay ? "Add payment" : "Add expense") { add() }
                .buttonStyle(PrimaryButtonStyle())
        }
    }

    private var picker: some View {
        let options = isPay ? GoalsLists.incomeSources : GoalsLists.expenseCats
        let selected = isPay ? source : category
        return Menu {
            ForEach(options, id: \.self) { o in
                Button {
                    if isPay { source = o } else { category = o }
                } label: {
                    if o == selected { Label(o, systemImage: "checkmark") } else { Text(o) }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(selected).font(.body).foregroundStyle(T.muted).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(T.dim)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
    }

    /// Past client names (newest first) that match what is typed.
    private var suggestions: [String] {
        let q = note.trimmingCharacters(in: .whitespaces).lowercased()
        var seen = Set<String>(), out: [String] = []
        for k in store.loggedKeys.reversed() {
            for e in (store.value(k, "pay")?.array ?? []).reversed() {
                guard let w = e["w"]?.string?.trimmingCharacters(in: .whitespaces), !w.isEmpty else { continue }
                let lw = w.lowercased()
                guard !seen.contains(lw), lw != q, q.isEmpty || lw.contains(q) else { continue }
                seen.insert(lw)
                out.append(w)
                if out.count == 6 { return out }
            }
        }
        return out
    }

    private func switchKind() {
        Haptic.tap()
        if focus == .note { focus = nil }
    }

    private func add() {
        Haptic.tap()
        ui.tapped()
        let a = Double(amount.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) ?? 0
        guard a > 0 else {
            ui.show("Enter an amount first")
            focus = .amount
            return
        }
        let k = Dates.key(date)
        guard k <= Dates.todayKey() else {
            ui.show("Pick today or an earlier date")
            return
        }
        let field = isPay ? "pay" : "exp"
        var arr = store.value(k, field)?.array ?? []
        arr.append(.object([
            "id": .string(GoalsFmt.newId()),
            "a": .number(a),
            "w": .string(note.trimmingCharacters(in: .whitespaces)),
            "c": .string(isPay ? source : category),
        ]))
        store.setValue(k, field, .array(arr))
        ui.show(isPay ? "Payment added: " + GoalsFmt.usd(a) : "Expense added: " + GoalsFmt.inr(a))
        amount = ""
        note = ""
        focus = nil
        onAdded(String(k.prefix(7)))
    }
}

// MARK: - Ledger

private struct GoalsLedgerEntry: Identifiable {
    let id: String
    let day: String
    let field: String     // "pay" | "exp"
    let index: Int
    let eid: String?
    let a: Double
    let w: String
    let c: String
    var isPay: Bool { field == "pay" }
    var category: String { c.isEmpty ? (isPay ? "Other income" : "Other") : c }
    var title: String { !w.trimmingCharacters(in: .whitespaces).isEmpty ? w : (isPay ? "Payment" : category) }
    var amountText: String { isPay ? "+" + GoalsFmt.usd(a) : "−" + GoalsFmt.inr(a) }
}

/// Month ledger. Tap or touch and hold an entry to delete it (asks first).
private struct GoalsLedgerCard: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    let m: GoalsBizMonth
    /// Entry waiting for the delete confirmation.
    @State private var pending: GoalsLedgerEntry?
    @State private var showAll = false

    private static let collapsed = 6

    var body: some View {
        let rows = m.hist ? [] : entries
        let shown = showAll ? rows : Array(rows.prefix(Self.collapsed))
        VStack(alignment: .leading, spacing: 8) {
            GoalsSection(title: "Ledger",
                         trailing: m.hist ? "Monthly totals" : rows.count == 1 ? "1 entry" : "\(rows.count) entries",
                         spacing: 0) {
                if m.hist {
                    Text("\(Dates.monthLong(m.ym)) comes from your Notion monthly totals: \(GoalsFmt.usd(m.recv)) received, \(GoalsFmt.inr(m.exp)) business costs, \(GoalsFmt.signedUSD(m.profit)) net. Single payments are logged from November 2026.")
                        .font(.subheadline).foregroundStyle(T.muted)
                        .fixedSize(horizontal: false, vertical: true)
                } else if rows.isEmpty {
                    Text("No payments or expenses in \(Dates.monthLong(m.ym)) yet.")
                        .font(.subheadline).foregroundStyle(T.muted)
                } else {
                    ForEach(shown) { e in
                        if e.id != shown.first?.id { GoalsSeparator() }
                        row(e)
                    }
                    if rows.count > Self.collapsed {
                        GoalsSeparator()
                        Button {
                            Haptic.tap()
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { showAll.toggle() }
                        } label: {
                            Text(showAll ? "Show less" : "Show all \(rows.count)")
                                .font(.system(.subheadline, weight: .semibold))
                                .foregroundStyle(T.accent)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if !m.hist && !rows.isEmpty {
                GoalsFootnote("Tap an entry to delete it.").padding(.horizontal, 4)
            }
        }
        .onChange(of: m.ym) { _, _ in pending = nil; showAll = false }
        .confirmationDialog("Delete this entry?",
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible, presenting: pending) { e in
            Button("Delete " + e.amountText, role: .destructive) { delete(e) }
            Button("Cancel", role: .cancel) {}
        } message: { e in
            Text(e.title + " · " + goalsNice(e.day) + " · " + e.category)
        }
    }

    /// Newest date first; inside a day, newest entry first (ids start with the creation time).
    private var entries: [GoalsLedgerEntry] {
        var out: [GoalsLedgerEntry] = []
        for k in store.goalsMonthKeys(m.ym).reversed() {
            var dayRows: [GoalsLedgerEntry] = []
            for f in ["pay", "exp"] {
                for (i, e) in (store.value(k, f)?.array ?? []).enumerated() {
                    let eid = e["id"]?.string
                    dayRows.append(GoalsLedgerEntry(id: "\(k)|\(f)|\(i)|\(eid ?? "")", day: k, field: f, index: i, eid: eid,
                                                    a: e["a"]?.double ?? 0, w: e["w"]?.string ?? "", c: e["c"]?.string ?? ""))
                }
            }
            dayRows.sort { ($0.eid ?? "") > ($1.eid ?? "") }
            out += dayRows
        }
        return out
    }

    private func row(_ e: GoalsLedgerEntry) -> some View {
        Button { ask(e) } label: {
            HStack(spacing: 12) {
                Image(systemName: e.isPay ? "arrow.down.left" : "arrow.up.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(e.isPay ? T.good : T.muted)
                    .frame(width: 30, height: 30)
                    .background(T.surface2, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.title).font(.system(.subheadline, weight: .semibold)).foregroundStyle(T.fg).lineLimit(1)
                    Text(goalsNice(e.day) + " · " + e.category).font(.footnote).foregroundStyle(T.muted).lineLimit(1)
                }
                Spacer(minLength: 6)
                Text(e.amountText)
                    .font(.system(.body, design: .rounded, weight: .semibold).monospacedDigit())
                    .foregroundStyle(e.isPay ? T.good : T.fg)
            }
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) { ask(e) } label: { Label("Delete entry", systemImage: "trash") }
        }
        .accessibilityHint("Asks to delete this entry")
    }

    private func ask(_ e: GoalsLedgerEntry) {
        Haptic.tap()
        ui.tapped()
        pending = e
    }

    private func delete(_ e: GoalsLedgerEntry) {
        Haptic.tap()
        ui.tapped()
        pending = nil
        var arr = store.value(e.day, e.field)?.array ?? []
        if let id = e.eid, let i = arr.firstIndex(where: { $0["id"]?.string == id }) {
            arr.remove(at: i)
        } else if e.index < arr.count {
            arr.remove(at: e.index)
        } else {
            return
        }
        store.setValue(e.day, e.field, arr.isEmpty ? nil : .array(arr))
        ui.show("Entry deleted")
    }
}

// MARK: - Last 6 months (§4.15.3)

private struct GoalsSixMonthCard: View {
    @Environment(Store.self) private var store
    let viewed: String

    var body: some View {
        let cur = String(Dates.todayKey().prefix(7))
        let fx = store.goalsFx
        let cols = (0..<6).map { i -> GoalsSixMonthChart.Col in
            let m = store.goalsBizMonth(GoalsFmt.ymAdd(cur, i - 5))
            return m.hist
                ? .init(ym: m.ym, recv: m.recv, exp: m.recv - m.profit, profit: m.profit)
                : .init(ym: m.ym, recv: m.recv, exp: m.exp / fx, profit: m.recv - m.exp / fx)
        }
        let empty = cols.allSatisfy { $0.recv == 0 && $0.exp == 0 && $0.profit == 0 }
        VStack(alignment: .leading, spacing: 8) {
            GoalsSection(title: "Last 6 months") {
                GoalsFlow(spacing: 14) {
                    GoalsLegendItem(color: T.good, text: "Received")
                    GoalsLegendItem(color: T.bad, text: "Expenses")
                    GoalsLegendItem(color: T.accent, text: "Net profit")
                }
                if empty {
                    Text("Add payments and expenses to see profit month by month.")
                        .font(.subheadline).foregroundStyle(T.muted)
                } else {
                    GoalsSixMonthChart(cols: cols, viewed: viewed)
                }
            }
            GoalsFootnote("Expenses converted at ₹\(fmtNum(fx)) per $1. Change it in Targets.")
                .padding(.horizontal, 4)
        }
    }
}

/// Paired bars (received, expenses in USD) with a net-profit line; negatives sit on the axis.
private struct GoalsSixMonthChart: View {
    struct Col { let ym: String; let recv: Double; let exp: Double; let profit: Double }
    let cols: [Col]
    let viewed: String

    var body: some View {
        Canvas { ctx, size in
            let left: CGFloat = 40, right: CGFloat = 4, top: CGFloat = 8, bottom: CGFloat = 20
            let w = size.width - left - right, h = size.height - top - bottom
            let mx = max(100, cols.map { max($0.recv, $0.exp, $0.profit) }.max() ?? 0)
            let step = GoalsFmt.niceStep(mx)
            let yMax = ceil(mx / step) * step
            func y(_ v: Double) -> CGFloat { top + h - CGFloat(max(0, v) / yMax) * h }

            var g = 0.0
            while g <= yMax + step * 0.01 {
                ctx.goalsHLine(y(g), from: left, to: size.width - right, width: g == 0 ? 1 : 0.5)
                ctx.goalsText(GoalsFmt.usdK(g), at: CGPoint(x: left - 6, y: y(g)), anchor: .trailing)
                g += step
            }
            let slot = w / CGFloat(max(1, cols.count))
            let bw = min(16, slot * 0.28)
            var pts: [CGPoint] = []
            for (i, c) in cols.enumerated() {
                let cx = left + slot * (CGFloat(i) + 0.5)
                ctx.goalsBar(x: cx - bw - 1.5, width: bw, top: y(c.recv), base: y(0), color: T.good, radius: 4)
                ctx.goalsBar(x: cx + 1.5, width: bw, top: y(c.exp), base: y(0), color: T.bad, radius: 4)
                pts.append(CGPoint(x: cx, y: y(c.profit)))
                let on = c.ym == viewed
                ctx.goalsText(Dates.monthShort(c.ym), at: CGPoint(x: cx, y: size.height - 7),
                              color: on ? T.fg : T.muted, bold: on)
            }
            var line = Path()
            line.addLines(pts)
            ctx.stroke(line, with: .color(T.accent), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            for p in pts { ctx.goalsDot(p, r: 3, color: T.accent) }
        }
        .frame(height: 180)
        .chartTips(owner: "biz6", slots: { chartColumns(cols.count, left: 40, right: 4, size: $0) }) { i in
            let c = cols[i]
            return ([Dates.monthLong(c.ym), "Received " + GoalsFmt.usd(c.recv), "Expenses " + GoalsFmt.usd(c.exp),
                     "Net profit " + GoalsFmt.signedUSD(c.profit)], nil)
        }
        .accessibilityLabel("Received, expenses and net profit for the last 6 months")
    }
}
