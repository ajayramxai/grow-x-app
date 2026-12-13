import AppIntents
import SwiftUI
import WidgetKit

// "Top 3": today's priorities with interactive tick circles (iOS 17 Button(intent:)). A tick
// flips the snapshot at once and queues the change; the app applies it with `setPrio` the next
// time it opens (WidgetSync.applyInbox).

struct TogglePrioIntent: AppIntent {
    static let title: LocalizedStringResource = "Tick a Top 3 priority"
    static let description = IntentDescription("Marks one of today's Top 3 as done or not done.")
    static let isDiscoverable = false

    @Parameter(title: "Day") var dayKey: String
    @Parameter(title: "Priority") var index: Int

    init() {}
    init(dayKey: String, index: Int) {
        self.dayKey = dayKey
        self.index = index
    }

    func perform() async throws -> some IntentResult {
        WidgetSnapshot.toggleFromWidget(dayKey: dayKey, index: index)
        // The score ring moves with the tick too.
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.Kind.score)
        return .result()
    }
}

struct Top3Entry: TimelineEntry {
    let date: Date
    let snap: WidgetSnapshot?
}

struct Top3Provider: TimelineProvider {
    func placeholder(in context: Context) -> Top3Entry { Top3Entry(date: .now, snap: .sample) }

    func getSnapshot(in context: Context, completion: @escaping (Top3Entry) -> Void) {
        let snap = context.isPreview ? .sample : (WidgetSnapshot.load() ?? .sample)
        completion(Top3Entry(date: .now, snap: snap))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Top3Entry>) -> Void) {
        let now = Date(), snap = WidgetSnapshot.load()
        // A second entry at 4 AM switches to the new day's list (planned the night before).
        let next = WidgetDay.nextBoundary(after: now)
        completion(Timeline(entries: [Top3Entry(date: now, snap: snap), Top3Entry(date: next, snap: snap)],
                            policy: .after(next.addingTimeInterval(60))))
    }
}

struct Top3WidgetView: View {
    let entry: Top3Entry

    var body: some View {
        let day = entry.snap?.top3(at: entry.date)
        let items = day?.items ?? WidgetSnapshot.padded([])
        let set = items.filter { !$0.text.isEmpty }
        Group {
            if let day, !set.isEmpty {
                list(dayKey: day.dayKey, items: items, done: set.filter(\.done).count, total: set.count)
            } else {
                empty
            }
        }
        .routineBackground(.systemMedium)
    }

    private func list(dayKey: String, items: [WidgetSnapshot.Prio], done: Int, total: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Top 3").font(.headline).foregroundStyle(.white)
                Spacer()
                Text("\(done) of \(total)").font(W.number(15)).monospacedDigit().foregroundStyle(W.muted)
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 2)
            VStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { i in
                    row(dayKey: dayKey, index: i, item: items[i])
                    if i < 2 { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5).padding(.leading, 36) }
                }
            }
        }
    }

    @ViewBuilder private func row(dayKey: String, index: Int, item: WidgetSnapshot.Prio) -> some View {
        if item.text.isEmpty {
            HStack(spacing: 12) {
                Image(systemName: "circle").font(.system(size: 22, weight: .light)).foregroundStyle(W.dim.opacity(0.6))
                Text("P\(index + 1) not set").font(.subheadline).foregroundStyle(W.dim).lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(height: 32)
        } else {
            Button(intent: TogglePrioIntent(dayKey: dayKey, index: index)) {
                HStack(spacing: 12) {
                    Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22, weight: item.done ? .regular : .light))
                        .foregroundStyle(item.done ? W.good : W.muted)
                        .contentTransition(.symbolEffect(.replace))
                        .widgetAccentable()
                    Text(item.text)
                        .font(.subheadline.weight(index == 0 ? .semibold : .regular))
                        .foregroundStyle(item.done ? W.muted : .white)
                        .strikethrough(item.done, color: W.dim)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text("P\(index + 1)").font(.caption.weight(.semibold)).foregroundStyle(W.dim)
                }
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Top 3").font(.headline).foregroundStyle(.white)
            Spacer(minLength: 6)
            Image(systemName: "checklist").font(.title2).foregroundStyle(W.muted)
            Text("Plan your Top 3 in the app").font(.headline).foregroundStyle(.white).padding(.top, 8)
            Text("P1 is worth half the points.").font(.subheadline).foregroundStyle(W.muted).padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Top3Widget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.Kind.top3, provider: Top3Provider()) { entry in
            Top3WidgetView(entry: entry)
        }
        .configurationDisplayName("Top 3")
        .description("Tick off today's priorities right from the Home Screen.")
        .supportedFamilies([.systemMedium])
    }
}

#Preview("Top 3", as: .systemMedium) {
    Top3Widget()
} timeline: {
    Top3Entry(date: .now, snap: .sample)
    Top3Entry(date: .now, snap: nil)
}
