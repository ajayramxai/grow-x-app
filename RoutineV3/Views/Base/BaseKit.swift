import SwiftUI
import UIKit

// Building blocks shared by the Base tab and its sub-pages (Trophies, Wealth, Targets and backup).
// Everything here is prefixed `Base`/`base` so it never collides with other tabs.

// MARK: - Number formats (V2 §0.2)

/// JS-style number text: 27.7 -> "27.7", 3.0 -> "3".
func baseJS(_ v: Double) -> String {
    guard v.isFinite else { return "0" }
    return v == v.rounded() && abs(v) < 1e15 ? String(Int(v)) : String(v)
}

/// V2 `lakh`: ₹2.8Cr, ₹27.7L, ₹45k, ₹900. nil -> "–".
func baseLakh(_ v: Double?) -> String {
    guard let v else { return "–" }
    let a = abs(v), sign = v < 0 ? "−" : ""
    let body: String
    if a >= 1e7 { body = baseJS(r1(a / 1e7)) + "Cr" }
    else if a >= 1e5 { body = baseJS((a / 1e4).rounded() / 10) + "L" }
    else if a >= 1e3 { body = baseJS((a / 1e3).rounded()) + "k" }
    else { body = baseJS(a.rounded()) }
    return sign + "₹" + body
}

/// V2 `usdK`: $1.4k, −$300.
func baseUsdK(_ v: Double) -> String {
    let a = abs(v)
    return (v < 0 ? "−" : "") + "$" + (a >= 1000 ? baseJS(r1(a / 1000)) + "k" : baseJS(a.rounded()))
}

private let baseUSFormatter: NumberFormatter = {
    let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = Locale(identifier: "en_US"); f.maximumFractionDigits = 0
    return f
}()
private let baseINFormatter: NumberFormatter = {
    let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = Locale(identifier: "en_IN"); f.maximumFractionDigits = 0
    return f
}()

/// V2 `usd`: "$1,250" (income is always USD, whatever the Currency setting).
func baseUsd(_ v: Double) -> String { "$" + (baseUSFormatter.string(from: NSNumber(value: v.rounded())) ?? baseJS(v.rounded())) }
/// V2 `inr_`: "₹1,23,456" with Indian grouping.
func baseInr(_ v: Double) -> String { "₹" + (baseINFormatter.string(from: NSNumber(value: v.rounded())) ?? baseJS(v.rounded())) }

/// Parses a typed number. Accepts "1,250", "65,5" (comma decimal) and stray currency signs. nil when empty or invalid.
func baseParse(_ text: String) -> Double? {
    var t = text.trimmingCharacters(in: .whitespaces)
        .replacingOccurrences(of: "₹", with: "").replacingOccurrences(of: "$", with: "")
        .replacingOccurrences(of: " ", with: "")
    if t.contains(",") { t = t.contains(".") ? t.replacingOccurrences(of: ",", with: "") : t.replacingOccurrences(of: ",", with: ".") }
    guard !t.isEmpty, let v = Double(t), v.isFinite else { return nil }
    return v
}

/// V2 `niceStep`: a round grid step giving about four lines up to `m`.
func baseNiceStep(_ m: Double) -> Double {
    let r = m / 4, p = pow(10, floor(log10(r > 0 ? r : 1))), n = r / p
    return (n <= 1 ? 1 : n <= 2 ? 2 : n <= 5 ? 5 : 10) * p
}

// MARK: - Month helpers ("YYYY-MM")

func baseYmAdd(_ ym: String, _ n: Int) -> String {
    let p = ym.split(separator: "-").compactMap { Int($0) }
    guard p.count >= 2 else { return ym }
    let t = p[0] * 12 + (p[1] - 1) + n
    return String(format: "%04d-%02d", t / 12, t % 12 + 1)
}
/// Last day key of a month, e.g. "2026-11-30".
func baseMonthEnd(_ ym: String) -> String { ym + String(format: "-%02d", daysInMonth(ym)) }
/// "Oct '26"
func baseYmShort(_ ym: String) -> String { Dates.monthShort(ym) + " '" + String(ym.prefix(4).suffix(2)) }

// MARK: - Card, section header, cells

/// A Base card: grey surface, continuous corners, no outline. `tinted` is kept for call sites
/// from V2's Targets look; it no longer changes anything.
struct BaseCard<Content: View>: View {
    var tinted = false
    var padding: CGFloat = 16
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
    }
}

/// A heading inside a card: headline title, short muted label on the right.
struct BaseSec: View {
    let title: String
    var right: String = ""
    var titleColor: Color = T.fg
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.headline).foregroundStyle(titleColor)
                .lineLimit(1).minimumScaleFactor(0.8).layoutPriority(1)
            Spacer(minLength: 4)
            if !right.isEmpty {
                Text(right).font(.footnote).foregroundStyle(T.muted).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            }
        }
    }
}

/// A page section: title above (iOS style, title3 bold) with an optional muted label, content under it.
struct BaseSection<Content: View>: View {
    let title: String
    var detail: String? = nil
    @ViewBuilder var content: Content
    init(_ title: String, detail: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.detail = detail
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: title) {
                if let detail, !detail.isEmpty {
                    Text(detail).font(.footnote).foregroundStyle(T.muted).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.75)
                }
            }
            content
        }
    }
}

/// Record cell: small label, big rounded value, optional note line. Sits on a card (surface 2).
struct BaseCell: View {
    let label: String
    let value: String
    var note: String? = nil
    var noteColor: Color = T.muted
    var noteBold = false
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(.footnote, weight: .semibold))
                .foregroundStyle(T.muted).lineLimit(1).minimumScaleFactor(0.75)
            Text(value).font(T.number(20)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                .contentTransition(.numericText())
            if let note, !note.isEmpty {
                Text(note).font(.system(.caption, weight: noteBold ? .semibold : .regular))
                    .foregroundStyle(noteColor).monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 10).padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(T.surface2, in: RoundedRectangle(cornerRadius: T.radiusSmall, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Equal-height grid (CSS grid rows stretch their cells): `columns` per row, 8 pt gaps.
struct BaseGrid<Item, Cell: View>: View {
    let items: [Item]
    var columns = 2
    var spacing: CGFloat = 8
    @ViewBuilder let cell: (Item) -> Cell
    var body: some View {
        let rows = stride(from: 0, to: items.count, by: columns).map { Array(items[$0..<min($0 + columns, items.count)]) }
        Grid(horizontalSpacing: spacing, verticalSpacing: spacing) {
            ForEach(rows.indices, id: \.self) { r in
                GridRow {
                    ForEach(rows[r].indices, id: \.self) { i in
                        cell(rows[r][i]).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    ForEach(0..<(columns - rows[r].count), id: \.self) { _ in Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]) }
                }
            }
        }
    }
}

/// Thin progress bar with a custom track (V2 `.bar`).
struct BaseBar: View {
    var value: Double
    var color: Color = T.accent
    var track: Color = T.surface2
    var height: CGFloat = 8
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(color).frame(width: max(0, min(1, value.isFinite ? value : 0)) * g.size.width)
            }
        }
        .frame(height: height)
        .animation(.easeOut(duration: 0.5), value: value)
    }
}

/// Wrapping row (V2 `flex-wrap`), used for chips, legends, buttons and the medal shelf.
struct BaseFlow: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let limit = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        let rows = arrange(subviews, maxWidth: limit ?? .infinity)
        let h = rows.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(0, rows.count - 1))
        let w = rows.map(\.width).max() ?? 0
        return CGSize(width: limit ?? w, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, maxWidth: bounds.width) {
            var x = bounds.minX
            for i in row.items {
                let sz = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y + (row.height - sz.height) / 2), proposal: ProposedViewSize(sz))
                x += sz.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }
    private func arrange(_ subviews: Subviews, maxWidth: CGFloat) -> [Row] {
        var rows: [Row] = [], cur = Row()
        for i in subviews.indices {
            let sz = subviews[i].sizeThatFits(.unspecified)
            let add = cur.items.isEmpty ? sz.width : cur.width + spacing + sz.width
            if !cur.items.isEmpty && add > maxWidth { rows.append(cur); cur = Row() }
            cur.width = cur.items.isEmpty ? sz.width : cur.width + spacing + sz.width
            cur.height = max(cur.height, sz.height)
            cur.items.append(i)
        }
        if !cur.items.isEmpty { rows.append(cur) }
        return rows
    }
}

/// Chart legend: small rounded squares + labels, wrapping.
struct BaseLegend: View {
    let items: [(String, Color)]
    var body: some View {
        BaseFlow(spacing: 14, lineSpacing: 6) {
            ForEach(items.indices, id: \.self) { i in
                HStack(spacing: 6) {
                    Circle().fill(items[i].1).frame(width: 8, height: 8)
                    Text(items[i].0).font(.caption).foregroundStyle(T.muted)
                }
            }
        }
    }
}

/// Chart callout (V2 `.ctip`), same look as the Stats callout: a frosted card, the first line
/// semibold, white text, no border, a soft shadow.
struct BaseTip: View {
    let lines: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(lines.indices, id: \.self) { i in
                Text(lines[i])
                    .font(i == 0 ? .system(.footnote, weight: .semibold) : .footnote)
                    .foregroundStyle(i == 0 ? T.fg : T.fg.opacity(0.82))
                    .monospacedDigit()
                    .padding(.bottom, i == 0 ? 1 : 0)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .frame(maxWidth: 220, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: T.radiusSmall, style: .continuous))
        .environment(\.colorScheme, .dark)
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        .fixedSize()
    }
}

/// Summary banner without a ring (V2 §8.5, Targets variant): a plain card with a muted kicker,
/// a bold title and one muted note. `color` is kept for call sites; the card is no longer tinted.
struct BaseBanner: View {
    let color: Color
    let kicker: String
    let title: String
    let note: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(kicker).font(.system(.footnote, weight: .semibold)).foregroundStyle(T.muted)
            Text(title).font(.system(.title3, weight: .bold)).fixedSize(horizontal: false, vertical: true)
            Text(note).font(.footnote).foregroundStyle(T.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
    }
}

// MARK: - Medal icon (V2 §8.6, MEDAL svg)

/// Ribbon trapezoid on top, a ring below, a small filled star inside. Uses the foreground colour.
struct BaseMedal: View {
    var size: CGFloat = 22
    var body: some View {
        Canvas { ctx, sz in
            let s = min(sz.width, sz.height) / 24
            ctx.scaleBy(x: s, y: s)
            var ribbon = Path()
            ribbon.move(to: CGPoint(x: 8, y: 3)); ribbon.addLine(to: CGPoint(x: 16, y: 3))
            ribbon.addLine(to: CGPoint(x: 14, y: 9)); ribbon.addLine(to: CGPoint(x: 10, y: 9)); ribbon.closeSubpath()
            let stroke = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
            ctx.stroke(ribbon, with: .foreground, style: stroke)
            ctx.stroke(Path(ellipseIn: CGRect(x: 6, y: 9, width: 12, height: 12)), with: .foreground, style: stroke)
            // M12 12.2l.9 1.9 2 .2-1.5 1.4.4 2-1.8-1-1.8 1 .4-2-1.5-1.4 2-.2z
            let pts: [(CGFloat, CGFloat)] = [(12, 12.2), (12.9, 14.1), (14.9, 14.3), (13.4, 15.7), (13.8, 17.7), (12, 16.7),
                                             (10.2, 17.7), (10.6, 15.7), (9.1, 14.3), (11.1, 14.1)]
            var star = Path()
            star.move(to: CGPoint(x: pts[0].0, y: pts[0].1))
            for p in pts.dropFirst() { star.addLine(to: CGPoint(x: p.0, y: p.1)) }
            star.closeSubpath()
            ctx.fill(star, with: .foreground)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Buttons

/// V2 `.btn` / `.btn.pri`: accent fill for the primary action, grey fill otherwise. No outline.
struct BaseButtonStyle: ButtonStyle {
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.subheadline, weight: .semibold))
            .foregroundStyle(primary ? T.accentInk : T.fg)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(primary ? T.accent : (configuration.isPressed ? T.surface3 : T.surface2),
                        in: RoundedRectangle(cornerRadius: T.radiusSmall, style: .continuous))
            .opacity(configuration.isPressed && primary ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

/// Whole-card buttons: a light press feedback, no tint.
struct BasePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed ? 0.99 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Filter chip (DESIGN.md): selected = white fill + black text, otherwise grey fill + white text.
struct BaseChip: View {
    let title: String
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button {
            Haptic.tap()
            action()
        } label: {
            Text(title)
                .font(.system(.subheadline, weight: on ? .semibold : .medium))
                .monospacedDigit()
                .foregroundStyle(on ? Color.black : T.fg)
                .padding(.horizontal, 14)
                .frame(minHeight: 34)
                .background(on ? T.fg : T.surface2, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Page scaffold

/// Scrolling page used by the Base sub-pages: a system navigation title (large by default) and
/// the sections 24 pt apart. Adds a "Done" button above the number keyboard.
struct BaseScroll<Content: View>: View {
    let title: String
    var large = true
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 32)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(T.bg)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(large ? .large : .inline)
        .modifier(BaseKeyboardDone())
    }
}

/// "Done" above the number keyboard (commits the focused field through its focus-loss handler).
struct BaseKeyboardDone: ViewModifier {
    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { baseEndEditing() }.font(.system(.body, weight: .semibold)).foregroundStyle(T.accent)
            }
        }
    }
}

/// Dismisses the keyboard (commits the focused field through its focus-loss handler).
func baseEndEditing() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}
