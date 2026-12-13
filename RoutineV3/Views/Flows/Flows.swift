import SwiftUI
import Observation
import UIKit
import AudioToolbox
import UserNotifications

// Guided flows, timers and coach Bolt (docs/V2-SPEC.md §5–6).
//
// `Flows` owns every flow's state: which sheet is up, the running focus session and scroll
// timer (persisted in UserDefaults under V2's keys `ajay-focus` / `ajay-scroll`, so they
// survive the app being closed), the 1 s ticker that credits focus minutes into the day as
// they pass, the focus Live Activity hooks, and the level/boss/S-rank/trophy celebration
// watcher (§4.8).

/// Focus categories (V2 FCAT): id, label, day field credited, attack ring.
struct FlowFocusCat: Identifiable {
    let id: String
    let t: String
    let field: String
    let atk: String
}
let FLOW_FCAT: [FlowFocusCat] = [
    .init(id: "work", t: "Deep work", field: "work", atk: "work"),
    .init(id: "brand", t: "Brand", field: "brand", atk: "brand"),
    .init(id: "skill", t: "Learn", field: "skill", atk: "grow"),
    .init(id: "build", t: "Build", field: "build", atk: "grow"),
]
func flowFocusCat(_ id: String) -> FlowFocusCat { FLOW_FCAT.first { $0.id == id } ?? FLOW_FCAT[0] }

/// A running focus session, same fields as V2's `ajay-focus` record (times in ms since 1970).
struct FlowFocusSession: Codable, Equatable {
    var cat: String
    var dur: Int          // target, minutes
    var start: Double
    var key: String       // the day the minutes are credited to
    var cr: Int           // minutes already credited into the day
    var paused: Double    // total ms spent paused
    var pAt: Double       // ms when paused, 0 while running
    var sc0: Int          // day score when the session started
    var hit: Int?         // 1 once the target was reached
}

/// A running scroll timer, same fields as V2's `ajay-scroll`.
struct FlowScrollSession: Codable, Equatable {
    var start: Double
    var key: String
}

/// Every sheet the flows present from the root.
enum FlowSheet: Identifiable, Equatable {
    case checkIn(String)
    case focusSetup
    case focusFinish
    case start
    case urge
    case scrollDone
    case review
    case bolt
    var id: String {
        switch self {
        case .checkIn(let k): "ci-\(k)"
        case .focusSetup: "fsheet"
        case .focusFinish: "fdsheet"
        case .start: "sdsheet"
        case .urge: "ursheet"
        case .scrollDone: "scsheet"
        case .review: "rvsheet"
        case .bolt: "coach"
        }
    }
}

private struct FlowGameSnap: Equatable {
    let level: Int
    let trophies: [String]
    let boss: Bool
    /// Today is an S-rank day (score 80+).
    let sRank: Bool
}

@Observable
final class Flows {
    static let shared = Flows()

    // MARK: presentation

    /// The root sheet that is up (nil = none).
    var sheet: FlowSheet?
    /// Full-screen focus mode (V2 `fmode`).
    var focusModeShown = false
    /// The finish sheet shown above focus mode (V2 `fdsheet`, z 45).
    var finishInFocusMode = false

    // MARK: setup and confirm values (V2 fCat / fDur persist in memory for the session)

    var setupCat = "work"
    var setupDur = 60
    /// Minutes in the finish sheet (floor of the elapsed time when Finish was tapped).
    var finishMin = 0
    /// Minutes in the scroll-timer confirm sheet.
    var scrollMin = 0
    /// What the scroll timer had counted when Done was tapped (for the note).
    private(set) var scrollCounted = 0

    // MARK: running timers

    private(set) var focus: FlowFocusSession?
    private(set) var scroll: FlowScrollSession?
    /// Ticks every second while a timer runs; views read it to redraw clocks.
    private(set) var now = Date()

    // MARK: coach

    /// V2 `coachI`: tapping Bolt cycles the Do / Don't tips.
    var coachTip = 0
    /// Bumped by Bolt's "Go to P1". Play observes it to switch the Top 3 card to Today,
    /// scroll to it and focus P1 when P1 is empty (V2 §5.1).
    private(set) var p1Request = 0

    @ObservationIgnored private weak var store: Store?
    @ObservationIgnored private weak var ui: AppUI?
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var afterDismiss: (() -> Void)?
    @ObservationIgnored private var afterToken: UUID?
    @ObservationIgnored private var gameSnap: FlowGameSnap?
    @ObservationIgnored private var gameWork: DispatchWorkItem?
    @ObservationIgnored private var lastCelebration = Date.distantPast

    private static let focusKey = "ajay-focus"
    private static let scrollKey = "ajay-scroll"
    private static let notifID = "routine-focus-target"
    /// iOS "Tri-tone": three rising notes, the closest system sound to V2's 880/880/1175 Hz beep.
    private static let targetSound: SystemSoundID = 1007

    /// Number of timer bars showing above the tab bar (0–2). Each is about 66 pt tall.
    var activeBars: Int { (focus != nil ? 1 : 0) + (scroll != nil ? 1 : 0) }

    // MARK: - Entry points (called from Play, Stats, Bolt…)

    /// Open focus setup. `category` is "work" | "brand" | "skill" | "build" (nil = best pick, §6.1).
    /// Like V2, the session always runs on today (the 4 AM day), whichever day `dayKey` is.
    /// If a session is already running, focus mode reopens instead of starting a second one.
    func openFocus(dayKey: String, category: String? = nil) {
        guard focus == nil else { showFocusMode(); return }
        setupCat = category.map { flowFocusCat($0).id } ?? bestFocusCat()
        show(.focusSetup)
    }
    /// Close-the-day check-in at step 0 (§6.2), editing `dayKey`.
    func openCheckIn(dayKey: String) { show(.checkIn(dayKey)) }
    /// Start the day sheet (§6.5).
    func openStart() { show(.start) }
    /// Urge to scroll sheet (§6.4).
    func openUrge() { show(.urge) }
    /// Weekly review sheet (§6.6).
    func openReview() { show(.review) }
    /// Bolt's coach sheet (replaces the floating Bolt button): mood, message, Do / Don't tips, action.
    func openBolt() { show(.bolt) }

    /// Closes whichever root sheet is up.
    func closeSheet() { sheet = nil }

    // MARK: - Wiring (FlowsHost)

    /// Gives the flows the app's store and UI state, then resumes saved timers (V2 load:
    /// credit minutes, start the ticker; focus mode is not reopened, only the bar shows).
    func attach(store: Store, ui: AppUI) {
        guard self.store == nil else { return }
        self.store = store
        self.ui = ui
        focus = Self.load(Self.focusKey)
        scroll = Self.load(Self.scrollKey)
        gameSnap = snapshot()
        if focus != nil { creditFocus(); checkTarget() }
        // Live Activity: bring a surviving one in line with the saved session, or end one left
        // over from a session that no longer exists.
        if focus != nil { syncLiveActivity() } else { FocusLiveActivity.end() }
        startTickerIfNeeded()
    }

    /// App back in the foreground: credit the minutes that passed (V2 `visibilitychange`).
    func becameActive() {
        now = Date()
        if focus != nil { creditFocus(); checkTarget(); syncLiveActivity() }   // bring back a removed Live Activity
        startTickerIfNeeded()
    }

    /// Store changed: celebrate a level-up, boss kill or trophy if it followed a tap (§4.8).
    func storeChanged() {
        gameWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.checkCelebrations() }
        gameWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: w)
    }

    /// Any celebration just fired (`AppUI.confettiTick` changed). The watcher stands down
    /// for a moment, so a celebration Play fires for the same change is never doubled.
    func noteCelebration() { lastCelebration = Date() }

    func sheetDidDismiss() {
        let a = afterDismiss
        afterDismiss = nil
        afterToken = nil
        a?()
    }

    // MARK: - Focus session (§6.1)

    /// V2 `bestFocusCat`: the category with the most open score.
    func bestFocusCat() -> String {
        guard let store else { return "work" }
        let d = store.day(Dates.todayKey())
        func open(_ f: String, _ w: Double) -> Double {
            let tg = store.setting(f) == 0 ? 1 : store.setting(f)
            return w * (1 - min(1, d.n(f) / tg))
        }
        let o: [(String, Double)] = [("work", open("work", 20)), ("brand", open("brand", 7)), ("skill", open("skill", 4)), ("build", open("build", 3))]
        var best = o[0]
        for x in o.dropFirst() where x.1 > best.1 { best = x }
        return best.0
    }

    /// Elapsed focus time in ms (paused time excluded, capped at 12 h).
    func focusElapsed(at date: Date = Date()) -> Double {
        guard let f = focus else { return 0 }
        let end = f.pAt > 0 ? f.pAt : date.flowMs
        return max(0, min(12 * 3_600_000, end - f.start - f.paused))
    }

    /// "Start": create the session, close setup, open focus mode.
    func startFocus() {
        guard let store, let ui else { return }
        let t = Dates.todayKey(), started = Date()
        focus = FlowFocusSession(cat: setupCat, dur: setupDur, start: started.flowMs, key: t, cr: 0,
                                 paused: 0, pAt: 0, sc0: store.score(t) ?? 0, hit: nil)
        persistFocus()
        FocusLiveActivity.start(title: flowFocusCat(setupCat).t, category: setupCat, startedAt: started,
                                endsAt: started.addingTimeInterval(Double(setupDur) * 60))
        ui.show("\(flowFocusCat(setupCat).t) focus started. Phone down.")
        requestNotificationsThenSchedule()
        startTickerIfNeeded()
        showFocusMode()
    }

    /// Open full-screen focus mode once any sheet has gone (after Start, a focus bar tap,
    /// or "Start focus" while a session runs).
    func showFocusMode() {
        guard focus != nil else { return }
        if sheet != nil {
            afterSheetCloses { [weak self] in self?.whenClear { self?.focusModeShown = true } }
        } else {
            whenClear { [weak self] in self?.focusModeShown = true }
        }
    }

    /// "Minimize": hide focus mode; the bar stays.
    func minimizeFocusMode() { focusModeShown = false }

    /// Pause credits first and stops the clock; resume adds the paused span to `paused`.
    func togglePause() {
        guard focus != nil else { return }
        if focus!.pAt > 0 {
            focus!.paused += Date().flowMs - focus!.pAt
            focus!.pAt = 0
            persistFocus()
            scheduleTargetNotification()
        } else {
            creditFocus()
            focus!.pAt = Date().flowMs
            persistFocus()
            cancelTargetNotification()
        }
        now = Date()
        syncLiveActivity()
    }

    /// Seconds left to the target (negative in overtime), paused time excluded.
    private func focusRemaining() -> TimeInterval {
        guard let f = focus else { return 0 }
        return Double(f.dur) * 60 - focusElapsed() / 1000
    }

    /// Pushes the paused state and the (projected) end time to the Live Activity.
    private func syncLiveActivity() {
        guard let f = focus else { return }
        let remaining = focusRemaining(), endsAt = Date().addingTimeInterval(remaining)
        FocusLiveActivity.sync(title: flowFocusCat(f.cat).t, category: f.cat, paused: f.pAt > 0, endsAt: endsAt,
                               startedAt: endsAt.addingTimeInterval(-Double(f.dur) * 60), remaining: remaining)
    }

    /// "Finish": credit, then ask "Did you work this long?" (above focus mode when it is open).
    func openFinish() {
        guard focus != nil else { return }
        creditFocus()
        finishMin = Int(focusElapsed() / 60000)
        if focusModeShown { finishInFocusMode = true } else { show(.focusFinish) }
    }

    /// "Keep going": close the finish sheet, the session continues.
    func closeFinish() {
        if finishInFocusMode { finishInFocusMode = false } else if sheet == .focusFinish { sheet = nil }
    }

    /// V2 `fEnd(mins)`: correct the live-credited amount to the confirmed minutes, end the session.
    /// Discard (0 min) removes the minutes already credited, like V2.
    func endFocus(_ mins: Int) {
        guard let store, let ui, focus != nil else { return }
        creditFocus()
        let f = focus!, cat = flowFocusCat(f.cat)
        if mins != f.cr {
            let cur = store.num(f.key, cat.field) ?? 0
            store.setNum(f.key, cat.field, max(0, ((cur + Double(mins - f.cr) / 60) * 100).rounded() / 100))
        }
        focus = nil
        persistFocus()
        cancelTargetNotification()
        FocusLiveActivity.end()
        finishInFocusMode = false
        focusModeShown = false
        if sheet == .focusFinish { sheet = nil }
        ui.tapped()
        if mins > 0 { ui.flowWin("\(cat.t) session saved: \(flowDur(mins))") } else { ui.show("Session discarded") }
        stopTickerIfIdle()
    }

    /// V2 `fCredit`: write each whole minute into the day's field as it passes.
    private func creditFocus() {
        guard let store, focus != nil else { return }
        let mins = Int(focusElapsed() / 60000)
        guard mins > focus!.cr else { return }
        let f = focus!, field = flowFocusCat(f.cat).field
        let cur = store.num(f.key, field) ?? 0
        store.setNum(f.key, field, ((cur + Double(mins - f.cr) / 60) * 100).rounded() / 100)
        focus!.cr = mins
        persistFocus()
        ui?.tapped()   // the monster takes live damage each minute (V2 sets lastTap here)
    }

    /// Target reached, once per session: beep, celebrate, keep running into overtime.
    private func checkTarget() {
        guard let f = focus, f.hit == nil else { return }
        let el = focusElapsed(), target = Double(f.dur) * 60000
        guard el >= target else { return }
        focus!.hit = 1
        persistFocus()
        if el - target < 3000 {              // crossed live, not while the app was closed
            AudioServicesPlayAlertSound(Self.targetSound)
        }
        ui?.flowWin("Target hit. Keep going, or tap Finish")
    }

    // MARK: - Scroll timer (§6.3)

    /// Milliseconds the scroll timer has run, capped at 4 hours.
    func scrollElapsed(at date: Date = Date()) -> Double {
        guard let s = scroll else { return 0 }
        return max(0, min(240 * 60000, date.flowMs - s.start))
    }

    /// Urge sheet → "Scroll anyway (I'll time it)".
    func startScroll() {
        guard let ui else { return }
        sheet = nil
        if scroll != nil { ui.show("A scroll timer is already running"); return }
        scroll = FlowScrollSession(start: Date().flowMs, key: Dates.todayKey())
        persistScroll()
        startTickerIfNeeded()
        ui.show("Timer on. Tap Done scrolling when you are back")
    }

    /// "Done scrolling" → confirm sheet.
    func openScrollDone() {
        guard let s = scroll else { return }
        let m = min(240, max(1, Int(ceil((Date().flowMs - s.start) / 60000))))
        scrollCounted = m
        scrollMin = m
        show(.scrollDone)
    }

    /// "Save to screen time": adds the minutes to `scr`, counts a lost urge when > 0.
    func saveScroll(_ minutes: Int) {
        guard let store, let ui, let s = scroll else { return }
        let mins = max(0, min(600, minutes))
        sheet = nil
        if mins > 0 {
            store.setNum(s.key, "scr", ((store.day(s.key).n("scr") + Double(mins) / 60) * 100).rounded() / 100)
            store.setNum(s.key, "urgeLost", store.day(s.key).n("urgeLost") + 1)
        }
        scroll = nil
        persistScroll()
        stopTickerIfIdle()
        ui.tapped()
        ui.show("\(mins) min added to screen time · " + store.money(Double(mins) / 60 * store.setting("rate")))
    }

    func discardScroll() {
        sheet = nil
        scroll = nil
        persistScroll()
        stopTickerIfIdle()
        ui?.show("Scroll timer discarded")
    }

    // MARK: - Urge (§6.4)

    /// "I'll resist (+2 XP)" and the focus button both count a resisted urge.
    @discardableResult
    func resistUrge() -> Int {
        guard let store, let ui else { return 0 }
        let t = Dates.todayKey(), n = Int(store.day(t).n("urges")) + 1
        store.setNum(t, "urges", Double(n))
        ui.tapped()
        return n
    }

    // MARK: - Bolt

    func requestP1() { p1Request += 1 }

    /// The coach sheet's "Go to P1": close the sheet, then ask Play to show P1.
    func goToP1() {
        if sheet != nil {
            afterSheetCloses { [weak self] in self?.requestP1() }
        } else {
            requestP1()
        }
    }

    // MARK: - Presentation plumbing

    private func show(_ s: FlowSheet) {
        if sheet == s { return }
        if sheet != nil {
            afterSheetCloses { [weak self] in self?.whenClear { self?.sheet = s } }
        } else {
            whenClear { [weak self] in self?.sheet = s }
        }
    }

    /// Close our sheet, then run `action` once it has finished animating away.
    private func afterSheetCloses(_ action: @escaping () -> Void) {
        let token = UUID()
        afterToken = token
        afterDismiss = action
        sheet = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self, self.afterToken == token else { return }
            self.sheetDidDismiss()          // fallback if onDismiss never came
        }
    }

    /// Runs `go` once no other sheet is on screen. A caller inside its own sheet (e.g. the
    /// attack sheet's "Start a focus session") dismisses it first; this waits for that.
    private func whenClear(_ attempt: Int = 0, _ go: @escaping () -> Void) {
        if attempt < 25, Self.somethingPresented {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in self?.whenClear(attempt + 1, go) }
            return
        }
        go()
    }

    private static var somethingPresented: Bool {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        let root = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController
        return root?.presentedViewController != nil
    }

    // MARK: - Ticker

    private func startTickerIfNeeded() {
        guard ticker == nil, focus != nil || scroll != nil else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    private func stopTickerIfIdle() {
        guard focus == nil, scroll == nil else { return }
        ticker?.invalidate()
        ticker = nil
    }

    private func tick() {
        now = Date()
        if let f = focus {
            if f.pAt == 0 { creditFocus() }
            checkTarget()
        }
        stopTickerIfIdle()
    }

    // MARK: - Persistence (UserDefaults, V2 keys)

    private static func load<V: Decodable>(_ key: String) -> V? {
        guard let s = UserDefaults.standard.string(forKey: key), let d = s.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(V.self, from: d)
    }
    private static func save<V: Encodable>(_ v: V?, _ key: String) {
        if let v, let d = try? JSONEncoder().encode(v), let s = String(data: d, encoding: .utf8) {
            UserDefaults.standard.set(s, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
    private func persistFocus() { Self.save(focus, Self.focusKey) }
    private func persistScroll() { Self.save(scroll, Self.scrollKey) }

    // MARK: - Target notification (native extra)

    /// Permission is asked only when a session starts.
    private func requestNotificationsThenSchedule() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [weak self] ok, _ in
            guard ok else { return }
            DispatchQueue.main.async { self?.scheduleTargetNotification() }
        }
    }

    private func scheduleTargetNotification() {
        cancelTargetNotification()
        guard let f = focus, f.hit == nil, f.pAt == 0 else { return }
        let remain = Double(f.dur) * 60 - focusElapsed() / 1000
        guard remain > 1 else { return }
        let c = UNMutableNotificationContent()
        c.title = "Target hit"
        c.body = "\(flowFocusCat(f.cat).t) · \(flowDur(f.dur)) done. Keep going, or tap Finish."
        c.sound = .default
        let req = UNNotificationRequest(identifier: Self.notifID, content: c,
                                        trigger: UNTimeIntervalNotificationTrigger(timeInterval: remain, repeats: false))
        UNUserNotificationCenter.current().add(req)
    }

    private func cancelTargetNotification() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.notifID])
    }

    // MARK: - Celebrations (§4.8)

    private func snapshot() -> FlowGameSnap? {
        guard let store else { return nil }
        return snapshot(store, store.game())
    }
    private func snapshot(_ store: Store, _ g: GameState) -> FlowGameSnap {
        let t = Dates.todayKey()
        return FlowGameSnap(level: g.level, trophies: g.trophies.filter(\.on).map(\.id), boss: g.boss?.defeated ?? false,
                            sRank: !store.isRest(t) && (store.score(t) ?? 0) >= 80)
    }

    /// At most one fires, in priority: level up, boss defeated, S-rank day, trophy unlocked.
    /// Confetti only for the big three (docs/DESIGN.md); a trophy gets a success haptic + toast.
    /// Only within 1.5 s of a tap, so never on load. V2 checks on every render, so this runs
    /// on every store change whatever tab is open (Play's own check only runs while Play is up).
    private func checkCelebrations() {
        guard let store, let ui else { return }
        let g = store.game()
        let snap = snapshot(store, g)
        defer { gameSnap = snap }
        guard let prev = gameSnap, prev != snap, Date().timeIntervalSince(ui.lastTap) < 1.5,
              Date().timeIntervalSince(lastCelebration) > 0.6 else { return }
        let newTrophies = snap.trophies.filter { !prev.trophies.contains($0) }
        if snap.level > prev.level {
            ui.celebrate("Level \(snap.level): \(lvTitle(snap.level))")
        } else if snap.boss && !prev.boss, let b = g.boss {
            ui.celebrate("\(b.name) defeated. +\(BOSS_XP) XP")
        } else if snap.sRank && !prev.sRank {
            ui.celebrate("S rank: hyper productive day. +\(SRANK_XP) XP")
        } else if let id = newTrophies.first, let tr = g.trophies.first(where: { $0.id == id }) {
            ui.flowWin("Trophy unlocked: \(tr.t)")
        }
    }
}

// MARK: - Host

/// Presents every flow sheet and full-screen focus mode. Applied once at the root.
struct FlowsHost: ViewModifier {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        @Bindable var flows = Flows.shared
        content
            .sheet(item: $flows.sheet, onDismiss: { Flows.shared.sheetDidDismiss() }) { s in
                FlowSheetView(sheet: s)
                    .environment(Flows.shared)
                    .preferredColorScheme(.dark)
            }
            .fullScreenCover(isPresented: $flows.focusModeShown) {
                FlowFocusMode()
                    .environment(Flows.shared)
                    .preferredColorScheme(.dark)
            }
            .onAppear { Flows.shared.attach(store: store, ui: ui) }
            .onChange(of: phase) { _, p in if p == .active { Flows.shared.becameActive() } }
            .onChange(of: store.rev) { _, _ in Flows.shared.storeChanged() }
            .onChange(of: ui.confettiTick) { _, _ in Flows.shared.noteCelebration() }
    }
}

/// Routes a `FlowSheet` to its view.
private struct FlowSheetView: View {
    let sheet: FlowSheet
    var body: some View {
        switch sheet {
        case .checkIn(let k): FlowCheckInSheet(dayKey: k)
        case .focusSetup: FlowFocusSetupSheet()
        case .focusFinish: FlowFinishSheet()
        case .start: FlowStartSheet()
        case .urge: FlowUrgeSheet()
        case .scrollDone: FlowScrollDoneSheet()
        case .review: FlowReviewSheet()
        case .bolt: FlowCoachSheet()
        }
    }
}

/// Running timers shown just above the tab bar as compact "mini player" capsules (V2 §1.3).
/// Zero height when idle.
struct FlowBars: View {
    private let flows = Flows.shared
    var body: some View {
        let on = flows.activeBars > 0
        VStack(spacing: 8) {
            if flows.scroll != nil {
                FlowScrollBar().transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if flows.focus != nil {
                FlowFocusBar().transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal, on ? 12 : 0)
        .padding(.top, on ? 6 : 0)
        .padding(.bottom, on ? 8 : 0)
        .frame(maxWidth: .infinity)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: flows.activeBars)
    }
}
