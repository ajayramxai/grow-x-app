import SwiftUI

// Start the day (V2 §6.5), Urge to scroll (§6.4) and the scroll timer (§6.3).

// MARK: - Start the day (V2 `sdsheet`)

struct FlowStartSheet: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    @State private var texts = ["", "", ""]
    @State private var limit = 1.5
    @State private var focusP1 = 0

    private static let limits: [(Double, String)] = [(0.5, "30 min"), (1, "1 hr"), (1.5, "1.5 hr"), (2, "2 hr")]
    private static let placeholders = ["The one thing that makes today a win", "Second", "Third"]

    var body: some View {
        let plan = battlePlan()
        FlowSheetChrome(onClose: { Flows.shared.closeSheet() }) {
            ScaffoldTitle(text: "Start the day")
        } content: {
            FlowTitle("Today's Top 3")
            FlowRowsCard {
                ForEach(0..<3, id: \.self) { i in
                    if i > 0 { FlowDivider() }
                    FlowPrioField(i: i, placeholder: Self.placeholders[i], text: $texts[i], focusTrigger: i == 0 ? focusP1 : 0)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Screen limit today").font(.headline).padding(.horizontal, 4)
                // A limit set elsewhere (not one of the four) shows no segment selected, like V2's chips.
                Picker("Screen limit today", selection: $limit) {
                    ForEach(Self.limits, id: \.0) { l in Text(l.1).tag(l.0) }
                }
                .pickerStyle(.segmented)
                .sensoryFeedback(.selection, trigger: limit)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Battle plan").font(.headline).padding(.horizontal, 4)
                FlowRowsCard {
                    ForEach(Array(plan.steps.enumerated()), id: \.offset) { i, s in
                        if i > 0 { FlowDivider() }
                        HStack {
                            Text(s.0)
                            Spacer(minLength: 8)
                            Text("+" + flowNum(s.1)).foregroundStyle(T.muted).monospacedDigit()
                        }
                        .font(.subheadline)
                        .frame(minHeight: 44)
                    }
                    FlowDivider()
                    HStack {
                        Text("Productive day at \(flowNum(store.keep))")
                        Spacer(minLength: 8)
                        Text(flowNum(plan.sum)).foregroundStyle(T.accent).monospacedDigit()
                    }
                    .font(.system(.subheadline, weight: .semibold))
                    .frame(minHeight: 44)
                }
            }

            FlowButton("Lock it in", .primary, action: lock)
        }
        .onAppear(perform: load)
    }

    private func load() {
        let t = Dates.todayKey()
        texts = store.flowPrio(t).map { $0["t"]?.string ?? "" }
        limit = store.screenLimit(store.day(t))
    }

    /// V2 `battlePlan`: the cheapest parts in order until the win line is reached.
    private func battlePlan() -> (steps: [(String, Double)], sum: Double) {
        let set = store.setting
        let vids = set("vids") == 0 ? 4 : set("vids"), woMin = set("woMin") == 0 ? 45 : set("woMin")
        let P: [String: (String, Double)] = [
            "prio1": ("Finish P1", 12.5),
            "work": ("Work \(flowNum(set("work")))h or \(flowNum(vids)) videos", 25),
            "wo": ("Workout \(flowNum(woMin)) min", 10),
            "earn": ("Value " + store.money(set("earn")), 15),
            "out": ("Outreach \(flowNum(set("out")))", 10),
            "brand": ("Brand \(flowNum(set("brand")))h", 10),
            "grow": ("Learn, build, read", 5),
        ]
        var sum = 0.0, steps: [(String, Double)] = []
        for k in ["prio1", "work", "earn", "wo", "out", "brand", "grow"] {
            if sum >= store.keep { break }
            steps.append(P[k]!)
            sum += P[k]!.1
        }
        return (steps, sum)
    }

    /// "Lock it in": saves the three texts, needs P1, sets the day's screen limit and start time.
    private func lock() {
        flowEndEditing()
        let t = Dates.todayKey()
        let v = texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let cur = store.flowPrio(t).map { $0["t"]?.string ?? "" }
        for i in 0..<3 where v[i] != cur[i] { store.flowSetPrio(t, i, text: v[i]) }
        ui.tapped()
        guard !v[0].isEmpty else {
            ui.show("Write P1 first. It is the one thing that makes today a win")
            focusP1 += 1
            return
        }
        store.setNum(t, "scrLim", limit)
        store.setStr(t, "started", flowHHMM(Date()))
        Flows.shared.closeSheet()
        ui.flowWin("Battle plan locked. Go win the morning")
    }
}

// MARK: - Urge to scroll (V2 `ursheet`)

struct FlowUrgeSheet: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    private let flows = Flows.shared

    var body: some View {
        let t = Dates.todayKey(), d = store.day(t)
        let scr = d.n("scr"), lim = store.screenLimit(d), rate = store.setting("rate")
        let urges = Int(d.n("urges"))
        // Biggest open score part (Top 3 included), first in SCORE order on a tie.
        let open = SCORE_PARTS.filter { !$0.pen }
            .map { (part: $0, left: store.part($0, d).left) }
            .filter { $0.left > 0.05 }
            .reduce(nil as (part: ScorePart, left: Double)?) { best, x in best == nil || x.left > best!.left ? x : best }

        FlowSheetChrome(fitted: true, onClose: { flows.closeSheet() }) {
            ScaffoldTitle(text: "Urge to scroll")
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                FlowTitle("Pause. Is this worth it?")
                (Text("30 minutes of scrolling costs you ")
                 + Text(store.money(rate / 2)).fontWeight(.semibold).foregroundStyle(T.bad)
                 + Text(".")
                 + Text(scr > 0 ? " Today: \(flowNum(r1(scr)))h logged of \(flowNum(lim))h, worth \(store.money(scr * rate))." : ""))
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                Group {
                    if let open {
                        Text("Do this instead: ")
                        + Text(open.part.title).fontWeight(.semibold).foregroundStyle(T.fg)
                        + Text(" for +\(flowNum((open.left * 10).rounded() / 10)) damage.")
                    } else {
                        Text("Every quest is cleared. Rest for real, away from the feed.")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(T.muted)
                .fixedSize(horizontal: false, vertical: true)
                if urges > 0 { FlowNote("Urges resisted today: \(urges)") }
            }

            VStack(spacing: 8) {
                FlowButton("Start a 25-min focus instead", .primary) {
                    flows.resistUrge()
                    flows.setupDur = 25
                    flows.openFocus(dayKey: t)
                }
                FlowButton("I'll resist (+2 XP)") {
                    let n = flows.resistUrge()
                    flows.closeSheet()
                    ui.show(n <= 5 ? "Urge beaten. +2 XP" : "Urge beaten. XP cap reached today, the habit still counts")
                }
                FlowButton("Scroll anyway (I'll time it)", .ghost) { flows.startScroll() }
            }
        }
    }
}

// MARK: - Scroll timer bar (above the tabs)

struct FlowScrollBar: View {
    @Environment(Store.self) private var store
    private let flows = Flows.shared

    var body: some View {
        if flows.scroll != nil {
            let ms = flows.scrollElapsed(at: flows.now)
            FlowMiniPlayer(
                title: "Scrolling",
                subtitle: "Costing " + store.money(ms / 3_600_000 * store.setting("rate")),
                time: flowPad(Int(ms / 60000)) + ":" + flowPad(Int(ms.truncatingRemainder(dividingBy: 60000) / 1000)),
                onTap: { flows.openScrollDone() }
            ) {
                Image(systemName: "iphone.gen3")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(T.bad)
                    .frame(width: 36, height: 36)
                    .background(T.surface3, in: Circle())
            } control: {
                Button { Haptic.tap(); flows.openScrollDone() } label: {
                    Text("Done").font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(T.fg)
                        .padding(.horizontal, 14).frame(height: 32)
                        .background(T.surface3, in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(FlowPress())
                .padding(.trailing, 6)
                .accessibilityLabel("Done scrolling")
            }
            .accessibilityElement(children: .contain)
        }
    }
}

// MARK: - Scroll timer confirm (V2 `scsheet`)

struct FlowScrollDoneSheet: View {
    @Environment(Store.self) private var store

    var body: some View {
        @Bindable var flows = Flows.shared
        let v = max(0, flows.scrollMin), m = flows.scrollCounted
        FlowSheetChrome(fitted: true, onClose: { flows.closeSheet() }) {
            ScaffoldTitle(text: "Scroll timer")
        } content: {
            VStack(alignment: .leading, spacing: 6) {
                FlowTitle("How long did you scroll?")
                FlowNote("Timer counted \(m) min" + (m >= 240 ? " (capped at 4 hours)" : "") + ". Forgot to stop it? Change it to the real time.")
            }
            FlowMinuteStepper(minutes: $flows.scrollMin, step: 5)
            FlowBigChips(options: [5, 15, 30, 45, 60].map { ($0, "\($0) min") }, selected: v) { flows.scrollMin = $0 }
            FlowNote("Adds \(flowNum(r1(Double(v) / 60)))h to screen time · costs " + store.money(Double(v) / 60 * store.setting("rate")), center: true)
            VStack(spacing: 8) {
                FlowButton("Save to screen time", .primary) { flowEndEditing(); flows.saveScroll(v) }
                FlowButton("Discard", .destructive) { flowEndEditing(); flows.discardScroll() }
            }
        }
        .interactiveDismissDisabled()
    }
}
