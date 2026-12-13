import SwiftUI
import Charts

// The three Wealth charts (V2 §4.18). Tap a month or year for V2's tooltip; it hides after 4 s
// or on a second tap.

// MARK: - Shared chart pieces

private let baseAxisFont = Font.system(size: 10).monospacedDigit()

/// Y axis with grid lines at a nice step, labelled in lakh.
private func baseLakhAxis(_ ticks: [Double]) -> some AxisContent {
    AxisMarks(position: .leading, values: ticks) { v in
        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(T.line)
        AxisValueLabel { Text(baseLakh(v.as(Double.self) ?? 0)) }
            .font(baseAxisFont).foregroundStyle(T.muted)
    }
}

/// Grid top and ticks for values up to `top` (V2: `mx = ceil(mx/step)*step`).
private func baseScale(_ top: Double) -> (mx: Double, ticks: [Double]) {
    let raw = max(top, 1), st = baseNiceStep(raw), mx = (raw / st).rounded(.up) * st
    return (mx, Array(stride(from: 0, through: mx + st * 0.001, by: st)))
}

private extension View {
    /// Tap anywhere on the chart; reports the x position inside the plot area.
    func baseChartTap(_ handler: @escaping (ChartProxy, CGFloat) -> Void) -> some View {
        chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onTapGesture { loc in
                        let originX = proxy.plotFrame.map { geo[$0].origin.x } ?? 0
                        handler(proxy, loc.x - originX)
                    }
            }
        }
    }

    /// Clears a chart selection 4 s after it was made (V2 tooltip timeout).
    func baseAutoClear<V: Equatable>(_ sel: Binding<V?>) -> some View {
        task(id: sel.wrappedValue) {
            guard sel.wrappedValue != nil else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { sel.wrappedValue = nil }
        }
    }
}

private let baseTipPlacement = AnnotationOverflowResolution(x: .fit(to: .chart), y: .fit(to: .chart))

// MARK: - Net worth + investments

struct BaseNetWorthChart: View {
    /// Months from the first month with a net worth, oldest first.
    let months: [BaseMoneyMonth]
    @State private var sel: Int?

    var body: some View {
        let n = months.count
        let scale = baseScale(months.map { max($0["nw"] ?? 0, $0["inv"] ?? 0) }.max() ?? 1)
        let xMarks = months.indices.filter { months[$0].ym.hasSuffix("-01") || $0 == n - 1 }
        Chart {
            nwArea
            invLine
            nwLine
            if let l = months.lastIndex(where: { $0["nw"] != nil }), let v = months[l]["nw"] {
                PointMark(x: .value("Month", l), y: .value("Net worth", v))
                    .symbolSize(50).foregroundStyle(T.accent)
            }
            if let s = sel, s < n {
                RuleMark(x: .value("Month", s))
                    .foregroundStyle(T.fg.opacity(0.3)).lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .overlay, alignment: .top, spacing: 0, overflowResolution: baseTipPlacement) {
                        BaseTip(lines: tip(months[s]))
                    }
            }
        }
        .chartXScale(domain: 0...max(1, n - 1))
        .chartYScale(domain: 0...scale.mx)
        .chartYAxis { baseLakhAxis(scale.ticks) }
        .chartXAxis {
            AxisMarks(values: xMarks) { v in
                let i = v.as(Int.self) ?? 0
                AxisValueLabel(anchor: i == n - 1 && n > 1 ? .topTrailing : .top) { Text(xLabel(i)) }
                    .font(baseAxisFont).foregroundStyle(T.muted)
            }
        }
        .baseChartTap { proxy, x in
            guard n > 0, let v: Double = proxy.value(atX: x) else { return }
            let i = max(0, min(n - 1, Int(v.rounded())))
            Haptic.tap()
            sel = sel == i ? nil : i
        }
        .baseAutoClear($sel)
        .frame(height: 180)
        .accessibilityLabel("Net worth and investments")
    }

    @ChartContentBuilder private var nwArea: some ChartContent {
        ForEach(months.indices, id: \.self) { i in
            if let v = months[i]["nw"] {
                AreaMark(x: .value("Month", i), y: .value("Net worth", v))
                    .foregroundStyle(T.accent.opacity(0.12))
            }
        }
    }
    @ChartContentBuilder private var invLine: some ChartContent {
        ForEach(months.indices, id: \.self) { i in
            if let v = months[i]["inv"] {
                LineMark(x: .value("Month", i), y: .value("Investments", v), series: .value("Series", "Investments"))
                    .foregroundStyle(T.good)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round))
            }
        }
    }
    @ChartContentBuilder private var nwLine: some ChartContent {
        ForEach(months.indices, id: \.self) { i in
            if let v = months[i]["nw"] {
                LineMark(x: .value("Month", i), y: .value("Net worth", v), series: .value("Series", "Net worth"))
                    .foregroundStyle(T.accent)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineJoin: .round))
            }
        }
    }

    /// Every January as 'YY, plus the last month as "Oct '26".
    private func xLabel(_ i: Int) -> String {
        guard months.indices.contains(i) else { return "" }
        let ym = months[i].ym
        return i == months.count - 1 && !ym.hasSuffix("-01") ? baseYmShort(ym) : "'" + String(ym.prefix(4).suffix(2))
    }

    private func tip(_ o: BaseMoneyMonth) -> [String] {
        var l = [Dates.monthLong(o.ym), "Net worth " + baseLakh(o["nw"])]
        if let v = o["inv"] { l.append("Investments " + baseLakh(v)) }
        if let v = o["final"] { l.append("Kept " + baseLakh(v)) }
        return l
    }
}

// MARK: - Earned per year

struct BaseYearChart: View {
    let years: [BaseYearTotal]
    @State private var sel: String?

    var body: some View {
        let mx = max(1, years.map(\.usd).max() ?? 1)
        let top = mx * 1.16          // room for the value labels above the bars
        let partial = Set(years.filter(\.partial).map(\.y))
        Chart {
            if let s = sel {
                RectangleMark(x: .value("Year", s), yStart: .value("Earned", 0), yEnd: .value("Earned", top), width: .ratio(1))
                    .foregroundStyle(Color.white.opacity(0.06))
            }
            ForEach(years) { o in
                BarMark(x: .value("Year", o.y), y: .value("Earned", max(o.usd, mx * 0.006)), width: .ratio(0.64))
                    .cornerRadius(4)
                    .foregroundStyle(T.accent.opacity(o.partial ? 0.6 : 1))
                    .annotation(position: .top, spacing: 4) {
                        Text(baseUsdK(o.usd)).font(baseAxisFont).foregroundStyle(T.fg).monospacedDigit()
                    }
            }
            if let s = sel, let i = years.firstIndex(where: { $0.y == s }) {
                RuleMark(x: .value("Year", s))
                    .foregroundStyle(.clear)
                    .annotation(position: .overlay, alignment: .top, spacing: 0, overflowResolution: baseTipPlacement) {
                        BaseTip(lines: tip(i))
                    }
            }
        }
        .chartYScale(domain: 0...top)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks { v in
                let y = v.as(String.self) ?? ""
                AxisValueLabel { Text(y + (partial.contains(y) ? "*" : "")) }
                    .font(baseAxisFont).foregroundStyle(T.muted)
            }
        }
        .baseChartTap { proxy, x in
            guard let y: String = proxy.value(atX: x) else { return }
            Haptic.tap()
            sel = sel == y ? nil : y
        }
        .baseAutoClear($sel)
        .frame(height: 170)
        .accessibilityLabel("Earned per year")
    }

    private func tip(_ i: Int) -> [String] {
        let o = years[i]
        var l = [o.y + (o.partial ? " (Jan to \(Dates.monthShort(o.lastYm)))" : ""), "Earned " + baseUsd(o.usd), baseLakh(o.inr)]
        if i > 0, years[i - 1].usd > 0 {
            let p = years[i - 1], pct = Int(abs(((o.usd - p.usd) / p.usd * 100).rounded()))
            l.append((o.usd >= p.usd ? "+" : "−") + "\(pct)% vs \(p.y)")
        }
        return l
    }
}

// MARK: - Where the money went (stacked by month)

struct BaseSpendChart: View {
    /// Months of the selected year.
    let months: [BaseMoneyMonth]
    @State private var sel: String?

    private static let slots = (1...12).map { String(format: "%02d", $0) }

    var body: some View {
        let totals = months.map { o in BASE_LIFE.reduce(0) { $0 + max(0, o[$1.key] ?? 0) } }
        let scale = baseScale(totals.max() ?? 1)
        Chart {
            if let s = sel {
                RectangleMark(x: .value("Month", s), yStart: .value("₹", 0), yEnd: .value("₹", scale.mx), width: .ratio(1))
                    .foregroundStyle(Color.white.opacity(0.06))
            }
            ForEach(months) { o in
                ForEach(BASE_LIFE, id: \.key) { c in
                    BarMark(x: .value("Month", String(o.ym.suffix(2))), y: .value("₹", max(0, o[c.key] ?? 0)), width: .ratio(0.7))
                        .foregroundStyle(by: .value("Category", c.name))
                }
            }
            if let s = sel, let o = months.first(where: { $0.ym.hasSuffix("-" + s) }) {
                RuleMark(x: .value("Month", s))
                    .foregroundStyle(.clear)
                    .annotation(position: .overlay, alignment: .top, spacing: 0, overflowResolution: baseTipPlacement) {
                        BaseTip(lines: tip(o))
                    }
            }
        }
        .chartForegroundStyleScale(domain: BASE_LIFE.map(\.name), range: BASE_LIFE.map(\.color))
        .chartLegend(.hidden)
        .chartXScale(domain: Self.slots)
        .chartYScale(domain: 0...scale.mx)
        .chartYAxis { baseLakhAxis(scale.ticks) }
        .chartXAxis {
            AxisMarks(values: Self.slots) { v in
                let m = Int(v.as(String.self) ?? "1") ?? 1
                AxisValueLabel { Text(String(Dates.monthNames[max(0, min(11, m - 1))].prefix(1))) }
                    .font(baseAxisFont).foregroundStyle(T.muted)
            }
        }
        .baseChartTap { proxy, x in
            guard let s: String = proxy.value(atX: x), months.contains(where: { $0.ym.hasSuffix("-" + s) }) else { return }
            Haptic.tap()
            sel = sel == s ? nil : s
        }
        .baseAutoClear($sel)
        .onChange(of: months.first?.ym) { _, _ in sel = nil }
        .frame(height: 160)
        .accessibilityLabel("Spending by month")
    }

    private func tip(_ o: BaseMoneyMonth) -> [String] {
        var l = [Dates.monthLong(o.ym)] + BASE_LIFE.map { "\($0.name) " + baseLakh(o[$0.key] ?? 0) }
        if let b = o["big"], b != 0 { l.append("Big one-off " + baseLakh(b)) }
        l.append("Kept " + baseLakh(o["final"]))
        return l
    }
}
