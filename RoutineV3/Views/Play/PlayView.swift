import SwiftUI

/// Today tab. Answers "what do I do right now?" first, then the rest of the day:
/// time-of-day prompts (weekly review, plan my day, close the day), a status strip (level, XP,
/// streak, today's score), the Now card (current block, Start focus, plan bar), Top 3, the log
/// tiles, the daily monster, then progress (6-month goals, weekly boss, last 7 days).
/// The toolbar steps through past days; a past day shows its log without the Now card.
struct PlayView: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    @State private var dayKey = Dates.todayKey()
    @State private var attack: AttackID?
    @State private var p1Tick = 0
    @State private var showBattle = false
    /// Ticks so the time-of-day prompts (plan my day, close the day) appear on time.
    @State private var clock = Date()
    @State private var lastToday = Dates.todayKey()

    var body: some View {
        let today = Dates.todayKey(clock)
        let viewingPast = dayKey < today
        let closeOnTop = viewingPast || isEvening(clock)
        let review = !viewingPast && showReviewCard(today)
        let start = !viewingPast && showStartCard(today)
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        dateLine(today: today, past: viewingPast)
                        // The three 6-month goals: the first thing on screen, every time.
                        InstallExpiryBanner()
                        GoalsRingCard()
                        if review || start || closeOnTop {
                            VStack(spacing: 12) {
                                if review { ReviewPrompt() }
                                if start { StartPrompt() }
                                if closeOnTop { ClosePrompt(dayKey: dayKey, past: viewingPast) }
                            }
                        }
                        StatusCard(dayKey: dayKey) { showBattle = true }
                        if !viewingPast { NowCard(dayKey: dayKey) }
                        Top3Card(dayKey: dayKey, p1Tick: p1Tick).id("top3")
                        logSection(closeOnTop: closeOnTop)
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader("Battle")
                            BattleCard(dayKey: dayKey) { showBattle = true }
                        }
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader("This week")
                            BossCard()
                        }
                        WeekStrip(dayKey: dayKey)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 32)
                    .animation(.spring(response: 0.35, dampingFraction: 0.85), value: viewingPast)
                }
                .scrollDismissesKeyboard(.interactively)
                .background(T.bg)
                .onChange(of: Flows.shared.p1Request) { _, _ in
                    // Bolt's "Go to P1": back to today, Top 3 on Today, scroll there, focus P1 if empty.
                    dayKey = Dates.todayKey()
                    p1Tick += 1
                    withAnimation { proxy.scrollTo("top3", anchor: .top) }
                }
            }
            .navigationTitle(title(today: today))
            .modifier(NavSubtitle(text: playLongDay(dayKey)))
            .navigationBarTitleDisplayMode(.large)
            .toolbar { toolbar(today: today, past: viewingPast) }
        }
        .sheet(item: $attack) { a in
            AttackSheet(id: a.id, dayKey: dayKey) { attack = nil; ui.tapped() }
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showBattle) { BattleSheet(dayKey: dayKey) }
        .onAppear {
            if let k = JourneyReplay.take() { dayKey = k }
            if dayKey > today { dayKey = today }
        }
        .onReceive(NotificationCenter.default.publisher(for: .journeyReplayInPlay)) { _ in
            if let k = JourneyReplay.take() { dayKey = k }
        }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { now in
            clock = now
            // At 4 AM a new day starts: follow it if you were on the old today.
            let t = Dates.todayKey(now)
            if t != lastToday {
                if dayKey == lastToday { dayKey = t }
                lastToday = t
            }
        }
    }

    // MARK: header

    private func title(today: String) -> String {
        if dayKey == today { return "Today" }
        if dayKey == Dates.add(today, -1) { return "Yesterday" }
        return playDayMonth(dayKey)
    }

    /// The date sits under the large title (native subtitle on iOS 26+, a line here before that).
    /// A past day adds a "Back to today" row.
    @ViewBuilder
    private func dateLine(today: String, past: Bool) -> some View {
        if #available(iOS 26.0, *) {
            if past { pastRow(today: today, text: "Past day") }
        } else {
            pastRow(today: today, text: playLongDay(dayKey) + (past ? " · past day" : ""))
        }
    }

    private func pastRow(today: String, text: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).font(.subheadline).foregroundStyle(T.muted)
            Spacer(minLength: 8)
            if dayKey < today {
                Button("Back to today") { Haptic.tap(); dayKey = today }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(T.accent)
            }
        }
        .padding(.horizontal, 4)
    }

    @ToolbarContentBuilder
    private func toolbar(today: String, past: Bool) -> some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { Haptic.tap(); dayKey = Dates.add(dayKey, -1) } label: {
                Image(systemName: "chevron.left")
            }
            .accessibilityLabel("Previous day")
            Button { Haptic.tap(); dayKey = min(today, Dates.add(dayKey, 1)) } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(!past)
            .accessibilityLabel("Next day")
        }
        ToolbarSpacerIfAvailable()
        ToolbarItem(placement: .topBarTrailing) {
            Button { Haptic.tap(); Flows.shared.openBolt() } label: {
                Image(systemName: "sparkles")
            }
            .accessibilityLabel("Coach")
        }
    }

    // MARK: log

    private func logSection(closeOnTop: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Log")
            AttackGrid(dayKey: dayKey) { attack = AttackID(id: $0) }
            HStack(spacing: 10) {
                Button { Haptic.tap(); Flows.shared.openUrge() } label: {
                    Label("Urge to scroll?", systemImage: "iphone.slash").lineLimit(1)
                }
                .buttonStyle(SecondaryButtonStyle(fullWidth: true))
                if !closeOnTop {
                    Button { Haptic.tap(); Flows.shared.openCheckIn(dayKey: dayKey) } label: {
                        Label("Close the day", systemImage: "moon").lineLimit(1)
                    }
                    .buttonStyle(SecondaryButtonStyle(fullWidth: true))
                }
            }
        }
    }

    // MARK: prompts

    /// From 8:30 PM until the day ends at 4 AM.
    private func isEvening(_ now: Date) -> Bool {
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        let h = c.hour ?? 0, m = h * 60 + (c.minute ?? 0)
        return m >= 20 * 60 + 30 || h < Dates.dayStartHour
    }
    /// Morning (4 AM–3 PM) until the day is started and Top 3 has something in it.
    private func showStartCard(_ t: String) -> Bool {
        let h = Calendar.current.component(.hour, from: clock)
        let noTop3 = !store.day(t).prio.contains { !$0.t.isEmpty }
        return !store.isRest(t) && (store.str(t, "started") == nil || noTop3) && h >= 4 && h < 15
    }
    private func showReviewCard(_ t: String) -> Bool {
        let dow = Dates.weekday(t)
        guard dow == 0 || dow == 1 else { return false }
        let mon = dow == 0 ? store.weekKeys(t)[0] : Dates.add(store.weekKeys(t)[0], -7)
        let scored = store.weekKeys(mon).contains { $0 <= t && store.score($0) != nil }
        return scored && !store.flag(mon, "reviewed")
    }
}

struct AttackID: Identifiable { let id: String }

/// The date under the large title on iOS 26+; nothing before (PlayView shows its own line).
private struct NavSubtitle: ViewModifier {
    let text: String
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.navigationSubtitle(text)
        } else {
            content
        }
    }
}

/// A fixed gap between toolbar groups on iOS 26+ (separate glass capsules); nothing before.
private struct ToolbarSpacerIfAvailable: ToolbarContent {
    var body: some ToolbarContent {
        if #available(iOS 26.0, *) {
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
        }
    }
}

// MARK: - Date labels (sentence case)

private let playDF: (String) -> DateFormatter = { fmt in
    let f = DateFormatter()
    f.calendar = Dates.cal
    f.timeZone = Dates.cal.timeZone
    f.dateFormat = fmt
    return f
}
private let playLongDF = playDF("EEEE, d MMMM")
private let playShortDF = playDF("EEE d MMM")
private let playDayMonthDF = playDF("d MMMM")

/// "Wednesday, 9 December"
func playLongDay(_ k: String) -> String { playLongDF.string(from: Dates.parse(k)) }
/// "Wed 9 Dec"
func playShortDay(_ k: String) -> String { playShortDF.string(from: Dates.parse(k)) }
/// "9 December"
func playDayMonth(_ k: String) -> String { playDayMonthDF.string(from: Dates.parse(k)) }

// MARK: - Status strip

/// Today's score (ring + tier badge + points to a productive day) on top, then level, XP and
/// streak. Tap opens the battle sheet with the score breakdown.
struct StatusCard: View {
    @Environment(Store.self) private var store
    let dayKey: String
    let open: () -> Void

    var body: some View {
        let g = store.game()
        let raw = store.score(dayKey), sc = raw ?? 0
        let keep = Int(store.keep)
        let rest = store.isRest(dayKey)
        let won = raw != nil && sc >= keep
        let tier: TierStyle? = rest ? .rest : raw.map { .of(score: $0) }
        let isToday = dayKey == Dates.todayKey()
        Button { Haptic.tap(); open() } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 16) {
                    ScoreRing(score: raw, keep: Double(keep), color: tier?.color ?? T.surface2)
                        .frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(isToday ? "Today's score" : "Day score").font(.footnote.weight(.semibold)).foregroundStyle(T.muted)
                        HStack(spacing: 8) {
                            (Text(raw.map { "\($0)" } ?? "0").font(T.number(28, .bold)).monospacedDigit()
                             + Text(" / 100").font(.subheadline).foregroundStyle(T.muted))
                                .contentTransition(.numericText())
                            if let tier { TierBadge(tier: tier) }
                        }
                        Text(scoreLine(raw: raw, keep: keep, rest: rest, won: won, today: isToday))
                            .font(.footnote).foregroundStyle(won ? T.good : T.muted)
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                if isToday, let tip = store.insight() {
                    Label(tip, systemImage: "lightbulb.fill")
                        .font(.footnote).foregroundStyle(T.muted)
                        .labelStyle(InsightLabelStyle())
                        .fixedSize(horizontal: false, vertical: true)
                }
                Divider().overlay(T.line)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("Level \(g.level)").font(.headline).foregroundStyle(T.fg)
                        Text(lvTitle(g.level)).font(.subheadline).foregroundStyle(T.muted).lineLimit(1)
                        Spacer(minLength: 4)
                        HStack(spacing: 3) {
                            Image(systemName: "flame.fill").font(.subheadline).foregroundStyle(T.accent)
                            Text("\(g.streak.cur)").font(T.number(19, .semibold)).monospacedDigit()
                                .contentTransition(.numericText())
                            Text(g.streak.cur == 1 ? "day" : "days").font(.footnote).foregroundStyle(T.muted)
                        }
                        .foregroundStyle(T.fg)
                    }
                    Bar(value: Double(g.into) / Double(max(1, g.need)), height: 6)
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(g.into) / \(g.need) XP to level \(g.level + 1)").monospacedDigit()
                        Spacer(minLength: 4)
                        Text("×" + String(format: "%.2f", g.mult) + " XP").monospacedDigit()
                    }
                    .font(.footnote).foregroundStyle(T.muted)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: T.radius, style: .continuous))
        }
        .buttonStyle(PressScale(scale: 0.98))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(voiceLabel(raw: raw, rest: rest, line: scoreLine(raw: raw, keep: keep, rest: rest, won: won, today: isToday), g: g))
        .accessibilityHint("Opens the battle and score breakdown")
        .accessibilityAddTraits(.isButton)
    }

    private func voiceLabel(raw: Int?, rest: Bool, line: String, g: GameState) -> String {
        let head: String
        if let r = raw { head = "Today's score \(r) of 100, \(tierName(r)). " } else { head = rest ? "Rest day. " : "No score yet. " }
        let level = "Level \(g.level), \(lvTitle(g.level)). \(g.into) of \(g.need) XP. Streak \(g.streak.cur) days."
        return head + line + ". " + level
    }

    private func scoreLine(raw: Int?, keep: Int, rest: Bool, won: Bool, today: Bool) -> String {
        if rest { return "Rest day: your streak is safe." }
        guard let s = raw else { return today ? "\(keep) points makes a productive day. Log anything to start." : "Nothing logged that day." }
        if s >= 80 { return "Hyper productive day. +25 XP bonus." }
        if won { return "Productive day won. Streak kept." }
        let pts = keep - s == 1 ? "1 point" : "\(keep - s) points"
        return today ? "\(pts) more for a productive day." : "\(pts) short of a productive day."
    }
}

/// Today's score out of 100 as a ring in the tier's colour, with a tick at the productive line.
private struct ScoreRing: View {
    let score: Int?
    let keep: Double
    let color: Color
    private let lw: CGFloat = 9

    var body: some View {
        let p = Double(score ?? 0) / 100
        GeometryReader { g in
            let d = min(g.size.width, g.size.height)
            ZStack {
                Circle().stroke(T.surface2, lineWidth: lw)
                Circle().trim(from: 0, to: max(0, min(1, p)))
                    .stroke(color, style: StrokeStyle(lineWidth: lw, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.spring(response: 0.6, dampingFraction: 0.85), value: p)
                // The productive line (60 by default)
                Capsule().fill(T.fg.opacity(0.7))
                    .frame(width: 2, height: lw + 4)
                    .offset(y: -(d - lw) / 2)
                    .rotationEffect(.degrees(360 * keep / 100))
                Image(systemName: "target").font(.system(size: d * 0.26, weight: .semibold))
                    .foregroundStyle(score == nil ? T.dim : T.fg)
            }
            .frame(width: d, height: d)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - 6-month goals

struct GoalsRingCard: View {
    @Environment(Store.self) private var store
    @Environment(Nav.self) private var nav
    var body: some View {
        let t = Dates.todayKey()
        let gs = store.goals6()
        let gEnd = store.settingStr("gEnd"), gStart = store.settingStr("gStart")
        let left = max(0, Dates.diff(t, gEnd.isEmpty ? "2027-04-30" : gEnd))
        let mon = store.weekKeys(t)[0]
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("6-month goals").font(.footnote.weight(.semibold)).foregroundStyle(T.muted)
                Spacer(minLength: 8)
                Text("\(left) days left").font(.footnote).foregroundStyle(T.muted).monospacedDigit()
                    .accessibilityLabel("\(left) days left, \(Dates.monthShort(gStart.isEmpty ? START_DAY : gStart)) to \(Dates.monthShort(gEnd.isEmpty ? "2027-04-30" : gEnd))")
            }
            HStack(alignment: .top, spacing: 16) {
                ForEach(gs, id: \.id) { g in
                    Button {
                        Haptic.tap()
                        nav.goalSub = g.id == "m" ? .biz : g.id == "f" ? .brand : .fit
                        nav.tab = .goals
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(g.title).font(.subheadline.weight(.semibold)).foregroundStyle(T.fg)
                                    .lineLimit(1).minimumScaleFactor(0.8)
                                Spacer(minLength: 2)
                                Text(gpct(g.p)).font(T.number(13, .semibold)).foregroundStyle(g.p >= 1 ? T.good : T.accent)
                                    .monospacedDigit().lineLimit(1)
                            }
                            Bar(value: g.p, color: g.p >= 1 ? T.good : T.accent, height: 5)
                            Text(g.value).font(.caption).foregroundStyle(T.muted).monospacedDigit().lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressScale())
                    .accessibilityLabel("\(g.title): \(g.value), \(g.left). Opens Goals")
                }
            }
            if let wf = store.str(mon, "wfocus") {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "scope").font(.caption.weight(.semibold)).foregroundStyle(T.muted)
                    Text("This week: ").font(.footnote.weight(.semibold)).foregroundStyle(T.muted)
                        + Text(wf).font(.footnote.weight(.semibold)).foregroundStyle(T.fg)
                }
                .lineLimit(1)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
    }
}

// MARK: - Prompts

/// A calm prompt card: symbol, title, one line, and one button.
private struct PromptCard: View {
    let symbol: String
    let title: String, sub: String, button: String
    var primary = true
    let action: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(primary ? T.accent : T.fg)
                    .frame(width: 36, height: 36)
                    .background(T.surface2, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(sub).font(.subheadline).foregroundStyle(T.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            if primary {
                Button(button) { Haptic.tap(); action() }.buttonStyle(PrimaryButtonStyle())
            } else {
                Button(button) { Haptic.tap(); action() }.buttonStyle(SecondaryButtonStyle(fullWidth: true))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
    }
}

struct StartPrompt: View {
    var body: some View {
        PromptCard(symbol: "sunrise.fill", title: "Start the day", sub: "30 seconds: Top 3, screen limit, battle plan", button: "Plan my day") {
            Flows.shared.openStart()
        }
    }
}

struct ReviewPrompt: View {
    var body: some View {
        PromptCard(symbol: "calendar.badge.checkmark", title: "Weekly review", sub: "2 minutes: verdict, best and worst day, next week's focus",
                   button: "Review week", primary: false) {
            Flows.shared.openReview()
        }
    }
}

/// "Close the day" check-in: on top from 8:30 PM, and for a past day.
struct ClosePrompt: View {
    let dayKey: String
    var past = false
    var body: some View {
        PromptCard(symbol: "moon.stars.fill", title: past ? "Check in for \(playShortDay(dayKey))" : "Close the day",
                   sub: past ? "Log what you did that day in 60 seconds" : "60-second check-in: log the day, set tomorrow",
                   button: past ? "Check in" : "Close the day") {
            Flows.shared.openCheckIn(dayKey: dayKey)
        }
    }
}


/// Insight line: a small yellow bulb, then the text.
struct InsightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            configuration.icon.foregroundStyle(T.accent).font(.caption)
            configuration.title
        }
    }
}
