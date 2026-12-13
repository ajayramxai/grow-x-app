import SwiftUI
import UIKit

// Focus mode (V2 §6.1): setup sheet, focus mini player, full-screen focus mode, finish sheet.

// MARK: - Setup sheet (V2 `fsheet`)

struct FlowFocusSetupSheet: View {
    @Environment(Store.self) private var store
    private let flows = Flows.shared

    private static let presets = [15, 30, 60, 180, 360]

    var body: some View {
        @Bindable var flows = Flows.shared
        let cat = flowFocusCat(flows.setupCat)
        let d = store.day(Dates.todayKey())
        FlowSheetChrome(fitted: true, onClose: { flows.closeSheet() }) {
            ScaffoldTitle(text: "Focus session")
        } content: {
            Picker("Category", selection: $flows.setupCat) {
                ForEach(FLOW_FCAT) { c in Text(c.t).tag(c.id) }
            }
            .pickerStyle(.segmented)
            .sensoryFeedback(.selection, trigger: flows.setupCat)

            // Duration: −30 | label | +30, clamped 15–600 min.
            HStack(spacing: 12) {
                durButton("−30", "30 minutes less") { flows.setupDur = max(15, min(600, flows.setupDur - 30)) }
                Text(flowDur(flows.setupDur))
                    .font(T.number(40))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
                durButton("+30", "30 minutes more") { flows.setupDur = max(15, min(600, flows.setupDur + 30)) }
            }
            .padding(.top, 4)

            HStack(spacing: 8) {
                ForEach(Self.presets, id: \.self) { m in
                    FlowChip(title: m < 60 ? "\(m)m" : "\(m / 60)h", on: m == flows.setupDur) {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { flows.setupDur = m }
                    }
                }
            }
            .frame(maxWidth: .infinity)

            FlowNote("\(cat.t) today: \(flowNum(r1(d.n(cat.field))))h of \(flowNum(store.setting(cat.field)))h. \(flowDur(flows.setupDur)) adds \(flowNum(r1(Double(flows.setupDur) / 60)))h.", center: true)

            FlowButton("Start", .primary) { flows.startFocus() }
        }
    }

    private func durButton(_ t: String, _ label: String, _ act: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { act() } } label: {
            Text(t).font(.system(.subheadline, weight: .semibold).monospacedDigit())
                .foregroundStyle(T.fg)
                .frame(width: 60, height: 44)
                .background(T.surface2, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(FlowPress())
        .accessibilityLabel(label)
    }
}

// MARK: - Focus mini player (above the tabs)

struct FlowFocusBar: View {
    private let flows = Flows.shared

    var body: some View {
        if let f = flows.focus {
            let el = flows.focusElapsed(at: flows.now), dur = Double(f.dur) * 60000
            let left = dur - el, over = left < 0, paused = f.pAt > 0
            let cat = flowFocusCat(f.cat)
            FlowMiniPlayer(
                title: cat.t,
                subtitle: (paused ? "Paused · " : "") + "+\(flowNum(r1(Double(f.cr) / 60)))h logged",
                time: over ? "+" + flowClock(-left) : flowClock(left),
                timeColor: paused ? T.muted : over ? T.good : T.fg,
                onTap: { flows.showFocusMode() }
            ) {
                ProgressRing(p: over ? 1 : el / max(1, dur), color: over ? T.good : T.accent, lineWidth: 3, track: T.surface3) {
                    Image(systemName: flowFocusSymbol(f.cat))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(T.fg)
                }
                .padding(2)
            } control: {
                FlowMiniControl(symbol: paused ? "play.fill" : "pause.fill", label: paused ? "Resume" : "Pause") {
                    flows.togglePause()
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Focus session, \(cat.t). Tap to open focus mode.")
        }
    }
}

// MARK: - Full-screen focus mode (V2 `fmode`)

struct FlowFocusMode: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    @Environment(\.scenePhase) private var phase
    private let flows = Flows.shared

    var body: some View {
        @Bindable var flows = Flows.shared
        // Read the 1 s clock and the session here, in body itself: values read only inside the
        // GeometryReader closure are not tracked, and the countdown would stop redrawing.
        let now = flows.now, focus = flows.focus
        GeometryReader { geo in
            let sideways = geo.size.width > geo.size.height
            ZStack {
                T.bg.ignoresSafeArea()
                if let f = focus {
                    if sideways { sidewaysLayout(f, now: now, size: geo.size) } else { uprightLayout(f, now: now) }
                }
                if let t = ui.toast {
                    VStack { Spacer(); ToastView(text: t).padding(.bottom, sideways ? 20 : 132) }
                        .allowsHitTesting(false)
                }
                ConfettiView(tick: ui.confettiTick)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: ui.toast)
        .foregroundStyle(T.fg)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true                 // V2 screen wake lock
            Orientation.allowSideways(true)                                 // stand the phone on its side like a desk clock
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            Orientation.allowSideways(false)
        }
        // iOS turns the wake lock off whenever the app leaves the screen; turn it back on each time
        // focus mode is in front again, or the phone dims and locks on the desk.
        .onChange(of: phase) { _, p in if p == .active { UIApplication.shared.isIdleTimerDisabled = true } }
        .onChange(of: flows.focus == nil) { _, ended in if ended { flows.minimizeFocusMode() } }
        .sheet(isPresented: $flows.finishInFocusMode) {
            FlowFinishSheet().environment(flows).preferredColorScheme(.dark)
        }
    }

    // MARK: Upright (unchanged look)

    private func uprightLayout(_ f: FlowFocusSession, now: Date) -> some View {
        VStack(spacing: 0) {
            topRow(f)
            // Middle: centred in the free space, scrolls on short screens.
            GeometryReader { mid in
                ScrollView {
                    middle(f, now: now, width: mid.size.width)
                        .frame(maxWidth: .infinity, minHeight: mid.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
            }
            controls(f, size: 76)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    // MARK: Sideways (desk clock)

    /// Big ring on the left, status, numbers and controls on the right.
    private func sidewaysLayout(_ f: FlowFocusSession, now: Date, size: CGSize) -> some View {
        let diameter = max(180, min(size.height - 40, size.width * 0.44))
        return HStack(spacing: 32) {
            ring(f, now: now, diameter: diameter, clockSize: min(96, diameter * 0.22))
                .frame(maxWidth: .infinity)

            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 0) {
                        topRow(f)
                        catLine(f)
                    }
                    statsCard(f, now: now)
                    controls(f, size: 60)
                }
                .frame(minHeight: size.height - 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .frame(maxWidth: 380)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .frame(width: size.width, height: size.height)           // centred both ways
    }

    // MARK: Pieces

    /// Minimize (chevron) on the left, the status in the middle.
    private func topRow(_ f: FlowFocusSession) -> some View {
        ZStack {
            Text(f.pAt > 0 ? "Paused" : "Phone down")
                .font(.system(.subheadline, weight: .semibold))
                .foregroundStyle(T.muted)
                .contentTransition(.opacity)
            HStack {
                FlowRoundButton(symbol: "chevron.down", label: "Minimize", size: 36) { flows.minimizeFocusMode() }
                Spacer()
            }
        }
        .frame(height: 44)
    }

    /// Ring with the countdown, one muted line, and the session numbers in one calm card.
    @ViewBuilder
    private func middle(_ f: FlowFocusSession, now: Date, width: CGFloat) -> some View {
        let cur = store.currency, rate = store.setting("rate")
        VStack(spacing: 28) {
            VStack(spacing: 18) {
                ring(f, now: now, diameter: min(width * 0.78, 300), clockSize: min(68, max(44, width * 0.16)))
                catLine(f)
            }
            VStack(spacing: 8) {
                statsCard(f, now: now)
                Text("At \(cur)\(flowNum(rate))/hr · \(cur)\(String(format: "%.0f", Double(f.dur) / 60 * rate)) when the timer ends")
                    .font(.footnote).foregroundStyle(T.dim)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: 420)
        }
        .padding(.vertical, 8)
    }

    private func ring(_ f: FlowFocusSession, now: Date, diameter: CGFloat, clockSize: CGFloat) -> some View {
        let el = flows.focusElapsed(at: now), dur = Double(f.dur) * 60000
        let left = dur - el, over = left < 0, p = min(1, el / max(1, dur)), paused = f.pAt > 0
        let line = max(10, diameter * 0.045)
        return ZStack {
            Circle().stroke(T.surface2, lineWidth: line)
            Circle().trim(from: 0, to: p)
                .stroke(over ? T.good : T.accent, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 1), value: p)
            VStack(spacing: 4) {
                Text(over ? "+" + flowClock(-left) : flowClock(left))
                    .font(T.number(clockSize, .semibold))
                    .monospacedDigit()
                    .foregroundStyle(paused ? T.muted : T.fg)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(over ? "Over target" : "Remaining")
                    .font(.subheadline).foregroundStyle(T.muted)
            }
            .padding(.horizontal, line + 18)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .combine)
    }

    private func catLine(_ f: FlowFocusSession) -> some View {
        Text("\(flowFocusCat(f.cat).t) · \(flowDur(f.dur)) target")
            .font(.body).foregroundStyle(T.muted)
            .lineLimit(1).minimumScaleFactor(0.8)
    }

    private func statsCard(_ f: FlowFocusSession, now: Date) -> some View {
        let el = flows.focusElapsed(at: now)
        let cat = flowFocusCat(f.cat), k = f.key, d = store.day(k)
        let sc = store.score(k) ?? 0, rate = store.setting("rate"), cur = store.currency
        let hp = max(0, 100 - sc)
        return VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                stat("Value", cur + String(format: "%.2f", el / 3_600_000 * rate))
                stat("Damage", "+\(max(0, sc - f.sc0))")
                stat("Day score", "\(sc)")
            }
            .padding(.vertical, 14)
            FlowDivider()
            HStack {
                Text("Logged today").foregroundStyle(T.muted)
                Spacer()
                Text(flowNum(r1(d.n(cat.field))) + "h").monospacedDigit()
            }
            .font(.subheadline)
            .padding(.vertical, 12)
            FlowDivider()
            HStack(spacing: 10) {
                Text(MONS[store.monIdx(k)].name).foregroundStyle(T.muted).lineLimit(1)
                FlowHPBar(value: Double(hp) / 100, height: 6)
                Text("\(hp) HP").monospacedDigit()
            }
            .font(.subheadline)
            .padding(.vertical, 12)
        }
        .padding(.horizontal, 16)
        .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.footnote).foregroundStyle(T.muted).lineLimit(1)
            Text(value).font(T.number(22)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Round controls like Clock: pause / resume on the left, finish on the right.
    private func controls(_ f: FlowFocusSession, size: CGFloat) -> some View {
        let paused = f.pAt > 0
        return HStack(alignment: .top) {
            control(paused ? "play.fill" : "pause.fill", paused ? "Resume" : "Pause", size: size, fill: T.surface2, ink: T.fg) {
                flows.togglePause()
            }
            Spacer()
            control("checkmark", "Finish", size: size, fill: T.accent, ink: T.accentInk) { flows.openFinish() }
        }
        .padding(.horizontal, 12)
    }

    private func control(_ symbol: String, _ title: String, size: CGFloat, fill: Color, ink: Color, _ act: @escaping () -> Void) -> some View {
        VStack(spacing: 8) {
            FlowRoundButton(symbol: symbol, label: title, size: size, fill: fill, ink: ink, action: act)
            Text(title).font(.footnote).foregroundStyle(T.muted)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Finish sheet (V2 `fdsheet`)

struct FlowFinishSheet: View {
    @Environment(Store.self) private var store
    private let flows = Flows.shared
    @State private var editing = false

    var body: some View {
        @Bindable var flows = Flows.shared
        let v = max(0, flows.finishMin)
        let f = flows.focus
        let cat = flowFocusCat(f?.cat ?? flows.setupCat)
        FlowSheetChrome(closeTitle: "Keep going", fitted: true, onClose: { flows.closeFinish() }) {
            ScaffoldTitle(text: "Finish session")
        } content: {
            VStack(spacing: 4) {
                Text("Did you work this long?")
                    .font(.system(.title3, weight: .semibold))
                Text(v > 0 ? flowDur(v) : "0 min")
                    .font(T.number(52))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.spring(response: 0.35, dampingFraction: 0.85), value: v)
                if let f {
                    Text("\(cat.t) · target was \(flowDur(f.dur))" + (f.paused > 0 || f.pAt > 0 ? " · paused time not counted" : ""))
                        .font(.footnote).foregroundStyle(T.muted)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 4)

            if editing {
                FlowMinuteStepper(minutes: $flows.finishMin, step: 15)
                let opts = Array(Set([f?.dur ?? 0, 30, 60, 120, 180].filter { $0 > 0 })).sorted()
                FlowBigChips(options: opts.map { ($0, flowDur($0)) }, selected: v) { flows.finishMin = $0 }
            }

            FlowNote("Adds \(flowNum(r1(Double(v) / 60)))h to \(cat.t) · worth " + store.money(Double(v) / 60 * store.setting("rate")), center: true)

            VStack(spacing: 8) {
                FlowButton(v > 0 ? "Yes, save \(flowDur(v))" : "Save 0 min", .primary) {
                    flowEndEditing()
                    flows.endFocus(max(0, min(720, flows.finishMin)))
                }
                if !editing {
                    FlowButton("Edit time") { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { editing = true } }
                }
                FlowButton("Discard session", .destructive) { flowEndEditing(); flows.endFocus(0) }
            }
        }
        .interactiveDismissDisabled()
    }
}
