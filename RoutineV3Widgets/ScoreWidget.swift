import SwiftUI
import WidgetKit

// "Score": today's score ring. Lock Screen circle (Gauge) and a Home Screen small widget with
// the ring, rank, level and streak. A new day (4 AM) resets to "not played yet" on its own.

struct ScoreEntry: TimelineEntry {
    let date: Date
    let snap: WidgetSnapshot?

    /// Today's score, or nil when not played / the snapshot is from an earlier day.
    var score: Int? {
        guard let snap, WidgetDay.key(at: date) == snap.dayKey else { return nil }
        return snap.score
    }
}

struct ScoreProvider: TimelineProvider {
    func placeholder(in context: Context) -> ScoreEntry { ScoreEntry(date: .now, snap: .sample) }

    func getSnapshot(in context: Context, completion: @escaping (ScoreEntry) -> Void) {
        let snap = context.isPreview ? .sample : (WidgetSnapshot.load() ?? .sample)
        completion(ScoreEntry(date: .now, snap: snap))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ScoreEntry>) -> Void) {
        let now = Date(), snap = WidgetSnapshot.load()
        let next = WidgetDay.nextBoundary(after: now)
        completion(Timeline(entries: [ScoreEntry(date: now, snap: snap), ScoreEntry(date: next, snap: snap)],
                            policy: .after(next.addingTimeInterval(60))))
    }
}

struct ScoreWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    let entry: ScoreEntry

    var body: some View {
        Group {
            if family == .accessoryCircular { circular } else { small }
        }
        .routineBackground(family)
    }

    private var scoreText: String { entry.score.map { "\($0)" } ?? "–" }

    // MARK: accessoryCircular

    private var circular: some View {
        Gauge(value: Double(entry.score ?? 0), in: 0...100) {
            Text("Score")
        } currentValueLabel: {
            Text(scoreText).font(W.number(20)).monospacedDigit()
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(mode == .fullColor ? W.accent : .white)
        .widgetAccentable()
    }

    // MARK: systemSmall

    private var small: some View {
        let snap = entry.snap
        let tier = entry.score.flatMap { snap?.tier(for: $0) }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                ZStack {
                    ScoreRing(progress: Double(entry.score ?? 0) / 100, lineWidth: 10)
                    VStack(spacing: -2) {
                        Text(scoreText).font(W.number(28)).monospacedDigit().foregroundStyle(.white)
                            .contentTransition(.numericText())
                        Text("Score").font(.caption2).foregroundStyle(W.muted)
                    }
                }
                .frame(width: 80, height: 80)
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(tier?.rank ?? "–").font(W.number(28, .bold)).foregroundStyle(.white)
                    Text("Rank").font(.caption2).foregroundStyle(W.muted)
                }
            }
            Spacer(minLength: 4)
            Text(tier?.name ?? "Not played yet").font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
            HStack(spacing: 4) {
                Text("Level \(snap?.level ?? 1)")
                Spacer(minLength: 4)
                Image(systemName: "flame.fill").font(.caption2)
                Text("\(snap?.streak ?? 0)").font(W.number(13)).monospacedDigit()
            }
            .font(.footnote)
            .foregroundStyle(W.muted)
            .padding(.top, 2)
        }
    }
}

struct ScoreWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.Kind.score, provider: ScoreProvider()) { entry in
            ScoreWidgetView(entry: entry)
        }
        .configurationDisplayName("Score")
        .description("Today's score, rank, level and streak.")
        .supportedFamilies([.accessoryCircular, .systemSmall])
    }
}

#Preview("Score", as: .systemSmall) {
    ScoreWidget()
} timeline: {
    ScoreEntry(date: .now, snap: .sample)
    ScoreEntry(date: .now, snap: nil)
}

#Preview("Score · Lock Screen", as: .accessoryCircular) {
    ScoreWidget()
} timeline: {
    ScoreEntry(date: .now, snap: .sample)
}
