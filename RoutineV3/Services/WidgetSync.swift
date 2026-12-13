import Foundation
import UIKit
import WidgetKit

/// App side of the widgets: writes WidgetSnapshot into the App Group and applies taps made in
/// widgets (Top 3 ticks). Reads the Store only; the one write path is `applyInbox`, which uses
/// the same `setPrio` call as the in-app tick.
enum WidgetSync {
    private static var pending: DispatchWorkItem?
    /// How many days of plan blocks go into the snapshot (today + 6), so the Now widget keeps
    /// moving for a week without the app.
    private static let planDays = 7

    /// Called when data changes (debounced ~1 s) and when the app goes to the background
    /// (written at once, since a delayed write may never run).
    static func update(_ store: Store) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { update(store) }
            return
        }
        pending?.cancel()
        pending = nil
        if UIApplication.shared.applicationState != .active {
            write(store)
            return
        }
        let w = DispatchWorkItem { [weak store] in
            pending = nil
            if let store { write(store) }
        }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w)
    }

    /// Called when the app becomes active: applies anything ticked from a widget (today only),
    /// then refreshes the snapshot so a new day or changes made elsewhere show up.
    static func applyInbox(_ store: Store) {
        let today = Dates.todayKey()
        let ticks = WidgetInbox.take()
        for t in ticks where t.dayKey == today && (0..<3).contains(t.index) {
            let cur = store.day(today).prio[t.index]
            // Only tick the priority the widget showed, and only when it changes something.
            guard !cur.t.isEmpty, cur.t == t.text, cur.done != t.done else { continue }
            store.setPrio(today, t.index, done: t.done)
        }
        pending?.cancel()
        pending = nil
        write(store)
    }

    // MARK: - Snapshot

    private static func write(_ store: Store) {
        let old = WidgetSnapshot.load()
        var snap = build(store)
        snap.updated = old?.updated ?? .distantPast
        guard snap != old else { return }
        snap.updated = Date()
        snap.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static func build(_ store: Store) -> WidgetSnapshot {
        let k = Dates.todayKey()
        var s = WidgetSnapshot()
        s.dayKey = k
        s.blocks = (0..<planDays).flatMap { blocks(store, Dates.add(k, $0)) }.sorted { $0.start < $1.start }

        // Ticks still waiting in the inbox (made in a widget, app not opened yet) stay visible.
        let waiting = WidgetInbox.pending()
        s.top3 = prios(store, k, waiting: waiting)
        s.top3Tomorrow = prios(store, Dates.add(k, 1), waiting: waiting)

        let d = store.day(k)
        s.scoreByMask = (0..<8).map { m in scoreWith(store, d, mask: m) }
        let mask = s.top3.enumerated().reduce(0) { $0 | ($1.element.done && !$1.element.text.isEmpty ? 1 << $1.offset : 0) }
        s.score = waiting.contains { $0.dayKey == k } ? s.scoreByMask[mask] : store.score(k)
        s.keep = store.keep
        s.tiers = TIERS.map { .init(min: $0.min, rank: $0.rank, name: $0.name) }

        let g = store.game()
        s.level = g.level
        s.levelTitle = lvTitle(g.level)
        s.xpInLevel = g.into
        s.xpNeed = g.need
        s.streak = g.streak.cur
        s.heat = store.heatValues()
        return s
    }

    /// A plan day's blocks as real dates (the day's shift applied; the per-block focus note,
    /// when set, replaces the default description, like the reminders do).
    private static func blocks(_ store: Store, _ k: String) -> [WidgetSnapshot.Block] {
        let d = store.day(k)
        let sh = Int(d.n("shift")), midnight = Dates.parse(k)
        return dayBlocks(k).map { b in
            WidgetSnapshot.Block(id: "\(k)-\(b.id)", title: b.t, detail: d["focus"]?[b.id]?.string ?? b.d, kind: b.k,
                                 start: midnight.addingTimeInterval(Double((b.s + sh) * 60)),
                                 end: midnight.addingTimeInterval(Double((b.e + sh) * 60)))
        }
    }

    private static func prios(_ store: Store, _ k: String, waiting: [WidgetInbox.Toggle]) -> [WidgetSnapshot.Prio] {
        var out = store.day(k).prio.map { WidgetSnapshot.Prio(text: $0.t, done: !$0.t.isEmpty && $0.done) }
        for t in waiting where t.dayKey == k && (0..<3).contains(t.index) && out[t.index].text == t.text && !t.text.isEmpty {
            out[t.index].done = t.done
        }
        return out
    }

    /// The day's score if the Top 3 ticks were `mask` (bit i = P(i+1) done), using the app's own
    /// score parts. Same sum, rounding and clamp as `Store.score`.
    private static func scoreWith(_ store: Store, _ day: JSONObject, mask: Int) -> Int? {
        var d = day
        var arr = (d["prio"]?.array ?? []).map { $0.object ?? [:] }
        while arr.count < 3 { arr.append([:]) }
        for i in 0..<3 where !(arr[i]["t"]?.string ?? "").isEmpty {
            arr[i]["done"] = .bool(mask & (1 << i) != 0)
        }
        d["prio"] = .array(arr.map { .object($0) })
        guard store.hasAny(d) else { return nil }
        let total = SCORE_PARTS.reduce(0.0) { $0 + store.part($1, d).got }
        return max(0, min(100, Int(total.rounded())))
    }
}
