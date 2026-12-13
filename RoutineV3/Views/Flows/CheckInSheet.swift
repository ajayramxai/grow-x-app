import SwiftUI

// Close-the-day check-in (V2 §6.2, `ci` sheet): six steps, edits apply to the day it opened on.

private let CI_TITLES = ["Top 3 today", "Work", "Growth", "Screen time", "Body & sleep", "Day closed"]

struct FlowCheckInSheet: View {
    let dayKey: String
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    @State private var step = 0
    @State private var tomorrow = ["", "", ""]

    var body: some View {
        let past = dayKey != Dates.todayKey()
        FlowSheetChrome(scrollToken: step, onClose: close) {
            ScaffoldTitle(text: "Close the day")
        } content: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 4) {
                    ForEach(0..<CI_TITLES.count, id: \.self) { i in
                        Capsule().fill(i <= step ? T.accent : T.surface2).frame(height: 4)
                    }
                }
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: step)
                .accessibilityElement()
                .accessibilityLabel("Step \(step + 1) of \(CI_TITLES.count)")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Step \(step + 1) of \(CI_TITLES.count)" + (past ? " · " + Dates.nice(dayKey) : ""))
                        .font(.footnote).foregroundStyle(T.muted)
                    FlowTitle(CI_TITLES[step])
                }
            }
            stepBody
            FlowSplit {
                if step > 0 { FlowButton("Back") { go(step - 1) } }
                FlowButton(step == 5 ? "Done" : step == 4 ? "Finish" : "Next", .primary) { next() }
            }
            .padding(.top, 2)
        }
        .onAppear(perform: loadTomorrow)
    }

    // MARK: steps

    @ViewBuilder
    private var stepBody: some View {
        switch step {
        case 0: prioStep
        case 1:
            FlowNumRows(fields: [
                .init(k: "work", t: "Your work hours", step: 0.5, u: "h"),
                .init(k: "vMe", t: "Videos you edited", step: 1),
                .init(k: "vTeam", t: "Videos team edited", step: 1),
                .init(k: "earn", t: "Value created (\(store.currency))", step: 10, sub: "You + team"),
            ], day: dayKey)
        case 2:
            FlowNumRows(fields: [
                .init(k: "skill", t: "Skill learning", step: 0.5, u: "h"),
                .init(k: "brand", t: "Personal brand", step: 0.5, u: "h"),
                .init(k: "build", t: "Research & building", step: 0.5, u: "h"),
                .init(k: "read", t: "Pages read", step: 5),
                .init(k: "posts", t: "Posts published", step: 1),
                .init(k: "out", t: "Client outreach", step: 1),
            ], day: dayKey)
        case 3:
            FlowNumRows(fields: [.init(k: "scr", t: "Social media / TV", step: 0.5, u: "h", sub: "Check Settings → Screen Time")], day: dayKey)
        case 4: bodyStep
        default: summaryStep
        }
    }

    private var prioStep: some View {
        let p = store.day(dayKey).prio
        return Group {
            if p.contains(where: { !$0.t.isEmpty }) {
                let set = (0..<3).filter { !p[$0].t.isEmpty }
                FlowRowsCard {
                    ForEach(set, id: \.self) { i in
                        if i != set.first { FlowDivider().padding(.leading, 36) }
                        FlowToggleTile(on: p[i].done, action: {
                            ui.tapped()
                            store.flowSetPrio(dayKey, i, done: !p[i].done)
                        }) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("P\(i + 1)").font(T.number(15, .bold))
                                    .foregroundStyle(i == 0 ? T.accent : i == 1 ? T.fg : T.muted)
                                Text(p[i].t).font(.body)
                                    .foregroundStyle(p[i].done ? T.muted : T.fg)
                                    .strikethrough(p[i].done, color: T.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            } else {
                Text("No priorities were set today. You can set tomorrow's at the end of this check-in.")
                    .font(.subheadline).foregroundStyle(T.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24).padding(.horizontal, 16)
                    .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
            }
        }
    }

    private var bodyStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            FlowWorkoutBlock(day: dayKey)
            FlowNumRows(fields: [.init(k: "kcal", t: "Calories", step: 100), .init(k: "pro", t: "Protein (g)", step: 10)], day: dayKey)
            VStack(alignment: .leading, spacing: 8) {
                FlowRowsCard {
                    FlowTimeField(title: "Slept at (last night)", day: dayKey, field: "sleep", fallback: "22:30")
                    FlowDivider()
                    FlowTimeField(title: "Woke up", day: dayKey, field: "wake", fallback: "06:00")
                }
                if let sl = store.sleepHrs(store.data.days[dayKey]) {
                    FlowNote("\(flowNum(sl)) h of sleep").padding(.horizontal, 4)
                }
            }
        }
    }

    private var summaryStep: some View {
        let sc = store.score(dayKey), s = sc ?? 0
        let won = sc != nil && Double(s) >= store.keep
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                RankChip(rank: sc.map(rankOf), size: 64)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(s)").font(T.number(44, .bold)).monospacedDigit()
                            .foregroundStyle(won ? T.good : T.bad)
                        Text("points").font(.subheadline).foregroundStyle(T.muted)
                    }
                    Text(tierName(s)).font(.system(.title3, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text("\(MONS[store.monIdx(dayKey)].name)" + (won ? " down" : " survived"))
                        .font(.footnote).foregroundStyle(T.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
            .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))

            FlowNote(won ? "Streak kept: \(store.streaks().cur) days." : "Below \(flowNum(store.keep))% today. Tomorrow is a reset.")
                .padding(.horizontal, 4)

            FlowBreakdown(dayKey: dayKey)
                .padding(16)
                .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))

            VStack(alignment: .leading, spacing: 8) {
                Text("Tomorrow's Top 3").font(.headline).padding(.horizontal, 4)
                FlowRowsCard {
                    ForEach(0..<3, id: \.self) { i in
                        if i > 0 { FlowDivider() }
                        FlowPrioField(i: i, placeholder: ["Most important task", "Second", "Third"][i], text: $tomorrow[i]) {
                            commitTomorrow(i)
                        }
                    }
                }
            }
        }
    }

    // MARK: actions

    private func go(_ s: Int) {
        flowEndEditing()
        // Let the focused stepper commit its typed value before its row disappears.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            step = s
            if s == 5 { loadTomorrow() }
        }
    }

    private func next() {
        if step < CI_TITLES.count - 1 { go(step + 1); return }
        flowEndEditing()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            Flows.shared.closeSheet()
            ui.show("Day closed. Lights out by 11:00")
        }
    }

    private func close() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { Flows.shared.closeSheet() }
    }

    private func loadTomorrow() {
        tomorrow = store.flowPrio(Dates.add(dayKey, 1)).map { $0["t"]?.string ?? "" }
    }

    /// Saved to the next day on change (V2 `data-ct`).
    private func commitTomorrow(_ i: Int) {
        let tm = Dates.add(dayKey, 1)
        let v = tomorrow[i].trimmingCharacters(in: .whitespacesAndNewlines)
        let cur = store.flowPrio(tm)[i]["t"]?.string ?? ""
        guard v != cur else { return }
        ui.tapped()
        store.flowSetPrio(tm, i, text: v)
    }
}
