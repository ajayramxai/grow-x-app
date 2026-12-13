import SwiftUI
import WidgetKit

/// Widget palette: the app's tokens (docs/DESIGN.md). Accent only for progress and "now".
enum W {
    static let accent = Color(red: 1, green: 0xD6 / 255, blue: 0x0A / 255)       // #FFD60A
    static let good = Color(red: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255)  // #30D158
    static let surface2 = Color(red: 0x2C / 255, green: 0x2C / 255, blue: 0x2E / 255)
    static let muted = Color(red: 0x98 / 255, green: 0x98 / 255, blue: 0x9F / 255)
    static let dim = Color(red: 0x63 / 255, green: 0x63 / 255, blue: 0x66 / 255)

    /// SF Pro Rounded for figures, like Apple Fitness.
    static func number(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    /// "2:00 PM"
    static func time(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "h:mm a"
        return f.string(from: d)
    }

    /// "12:34" or "1:02:03" for a fixed number of seconds (paused timers).
    static func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded()))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}

extension View {
    /// iOS 17 container background: black on the Home Screen, removable on the Lock Screen.
    func routineBackground(_ family: WidgetFamily) -> some View {
        containerBackground(for: .widget) {
            switch family {
            case .systemSmall, .systemMedium, .systemLarge, .systemExtraLarge: Color.black
            default: Color.clear
            }
        }
    }
}

/// Score ring (Fitness style): track + accent fill, rounded caps.
struct ScoreRing: View {
    var progress: Double
    var lineWidth: CGFloat = 9
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        ZStack {
            Circle().stroke(mode == .fullColor ? W.surface2 : Color.white.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, progress)))
                .stroke(mode == .fullColor ? W.accent : Color.white, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
        }
        .padding(lineWidth / 2)
    }
}

// MARK: - Sample data (placeholders and previews)

extension WidgetSnapshot {
    static var sample: WidgetSnapshot {
        var s = WidgetSnapshot()
        let now = Date()
        s.dayKey = WidgetDay.key(at: now)
        let start = Calendar.current.date(byAdding: .minute, value: -50, to: now) ?? now
        let plan: [(String, String, Int)] = [
            ("Client work 1", "client", 150), ("Lunch and rest", "rest", 60), ("Client work 2", "client", 120),
            ("Gym and free time", "fitness", 120), ("Learn", "learn", 60),
        ]
        var t = start
        s.blocks = plan.enumerated().map { i, p in
            defer { t = t.addingTimeInterval(Double(p.2 * 60)) }
            return Block(id: "sample-\(i)", title: p.0, detail: "", kind: p.1, start: t, end: t.addingTimeInterval(Double(p.2 * 60)))
        }
        s.top3 = [Prio(text: "Deliver client edits", done: true), Prio(text: "Record 2 reels", done: false),
                  Prio(text: "10 outreach DMs", done: false)]
        s.top3Tomorrow = padded([])
        s.score = 68
        s.scoreByMask = [43, 68, 58, 83, 53, 78, 68, 93]
        s.keep = 60
        s.tiers = [.init(min: 80, rank: "S", name: "Hyper productive"), .init(min: 60, rank: "A", name: "Productive"),
                   .init(min: 40, rank: "B", name: "Average"), .init(min: 20, rank: "C", name: "Non-productive"),
                   .init(min: 0, rank: "D", name: "Wasted")]
        s.level = 7
        s.levelTitle = "Closer"
        s.xpInLevel = 280
        s.xpNeed = 450
        s.streak = 4
        s.updated = now
        // A believable sample heatmap for the widget gallery.
        s.heat = (0..<(Consistency.weeks * 7)).map { i in
            let pattern = [72, 85, 64, 48, 91, 66, -2, 78, 61, 35, 88, 70, 62, -1]
            return i >= Consistency.weeks * 7 - 3 ? Consistency.future : pattern[i % pattern.count]
        }
        return s
    }
}
