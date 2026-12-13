import Foundation

/// What the widgets show, written by the app into the shared App Group container whenever data
/// changes or the app goes to the background. The widgets never read the main data file; this
/// small copy is the only thing they see. Shared by the app and the widget extension.
struct WidgetSnapshot: Codable, Equatable {
    struct Block: Codable, Equatable { var id: String; var title: String; var detail: String; var kind: String; var start: Date; var end: Date }
    struct Prio: Codable, Equatable { var text: String; var done: Bool }
    struct Tier: Codable, Equatable { var min: Int; var rank: String; var name: String }

    var dayKey: String = ""
    /// Plan blocks as real dates, sorted: today (shift applied) and the next 6 days, so the Now
    /// widget keeps moving for a week even if the app is not opened.
    var blocks: [Block] = []
    /// Always 3 slots (P1–P3); empty text = not set.
    var top3: [Prio] = []
    /// Tomorrow's Top 3 (planned the night before), shown once the day rolls over at 4 AM.
    var top3Tomorrow: [Prio] = []
    var score: Int? = nil
    /// Today's score for every tick combination of the Top 3 (index bit i = P(i+1) done), worked
    /// out by the app with its own formula, so a widget tick moves the score ring right away.
    var scoreByMask: [Int?] = []
    var keep: Double = 60
    /// The app's rank table (min score, rank letter, name), highest first.
    var tiers: [Tier] = []
    var level: Int = 1
    var levelTitle: String = ""
    var xpInLevel: Int = 0
    var xpNeed: Int = 1
    var streak: Int = 0
    /// Consistency heatmap: last 16 weeks, Monday-aligned (see Consistency).
    var heat: [Int] = []
    var updated: Date = .distantPast

    init() {}

    // Tolerant decoding: a missing key falls back to its default instead of failing.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dayKey = try c.decodeIfPresent(String.self, forKey: .dayKey) ?? ""
        blocks = try c.decodeIfPresent([Block].self, forKey: .blocks) ?? []
        top3 = try c.decodeIfPresent([Prio].self, forKey: .top3) ?? []
        top3Tomorrow = try c.decodeIfPresent([Prio].self, forKey: .top3Tomorrow) ?? []
        score = try c.decodeIfPresent(Int.self, forKey: .score)
        scoreByMask = try c.decodeIfPresent([Int?].self, forKey: .scoreByMask) ?? []
        keep = try c.decodeIfPresent(Double.self, forKey: .keep) ?? 60
        tiers = try c.decodeIfPresent([Tier].self, forKey: .tiers) ?? []
        level = try c.decodeIfPresent(Int.self, forKey: .level) ?? 1
        levelTitle = try c.decodeIfPresent(String.self, forKey: .levelTitle) ?? ""
        xpInLevel = try c.decodeIfPresent(Int.self, forKey: .xpInLevel) ?? 0
        xpNeed = try c.decodeIfPresent(Int.self, forKey: .xpNeed) ?? 1
        streak = try c.decodeIfPresent(Int.self, forKey: .streak) ?? 0
        heat = try c.decodeIfPresent([Int].self, forKey: .heat) ?? []
        updated = try c.decodeIfPresent(Date.self, forKey: .updated) ?? .distantPast
    }

    static let appGroup = "group.com.achievercoach.routinev3"
    static var fileURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("widget-snapshot.json")
    }
    static func load() -> WidgetSnapshot? {
        guard let u = fileURL, let d = try? Data(contentsOf: u) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: d)
    }
    func save() {
        guard let u = Self.fileURL, let d = try? JSONEncoder().encode(self) else { return }
        try? d.write(to: u, options: .atomic)
    }

    /// Widget kinds (used by the widget extension and for targeted reloads).
    enum Kind {
        static let now = "RoutineNow"
        static let top3 = "RoutineTop3"
        static let score = "RoutineScore"
        static let consistency = "RoutineConsistency"
    }

    // MARK: Reading helpers (widget side)

    var tomorrowKey: String { WidgetDay.add(dayKey, 1) }

    /// The Top 3 for the plan day that contains `date`, with that day's key; nil when the
    /// snapshot does not cover that day (app not opened for 2+ days).
    func top3(at date: Date) -> (dayKey: String, items: [Prio])? {
        let k = WidgetDay.key(at: date)
        if k == dayKey { return (k, Self.padded(top3)) }
        if k == tomorrowKey { return (k, Self.padded(top3Tomorrow)) }
        return nil
    }

    /// Today's score after the given ticks (falls back to the saved score).
    func score(for prios: [Prio]) -> Int? {
        guard scoreByMask.count == 8 else { return score }
        var m = 0
        for (i, p) in prios.prefix(3).enumerated() where p.done && !p.text.isEmpty { m |= 1 << i }
        return scoreByMask[m]
    }

    func tier(for score: Int) -> Tier? { tiers.first { score >= $0.min } ?? tiers.last }

    static func padded(_ p: [Prio]) -> [Prio] {
        var a = Array(p.prefix(3))
        while a.count < 3 { a.append(Prio(text: "", done: false)) }
        return a
    }
}

/// The app's 4 AM day boundary, for code that cannot see `Dates` (the widget extension).
/// Must match `Dates.todayKey` / `Dates.add` in the app.
enum WidgetDay {
    static let dayStartHour = 4
    static var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = .current; return c }

    static func key(at date: Date) -> String { format(date.addingTimeInterval(-Double(dayStartHour) * 3600)) }
    static func format(_ d: Date) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    static func parse(_ k: String) -> Date? {
        let p = k.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }
    static func add(_ k: String, _ n: Int) -> String {
        guard let d = parse(k), let x = cal.date(byAdding: .day, value: n, to: d) else { return k }
        return format(x)
    }
    /// The next 4 AM after `date` (when the plan day changes).
    static func nextBoundary(after date: Date) -> Date {
        let c = cal
        let today4 = c.date(bySettingHour: dayStartHour, minute: 0, second: 0, of: date) ?? date
        return today4 > date ? today4 : (c.date(byAdding: .day, value: 1, to: today4) ?? date.addingTimeInterval(86400))
    }
}

/// Top 3 ticks made in a widget, waiting for the app to apply them with its own Store call.
/// Lives next to the snapshot in the App Group. Reads and writes are coordinated because the
/// widget extension and the app are separate processes.
struct WidgetInbox: Codable, Equatable {
    struct Toggle: Codable, Equatable {
        var dayKey: String
        var index: Int
        var done: Bool
        /// The priority text the widget showed; the app only applies the tick if it still matches.
        var text: String
        var at: Date
    }
    var items: [Toggle] = []

    static var fileURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: WidgetSnapshot.appGroup)?
            .appendingPathComponent("widget-inbox.json")
    }

    /// Current pending ticks (read only).
    static func pending() -> [Toggle] {
        var out: [Toggle] = []
        coordinate(write: false) { url in out = read(url) }
        return out
    }

    /// Adds one tick (widget side).
    static func append(_ t: Toggle) {
        coordinate(write: true) { url in
            var items = read(url)
            items.append(t)
            if items.count > 60 { items.removeFirst(items.count - 60) }
            write(items, to: url)
        }
    }

    /// Returns every pending tick and empties the inbox (app side).
    static func take() -> [Toggle] {
        var out: [Toggle] = []
        coordinate(write: true) { url in
            out = read(url)
            if !out.isEmpty { write([], to: url) }
        }
        return out
    }

    private static func read(_ url: URL) -> [Toggle] {
        guard let d = try? Data(contentsOf: url), let box = try? JSONDecoder().decode(WidgetInbox.self, from: d) else { return [] }
        return box.items
    }
    private static func write(_ items: [Toggle], to url: URL) {
        guard let d = try? JSONEncoder().encode(WidgetInbox(items: items)) else { return }
        try? d.write(to: url, options: .atomic)
    }
    private static func coordinate(write: Bool, _ body: (URL) -> Void) {
        guard let url = fileURL else { return }
        let fc = NSFileCoordinator(filePresenter: nil)
        var err: NSError?
        if write {
            fc.coordinate(writingItemAt: url, options: .forMerging, error: &err) { body($0) }
        } else {
            fc.coordinate(readingItemAt: url, options: [], error: &err) { body($0) }
        }
        if err != nil { body(url) }   // coordination failed: still do the work
    }
}

extension WidgetSnapshot {
    /// Widget side of a Top 3 tick: flips the slot in the snapshot (so the widget redraws ticked
    /// right away) and queues the tick for the app. Never writes the app's data.
    static func toggleFromWidget(dayKey: String, index: Int) {
        guard (0..<3).contains(index), var snap = load() else { return }
        var list: [Prio]
        let isToday = dayKey == snap.dayKey
        if isToday { list = padded(snap.top3) }
        else if dayKey == snap.tomorrowKey { list = padded(snap.top3Tomorrow) }
        else { return }
        guard !list[index].text.isEmpty else { return }
        list[index].done.toggle()
        WidgetInbox.append(.init(dayKey: dayKey, index: index, done: list[index].done, text: list[index].text, at: Date()))
        if isToday {
            snap.top3 = list
            snap.score = snap.score(for: list)
        } else {
            snap.top3Tomorrow = list
        }
        snap.save()
    }
}
