import SwiftUI
import WidgetKit

// "Now": the current plan block with a live countdown and what comes next. The timeline has an
// entry at every block start and end (plus "get ready" 30 min before a day starts) for the next
// 36 hours, so it moves on by itself; the snapshot holds 7 days of blocks.

struct NowEntry: TimelineEntry {
    let date: Date
    let snap: WidgetSnapshot?
}

struct NowProvider: TimelineProvider {
    func placeholder(in context: Context) -> NowEntry { NowEntry(date: .now, snap: .sample) }

    func getSnapshot(in context: Context, completion: @escaping (NowEntry) -> Void) {
        let snap = context.isPreview ? .sample : (WidgetSnapshot.load() ?? .sample)
        completion(NowEntry(date: .now, snap: snap))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NowEntry>) -> Void) {
        let now = Date()
        guard let snap = WidgetSnapshot.load(), !snap.blocks.isEmpty else {
            completion(Timeline(entries: [NowEntry(date: now, snap: WidgetSnapshot.load())], policy: .after(now.addingTimeInterval(6 * 3600))))
            return
        }
        let horizon = now.addingTimeInterval(36 * 3600)
        var dates: Set<Date> = [now]
        for (i, b) in snap.blocks.enumerated() where b.end > now && b.start < horizon {
            if b.start > now { dates.insert(b.start) }
            dates.insert(b.end)
            // "Get ready" before the first block of a day (a long gap before it).
            let prevEnd = i > 0 ? snap.blocks[i - 1].end : .distantPast
            let ready = b.start.addingTimeInterval(-NowState.readyLead)
            if b.start.timeIntervalSince(prevEnd) > NowState.dayGap, ready > now { dates.insert(ready) }
        }
        let sorted = dates.sorted().prefix(90)
        let entries = sorted.map { NowEntry(date: $0, snap: snap) }
        let last = sorted.last ?? now
        completion(Timeline(entries: entries, policy: .after(max(last, now.addingTimeInterval(15 * 60)))))
    }
}

/// What the Now widget shows at a moment.
struct NowState {
    enum Mode { case block, gap, ready, rest, empty }
    static let readyLead: TimeInterval = 30 * 60
    static let dayGap: TimeInterval = 3 * 3600

    var mode: Mode
    var current: WidgetSnapshot.Block?
    var next: WidgetSnapshot.Block?

    init(at date: Date, blocks: [WidgetSnapshot.Block]) {
        if let cur = blocks.last(where: { $0.start <= date && date < $0.end }) {
            mode = .block; current = cur
            next = blocks.first { $0.start >= cur.end }
            return
        }
        current = nil
        next = blocks.first { $0.start > date }
        guard let n = next else { mode = .empty; return }
        let prev = blocks.last { $0.end <= date }
        if let prev, n.start.timeIntervalSince(prev.end) <= Self.dayGap { mode = .gap }
        else if n.start.timeIntervalSince(date) <= Self.readyLead { mode = .ready }
        else { mode = .rest }
    }
}

/// A valid range for the timer views (never inverted).
func timerRange(_ a: Date, _ b: Date) -> ClosedRange<Date> { min(a, b)...b }

struct NowWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NowEntry

    var body: some View {
        let state = NowState(at: entry.date, blocks: entry.snap?.blocks ?? [])
        Group {
            switch family {
            case .accessoryRectangular: rectangular(state)
            case .accessoryInline: inline(state)
            default: small(state)
            }
        }
        .routineBackground(family)
    }

    // MARK: systemSmall

    @ViewBuilder private func small(_ s: NowState) -> some View {
        switch s.mode {
        case .block:
            let b = s.current!
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 5) {
                    Circle().fill(W.accent).frame(width: 6, height: 6).widgetAccentable()
                    Text("Now").font(.caption.weight(.semibold)).foregroundStyle(W.accent).widgetAccentable()
                    Spacer(minLength: 4)
                    Text("Until \(W.time(b.end))").font(.caption).foregroundStyle(W.muted).lineLimit(1)
                }
                Text(b.title).font(.headline).foregroundStyle(.white).lineLimit(2).padding(.top, 6)
                Spacer(minLength: 4)
                Text(timerInterval: timerRange(b.start, b.end), countsDown: true)
                    .font(W.number(30)).monospacedDigit().foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ProgressView(timerInterval: timerRange(b.start, b.end), countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                    .progressViewStyle(.linear).tint(W.accent).widgetAccentable()
                    .padding(.top, 4)
                Text(s.next.map { "Next: \($0.title)" } ?? "Next: sleep")
                    .font(.caption).foregroundStyle(W.muted).lineLimit(1).padding(.top, 6)
            }
        case .gap:
            let n = s.next!
            waiting(label: "Up next", title: n.title, line: "Starts at \(W.time(n.start))", countTo: n.start, from: entry.date,
                    footer: nil, symbol: "clock")
        case .ready:
            let n = s.next!
            waiting(label: "Starting soon", title: "Get ready", line: "Day starts at \(W.time(n.start))", countTo: n.start,
                    from: entry.date, footer: "First: \(n.title)", symbol: "sunrise.fill")
        case .rest:
            let n = s.next!
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: "moon.zzz.fill").font(.title3).foregroundStyle(W.muted)
                Spacer(minLength: 4)
                Text("Rest").font(.title3.weight(.bold)).foregroundStyle(.white)
                Text("Day starts at \(W.time(n.start))").font(.subheadline).foregroundStyle(W.muted).lineLimit(2)
                Text("First: \(n.title)").font(.caption).foregroundStyle(W.dim).lineLimit(1).padding(.top, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .empty:
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "calendar").font(.title3).foregroundStyle(W.muted)
                Spacer(minLength: 4)
                Text("Your plan").font(.headline).foregroundStyle(.white)
                Text("Open Grow X to load your day").font(.subheadline).foregroundStyle(W.muted).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func waiting(label: String, title: String, line: String, countTo: Date, from: Date, footer: String?, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.caption.weight(.semibold))
                Text(label).font(.caption.weight(.semibold))
            }
            .foregroundStyle(W.muted)
            Text(title).font(.headline).foregroundStyle(.white).lineLimit(2).padding(.top, 6)
            Text(line).font(.caption).foregroundStyle(W.muted).lineLimit(1).padding(.top, 2)
            Spacer(minLength: 4)
            Text(timerInterval: timerRange(from, countTo), countsDown: true)
                .font(W.number(30)).monospacedDigit().foregroundStyle(.white)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let footer {
                Text(footer).font(.caption).foregroundStyle(W.muted).lineLimit(1).padding(.top, 4)
            }
        }
    }

    // MARK: accessoryRectangular

    @ViewBuilder private func rectangular(_ s: NowState) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            switch s.mode {
            case .block:
                let b = s.current!
                Text(b.title).font(.headline).widgetAccentable().lineLimit(1)
                (Text(timerInterval: timerRange(b.start, b.end), countsDown: true) + Text(" · until \(W.time(b.end))"))
                    .font(.subheadline).monospacedDigit().lineLimit(1)
                Text(s.next.map { "Next: \($0.title)" } ?? "Next: sleep").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            case .gap, .ready:
                let n = s.next!
                Text(s.mode == .ready ? "Get ready" : "Next: \(n.title)").font(.headline).widgetAccentable().lineLimit(1)
                Text(s.mode == .ready ? "Day starts at \(W.time(n.start))" : "Starts at \(W.time(n.start))").font(.subheadline).lineLimit(1)
                (Text("in ") + Text(timerInterval: timerRange(entry.date, n.start), countsDown: true))
                    .font(.subheadline).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
            case .rest:
                let n = s.next!
                Label("Rest", systemImage: "moon.zzz.fill").font(.headline).widgetAccentable().lineLimit(1)
                Text("Day starts at \(W.time(n.start))").font(.subheadline).lineLimit(1)
                Text("First: \(n.title)").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            case .empty:
                Text("Grow X").font(.headline).widgetAccentable()
                Text("Open the app to load your plan").font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: accessoryInline

    @ViewBuilder private func inline(_ s: NowState) -> some View {
        switch s.mode {
        case .block:
            let b = s.current!
            Text("\(b.title) until \(W.time(b.end))")
        case .gap:
            Text("Next: \(s.next!.title) at \(W.time(s.next!.start))")
        case .ready, .rest:
            Label("Day starts at \(W.time(s.next!.start))", systemImage: "moon.zzz.fill")
        case .empty:
            Text("Open Grow X")
        }
    }
}

struct NowWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.Kind.now, provider: NowProvider()) { entry in
            NowWidgetView(entry: entry)
        }
        .configurationDisplayName("Now")
        .description("Your current block, a live countdown and what comes next.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryInline])
    }
}

#Preview("Now", as: .systemSmall) {
    NowWidget()
} timeline: {
    NowEntry(date: .now, snap: .sample)
    NowEntry(date: .now.addingTimeInterval(-3 * 3600), snap: .sample)
}

#Preview("Now · Lock Screen", as: .accessoryRectangular) {
    NowWidget()
} timeline: {
    NowEntry(date: .now, snap: .sample)
}
