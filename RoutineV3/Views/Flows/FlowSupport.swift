import SwiftUI
import UIKit

// Helpers private to the guided flows (V2 §5–6). Everything here is prefixed `Flow`/`flow`
// so it never clashes with shared code.

// MARK: - Formatting (JS-style, so every string matches V2)

/// A number the way JS prints it: 6 → "6", 2.25 → "2.25" (float noise removed).
func flowNum(_ v: Double) -> String {
    guard v.isFinite else { return "0" }
    let r = (v * 1e9).rounded() / 1e9
    if r == r.rounded(), abs(r) < 1e15 { return String(Int(r)) }
    return "\(r)"
}
func flowPad(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
/// V2 `durLbl`: "45 min", "1 hr", "1 hr 30 min".
func flowDur(_ m: Int) -> String { m < 60 ? "\(m) min" : "\(m / 60) hr" + (m % 60 != 0 ? " \(m % 60) min" : "") }
/// V2 `fmtLeft`: "04:59", "1:05:00".
func flowClock(_ ms: Double) -> String {
    let ms = max(0, ms)
    let h = Int(ms / 3_600_000), m = Int(ms.truncatingRemainder(dividingBy: 3_600_000) / 60000)
    let s = Int(ms.truncatingRemainder(dividingBy: 60000) / 1000)
    return (h > 0 ? "\(h):" + flowPad(m) : flowPad(m)) + ":" + flowPad(s)
}
/// V2 `usd`: always dollars, whatever the Currency setting.
func flowUSD(_ v: Double) -> String { let r = v.rounded(); return "$" + fmtInt(r == 0 ? 0 : r) }
/// "HH:MM" of a date, 24 h (V2 `started`, `sleep`, `wake`).
func flowHHMM(_ d: Date) -> String {
    let c = Calendar.current.dateComponents([.hour, .minute], from: d)
    return flowPad(c.hour ?? 0) + ":" + flowPad(c.minute ?? 0)
}
extension Date { var flowMs: Double { timeIntervalSince1970 * 1000 } }

/// Ends editing so steppers and text fields commit (V2 blurs the active input).
func flowEndEditing() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

/// V2 BLOCKS ids, for the "Routine checklist: N of 11 blocks" line.
let FLOW_BLOCK_IDS = ["rise", "train", "deep1", "bfast", "deep2", "lunch", "grow1", "free", "grow2", "wind", "sleep"]
/// V2 WO_MINS with their chip labels.
let FLOW_WO_MINS: [(Int, String)] = [(15, "15 min"), (30, "30 min"), (45, "45 min"), (60, "1 hr"), (90, "1.5 hr")]

// MARK: - Store writes used by the flows (V2 prio, setWoMin, toggleWo)

extension Store {
    /// The three priority objects of a day, padded to 3 (other keys kept).
    func flowPrio(_ k: String) -> [JSONObject] {
        var arr = (value(k, "prio")?.array ?? []).map { $0.object ?? [:] }
        while arr.count < 3 { arr.append([:]) }
        return arr
    }
    /// Sets the text and/or done flag of priority `i`. An empty text also clears done.
    func flowSetPrio(_ k: String, _ i: Int, text: String? = nil, done: Bool? = nil) {
        var arr = flowPrio(k)
        if let text {
            arr[i]["t"] = .string(text)
            if text.isEmpty { arr[i]["done"] = .bool(false) }
        }
        if let done { arr[i]["done"] = .bool(done) }
        setValue(k, "prio", .array(arr.map { .object($0) }))
    }
    private func flowSetTrainBlock(_ k: String, done: Bool) {
        var b = value(k, "blocks")?.object ?? [:]
        if done { b["train"] = .string("done") } else if b["train"]?.string == "done" { b["train"] = nil } else { return }
        setValue(k, "blocks", .object(b))
    }
    /// V2 `toggleWo`.
    func flowToggleWorkout(_ k: String) {
        if day(k).n("wo") >= 1 {
            setNum(k, "wo", 0)
            setValue(k, "woMin", nil)
            flowSetTrainBlock(k, done: false)
        } else {
            setNum(k, "wo", 1)
            flowSetTrainBlock(k, done: true)
        }
    }
    /// V2 `setWoMin`: tapping the selected chip clears it.
    func flowSetWorkoutMinutes(_ k: String, _ m: Int) {
        if day(k).n("woMin") == Double(m) {
            setValue(k, "woMin", nil)
        } else {
            setNum(k, "woMin", Double(m))
            setNum(k, "wo", 1)
            flowSetTrainBlock(k, done: true)
        }
    }
}

// MARK: - Weekly totals (the parts of V2 `rangeTotals` the review uses)

struct FlowTotals {
    var days = 0, wins = 0, woDays = 0
    var avg: Int?
    var work = 0.0, value = 0.0, recv = 0.0, out = 0.0, posts = 0.0, scr = 0.0
    var sleep: Double?
}

extension Store {
    func flowTotals(_ from: String, _ to: String) -> FlowTotals {
        let t = Dates.todayKey()
        var a = from, b = to
        if a > b { swap(&a, &b) }
        if b > t { b = t }
        let ks = rangeKeys(a, b)
        var o = FlowTotals()
        o.days = ks.count
        let sc = ks.compactMap { score($0) }
        o.wins = ks.filter { kept($0) }.count
        o.avg = sc.isEmpty ? nil : Int((Double(sc.reduce(0, +)) / Double(sc.count)).rounded())
        for k in ks {
            let d = day(k)
            o.work += d.n("work"); o.value += d.n("earn"); o.out += d.n("out"); o.posts += d.n("posts"); o.scr += d.n("scr")
            if d.n("wo") >= 1 { o.woDays += 1 }
        }
        o.work = r1(o.work); o.value = o.value.rounded(); o.recv = recvOf(ks).rounded(); o.scr = r1(o.scr)
        let sl = ks.compactMap { sleepHrs(data.days[$0]) }
        o.sleep = sl.isEmpty ? nil : r1(sl.reduce(0, +) / Double(sl.count))
        return o
    }
}

// MARK: - Sheet chrome

private struct FlowHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Sheet layout shared by every flow, Apple style: drag indicator, a centred headline title
/// with a close button on the right, grouped content on the app background, one primary
/// button. `fitted` sizes the sheet to its content (small confirm sheets); otherwise the sheet
/// uses `detents`. Toasts are shown inside the sheet, so they are never hidden behind it.
struct FlowSheetChrome<Lead: View, Content: View>: View {
    var closeTitle = "Close"
    var fitted = false
    var detents: Set<PresentationDetent> = [.large]
    /// Change this value to scroll back to the top (check-in steps).
    var scrollToken = 0
    let onClose: () -> Void
    @ViewBuilder var lead: Lead
    @ViewBuilder var content: Content
    @Environment(AppUI.self) private var ui
    @State private var height: CGFloat = 0

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ScaffoldHeader(closeTitle: closeTitle, onClose: { flowEndEditing(); onClose() }) { lead }
                        .id("flowTop")
                    content
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(GeometryReader { g in Color.clear.preference(key: FlowHeightKey.self, value: g.size.height) })
            }
            .onChange(of: scrollToken) { _, _ in withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { proxy.scrollTo("flowTop", anchor: .top) } }
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollBounceBehavior(.basedOnSize)
        .onPreferenceChange(FlowHeightKey.self) { height = $0 }
        .overlay(alignment: .bottom) {
            if let t = ui.toast { ToastView(text: t).padding(.bottom, 10) }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: ui.toast)
        .foregroundStyle(T.fg)
        .tint(T.accent)
        .background(T.bg)
        .presentationDetents(fitted && height > 0 ? [.height(height + 4)] : detents)
        .presentationDragIndicator(.visible)
        .presentationBackground(T.bg)
    }
}

/// A big title inside a sheet ("Did you work this long?").
struct FlowTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(.title2, weight: .bold)).fixedSize(horizontal: false, vertical: true)
    }
}

/// One short secondary line.
struct FlowNote: View {
    let text: String
    var center = false
    init(_ text: String, center: Bool = false) { self.text = text; self.center = center }
    var body: some View {
        Text(text).font(.footnote).foregroundStyle(T.muted)
            .multilineTextAlignment(center ? .center : .leading)
            .frame(maxWidth: .infinity, alignment: center ? .center : .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A grouped card for rows (T.surface, continuous corners, no outline). Put `FlowDivider`s
/// between rows.
struct FlowRowsCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
    }
}

/// Hairline separator between rows of a card.
struct FlowDivider: View {
    var body: some View { Rectangle().fill(T.line).frame(height: 0.5) }
}

// MARK: - Buttons and chips

/// Plain text button (ghost / destructive actions under the primary button).
private struct FlowTextButtonStyle: ButtonStyle {
    var color: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.body, weight: .regular))
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.5 : 1)
    }
}

/// Compact capsule button (small actions).
private struct FlowCapsuleStyle: ButtonStyle {
    var fill: Color
    var ink: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.subheadline, weight: .semibold))
            .foregroundStyle(ink)
            .padding(.horizontal, 16)
            .frame(minHeight: 36)
            .background(fill, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

/// Flow button. `primary` = the one accent action of a sheet, `normal` = grey secondary,
/// `ghost` = muted text, `destructive` = red text, `good` = green fill.
struct FlowButton: View {
    enum Kind { case primary, normal, ghost, good, destructive }
    let title: String
    var kind: Kind = .normal
    var small = false
    let action: () -> Void
    init(_ title: String, _ kind: Kind = .normal, small: Bool = false, action: @escaping () -> Void) {
        self.title = title; self.kind = kind; self.small = small; self.action = action
    }
    var body: some View {
        let b = Button { Haptic.tap(); action() } label: {
            Text(title).lineLimit(1).minimumScaleFactor(0.8)
        }
        switch (kind, small) {
        case (.primary, false): b.buttonStyle(PrimaryButtonStyle())
        case (.primary, true): b.buttonStyle(FlowCapsuleStyle(fill: T.accent, ink: T.accentInk))
        case (.good, false): b.buttonStyle(PrimaryButtonStyle(fill: T.good, ink: .black))
        case (.good, true): b.buttonStyle(FlowCapsuleStyle(fill: T.good, ink: .black))
        case (.normal, false): b.buttonStyle(PrimaryButtonStyle(fill: T.surface2, ink: T.fg))
        case (.normal, true): b.buttonStyle(FlowCapsuleStyle(fill: T.surface2, ink: T.fg))
        case (.ghost, _): b.buttonStyle(FlowTextButtonStyle(color: T.muted))
        case (.destructive, _): b.buttonStyle(FlowTextButtonStyle(color: T.bad))
        }
    }
}

/// Round icon button (timer controls, steppers). Grey fill unless given one.
struct FlowRoundButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 44
    var fill: Color = T.surface2
    var ink: Color = T.fg
    let action: () -> Void
    var body: some View {
        Button { Haptic.tap(); action() } label: {
            Image(systemName: symbol)
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(ink)
                .frame(width: size, height: size)
                .background(fill, in: Circle())
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Circle())
        }
        .buttonStyle(FlowPress())
        .accessibilityLabel(label)
    }
}

struct FlowPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

/// Filter chip: capsule; selected = white fill + black text, else grey fill + white text.
/// `color` and `size` are kept for callers; chips no longer take a category colour.
struct FlowChip: View {
    let title: String
    var on: Bool
    var color: Color = T.grow
    var size: CGFloat = 13
    let action: () -> Void
    var body: some View {
        Button { Haptic.tap(); action() } label: {
            Text(title)
                .font(.system(.subheadline, weight: on ? .semibold : .regular))
                .lineLimit(1)
                .foregroundStyle(on ? Color.black : T.fg)
                .padding(.horizontal, 14).frame(minHeight: 34)
                .background(on ? T.fg : T.surface2, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// An auto-fit grid of chips (min 72 pt wide), same look as `FlowChip`.
struct FlowBigChips<V: Hashable>: View {
    let options: [(V, String)]
    let selected: V?
    var color: Color = T.grow
    let pick: (V) -> Void
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 8)], spacing: 8) {
            ForEach(options, id: \.0) { opt in
                let on = opt.0 == selected
                Button { Haptic.tap(); pick(opt.0) } label: {
                    Text(opt.1)
                        .font(.system(.subheadline, weight: on ? .semibold : .regular))
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(on ? Color.black : T.fg)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .padding(.horizontal, 6)
                        .background(on ? T.fg : T.surface2, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// Wrapping row of chips.
struct FlowWrap: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxW { y += rowH + spacing; x = 0; rowH = 0 }
            x += s.width + spacing; rowH = max(rowH, s.height); widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { y += rowH + spacing; x = bounds.minX; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
    }
}

/// Two buttons side by side at 1 : 2 (Back / Next); one child fills the row.
struct FlowSplit: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 320
        let h = subviews.map { $0.sizeThatFits(ProposedViewSize(width: w / 2, height: nil)).height }.max() ?? 0
        return CGSize(width: w, height: h)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count > 1 else {
            subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
            return
        }
        let a = (bounds.width - spacing) / 3
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: a, height: bounds.height))
        subviews[1].place(at: CGPoint(x: bounds.minX + a + spacing, y: bounds.minY), proposal: ProposedViewSize(width: a * 2, height: bounds.height))
    }
}

/// A Reminders-style tick row: round check on the left, label on the right. No background;
/// put it in a `FlowRowsCard`.
struct FlowToggleTile<Label: View>: View {
    let on: Bool
    let action: () -> Void
    @ViewBuilder var label: Label
    var body: some View {
        Button { Haptic.tap(); action() } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24, weight: .regular))
                    .foregroundStyle(on ? T.good : T.dim)
                    .contentTransition(.symbolEffect(.replace))
                label.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 12)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// "P1" / "P2" / "P3" (P1 accent, P2 white, P3 muted).
struct FlowPLabel: View {
    let i: Int
    var body: some View {
        Text("P\(i + 1)").font(T.number(17, .bold))
            .foregroundStyle(i == 0 ? T.accent : i == 1 ? T.fg : T.muted)
            .frame(width: 30, alignment: .leading)
    }
}

/// A priority row: P-label + text input (max 80 chars). No background; put it in a `FlowRowsCard`.
struct FlowPrioField: View {
    let i: Int
    let placeholder: String
    @Binding var text: String
    var onCommit: () -> Void = {}
    @FocusState private var focused: Bool
    var focusTrigger = 0
    var body: some View {
        HStack(spacing: 10) {
            FlowPLabel(i: i)
            TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(T.dim))
                .font(.body)
                .padding(.vertical, 12)
                .frame(minHeight: 44)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit(onCommit)
                .onChange(of: text) { _, t in if t.count > 80 { text = String(t.prefix(80)) } }
                .onChange(of: focused) { _, f in if !f { onCommit() } }
        }
        .onChange(of: focusTrigger) { _, _ in focused = true }
    }
}

/// Section label for a group of controls.
struct FlowLabel: View {
    let text: String
    var color: Color = T.muted
    init(_ text: String, color: Color = T.muted) { self.text = text; self.color = color }
    var body: some View { Label11(text, color: color) }
}

/// −step / [minutes] min / +step. The value is never below 0.
struct FlowMinuteStepper: View {
    @Binding var minutes: Int
    let step: Int
    @State private var text = ""
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 12) {
            stepButton("−\(step)", "\(step) minutes less") { minutes = max(0, minutes - step) }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                TextField("0", text: $text)
                    .keyboardType(.numberPad)
                    .font(T.number(28).monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .fixedSize()
                    .focused($focused)
                Text("min").font(.subheadline).foregroundStyle(T.muted)
            }
            .frame(minWidth: 112, minHeight: 52)
            .background(focused ? T.surface3 : T.surface2, in: RoundedRectangle(cornerRadius: T.radiusSmall, style: .continuous))
            .onTapGesture { focused = true }
            .onChange(of: text) { _, t in
                let v = Int(t.filter(\.isNumber).prefix(5)) ?? 0
                if v != minutes { minutes = v }
            }
            stepButton("+\(step)", "\(step) minutes more") { minutes += step }
        }
        .frame(maxWidth: .infinity)
        .onAppear { text = "\(minutes)" }
        .onChange(of: minutes) { _, m in if (Int(text) ?? 0) != m || text.isEmpty && m != 0 { text = "\(m)" } }
    }
    private func stepButton(_ t: String, _ label: String, _ act: @escaping () -> Void) -> some View {
        Button { Haptic.tap(); act() } label: {
            Text(t).font(.system(.subheadline, weight: .semibold).monospacedDigit())
                .frame(width: 56, height: 44)
                .background(T.surface2, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(FlowPress())
        .accessibilityLabel(label)
    }
}

/// A numeric field row: title + sub-line on the left, stepper on the right.
struct FlowNumRow: View {
    let title: String
    let sub: String
    let day: String
    let field: String
    let step: Double
    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body)
                if !sub.isEmpty { Text(sub).font(.footnote).foregroundStyle(T.muted).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 4)
            DayStepper(day: day, field: field, step: step)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 56)
    }
}

/// One numeric field of a check-in step.
struct FlowField: Identifiable {
    let k: String
    let t: String
    let step: Double
    var u = ""
    var sub: String? = nil
    var id: String { k }
}

/// Numeric rows in one grouped card with hairlines between them.
/// The sub-line is `[sub] · target X<u>`, or for screen time `limit Xh · cost $X` (V2 `ciNum`).
struct FlowNumRows: View {
    let fields: [FlowField]
    let day: String
    @Environment(Store.self) private var store
    var body: some View {
        FlowRowsCard {
            ForEach(Array(fields.enumerated()), id: \.element.id) { i, f in
                if i > 0 { FlowDivider() }
                FlowNumRow(title: f.t, sub: sub(f), day: day, field: f.k, step: f.step)
            }
        }
    }
    private func sub(_ f: FlowField) -> String {
        let d = store.day(day), tg = store.setting(f.k)
        let target = f.k == "scr" ? "limit \(flowNum(store.screenLimit(d)))h" : (tg != 0 ? "target \(flowNum(tg))\(f.u)" : "")
        let cost = f.k == "scr" && d.n("scr") > 0 ? "cost " + store.money(d.n("scr") * store.setting("rate")) : ""
        return [f.sub ?? "", target, cost].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// "HH:MM" time row bound to one day field. Empty until set.
struct FlowTimeField: View {
    let title: String
    let day: String
    let field: String
    /// Value written when an empty field is tapped (then adjustable).
    let fallback: String
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui

    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.body)
            Spacer(minLength: 4)
            if let v = store.str(day, field), let m = Dates.minutes(v) {
                DatePicker("", selection: Binding(get: { date(m) }, set: { ui.tapped(); store.setStr(day, field, flowHHMM($0)) }),
                           displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                Button { Haptic.tap(); ui.tapped(); store.setValue(day, field, nil) } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 18)).foregroundStyle(T.dim)
                        .frame(width: 32, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear \(title)")
            } else {
                Button { Haptic.tap(); ui.tapped(); store.setStr(day, field, fallback) } label: {
                    Text("Set").font(.system(.body, weight: .regular)).foregroundStyle(T.accent)
                        .padding(.horizontal, 14).frame(minHeight: 36)
                        .background(T.surface2, in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Set \(title)")
            }
        }
        .padding(.vertical, 6)
        .frame(minHeight: 56)
    }

    private func date(_ m: Int) -> Date {
        Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
    }
}

/// Workout switch + "How long?" chips (check-in step 5).
struct FlowWorkoutBlock: View {
    let day: String
    var toggleTitle = "Worked out today"
    @Environment(Store.self) private var store
    @Environment(AppUI.self) private var ui
    var body: some View {
        let d = store.day(day)
        FlowRowsCard {
            Toggle(toggleTitle, isOn: Binding(get: { d.n("wo") >= 1 }, set: { _ in
                Haptic.tap(); ui.tapped(); store.flowToggleWorkout(day)
            }))
            .font(.body)
            .tint(T.good)
            .frame(minHeight: 52)
            FlowDivider()
            VStack(alignment: .leading, spacing: 10) {
                Text("How long?").font(.footnote).foregroundStyle(T.muted)
                FlowWrap(spacing: 8) {
                    ForEach(FLOW_WO_MINS, id: \.0) { m in
                        FlowChip(title: m.1, on: d.n("woMin") == Double(m.0)) {
                            ui.tapped(); store.flowSetWorkoutMinutes(day, m.0)
                        }
                    }
                }
            }
            .padding(.vertical, 14)
        }
    }
}

/// V2 `breakdown(k)` (§4.1.4): one row per score part, the day level, the routine footer.
struct FlowBreakdown: View {
    let dayKey: String
    @Environment(Store.self) private var store
    var body: some View {
        let d = store.day(dayKey), sc = store.score(dayKey) ?? 0, keep = store.keep
        let blocks = d["blocks"]?.object ?? [:]
        let done = FLOW_BLOCK_IDS.filter { blocks[$0]?.string == "done" }.count
        VStack(alignment: .leading, spacing: 14) {
            ForEach(SCORE_PARTS) { c in
                let p = store.part(c, d)
                row(c.title,
                    c.pen ? (p.got < 0 ? "−\(flowNum(c.pts))" : "0") + " penalty" : "\(flowNum(p.got)) / \(flowNum(c.pts))",
                    store.why(c.id, d), p.r)
            }
            row("Day level", tierName(sc),
                Double(sc) >= keep ? "Productive or better: streak kept" : "Need \(flowNum(keep - Double(sc))) more points for a productive day",
                keep > 0 ? min(1, Double(sc) / keep) : 1)
            FlowNote("Routine checklist: \(done) of \(FLOW_BLOCK_IDS.count) blocks. It keeps your day on track but adds no points. Only output scores.")
        }
    }
    private func row(_ name: String, _ value: String, _ why: String, _ r: Double) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(.system(.subheadline, weight: .semibold))
                Spacer(minLength: 8)
                Text(value).font(.system(.subheadline, weight: .semibold).monospacedDigit())
            }
            Text(why).font(.footnote).foregroundStyle(T.muted).fixedSize(horizontal: false, vertical: true)
            Bar(value: r, color: r >= 1 ? T.good : T.accent, height: 5)
        }
    }
}

/// A titled group: headline outside, content in a grey card.
struct FlowGroup<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 10) { content }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
        }
    }
}

/// Monster HP bar: flat red fill on a grey track.
struct FlowHPBar: View {
    var value: Double
    var height: CGFloat = 6
    var body: some View { Bar(value: value, color: T.bad, height: height) }
}

// MARK: - Mini player (running timers above the tab bar)

/// A compact "now playing" capsule like Music / Clock: blurred grey background, an icon, a title
/// and sub-line, a live time and one control. Tapping the bar (not the control) runs `onTap`.
struct FlowMiniPlayer<Icon: View, Control: View>: View {
    let title: String
    let subtitle: String
    let time: String
    var timeColor: Color = T.fg
    var onTap: (() -> Void)? = nil
    @ViewBuilder var icon: Icon
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 12) {
            icon.frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(.subheadline, weight: .semibold)).foregroundStyle(T.fg).lineLimit(1)
                Text(subtitle).font(.caption).foregroundStyle(T.muted).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(time)
                .font(T.number(20).monospacedDigit())
                .foregroundStyle(timeColor)
                .lineLimit(1)
                .fixedSize()
            control
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .frame(height: 56)
        // Neutral grey over a blur: content scrolling underneath softens but never tints it.
        .background(T.surface2.opacity(0.86), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .environment(\.colorScheme, .dark)
        .shadow(color: .black.opacity(0.35), radius: 14, y: 4)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onTapGesture { if let onTap { Haptic.tap(); onTap() } }
    }
}

/// The one control of a mini player: a plain symbol with a 44 pt hit area.
struct FlowMiniControl: View {
    let symbol: String
    let label: String
    let action: () -> Void
    var body: some View {
        Button { Haptic.tap(); action() } label: {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(T.fg)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(FlowPress())
        .accessibilityLabel(label)
    }
}

/// SF Symbol for a focus category.
func flowFocusSymbol(_ id: String) -> String {
    switch id {
    case "brand": "megaphone.fill"
    case "skill": "book.fill"
    case "build": "hammer.fill"
    default: "desktopcomputer"
    }
}

extension AppUI {
    /// A win that is not a big one: success haptic + toast, no confetti (docs/DESIGN.md).
    func flowWin(_ msg: String) {
        Haptic.success()
        show(msg)
    }
}
