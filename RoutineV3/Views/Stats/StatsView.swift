import SwiftUI

/// Stats tab, "Reports and charts" (V2-SPEC §2.4). In order: the period picker, the report card
/// banner, the weekly review row, Report, Month over month, 2025 vs 2026, Screen time cost, then
/// the day charts (hours, value created, sleep, consistency). The day charts are hidden when the
/// period is a whole historical month (before November 2026), which only has monthly totals.
struct StatsView: View {
    /// Opens the weekly review sheet (§6.6, owned by the flows). No-op by default.
    var onOpenReview: () -> Void

    init(onOpenReview: @escaping () -> Void = {}) {
        self.onOpenReview = onOpenReview
    }

    @Environment(Store.self) private var store
    @State private var tips = StatsTipModel()

    var body: some View {
        let calc = StatsCalc(store)
        let period = calc.period(StatsState.shared)
        let chartKeys = calc.chartKeys(period)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 12) {
                        StatsPeriodBar()
                        StatsBanner(period: period)
                        reviewRow
                    }
                    StatsReportCard(period: period)
                    StatsTipLayer(owners: ["mom"]) {
                        StatsMoMCard()
                    }
                    StatsYoYCard()
                    StatsTipLayer(owners: ["scr"]) {
                        StatsScreenCard(period: period, chartKeys: chartKeys)
                    }
                    if !period.startsHistMonth {
                        dayCharts(chartKeys, periodName: period.name)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 32)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .background {
                    GeometryReader { g in
                        Color.clear.preference(key: StatsScrollOffset.self, value: g.frame(in: .named("statsScroll")).minY)
                    }
                }
                .modifier(StatsTapToHide())
            }
            .coordinateSpace(name: "statsScroll")
            .onPreferenceChange(StatsScrollOffset.self) { tips.scrolled(to: $0) }
            .background(T.bg)
            .navigationTitle("Stats")
            .navigationBarTitleDisplayMode(.large)
        }
        .environment(tips)
    }

    /// Weekly review entry: a single grouped row with a chevron.
    private var reviewRow: some View {
        Button {
            Haptic.tap()
            onOpenReview()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "checklist")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(T.fg)
                    .frame(width: 30, height: 30)
                    .background(T.surface3, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Weekly review").font(.system(.body, weight: .semibold)).foregroundStyle(T.fg)
                    Text("Your week vs last week, and next week's focus").font(.footnote).foregroundStyle(T.muted)
                        .lineLimit(1).minimumScaleFactor(0.85)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.system(.footnote, weight: .semibold)).foregroundStyle(T.dim)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
            .background(T.surface, in: RoundedRectangle(cornerRadius: T.radius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(StatsRowPressStyle())
        .accessibilityLabel("Open weekly review")
    }

    @ViewBuilder
    private func dayCharts(_ keys: [String], periodName: String) -> some View {
        let keep = Int(store.keep)

        StatsTipLayer(owners: ["hours"]) {
            StatsSection("Hours per day") {
                StatsCard {
                    StatsLegend(items: [
                        StatsLegendItem(label: "Work", color: StatsDraw.work),
                        StatsLegendItem(label: "Skill learning", color: T.grow),
                        StatsLegendItem(label: "Personal brand", color: T.brand),
                        StatsLegendItem(label: "Building", color: StatsDraw.body),
                    ])
                    StatsStackChart(
                        owner: "hours", keys: keys,
                        series: [
                            StatsStackSeries(key: "work", name: "Work", color: StatsDraw.work),
                            StatsStackSeries(key: "skill", name: "Skill learning", color: T.grow),
                            StatsStackSeries(key: "brand", name: "Personal brand", color: T.brand),
                            StatsStackSeries(key: "build", name: "Building", color: StatsDraw.body),
                        ],
                        target: store.setting("work") + store.setting("skill") + store.setting("brand") + store.setting("build"),
                        floor: 4, label: "Hours",
                        fmt: { statsNum($0) + "h" }
                    )
                }
            }
        }

        StatsTipLayer(owners: ["earn"]) {
            StatsSection("Value created per day") {
                StatsCard {
                    StatsStackChart(
                        owner: "earn", keys: keys,
                        series: [StatsStackSeries(key: "earn", name: "Value created", color: T.good)],
                        target: store.setting("earn"), floor: 10, isMoney: true, label: "Value created",
                        fmt: { [cur = store.currency] v in v >= 1000 ? "\(cur)\(statsNum(v / 1000))k" : "\(cur)\(statsNum(v))" }
                    )
                }
            }
        }

        StatsTipLayer(owners: ["sleep"]) {
            StatsSection("Sleep") {
                StatsCard {
                    StatsLegend(items: [
                        StatsLegendItem(label: "Hours slept", color: StatsDraw.body),
                        StatsLegendItem(label: "7h target", color: StatsDraw.target),
                    ])
                    StatsSleepChart(keys: keys)
                }
            }
        }

        StatsTipLayer(owners: ["heat"]) {
            StatsSection("Consistency", detail: periodName) {
                StatsCard {
                    StatsHeatmap(keys: keys)
                    // Cells use the app-wide tier colours (Tier.swift), same as Journey.
                    StatsLegend(items: TierStyle.all.map { t in
                        StatsLegendItem(label: t.range.isEmpty ? t.name : "\(t.short) \(t.range)", color: t.color)
                    } + [StatsLegendItem(label: "No data", color: T.surface2)])
                }
            }
        }
    }
}

private struct StatsScrollOffset: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// While a callout is open, a tap on any empty part of the page closes it (V2: tap outside).
/// Disabled otherwise, so it never competes with the page's own controls.
private struct StatsTapToHide: ViewModifier {
    @Environment(StatsTipModel.self) private var tips
    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .gesture(TapGesture().onEnded { tips.hide() }, including: tips.tip == nil ? .subviews : .all)
    }
}
