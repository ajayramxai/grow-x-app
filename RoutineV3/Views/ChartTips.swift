import SwiftUI

// Tap-to-see-value callouts for the charts outside Stats (Goals, Play's 7-day cards). They use
// the same callout as Stats: tap a bar or point to show its numbers, tap it again (or another
// spot) to change or hide it, and it hides by itself after 4 s. One callout at a time per tab.

/// Equal columns across the plot area, one per bar.
func chartColumns(_ n: Int, left: CGFloat = 0, right: CGFloat = 0, size: CGSize) -> [CGRect] {
    let w = (size.width - left - right) / CGFloat(max(1, n))
    return (0..<n).map { CGRect(x: left + CGFloat($0) * w, y: 0, width: w, height: size.height) }
}

/// Columns around uneven x positions (line charts): each point owns the space half-way to its
/// neighbours, so a tap anywhere picks the nearest point.
func chartColumns(xs: [CGFloat], size: CGSize) -> [CGRect] {
    xs.indices.map { i in
        let l = i == 0 ? 0 : (xs[i - 1] + xs[i]) / 2
        let r = i == xs.count - 1 ? size.width : (xs[i] + xs[i + 1]) / 2
        return CGRect(x: l, y: 0, width: max(1, r - l), height: size.height)
    }
}

extension View {
    /// Adds a tap layer over a chart. `slots` gives one tap area per bar or point for the
    /// chart's size; `tip` gives the callout lines (first line is the heading) and, for a
    /// tracked day, the day the callout's "Edit day" link opens. Return nil for no callout.
    func chartTips(owner: String, highlight: Bool = true,
                   slots: @escaping (CGSize) -> [CGRect],
                   tip: @escaping (Int) -> (lines: [String], day: String?)?) -> some View {
        modifier(ChartTipsModifier(owner: owner, highlight: highlight, slots: slots, tip: tip))
    }
}

private struct ChartTipsModifier: ViewModifier {
    let owner: String
    let highlight: Bool
    let slots: (CGSize) -> [CGRect]
    let tip: (Int) -> (lines: [String], day: String?)?
    @Environment(StatsTipModel.self) private var tips

    func body(content: Content) -> some View {
        content
            .overlay {
                GeometryReader { g in
                    let rects = slots(g.size)
                    ZStack(alignment: .topLeading) {
                        if highlight, let on = tips.highlighted(owner), rects.indices.contains(on) {
                            let r = rects[on]
                            // Subtle wash behind the tapped bar or point.
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.white.opacity(0.06))
                                .frame(width: r.width, height: r.height)
                                .offset(x: r.minX, y: r.minY)
                                .allowsHitTesting(false)
                        }
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture(coordinateSpace: .local) { p in
                                guard let i = rects.firstIndex(where: { $0.contains(p) }), let c = tip(i) else {
                                    tips.hide()
                                    return
                                }
                                tips.toggle(StatsTip(owner: owner, index: i, lines: c.lines, anchor: rects[i], day: c.day))
                            }
                    }
                }
            }
            .overlay { StatsCalloutHost(owner: owner) }
            .zIndex(tips.tip?.owner == owner ? 1 : 0)
    }
}
