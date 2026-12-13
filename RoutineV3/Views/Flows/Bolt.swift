import SwiftUI

// Coach Bolt (V2 §5.1–5.2): the rule-based message, mood face, Do / Don't tips and one action,
// shown in a coach sheet (`Flows.openBolt()`) and, until Play drops it, the floating button.
// No AI chat (§5.4 needs a host API the native app lacks).

/// Result of V2 `coachState()`.
struct FlowBoltState {
    enum Action { case log, close, p1 }
    var mood: BoltMood = .neutral
    var msg = ""
    var act: Action = .log
    var dos: [String] = []
    var donts: [String] = []

    var actionTitle: String {
        switch act {
        case .p1: "Go to P1"
        case .close: "Close the day"
        case .log: "Log progress"
        }
    }
}

enum FlowBolt {
    /// V2 `coachState`, verbatim rules. Reads today (not the viewed day) and the clock.
    static func state(_ store: Store, now: Date = Date()) -> FlowBoltState {
        let t = Dates.todayKey(now), d = store.day(t)
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        let h = Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
        let late = h >= 22.5 || h < Double(Dates.dayStartHour)
        let sc = Double(store.score(t) ?? 0), keep = store.keep
        let g = store.game()
        let p = d.prio
        let p1: (t: String, done: Bool)? = p[0].t.isEmpty ? nil : p[0]
        let anyP = p.contains { !$0.t.isEmpty }
        // Biggest open reward among the non-penalty parts except Top 3 (stable on ties).
        var best: (t: String, left: Double)?
        for c in SCORE_PARTS where c.id != "prio" && !c.pen {
            let left: Double = (store.part(c, d).left * 10).rounded() / 10
            if left > 0 && (best == nil || left > best!.left) { best = (c.title, left) }
        }
        let scr: Double? = d.has("scr") ? d.n("scr") : nil
        // The day's own limit (Start the day can lower it), the same one the score penalty uses (§10.4).
        let lim = store.screenLimit(d), sl = store.sleepHrs(store.data.days[t])
        let woFull = store.setting("woMin") == 0 ? 45 : store.setting("woMin")
        let p1t = p1.map { "\"" + ($0.t.count > 42 ? String($0.t.prefix(40)) + "…" : $0.t) + "\"" } ?? ""
        let bestTxt = best.map { "\($0.t) for +\(flowNum($0.left)) XP" } ?? ""
        let wasted = { (hrs: Double) in store.money(hrs * store.setting("rate")) }

        var s = FlowBoltState()
        if store.isRest(t) {
            s.mood = .happy; s.msg = "Rest day. Your streak is protected. Recharge properly and set tomorrow's Top 3 tonight."; s.act = .close
        } else if late {
            s.mood = .stern; s.msg = "It's past lights out. Close the day and sleep. Tomorrow's score starts with tonight's sleep."; s.act = .close
        } else if !anyP {
            s.msg = "What is the one thing that makes today a win? Write it as P1 before you open anything else."; s.act = .p1
        } else if let p1, !p1.done, h >= 12 {
            s.mood = .stern; s.msg = "P1 is still open: \(p1t). Nothing else counts until it is done."; s.act = .p1
        } else if let scr, scr > lim {
            s.mood = .stern; s.msg = "\(flowNum(scr))h on screens today. That is \(wasted(scr)) of your time. Phone goes in another room for the next block."
        } else if h >= 18 && sc < keep {
            s.mood = .stern
            s.msg = "Streak at risk. You need \(flowNum(keep - sc)) more points today." + (best != nil ? " Fastest win: \(bestTxt)." : "")
            s.act = h >= 20.5 ? .close : .log
        } else if sc >= 80 {
            s.mood = .happy; s.msg = "Hyper productive day. This is the standard now. Log it and protect your sleep."; s.act = .close
        } else if sc >= keep {
            s.mood = .happy
            s.msg = "Streak safe" + (g.streak.cur > 0 ? " at \(g.streak.cur) days" : "") + ". Everything from here is bonus XP." + (best != nil ? " \(bestTxt)." : "")
        } else if h < 10 {
            s.msg = "Morning. Workout first, then deep work. The phone stays away until P1 is done."
            s.act = p1 != nil && !p1!.done ? .p1 : .log
        } else {
            s.msg = best != nil ? "Next best move: \(bestTxt)." : "Good pace. Keep stacking."
        }

        var dos: [String] = [], donts: [String] = []
        if let p1, !p1.done { dos.append("Finish P1 \(p1t). It is worth 12.5 XP on its own.") }
        if let best { dos.append("\(best.t) is your biggest open reward: +\(flowNum(best.left)) XP.") }
        // V2 said "A 30-minute workout still earns the full 10 XP", untrue once minutes are logged (§10.10).
        if !(d.n("wo") >= 1) && h < 20.5 && !late { dos.append("A \(flowNum(woFull))-minute workout earns the full 10 XP.") }
        if scr == nil && h >= 19 { dos.append("Log your screen time from Settings. It unlocks 5 XP.") }
        if let b = g.boss, !b.defeated, b.left > 0 {
            let need = Int(ceil(Double(b.hp - b.net) / Double(b.left)))
            dos.append("Score \(need) today to stay on track against \(b.name).")
        }
        if late { dos.insert("Set tomorrow's Top 3 in Close the day, then sleep.", at: 0) }
        else if h >= 20.5 { dos.append("Set tomorrow's Top 3 in Close the day, then lights out by 11:00.") }
        if dos.isEmpty { dos.append("Keep going. Every logged hour is XP.") }

        if h < 12, let p1, !p1.done { donts.append("Open Instagram before P1 is done.") }
        if let scr, scr > lim {
            donts.append("Scroll again today. You are \(flowNum(((scr - lim) * 10).rounded() / 10))h over, and it heals the boss.")
        } else if let scr, lim - scr <= 0.5 {
            donts.append("Pick up the phone \"for one minute\". You have \(max(0, Int(((lim - scr) * 60).rounded()))) minutes of screen time left.")
        }
        if d.n("build") > d.n("work") && d.n("work") < store.setting("work") / 2 { donts.append("Hide in building tools. Client work pays first.") }
        if let sl, sl < 6.5 { donts.append("Cut sleep again. You logged \(flowNum(sl))h last night.") }
        if h >= 21 || late { donts.append("Start a new task now. Close the day instead.") }
        donts.append("Check ten things. Do the three.")

        s.dos = dos
        s.donts = donts
        return s
    }
}

// MARK: - Coach sheet

/// Coach Bolt as a sheet (opened with `Flows.shared.openBolt()`, e.g. from Today's toolbar):
/// Bolt's mood and message, every Do and Don't tip for right now, and his one action.
struct FlowCoachSheet: View {
    @Environment(Store.self) private var store
    @Environment(Nav.self) private var nav
    private let flows = Flows.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { tl in
            let s = FlowBolt.state(store, now: tl.date)
            FlowSheetChrome(detents: [.medium, .large], onClose: { flows.closeSheet() }) {
                ScaffoldTitle(text: "Coach")
            } content: {
                HStack(alignment: .top, spacing: 14) {
                    BoltArt(mood: s.mood)
                        .frame(width: 52, height: 58)
                        .bob(3, 3.2)
                        .accessibilityLabel("Coach Bolt, " + moodName(s.mood))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Coach Bolt").font(.footnote).foregroundStyle(T.muted)
                        Text(s.msg)
                            .font(.system(.title3, weight: .semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 2)

                tips("Do", symbol: "checkmark.circle.fill", color: T.good, s.dos)
                tips("Don't", symbol: "xmark.circle.fill", color: T.bad, s.donts)

                FlowButton(s.actionTitle, .primary) {
                    switch s.act {
                    case .p1:
                        nav.tab = .play
                        flows.goToP1()
                    case .close, .log:
                        flows.openCheckIn(dayKey: Dates.todayKey())
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    private func moodName(_ m: BoltMood) -> String { m == .happy ? "happy" : m == .stern ? "stern" : "calm" }

    private func tips(_ title: String, symbol: String, color: Color, _ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).padding(.horizontal, 4)
            FlowRowsCard {
                ForEach(Array(items.enumerated()), id: \.offset) { i, t in
                    if i > 0 { FlowDivider().padding(.leading, 32) }
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: symbol)
                            .font(.system(size: 17))
                            .foregroundStyle(color)
                            .accessibilityHidden(true)
                        Text(t).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(title + ": " + t)
                }
            }
        }
    }
}

// MARK: - Floating button (legacy)

/// Coach Bolt floating button + popover (§5). Being replaced by a toolbar button that calls
/// `Flows.shared.openBolt()`; kept so Play compiles until then. Place it as a bottom-trailing
/// overlay on Play, only when viewing today. It lifts itself above the running timer bars.
struct BoltFab: View {
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let flows = Flows.shared
    @State private var open = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { tl in
            let s = FlowBolt.state(store, now: tl.date)
            VStack(alignment: .trailing, spacing: 10) {
                if open {
                    popover(s)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.96, anchor: .bottomTrailing).combined(with: .opacity).combined(with: .offset(y: 10)))
                }
                fab(s)
            }
            .padding(.leading, 16)
            .padding(.bottom, CGFloat(flows.activeBars) * 66)
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: open)
        }
    }

    private func fab(_ s: FlowBoltState) -> some View {
        Button { Haptic.tap(); open.toggle() } label: {
            ZStack(alignment: .topTrailing) {
                Circle()
                    .fill(T.surface2)
                    .overlay(BoltArt(mood: s.mood).frame(width: 34, height: 38).bob(3, 3.2))
                    .frame(width: 56, height: 56)
                if !open && s.mood != .neutral {
                    Circle().fill(s.mood == .stern ? T.bad : T.good)
                        .frame(width: 10, height: 10)
                        .padding(2)
                        .background(T.bg, in: Circle())
                        .offset(x: -2, y: 2)
                }
            }
            .shadow(color: .black.opacity(0.4), radius: 12, y: 6)
        }
        .buttonStyle(FlowPress())
        .accessibilityLabel("Coach Bolt")
        .accessibilityHint(open ? "Closes the coach" : "Opens the coach")
    }

    private func popover(_ s: FlowBoltState) -> some View {
        HStack(alignment: .top, spacing: 12) {
            BoltArt(mood: s.mood)
                .frame(width: 56, height: 63)
                .bob(3, 3.2)
                .contentShape(Rectangle())
                .onTapGesture { Haptic.tap(); flows.coachTip += 1 }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Next tip")
            VStack(alignment: .leading, spacing: 10) {
                Text("Coach Bolt · tap him for another tip").font(.footnote).foregroundStyle(T.muted)
                Text(s.msg).font(.system(.subheadline, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 6) {
                    tipRow("Do", T.good, s.dos[flows.coachTip % s.dos.count])
                    tipRow("Don't", T.bad, s.donts[flows.coachTip % s.donts.count])
                }
                FlowButton(s.actionTitle, .primary, small: true) {
                    open = false
                    switch s.act {
                    case .p1: flows.requestP1()
                    case .close, .log: flows.openCheckIn(dayKey: Dates.todayKey())
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .frame(maxWidth: 360)
        .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
        .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
        .contentShape(Rectangle())
        .onTapGesture { open = false }          // any other tap inside the card closes it
    }

    private func tipRow(_ tag: String, _ color: Color, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(tag).font(.system(.footnote, weight: .semibold)).foregroundStyle(color)
                .frame(width: 44, alignment: .leading)
            Text(text).font(.footnote).fixedSize(horizontal: false, vertical: true)
        }
    }
}
