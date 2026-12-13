import SwiftUI

// MARK: - Top 3 priorities helpers

extension Store {
    /// Writes one priority slot (0–2). Clearing the text also clears done.
    func setPrio(_ day: String, _ i: Int, text: String? = nil, done: Bool? = nil) {
        var arr = data.days[day]?["prio"]?.array ?? []
        while arr.count < 3 { arr.append(.object([:])) }
        var o = arr[i].object ?? [:]
        if let text {
            let t = String(text.prefix(80))
            o["t"] = .string(t)
            if t.isEmpty { o["done"] = .bool(false) }
        }
        if let done { o["done"] = .bool(done) }
        arr[i] = .object(o)
        setValue(day, "prio", .array(arr))
    }
}

// MARK: - Top 3

/// Top 3 as Reminders-style rows, with a Today / Plan tomorrow switch.
struct Top3Card: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    let dayKey: String
    var p1Tick = 0
    @State private var tomorrow = false

    var body: some View {
        let k = tomorrow ? Dates.add(dayKey, 1) : dayKey
        let pr = store.day(k).prio
        let set = pr.filter { !$0.t.isEmpty }.count, done = pr.filter { !$0.t.isEmpty && $0.done }.count
        let isToday = dayKey == Dates.todayKey()
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: tomorrow ? (isToday ? "Top 3 tomorrow" : "Top 3 next day") : "Top 3") {
                Text("\(done) of \(set == 0 ? 3 : set) done")
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(set > 0 && done == set ? T.good : T.muted)
                    .contentTransition(.numericText())
            }
            Picker("Day", selection: $tomorrow) {
                Text(isToday ? "Today" : "This day").tag(false)
                Text(isToday ? "Plan tomorrow" : "Next day").tag(true)
            }
            .pickerStyle(.segmented)
            .sensoryFeedback(.selection, trigger: tomorrow)
            VStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { i in
                    PrioRow(dayKey: k, index: i, showToast: !tomorrow, focusTick: i == 0 ? p1Tick : 0)
                    if i < 2 { Divider().overlay(T.line).padding(.leading, 44) }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 2)
            .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
            Text(message(pr, tomorrow: tomorrow, k: k))
                .font(.footnote).foregroundStyle(T.muted)
                .padding(.horizontal, 4)
        }
        .onChange(of: dayKey) { _, _ in tomorrow = false }
        .onChange(of: p1Tick) { _, _ in tomorrow = false }
    }

    private func message(_ pr: [(t: String, done: Bool)], tomorrow: Bool, k: String) -> String {
        if tomorrow { return "Set these tonight. Tomorrow starts with zero decisions." }
        let set = pr.filter { !$0.t.isEmpty }
        if set.isEmpty { return "Write your 3 before opening anything else. P1 is worth half." }
        if set.allSatisfy(\.done) { return "All priorities done. The day is already a win." }
        if !pr[0].t.isEmpty && !pr[0].done { return "P1 first. Nothing else until it is done." }
        return "Priority score \(store.prioScore(store.day(k)) ?? 0)%. Keep going."
    }
}

/// One priority: round tick, text field, and a small P1/P2/P3 tag.
struct PrioRow: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    let dayKey: String
    let index: Int
    var showToast = true
    /// Bumped to request keyboard focus on this row when it is empty (Bolt's "Go to P1").
    var focusTick = 0
    var placeholders = ["Most important: e.g. deliver client edits", "e.g. record 2 reels", "e.g. 10 outreach DMs"]
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let p = store.day(dayKey).prio[index]
        HStack(spacing: 12) {
            Button {
                guard !p.t.isEmpty else { return }
                ui.tapped()
                let nd = !p.done
                if nd { Haptic.success() } else { Haptic.tap() }
                store.setPrio(dayKey, index, done: nd)
                if nd && showToast { ui.show(index == 0 ? "P1 done. Biggest win of the day." : "P\(index + 1) done.") }
            } label: {
                Image(systemName: p.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24, weight: .regular))
                    .foregroundStyle(p.done ? T.good : T.dim)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 32, height: 44)
                    .contentShape(Rectangle())
                    .opacity(p.t.isEmpty ? 0.4 : 1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(p.done ? "P\(index + 1) done" : "Mark P\(index + 1) done")
            TextField(text: $text, prompt: Text(placeholders[index]).foregroundStyle(T.dim)) { Text("P\(index + 1)") }
                .font(.body)
                .strikethrough(p.done, color: T.muted)
                .foregroundStyle(p.done ? T.muted : T.fg)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit(commit)
                .onChange(of: focused) { _, f in if !f { commit() } }
                .padding(.vertical, 12)
            Text("P\(index + 1)")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(index == 0 ? T.accent : T.dim)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 48)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: p.done)
        .onAppear { text = p.t }
        .onChange(of: focusTick) { _, _ in if text.isEmpty { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { focused = true } } }
        .onChange(of: dayKey) { _, _ in text = store.day(dayKey).prio[index].t }
        .onChange(of: store.rev) { _, _ in if !focused { text = store.day(dayKey).prio[index].t } }
    }

    private func commit() {
        let cur = store.day(dayKey).prio[index].t
        guard text != cur else { return }
        ui.tapped()
        store.setPrio(dayKey, index, text: text)
    }
}

// MARK: - Log tiles

/// The 8 score categories as tiles (2 columns). Tap opens the attack sheet for that category.
struct AttackGrid: View {
    @Environment(Store.self) private var store
    let dayKey: String
    let open: (String) -> Void
    var body: some View {
        let d = store.day(dayKey)
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(ATK_ORDER, id: \.self) { id in
                let c = SCORE_PARTS.first { $0.id == id }!
                let p = store.part(c, d)
                AttackButton(id: id, r: p.r, status: status(c, p), max: p.r >= 1, penalty: c.pen) { open(id) }
            }
        }
    }
    private func status(_ c: ScorePart, _ p: PartResult) -> String {
        if c.pen { return p.r >= 1 ? "Safe" : "−5 penalty" }
        return "\(fmtNum(p.got)) / \(Int(c.pts))"
    }
}

/// One log tile: a small progress ring with the category symbol, the name and the points.
struct AttackButton: View {
    let id: String
    let r: Double
    let status: String
    let max: Bool
    var penalty = false
    let action: () -> Void

    var body: some View {
        let ring: Color = max ? T.good : penalty ? T.bad : T.accent
        Button { Haptic.tap(); action() } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle().stroke(T.surface2, lineWidth: 4)
                    Circle().trim(from: 0, to: penalty && !max ? 1 : r)
                        .stroke(ring, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: attackSymbol(id))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(r > 0 || penalty ? T.fg : T.muted)
                }
                .frame(width: 40, height: 40)
                .animation(.spring(response: 0.5, dampingFraction: 0.85), value: r)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ATK_NAME[id] ?? id)
                        .font(.subheadline.weight(.semibold)).foregroundStyle(T.fg)
                        .lineLimit(1)
                    Text(status)
                        .font(.footnote).monospacedDigit()
                        .foregroundStyle(penalty ? (max ? T.good : T.bad) : max ? T.good : T.muted)
                        .lineLimit(1)
                        .contentTransition(.numericText())
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: T.radius, style: .continuous))
        }
        .buttonStyle(PressScale())
        .accessibilityLabel("\(ATK_NAME[id] ?? id), \(status)")
    }
}

struct PressScale: ButtonStyle {
    var scale: CGFloat = 0.96
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

// MARK: - Last 7 days

struct WeekStrip: View {
    @Environment(Store.self) private var store
    let dayKey: String
    @AppStorage("wk-all") private var all = false

    struct WK { let t: String; let v: (JSONObject, String) -> Double; let tg: Double; let f: (Double) -> String; let sum: String; var inv = false }

    var body: some View {
        let defs = cards()
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Last 7 days") {
                Button(all ? "Show less" : "Show all \(defs.count)") {
                    Haptic.tap()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { all.toggle() }
                }
                .font(.subheadline).foregroundStyle(T.accent)
            }
            if all {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                    ForEach(defs.indices, id: \.self) { i in card(defs[i]) }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) { ForEach(defs.indices, id: \.self) { i in card(defs[i]).frame(width: 152) } }
                        .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollClipDisabled()   // lets a bar's callout rise above the cards
            }
        }
    }

    private func cards() -> [WK] {
        let s = store
        let wm = s.setting("woMin") == 0 ? 45 : s.setting("woMin")
        return [
            WK(t: "Deep work", v: { d, _ in d.n("work") }, tg: s.setting("work"), f: { fmtNum(r1($0)) + "h" }, sum: "avg"),
            WK(t: "Day score", v: { _, k in Double(s.score(k) ?? 0) }, tg: s.keep, f: { String(Int($0.rounded())) }, sum: "avg"),
            WK(t: "Value", v: { d, _ in d.n("earn") }, tg: s.setting("earn"), f: { s.money($0) }, sum: "total"),
            WK(t: "Workout", v: { d, _ in d.n("wo") >= 1 ? (d.n("woMin") > 0 ? d.n("woMin") : wm) : 0 }, tg: wm,
               f: { $0 > 0 ? "\(Int($0.rounded()))m" : "–" }, sum: "count"),
            WK(t: "Outreach", v: { d, _ in d.n("out") }, tg: s.setting("out"), f: { String(Int($0.rounded())) }, sum: "total"),
            WK(t: "Brand", v: { d, _ in d.n("brand") }, tg: s.setting("brand"), f: { fmtNum(r1($0)) + "h" }, sum: "total"),
            WK(t: "Sleep", v: { d, _ in s.sleepHrs(d) ?? 0 }, tg: 7, f: { $0 > 0 ? fmtNum(r1($0)) + "h" : "–" }, sum: "avg"),
            WK(t: "Screen time", v: { d, _ in d.n("scr") }, tg: s.setting("scr"), f: { fmtNum(r1($0)) + "h" }, sum: "total", inv: true),
        ]
    }

    private func card(_ w: WK) -> some View {
        let keys = (0..<7).map { Dates.add(dayKey, $0 - 6) }
        let vals = keys.map { w.v(store.day($0), $0) }
        let logged = keys.filter { store.data.days[$0] != nil && w.v(store.day($0), $0) > 0 }.count
        let total = vals.reduce(0, +)
        let summary: String = {
            switch w.sum {
            case "count": return "\(vals.filter { $0 > 0 }.count)/7 days"
            case "avg": return "avg " + w.f(logged > 0 ? total / Double(logged) : 0)
            default: return "7d " + w.f(total)
            }
        }()
        let labels = keys.map { String(Dates.dow[Dates.weekday($0)].prefix(1)) }
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(w.t).font(.footnote.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 4)
                Text(summary).font(.caption2).foregroundStyle(T.muted).lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(w.f(vals.last ?? 0)).font(T.number(22)).monospacedDigit()
                Text("/ " + w.f(w.tg) + (w.inv ? " max" : "")).font(.caption).foregroundStyle(T.muted).lineLimit(1)
            }
            MiniBars(values: vals, target: w.tg, inverse: w.inv, labels: labels,
                     tipOwner: "wk-" + w.t,
                     tip: { i in
                         let logged = store.data.days[keys[i]] != nil
                         let value = vals[i] > 0 || logged ? w.f(vals[i]) : "not logged"
                         return ([playShortDay(keys[i]), w.t + " " + value], StatsDraw.editableDay(keys[i]))
                     })
                .frame(height: 58)
        }
        .padding(12)
        .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
    }
}

// MARK: - Weekly boss

/// Compact weekly boss: name, HP, bar and one line. Tap to show the tagline and the full rule.
struct BossCard: View {
    @Environment(Store.self) private var store
    @State private var expanded = false

    var body: some View {
        let t = Dates.todayKey()
        let b = store.weekStat(store.weekKeys(t)[0], t)
        let hpLeft = max(0, b.hp - b.net)
        let per = b.left > 0 ? Int((Double(hpLeft) / Double(b.left)).rounded(.up)) : hpLeft
        Button {
            Haptic.tap()
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { expanded.toggle() }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label11("Weekly boss")
                        Text(b.name).font(.headline).foregroundStyle(T.fg)
                    }
                    Spacer(minLength: 8)
                    Text(b.defeated ? "Defeated" : "\(hpLeft) / \(b.hp) HP")
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(b.defeated ? T.good : T.fg)
                }
                if !b.defeated {
                    Bar(value: Double(hpLeft) / Double(max(1, b.hp)), color: T.bad, height: 6)
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(shortLine(b, hpLeft: hpLeft, per: per))
                        .font(.footnote).foregroundStyle(T.muted).lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold)).foregroundStyle(T.dim)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                if expanded {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(b.tag).font(.footnote).foregroundStyle(T.fg)
                        Text(bossMessage(b, hpLeft: hpLeft, per: per)).font(.footnote).foregroundStyle(T.muted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: T.radius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint(expanded ? "Hides the details" : "Shows the details")
    }

    private func shortLine(_ b: WeekBoss, hpLeft: Int, per: Int) -> String {
        if b.defeated { return "+\(BOSS_XP) XP banked. Keep scoring for level XP" }
        let left = b.left > 0 ? "\(per) a day for \(b.left) more day\(b.left == 1 ? "" : "s")" : "\(hpLeft) to go"
        return left + " wins +\(BOSS_XP) XP"
    }

    private func bossMessage(_ b: WeekBoss, hpLeft: Int, per: Int) -> AttributedString {
        var md: String
        if b.defeated { md = "**Boss defeated. +\(BOSS_XP) XP banked.** Keep scoring for level XP." }
        else {
            let bold = b.left > 0 ? "\(per) a day for \(b.left) more day\(b.left == 1 ? "" : "s")" : "\(hpLeft) to go"
            md = "Every point you score is damage. **\(bold)** wins +\(BOSS_XP) XP."
        }
        md += b.heal > 0 ? " Screen time over your limit healed it by \(b.heal)." : " Going over your screen limit heals it."
        var a = (try? AttributedString(markdown: md)) ?? AttributedString(md)
        for run in a.runs where run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true { a[run.range].foregroundColor = T.fg }
        return a
    }
}

// MARK: - Right now

// Blocks come from the weekly plan (WeekPlan.swift), one schedule per weekday.

/// The hero of Today: the current block, time left, Start focus, the day's plan bar and block
/// reminders. "Running late?" and "Rest day" live in the ⋯ menu.
struct NowCard: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    let dayKey: String

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { tl in
            content(now: tl.date)
        }
    }

    private func content(now: Date) -> some View {
        let d = store.day(dayKey)
        let blocks = dayBlocks(dayKey), bounds = dayBounds(dayKey)
        let sh = Int(d.n("shift")), s0 = bounds.start + sh, end = bounds.end + sh
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        var m = c.hour! * 60 + c.minute!
        if c.hour! < Dates.dayStartHour || (sh != 0 && m < s0 - 240) { m += 1440 }
        let bs: (RoutineBlock) -> Int = { $0.s + sh }, be: (RoutineBlock) -> Int = { $0.e + sh }
        let curIdx = blocks.firstIndex { m >= bs($0) && m < be($0) }
        var label = "", title = "", timeLine: String? = nil, desc: String? = nil, prog: Double? = nil
        var next: RoutineBlock?
        var focusBlock: RoutineBlock?
        var asleep = false
        if let i = curIdx {
            let b = blocks[i]
            label = "Right now"
            title = b.t
            timeLine = "\(Dates.fmt12(bs(b))) – \(Dates.fmt12(be(b))) · \(blockDuration(be(b) - m)) left"
            let focus = d["focus"]?[b.id]?.string
            desc = (focus.map { $0 + " · " } ?? "") + b.d
            prog = Double(m - bs(b)) / Double(b.e - b.s)
            next = i + 1 < blocks.count ? blocks[i + 1] : nil
            focusBlock = b
        } else if m >= end || m < s0 - 30 {
            label = "Sleep window"
            title = m >= end ? "You should be asleep" : "Rest. Up at \(Dates.fmt12(s0))"
            desc = "7 hours of sleep is part of the work."
            next = blocks.first
            asleep = true
        } else {
            label = "Starting soon"; title = "Get ready"
            timeLine = "Day starts at \(Dates.fmt12(s0)) · \(s0 - m) min to go"
            next = blocks.first
            focusBlock = blocks.first
        }
        let rest = store.isRest(dayKey), used = store.restInWeek(dayKey)
        let running = Flows.shared.focus != nil
        let category = focusBlock.flatMap { focusCategory(for: $0) }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                Label11(label, color: curIdx != nil ? T.accent : T.muted)
                Spacer()
                menu(sh: sh, base: bounds.start, rest: rest, used: used)
            }
            .padding(.bottom, -4)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(.title, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
                if let timeLine {
                    Text(timeLine).font(.subheadline).foregroundStyle(T.muted).monospacedDigit()
                }
            }
            if let prog { Bar(value: prog, height: 4) }
            if let desc {
                Text(desc).font(.subheadline).foregroundStyle(T.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(next.map { "Next: \($0.t) at \(Dates.fmt12(bs($0)))" } ?? "Next: sleep")
                .font(.footnote).foregroundStyle(T.dim)
            Group {
                // Primary only when focus is the thing to do now: a focus block, or the day about to start.
                if asleep || (curIdx != nil && category == nil && !running) {
                    Button { startFocus(category) } label: { focusLabel(running) }
                        .buttonStyle(SecondaryButtonStyle(fullWidth: true))
                } else {
                    Button { startFocus(category) } label: { focusLabel(running) }
                        .buttonStyle(PrimaryButtonStyle())
                }
            }
            .padding(.top, 4)
            if let mode = modeText(sh: sh, rest: rest) {
                Label(mode, systemImage: rest ? "bed.double.fill" : "clock.arrow.circlepath")
                    .font(.footnote).foregroundStyle(T.muted)
            }
            Divider().overlay(T.line).padding(.vertical, 2)
            DayPlanBar(dayKey: dayKey, shift: sh, now: dayKey == Dates.todayKey() ? m : nil)
            Divider().overlay(T.line).padding(.vertical, 2)
            BlockReminderRow()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
    }

    private func focusLabel(_ running: Bool) -> some View {
        Label(running ? "Back to focus" : "Start focus", systemImage: running ? "timer" : "play.fill")
    }

    private func startFocus(_ category: String?) {
        Haptic.tap()
        Flows.shared.openFocus(dayKey: dayKey, category: category)
    }

    /// Running late / reset, and the rest day switch.
    private func menu(sh: Int, base: Int, rest: Bool, used: String?) -> some View {
        Menu {
            Button { shift(sh) } label: {
                Label(sh != 0 ? "Reset to \(Dates.fmt12(base))" : "Running late? Start my day now",
                      systemImage: sh != 0 ? "arrow.uturn.backward" : "forward.end")
            }
            Button { toggleRest(rest: rest, used: used) } label: {
                Label(rest ? "Rest day on" : "Rest day", systemImage: rest ? "checkmark.circle.fill" : "bed.double")
                Text(restSubtitle(rest: rest, used: used))
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(T.fg)
                .frame(width: 32, height: 32)
                .background(T.surface2, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Day options")
    }

    private func restSubtitle(rest: Bool, used: String?) -> String {
        if rest { return "Streak protected today" }
        if let u = used { return "Used this week on \(playShortDay(u))" }
        return "One per week. Protects your streak"
    }

    private func modeText(sh: Int, rest: Bool) -> String? {
        if rest { return "Rest day: streak protected. Anything you log still counts." }
        if sh != 0 { return "Shifted +\(fmtNum(Double(sh) / 60))h. Every block moved with you." }
        return nil
    }

    private func shift(_ sh: Int) {
        Haptic.tap()
        let t = Dates.todayKey(), base = dayBounds(t).start
        if sh != 0 { store.setValue(t, "shift", nil); BlockReminders.refresh(store); ui.show("Back to the \(Dates.fmt12(base)) plan"); return }
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let mm = c.hour! * 60 + c.minute!
        var s = Int((Double(mm - base) / 15).rounded()) * 15
        if s < -120 { s += 1440 }
        if s <= 0 { ui.show("Your day has not started yet. No shift needed"); return }
        store.setNum(t, "shift", Double(s))
        BlockReminders.refresh(store)
        ui.show("Day starts now at \(Dates.fmt12(base + s))")
    }

    private func toggleRest(rest: Bool, used: String?) {
        Haptic.tap(); ui.tapped()
        if !rest, let u = used { ui.show("Already used this week on \(playShortDay(u))"); return }
        store.setFlag(dayKey, "rest", !rest)
        BlockReminders.refresh(store)
        ui.show(rest ? "Rest day off" : "Rest day on. Streak protected")
    }
}
