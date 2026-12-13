import SwiftUI
import Observation
import UIKit

// Building blocks shared by the three Goals sub-views (Business, Brand, Fitness).
// Everything is prefixed `Goals` so nothing collides with other tabs' helpers.

// MARK: - State that outlives the view

/// V2 keeps `logKey` (the one day that Business "Production", Brand and Fitness all edit) and
/// `bizYm` (the Business month) for the whole session, so moving the day on one page moves it
/// on all three, and switching tabs does not reset them.
@Observable
final class GoalsState {
    static let shared = GoalsState()
    var logKey = Dates.todayKey()
    var bizYm = String(Dates.todayKey().prefix(7))
    /// App day the two values above were set for. V2 resets them on load; a native app can stay
    /// open for days, so they snap back to today once the 4 AM day rolls over.
    private var anchor = Dates.todayKey()

    func rollOverIfNeeded() {
        let t = Dates.todayKey()
        guard t != anchor else { return }
        anchor = t
        logKey = t
        bizYm = String(t.prefix(7))
    }
}

// MARK: - Fixed lists (§3.6)

enum GoalsLists {
    static let incomeSources = ["Video editing", "Social media management", "Content marketing", "AI & automation",
                                "Consulting", "Investment returns", "Other income"]
    static let expenseCats = ["Editors", "Software & tools", "Ads & marketing", "Equipment", "Other"]
    static let workoutTypes = ["Push", "Pull", "Legs", "Upper", "Lower", "Full body", "Cardio"]
    static let woMins: [(m: Double, t: String)] = [(15, "15 min"), (30, "30 min"), (45, "45 min"), (60, "1 hr"), (90, "1.5 hr")]
    /// "Where the money came from" colours, cycled.
    static let sourceColors: [Color] = [T.good, T.grow, T.brand, T.accent, Color(hex: 0xC9A7FF), T.warn, T.muted]
    /// First month the Business view can show (first `HIST` month).
    static let firstYm = HIST.keys.min() ?? "2025-01"
}

// MARK: - Formats (§0.2)

enum GoalsFmt {
    private static func grouped(_ v: Double, _ locale: String) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: locale)
        f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: v)) ?? String(Int(v))
    }
    /// "$1,250"
    static func usd(_ v: Double) -> String { "$" + grouped(v.rounded(), "en_US") }
    /// "₹1,23,456"
    static func inr(_ v: Double) -> String { "₹" + grouped(v.rounded(), "en_IN") }
    /// "−$120" or "$120"
    static func signedUSD(_ v: Double) -> String { (v.rounded() < 0 ? "−" : "") + usd(abs(v)) }
    /// Chart axis money: "$800", "$1.5k"
    static func usdK(_ v: Double) -> String {
        let a = abs(v)
        return (v < 0 ? "−" : "") + "$" + (a >= 1000 ? fmtNum(r1(a / 1000)) + "k" : String(Int(a.rounded())))
    }
    /// Followers: "8,420", "12.3k", "1.2M"
    static func fmtN(_ v: Double) -> String {
        if v >= 1e6 { return fmtNum((v / 1e5).rounded() / 10) + "M" }
        if v >= 1e4 { return fmtNum((v / 100).rounded() / 10) + "k" }
        return grouped(v.rounded(), "en_US")
    }
    /// Follower delta (V2 `dlt`): "+120", "−3", or "–" when either side is unknown.
    static func dlt(_ a: Double?, _ b: Double?) -> String {
        guard let a, let b else { return "–" }
        return (a - b >= 0 ? "+" : "") + fmtN(a - b).replacingOccurrences(of: "-", with: "−")
    }
    /// "+1.2K" / "−300"
    static func signedK(_ v: Double) -> String { (v < 0 ? "−" : "+") + kfmt(abs(v)) }
    /// Chart grid step (V2 `niceStep`).
    static func niceStep(_ m: Double) -> Double {
        let r = m / 4
        let p = pow(10, floor(log10(r > 0 ? r : 1)))
        let n = r / p
        return (n <= 1 ? 1 : n <= 2 ? 2 : n <= 5 ? 5 : 10) * p
    }
    /// "2026-12" + n months
    static func ymAdd(_ ym: String, _ n: Int) -> String {
        let p = ym.split(separator: "-").compactMap { Int($0) }
        guard p.count >= 2 else { return ym }
        let total = p[0] * 12 + (p[1] - 1) + n
        return String(format: "%04d-%02d", total / 12, total % 12 + 1)
    }
    /// "9 Dec"
    static func dayMon(_ k: String) -> String { "\(Int(k.suffix(2)) ?? 1) " + Dates.monthShort(k) }
    /// "Nov 1"
    static func monDay(_ k: String) -> String { Dates.monthShort(k) + " \(Int(k.suffix(2)) ?? 1)" }
    /// Setting value with a fallback for 0 / missing (JS `+S.set.x||d`).
    static func nz(_ v: Double, _ d: Double) -> Double { v == 0 ? d : v }
    static func plural(_ n: Int, _ one: String, _ many: String) -> String { n == 1 ? one : many }
    /// Money entry id, same shape as V2: base-36 epoch ms + 4 random base-36 characters.
    static func newId() -> String {
        let ms = Int64(Date().timeIntervalSince1970 * 1000)
        let chars = Array("0123456789abcdefghijklmnopqrstuvwxyz")
        return String(ms, radix: 36) + String((0..<4).map { _ in chars.randomElement()! })
    }
}

/// "Tue 9 Dec" (sentence-case `Dates.nice`).
func goalsNice(_ k: String) -> String { Dates.nice(k).capitalized }

/// Ends editing in whatever text field has focus (commits it).
func goalsEndEditing() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

// MARK: - Store helpers used by Goals

extension Store {
    /// Days of a month up to today (empty for a future month).
    func goalsMonthKeys(_ ym: String) -> [String] {
        let t = Dates.todayKey(), a = ym + "-01"
        guard a <= t else { return [] }
        let e = ym + String(format: "-%02d", daysInMonth(ym))
        return rangeKeys(a, min(e, t))
    }
    func goalsDidWo(_ k: String) -> Bool { (num(k, "wo") ?? 0) >= 1 }
    func goalsSum(_ keys: [String], _ f: String) -> Double { keys.reduce(0) { $0 + (num($1, f) ?? 0) } }
    func goalsHero(_ id: String) -> HeroStat? { heroStats().first { $0.id == id } }

    /// Writes `soc[p][f]` (followers `f` or reach `r`); nil deletes, empty objects are removed.
    func goalsSetSoc(_ k: String, _ p: String, _ f: String, _ v: Double?) {
        var soc = value(k, "soc")?.object ?? [:]
        var po = soc[p]?.object ?? [:]
        po[f] = v.map { .number($0) }
        soc[p] = po.isEmpty ? nil : .object(po)
        setValue(k, "soc", soc.isEmpty ? nil : .object(soc))
    }

    /// Marks / clears the hidden `train` routine block (only cleared when it was "done").
    func goalsSetTrain(_ k: String, _ on: Bool) {
        var b = value(k, "blocks")?.object ?? [:]
        if on { b["train"] = .string("done") } else if b["train"]?.string == "done" { b["train"] = nil } else { return }
        setValue(k, "blocks", .object(b))
    }
    /// V2 `toggleWo` (check-in / attack / journey semantics).
    func goalsToggleWo(_ k: String) {
        if goalsDidWo(k) {
            setNum(k, "wo", 0); setValue(k, "woMin", nil); goalsSetTrain(k, false)
        } else {
            setNum(k, "wo", 1); goalsSetTrain(k, true)
        }
    }
    /// V2 `setWoMin`: tapping the selected length clears it; any other length also marks the workout done.
    func goalsSetWoMin(_ k: String, _ m: Double) {
        if num(k, "woMin") == m { setValue(k, "woMin", nil); return }
        setNum(k, "woMin", m); setNum(k, "wo", 1); goalsSetTrain(k, true)
    }

    /// `fol(p, day)` for each day (ascending), in one pass over the logged days.
    func goalsFolSeries(_ p: String, _ days: [String]) -> [Double?] {
        let keys = loggedKeys
        var i = 0
        var last: Double?
        var out: [Double?] = []
        for d in days {
            while i < keys.count && keys[i] <= d {
                if let o = data.days[keys[i]]?["soc"]?[p]?.object, o.has("f") { last = o.n("f") }
                i += 1
            }
            out.append(last)
        }
        return out
    }
}

// MARK: - Cards and rows

/// Goals card: the shared grey `Card` look (surface, continuous corners, no outline).
struct GoalsCard<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
    }
}

/// A section: iOS-style title outside the card (with an optional short trailing note), then the card.
struct GoalsSection<Content: View>: View {
    let title: String
    var trailing: String? = nil
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: title) {
                if let trailing {
                    Text(trailing).font(.subheadline).foregroundStyle(T.muted).monospacedDigit()
                }
            }
            GoalsCard(spacing: spacing) { content }
        }
    }
}

/// Hairline between rows inside a card.
struct GoalsSeparator: View {
    var body: some View { Rectangle().fill(T.line).frame(height: 0.5) }
}

/// Short muted line under a card (footnote).
struct GoalsFootnote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.footnote).foregroundStyle(T.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Round chevron button used by the day and month navs (44 pt tap target).
struct GoalsNavButton: View {
    let symbol: String
    var enabled = true
    var label = ""
    let action: () -> Void
    var body: some View {
        Button {
            Haptic.tap()
            goalsEndEditing()
            action()
        } label: {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(T.fg)
                .frame(width: 36, height: 36)
                .background(T.surface2, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(label)
    }
}

/// Day nav for the shared `logKey` (§1.5): "Today" / "Yesterday" / "Tue 8 Dec" plus a page sub-label.
/// Next stops at today; Prev stops at START_DAY (daily tracking starts there, older days are history).
/// A past day shows its sub-label in the accent, so it is clear an older day is being edited.
struct GoalsDayNav: View {
    @Binding var dayKey: String
    let sub: String
    var body: some View {
        let t = Dates.todayKey()
        let past = dayKey < t
        let title = dayKey == t ? "Today" : dayKey == Dates.add(t, -1) ? "Yesterday" : goalsNice(dayKey)
        HStack(spacing: 4) {
            GoalsNavButton(symbol: "chevron.left", enabled: dayKey > START_DAY, label: "Previous day") {
                dayKey = max(START_DAY, Dates.add(dayKey, -1))
            }
            Spacer(minLength: 4)
            VStack(spacing: 2) {
                Text(title).font(.headline).lineLimit(1)
                    .contentTransition(.numericText())
                Text(past ? "Past day · " + sub : sub)
                    .font(.footnote)
                    .foregroundStyle(past ? T.accent : T.muted)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            GoalsNavButton(symbol: "chevron.right", enabled: past, label: "Next day") {
                dayKey = min(t, Dates.add(dayKey, 1))
            }
        }
        .padding(.horizontal, -6)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: dayKey)
    }
}

/// KPI tile: grey card, muted label, big rounded figure.
struct GoalsKpiTile: View {
    let label: String
    let value: String
    var sub: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption).foregroundStyle(T.muted)
                .lineLimit(2, reservesSpace: true)       // keeps the values on one baseline
                .minimumScaleFactor(0.85)
            Text(value).font(T.number(22)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.5)
                .contentTransition(.numericText())
            if let sub { Text(sub).font(.caption2).foregroundStyle(T.muted).lineLimit(1) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(T.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Coloured dot + text, for chart legends.
struct GoalsLegendItem: View {
    let color: Color
    let text: String
    var square = false
    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: square ? 2 : 4, style: .continuous).fill(color).frame(width: 8, height: 8)
            Text(text).font(.caption).foregroundStyle(T.muted)
        }
    }
}

/// Filter chip: capsule, selected = white fill with black text, otherwise grey with white text.
struct GoalsChip: View {
    let title: String
    var on: Bool
    let action: () -> Void
    var body: some View {
        Button { Haptic.tap(); action() } label: {
            Text(title)
                .font(.system(.subheadline, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? Color.black : T.fg)
                .padding(.horizontal, 14)
                .frame(minHeight: 34)
                .background(on ? T.fg : T.surface2, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: on)
    }
}

// MARK: - Summary banner (§8.5)

struct GoalsBannerStat: Identifiable {
    var id: String { label }
    let label: String
    let value: String
    var sub: String? = nil
    var subTone: Color? = nil
}

struct GoalsBannerAction: Identifiable {
    var id: String { title }
    let title: String
    var primary = false
    let run: () -> Void
}

/// Health-style summary card: progress ring + headline figure, level bar, one note line, a row
/// of stat columns, an optional extra block and up to two actions. The ring fills in the accent
/// and turns green once the goal is reached; `color` only tints the small icon by the kicker.
struct GoalsBanner<Extra: View>: View {
    var icon: String = "target"
    let color: Color
    let p: Double
    let big: String
    var small: String? = nil
    let kicker: String
    let title: String
    var titleSmall: String? = nil
    var level: Store.HeroStat? = nil
    let note: String
    let stats: [GoalsBannerStat]
    var actions: [GoalsBannerAction] = []
    @ViewBuilder var extra: Extra

    var body: some View {
        GoalsCard(spacing: 14) {
            HStack(alignment: .center, spacing: 16) {
                ring
                info
            }
            Text(note)
                .font(.subheadline).foregroundStyle(T.muted)
                .fixedSize(horizontal: false, vertical: true)
            if !stats.isEmpty { statRow }
            extra
            if !actions.isEmpty {
                HStack(spacing: 8) {
                    ForEach(actions) { a in
                        Button(a.title) { Haptic.tap(); a.run() }
                            .buttonStyle(GoalsSmallButtonStyle(primary: a.primary))
                    }
                }
            }
        }
    }

    private var ring: some View {
        ProgressRing(p: p, color: p >= 1 ? T.good : T.accent, lineWidth: 10) {
            VStack(spacing: 0) {
                Text(big).font(T.number(20, .bold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.55)
                    .contentTransition(.numericText())
                if let small {
                    Text(small).font(.caption2).foregroundStyle(T.muted)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .padding(.horizontal, 12)
        }
        .frame(width: 92, height: 92)
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(color)
                Text(kicker).foregroundStyle(T.muted)
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
            .font(.system(.footnote, weight: .semibold))
            titleText.lineLimit(1).minimumScaleFactor(0.55)
            if let level {
                HStack(spacing: 8) {
                    Text("\(level.name) · level \(level.lv)")
                        .font(.caption).foregroundStyle(T.muted).fixedSize()
                    Bar(value: level.p, color: T.accent, height: 4)
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var titleText: Text {
        let main = Text(title).font(T.number(32, .bold))
        guard let titleSmall else { return main }
        return main + Text(" " + titleSmall).font(.subheadline).foregroundStyle(T.muted)
    }

    /// Stat columns split by hairlines (Apple Fitness summary style).
    private var statRow: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(stats.enumerated()), id: \.element.id) { i, s in
                if i > 0 { Rectangle().fill(T.line).frame(width: 0.5).padding(.horizontal, 10) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.label).font(.caption).foregroundStyle(T.muted)
                        .lineLimit(1).minimumScaleFactor(0.75)
                    Text(s.value).font(T.number(19)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.55)
                        .contentTransition(.numericText())
                    if let sub = s.sub {
                        Text(sub).font(.caption2).foregroundStyle(s.subTone ?? T.muted)
                            .lineLimit(1).minimumScaleFactor(0.75)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 12)
        .overlay(alignment: .top) { GoalsSeparator() }
    }
}

// MARK: - Inputs and buttons

/// Numeric text field bound to one stored value. Commits on Return / focus loss (V2 `change`):
/// empty = nil (delete). The day key is captured when editing starts, so a value typed for one
/// day is never written to another if the day changes mid-edit. Only text the user actually
/// typed is written, so a quick-add tapped while the field has focus is not overwritten.
struct GoalsNumField: View {
    let key: String
    let value: Double?
    var placeholder = "–"
    var width: CGFloat? = nil
    var focusTick = 0
    /// Return false to reject the input; the field then shows the stored value again.
    let onCommit: (_ key: String, _ value: Double?) -> Bool

    @State private var text = ""
    /// Day being edited (set on focus) and the text it started with.
    @State private var editKey: String?
    @State private var startText = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(placeholder, text: $text)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.center)
            .font(.system(.body, design: .rounded, weight: .semibold).monospacedDigit())
            .padding(.horizontal, 8)
            .frame(width: width, height: 40)
            .frame(maxWidth: width == nil ? .infinity : nil)
            .background(focused ? T.surface3 : T.surface2,
                        in: RoundedRectangle(cornerRadius: T.radiusSmall, style: .continuous))
            .focused($focused)
            .onSubmit { focused = false }
            .onAppear { text = Self.fmt(value) }
            .onChange(of: value) { _, v in
                if !focused {
                    text = Self.fmt(v)
                } else if text == startText {          // focused but untouched: follow the store
                    text = Self.fmt(v)
                    startText = text
                }
            }
            .onChange(of: key) { _, _ in if !focused { text = Self.fmt(value) } }
            .onChange(of: focused) { _, f in
                if f { editKey = key; startText = text } else { commit() }
            }
            .onChange(of: focusTick) { _, _ in focused = true }
            .onDisappear { commit() }                  // tab or sub-view switched mid-edit
    }

    private func commit() {
        guard let k = editKey else { return }
        editKey = nil
        guard text != startText else { text = Self.fmt(value); return }      // nothing typed
        let t = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        let new: Double? = t.isEmpty ? nil : Double(t).map { max(0, $0) }
        if !t.isEmpty && new == nil { text = Self.fmt(value); return }      // not a number
        if k == key && new == value { return }                                  // same value
        if !onCommit(k, new) || k != key { text = Self.fmt(value) }
    }

    static func fmt(_ v: Double?) -> String { v.map(fmtPlain) ?? "" }
}

/// One Settings-style row inside a card: label on the left, control on the right, 44 pt high.
struct GoalsFormRow<Control: View>: View {
    let label: String
    @ViewBuilder var control: Control
    var body: some View {
        HStack(spacing: 12) {
            Text(label).font(.body).foregroundStyle(T.fg).lineLimit(1)
            Spacer(minLength: 8)
            control
        }
        .frame(minHeight: 44)
    }
}

/// Small action button: 44 pt, full width of its slot. Primary = accent with black text.
struct GoalsSmallButtonStyle: ButtonStyle {
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.subheadline, weight: .semibold))
            .lineLimit(1).minimumScaleFactor(0.8)
            .foregroundStyle(primary ? T.accentInk : T.fg)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(primary ? T.accent : (configuration.isPressed ? T.surface3 : T.surface2),
                        in: RoundedRectangle(cornerRadius: T.radiusSmall, style: .continuous))
            .opacity(primary && configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

/// Quick-add pill (+250, +10g …): grey capsule, white text.
struct GoalsQuickButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.subheadline, design: .rounded, weight: .medium).monospacedDigit())
            .lineLimit(1).minimumScaleFactor(0.8)
            .foregroundStyle(T.fg)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(configuration.isPressed ? T.surface3 : T.surface2, in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

/// Adds a "Done" button above the decimal keyboard. Needs a NavigationStack ancestor.
struct GoalsKeyboardDone: ViewModifier {
    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { goalsEndEditing() }
                    .font(.system(.body, weight: .semibold))
                    .foregroundStyle(T.accent)
            }
        }
    }
}

/// Grouped-form look for the Goals sheets: black background, grey rows, thin separators.
struct GoalsFormLook: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(T.bg)
            .listSectionSpacing(20)
    }
}

extension View {
    /// Row look inside a Goals / Journey grouped form (apply to each Section).
    func goalsFormRows() -> some View {
        listRowBackground(T.surface).listRowSeparatorTint(T.line)
    }
}

// MARK: - Layout

/// Wrapping row (chips, legends).
struct GoalsFlow: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineH: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x > 0 && x + sz.width > maxW { y += lineH + lineSpacing; x = 0; lineH = 0 }
            x += sz.width + spacing
            lineH = max(lineH, sz.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + lineH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + sz.width > bounds.maxX { y += lineH + lineSpacing; x = bounds.minX; lineH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing
            lineH = max(lineH, sz.height)
        }
    }
}

// MARK: - Chart drawing helpers

extension GraphicsContext {
    /// 10 pt chart label (axis text).
    func goalsText(_ s: String, at p: CGPoint, anchor: UnitPoint = .center, size: CGFloat = 10,
                   color: Color = T.muted, bold: Bool = false) {
        draw(Text(s).font(.system(size: size, weight: bold ? .semibold : .regular).monospacedDigit()).foregroundStyle(color),
             at: p, anchor: anchor)
    }
    /// Thin grid line (0.5 pt by default).
    func goalsHLine(_ y: CGFloat, from x0: CGFloat, to x1: CGFloat, color: Color = T.line, dash: [CGFloat] = [], width: CGFloat = 0.5) {
        var p = Path()
        p.move(to: CGPoint(x: x0, y: y))
        p.addLine(to: CGPoint(x: x1, y: y))
        stroke(p, with: .color(color), style: StrokeStyle(lineWidth: width, dash: dash))
    }
    /// Bar from `top` down to `base` with rounded top corners (skipped when it has no height).
    func goalsBar(x: CGFloat, width: CGFloat, top: CGFloat, base: CGFloat, color: Color, radius: CGFloat = 3) {
        let h = base - top
        guard h > 0.5 else { return }
        let r = min(radius, h, width / 2)
        let rect = CGRect(x: x, y: top, width: width, height: h)
        fill(Path(roundedRect: rect, cornerRadii: RectangleCornerRadii(topLeading: r, bottomLeading: 0, bottomTrailing: 0, topTrailing: r),
                  style: .continuous),
             with: .color(color))
    }
    func goalsDot(_ p: CGPoint, r: CGFloat, color: Color) {
        fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(color))
    }
}
