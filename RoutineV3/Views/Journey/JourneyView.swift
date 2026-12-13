import SwiftUI

/// Journey tab (V2 §2.2): large title, month chips, the month summary tiles, the month's numbers,
/// then the day path. Tapping a day (or the edit button) opens JourneyDaySheet through
/// `nav.journeyDay`.
struct JourneyView: View {
    @Environment(Store.self) private var store
    @Environment(Nav.self) private var nav
    @State private var month = JourneyView.sessionMonth

    /// The picked month survives tab switches for the app session, like V2's `jYm`.
    private static var sessionMonth = ""

    var body: some View {
        let t = Dates.todayKey()
        let cur = String(t.prefix(7))
        let months = store.journeyMonths(today: t)
        let ym = months.contains(month) ? month : cur
        let m = store.journeyMonth(ym, today: t)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 12) {
                        JourneyMonthChips(months: months, selected: ym, current: cur) { pick($0) }
                        JourneySummary(cells: summary(m, isCurrent: ym == cur))
                    }

                    ConsistencyCard()

                    if m.days.isEmpty {
                        Text("Nothing logged this month yet.")
                            .font(.subheadline).foregroundStyle(T.muted)
                            .frame(maxWidth: .infinity).padding(.vertical, 24)
                    } else {
                        JourneyMonthNumbers(month: m)
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeader(title: "Days") {
                                Text("Tap a day to edit").font(.subheadline).foregroundStyle(T.muted)
                            }
                            JourneyLegend()
                                .padding(.horizontal, 4)
                            JourneyPath(nodes: nodes(m, today: t)) { open($0) }
                                .padding(.top, 8)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 32)
                .frame(maxWidth: 592)
                .frame(maxWidth: .infinity)
            }
            .background(T.bg.ignoresSafeArea())
            .navigationTitle("Journey")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { open(t) } label: {
                        Label("Edit a day", systemImage: "square.and.pencil")
                    }
                    .tint(T.accent)
                }
            }
        }
        .onChange(of: month) { _, v in JourneyView.sessionMonth = v }
        // "Replay in Play" from a day sheet opened here: switch tabs even if the sheet itself
        // cannot reach Nav (see JourneyDaySheet.replayInPlay).
        .onReceive(NotificationCenter.default.publisher(for: .journeyReplayInPlay)) { _ in nav.tab = .play }
    }

    private func pick(_ ym: String) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { month = ym }
    }

    private func open(_ k: String) {
        Haptic.tap()
        nav.journeyDay = k
    }

    /// The six summary cells (V2 #jSum). The first three are the headline tiles.
    private func summary(_ m: JourneyMonth, isCurrent: Bool) -> [(String, String)] {
        let pl = m.played.count
        let last: (String, String) = isCurrent
            ? ("Level now", "\(store.game().level)")
            : ("Avg score", m.avg.map(String.init) ?? "–")
        return [
            ("Days played", "\(pl)"),
            ("Productive days", "\(m.productive)"),
            ("Best day", m.best.map { "\($0) / 100" } ?? "–"),
            ("Productive rate", pl > 0 ? "\(Int((Double(m.productive) / Double(pl) * 100).rounded()))%" : "–"),
            ("Best streak", m.bestStreak == 1 ? "1 day" : "\(m.bestStreak) days"),
            last,
        ]
    }

    private func nodes(_ m: JourneyMonth, today t: String) -> [JourneyNodeInfo] {
        m.days.map { k in
            let sunday = Dates.weekday(k) == 0
            return JourneyNodeInfo(
                key: k, score: store.score(k), rest: store.isRest(k), kept: store.kept(k), isToday: k == t,
                bossDefeated: sunday ? store.weekStat(store.weekKeys(k)[0], t).defeated : nil)
        }
    }
}

// MARK: - Month chips

private struct JourneyMonthChips: View {
    let months: [String]
    let selected: String
    let current: String
    let pick: (String) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(months, id: \.self) { ym in
                        JourneyChip(title: JourneyYM.chipLabel(ym, current: current), on: ym == selected,
                                    accessibility: Dates.monthLong(ym)) { pick(ym) }
                            .id(ym)
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.horizontal, -16)
            .onAppear { proxy.scrollTo(selected, anchor: .center) }
        }
    }
}

// MARK: - Summary tiles

/// Three headline tiles (big rounded figures) over three smaller ones, in one card.
private struct JourneySummary: View {
    let cells: [(String, String)]

    var body: some View {
        let top = Array(cells.prefix(3)), rest = Array(cells.dropFirst(3))
        Card(padding: 16) {
            row(top, big: true)
            if !rest.isEmpty {
                Rectangle().fill(T.line).frame(height: 0.5)
                row(rest, big: false)
            }
        }
    }

    private func row(_ cs: [(String, String)], big: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(Array(cs.enumerated()), id: \.offset) { _, c in
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.0)
                        .font(.caption).foregroundStyle(T.muted)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Text(c.1)
                        .font(T.number(big ? 28 : 20, big ? .bold : .semibold)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.55)
                        .contentTransition(.numericText())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - Month numbers

private struct JourneyMonthNumbers: View {
    @Environment(Store.self) private var store
    let month: JourneyMonth

    var body: some View {
        let m = month
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: Dates.monthLong(m.ym)) {
                Text("\(m.productive) of \(m.played.count) productive")
                    .font(.subheadline).foregroundStyle(T.muted).monospacedDigit()
            }
            Card(padding: 16) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .topLeading), count: 4),
                          alignment: .leading, spacing: 14) {
                    stat("Value", store.money(m.earn))
                    stat("Received", usd(m.recv))
                    stat("Profit", (m.profit < 0 ? "−" : "") + usd(abs(m.profit)))
                    stat("Work", fmtNum(r1(m.work)) + "h")
                    stat("Videos", fmtNum(m.vids))
                    stat("Workouts", "\(m.woDays)")
                    stat("Screens", fmtNum(r1(m.scr)) + "h")
                }
            }
        }
    }

    private func usd(_ v: Double) -> String { "$" + fmtInt(v.rounded()) }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(T.muted).lineLimit(1)
            Text(value)
                .font(.system(.callout, design: .rounded, weight: .semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Legend

/// Mini nodes, so the legend reads exactly like the path.
private struct JourneyLegend: View {
    var body: some View {
        JourneyFlowLayout(hSpacing: 14, vSpacing: 8) {
            ForEach(TierStyle.all, id: \.rank) { t in
                HStack(spacing: 6) {
                    TierDot(tier: t, size: 18)
                    Text(t.range.isEmpty ? t.name : "\(t.name) \(t.range)").font(.caption).foregroundStyle(T.muted)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
