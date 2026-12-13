import SwiftUI
import WidgetKit

// "Consistency": the last 16 weeks as a dot grid, coloured by how each day went. Medium shows all
// 16 weeks, small the last 8. Reads WidgetSnapshot.heat (written by the app).

struct ConsistencyEntry: TimelineEntry {
    let date: Date
    let snap: WidgetSnapshot?
}

struct ConsistencyProvider: TimelineProvider {
    func placeholder(in context: Context) -> ConsistencyEntry { ConsistencyEntry(date: .now, snap: .sample) }

    func getSnapshot(in context: Context, completion: @escaping (ConsistencyEntry) -> Void) {
        let snap = context.isPreview ? .sample : (WidgetSnapshot.load() ?? .sample)
        completion(ConsistencyEntry(date: .now, snap: snap))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ConsistencyEntry>) -> Void) {
        let now = Date(), next = WidgetDay.nextBoundary(after: now)
        completion(Timeline(entries: [ConsistencyEntry(date: now, snap: WidgetSnapshot.load())], policy: .after(next.addingTimeInterval(60))))
    }
}

struct ConsistencyWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ConsistencyEntry

    var body: some View {
        let weeks = family == .systemSmall ? 8 : Consistency.weeks
        let values = Array((entry.snap?.heat ?? []).suffix(weeks * 7))
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(family == .systemSmall ? "8 weeks" : "Last 16 weeks")
                    .font(.caption.weight(.semibold)).foregroundStyle(W.muted)
                Spacer(minLength: 4)
                HStack(spacing: 3) {
                    Image(systemName: "flame.fill").foregroundStyle(W.accent)
                    Text("\(entry.snap?.streak ?? 0)").font(W.number(14)).foregroundStyle(.white)
                }
                .font(.caption)
            }
            ConsistencyGrid(values: values, weeks: weeks, gap: family == .systemSmall ? 3 : 2.5)
            Text("\(values.filter { $0 >= 60 }.count) productive days")
                .font(.caption2).foregroundStyle(W.dim)
        }
        .routineBackground(family)
    }
}

struct ConsistencyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.Kind.consistency, provider: ConsistencyProvider()) { entry in
            ConsistencyWidgetView(entry: entry)
        }
        .configurationDisplayName("Consistency")
        .description("Your last weeks at a glance, one square per day.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
