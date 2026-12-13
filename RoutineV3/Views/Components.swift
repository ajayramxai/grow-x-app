import SwiftUI
import Observation

// Shared building blocks used by every tab. Keep these stable: other files depend on them.

// MARK: - UI state (toasts, confetti, navigation helpers)

@Observable
final class AppUI {
    var toast: String?
    var confettiTick = 0
    /// Set when a tap/change just happened, so arena hit effects and celebrations only fire on user action.
    var lastTap = Date.distantPast
    private var toastWork: DispatchWorkItem?

    func show(_ msg: String) {
        toast = msg
        toastWork?.cancel()
        let w = DispatchWorkItem { [weak self] in withAnimation { self?.toast = nil } }
        toastWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: w)
    }
    /// Toast + confetti + success haptic (V2's celebrate()).
    func celebrate(_ msg: String) {
        confettiTick += 1
        Haptic.success()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self.show(msg) }
    }
    func tapped() { lastTap = Date() }
}

struct ToastView: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(.subheadline, weight: .semibold))
            .foregroundStyle(T.fg)
            .padding(.horizontal, 18).padding(.vertical, 11)
            .background(.regularMaterial, in: Capsule())
            .environment(\.colorScheme, .dark)
            .shadow(color: .black.opacity(0.35), radius: 16, y: 6)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// 90 falling paper bits in the app palette (accent, white, green). Big wins only.
struct ConfettiView: View {
    let tick: Int
    @State private var start = Date.distantPast
    @Environment(\.accessibilityReduceMotion) private var reduce
    private struct P { var x, y, vx, vy, s, r: Double; var c: Color }
    @State private var parts: [P] = []
    var body: some View {
        TimelineView(.animation(paused: parts.isEmpty)) { tl in
            Canvas { ctx, size in
                let f = tl.date.timeIntervalSince(start) * 60
                guard f < 110 else { return }
                for p in parts {
                    let x = size.width / 2 + p.x * size.width + p.vx * f
                    let y = size.height * 0.35 + p.vy * f + 0.16 * f * f
                    var c = ctx
                    c.translateBy(x: x, y: y); c.rotate(by: .radians(p.r + 0.2 * f))
                    c.fill(Path(CGRect(x: -p.s / 2, y: -p.s * 0.3, width: p.s, height: p.s * 0.6)), with: .color(p.c))
                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
        .onChange(of: tick) { _, _ in
            guard !reduce else { return }
            let cols = [T.accent, T.accent, T.fg, T.good]
            parts = (0..<90).map { _ in
                P(x: (Double.random(in: 0...1) - 0.5) * 0.5, y: 0, vx: (Double.random(in: 0...1) - 0.5) * 9,
                  vy: -Double.random(in: 0...1) * 10 - 3, s: 4 + Double.random(in: 0...5), r: Double.random(in: 0...6), c: cols.randomElement()!)
            }
            start = Date()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { parts = [] }
        }
    }
}

// MARK: - Icons

/// Score-category icons (attack rings, sheets).
func attackSymbol(_ id: String) -> String {
    switch id {
    case "prio": "star"
    case "work": "desktopcomputer"
    case "earn": "dollarsign.circle"
    case "brand": "megaphone"
    case "out": "paperplane"
    case "grow": "book"
    case "wo": "dumbbell"
    case "scr": "shield"
    default: "circle"
    }
}

// MARK: - Rank chip (§8.4)

struct RankChip: View {
    var rank: String?        // nil = "–"
    var size: CGFloat = 36
    var body: some View {
        // The tier's symbol on its colour (Tier.swift): readable without knowing what "B" means.
        if let rank {
            let t = TierStyle.of(rank: rank)
            Image(systemName: t.symbol)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(t.ink)
                .frame(width: size, height: size)
                .background(t.color, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
                .accessibilityLabel(t.name)
        } else {
            Text("–")
                .font(T.number(size * 0.5, .bold))
                .foregroundStyle(T.muted)
                .frame(width: size, height: size)
                .background(T.surface2, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
                .accessibilityLabel("No score")
        }
    }
}

// MARK: - Rings

/// Circular progress ring (goals, banners).
struct ProgressRing<Center: View>: View {
    var p: Double
    var color: Color
    var lineWidth: CGFloat = 4
    var track: Color = T.surface2
    @ViewBuilder var center: Center
    var body: some View {
        ZStack {
            Circle().stroke(track, lineWidth: lineWidth)
            Circle().trim(from: 0, to: max(0, min(1, p)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.5, dampingFraction: 0.85), value: p)
            center
        }
    }
}

// MARK: - Steppers

/// "− value +" stepper bound to one numeric field of one day. Empty field shows "–".
struct DayStepper: View {
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    let day: String
    let field: String
    var step: Double = 1
    var decimals = 1
    var width: CGFloat = 64
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let has = store.data.days[day]?.has(field) ?? false
        let v = store.num(day, field) ?? 0
        HStack(spacing: 2) {
            stepButton("minus") { bump(-1, v) }
            TextField("–", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.center)
                .font(T.number(17).monospacedDigit())
                .frame(width: width, height: 36)
                .background(focused ? T.surface3 : T.surface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .focused($focused)
                .onSubmit(commit)
                .onChange(of: focused) { _, f in if !f { commit() } }
            stepButton("plus") { bump(1, v) }
        }
        .onAppear { text = has ? fmtPlain(v) : "" }
        .onChange(of: store.rev) { _, _ in if !focused { text = (store.data.days[day]?.has(field) ?? false) ? fmtPlain(store.num(day, field) ?? 0) : "" } }
        .onChange(of: day) { _, _ in text = (store.data.days[day]?.has(field) ?? false) ? fmtPlain(store.num(day, field) ?? 0) : "" }
    }

    private func stepButton(_ sym: String, _ act: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); ui.tapped(); act() } label: {
            Image(systemName: sym).font(.system(size: 13, weight: .bold))
                .foregroundStyle(T.fg)
                .frame(width: 34, height: 34)
                .background(T.surface2, in: Circle())
                .frame(width: 42, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(sym == "minus" ? "Decrease" : "Increase")
    }
    private func bump(_ dir: Double, _ v: Double) {
        let m = pow(10, Double(decimals))
        let nv = max(0, ((v + step * dir) * m).rounded() / m)
        store.setNum(day, field, nv)
        text = fmtPlain(nv)
    }
    private func commit() {
        let t = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        let has = store.data.days[day]?.has(field) ?? false
        if t.isEmpty {
            guard has else { return }           // nothing typed, nothing stored: don't create an empty day
            ui.tapped(); store.setValue(day, field, nil); return
        }
        guard let n = Double(t) else { return }
        let nv = max(0, n)
        if has && store.num(day, field) == nv { return }
        ui.tapped(); store.setNum(day, field, nv)
    }
}

func fmtPlain(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(format: "%g", v) }

/// Label + sub-line on the left, stepper on the right.
struct StepperRow: View {
    let title: String
    var sub: String? = nil
    let day: String
    let field: String
    var step: Double = 1
    var decimals = 1
    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body)
                if let sub { Text(sub).font(.footnote).foregroundStyle(T.muted) }
            }
            Spacer(minLength: 4)
            DayStepper(day: day, field: field, step: step, decimals: decimals)
        }
        .padding(.vertical, 6)
    }
}

// MARK: - Chips and buttons

struct ChipButton: View {
    let title: String
    var on: Bool
    var color: Color = T.grow
    let action: () -> Void
    var body: some View {
        // Apple filter chip: selected = white fill + black text, else grey fill + white text.
        // `color` is kept for callers; chips no longer take a category colour.
        Button { Haptic.tap(); action() } label: {
            Text(title)
                .font(.system(.subheadline, weight: on ? .semibold : .regular))
                .lineLimit(1)
                .foregroundStyle(on ? Color.black : T.fg)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(on ? T.fg : T.surface2, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: on)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Pill with good/warn/bad tint.
struct Pill: View {
    let text: String
    var tone: Color? = nil
    var body: some View {
        Text(text).font(.system(.caption, weight: .semibold).monospacedDigit())
            .foregroundStyle(tone ?? T.muted)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(T.surface2, in: Capsule())
    }
}

// MARK: - Sheets

/// Sheet chrome, Apple style: centred headline title, a "Done" text button on the right,
/// content below on the app background (cards keep their `T.surface` fill).
struct SheetScaffold<Content: View>: View {
    var label: String = ""
    var closeTitle = "Done"
    let onClose: () -> Void
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScaffoldHeader(title: label, closeTitle: closeTitle, onClose: onClose)
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollBounceBehavior(.basedOnSize)
        .foregroundStyle(T.fg)
        .tint(T.accent)
        .background(T.bg)
        .presentationBackground(T.bg)
        .presentationDragIndicator(.visible)
    }
}

/// The header row of a sheet: a centred title and a trailing text button ("Done", "Keep going").
/// "Close" shows as a round xmark button, like Apple's sheets.
struct ScaffoldHeader<Lead: View>: View {
    var closeTitle: String
    let onClose: () -> Void
    @ViewBuilder var lead: Lead
    var body: some View {
        ZStack {
            lead
                .frame(maxWidth: .infinity)
                .padding(.horizontal, closeTitle == "Close" ? 44 : 96)
            HStack {
                Spacer()
                if closeTitle == "Close" {
                    Button { Haptic.tap(); onClose() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(T.muted)
                            .frame(width: 30, height: 30)
                            .background(T.surface2, in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                } else {
                    Button(closeTitle) { onClose() }
                        .font(.system(.body, weight: .semibold))
                        .foregroundStyle(T.accent)
                        .frame(minHeight: 44)
                }
            }
        }
        .frame(minHeight: 44)
    }
}
extension ScaffoldHeader where Lead == ScaffoldTitle {
    init(title: String, closeTitle: String, onClose: @escaping () -> Void) {
        self.closeTitle = closeTitle
        self.onClose = onClose
        self.lead = ScaffoldTitle(text: title)
    }
}
/// A sheet's centred title (headline, one line).
struct ScaffoldTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
    }
}

// MARK: - Day navigation

struct DayNav: View {
    @Binding var dayKey: String
    var compact = true
    var body: some View {
        let t = Dates.todayKey(), past = dayKey < t
        HStack {
            navButton("chevron.left", label: "Previous day", enabled: true) { dayKey = Dates.add(dayKey, -1) }
            Spacer()
            VStack(spacing: 1) {
                Text(dayKey == t ? "Today" : dayKey == Dates.add(t, -1) ? "Yesterday" : Dates.nice(dayKey))
                    .font(.system(compact ? .headline : .title3, weight: .semibold))
                    .contentTransition(.numericText())
                Text(past ? "Editing a past day" : Dates.nice(t))
                    .font(.footnote)
                    .foregroundStyle(past ? T.accent : T.muted)
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: dayKey)
            Spacer()
            navButton("chevron.right", label: "Next day", enabled: past) { dayKey = min(t, Dates.add(dayKey, 1)) }
        }
    }
    private func navButton(_ sym: String, label: String, enabled: Bool, _ act: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); act() } label: {
            Image(systemName: sym).font(.system(size: 14, weight: .semibold))
                .foregroundStyle(T.fg)
                .frame(width: compact ? 34 : 40, height: compact ? 34 : 40)
                .background(T.surface, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled).opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(label)
    }
}

// MARK: - Mini bar chart (7-day cards, stats)

struct MiniBars: View {
    let values: [Double]
    let target: Double
    var inverse = false
    var labels: [String] = []
    /// Set both to show a callout when a bar is tapped (see ChartTips.swift).
    var tipOwner: String? = nil
    var tip: ((Int) -> (lines: [String], day: String?)?)? = nil

    @ViewBuilder var body: some View {
        if let tipOwner, let tip {
            bars.chartTips(owner: tipOwner, slots: { chartColumns(values.count, size: $0) }, tip: tip)
        } else {
            bars
        }
    }

    @ViewBuilder private var bars: some View {
        let mx = max(target * 1.25, values.max() ?? 0, inverse ? target * 2 : 0, 0.0001)
        GeometryReader { g in
            let H = g.size.height - (labels.isEmpty ? 0 : 12)
            let w = g.size.width / CGFloat(max(1, values.count))
            ZStack(alignment: .topLeading) {
                ForEach(values.indices, id: \.self) { i in
                    let v = values[i]
                    let h = v > 0 ? max(3, CGFloat(v / mx) * H) : 3
                    let col: Color = (v == 0 && !inverse) ? T.surface2 : inverse ? (v > target ? T.bad : T.good) : (v >= target ? T.good : T.accent)
                    UnevenRoundedRectangle(topLeadingRadius: min(4, w * 0.2), topTrailingRadius: min(4, w * 0.2), style: .continuous)
                        .fill(col)
                        .opacity(i == values.count - 1 ? 1 : 0.7)
                        .frame(width: w * 0.58, height: h)
                        .position(x: w * (CGFloat(i) + 0.5), y: H - h / 2)
                    if i < labels.count {
                        Text(labels[i]).font(.system(size: 9, weight: i == values.count - 1 ? .semibold : .regular))
                            .foregroundStyle(i == values.count - 1 ? T.fg : T.muted)
                            .position(x: w * (CGFloat(i) + 0.5), y: H + 7)
                    }
                }
                if target > 0 {
                    Path { p in let y = H - CGFloat(target / mx) * H; p.move(to: .init(x: 0, y: y)); p.addLine(to: .init(x: g.size.width, y: y)) }
                        .stroke(T.muted.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                }
            }
        }
    }
}
