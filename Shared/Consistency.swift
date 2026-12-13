import SwiftUI

/// The consistency heatmap: one small square per day for the last 16 weeks, coloured by how the day
/// went (same colours as the app's day tiers). Columns are weeks (oldest on the left), rows run
/// Monday to Sunday. Shared by the app (Journey) and the widget extension.
///
/// Day values: 0...100 = score, -1 = nothing logged, -2 = rest day, -3 = still to come.
enum Consistency {
    static let weeks = 16
    static let none = -1, rest = -2, future = -3

    static func color(_ v: Int) -> Color {
        switch v {
        case future: return .clear
        case none: return Color(red: 0x2C / 255, green: 0x2C / 255, blue: 0x2E / 255)
        case rest: return Color(red: 0x64 / 255, green: 0xD2 / 255, blue: 0xFF / 255)
        case 80...: return Color(red: 1, green: 0xD6 / 255, blue: 0x0A / 255)            // hyper productive
        case 60...: return Color(red: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255)   // productive
        case 40...: return Color(red: 0x0A / 255, green: 0x84 / 255, blue: 1)            // average
        case 20...: return Color(red: 1, green: 0x9F / 255, blue: 0x0A / 255)            // low
        default: return Color(red: 1, green: 0x45 / 255, blue: 0x3A / 255)              // wasted
        }
    }

    /// Productive days (60+) and rest days count as kept.
    static func keptCount(_ values: [Int]) -> Int { values.filter { $0 >= 60 || $0 == rest }.count }
}

struct ConsistencyGrid: View {
    /// Oldest first, Monday-aligned, weeks × 7 values.
    let values: [Int]
    var weeks: Int = Consistency.weeks
    var gap: CGFloat = 3

    var body: some View {
        GeometryReader { g in
            let cols = max(1, weeks)
            let cell = min((g.size.width - gap * CGFloat(cols - 1)) / CGFloat(cols),
                           (g.size.height - gap * 6) / 7)
            let shown = Array(values.suffix(cols * 7))
            HStack(alignment: .top, spacing: gap) {
                ForEach(0..<cols, id: \.self) { c in
                    VStack(spacing: gap) {
                        ForEach(0..<7, id: \.self) { r in
                            let i = c * 7 + r
                            let v = i < shown.count ? shown[i] : Consistency.future
                            RoundedRectangle(cornerRadius: cell * 0.28, style: .continuous)
                                .fill(Consistency.color(v))
                                .frame(width: cell, height: cell)
                        }
                    }
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Consistency.keptCount(values)) productive or rest days in the last \(weeks) weeks")
    }
}
